#!/usr/bin/env bash
# Обновление индекса размеров data/catalog/sizes.tsv БЕЗ скачивания пакетов: по списку источников data/catalog/size-sources.tsv.
# Refreshes the size index without downloading packages. Запуск: bash tools/refresh-sizes.sh [--only КЛЮЧ] [--dry-run]
# Нужны curl и jq; для источника apt — apt-get (список пакетов должен быть обновлён: apt-get update). Сетевые ошибки не прерывают работу:
# строка, размер которой получить не удалось, остаётся прежней (новой строки — пустой «-»), её ключ печатается в конце. Итог — последняя
# строка stdout: «updated=N kept=K total=M» (меню Linux читает её); «error=nowrite» и код 3 — нет прав записи в sizes.tsv.
#
# Источники (столбец source в size-sources.tsv):
#   http   ref = ссылка (или несколько через пробел — сумма). Размер загрузки — заголовок Content-Length ответа на HEAD (после переадресаций).
#   node   ref = старшая версия Node.js. Последняя 22.x из nodejs.org/dist/index.json, затем HEAD архива linux-x64.
#   go     ref = версия Go (1.25). Модуль golang.org/toolchain в proxy.golang.org (zip, размер близок к tar.gz на go.dev).
#   hashi  ref = продукт HashiCorp (terraform, packer). Последняя версия из releases.hashicorp.com/<продукт>/index.json, HEAD zip.
#   k8s    ref = файл в dl.k8s.io/release/<stable>/bin/linux/amd64/ (kubectl).
#   gradle ref = - . Текущая версия из services.gradle.org/versions/current, HEAD zip -bin.
#   npm    ref = пакет. dist.unpackedSize (на диске) и размер tarball (загрузка) из registry.npmjs.org — только сам пакет, без зависимостей
#          и без того, что он докачивает (браузеры playwright): годится, когда пакет и есть вся установка.
#   pypi   ref = пакет. Размер колеса (или sdist) из pypi.org/pypi/ПАКЕТ/json — тоже без зависимостей.
#   apt    ref = пакеты через пробел. «apt-get -s install»: «Need to get» (загрузка) и «additional disk space» (на диске) — от
#          состояния хоста, где запущено (чем больше уже стоит, тем меньше цифра); для каталога запускайте на чистой системе.
# Столбец os (linux | windows) выбирает файл: node-…-win-x64.zip, …windows-amd64.zip, ссылки http — как в строке.
# winget: в манифесте winget нет поля InstallerSize (схема манифеста 1.6; в манифесте только InstallerUrl и InstallerSha256), размер — HEAD по
#   InstallerUrl. Список версий winget-pkgs из облака недоступен (api.github.com закрыт для чужих репозиториев), поэтому пакеты winget с
#   неизвестной заранее версией скрипт пока не заполняет: их размер — оценка (строки sizes.tsv с источником «-», см. docs/INDEX.md).
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd); CAT=$HERE/data/catalog
SRC=${SIZE_SOURCES:-$CAT/size-sources.tsv}; OUT=${SIZE_OUT:-$CAT/sizes.tsv}
only=""; dry=0
while (( $# )); do case $1 in --only) only=$2; shift 2 ;; --dry-run) dry=1; shift ;; *) echo "неизвестный параметр: $1" >&2; exit 2 ;; esac; done
command -v curl >/dev/null && command -v jq >/dev/null || { echo "нужны curl и jq" >&2; exit 2; }
CURL=(curl -fsSL --max-time 40 --retry 2)
today=$(date -u +%F)
mb() { awk -v b="${1:-0}" 'BEGIN { if (b <= 0) { print "-"; exit } m = b / 1024; printf "%d\n", (m == int(m)) ? m : int(m) + 1 }'; }   # байты → КБ вверх
head_size() { # ссылка → байты (Content-Length последнего ответа после переадресаций), пусто при ошибке
  curl -sIL --max-time 40 --retry 2 "$1" 2>/dev/null | tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } /^HTTP/ { if ($2 != 200 && $2 !~ /^3/) n = "" } END { print n }'
}
# Каждый sz_ИСТОЧНИК печатает одну строку «загрузка_байт|на_диске_байт|версия» (пустое поле — нет данных); код 1 — источник не ответил.
# arc_inst zip|xz ССЫЛКА → размер распакованного (байты) по каталогу архива, без скачивания (tools/archive-size.py, нужен python3); пусто — нет данных
arc_inst() { command -v python3 >/dev/null 2>&1 && python3 "$HERE/tools/archive-size.py" "$1" "$2" 2>/dev/null; return 0; }
out3() { printf '%s|%s|%s\n' "${1:-}" "${2:-}" "${3:-}"; }
sz_http()   { local u t=0 b; for u in $1; do b=$(head_size "$u"); [[ -n $b ]] || return 1; t=$((t + b)); done; out3 "$t" "$([[ $# -eq 1 && $1 == *.zip ]] && arc_inst zip "$1")"; }   # несколько ссылок — сумма; у одного .zip — ещё и распакованный размер
sz_node()   { local v b f="linux-x64.tar.xz"; [[ $OSN == windows ]] && f="win-x64.zip"
              v=$("${CURL[@]}" https://nodejs.org/dist/index.json | jq -r --arg m "v$1." '[.[] | select(.version | startswith($m))][0].version') || return 1
              [[ -n $v && $v != null ]] || return 1; b=$(head_size "https://nodejs.org/dist/$v/node-$v-$f"); [[ -n $b ]] && out3 "$b" "$(arc_inst "${f##*.}" "https://nodejs.org/dist/$v/node-$v-$f")" "${v#v}"; }
sz_go()     { local v b t=linux-amd64; [[ $OSN == windows ]] && t=windows-amd64
              v=$("${CURL[@]}" https://proxy.golang.org/golang.org/toolchain/@v/list | grep -E "^v0\.0\.1-go$1(\.[0-9]+)?\.$t$" | sed -E "s/^v0\.0\.1-go//; s/\.$t\$//" | sort -V | tail -n1) || return 1
              [[ -n $v ]] || return 1; b=$(head_size "https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go$v.$t.zip"); [[ -n $b ]] && out3 "$b" "$(arc_inst zip "https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go$v.$t.zip")" "$v"; }
sz_hashi()  { local v b; v=$("${CURL[@]}" "https://releases.hashicorp.com/$1/index.json" | jq -r '.versions | keys[] | select(test("^[0-9.]+$"))' | sort -V | tail -n1) || return 1
              [[ -n $v ]] || return 1; b=$(head_size "https://releases.hashicorp.com/$1/$v/${1}_${v}_${OSN}_amd64.zip"); [[ -n $b ]] && out3 "$b" "$(arc_inst zip "https://releases.hashicorp.com/$1/$v/${1}_${v}_${OSN}_amd64.zip")" "$v"; }
sz_k8s()    { local v b; v=$("${CURL[@]}" https://dl.k8s.io/release/stable.txt) || return 1; b=$(head_size "https://dl.k8s.io/release/$v/bin/linux/amd64/$1"); [[ -n $b ]] && out3 "$b" "" "${v#v}"; }
sz_gradle() { local v b; v=$("${CURL[@]}" https://services.gradle.org/versions/current | jq -r .version) || return 1; b=$(head_size "https://services.gradle.org/distributions/gradle-$v-bin.zip"); [[ -n $b ]] && out3 "$b" "$(arc_inst zip "https://services.gradle.org/distributions/gradle-$v-bin.zip")" "$v"; }
sz_npm()    { local j; j=$("${CURL[@]}" "https://registry.npmjs.org/$1/latest") || return 1
              out3 "$(head_size "$(jq -r .dist.tarball <<<"$j")")" "$(jq -r '.dist.unpackedSize // empty' <<<"$j")" "$(jq -r .version <<<"$j")"; }
sz_pypi()   { local j; j=$("${CURL[@]}" "https://pypi.org/pypi/$1/json") || return 1
              out3 "$(jq -r '(.urls | (map(select(.packagetype == "bdist_wheel")) + .)[0].size) // empty' <<<"$j")" "" "$(jq -r .info.version <<<"$j")"; }
sz_apt()    { local l  # как на чистой системе: пустой статус dpkg, без пакетов Essential/required/important (они есть на любом хосте)
              l=$(LC_ALL=C apt-get -s -o Dir::State::status=/dev/null install $1 2>/dev/null | awk '/^Inst / { print $2 }'); [[ -n $l ]] || return 1
              # Size (байты) и Installed-Size (КБ) — из индекса apt, без скачивания
              LC_ALL=C apt-cache show --no-all-versions $l 2>/dev/null | awk -v RS= -F'\n' '
                { e = 0; d = 0; i = 0; for (n = 1; n <= NF; n++) { if ($n ~ /^Essential: yes/ || $n ~ /^Priority: (required|important)/) e = 1
                    if ($n ~ /^Size: /) { split($n, a, " "); d = a[2] } if ($n ~ /^Installed-Size: /) { split($n, a, " "); i = a[2] } }
                  if (!e) { D += d; I += i } }
                END { printf "%d|%d|\n", D, I * 1024 }'; }

[[ -f $SRC ]] || { echo "нет $SRC" >&2; exit 2; }
old_row() { [[ -f $OUT ]] && awk -F'\t' -v k="$1" -v v="$2" -v o="$3" '/^[[:space:]]*#/ || !NF { next } $1 == k && $3 == o && $4 != "-" && ($2 == v || v == "-") { print; exit }' "$OUT"; }
# Не получилось — остаётся прежняя строка (с прежней датой), индекс не портится из-за пропавшей сети. Выход: «updated=N kept=K total=M» в stdout.
if (( ! dry )); then touch "$OUT" 2>/dev/null && [[ -w $OUT ]] || { echo "error=nowrite"; exit 3; }; fi
tmp=$(mktemp); miss=(); n_upd=0; n_kept=0; n_all=0
{
  printf '# Индекс размеров пакетов (КБ, вверх) без скачивания: собирает tools/refresh-sizes.sh по data/catalog/size-sources.tsv. Менять руками не нужно.\n'
  printf '# Package size index (KB, rounded up), collected without downloading: tools/refresh-sizes.sh.\n'
  printf '# Поля через табуляцию. Источник «-» — оценка (не замер): меню помечает её «~». Строки-оценки скрипт не трогает и дописывает в конец; замер заменяет оценку.\n# Оценка: version «-» — база (на ОС), «*» — за каждую версию из списка (--python 3.9,3.12 …), размер — в inst_kb. Замер: «-» в поле — нет данных.\n'
  printf '# key      пакет (как в packages.tsv; там же где ставится и команда проверки)\n# version  версия, для которой взят размер (последняя на дату проверки), «-» — без версии\n# os       linux | windows\n'
  printf '# source   откуда размер (см. шапку tools/refresh-sizes.sh)\n# dl_kb    размер загрузки (архив/пакет), КБ\n# inst_kb  размер на диске после установки, КБ (apt; zip/xz-архивы — по каталогу архива, tools/archive-size.py)\n# date     дата проверки (UTC)\n'
  printf '# key\tversion\tos\tsource\tdl_kb\tinst_kb\tdate\n'
} > "$tmp"
while IFS=$'\t' read -r key ver os source ref; do
  n_all=$((n_all + 1))
  if [[ -n $only && $key != "$only" ]]; then o=$(old_row "$key" "$ver" "$os"); [[ -n $o ]] && printf '%s\n' "$o" >> "$tmp"; n_kept=$((n_kept + 1)); continue; fi
  r=""; OSN=$os
  case $source in
    http|node|go|hashi|k8s|gradle|npm|pypi|apt) r=$(sz_$source "$ref") || r="" ;;
    *) echo "неизвестный источник «$source» у $key" >&2 ;;
  esac
  IFS='|' read -r dl inst found <<<"$r"
  v=$ver   # версия строки — как в size-sources.tsv («-» — пакет без версий: меню ищет такую строку); найденная версия идёт только в журнал
  if [[ -z ${dl:-} && -z ${inst:-} ]]; then
    miss+=("$key${ver/#-/ }"); n_kept=$((n_kept + 1)); o=$(old_row "$key" "$v" "$os")
    if [[ -n $o ]]; then printf '%s\n' "$o" >> "$tmp"; else printf '%s\t%s\t%s\t%s\t-\t-\t%s\n' "$key" "$v" "$os" "$source" "$today" >> "$tmp"; fi
    continue
  fi
  n_upd=$((n_upd + 1))
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$key" "$v" "$os" "$source" "$(mb "${dl:-}")" "$(mb "${inst:-}")" "$today" >> "$tmp"
  printf '%-14s %-10s %-8s dl=%s inst=%s (%s)\n' "$key" "$v" "$source" "$(mb "${dl:-}")" "$(mb "${inst:-}")" "${found:-}" >&2
done < <(awk '/^[[:space:]]*#/ || !NF { next } { print }' "$SRC")
[[ -f $OUT ]] && awk -F'\t' '/^[[:space:]]*#/ || !NF { next } $4 == "-"' "$OUT" >> "$tmp"   # оценки остаются как были
if (( dry )); then rm -f "$tmp"; else mv "$tmp" "$OUT"; fi
(( ${#miss[@]} )) && printf 'источник не ответил: %s\n' "${miss[*]}" >&2
# ключи каталога, для которых нет ни одного замера (меню берёт оценку — строку sizes.tsv с источником «-»)
nodata=$(awk -F'\t' 'FNR == NR { if (!/^#/ && NF && $4 != "-" && ($5 != "-" || $6 != "-")) have[$1] = 1; next } /^#/ || !NF || $1 ~ /^runner-/ { next } !($1 in have) { printf "%s ", $1 }' "$([[ $dry == 1 ]] && echo /dev/null || echo "$OUT")" "$CAT/packages.tsv")
printf 'нет замера (оценка в sizes.tsv): %s\n' "$nodata" >&2
printf 'updated=%d kept=%d total=%d missing=%d\n' "$n_upd" "$n_kept" "$n_all" "$(wc -w <<<"$nodata")"
exit 0
