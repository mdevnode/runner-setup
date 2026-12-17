#!/usr/bin/env bash
# Детектор стека репозитория: по ссылке находит, какие инструменты нужны проекту (манифесты и файлы CI). Подключается из menu-linux.sh.
# Подробности и решения владельца — data/docs/installer-flow.md, правила — data/catalog/detect.tsv. Отдельного запуска без меню нет (для тестов — tools/tests/detect.test.sh).
#
#   detect_run ССЫЛКА              → печатает JSON (репозиторий, видимость, стеки с версиями, «не распознано», ошибка); код 0 — успех, 1 — ошибка (поле error)
#   detect_report JSON             → одна строка для пользователя («проиндексировано, выбрано X …» или причина неудачи)
#   detect_select JSON             → заменяет выбор меню (SEL, VER_SEL, VER_DEF) найденным; DT_COUNT — сколько пунктов отмечено
#   detect_apply ССЫЛКА [ТОКЕН]    → всё вместе для меню: DT_JSON, DT_MSG; выбор меняется только при успехе
#
# Токен читается только из окружения (RUNNER_API_TOKEN или второй аргумент detect_apply, который кладёт его туда на время вызова):
# в ссылку и командную строку он не попадает, уходит в git через GIT_CONFIG_* (заголовок Authorization только для сервера репозитория),
# в логи, JSON и кеш не пишется. Публичный репозиторий читается без токена: токен отправляется, только если без него доступа нет.
# Переменные для тестов: RS_DETECT_CACHE (каталог кеша), DETECT_TIMEOUT (секунды, 60), DETECT_MAX_FILES (50), DETECT_MAX_BYTES (1 МБ).

[[ $(type -t _t) == function ]] || source "$(dirname "${BASH_SOURCE[0]}")/lang.sh"

DETECT_VER=1                                                # растёт при изменении логики (входит в версию правил)
DETECT_ROOT=${DETECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
DETECT_TTL_OFFLINE=$((30 * 86400))                          # без сети кеш годен 30 дней
DETECT_TTL_PURGE=90                                         # записи старше 90 дней удаляются (дни)

_detect_cache_dir() { printf '%s' "${RS_DETECT_CACHE:-/var/cache/runner-setup/detect}"; }

# Нормализованная ссылка: сервер (строчными) + путь без «.git» и «/» в конце, без схемы и логина: github.com/owner/name
detect_norm_url() {
  if [[ $1 =~ ^[A-Za-z][A-Za-z0-9+.-]*://([^/@]+@)?([^/]+)(/.*)?$ ]]; then
    local h=${BASH_REMATCH[2],,} p=${BASH_REMATCH[3]}; p=${p%/}; p=${p%.git}; printf '%s%s' "$h" "$p"
  else printf '%s' "$1"; fi
}
# Версия правил: хеш detect.tsv, stacks.tsv, versions.tsv и номера логики — правила изменились, запись кеша недействительна
detect_rules_ver() { { cat "$DETECT_ROOT/data/catalog/detect.tsv" "$DETECT_ROOT/data/catalog/stacks.tsv" "$DETECT_ROOT/data/catalog/versions.tsv"; echo "v$DETECT_VER"; } | sha256sum | cut -c1-16; }

# ── git: токен только через окружение дочернего процесса, не в аргументах ──
DG_HDR=''; DG_DIR=''; DG_END=0
_dleft() { local n=$(( DG_END - SECONDS )); (( n < 1 )) && n=0; printf '%s' "$n"; }
_dgit() { # git с запретом вопросов и помощников учётных данных; DG_HDR — заголовок авторизации (задан только при приватном доступе)
  (
    n=${GIT_CONFIG_COUNT:-0}
    if [[ -n $DG_HDR ]]; then
      export "GIT_CONFIG_KEY_$n=http.${DG_BASE}.extraHeader" "GIT_CONFIG_VALUE_$n=$DG_HDR"; n=$((n + 1))
    fi
    export GIT_CONFIG_COUNT=$n GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true GCM_INTERACTIVE=never LC_ALL=C
    [[ -n $DG_DIR ]] && cd "$DG_DIR" || true
    if [[ -n ${DG_T:-} ]]; then exec timeout "$DG_T" git -c credential.helper= "$@"; fi
    exec git -c credential.helper= "$@"
  )
}
_dgit_t() { local l; l=$(_dleft); (( l > 0 )) || return 124; DG_T=$l _dgit "$@" 2>&1; }   # вывод и ошибки вместе, не дольше оставшегося времени

# Последняя непустая строка вывода git без токенов (для сообщения об ошибке: что именно ответил сервер)
DT_DETAIL=''
_ddetail() { printf '%s' "$1" | grep -v '^[[:space:]]*$' | tail -n 1 | sed -E 's/(x-access-token:|Bearer |Basic )[^ @"]+/\1***/g' | cut -c1-160; }
# Код ошибки по тексту git: access | network | nofilter | fetch
_dclass() {
  case $1 in
    *'could not read Username'*|*'Authentication failed'*|*'Invalid username or password'*|*'Access denied'*|*'not found'*|*'error: 40'[134]*|*'Permission denied'*|*'denied to'*|*'Repository not found'*|*'does not exist'*) echo access ;;
    *'Could not resolve'*|*'Failed to connect'*|*'Connection timed out'*|*'Connection refused'*|*'Connection reset'*|*'Network is unreachable'*|*'SSL'*|*'unable to access'*|*'Operation timed out'*) echo network ;;
    *'filtering not recognized'*|*'does not support filter'*|*'filter'*'not supported'*) echo nofilter ;;
    *'mismatched algorithms'*) echo hash ;;
    *) echo fetch ;;
  esac
}

