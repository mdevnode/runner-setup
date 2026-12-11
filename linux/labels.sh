#!/usr/bin/env bash
# Метки (GitHub, Gitea/Forgejo) и теги (GitLab) раннера. Подключается из common.sh. Правила — в data/labels.tsv
# (общие с windows/Labels.ps1); здесь только их применение. Точка входа для скриптов и меню — runner_labels.
# Обязательные метки всегда добавляются и не убираются вводом пользователя: self-hosted, ОС, архитектура, docker в контейнере.
RS_LABELS_FILE=${RS_LABELS_FILE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data/labels.tsv}

# labels_rule ВИД [КЛЮЧ...] → поля строки правила после совпавших ключей (табуляция между полями); код 1 — нет правила
labels_rule() {
  local kind=$1; shift
  awk -F'\t' -v k="$kind" -v a="${1-}" -v b="${2-}" -v n=$# '
    { sub(/\r$/, "") }
    /^#/ || NF == 0 || $1 != k { next }
    n >= 1 && $2 != a && $2 != "*" { next }
    n >= 2 && $3 != b && $3 != "*" { next }
    { s = ""; for (i = n + 2; i <= NF; i++) s = s (s == "" ? "" : "\t") $i; print s; f = 1; exit }
    END { exit !f }' "$RS_LABELS_FILE"
}
# host_arch_label [uname -m] → X64|X86|ARM64|ARM (пусто — неизвестная архитектура)
host_arch_label() {
  local m=${1:-$(uname -m)}
  awk -F'\t' -v m="${m,,}" '{ sub(/\r$/, "") } $1 == "arch" { n = split(tolower($3), v, ","); for (i = 1; i <= n; i++) if (v[i] == m) { print $2; exit } }' "$RS_LABELS_FILE"
}
# label_os РЕЖИМ(native|docker) [ОС_КОНТЕЙНЕРА] [ОС_ХОСТА=Linux] → ОС меток: в Docker — ОС контейнера, иначе — ОС хоста
label_os() { if [[ ${1,,} == docker && -n ${2:-} ]]; then printf '%s' "$2"; else printf '%s' "${3:-Linux}"; fi; }
# required_labels ОС РЕЖИМ(native|docker) → «self-hosted,Linux,X64[,docker]» (порядок — шаблон required из labels.tsv)
required_labels() {
  local os=$1 mode=${2,,} t a out=() tpl
  tpl=$(labels_rule required); a=$(host_arch_label)
  for t in $tpl; do
    case $t in
      '{os}') out+=("$os") ;; '{arch}') [[ -n $a ]] && out+=("$a") ;; '{docker}') [[ $mode == docker ]] && out+=(docker) ;;
      *) out+=("$t") ;;
    esac
  done
  local IFS=,; printf '%s' "${out[*]}"
}
_label_key() { local k=${1%%:*}; [[ $2 == ci ]] && k=${k,,}; printf '%s' "$k"; }   # ключ сравнения: имя без схемы
# merge_labels ОБЯЗАТЕЛЬНЫЕ ПОЛЬЗОВАТЕЛЬСКИЕ [СХЕМА] [ci|cs] → итоговый список через запятую без повторов.
# Обязательные — первыми, в своём регистре. Метка вида «имя:схема» (act_runner) сравнивается по имени; если пользователь
# задал обязательное имя со схемой, берётся его схема, иначе — СХЕМА (если задана). ci — без учёта регистра (GitHub).
merge_labels() {
  local req=$1 usr=$2 sch=${3:-} cs=${4:-cs} l n k u seen=" " out=() uu=() R U
  [[ $sch == - ]] && sch=""
  local -A by=()
  IFS=, read -ra U <<<"$usr"
  for l in "${U[@]}"; do l=${l#"${l%%[![:space:]]*}"}; l=${l%"${l##*[![:space:]]}"}; [[ -n $l ]] && uu+=("$l"); done
  for l in "${uu[@]}"; do k=$(_label_key "$l" "$cs"); [[ -n ${by[$k]+x} ]] || by[$k]=$l; done
  IFS=, read -ra R <<<"$req"
  for n in "${R[@]}"; do
    k=$(_label_key "$n" "$cs"); [[ $seen == *" $k "* ]] && continue; seen+="$k "
    u=${by[$k]:-}
    if [[ $u == *:* ]]; then out+=("$n:${u#*:}"); elif [[ -n $sch ]]; then out+=("$n:$sch"); else out+=("$n"); fi
  done
  for l in "${uu[@]}"; do k=$(_label_key "$l" "$cs"); [[ $seen == *" $k "* ]] && continue; seen+="$k "; out+=("$l"); done
  local IFS=,; printf '%s' "${out[*]}"
}
# runner_labels ПЛОЩАДКА ОС РЕЖИМ ПОЛЬЗОВАТЕЛЬСКИЕ → итоговые метки (GitHub, act_runner) или теги (GitLab).
# ОС — Linux|Windows (см. label_os), РЕЖИМ — native|docker. Пустые свои — метки по умолчанию из labels.tsv (если есть).
runner_labels() {
  local forge=$1 os=$2 mode=$3 usr=${4:-} rule sch=- cs=cs
  rule=$(labels_rule forge "$forge") && IFS=$'\t' read -r sch cs <<<"$rule"
  [[ -z ${usr//[[:space:],]/} ]] && usr=$(labels_rule default "$forge" "$os" || true)
  merge_labels "$(required_labels "$os" "$mode")" "$usr" "$sch" "$cs"
}
# labels_title ПЛОЩАДКА → подпись для сводки: «Теги» у GitLab, «Метки» у остальных
labels_title() { if [[ $1 == gitlab ]]; then _l "Теги (обязательные)" "Tags (required)"; else _l "Метки (обязательные + свои)" "Labels (required + custom)"; fi; }
# gitlab_tag_args ТОКЕН ТЕГИ → в массив TAG_ARGS: аргументы gitlab-runner register. Старый токен регистрации принимает теги
# при регистрации (--tag-list) и с --run-untagged продолжает брать задания без тегов; glrt-токен теги не принимает.
gitlab_tag_args() { TAG_ARGS=(); [[ $1 == glrt-* || -z $2 ]] || TAG_ARGS=(--tag-list "$2" --run-untagged); }
# act_runner: метки из config.yaml перекрывают --labels, поэтому в сгенерированном конфиге список меток очищается
act_config_clear_labels() { # ФАЙЛ
  local f=$1 t; t=$(mktemp)
  awk '/^  labels:/ { print "  labels: []"; skip=1; next } skip && /^    - / { next } { skip=0; print }' "$f" > "$t" && cat "$t" > "$f"; rm -f "$t"
}
log_labels() { # МЕТКИ — вывести итог в консоль и журнал
  log "$(_l "Метки раннера (обязательные: self-hosted, ОС, архитектура, docker в контейнере)" "Runner labels (required: self-hosted, OS, architecture, docker in a container)"): $1"
}