# ── правила ──
declare -A DT_OPTS=()
DT_STACKLIST=''
_detect_load() {
  local l o k n
  DT_R_MATCH=() DT_R_STACK=() DT_R_RE=() DT_R_MODE=() DT_STACKLIST=' ' DT_OPTS=()
  while IFS= read -r l; do
    [[ -z $l || $l == \#* ]] && continue
    IFS=$'\t' read -r o k _ <<<"$l"
    [[ $o == linux ]] && DT_STACKLIST+="$k "
  done < "$DETECT_ROOT/data/catalog/stacks.tsv"
  while IFS= read -r l; do
    [[ -z $l || $l == \#* ]] && continue
    IFS=$'\t' read -r k _ _ _ o _ <<<"$l"; DT_OPTS[$k]=$o
  done < "$DETECT_ROOT/data/catalog/versions.tsv"
  while IFS=$'\t' read -r o k n m; do
    [[ -z $o || $o == \#* ]] && continue
    [[ $DT_STACKLIST == *" $k "* ]] || continue
    DT_R_MATCH+=("$o"); DT_R_STACK+=("$k"); DT_R_RE+=("$n"); DT_R_MODE+=("$m")
  done < "$DETECT_ROOT/data/catalog/detect.tsv"
}
# Версия из текста в каталоге: «3.12.4» → «3.12», «20.11» → «20», «1.8» (JDK) → «8»; код 1 — не из каталога
_dnorm() {
  local k=$1 t=${2//_/.} c opts
  opts=" ${DT_OPTS[$k]:-} "
  [[ $k == jdks && $t == 1.* ]] && t=${t#1.}
  c=$t
  while :; do
    [[ $opts == *" $c "* ]] && { printf '%s' "$c"; return 0; }
    [[ $c != *.* && $opts == *" $c.0 "* ]] && { printf '%s.0' "$c"; return 0; }
    [[ $c == *.* ]] || break
    c=${c%.*}
  done
  return 1
}
# Подходит ли путь под одну из масок «м1|м2» (без «/» в маске — по имени файла); регистр не важен (nocasematch включает detect_run)
_dmatch() {
  local g path=$2 gs
  IFS='|' read -ra gs <<<"$1"
  for g in "${gs[@]}"; do
    if [[ $g == */* ]]; then [[ $path == $g ]] && return 0
    else [[ ${path##*/} == $g ]] && return 0; fi
  done
  return 1
}

declare -A ST_SRC=() ST_VERS=()
DT_UNKNOWN=()
_dmark() { [[ -n ${ST_SRC[$1]:-} ]] || ST_SRC[$1]=$2; }
_dadd_ver() { # стек текст-версии
  local k=$1 t=$2 v u
  if v=$(_dnorm "$k" "$t"); then [[ " ${ST_VERS[$k]:-} " == *" $v "* ]] || ST_VERS[$k]+="$v "
  else u="$k ${t//_/.}"; local x; for x in "${DT_UNKNOWN[@]}"; do [[ $x == "$u" ]] && return 0; done; DT_UNKNOWN+=("$u"); fi
  return 0
}
_dtokens() { # стек текст режим: числа из захваченного текста (first — первое, all — все)
  local k=$1 s=$2 mode=$3 re='([0-9]+([._][0-9]+)*)'
  while [[ $s =~ $re ]]; do
    _dadd_ver "$k" "${BASH_REMATCH[1]}"
    [[ $mode == first ]] && break
    s=${s#*"${BASH_REMATCH[1]}"}
  done
  return 0
}

# ── JSON ──
_detect_json() { # репозиторий видимость ошибка → JSON (стеки и «не распознано» из ST_* / DT_UNKNOWN)
  local k rows='' unk='' v vers
  for k in $DT_STACKLIST; do
    [[ -n ${ST_SRC[$k]:-} ]] || continue
    vers=$(printf '%s\n' ${ST_VERS[$k]:-} | sort -V | tr '\n' ' '); vers=${vers% }
    rows+="$k"$'\t'"${ST_SRC[$k]}"$'\t'"$vers"$'\t'"${vers##* }"$'\n'
  done
  for v in "${DT_UNKNOWN[@]}"; do unk+="$v"$'\n'; done
  jq -cn --arg repo "$1" --arg vis "$2" --arg err "$3" --arg rows "$rows" --arg unk "$unk" --arg det "$DT_DETAIL" '{
    repo: $repo, visibility: $vis,
    stacks: ($rows | split("\n") | map(select(length > 0) | split("\t") | {key: .[0], versions: (.[2] | split(" ") | map(select(length > 0))), source: .[1]} + (if .[3] != "" then {default: .[3]} else {} end))),
    unknown: ($unk | split("\n") | map(select(length > 0))),
    error: (if $err == "" then null else $err end), cached: false} + (if $err != "" and $det != "" then {detail: $det} else {} end)'
}
_detect_fail() { # КОД ссылка → JSON с ошибкой, код 1
  ST_SRC=() ST_VERS=() DT_UNKNOWN=()
  _detect_json "$2" "" "$1"; return 1
}

# ── кеш ──
_detect_cache_file() { printf '%s/%s.json' "$(_detect_cache_dir)" "$(printf '%s' "$1" | sha256sum | cut -c1-40)"; }
_detect_cache_put() { # норм-ссылка sha правила видимость результат
  local d f; d=$(_detect_cache_dir); f=$(_detect_cache_file "$1")
  install -d -m 0700 "$d" 2>/dev/null || return 0
  jq -cn --arg repo "$1" --arg sha "$2" --arg rules "$3" --arg vis "$4" --argjson result "$5" --argjson t "$(date +%s)" \
    '{repo: $repo, sha: $sha, rules: $rules, visibility: $vis, checked: $t, result: $result}' > "$f.tmp.$$" 2>/dev/null && chmod 0600 "$f.tmp.$$" && mv -f "$f.tmp.$$" "$f" 2>/dev/null || rm -f "$f.tmp.$$" 2>/dev/null
  return 0
}
_detect_purge() { local d; d=$(_detect_cache_dir); [[ -d $d ]] && find "$d" -maxdepth 1 -name '*.json' -mtime "+$DETECT_TTL_PURGE" -delete 2>/dev/null; return 0; }

# ── основной проход ──
# Способ: git init → remote add → fetch --depth 1 --filter=blob:none HEAD → ls-tree -r (без -l: размеры в частичном клоне подтянули бы все файлы) →
# выбор манифестов и CI по правилам → один fetch этих файлов по SHA → cat-file. Полный клон не делается.
detect_run() {
  local nc rc; nc=$(shopt -p nocasematch); shopt -s nocasematch
  _detect_main "$@"; rc=$?
  eval "$nc"
  return $rc
}
_detect_main() {
  local url=$1 norm sha='' vis='' rules cf cached out rc err tmp
  DT_DETAIL=''
  command -v git >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || { _detect_fail tools "$url"; return; }
  norm=$(detect_norm_url "$url")
  DG_END=$(( SECONDS + ${DETECT_TIMEOUT:-60} ))
  DG_BASE=${url%%://*}://${norm%%/*}/; DG_HDR=''; DG_DIR=''
  _detect_load; rules=$(detect_rules_ver); cf=$(_detect_cache_file "$norm")
  _detect_purge

  # 1. Доступ и SHA вершины без скачивания: сначала без токена (публичный), токен — только если иначе нет доступа
  out=$(_dgit_t ls-remote "$url" HEAD); rc=$?
  if (( rc == 0 )); then vis=public
  else
    err=$(_dclass "$out"); (( rc == 124 )) && err=timeout; DT_DETAIL=$(_ddetail "$out")
    if [[ $err == access && -n ${RUNNER_API_TOKEN:-} ]]; then
      DG_HDR="Authorization: Basic $(printf 'x-access-token:%s' "$RUNNER_API_TOKEN" | base64 -w0)"
      out=$(_dgit_t ls-remote "$url" HEAD); rc=$?
      if (( rc == 0 )); then vis=private; else err=$(_dclass "$out"); (( rc == 124 )) && err=timeout; DT_DETAIL=$(_ddetail "$out"); DG_HDR=''; fi
    fi
  fi
  if [[ -z $vis ]]; then
    # Сети нет: запись кеша не старше 30 дней (доступ не подтверждён, но запись хранится только у администратора этого хоста)
    if [[ $err == network && -r $cf ]] && cached=$(jq -c --arg r "$rules" --argjson now "$(date +%s)" --argjson ttl "$DETECT_TTL_OFFLINE" \
        'select(.rules == $r and ($now - .checked) <= $ttl) | .result + {cached: true, offline: true}' "$cf" 2>/dev/null) && [[ -n $cached ]]; then
      printf '%s\n' "$cached"; return 0
    fi
    _detect_fail "$err" "$norm"; return
  fi
  sha=$(awk '$2 == "HEAD" { print $1; exit }' <<<"$out")
  [[ -n $sha ]] || { ST_SRC=() ST_VERS=() DT_UNKNOWN=(); _detect_json "$norm" "$vis" ""; return 0; }   # пустой репозиторий

  # 2. Кеш: тот же SHA и те же правила — клон не нужен
  if [[ -r $cf ]] && cached=$(jq -c --arg s "$sha" --arg r "$rules" 'select(.sha == $s and .rules == $r) | .result + {cached: true}' "$cf" 2>/dev/null) && [[ -n $cached ]]; then
    jq -c --argjson t "$(date +%s)" '.checked = $t' "$cf" > "$cf.tmp.$$" 2>/dev/null && chmod 0600 "$cf.tmp.$$" && mv -f "$cf.tmp.$$" "$cf" 2>/dev/null || rm -f "$cf.tmp.$$" 2>/dev/null
    printf '%s\n' "$cached"; return 0
  fi

  # 3. Лёгкий частичный fetch во временный каталог
  tmp=$(mktemp -d) || { _detect_fail fetch "$norm"; return; }
  DG_DIR=$tmp
  _detect_scan "$url" "$tmp" "$vis" "$sha"; rc=$?
  DG_DIR=''; rm -rf "$tmp"
  if (( rc != 0 )); then _detect_fail "$DT_ERR" "$norm"; return; fi
  out=$(_detect_json "$norm" "$vis" "")
  _detect_cache_put "$norm" "$sha" "$rules" "$vis" "$out"
  printf '%s\n' "$out"
}

# Формат объектов временного репозитория берётся из длины SHA вершины (40 — sha1, 64 — sha256). Если git всё же сообщил
# «mismatched algorithms», каталог очищается и fetch повторяется с другим форматом (один раз; $5 — формат повтора).
_detect_scan() { # url tmp vis sha [формат] → 0; при ошибке DT_ERR = access | network | nofilter | timeout | hash | fetch
  local url=$1 tmp=$2 pid fmt=${5:-}  errf="$2/.fetch.err" line i n k oid path depth rec sel=() soids=() max=${DETECT_MAX_FILES:-50} cap=${DETECT_MAX_BYTES:-1048576}
  local -a lp lo
  ST_SRC=() ST_VERS=() DT_UNKNOWN=() DT_ERR=fetch
  [[ -n $fmt ]] || { fmt=sha1; (( ${#4} == 64 )) && { fmt=sha256; _dlog "репозиторий использует SHA-256, временный репозиторий создан с SHA-256"; }; }
  _dgit init -q --object-format="$fmt" >/dev/null 2>&1 || return 1
  _dgit remote add origin "$url" >/dev/null 2>&1 || return 1
  : > "$errf"
  _dgit fetch --quiet --depth 1 --filter=blob:none --no-tags origin HEAD 2>"$errf" >/dev/null & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if grep -q 'filtering not recognized\|does not support filter' "$errf" 2>/dev/null; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; DT_ERR=nofilter; return 1; fi
    if (( $(_dleft) <= 0 )); then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; DT_ERR=timeout; return 1; fi
    sleep 0.1
  done
  wait "$pid" || {
    DT_ERR=$(_dclass "$(cat "$errf" 2>/dev/null)"); DT_DETAIL=$(_ddetail "$(cat "$errf" 2>/dev/null)")
    if [[ $DT_ERR == hash && -z ${5:-} ]]; then   # формат угадан неверно: повтор с другим
      local other=sha256; [[ $fmt == sha256 ]] && other=sha1
      _dlog "формат объектов $fmt не подошёл (${DT_DETAIL}), повторяем с $other"
      rm -rf "$tmp"/.git "$tmp"/* 2>/dev/null; _detect_scan "$url" "$tmp" "$3" "$4" "$other"; return $?
    fi
    return 1
  }
  grep -q 'filtering not recognized\|does not support filter' "$errf" 2>/dev/null && { DT_ERR=nofilter; return 1; }

  # Список путей (без размеров: ls-tree -l в частичном клоне скачал бы все файлы), сначала мелкие каталоги
  lp=() lo=()
  while IFS=$'\t' read -r depth path oid; do lp+=("$path"); lo+=("$oid"); done < <(
    _dgit ls-tree -r -z FETCH_HEAD 2>/dev/null | tr '\0\n' '\n\001' | awk -F'\t' '
      { split($1, m, " "); if (m[2] != "blob" || index($2, "\001") > 0) next; p = $2; d = gsub(/\//, "/", p); printf "%d\t%s\t%s\n", d, $2, m[3] }' | sort -s -n -k1,1)
  (( ${#lp[@]} )) || return 0
  local -a rule_of_file=()
  for (( i = 0; i < ${#lp[@]}; i++ )); do
    (( i % 2000 == 1999 && $(_dleft) <= 0 )) && { DT_ERR=timeout; return 1; }
    local rr=() j
    for j in "${!DT_R_MATCH[@]}"; do
      _dmatch "${DT_R_MATCH[j]}" "${lp[i]}" || continue
      if [[ ${DT_R_RE[j]} == - ]]; then _dmark "${DT_R_STACK[j]}" "${lp[i]}"; else rr+=("$j"); fi
    done
    if (( ${#rr[@]} && ${#sel[@]} < max )); then sel+=("$i"); rule_of_file[i]="${rr[*]}"; soids+=("${lo[i]}"); fi
  done
  (( ${#sel[@]} )) || return 0

  # Только выбранные файлы: один запрос по SHA, затем чтение с ограничением размера
  printf '%s\n' "${soids[@]}" | _dgit fetch --quiet --no-tags --no-write-fetch-head --recurse-submodules=no --filter=blob:none --stdin --refmap= origin >/dev/null 2>&1
  local sz
  for i in "${sel[@]}"; do
    (( $(_dleft) > 0 )) || { DT_ERR=timeout; return 1; }
    sz=$(_dgit cat-file -s "${lo[i]}" 2>/dev/null) || continue
    (( sz <= cap )) || continue
    _detect_read_file "${lp[i]}" "${rule_of_file[i]}" < <(_dgit cat-file blob "${lo[i]}" 2>/dev/null)
  done
  return 0
}

_detect_read_file() { # путь «номера правил» < содержимое
  local path=$1 ids=($2) line j done_first=() mm
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    for j in "${ids[@]}"; do
      [[ ${DT_R_MODE[j]} == first && -n ${done_first[j]:-} ]] && continue
      if [[ $line =~ ${DT_R_RE[j]} ]]; then
        mm=${BASH_REMATCH[1]}
        _dmark "${DT_R_STACK[j]}" "$path"
        _dtokens "${DT_R_STACK[j]}" "$mm" "${DT_R_MODE[j]}"
        done_first[j]=1
      fi
    done
  done
  return 0
}

# ── вывод для меню ──
# Одна строка: «Проиндексировано, выбрано N инструментов (из кеша). Не распознано: node 12».
detect_why() { # json → причина ошибки человеческим языком (пусто, если ошибки нет)
  local json=$1 err det
  err=$(jq -r '.error // empty' <<<"$json" 2>/dev/null)
  [[ -n $err ]] || return 0
  case $err in
    access) err=$(_t detect.err_access) ;; network) err=$(_t detect.err_network) ;; nofilter) err=$(_t detect.err_nofilter) ;;
    timeout) err=$(_t detect.err_timeout) ;; hash) err=$(_t detect.err_hash) ;; tools) err=$(_t detect.err_tools) ;; *) err=$(_t detect.err_fetch) ;;
  esac
  det=$(jq -r '.detail // empty' <<<"$json" 2>/dev/null)
  [[ -n $det ]] && err+=" (git: $det)"
  printf '%s' "$err"
}
detect_report() {
  local json=$1 err n=${2:-} cached unk
  err=$(detect_why "$json")
  if [[ -n $err ]]; then
    _t detect.fail "$err"; return 0
  fi
  [[ -n $n ]] || n=$(jq '.stacks | length' <<<"$json")
  cached=$(jq -r 'if .cached then (if .offline then "off" else "yes" end) else "" end' <<<"$json")
  printf '%s' "$(_t detect.done "$n")"
  case $cached in yes) printf ' %s' "$(_t detect.cached)" ;; off) printf ' %s' "$(_t detect.cached_offline)" ;; esac
  if (( ${#DT_UNK_TXT[@]} )); then unk=${DT_UNK_TXT[0]}; local x; for x in "${DT_UNK_TXT[@]:1}"; do unk+=", $x"; done
  else unk=$(jq -r '.unknown | join(", ")' <<<"$json"); fi
  [[ -n $unk ]] && printf ' %s' "$(_t detect.unknown "$unk")"
  return 0
}

# Заменяет выбор найденным: все пункты снимаются, найденные отмечаются; у стеков с версиями — найденные версии, по умолчанию старшая.
# Нужны объявленные меню SEL, STACK_KEYS и (для версий) VER_OPTS, VER_SEL, VER_DEF. Базовая группа вне SEL и остаётся включённой.
# Версия вне каталога: ближайшая из каталога (для стека с мажорными версиями — в пределах двух мажорных, для «мажор.минор» — в пределах двух
# минорных при том же мажорном; при равенстве — старшая), иначе рекомендуемая (версия по умолчанию меню, а без неё — старшая из каталога).
#   detect_suggest КЛЮЧ ТЕКСТ СПИСОК_КАТАЛОГА [ПО_УМОЛЧАНИЮ] → «nearest ВЕРСИЯ» или «recommended ВЕРСИЯ»; код 1 — у стека нет каталога
detect_suggest() {
  local k=$1 t=${2//_/.} opts=$3 def=${4:-} o maj min om on d best='' bestd=999999 two=0 re='^[0-9]+$' last=''
  [[ -n ${opts// /} && $opts != - ]] || return 1
  [[ $k == jdks && $t == 1.* ]] && t=${t#1.}
  for o in $opts; do [[ $o == *.* && ${o#*.} != 0* ]] && two=1; done
  maj=${t%%.*}; min=0; [[ $t == *.* ]] && { min=${t#*.}; min=${min%%.*}; }
  if [[ $maj =~ $re && $min =~ $re ]]; then
    for o in $(printf '%s\n' $opts | sort -V); do
      om=${o%%.*}; on=0; [[ $o == *.* ]] && { on=${o#*.}; on=${on%%.*}; }
      if (( two )); then (( om == maj )) || continue; d=$(( on > min ? on - min : min - on )); (( d <= 2 )) || continue
      else d=$(( om > maj ? om - maj : maj - om )); (( d <= 2 )) || continue; fi
      (( d <= bestd )) && { bestd=$d; best=$o; }
    done
    [[ -n $best ]] && { printf 'nearest %s' "$best"; return 0; }
  fi
  if [[ -z $def || $def == - ]]; then def=$(printf '%s\n' $opts | sort -V | tail -n 1); fi
  printf 'recommended %s' "$def"
}
DT_UNK_TXT=()   # «не распознано» с пояснением, что выбрано вместо (заполняет detect_select, читает detect_report)
detect_select() {
  local json=$1 k key vers def u t sug picked kind
  declare -A found=() fv=() fd=()
  DT_UNK_TXT=()
  while IFS='|' read -r key vers def; do
    [[ -n $key ]] || continue; found[$key]=1; fv[$key]=$vers; fd[$key]=$def
  done < <(jq -r '.stacks[] | [.key, (.versions | join(" ")), (.default // "")] | join("|")' <<<"$json")
  # версии вне каталога: вместо потерянных — ближайшие из каталога или рекомендуемая
  while IFS= read -r u; do
    [[ -n $u ]] || continue
    key=${u%% *}; t=${u#* }; DT_UNK_TXT+=("$u")
    [[ -n ${found[$key]:-} && -n ${VER_OPTS[$key]:-} ]] || continue
    sug=$(detect_suggest "$key" "$t" "${VER_OPTS[$key]}" "${VER_DEF[$key]:-}") || continue
    kind=${sug%% *}; picked=${sug#* }
    [[ " ${fv[$key]} " == *" $picked "* ]] || fv[$key]=$(printf '%s\n' ${fv[$key]} "$picked" | sort -V | tr '\n' ' ')
    fv[$key]=${fv[$key]% }
    [[ -n ${fd[$key]} ]] || fd[$key]=$(printf '%s\n' ${fv[$key]} | sort -V | tail -n 1)
    if [[ $kind == nearest ]]; then DT_UNK_TXT[-1]=$(_t detect.sugg_nearest "$u" "$picked"); else DT_UNK_TXT[-1]=$(_t detect.sugg_recommended "$u" "$picked"); fi
  done < <(jq -r '.unknown[]?' <<<"$json")
  DT_COUNT=0
  for k in "${STACK_KEYS[@]}"; do
    if [[ -n ${found[$k]:-} ]]; then
      SEL[$k]=1; DT_COUNT=$((DT_COUNT + 1))
      if [[ -n ${VER_OPTS[$k]:-} ]]; then
        if [[ -n ${fv[$k]} ]]; then VER_SEL[$k]=${fv[$k]}; [[ $k == dotnetall ]] || VER_DEF[$k]=${fd[$k]}
        elif [[ $k != dotnetall && -n ${VER_DEF[$k]:-} && ${VER_DEF[$k]} != - ]]; then VER_SEL[$k]=${VER_DEF[$k]}; fi
      fi
    else SEL[$k]=0; fi
  done
  return 0
}

DT_JSON='' DT_MSG='' DT_COUNT=0 DT_TOKEN=''   # DT_TOKEN — токен из меню индексации (в памяти меню; предлагается на шаге доступа к репозиторию)
detect_apply() { # ссылка [токен] — выбор меняется только при успехе; DT_MSG — итоговая строка
  local url=$1 tok=${2:-${RUNNER_API_TOKEN:-}} rc
  DT_JSON=$(RUNNER_API_TOKEN=$tok detect_run "$url"); rc=$?
  DT_COUNT=0 DT_UNK_TXT=()
  (( rc == 0 )) && detect_select "$DT_JSON"
  DT_MSG=$(detect_report "$DT_JSON" "$DT_COUNT")
  return 0
}

# Несколько репозиториев сразу (выбор галочками): стеки и версии объединяются, «не распознано» — тоже; не прочитавшиеся репозитории считаются в DT_FAILED.
#   detect_merge JSON...  → один JSON (как у detect_run)
detect_merge() {
  jq -sc '{repo: (map(.repo) | join(", ")), visibility: "", stacks: ([.[].stacks[]] | group_by(.key) | map({key: .[0].key, versions: ([.[].versions[]] | unique | sort_by(split(".") | map(tonumber? // 0))), source: .[0].source} | . + (if (.versions | length) > 0 then {default: .versions[-1]} else {} end))), unknown: ([.[].unknown[]] | unique), error: null, cached: (all(.[]; .cached // false))}' < <(printf '%s\n' "$@")
}
DT_FAILED=0
# Запись об индексации в общий лог установки (без токена): что искали, ответ площадки, итог.
_dlog() { declare -F _log_init >/dev/null || return 0; _log_init; printf '%s detect: %s\n' "$(date +%F\ %T)" "$*" >> "$RS_LOG" 2>/dev/null || true; }
detect_apply_many() { # токен ссылка...
  local tok=$1 u js rc first='' ok=(); shift
  DT_COUNT=0 DT_UNK_TXT=() DT_FAILED=0
  for u in "$@"; do
    js=$(RUNNER_API_TOKEN=$tok detect_run "$u"); rc=$?
    _dlog "repo=$u rc=$rc token=$([[ -n $tok ]] && echo yes || echo no) result=$(printf '%s' "$js" | tr '\n' ' ' | cut -c1-600)"
    if (( rc == 0 )); then ok+=("$js"); else DT_FAILED=$((DT_FAILED + 1)); [[ -n $first ]] || first=$js; fi
  done
  if (( ${#ok[@]} == 0 )); then DT_JSON=$first
  elif (( ${#ok[@]} == 1 )); then DT_JSON=${ok[0]}
  else DT_JSON=$(detect_merge "${ok[@]}"); fi
  (( ${#ok[@]} )) && detect_select "$DT_JSON"
  DT_MSG=$(detect_report "$DT_JSON" "$DT_COUNT")
  (( DT_FAILED && ${#ok[@]} )) && DT_MSG+=" $(_t detect.partial "$DT_FAILED")"
  local d; for d in "${DT_DIAG[@]}"; do _dlog "list: $d"; done
  _dlog "итог: $DT_MSG"
  return 0
}

# Список доступных репозиториев для меню: DT_LIST — строки «сервис:автор/репозиторий<TAB>ссылка».
#   detect_list ПЛОЩАДКА СЕРВЕР ПУТЬ ВИД(repo|org) ССЫЛКА [ТОКЕН]
# Репозиторий: сама ссылка, если она читается (публичная — без токена, приватная — с токеном; git ls-remote). Организация или группа:
# её репозитории через API площадки (токен — из stdin curl, не из командной строки; для публичной организации токен не нужен).
# С токеном дополнительно читаются ВСЕ репозитории, доступные по нему (GitHub и Gitea /user/repos, GitLab /projects?membership=true), без фильтра по владельцу;
# ссылка на репозиторий — отдельный пункт current («текущий репозиторий») и первая в списке; остальные помечены видимостью: private (закрытый или internal) или public, приватные идут первыми. DT_LIST — «пункт<TAB>ссылка<TAB>видимость».
# Страницы читаются, пока они не пусты (до 5, то есть не больше 500 репозиториев на запрос).
# Диагностика без токена: DT_DIAG — по строке на запрос («GET адрес без параметров: HTTP код, N»), DT_LIST_ERR — auth (401/403), net (нет ответа) или none.
DT_LIST=() DT_DIAG=() DT_LIST_ERR=none DT_TOK_STATE=none DL_TOK='' DL_BODY='' DL_CODE=000
_dl_get() { # URL → DL_BODY, DL_CODE (токен — из DL_TOK через stdin curl)
  local f; f=$(mktemp) || { DL_CODE=000; DL_BODY=''; return; }
  if [[ -n $DL_TOK ]]; then
    DL_CODE=$(printf 'header = "Authorization: Bearer %s"\n' "$DL_TOK" | curl -sS -K - -o "$f" -w '%{http_code}' -H 'Accept: application/json' -H 'User-Agent: runner-setup' --max-time 20 "$1" 2>/dev/null)
  else
    DL_CODE=$(curl -sS -o "$f" -w '%{http_code}' -H 'Accept: application/json' -H 'User-Agent: runner-setup' --max-time 20 "$1" 2>/dev/null)
  fi
  [[ $DL_CODE =~ ^[0-9]{3}$ ]] || DL_CODE=000
  DL_BODY=$(<"$f"); rm -f "$f"
}
_dl_pages() { # URL [владелец-для-фильтра] [тип-владельца-по-умолчанию: user|org] → строки «имя<TAB>видимость<TAB>тип» в DL_NAMES; DL_FIRST — код первой страницы; запросы — в DT_DIAG (журнал)
  local u=$1 own=${2:-} hint=${3:-} pg n sep='?' c; DL_FIRST=000
  [[ $u == *\?* ]] && sep='&'
  for pg in 1 2 3 4 5; do
    _dl_get "$u${sep}page=$pg"
    n=$(jq -r --arg o "$own" --arg h "$hint" '.[]? | select($o == "" or ((.owner.login // "") | ascii_downcase) == ($o | ascii_downcase)) | ((.full_name // .path_with_namespace // empty) + "\t" + (if (.private == true) or ((.visibility // "") == "private") or ((.visibility // "") == "internal") then "private" else "public" end) + "\t" + (((.owner.type // .namespace.kind // "") | ascii_downcase) as $k | if $k == "user" then "user" elif $k == "" then (if $h == "" then "-" else $h end) else "org" end))' <<<"$DL_BODY" 2>/dev/null)
    c=0; [[ -n $n ]] && c=$(grep -c . <<<"$n")
    DT_DIAG+=("GET ${u%%\?*} page=$pg: HTTP $DL_CODE, $c"); [[ $pg == 1 ]] && DL_FIRST=$DL_CODE
    [[ $DL_CODE == 401 || $DL_CODE == 403 ]] && DT_LIST_ERR=auth
    [[ $DL_CODE == 000 && $DT_LIST_ERR == none ]] && DT_LIST_ERR=net
    [[ $DL_CODE == 200 && -n $n ]] || break
    DL_NAMES+=$'\n'"$n"
  done
}
# Проверка токена («Проверить»): запрос текущего пользователя. 0 — токен принят (DT_TOK_USER — имя), иначе DT_TOK_CODE — код HTTP (000 — нет ответа).
DT_TOK_USER='' DT_TOK_CODE=000
detect_token_check() { # ПЛОЩАДКА СЕРВЕР ТОКЕН
  local u
  case $1 in
    github) u=$([[ ${2#*://} == github.com ]] && echo https://api.github.com/user || echo "$2/api/v3/user") ;;
    gitlab) u="$2/api/v4/user" ;;
    *) u="$2/api/v1/user" ;;
  esac
  DT_TOK_USER=''; DL_TOK=$3
  command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || { DT_TOK_CODE=000; return 1; }
  _dl_get "$u"; DT_TOK_CODE=$DL_CODE
  [[ $DL_CODE == 200 ]] || return 1
  DT_TOK_USER=$(jq -r '.login // .username // empty' <<<"$DL_BODY" 2>/dev/null)
  return 0
}
# Поле токена пустое — ищется только публичное (git ls-remote без токена, API без токена). Токен введён — он сначала проверяется;
# не прошёл проверку — ничего не ищется (публичный поиск не запускается), DT_LIST_ERR=token.
detect_list() {
  local plat=$1 srv=$2 path=$3 kind=$4 url=$5 b out
  DL_TOK=${6:-}; DL_NAMES=''
  DT_LIST=() DT_DIAG=() DT_LIST_ERR=none DT_TOK_STATE=none DT_SUMMARY=() DT_ORG_CODE=000
  if [[ -n $DL_TOK ]]; then
    if detect_token_check "$plat" "$srv" "$DL_TOK"; then DT_TOK_STATE=ok; DT_DIAG+=("token: yes, проверка: HTTP 200 (${DT_TOK_USER:-?})")
    else DT_TOK_STATE=bad; DT_LIST_ERR=token; DT_DIAG+=("token: yes, проверка: HTTP $DT_TOK_CODE"); return 0; fi
  else DT_DIAG+=("token: no (поиск только публичных)"); fi
  DG_END=$(( SECONDS + 30 )); DG_HDR=''; DG_DIR=''; DG_BASE=${srv%%://*}://${srv#*://}/
  if [[ $kind != org ]]; then
    command -v git >/dev/null 2>&1 || return 0
    if out=$(_dgit_t ls-remote "$url" HEAD); then DT_DIAG+=("git ls-remote без токена: ok"); DL_NAMES=$path$'\tcurrent\t-\tpublic'
    else
      DT_DIAG+=("git ls-remote без токена: нет доступа")
      if [[ -z $DL_TOK ]]; then DT_LIST_ERR=auth; return 0; fi
      DG_HDR="Authorization: Basic $(printf 'x-access-token:%s' "$DL_TOK" | base64 -w0)"
      # ссылка закрыта и с токеном недоступна — остальные репозитории токена всё равно показываются
      if out=$(_dgit_t ls-remote "$url" HEAD); then DT_DIAG+=("git ls-remote с токеном: ok"); DL_NAMES=$path$'\tcurrent\t-\tprivate'
      else DT_DIAG+=("git ls-remote с токеном: нет доступа"); fi
    fi
    if [[ -z $DL_TOK ]]; then _dl_finish "$plat" "$srv" "$path" "$kind"; return 0; fi
  fi
  command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || { DT_DIAG+=("нет curl или jq"); _dl_finish "$plat" "$srv" "$path" "$kind"; return 0; }
  case $plat in
    github) b=$([[ ${srv#*://} == github.com ]] && echo https://api.github.com || echo "$srv/api/v3")
            [[ $kind != org ]] || { _dl_pages "$b/orgs/$path/repos?per_page=100"; DT_ORG_CODE=$DL_FIRST
              [[ -n $DL_NAMES ]] || _dl_pages "$b/users/$path/repos?per_page=100"; }
            [[ -z $DL_TOK ]] || _dl_pages "$b/user/repos?visibility=all&affiliation=owner,collaborator,organization_member&per_page=100" ;;
    gitlab) [[ $kind != org ]] || { _dl_pages "$srv/api/v4/groups/${path//\//%2F}/projects?include_subgroups=true&per_page=100" '' org; DT_ORG_CODE=$DL_FIRST; }
            [[ -z $DL_TOK ]] || _dl_pages "$srv/api/v4/projects?membership=true&per_page=100" ;;
    gitea)  [[ $kind != org ]] || { _dl_pages "$srv/api/v1/orgs/$path/repos?limit=50" '' org; DT_ORG_CODE=$DL_FIRST; }
            [[ -z $DL_TOK ]] || _dl_pages "$srv/api/v1/user/repos?limit=50" ;;
  esac
  _dl_finish "$plat" "$srv" "$path" "$kind"
  return 0
}
_dl_finish() { # ПЛОЩАДКА СЕРВЕР ПУТЬ ВИД: DL_NAMES («имя<TAB>видимость<TAB>тип<TAB>настоящая видимость») → DT_LIST «пункт<TAB>ссылка<TAB>видимость<TAB>тип<TAB>настоящая видимость», сначала приватные
  local n v kd rv names o; declare -A okind=()
  names=$(printf '%s\n' "$DL_NAMES" | grep .)
  while IFS=$'\t' read -r n v kd rv; do [[ -n $n && $kd != - && -n $kd ]] && okind[${n%%/*}]=$kd; done <<<"${names,,}"
  names=$(printf '%s\n' "$names" | sort -u -f -t$'\t' -k1,1 | sort -t$'\t' -k2,2 -k1,1)
  [[ -n $names ]] && DT_LIST_ERR=none
  while IFS=$'\t' read -r n v kd rv; do
    [[ -n $n ]] || continue
    o=${n%%/*}; o=${o,,}
    if [[ -z $kd || $kd == - ]]; then
      if [[ $4 == org && $o == "$(printf '%s' "${3##*/}" | tr '[:upper:]' '[:lower:]')" ]]; then kd=org; else kd=${okind[$o]:-user}; fi
    fi
    DT_LIST+=("$1:$n"$'\t'"$2/$n"$'\t'"$v"$'\t'"$kd"$'\t'"${rv:-$v}")
  done <<<"$names"
  _dl_summary "$3" "$4"
}
# Человеческий разбор ответа для меню (DT_SUMMARY, по строке на мысль); сырые коды HTTP остаются только в DT_DIAG (для журнала)
DT_SUMMARY=() DT_ORG_CODE=000
_dl_summary() { # путь вид
  local path=$1 kind=$2 e np=0 nu=0 n=${#DT_LIST[@]} norg=0 x po
  DT_SUMMARY=()
  [[ $DT_TOK_STATE == ok ]] && DT_SUMMARY+=("$(_t detect.sum_token "${DT_TOK_USER:-?}")")
  for e in "${DT_LIST[@]}"; do
    if [[ ${e##*$'\t'} == private ]]; then np=$((np + 1)); else nu=$((nu + 1)); fi
    x=${e%%$'\t'*}; x=${x#*:}; x=${x%%/*}; po=${path##*/}; [[ ${x,,} == "${po,,}" ]] && norg=$((norg + 1))
  done
  (( n )) && DT_SUMMARY+=("$(_t detect.sum_found "$n" "$np" "$nu")")
  if [[ $kind == org && -n $DL_TOK ]]; then
    if (( norg )); then DT_SUMMARY+=("$(_t detect.sum_org "${path##*/}" "$norg")")
    elif [[ $DT_ORG_CODE == 401 || $DT_ORG_CODE == 403 ]]; then DT_SUMMARY+=("$(_t detect.sum_org_denied "${path##*/}")")
    else DT_SUMMARY+=("$(_t detect.sum_org_empty "${path##*/}")"); fi
  fi
}
