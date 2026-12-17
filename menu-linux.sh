#!/usr/bin/env bash
# Интерактивное меню-мастер: площадка -> пользователь -> инструменты -> регистрация -> запуск.
# Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются только после подтверждения.
# В интерактивном терминале (не меньше 70x40) меню работает как полноэкранный TUI: стрелки, чекбоксы, формы, скрытый ввод
# секретов, живой экран хода установки. Иначе — прежний режим «вопрос — ответ» (его же включает RUNNER_PLAIN=1;
# RUNNER_NONINTERACTIVE=1 тоже отключает TUI).
# Использование: sudo ./menu-linux.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/linux   # скрипты лежат в linux/ рядом с этим меню
source "$DIR/common.sh"
source "$DIR/tui.sh"
source "$DIR/detect.sh"   # определение стека по репозиторию (детектор), data/docs/installer-flow.md
require_root

# Ошибка во время TUI: сначала вернуть обычный экран, иначе сообщение пропадёт вместе с ним
eval "_common_$(declare -f die)"
die() { tui_stop; _common_die "$@"; }
TUI=0; tui_available && TUI=1
trap 'pg_abort; tui_stop' EXIT
trap 'exit 130' INT   # сообщение «Прервано.» печатает проход главного цикла (внизу файла)
TUI_APP="RUNNER SETUP · Linux"

# ───────────────────────── язык интерфейса / UI language ─────────────────────────
# MENU_LANG=КОД (ru, en … — файл data/lang/КОД.lang) пропускает вопрос о языке. Список языков — файлы data/lang/*.lang (lang_list).
UI_LANG=${MENU_LANG:-}
choose_language() {
  local langs=() codes=() i l
  mapfile -t langs < <(lang_list)
  for l in "${langs[@]}"; do codes+=("${l%%|*}"); done
  if [[ -z $UI_LANG || " ${codes[*]} " != *" $UI_LANG "* ]]; then
    UI_LANG=ru
    if (( ${#langs[@]} > 1 )); then
      if (( TUI )); then
        local items=()
        for i in "${!langs[@]}"; do items+=("$((i + 1))|${langs[i]#*|}||"); done
        tui_start; TUI_STEP=0; TUI_SUB="Linux"; TUI_TITLE="Язык / Language"; TUI_INFO=()
        TUI_FOOT="^v · Enter · Esc — выход / exit"
        tui_menu 1 "${items[@]}" || exit 0
        UI_LANG=${codes[MENU_KEY - 1]}
      else
        echo; for i in "${!langs[@]}"; do echo "  $((i + 1))) ${langs[i]#*|}"; done
        local r; while :; do
          read -r -p "> Язык / Language [1]: " r; r=${r:-1}
          if [[ $r =~ ^[0-9]+$ ]] && (( r >= 1 && r <= ${#codes[@]} )); then UI_LANG=${codes[r - 1]}; break; fi
          for l in "${codes[@]}"; do [[ ${r,,} == "$l" ]] && { UI_LANG=$l; break 2; }; done
        done
      fi
    fi
  fi
  export MENU_LANG=$UI_LANG
  lang_load
  return 0
}
choose_language
(( TUI )) && tui_stop   # TUI включается в каждом проходе главного цикла (внизу файла)


# ───────────────────────── оформление ─────────────────────────
COLS=$(tput cols 2>/dev/null || echo 80); ((COLS > 100)) && COLS=100; ((COLS < 60)) && COLS=60
if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; CY=$'\e[36m'; GR=$'\e[32m'; YE=$'\e[33m'; RS=$'\e[0m'; else B=; D=; CY=; GR=; YE=; RS=; fi
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
cls() { [[ -t 1 ]] && printf '\e[H\e[2J\e[3J'; return 0; }
STEPS=("$(_t menu.step_platform)" "$(_t menu.step_user)" "$(_t menu.step_tools)" "$(_t menu.step_token)" "$(_t menu.step_run)")
header() { # $1 номер шага (0 — без индикатора), $2 заголовок экрана
  local n=$1 title=$2 i bar="" inner=$((COLS - 2))
  cls
  printf '%s┌%s┐%s\n' "$CY" "$(rep ─ $inner)" "$RS"
  printf '%s│%s %s%s%s%s│%s\n' "$CY" "$RS" "$B" "$(_pad "RUNNER SETUP · Linux · $title" $((inner - 1)))" "$RS" "$CY" "$RS"
  printf '%s└%s┘%s\n' "$CY" "$(rep ─ $inner)" "$RS"
  if ((n > 0)); then
    for i in "${!STEPS[@]}"; do
      if ((i + 1 == n)); then bar+="${B}${GR}* $((i + 1)) ${STEPS[i]}${RS}"
      elif ((i + 1 < n)); then bar+="${D}+ $((i + 1)) ${STEPS[i]}${RS}"
      else bar+="${D}o $((i + 1)) ${STEPS[i]}${RS}"; fi
      ((i < ${#STEPS[@]} - 1)) && bar+="${D} > ${RS}"
    done
    printf ' %s\n' "$bar"
  fi
  echo
}
hint() { printf '%s%s%s\n' "$D" "$*" "$RS"; }
hr() { printf '%s%s%s\n' "$D" "$(rep ─ $((COLS)))" "$RS"; }

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "${B}>${RS} $p${d:+ ${D}[$d]${RS}}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "$(_t menu.required_field)"; done; }
ask_secret() { while :; do read -r -s -p "${B}>${RS} $1 ${D}$(_t menu.input_hidden)${RS}: " REPLY; echo; [[ -n $REPLY ]] && return; warn "$(_t menu.required_field)"; done; }
# Имя раннера: только строчная латиница, цифры и тире
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
ask_name() {
  local prompt=$1 buf="" c
  while :; do
    if [[ -t 0 ]]; then
      printf '%s %s: ' "${B}>${RS}" "$prompt" >&2
      buf=""
      while IFS= read -rsn1 c; do
        if [[ -z $c ]]; then break                                   # Enter
        elif [[ $c == $'\x7f' || $c == $'\b' ]]; then              # Backspace
          [[ -n $buf ]] && { buf=${buf%?}; printf '\b \b' >&2; }
        else
          c=$(clean_name "$c")                                       # lower + фильтр
          [[ -n $c ]] && { buf+=$c; printf '%s' "$c" >&2; }
        fi
      done
      echo >&2
    else
      read -r -p "$prompt: " buf; buf=$(clean_name "$buf")
    fi
    [[ -n $buf ]] && { REPLY=$buf; return; }
    warn "$(_t menu.name_cannot_empty_lowercase)"
  done
}
ask_secret_opt() { read -r -s -p "${B}>${RS} $1: " REPLY; echo; }   # скрытый ввод, можно пустое

declare -A STACK_LABEL=() STACK_GROUP=()
cat_load_stacks linux   # дерево инструментов (пункты, подписи, группы) — data/catalog/stacks.tsv
# Подписи с «@» — ключи текстов (data/lang/*.lang): переводятся при запуске; остальное — названия продуктов, не переводятся
for _k in "${!STACK_LABEL[@]}"; do [[ ${STACK_LABEL[$_k]} == @* ]] && STACK_LABEL[$_k]=$(_t "${STACK_LABEL[$_k]#@}"); done; unset _k

# ───────────────────────── версии: несколько рядом ─────────────────────────
# Стеки с выбором версий (data/catalog/versions.tsv): VER_OPTS — что можно выбрать, VER_SEL — отмечено, VER_DEF — версия по умолчанию (в PATH).
# В prepare-env.sh уходят как --python 3.9,3.12 --python-default 3.12 (VER_FLAG). Пустой VER_SEL — прежнее поведение стека.
declare -A VER_FLAG=() VER_OPTS=() VER_SEL=() VER_DEF=() VER_NAME=() VER_PREF=() VER_LIST=()
cat_load_versions   # списки версий, отмеченное и версия по умолчанию — data/catalog/versions.tsv
has_vers() { [[ -n ${VER_OPTS[$1]:-} ]]; }
ver_partial() { has_vers "$1" || return 1; local o=(${VER_OPTS[$1]}) v=(${VER_SEL[$1]}); (( ${#v[@]} < ${#o[@]} )); }   # [+]: выбраны не все версии
ver_on() { [[ " ${VER_SEL[$1]} " == *" $2 "* ]]; }
ver_toggle() { # ключ версия: отметить/снять (порядок — как в VER_OPTS)
  local k=$1 v=$2 o out=""
  for o in ${VER_OPTS[$k]}; do
    if [[ $o == "$v" ]]; then ver_on "$k" "$o" || out+="$o "; elif ver_on "$k" "$o"; then out+="$o "; fi
  done
  VER_SEL[$k]=${out% }
  if [[ $k != dotnetall ]] && ! ver_on "$k" "${VER_DEF[$k]}"; then VER_DEF[$k]=${VER_SEL[$k]##* }; fi   # по умолчанию — новейшая из оставшихся
  [[ -n ${VER_SEL[$k]} ]] && SEL[$k]=1
  return 0
}
ver_default() { [[ $1 == dotnetall ]] && return 0; ver_on "$1" "$2" || ver_toggle "$1" "$2"; VER_DEF[$1]=$2; }
ver_summary() { # коротко для строки стека: «3.9 3.10 … *3.12» или «LTS»
  local k=$1 v out=""
  [[ -z ${VER_SEL[$k]} ]] && { printf '%s' "$(_t menu.default_set)"; return 0; }
  for v in ${VER_SEL[$k]}; do out+="$v "; done
  out=${out% }; [[ -n ${VER_DEF[$k]} && $k != dotnetall ]] && out+=" *${VER_DEF[$k]}"
  printf '%s' "$out"
}
ver_args() { # добавить в ENV_ARGS флаги версий для отмеченных стеков
  local k
  for k in "${VER_KEYS[@]}"; do
    [[ ${SEL[$k]:-0} -eq 1 && -n ${VER_SEL[$k]} ]] || continue
    ENV_ARGS+=("--${VER_FLAG[$k]}" "${VER_SEL[$k]// /,}")
    [[ $k != dotnetall && -n ${VER_DEF[$k]} ]] && ENV_ARGS+=("--${VER_FLAG[$k]}-default" "${VER_DEF[$k]}")
  done
  return 0
}
env_args() { ENV_ARGS=(); local k
  if all_selected; then ENV_ARGS=(--full)
  else for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && ENV_ARGS+=("--$k"); done; fi
  ver_args
  (( CACHE_ON )) && ENV_ARGS+=(--save-packages)
  ENV_ARGS+=("${SCOPE_ARGS[@]}")
}
# Экран версий в режиме «вопрос — ответ»: номер — переключить, dN — сделать версией по умолчанию
ver_screen() {
  local k=$1 opts=(${VER_OPTS[$1]}) i v m line t
  while :; do
    header 3 "$(_t menu.tools) · ${VER_NAME[$k]} · $(_t menu.versions)"
    for i in "${!opts[@]}"; do
      v=${opts[i]}; ver_on "$k" "$v" && m="${GR}x${RS}" || m=' '
      line="$(printf '  %2d) [%s] %s %s' $((i + 1)) "$m" "${VER_NAME[$k]}" "$v")"
      [[ $v == "${VER_DEF[$k]}" && $k != dotnetall ]] && line+="  ${B}* $(_t menu.default)${RS}"
      echo "$line"
    done
    echo; hr
    if [[ $k == dotnetall ]]; then hint "$(_t menu.number_toggle_several_separated)"
    else hint "$(_t menu.number_toggle_several_separated_2)"; fi
    read -r -p "${B}>${RS} $(_t menu.choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && return 0
    for t in $line; do
      if [[ $t =~ ^[dDвВ]([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 1 && BASH_REMATCH[1] <= ${#opts[@]} )); then ver_default "$k" "${opts[BASH_REMATCH[1]-1]}"
      elif [[ $t =~ ^[0-9]+$ ]] && (( t >= 1 && t <= ${#opts[@]} )); then ver_toggle "$k" "${opts[t-1]}"
      fi
    done
  done
}

# ───────────────────────── инструменты: группы ─────────────────────────
# Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты; он отмечен, только когда отмечены все.
declare -A SEL=()
CACHE_ON=0   # галочка «кэш для установки раннера без интернета» (выключена): --save-packages и место под кэш в итогах
GROUP_NAMES=("$(_t menu.group_languages)" "$(_t menu.group_build)" "$(_t menu.group_containers)" "$(_t menu.group_databases)" "$(_t menu.group_android)" "$(_t menu.group_browsers)" "$(_t menu.group_installers)" "$(_t menu.group_security)" "$(_t menu.group_tools)")
GROUP_IDS=(languages build containers databases android browsers installers security tools)   # порядок групп; пункты групп — STACK_GROUP из каталога
declare -A GROUP_KEYS=()
build_groups() {
  local i k
  for i in "${!GROUP_IDS[@]}"; do
    GROUP_KEYS[$i]=""
    for k in "${STACK_KEYS[@]}"; do [[ ${STACK_GROUP[$k]} == "${GROUP_IDS[$i]}" ]] && GROUP_KEYS[$i]+="$k "; done
    GROUP_KEYS[$i]=${GROUP_KEYS[$i]% }
  done
}
all_selected() { local k; for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]:-0} -eq 1 ]] || return 1; done; }
set_all() { local k; for k in "${STACK_KEYS[@]}"; do SEL[$k]=$1; done; }
group_count() { # $1 группа -> GN (отмечено), GT (всего)
  local k; GN=0; GT=0
  for k in ${GROUP_KEYS[$1]}; do GT=$((GT + 1)); if [[ ${SEL[$k]} -eq 1 ]]; then GN=$((GN + 1)); fi; done
}
group_mark() { group_count "$1"; if ((GN == GT)); then echo x; elif ((GN == 0)); then echo ' '; else echo '~'; fi; }
group_toggle() { local k mark; mark=$(group_mark "$1"); for k in ${GROUP_KEYS[$1]}; do [[ $mark == x ]] && SEL[$k]=0 || SEL[$k]=1; done; }
selected_count() { local k n=0; for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && n=$((n + 1)); done; echo $n; }

# ── размеры пунктов и место на диске (data/catalog/packages.tsv + sizes.tsv, см. linux/catalog.sh) ──
# KS_MB — на диске (в итоги идёт и оценка); KS_DL — загрузка (пусто — в индексе нет); KS_EST=1 — установка оценена по packages.tsv (метка «~»);
# KS_HAVE=1 — инструмент уже стоит (столбец check): в сумму не входит, как в prepare-env.sh.
declare -A SP_MOUNT=() SP_FREE=() SP_TOT=()
tools_space_init() { # один раз на шаг: каталог размеров, куда что ставится и сколько там свободно (df не меняется, пока открыт выбор)
  cat_load_sizes linux; KS_MEMO=()
  tui_busy "$(_t menu.state_checking)" tools_state_warm "${STACK_KEYS[@]}"   # состояние всех пунктов — один раз и параллельно, строки меню берут его из кеша
  local d m f t
  for d in sys:/usr own:/opt tc:"${AGENT_TOOLSDIRECTORY:-/opt/hostedtoolcache}" docker:/var/lib/docker tmp:"${TMPDIR:-/tmp}" cache:"$(store_root)"; do
    read -r m f t < <(_mount_of "${d#*:}"); SP_MOUNT[${d%%:*}]=${m:-/}; SP_FREE[${m:-/}]=${f:-0}; SP_TOT[${m:-/}]=${t:-0}
  done
}
declare -A KS_MEMO=()
key_size() { # $1 ключ, $2 — число версий (по умолчанию — отмеченные в меню); результат помнится, пока не изменится выбор версий или каталог размеров
  local mk="$1|${2:-}|${VER_SEL[$1]:-}"
  if [[ -n ${KS_MEMO[$mk]+x} ]]; then IFS=$'\x1f' read -r KS_MB KS_DL KS_EST KS_HAVE KS_NOTE <<<"${KS_MEMO[$mk]}"; return 0; fi
  _key_size "$@"
  KS_MEMO[$mk]=$KS_MB$'\x1f'$KS_DL$'\x1f'$KS_EST$'\x1f'$KS_HAVE$'\x1f'$KS_NOTE
  return 0
}
_key_size() {
  local k=$1 n=${2:-} v vs=() t=0 ok=1 c=${SZ_CHECK[$1]:-}
  KS_MB=0 KS_DL="" KS_EST=0 KS_HAVE=0
  KS_NOTE=''
  if tool_state "$k"; then (( TS_INSTALLED )) && { KS_HAVE=1; KS_NOTE=$(ts_note); }   # установщик, затем команда (state.tsv)
  else [[ -n $c && $c != - ]] && command -v "$c" >/dev/null 2>&1 && KS_HAVE=1; fi
  if [[ -z $n ]]; then n=0; if has_vers "$k"; then vs=(${VER_SEL[$k]}); n=${#vs[@]}; (( n )) || n=1; fi; fi
  KS_MB=$(( ${SZ_MEAS[$k]:-${SZ_BASE[$k]:-0}} + n * ${SZ_PERV[$k]:-0} ))
  if [[ -z ${SZ_MEAS[$k]:-} ]] && (( KS_MB > 0 )); then KS_EST=1; fi
  if (( ${#vs[@]} )); then
    for v in "${vs[@]}"; do [[ -n ${SZ_INSTV[$k|$v]:-} ]] || { ok=0; break; }; t=$(( t + SZ_INSTV[$k|$v] )); done
    if (( ok )); then KS_MB=$t; KS_EST=0; fi   # размер установки у всех выбранных версий замерен
    ok=1; t=0
    for v in "${vs[@]}"; do if [[ -n ${SZ_DL[$k|$v]:-} ]]; then t=$(( t + SZ_DL[$k|$v] )); else ok=0; fi; done
    if (( ok )); then KS_DL=$t; fi
  elif ! has_vers "$k"; then KS_DL=${SZ_DL[$k|-]:-}; fi
  return 0
}
sz_text() { # по KS_*: «загр. 61 МБ · ~1.1 ГБ» (~ — оценка по каталогу; загр. — загрузка по индексу)
  local o=""
  (( KS_MB > 0 )) || return 0
  # проиндексированное (есть замер загрузки) без замера установки показывает только замер — без оценки и без «~»
  [[ -n $KS_DL ]] && (( KS_EST )) && { printf '%s' "$(_t menu.sz_dl "$(_mb "$KS_DL")")"; return 0; }
  [[ -n $KS_DL ]] && o="$(_t menu.sz_dl "$(_mb "$KS_DL")") · "
  (( KS_EST )) && o+="~"; o+=$(_mb "$KS_MB"); printf '%s' "$o"
}
group_size() { # $1 группа → сумма отмеченных пунктов (пусто, если ничего не отмечено)
  local k mb=0 est=0
  for k in ${GROUP_KEYS[$1]}; do
    [[ ${SEL[$k]:-0} -eq 1 ]] || continue; key_size "$k"; (( KS_HAVE )) && continue
    mb=$(( mb + KS_MB )); (( KS_EST )) && est=1
  done
  if (( mb > 0 )); then printf '%s%s' "$( (( est )) && echo "~")" "$(_mb "$mb")"; fi
  return 0
}
# Загрузка индекса размеров: tools/refresh-sizes.sh (только заголовки и индексы, пакеты не скачиваются); результат — одна строка SZ_MSG
SZ_MSG=""
sizes_refresh() {
  local out n_u n_t n_k
  if ! command -v curl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then SZ_MSG=$(_t menu.sz_refresh_fail "curl, jq"); return 0; fi
  [[ -f $DIR/../tools/refresh-sizes.sh ]] || { SZ_MSG=$(_t menu.sz_refresh_fail "$(_t menu.sz_refresh_noscript)"); return 0; }
  out=$(bash "$DIR/../tools/refresh-sizes.sh" 2>/dev/null) || { SZ_MSG=$(_t menu.sz_refresh_fail "$([[ $out == error=nowrite ]] && _t menu.sz_refresh_nowrite || _t menu.sz_refresh_nonet)"); return 0; }
  [[ $out =~ updated=([0-9]+)\ kept=([0-9]+)\ total=([0-9]+)(\ missing=([0-9]+))? ]] || { SZ_MSG=$(_t menu.sz_refresh_fail "$(_t menu.sz_refresh_nonet)"); return 0; }
  n_u=${BASH_REMATCH[1]} n_k=${BASH_REMATCH[2]} n_t=${BASH_REMATCH[3]}
  SZ_MSG=$(_t menu.sz_refresh_done "$n_u" "$n_t" "$n_k")
  [[ -n ${BASH_REMATCH[5]:-} ]] && SZ_MSG+=" $(_t menu.sz_refresh_missing "${BASH_REMATCH[5]}")"
  cat_load_sizes linux; KS_MEMO=()
}
# Итоги выбора: SP_LINES — «выбрано», по строке на раздел диска («свободно / нужно / запас»), пояснение значков; первая буква строки — цвет
# (R красный, G зелёный, D серый, N обычный). SP_BAD=1, если где-то не хватает места.
SP_LINES=() SP_BAD=0
tools_space_lines() {
  local k m w dl=0 dlbad=0 inst=0 est=0 tmpmb=1024 res need nd fr cache=0
  local -A need_m=()
  SP_LINES=() SP_BAD=0
  for k in base "${STACK_KEYS[@]}"; do
    [[ $k == base || ${SEL[$k]:-0} -eq 1 ]] || continue
    key_size "$k"; (( KS_HAVE )) && continue
    (( KS_MB > 0 )) || continue
    inst=$(( inst + KS_MB )); (( KS_EST )) && est=1
    if [[ -n $KS_DL ]]; then dl=$(( dl + KS_DL )); cache=$(( cache + KS_DL )); else dlbad=1; cache=$(( cache + KS_MB / 2 )); fi   # без индекса — половина установленного (грубо)
    w=${SZ_WHERE[$k]:-sys}; [[ $k == docker ]] && w=docker; [[ $w == runner ]] && w=own
    m=${SP_MOUNT[$w]:-/}; need_m[$m]=$(( ${need_m[$m]:-0} + KS_MB ))
  done
  m=${SP_MOUNT[tmp]:-/}; need_m[$m]=$(( ${need_m[$m]:-0} + tmpmb ))   # загрузки идут во временный каталог (как в prepare-env.sh)
  if (( CACHE_ON )); then m=${SP_MOUNT[cache]:-/}; need_m[$m]=$(( ${need_m[$m]:-0} + cache )); fi
  nd=$(_mb "$dl"); (( dlbad )) && nd=$(_t menu.sz_atleast "$nd"); (( dl == 0 )) && nd=$(_t menu.sz_unknown)
  SP_LINES+=("N$(_t menu.sz_total "$( (( est )) && echo "~")$(_mb "$inst")" "$nd" "$(_mb "$tmpmb")")")
  [[ -n $SZ_MSG ]] && SP_LINES+=("D$SZ_MSG")
  [[ -n $DT_MSG ]] && SP_LINES+=("D$DT_MSG")
  for m in "${!need_m[@]}"; do
    res=$(( ${SP_TOT[$m]:-0} * RS_RESERVE_PCT / 100 )); need=$(( ${need_m[$m]} + res )); fr=${SP_FREE[$m]:-0}
    if (( need > fr )); then SP_BAD=1; w="R"; nd=$(_t menu.sz_short "$(_mb $(( need - fr )))"); else w="G"; nd=$(_t menu.sz_ok); fi
    SP_LINES+=("$w$(_t menu.sz_mount "$m" "$(_mb "$fr")" "$(_mb "${SP_TOT[$m]:-0}")" "$(_mb "${need_m[$m]}")" "$RS_RESERVE_PCT" "$(_mb "$res")") — $nd")
  done
  (( CACHE_ON )) && SP_LINES+=("N$(_t menu.sz_cache_on "$(_mb "$cache")" "$(store_root)")")
  SP_LINES+=("D$(_t menu.sz_legend)")
  return $SP_BAD
}

group_screen() { # $1 номер группы: раскрытый список
  local g=$1 keys=(${GROUP_KEYS[$1]}) i k m n line lbl hv="" colw=$((COLS - 6)) two=0 sz
  for k in "${keys[@]}"; do if has_vers "$k"; then hv=1; fi; done
  ((COLS >= 96)) && { two=1; colw=$(((COLS - 8) / 2)); }
  while :; do
    header 3 "$(_t menu.tools) · ${GROUP_NAMES[g]}"
    group_count "$g"; m=$(group_mark "$g")
    printf '  %s[%s]%s %s (%d/%d)   %s%s%s\n\n' "$B" "$m" "$RS" "$(_t menu.all_group)" "$GN" "$GT" "$D" "$(_t menu.select_clear_all)" "$RS"
    for ((i = 0; i < ${#keys[@]}; i += (two ? 2 : 1))); do
      line=""
      for ((n = i; n < i + 1 + two && n < ${#keys[@]}; n++)); do
        k=${keys[n]}; [[ ${SEL[$k]} -eq 1 ]] && m="${GR}x${RS}" || m=' '
        lbl=${STACK_LABEL[$k]}; has_vers "$k" && lbl+=" · $(ver_summary "$k")"
        key_size "$k"; if (( KS_HAVE )); then sz=${KS_NOTE:-$(_t menu.sz_installed)}; else sz=$(sz_text); fi
        [[ -n $sz ]] && lbl="$(_pad "$lbl" $((colw - 13 - ${#sz}))) · $sz"   # размер всегда виден: обрезается название
        line+="$(printf '  %2d) [%s] ' $((n + 1)) "$m")$(_pad "$lbl" $((colw - 10)))"
      done
      echo "$line"
    done
    echo; sp_print; hr
    hint "$(_t menu.number_toggle_several_separated_3)"
    [[ -n $hv ]] && hint "$(_t menu.vn_choose_versions_python)"
    read -r -p "${B}>${RS} $(_t menu.choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && return 0
    for n in $line; do
      if [[ $n == a || $n == A ]]; then group_toggle "$g"
      elif [[ $n =~ ^[vVмМ]([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 1 && BASH_REMATCH[1] <= ${#keys[@]} )) && has_vers "${keys[BASH_REMATCH[1]-1]}"; then
        ver_screen "${keys[BASH_REMATCH[1]-1]}"
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#keys[@]} ]]; then k=${keys[n-1]}; SEL[$k]=$((1 - SEL[$k]))
      fi
    done
  done
}

sp_print() { # итоги выбора и свободное место — обычным текстом (без TUI)
  local l c; tools_space_lines || true
  for l in "${SP_LINES[@]}"; do
    case ${l:0:1} in R) c=$C_R ;; G) c=$C_G ;; D) c=$D ;; *) c="" ;; esac
    printf '  %s%s%s\n' "$c" "${l:1}" "$RS"
  done
}
# ── выбор инструментов хранится в отдельном файле и подхватывается при следующем запуске меню ──
# Строки: «sel.КЛЮЧ=1|0», «ver.КЛЮЧ=версии через пробел», «def.КЛЮЧ=версия по умолчанию», «cache=1|0». Неизвестные ключи и версии пропускаются.
SEL_FILE=${RS_SELECTION_FILE:-$(user_home "${SUDO_USER:-root}")/.config/runner-setup/tools-selection.conf}
sel_load() {
  local l k v o ok n
  [[ -f $SEL_FILE ]] || return 0
  while IFS= read -r l; do
    [[ -z $l || $l == \#* || $l != *=* ]] && continue
    k=${l%%=*}; v=${l#*=}
    case $k in
      cache) [[ $v == [01] ]] && CACHE_ON=$v ;;
      sel.*) k=${k#sel.}; [[ -n ${SEL[$k]+x} && $v == [01] ]] && SEL[$k]=$v ;;
      ver.*) k=${k#ver.}; has_vers "$k" || continue
             n=""; for o in ${VER_OPTS[$k]}; do [[ " $v " == *" $o "* ]] && n+="$o "; done; VER_SEL[$k]=${n% } ;;
      def.*) k=${k#def.}; has_vers "$k" && [[ " ${VER_OPTS[$k]} " == *" $v "* ]] && VER_DEF[$k]=$v ;;
    esac
  done < "$SEL_FILE"
  return 0
}
sel_save() {
  local k d; d=$(dirname "$SEL_FILE"); mkdir -p "$d" 2>/dev/null || return 0
  { printf '# runner-setup: выбор инструментов в меню (читается при следующем запуске)\ncache=%s\n' "$CACHE_ON"
    for k in "${STACK_KEYS[@]}"; do
      printf 'sel.%s=%s\n' "$k" "${SEL[$k]:-0}"
      if has_vers "$k"; then printf 'ver.%s=%s\n' "$k" "${VER_SEL[$k]}"; [[ -n ${VER_DEF[$k]:-} ]] && printf 'def.%s=%s\n' "$k" "${VER_DEF[$k]}"; fi
    done; } > "$SEL_FILE.tmp" 2>/dev/null && mv -f "$SEL_FILE.tmp" "$SEL_FILE" 2>/dev/null || return 0
  [[ -n ${SUDO_USER:-} ]] && chown "$SUDO_USER" "$d" "$SEL_FILE" 2>/dev/null
  return 0
}
# Отметка у пункта «Определить стек по репозиторию»: итог последней попытки (ok — выбрано по репозиторию, fail — не удалась).
# Остаётся, пока выбор не менялся вручную: при установке отметки запоминается подпись выбора (_dt_sig), при несовпадении отметка скрывается.
DT_MARK='' DT_MARK_TXT='' DT_MARK_SIG=''
_dt_sig() { local k s=''; for k in "${STACK_KEYS[@]}"; do s+="$k:${SEL[$k]:-0}:${VER_SEL[$k]:-}:${VER_DEF[$k]:-};"; done; printf '%s' "$s"; }
_dt_mark_set() { # ссылка... — после detect_apply_many
  local why; why=$(detect_why "$DT_JSON")
  if [[ -n $why ]]; then DT_MARK=fail; DT_MARK_TXT=$(_t detect.mark_fail "$why")
  elif (( $# == 1 )); then DT_MARK=ok; DT_MARK_TXT=$(_t detect.mark_ok "$(detect_norm_url "$1")" "$DT_COUNT")
  else DT_MARK=ok; DT_MARK_TXT=$(_t detect.mark_ok_many "$#" "$DT_COUNT"); fi
  DT_MARK_SIG=$(_dt_sig)
}
_dt_mark_on() { [[ -n $DT_MARK && $DT_MARK_SIG == "$(_dt_sig)" ]]; }
sel_init() { [[ -z ${SEL[docker]:-} ]] && { set_all 1; sel_load; }; return 0; }   # по умолчанию отмечено всё (Full package), затем — сохранённый выбор
choose_env() { # шаг «Инструменты»
  local g line n mark total=${#STACK_KEYS[@]} msg=$DT_MSG
  build_groups; tools_space_init
  sel_init
  while :; do
    header 3 "$(_t menu.tool_set)"
    printf '  %s%s%s\n' "$B" "$(_t menu.sz_head_opts)" "$RS"
    printf '    c) [%s] %s %s— %s%s\n' "$( (( CACHE_ON )) && echo x || echo ' ')" "$(_t menu.sz_cache)" "$D" "$(_t menu.sz_cache_note)" "$RS"
    printf '    u) %s %s— %s%s\n' "$(_t menu.sz_refresh)" "$D" "$(_t menu.sz_refresh_note)" "$RS"
    printf '    i) %s %s— %s%s\n' "$(_t detect.field)" "$D" "$(_t detect.field_note)" "$RS"
    if _dt_mark_on; then printf '       %s%s%s\n' "$([[ $DT_MARK == fail ]] && printf '\e[31m' || printf '\e[32m')" "$DT_MARK_TXT" "$RS"; fi
    echo
    printf '  %s%s%s\n' "$B" "$(_t menu.sz_head_pkgs)" "$RS"
    printf '  %s[x]%s %s%s%s — %s %s(%s)%s\n' "$D" "$RS" "$B" "$(_t menu.base_group)" "$RS" "$(_t menu.git_jq_build_tools)" "$D" "$(_t menu.enabled_by_default)" "$RS"
    all_selected && mark=x || mark=' '
    printf '  %s 0) [%s] Full package%s — %s  %s(%s %d/%d)%s\n\n' "$B" "$mark" "$RS" "$(_t menu.all_groups)" "$D" "$(_t menu.selected)" "$(selected_count)" "$total" "$RS"
    for g in "${!GROUP_NAMES[@]}"; do
      group_count "$g"; mark=$(group_mark "$g")
      printf '  %2d) [%s] %s %s(%d/%d)%s  %s%s%s\n' $((g + 1)) "$mark" "$(_pad "${GROUP_NAMES[g]}" 26)" "$D" "$GN" "$GT" "$RS" "$D" "$(group_size "$g")" "$RS"
    done
    echo; sp_print; hr
    hint "$(_t menu.n_open_group_tn)"
    [[ -n $msg ]] && { warn "$msg"; msg=""; }
    read -r -p "${B}>${RS} $(_t menu.choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && break
    for n in $line; do
      if [[ $n == 0 ]]; then all_selected && set_all 0 || set_all 1
      elif [[ $n =~ ^[tTтТ]([0-9]+)$ && ${BASH_REMATCH[1]} -ge 1 && ${BASH_REMATCH[1]} -le ${#GROUP_NAMES[@]} ]]; then group_toggle $((BASH_REMATCH[1] - 1))
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#GROUP_NAMES[@]} ]]; then group_screen $((n - 1))
      elif [[ $n == c || $n == C ]]; then CACHE_ON=$(( 1 - CACHE_ON ))
      elif [[ $n == u || $n == U ]]; then sizes_refresh; msg=$SZ_MSG
      elif [[ $n == i || $n == I ]]; then step_detect; msg=$DT_MSG
      elif [[ $n == b || $n == B ]]; then msg="$(_t menu.base_group_cannot_cleared)"
      else msg="$(_t menu.unknown_option): $n"; fi
    done
  done
  env_args
  return 0
}
tools_summary() { if all_selected; then echo "Full package ($(_t menu.all) $(selected_count)) + $(_t menu.base_group_2)"; else echo "$(_t menu.selected) $(selected_count) / ${#STACK_KEYS[@]} + $(_t menu.base_group_2)"; fi; }

# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "$(_t menu.runner_name_failed_validation)"; fi
done; }

# ───────────────────────── общий интерфейс шагов: TUI или «вопрос — ответ» ─────────────────────────
TUI_STEPS=("${STEPS[@]}")
UI_INFO=()   # абзацы над списком/формой следующего экрана
# Шаг: «2» — новый экран с полосой шагов; «=2» — в обычном режиме продолжение того же экрана (подзаголовок)
_plain_head() { if [[ $1 == =* ]]; then echo; echo "${B}$2${RS}"; else header "$1" "$2"; fi
  local l; for l in "${UI_INFO[@]}"; do hint "$l"; done; return 0; }
# ui_menu ШАГ "Заголовок" ПО_УМОЛЧАНИЮ "ключ|текст|пояснение|off" ... -> MENU_KEY; код 1 — назад (Esc в TUI)
ui_menu() {
  local step=$1 title=$2 def=$3 it k t n o valid=" "
  shift 3
  if (( TUI )); then
    TUI_STEP=${step#=}; TUI_TITLE=$title; TUI_INFO=(); for k in "${UI_INFO[@]}"; do tui_info_add "$k"; done; UI_INFO=()
    if tui_menu "$def" "$@"; then TUI_INFO=(); return 0; fi
    TUI_INFO=(); return 1
  fi
  _plain_head "$step" "$title"; UI_INFO=()
  for it in "$@"; do
    IFS='|' read -r k t n o <<<"$it"
    [[ $o == off ]] && continue
    if [[ $k == - ]]; then echo "${B}$t${RS}"; continue; fi
    valid+="$k "; echo "  $k) $t${n:+ ${D}($n)${RS}}"
  done
  [[ $step == =* ]] || { echo; hr; }
  while :; do
    if [[ -n $def ]]; then ask "$(_t menu.choice)" "$def"; else ask_required "$(_t menu.choice)"; fi
    [[ $valid == *" $REPLY "* ]] && { MENU_KEY=$REPLY; return 0; }
    warn "$(_t menu.unknown_option): $REPLY"
  done
}
# ui_form ШАГ "Заголовок" — поля из form_add (см. tui.sh); код 1 — назад (Esc в TUI)
ui_form() {
  local step=$1 title=$2 i d
  if (( TUI )); then
    TUI_STEP=${step#=}; TUI_INFO=(); for d in "${UI_INFO[@]}"; do tui_info_add "$d" "$T_DM"; done; UI_INFO=()
    if tui_form "$title"; then TUI_INFO=(); return 0; fi
    TUI_INFO=(); return 1
  fi
  _plain_head "$step" "$title"; UI_INFO=()
  [[ -n ${FORM_ERR0:-} ]] && warn "$FORM_ERR0"; FORM_ERR0=""
  while :; do
    for i in "${!FL[@]}"; do
      _form_vis "$i" || continue
      [[ -n ${FH[i]} && ${FT[i]} != bool ]] && hint "${FH[i]}"
      case ${FT[i]} in
        text)   if (( ${FR[i]:-0} )); then ask_required "${FL[i]}" "${FV[i]}"; else ask "${FL[i]}" "${FV[i]}"; fi; FV[i]=$REPLY ;;
        secret) if (( ${FR[i]:-0} )); then ask_secret "${FL[i]}"; else ask_secret_opt "${FL[i]} ${D}($(_t menu.input_hidden_2))${RS}"; fi; FV[i]=$REPLY ;;
        name)   ask_name "${FL[i]}"; FV[i]=$REPLY ;;
        bool)   d=n; (( ${FV[i]:-0} )) && d=y
                ask "${FL[i]}? (y/n)" "$d"; if [[ $REPLY =~ ^[yYдД] ]]; then FV[i]=1; else FV[i]=0; fi ;;
        choice) while :; do ask "${FL[i]} (${FO[i]})" "${FV[i]}"; [[ "/${FO[i]}/" == *"/$REPLY/"* ]] && break; warn "$(_t menu.allowed): ${FO[i]}"; done
                FV[i]=$REPLY ;;
      esac
    done
    FORM_ERR=""
    if [[ -z $FORM_CHECK ]] || $FORM_CHECK; then return 0; fi
    warn "$FORM_ERR"
  done
}
# ui_confirm "Заголовок" "Текст" y|n -> код 0 — да
ui_confirm() {
  if (( TUI )); then TUI_STEP=0; tui_confirm "$1" "$2" "${3:-n}"; return $?; fi
  echo; warn "$2"
  local d="y/N"; [[ ${3:-n} == y ]] && d="Y/n"
  ask "$1 ($d)" "${3:-n}"; [[ $REPLY =~ ^[yYдД] ]]
}

# ───────────────────────── инструменты: дерево групп (TUI) ─────────────────────────
TROWS=(); declare -A EXP=() EXPK=()   # EXPK — раскрытые списки версий у стеков
tools_rows() {
  local g k v
  TROWS=(hdr:opts cache refresh detect hdr:pkgs base full)
  for g in "${!GROUP_NAMES[@]}"; do
    TROWS+=("g:$g")
    if (( ${EXP[$g]:-0} )); then for k in ${GROUP_KEYS[$g]}; do
      TROWS+=("k:$g:$k")
      if (( ${EXPK[$k]:-0} )) && has_vers "$k"; then for v in ${VER_OPTS[$k]}; do TROWS+=("v:$g:$k:$v"); done; fi
    done; fi
  done
  TUI_N=${#TROWS[@]}
  return 0
}
# Итого по всем отмеченным: «~12.3 ГБ» для строки «Full package» (TT_TEXT); код 1, если считать нечего
tools_total_text() {
  local k mb=0 est=0
  for k in "${STACK_KEYS[@]}"; do
    [[ ${SEL[$k]:-0} -eq 1 ]] || continue; key_size "$k"; (( KS_HAVE )) && continue
    mb=$(( mb + KS_MB )); (( KS_EST )) && est=1
  done
  (( mb > 0 )) || return 1
  TT_TEXT="$( (( est )) && echo "~")$(_mb "$mb")"
}
_tools_row() {
  local r=${TROWS[$1]} g k v sz
  R_MC=$T_G
  case $r in
    base) R_MARK="[x]"; R_MC=$T_DM; R_OFF=1
          R_TEXT="$(_t menu.base_group_git_jq)"; R_NOTE="$(_t menu.enabled_by_default)" ;;
    hdr:opts) R_HEAD=1; R_TEXT=$(_t menu.sz_head_opts) ;;
    hdr:pkgs) R_HEAD=1; R_TEXT=$(_t menu.sz_head_pkgs) ;;
    cache) if (( CACHE_ON )); then R_MARK="[x]"; else R_MARK="[ ]"; fi; R_TEXT=$(_t menu.sz_cache); R_NOTE=$(_t menu.sz_cache_note) ;;
    refresh) R_TEXT="> $(_t menu.sz_refresh)"; R_NOTE=$(_t menu.sz_refresh_note) ;;
    detect) R_TEXT="> $(_t detect.field)"; R_NOTE=$(_t detect.field_note)
            if _dt_mark_on; then R_NOTE=''; R_TEXT+=" · $DT_MARK_TXT"; if [[ $DT_MARK == fail ]]; then R_MARK='[!]' R_MC=$T_R; else R_MARK='[+]' R_MC=$T_G; fi; fi ;;
    full) if all_selected; then R_MARK="[x]"; else R_MARK="[ ]"; fi
          R_TEXT="Full package — $(_t menu.all_groups)"; R_NOTE="$(_t menu.selected) $(selected_count)/${#STACK_KEYS[@]}"
          tools_total_text && R_NOTE+=" · $TT_TEXT" ;;
    g:*)  g=${r#g:}; group_count "$g"; R_MARK="[$(group_mark "$g")]"
          if (( ${EXP[$g]:-0} )); then R_TEXT="v ${GROUP_NAMES[g]}"; else R_TEXT="> ${GROUP_NAMES[g]}"; fi; R_NOTE="$GN/$GT"
          sz=$(group_size "$g"); [[ -n $sz ]] && R_NOTE+=" · $sz" ;;
    k:*)  k=${r##*:}; if [[ ${SEL[$k]:-0} -ne 1 ]]; then R_MARK="    [ ]"; elif ver_partial "$k"; then R_MARK="    [+]"; else R_MARK="    [x]"; fi; R_TEXT=${STACK_LABEL[$k]}
          if has_vers "$k"; then if (( ${EXPK[$k]:-0} )); then R_TEXT="v $R_TEXT"; else R_TEXT="> $R_TEXT"; fi; R_TEXT+=" · $(ver_summary "$k")"; fi
          key_size "$k"; if (( KS_HAVE )); then R_NOTE=${KS_NOTE:-$(_t menu.sz_installed)}; else R_NOTE=$(sz_text); fi ;;
    v:*)  k=${r#v:*:}; v=${k#*:}; k=${k%%:*}
          if ver_on "$k" "$v"; then R_MARK="        [x]"; else R_MARK="        [ ]"; fi; R_TEXT="${VER_NAME[$k]} $v"
          [[ $v == "${VER_DEF[$k]}" && $k != dotnetall ]] && R_NOTE="* $(_t menu.default)"
          KS_MB=${SZ_INSTV[$k|$v]:-${SZ_PERV[$k]:-0}}; KS_EST=1; [[ -n ${SZ_INSTV[$k|$v]:-} ]] && KS_EST=0; KS_DL=${SZ_DL[$k|$v]:-}; sz=$(sz_text); [[ -n $sz ]] && R_NOTE="${R_NOTE:+$R_NOTE · }$sz" ;;
  esac
  return 0
}
_tools_find() { local i; for i in "${!TROWS[@]}"; do [[ ${TROWS[i]} == "$1" ]] && { CUR=$i; return 0; }; done; return 0; }
# Строки над списком: подсказка + итоги выбора (выбрано, свободно / нужно на каждом разделе). Пересчитываются после каждой клавиши.
tools_info() {
  local l c
  TUI_INFO=(); tui_info_add "$(_t menu.select_groups_or_single)" "$T_DM"
  tools_space_lines || true
  for l in "${SP_LINES[@]}"; do
    case ${l:0:1} in R) c=$T_R ;; G) c=$T_G ;; D) c=$T_DM ;; *) c="" ;; esac
    tui_info_add "${l:1}" "$c"
  done
}
_tools_key() {
  local r=${TROWS[CUR]} g k v
  case $KEY in
    ENTER) if [[ $r == refresh ]]; then tui_busy "$(_t menu.sz_refresh_busy)" sizes_refresh; tools_info; return 0; fi
           if [[ $r == detect ]]; then step_detect; tools_info; return 0; fi
           return 1 ;;
    ESC) return 2 ;;
    SPACE)
      case $r in
        cache) CACHE_ON=$(( 1 - CACHE_ON )) ;;
        refresh) tui_busy "$(_t menu.sz_refresh_busy)" sizes_refresh ;;
        detect) step_detect; TUI_STEP=3; TUI_TITLE="$(_t menu.tool_set)" ;;
        full) if all_selected; then set_all 0; else set_all 1; fi ;;
        g:*) group_toggle "${r#g:}" ;;
        k:*) k=${r##*:}; SEL[$k]=$(( 1 - ${SEL[$k]:-0} )) ;;
        v:*) k=${r#v:*:}; ver_toggle "${k%%:*}" "${k#*:}" ;;
      esac ;;
    RIGHT) if [[ $r == g:* ]]; then EXP[${r#g:}]=1; tools_rows
           elif [[ $r == k:* ]] && has_vers "${r##*:}"; then EXPK[${r##*:}]=1; tools_rows; fi ;;
    LEFT)
      if [[ $r == g:* ]]; then EXP[${r#g:}]=0; tools_rows
      elif [[ $r == v:* ]]; then k=${r#v:}; g=${k%%:*}; k=${k#*:}; k=${k%%:*}; EXPK[$k]=0; tools_rows; _tools_find "k:$g:$k"
      elif [[ $r == k:* ]] && (( ${EXPK[${r##*:}]:-0} )); then EXPK[${r##*:}]=0; tools_rows
      elif [[ $r == k:* ]]; then g=${r#k:}; g=${g%%:*}; EXP[$g]=0; tools_rows; _tools_find "g:$g"; fi ;;
    CHAR)
      case $KCH in
        d|D|в|В|'*') [[ $r == v:* ]] && { k=${r#v:*:}; ver_default "${k%%:*}" "${k#*:}"; } ;;
        a|A|ф|Ф) if all_selected; then set_all 0; else set_all 1; fi ;;
        c|C|с|С) CACHE_ON=$(( 1 - CACHE_ON )) ;;
        u|U|г|Г) tui_busy "$(_t menu.sz_refresh_busy)" sizes_refresh ;;
        i|I|ш|Ш) step_detect; TUI_STEP=3; TUI_TITLE="$(_t menu.tool_set)" ;;
        +|=) for g in "${!GROUP_NAMES[@]}"; do EXP[$g]=1; done; tools_rows ;;
        -|_) [[ $r == [kv]:* ]] && { g=${r#?:}; r="g:${g%%:*}"; }
             for g in "${!GROUP_NAMES[@]}"; do EXP[$g]=0; done; EXPK=(); tools_rows; _tools_find "$r" ;;
      esac ;;
  esac
  tools_info
  return 0
}
# Определение стека по ссылке на репозиторий (как «индекс размеров», но выбор автоматический): отдельное меню — токен и кнопка «Проверить»,
# ниже список доступных репозиториев «сервис:автор/репозиторий» (для публичной ссылки без токена — сама ссылка; ничего нет — ошибка «ничего не найдено»).
# Выбранный репозиторий индексируется, результат заменяет выбор (detect_apply), итог — одна строка DT_MSG.
# «Проверить»: пустое поле — дальше ищутся только публичные репозитории; токен введён — он должен пройти проверку, иначе список не показывается,
# а причина выводится под полем токена.
_chk_detect_token() {
  [[ -n ${FV[0]} ]] || return 0
  if tui_busy "$(_t menu.checking_access)" detect_token_check "$RP_PLAT" "$RP_SERVER" "${FV[0]}"; then return 0; fi
  FORM_ERR=$(_t detect.token_bad); FORM_FOCUS=0; return 1
}
# Список доступных репозиториев: группы «Приватные» и «Публичные» (сразу раскрыты, как группы в «Инструментах») под отдельным нераскрываемым первым пунктом «Текущий репозиторий: автор/репозиторий»,
# у каждого репозитория своя строка с галочкой: «user  автор/репозиторий». Enter — определить стек по отмеченным (ничего не отмечено — по строке под курсором).
DR=(); declare -A DSEL=() DEXP=()
_dr_kind() { local i=$1 f; f=${DT_LIST[i]#*$'\t'}; f=${f#*$'\t'}; f=${f#*$'\t'}; f=${f%%$'\t'*}; [[ $f == org ]] && _t detect.kind_org || _t detect.kind_user; }
_dr_vis() { local f=${DT_LIST[$1]#*$'\t'}; f=${f#*$'\t'}; printf '%s' "${f%%$'\t'*}"; }
_dr_name() { local f=${DT_LIST[$1]%%$'\t'*}; printf '%s' "${f#*:}"; }
_dr_url() { local f=${DT_LIST[$1]#*$'\t'}; printf '%s' "${f%%$'\t'*}"; }
_dr_label() { local g=$1; case $g in priv) _t detect.grp_private ;; *) _t detect.grp_public ;; esac; }
_dr_members() { local g=$1 i v; DRM=(); for i in "${!DT_LIST[@]}"; do v=$(_dr_vis "$i"); [[ $v == current && $g == cur || $v == private && $g == priv || $v == public && $g == pub ]] && DRM+=("$i"); done; }
detect_rows() {
  local g i
  DR=()
  _dr_members cur; for i in "${DRM[@]}"; do DR+=("c:$i"); done   # «Текущий репозиторий: …» — отдельный пункт без группы, всегда первый
  for g in priv pub; do
    _dr_members "$g"; (( ${#DRM[@]} )) || continue
    DR+=("g:$g")
    (( ${DEXP[$g]:-1} )) && for i in "${DRM[@]}"; do DR+=("r:$i"); done
  done
  DR+=(go)
  TUI_N=${#DR[@]}
}
_dr_selcount() { local n=0 i; for i in "${!DSEL[@]}"; do (( ${DSEL[$i]} )) && n=$((n + 1)); done; echo "$n"; }
_dr_row() {
  local r=${DR[$1]} g i n m
  R_MC=$T_G
  case $r in
    g:*) g=${r#g:}; _dr_members "$g"; n=0; for i in "${DRM[@]}"; do (( ${DSEL[$i]:-0} )) && n=$((n + 1)); done
         if (( n == ${#DRM[@]} )); then m=x; elif (( n )); then m='~'; else m=' '; fi
         R_MARK="[$m]"; if (( ${DEXP[$g]:-1} )); then R_TEXT="v $(_dr_label "$g")"; else R_TEXT="> $(_dr_label "$g")"; fi; R_NOTE=${#DRM[@]} ;;
    c:*) i=${r#c:}; if (( ${DSEL[$i]:-0} )); then R_MARK="[x]"; else R_MARK="[ ]"; fi
         R_TEXT=$(_t detect.current_item "$(_dr_name "$i")") ;;
    r:*) i=${r#r:}; if (( ${DSEL[$i]:-0} )); then R_MARK="    [x]"; else R_MARK="    [ ]"; fi
         R_TEXT=$(printf '%-4s  %s' "$(_dr_kind "$i")" "$(_dr_name "$i")"); R_NOTE=$(case $(_dr_vis "$i") in private) _t detect.vis_private ;; public) _t detect.vis_public ;; *) _t detect.vis_current ;; esac) ;;
    go) R_TEXT=$(_t detect.go "$(_dr_selcount)") ;;
  esac
  return 0
}
_dr_key() {
  local r=${DR[CUR]} g i
  case $KEY in
    ENTER) if [[ $r == [rc]:* && $(_dr_selcount) == 0 ]]; then DSEL[${r:2}]=1; return 1; fi
           [[ $r == go && $(_dr_selcount) == 0 ]] && return 0
           [[ $r == g:* ]] && return 0
           return 1 ;;
    ESC) return 2 ;;
    SPACE) case $r in
             [rc]:*) i=${r:2}; DSEL[$i]=$(( 1 - ${DSEL[$i]:-0} )) ;;
             g:*) g=${r#g:}; _dr_members "$g"; local all=1; for i in "${DRM[@]}"; do (( ${DSEL[$i]:-0} )) || all=0; done
                  for i in "${DRM[@]}"; do DSEL[$i]=$(( 1 - all )); done ;;
             go) return 1 ;;
           esac ;;
    RIGHT) [[ $r == g:* ]] && { DEXP[${r#g:}]=1; detect_rows; } ;;
    LEFT) if [[ $r == g:* ]]; then DEXP[${r#g:}]=0; detect_rows
          elif [[ $r == r:* ]]; then i=${r#r:}; g=$(_dr_vis "$i"); [[ $g == current ]] && g=cur; [[ $g == private ]] && g=priv; [[ $g == public ]] && g=pub; DEXP[$g]=0; detect_rows
            for i in "${!DR[@]}"; do [[ ${DR[i]} == "g:$g" ]] && CUR=$i; done; fi ;;
    CHAR) case $KCH in a|A|ф|Ф) _dr_members cur; local all=1; for i in "${!DT_LIST[@]}"; do (( ${DSEL[$i]:-0} )) || all=0; done; for i in "${!DT_LIST[@]}"; do DSEL[$i]=$(( 1 - all )); done ;; esac ;;
  esac
  return 0
}
# Вложенный список не должен ломать внешний (дерево «Инструментов»): TUI_N, CUR и подвал возвращаются на место.
step_detect() {
  local n=$TUI_N c=${CUR:-0} f=${TUI_FOOT:-} rc=0
  _step_detect_run || rc=$?
  TUI_N=$n CUR=$c TUI_FOOT=$f
  return $rc
}
_step_detect_run() {
  local items i key url urls=() vis msg why
  while :; do
    form_reset
    UI_INFO=("$(_t detect.menu_info "$(repo_target_desc)")")
    form_add secret "$(_t detect.token)" "$DT_TOKEN" 0 "$(_t detect.token_hint)"
    FORM_BTN=$(_t detect.check); FORM_CHECK=_chk_detect_token
    ui_form "=3" "$(_t detect.title)" || return 1
    DT_TOKEN=${FV[0]}; FV=()
    tui_busy "$(_t detect.checking)" detect_list "$RP_PLAT" "$RP_SERVER" "$RP_PATH" "$RP_KIND" "$RP_URL" "$DT_TOKEN"
    case $DT_LIST_ERR in token) msg=$(_t detect.token_bad) ;; auth) msg=$(_t detect.no_access) ;; net) msg=$(_t detect.no_network) ;; *) msg=$(_t detect.nothing_found) ;; esac
    DSEL=(); DEXP=()
    # ничего не найдено: описание причины внизу формы, возврат к «Инструментам» только по Esc
    if (( ! ${#DT_LIST[@]} )); then FORM_ERR0=$msg; continue; fi
    if (( TUI && ${#DT_LIST[@]} )); then
      TUI_STEP=3; TUI_TITLE=$(_t detect.repos); TUI_INFO=(); for key in "${DT_SUMMARY[@]}"; do tui_info_add "$key"; done
      TUI_FOOT=$(_t detect.pick_hint); detect_rows
      if ! tui_list _dr_row "$TUI_N" _dr_key 0; then TUI_FOOT=""; TUI_INFO=(); continue; fi
      TUI_FOOT=""; TUI_INFO=()
      urls=(); for i in "${!DT_LIST[@]}"; do (( ${DSEL[$i]:-0} )) && urls+=("$(_dr_url "$i")"); done
      (( ${#urls[@]} )) || continue
    else
      items=()
      for i in "${!DT_LIST[@]}"; do
        vis=$(_dr_vis "$i")
        items+=("$((i + 1))|$(printf '%-4s  %s' "$(_dr_kind "$i")" "$(_dr_name "$i")")  [$(case $vis in current) _t detect.vis_current ;; private) _t detect.vis_private ;; *) _t detect.vis_public ;; esac)]||")
      done
      (( ${#DT_LIST[@]} )) || items+=("0|$msg||")
      items+=("b|$(_t detect.back)||")
      UI_INFO=("${DT_SUMMARY[@]}")
      ui_menu "=3" "$(_t detect.repos)" 1 "${items[@]}" || continue
      key=$MENU_KEY
      [[ $key == b || $key == 0 ]] && continue
      urls=("$(_dr_url "$((key - 1))")")
    fi
    tui_busy "$(_t detect.busy)" detect_apply_many "$DT_TOKEN" "${urls[@]}"
    _dt_mark_set "${urls[@]}"
    # индексация не удалась: причина внизу формы, выбор не меняется; выход — Esc
    why=$(detect_why "$DT_JSON")
    if [[ -n $why ]]; then FORM_ERR0=$(_t detect.index_failed "$why"); continue; fi
    return 0
  done
}
# Шаг «Инструменты»: в TUI — дерево с чекбоксами, иначе прежний экран с номерами групп. Код 1 — назад.
step_tools() {
  build_groups
  sel_init
  if (( TUI )); then
    TUI_STEP=3; TUI_TITLE="$(_t menu.tool_set)"; TUI_INFO=()
    tools_space_init; tools_info
    TUI_FOOT="$(_t menu.space_toggle_expand_d)"
    tools_rows
    while :; do
      tools_info; TUI_FOOT="$(_t menu.space_toggle_expand_d)"
      if ! tui_list _tools_row "$TUI_N" _tools_key 1; then TUI_FOOT=""; TUI_INFO=(); return 1; fi
      TUI_FOOT=""; TUI_INFO=()
      step_scope && break
    done
    DT_MSG=""; sel_save; env_args
    return 0
  fi
  while :; do choose_env || return 1; step_scope && break; done
  DT_MSG=""; sel_save; env_args
}

# ───────────────────────── шаги мастера ─────────────────────────
# Путь «по ссылке»: ссылка на репозиторий или организацию (owner/repo, ORG) -> площадка, сервер, имя раннера, папка.
# Выход: REPO (однозначная ссылка RP_URL — её получает скрипт раннера), REPO_MODE=1, SYS, RP_* (RP_KIND repo|org).
# Галочка «Организация» не показывается сразу: тип определяется по ссылке (один сегмент, /orgs/ORG, /groups/ГРУППА — организация). Неоднозначна
# только ссылка GitLab вида группа/проект (подгруппа или проект): при «Продолжить» поле появляется и спрашивает, второй «Продолжить» принимает выбор.
REPO_AMBIG_FOR=''
_repo_show() { [[ $1 != 2 ]] || [[ -n $REPO_AMBIG_FOR && ${FV[0]} == "$REPO_AMBIG_FOR" ]]; }
_chk_repo() {
  if ! repo_parse "${FV[0]}" "${FV[1]}" "$( (( ${FV[2]:-0} )) && echo org)"; then FORM_ERR=$RP_ERR; FORM_FOCUS=0; [[ $RP_ERR == *GitHub,* ]] && FORM_FOCUS=1; return 1; fi
  if [[ $RP_PLAT == gitlab && $RP_KIND == repo && ${FV[0]} != */groups/* && ${FV[0]} != "$REPO_AMBIG_FOR" ]]; then
    REPO_AMBIG_FOR=${FV[0]}; FORM_ERR=$(_t menu.org_ambiguous); FORM_FOCUS=2; return 1
  fi
  return 0
}
step_repo() { # код 1 — назад
  while :; do
    form_reset; REPO_AMBIG_FOR=''; (( REPO_ORG )) && REPO_AMBIG_FOR=${REPO_IN:-}
    form_add text "$(_t menu.repository_or_organization_link)" "${REPO_IN:-}" 1 \
      "https://github.com/owner/repo · https://github.com/ORG · https://gitlab.com/groups/GROUP · https://gitea.example.com/owner/repo · owner/repo · ORG"
    form_add choice "$(_t menu.service)" "${REPO_HINT:-auto}" 0 "$(_t menu.auto_from_link_short)" "auto/github/gitlab/gitea"
    form_add bool "$(_t menu.organization)" "${REPO_ORG:-0}" 0 "$(_t menu.organization_gitlab_group_runner)"
    FORM_CHECK=_chk_repo FORM_SHOW=_repo_show
    ui_form 1 "$(_t menu.repository_or_organization)" || return 1
    REPO_IN=${FV[0]}; REPO_HINT=${FV[1]}; REPO_ORG=${FV[2]:-0}; FV=()
    repo_parse "$REPO_IN" "$REPO_HINT" "$( (( REPO_ORG )) && echo org)" || continue
    REPO=$RP_URL
    REPO_MODE=1; R_NAME=$RP_NAME; R_URL=$RP_URL; R_FOLDER=$RP_NAME
    case $RP_PLAT in github) SYS=1 ;; gitlab) SYS=2 ;; gitea) SYS=3 ;; esac
    return 0
  done
}
# «Что получилось из ссылки» — после выбора способа установки (решение владельца): каталог уже с подпапкой режима
# (Docker — docker). Код 1 — «Изменить ссылку».
docker_sub() { [[ ${MODE:-native} == docker ]] && printf '/docker'; return 0; }
repo_confirm() {
  UI_INFO=("$(_t menu.service): $(case $RP_PLAT in github) echo GitHub ;; gitlab) echo GitLab ;; gitea) echo Gitea / Forgejo ;; esac)"
           "$(_t menu.server): $RP_SERVER" "$(_t menu.registration): $(repo_target_desc)"
           "$(_t menu.mode): $([[ $MODE == docker ]] && _t menu.docker_container_linux || _t menu.native_systemd)"
           "$(_t menu.runner_name): $RP_NAME" "$(_t menu.directory): ~/git-runner/$RP_NAME/$RP_PLAT$(docker_sub)")
  ui_menu "=2" "$(_t menu.what_link_gives)" 1 "1|$(_t menu.continue)||" "2|$(_t menu.change_link)||" || return 1
  [[ $MENU_KEY == 1 ]]
}
# «репозиторий o/r», «проект g/p», «организация ORG», «группа G» — для экранов и сводки
repo_target_desc() {
  case $RP_KIND:$RP_PLAT in
    org:gitlab) printf '%s %s' "$(_t menu.group)" "$RP_PATH" ;;
    org:*)      printf '%s %s' "$(_t menu.organization_2)" "$RP_PATH" ;;
    *:gitlab)   printf '%s %s' "$(_t menu.project)" "$RP_PATH" ;;
    *)          printf '%s %s' "$(_t menu.repository)" "$RP_PATH" ;;
  esac
}

# Шаг 1: площадка и действие -> SYS, ACTION, PLAT, SCRIPT, DEFUSER. Код 1 — выход.
# Удаление найденного раннера: список из реестра и поиска маркеров (uninstall.sh list). ACTION=uninst, REM_SEL, REM_ARGS.
_scan_runners() { mapfile -t rs < <(runners_scan); }   # заполняет rs вызывающей функции
step_pick_runner() { # код 1 — назад; ACTION остаётся remove — «указать вручную»
  local rs=() r i=0 items=() plat user base args mode
  tui_busy "$(_t menu.looking_installed_runners)" _scan_runners
  for r in "${rs[@]}"; do i=$((i+1)); IFS='|' read -r plat user base args mode <<<"$r"; items+=("$i|$plat · $mode · $user|$base|"); done
  (( ${#rs[@]} )) || UI_INFO=("$(_t menu.no_installed_runners_found)")
  ui_menu 1 "$(_t menu.which_runner_remove)" "$( (( ${#rs[@]} )) && echo 1 || echo m)" "${items[@]}" \
    "m|$(_t menu.enter_manually_platform_user)||" || return 1
  [[ $MENU_KEY == m ]] && return 0
  REM_SEL=${rs[MENU_KEY-1]}; IFS='|' read -r plat user base args mode <<<"$REM_SEL"
  ACTION=uninst; REM_ARGS=("$base" --yes); unset RUNNER_TOKEN
  ui_confirm "$(_t menu.delete_directory)" "$(_t menu.delete_runner_directory_too): $base" y || REM_ARGS+=(--keep-dir)
  if [[ $plat == github ]]; then
    form_reset
    UI_INFO=("$(_t menu.without_token_runner_removed)")
    form_add secret "$(_t menu.github_remove_token_may)" "" 0 "$(_t menu.input_hidden_3)"
    ui_form "=1" "$(_t menu.removal_token)" || return 1
    if [[ -n ${FV[0]} ]]; then export RUNNER_TOKEN=${FV[0]}; else REM_ARGS+=(--local); fi; FV=()
  fi
  return 0
}
# Удаление окружения раннера: найти, что поставил runner-setup (uninstall.sh items: раннеры, инструменты по шагам,
# служебные файлы, логи), отметить пункты (по умолчанию — всё), затем план (uninstall.sh all --only … --dry-run).
# Выход: ACTION=purge, PURGE_ARGS, PURGE_PLAN. Код 1 — назад.
PITEMS=(); PSEL=()
_purge_items() { mapfile -t PITEMS < <("$DIR/uninstall.sh" items 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | awk 'NF'); }
_purge_plan() { PURGE_PLAN=$("$DIR/uninstall.sh" all --dry-run "${PURGE_ARGS[@]}" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'); }
_purge_all_on() { local i; for i in "${!PITEMS[@]}"; do (( PSEL[i] )) || return 1; done; return 0; }
_purge_row() { # строка 0 — «всё», дальше пункты
  local k l d
  if (( $1 == 0 )); then R_MARK=$(_purge_all_on && echo '[x]' || echo '[ ]'); R_TEXT=$(_t menu.everything_found); R_NOTE="${#PITEMS[@]}"; return 0; fi
  IFS=$'\t' read -r k l d <<<"${PITEMS[$1-1]}"
  if (( PSEL[$1-1] )); then R_MARK="    [x]"; else R_MARK="    [ ]"; fi
  R_TEXT=$l; R_NOTE=$d; return 0
}
_purge_key() {
  local i v
  case $KEY in
    ENTER) return 1 ;; ESC) return 2 ;;
    SPACE) if (( CUR == 0 )); then v=1; _purge_all_on && v=0; for i in "${!PITEMS[@]}"; do PSEL[i]=$v; done
           else PSEL[CUR-1]=$(( 1 - PSEL[CUR-1] )); fi ;;
    CHAR) case $KCH in a|A|ф|Ф) v=1; _purge_all_on && v=0; for i in "${!PITEMS[@]}"; do PSEL[i]=$v; done ;; esac ;;
  esac
  return 0
}
_purge_pick() { # отметить пункты: TUI — список с чекбоксами, иначе номера через пробел. Код 1 — назад.
  local i k l d n
  if (( TUI )); then
    TUI_STEP=1; TUI_TITLE="$(_t menu.remove_runner_environment)"; TUI_INFO=()
    tui_info_add "$(_t menu.what_runner_setup_installed)" "$T_DM"
    TUI_FOOT="$(_t menu.space_toggle_all_enter)"
    if ! tui_list _purge_row $(( ${#PITEMS[@]} + 1 )) _purge_key 0; then TUI_FOOT=""; TUI_INFO=(); return 1; fi
    TUI_FOOT=""; TUI_INFO=(); return 0
  fi
  _plain_head 1 "$(_t menu.remove_runner_environment)"
  for i in "${!PITEMS[@]}"; do IFS=$'\t' read -r k l d <<<"${PITEMS[i]}"; echo "  $((i + 1))) $l ${D}($d)${RS}"; done
  echo; hr
  while :; do
    ask "$(_t menu.numbers_separated_by_spaces)" ""
    [[ $REPLY == 0 ]] && return 1
    if [[ -z $REPLY ]]; then for i in "${!PITEMS[@]}"; do PSEL[i]=1; done; return 0; fi
    for i in "${!PITEMS[@]}"; do PSEL[i]=0; done
    for n in $REPLY; do
      [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#PITEMS[@]} )) || { warn "$(_t menu.unknown_number): $n"; continue 2; }
      PSEL[n-1]=1
    done
    return 0
  done
}
step_purge_all() {
  local i k
  ACTION=purge
  tui_busy "$(_t menu.looking_what_runner_setup)" _purge_items
  if (( ! ${#PITEMS[@]} )); then
    UI_INFO=("$(_t menu.runner_setup_has_recorded)")
    ui_menu 1 "$(_t menu.remove_runner_environment)" 0 "0|$(_t menu.back)||" || true
    return 1
  fi
  PSEL=(); for i in "${!PITEMS[@]}"; do PSEL[i]=1; done
  while :; do
    _purge_pick || return 1
    PONLY=(); for i in "${!PITEMS[@]}"; do (( PSEL[i] )) && PONLY+=(--only "${PITEMS[i]%%$'\t'*}"); done
    (( ${#PONLY[@]} )) && break
    warn "$(_t menu.nothing_marked)"
  done
  _purge_all_on && PONLY=()   # всё отмечено — как прежнее «удалить всё»
  PURGE_ARGS=(--yes --local "${PONLY[@]}")
  ui_confirm "$(_t menu.remove_packages_too)" "$(_t menu.remove_packages_installed_by)" y || PURGE_ARGS+=(--keep-packages)
  tui_busy "$(_t menu.collecting_what_will_removed)" _purge_plan
  return 0
}

# Область установки инструментов: все пользователи или один -> SCOPE_ARGS. «Только для пользователя» — это
# пользователь, выбранный для раннера (RUSER, шаг «Пользователь»), а не тот, кто запустил меню; в «Подготовке
# окружения» без раннера — текущий пользователь. root своего ~/.local для раннера не даёт: там только «для всех».
SCOPE_ARGS=()
scope_user() { if [[ $ACTION == prepare ]]; then printf '%s' "${SUDO_USER:-}"; else printf '%s' "${RUSER:-}"; fi; }
# Привести SCOPE_ARGS к выбранному пользователю (после смены пользователя из сводки и т. п.)
scope_sync() {
  [[ ${SCOPE_ARGS[1]:-all} == user ]] || return 0
  local u; u=$(scope_user)
  if [[ -n $u && $u != root ]]; then SCOPE_ARGS=(--scope user --scope-user "$u"); else SCOPE_ARGS=(--scope all); fi
  env_args
}
step_scope() { # код 1 — назад
  local u; u=$(scope_user)
  [[ -n $u && $u != root ]] || { SCOPE_ARGS=(); return 0; }
  UI_INFO=("$(_t menu.one_user_tools_go)" "$(scope_machine_text)")
  [[ $ACTION == install ]] && UI_INFO+=("$(_t menu.user_one_runner_will): $u$(id "$u" >/dev/null 2>&1 || _t menu.created_before_tools_are).")
  ui_menu "=3" "$(_t menu.install_tools_whom)" "$([[ ${SCOPE_ARGS[1]:-all} == user ]] && echo 2 || echo 1)" \
    "1|$(_t menu.all_users)|/usr/local, /opt|" \
    "2|$(_t menu.only_user) $u|~$u/.local|" || return 1
  if [[ $MENU_KEY == 2 ]]; then SCOPE_ARGS=(--scope user --scope-user "$u"); else SCOPE_ARGS=(--scope all); fi
  return 0
}
# Служебный пользователь раннера создаётся скриптом раннера уже после окружения; при области «только пользователь»
# его домашняя папка нужна раньше — создаём так же, как ensure_user в common.sh (useradd --system, /home/ИМЯ).
scope_user_missing() { [[ $ACTION == install && ${SCOPE_ARGS[1]:-all} == user && $USER_KIND != new ]] && ! id "$RUSER" >/dev/null 2>&1; }
scope_user_cmd() { SCOPE_UCMD=(useradd --system --create-home --home-dir "/home/$RUSER" --shell /bin/bash "$RUSER"); }
# Оценка места: prepare-env.sh --estimate по выбранным инструментам (+ раннер) -> SPACE_DESC, SPACE_BAD
space_estimate() {
  local extra=() out mb
  if [[ $ACTION == install && -n ${DIRDESC:-} ]]; then
    mb=$(( $(size_of "runner-$PLAT") + $(size_of runner-work) )); [[ $MODE == docker ]] && mb=$(( mb + $(size_of runner-docker) ))
    extra=(--estimate-extra "$DIRDESC:$mb")
  fi
  SPACE_BAD=0; out=$("$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${extra[@]}" --estimate 2>&1) || SPACE_BAD=1
  SPACE_DESC=$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out" | sed -n '2,$p' | sed 's/^ *//; s/  */ /g' | paste -sd ';' - | sed 's/;/; /g')
}

# Папка логов: открыть в файловом менеджере (если есть графика), иначе показать путь и последние файлы
step_logs() {
  local d=$RS_LOG_DIR files=() opened=0 f
  [[ -d $d ]] || mkdir -p "$d" 2>/dev/null || true
  if [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]] && command -v xdg-open >/dev/null 2>&1; then
    if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then sudo -u "$SUDO_USER" -- xdg-open "$d" >/dev/null 2>&1 & opened=1
    else xdg-open "$d" >/dev/null 2>&1 & opened=1; fi
  fi
  mapfile -t files < <(ls -1t -- "$d" 2>/dev/null | head -n 12)
  if (( TUI )); then
    local p=("$(_t menu.log_folder) $d")
    (( opened )) && p+=("$(_t menu.opened_file_manager)")
    for f in "${files[@]}"; do p+=("  $f"); done
    tui_msg "$(_t menu.install_logs)" "${p[@]}"
  else
    echo; echo "$(_t menu.log_folder) $d"
    for f in "${files[@]}"; do echo "  $f"; done
    (( opened )) && echo "$(_t menu.opened_file_manager)"
  fi
  return 0
}
step_platform() {
  while :; do
    UI_INFO=()
    if is_wsl; then
      UI_INFO+=("$(_t menu.wsl_detected) (${WSL_DISTRO_NAME:-?}). systemd: $(has_systemd && echo "$(_t menu.enabled)" || echo "$(_t menu.disabled_you_will_offered)")")
    fi
    REPO_MODE=0
    # Главное меню (решение владельца): пункты GitHub/GitLab/Gitea «вручную» убраны — площадку, сервер и токен
    # (в т.ч. токен self-hosted раннера, введённый вручную) задаёт путь «r». Номера на экране -> внутренние SYS:
    # 1 -> 4 (окружение), 2 -> 5 (удаление раннеров), 3 -> 6 (удаление окружения), 4 -> 7 (логи).
    ui_menu 1 "$(_t menu.what_are_we_doing)" r \
      "r|$(_t menu.start_runner_setup)|$(_t menu.github_gitlab_gitea_repository)|" \
      "1|$(_t menu.prepare_environment_runner)|$(_t menu.tools_without_registering_runner)|" \
      "2|$(_t menu.remove_runners)||" \
      "3|$(_t menu.remove_runner_environment)|$(_t menu.find_what_installed_pick)|" \
      "4|$(_t menu.open_log_folder)|${RS_LOG_DIR}|" "0|$(_t menu.exit)||" || return 1
    case $MENU_KEY in 1) SYS=4 ;; 2) SYS=5 ;; 3) SYS=6 ;; 4) SYS=7 ;; *) SYS=$MENU_KEY ;; esac
    [[ $SYS == 0 ]] && return 1
    if [[ $SYS == 7 ]]; then step_logs; continue; fi
    ACTION=install
    if [[ $SYS == r ]]; then step_repo || continue; fi
    if [[ $SYS == 6 ]]; then step_purge_all || continue; return 0; fi
    if [[ $SYS == 5 ]]; then
      ACTION=remove
      step_pick_runner || continue
      [[ $ACTION == uninst ]] && return 0
      ui_menu "=1" "$(_t menu.which_runner_remove)" "" "1|GitHub||" "2|GitLab||" "3|Gitea||" || continue
      SYS=$MENU_KEY
    fi
    [[ $SYS == 4 ]] && ACTION=prepare
    case $SYS in 1) PLAT=github; SCRIPT=github-runner.sh; DEFUSER=runner ;; 2) PLAT=gitlab; SCRIPT=gitlab-runner.sh; DEFUSER=gitlab-runner ;; 3) PLAT=gitea; SCRIPT=gitea-runner.sh; DEFUSER=act_runner ;; esac
    return 0
  done
}

# Выбор пользователя: служебный (по умолчанию) / текущий / существующий / новый с нужными правами / root.
# Заполняет RUSER, USER_KIND (service|current|existing|new|root), NEW_GROUPS, NEW_SUDO, DOCKER_GROUP;
# пароль — в RUNNER_USER_PASSWORD (скрытый ввод).
list_users() { getent passwd | awk -F: '$3>=1000 && $3<60000 && $7!~/(nologin|false)$/ {print $1}'; }
# Пароль существующего пользователя (необязателен): проверяется сразу, три попытки
PW_TRIES=0
_chk_user_pw() {
  local p=${FV[0]}
  [[ -z $p ]] && return 0
  USER_PASSWORD=$p
  if tui_busy "$(_t menu.checking_password)" check_password "$RUSER"; then USER_PASSWORD=""; return 0; fi
  USER_PASSWORD=""; PW_TRIES=$(( PW_TRIES + 1 )); FV[0]=""
  (( PW_TRIES >= 3 )) && die "$(_t menu.could_not_log_as "$RUSER")"
  FORM_ERR="$(_t menu.wrong_password_attempt_3 "$PW_TRIES")"; FORM_FOCUS=0
  return 1
}
ask_user_password() { # $1 пользователь; код 1 — назад
  unset RUNNER_USER_PASSWORD; PW_TRIES=0
  form_reset
  form_add secret "$(_t menu.password_user) $1" "" 0 \
    "$(_t menu.optional_empty_login_checked)"
  FORM_CHECK=_chk_user_pw
  ui_form "=2" "$(_t menu.user_password) $1" || return 1
  if [[ -n ${FV[0]} ]]; then export RUNNER_USER_PASSWORD=${FV[0]}; (( TUI )) || log "$(_t menu.login_user_verified "$1")"; fi
  FV=(); return 0
}
_new_show() { [[ $1 != 2 || -n ${FV[1]} ]]; }   # «повторите пароль» — только если пароль введён
_chk_new_user() {
  local u=${FV[0]}
  if ! [[ $u =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then FORM_ERR="$(_t menu.allowed_lowercase_latin_letters)"; FORM_FOCUS=0; return 1; fi
  if id "$u" >/dev/null 2>&1; then FORM_ERR="$(_t menu.user_already_exists_choose "$u")"; FORM_FOCUS=0; return 1; fi
  if [[ ${FV[1]} != "${FV[2]}" ]]; then FORM_ERR="$(_t menu.passwords_do_not_match)"; FV[2]=""; FORM_FOCUS=2; return 1; fi
  return 0
}
step_new_user() { # код 1 — назад
  form_reset
  form_add text "$(_t menu.new_user_name)" "${NEW_NAME:-$DEFUSER}" 1 "$(_t menu.lowercase_latin_letters_digits)"
  form_add secret "$(_t menu.password)" "" 0 "$(_t menu.optional_empty_no_password)"
  form_add secret "$(_t menu.repeat_password)" "" 0 ""
  form_add bool "$(_t menu.docker_group)" 0 0 "$(_t menu.run_containers_without_sudo)"
  form_add bool "$(_t menu.administrator_sudo_with_password)" 0 0 "$(_t menu.sudo_wheel_group)"
  form_add bool "$(_t menu.passwordless_sudo_nopasswd)" 0 0 "$(_t menu.needed_if_jobs_install)"
  FORM_SHOW=_new_show FORM_CHECK=_chk_new_user
  ui_form "=2" "$(_t menu.new_user_rights)" || return 1
  RUSER=${FV[0]}; NEW_NAME=$RUSER
  unset RUNNER_USER_PASSWORD; [[ -n ${FV[1]} ]] && export RUNNER_USER_PASSWORD=${FV[1]}
  NEW_GROUPS=""; (( FV[3] )) && NEW_GROUPS="docker"
  NEW_SUDO=none; (( FV[4] )) && NEW_SUDO=password; (( FV[5] )) && NEW_SUDO=nopasswd
  FV=(); return 0
}
# Существующий пользователь: в TUI — список, в обычном режиме — номер или имя
pick_existing_user() { # код 1 — назад
  local users=() i items=() line
  mapfile -t users < <(list_users)
  if (( TUI )); then
    for i in "${!users[@]}"; do items+=("$((i + 1))|${users[i]}||"); done
    items+=("m|$(_t menu.enter_name_manually)$SYM_ELL||")
    ui_menu 2 "$(_t menu.existing_users)" 1 "${items[@]}" || return 1
    if [[ $MENU_KEY == m ]]; then
      form_reset; form_add text "$(_t menu.user)" "${RUSER:-$DEFUSER}" 1 ""
      FORM_CHECK=_chk_exists
      ui_form 2 "$(_t menu.existing_user_name)" || return 1
      RUSER=${FV[0]}
    else RUSER=${users[MENU_KEY - 1]}; fi
    return 0
  fi
  if ((${#users[@]})); then
    echo; echo "${B}$(_t menu.existing_users)${RS}:"; for i in "${!users[@]}"; do printf '  %2d) %s\n' $((i+1)) "${users[i]}"; done
    hint "$(_t menu.number_from_list_or)"
  fi
  while :; do
    ask "$(_t menu.user)" "${users[0]:-$DEFUSER}"; line=$REPLY
    [[ $line =~ ^[0-9]+$ && $line -ge 1 && $line -le ${#users[@]} ]] && line=${users[line-1]}
    if id "$line" >/dev/null 2>&1; then RUSER=$line; break; else warn "$(_t menu.user_not_found "$line")"; fi
  done
  return 0
}
_chk_exists() { id "${FV[0]}" >/dev/null 2>&1 && return 0; FORM_ERR="$(_t menu.user_not_found "${FV[0]}")"; FORM_FOCUS=0; return 1; }

# Доступ раннера GitHub к Docker (группа docker) для служебного пользователя в нативном режиме: по умолчанию нет
ask_docker_group() {
  DOCKER_GROUP=0
  [[ $ACTION == install && $PLAT == github && ${MODE:-native} == native ]] || return 0
  ui_confirm "$(_t menu.docker_access)" "$(_t menu.add_docker_group_needed "$RUSER")" n && DOCKER_GROUP=1
  return 0
}
# Предупредить, если у выбранного пользователя есть sudo или группа docker (это равно root)
warn_user_groups() {
  local g bad=()
  [[ $ACTION == install ]] || return 0
  for g in $(id -nG "$1" 2>/dev/null); do case $g in sudo|wheel|admin|docker) bad+=("$g") ;; esac; done
  ((${#bad[@]})) || return 0
  ui_confirm "$(_t menu.user_rights)" "$(_t menu.user_groups_jobs_can "$1" "${bad[*]}")" n
}
step_user() { # код 1 — назад
  local cur=${SUDO_USER:-root} svc=$DEFUSER items
  while :; do
    unset RUNNER_USER_PASSWORD; USER_KIND=service; NEW_GROUPS=""; NEW_SUDO=none; DOCKER_GROUP=0
    UI_INFO=("$(_t menu.docker_socket_access_sudo)")
    items=("1|$(_t menu.service_user): $svc|$(_t menu.no_sudo_no_docker)|")
    items+=("2|$(_t menu.current_user): $cur|$(_t menu.not_recommended_jobs_see)|$([[ $cur == root ]] && echo off)")   # номер 2 остаётся на месте, у root пункт недоступен (ниже есть «Суперпользователь»)
    items+=("3|$(_t menu.choose_existing_user)||"
      "4|$(_t menu.create_new_user_with)||$([[ $ACTION == install ]] || echo off)"
      "5|$(_t menu.superuser): root|$(_t menu.full_access_host_not)|")
    ui_menu "=2" "$(_t menu.user_runner_will_run)" 1 "${items[@]}" || return 1
    case $MENU_KEY in
      1) RUSER=$svc; USER_KIND=service
         if id "$svc" >/dev/null 2>&1; then warn_user_groups "$svc" || continue; fi
         ask_docker_group; return 0 ;;
      2) [[ $cur == root ]] && continue   # пункт недоступен у root
         RUSER=$cur; USER_KIND=current
         warn_user_groups "$cur" || continue
         [[ $ACTION == install ]] && { ask_user_password "$RUSER" || continue; }
         return 0 ;;
      3) pick_existing_user || continue
         USER_KIND=existing
         if [[ $RUSER == root ]]; then USER_KIND=root; else warn_user_groups "$RUSER" || continue; fi
         [[ $ACTION == install && $USER_KIND == existing ]] && { ask_user_password "$RUSER" || continue; }
         return 0 ;;
      4) USER_KIND=new; step_new_user || continue; return 0 ;;
      5) RUSER=root; USER_KIND=root
         if [[ $ACTION == install ]]; then
           ui_confirm "$(_t menu.runner_as_root)" "$(_t menu.runner_as_root_executes)" n || continue
         fi
         return 0 ;;
    esac
  done
}

# Шаг 2: способ установки, пользователь (с проверкой входа и паролем) и каталог -> COMMON_ARGS. Код 1 — назад.
step_place() {
  local s=0 home
  [[ $ACTION == install ]] || { s=1; (( TUI )) || header 2 "$(_t menu.user_directory)"; }
  while :; do
    case $s in
      0) ui_menu 2 "$(_t menu.install_mode)" "$([[ ${MODE:-native} == docker ]] && echo 2 || echo 1)" \
           "1|$(_t menu.native_systemd_service)||" \
           "2|$(_t menu.docker_container)||" || return 1
         if [[ $MENU_KEY == 2 ]]; then MODE=docker; else MODE=native; fi
         if (( REPO_MODE )) && ! repo_confirm; then step_repo || return 1; continue; fi   # «Изменить ссылку» — снова форма ссылки
         s=1 ;;
      1) if step_user; then s=2; elif [[ $ACTION == install ]]; then s=0; else return 1; fi ;;
      2) home=$(getent passwd "$RUSER" | cut -d: -f6 || true); home=${home:-/home/$RUSER}; [[ $RUSER == root && -z $(getent passwd root) ]] && home=/root
         # по ссылке каталог по умолчанию — от ссылки, отдельного экрана нет (он уже показан в «Что получилось из ссылки»);
         # выбрать другой — «2 — пользователь и каталог» в сводке (тогда DIR_KIND уже задан и экран показывается)
         if (( REPO_MODE )) && [[ $ACTION == install && -z ${DIR_KIND:-} ]]; then
           DIR_KIND=2; R_FOLDER=$RP_NAME; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)"
           COMMON_ARGS=(--mode "$MODE" --user "$RUSER" --folder "$DIR_VAL"); (( ${DOCKER_GROUP:-0} )) && COMMON_ARGS+=(--docker-group); return 0
         fi
         UI_INFO=("$(_t menu.docker_mode_files_are)")
         ui_menu "=2" "$(_t menu.runner_directory)" "$( (( REPO_MODE )) && echo r || echo 1)" \
           "r|$home/git-runner/$RP_NAME/$PLAT$(docker_sub)|$(_t menu.from_link)|$( (( REPO_MODE )) || echo off)" \
           "1|$home/runner$(docker_sub)|$( (( REPO_MODE )) || _t menu.default)|" \
           "2|$home/git-runner/<$(_t menu.name)>/$PLAT$(docker_sub)||" \
           "3|$(_t menu.custom_path)||" || { s=1; continue; }
         DIR_KIND=$MENU_KEY; DIRDESC="$home/runner$(docker_sub)"; DIR_VAL=""
         case $DIR_KIND in
           r) DIR_KIND=2; R_FOLDER=$RP_NAME; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)" ;;
           2) form_reset
              form_add name "$(_t menu.runner_name_folder)" "${R_FOLDER:-}" 1 "$(_t menu.lowercase_latin_letters_digits_2)"
              ui_form "=2" "$(_t menu.runner_name)" || continue
              R_FOLDER=${FV[0]}; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)" ;;
           3) form_reset; form_add text "$(_t menu.full_path)" "${R_DIR:-}" 1 ""
              ui_form "=2" "$(_t menu.runner_directory)" || continue
              R_DIR=${FV[0]}; DIR_VAL=$R_DIR; DIRDESC=$R_DIR ;;
         esac
         COMMON_ARGS=(); [[ $ACTION == install ]] && COMMON_ARGS+=(--mode "$MODE")
         COMMON_ARGS+=(--user "$RUSER"); [[ $ACTION == install ]] && (( ${DOCKER_GROUP:-0} )) && COMMON_ARGS+=(--docker-group)
         case $DIR_KIND in 2) COMMON_ARGS+=(--folder "$DIR_VAL") ;; 3) COMMON_ARGS+=(--dir "$DIR_VAL") ;; esac
         return 0 ;;
    esac
  done
}

# Шаг 4: регистрация (токен вводится здесь, скрыто) -> REG_ARGS. Код 1 — назад.
_reg_show() { # GitLab: образ — только для executor docker; docker.sock — только в Docker-режиме
  case $SYS:$1 in
    2:4) [[ ${FV[3]} == docker ]] ;;
    2:5) [[ ${FV[3]} == docker && $MODE == docker ]] ;;
    *) return 0 ;;
  esac
}
# Одноразовый раннер: кратко о плюсах и минусах (то же — в README)
eph_hint() { _t menu.one_job_per_registration; }
# Путь «по ссылке»: личный токен (PAT) / вход gh / токен self-hosted раннера — проверяются сразу
_repo_reg_show() {
  case $SYS:$1 in
    2:3) [[ ${FV[2]} == docker ]] ;;
    2:4) [[ ${FV[2]} == docker && $MODE == docker ]] ;;
    1:4|3:4) [[ $MODE == docker ]] ;;
    1:5) [[ $RP_KIND == org ]] ;;   # группа раннеров — только у раннера организации GitHub
    *) return 0 ;;
  esac
}
# Проверка доступа идёт по сети (gh, API площадки) — пока она идёт, в углу крутится значок (tui_busy)
_chk_repo_reg() { tui_busy "$(if [[ $RP_KIND == org ]]; then _t menu.checking_organization_access; else _t menu.checking_repository_access; fi)" _check_repo_access; }
_check_repo_access() {
  local kind eph=0
  [[ $SYS != 2 ]] && eph=${FV[3]:-0}
  RUNNER_API_TOKEN=${FV[0]} RUNNER_TOKEN=${FV[1]}
  kind=$(forge_auth_kind "$RP_PLAT" "$RP_SERVER")
  if [[ -z $kind ]]; then
    FORM_ERR=$(case $SYS in 1) _t menu.gh_login_gh_auth "$(tok_pat)" "$(tok_runner)" ;;
                            *) _t menu.or_needed "$(tok_pat)" "$(tok_runner)" ;; esac)
    FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1
  fi
  if [[ $SYS == 1 && $eph == 1 && $kind == reg ]]; then
    FORM_ERR=$(_t menu.ephemeral_github_runner_needs)
    FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1
  fi
  if [[ $kind != reg ]] && ! tui_busy "$(_t menu.checking_access)" forge_check "$RP_PLAT" "$RP_SERVER" "$RP_PATH"; then FORM_ERR=$RP_ERR; FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1; fi
  unset RUNNER_API_TOKEN RUNNER_TOKEN
  return 0
}
step_register_repo() {
  local tok_hint sock_hint ghn pat_gh pat_gl pat_gt
  sock_hint="$(_t menu.needed_docker_jobs_workflows)"
  tok_hint="$(_t menu.input_hidden_token_goes)"
  # Права личного токена (PAT): для репозитория — администратор репозитория, для организации — её владелец (см. forge.sh _org_need)
  if [[ $RP_KIND == org ]]; then
    pat_gh=$(_t menu.classic_admin_org_fine)
    pat_gl=$(_t menu.create_runner_scope_owner)
    pat_gt=$(_t menu.write_organization_scope_you)
  else
    pat_gh=$(_t menu.fine_grained_this_repository)
    pat_gl=$(_t menu.create_runner_scope_maintainer)
    pat_gt=$(_t menu.write_repository_scope_you)
  fi
  form_reset
  case $SYS in
    1) ghn=""; tui_busy "$(_t menu.checking_gh_login)" gh_logged_in "$RP_SERVER" && ghn=" $(_t menu.gh_logged_now_you)"
       UI_INFO=("$(_t menu.token_can_obtained_two)$ghn")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gh $tok_hint"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 0 "$(_t menu.only_without_personal_access)"
       form_add text "$(_t menu.labels_comma_separated)" "${R_LABELS:-}" 0 "$(_t menu.optional_self_hosted_os)"
       form_add bool "$(_t menu.ephemeral_one_off)" "${R_EPH:-0}" 0 "$(eph_hint)"
       form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$sock_hint"
       form_add text "$(_t menu.runner_group)" "${R_GROUP:-}" 0 "$(_t menu.optional_organization_only_group)" ;;
    2) UI_INFO=("$(_t menu.two_ways_fill_one)")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gl $tok_hint"
       form_add secret "$(tok_field manual) (glrt-...)" "${RUNNER_TOKEN:-}" 0 "$(_t menu.only_without_personal_access_2)"
       form_add choice "Executor" "${R_EXEC:-shell}" 0 "$(_t menu.shell_jobs_host_docker)" "shell/docker"
       form_add text "$(_t menu.default_docker_image)" "${R_IMAGE:-alpine:latest}" 0 ""
       form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$(_t menu.docker_executor_container_needs)" ;;
    3) UI_INFO=("$(_t menu.token_can_obtained_two)")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gt $tok_hint"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 0 "$(_t menu.only_without_personal_access_3)"
       form_add text "$(_t menu.labels)" "${R_LABELS:-}" 0 "$(_t menu.optional_required_labels_are) ubuntu-latest:docker://node:20-bookworm"
       form_add bool "$(_t menu.ephemeral_one_off)" "${R_EPH:-0}" 0 "$(eph_hint)"
       form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$sock_hint" ;;
  esac
  FORM_SHOW=_repo_reg_show FORM_CHECK=_chk_repo_reg
  ui_form 4 "$(if [[ $RP_KIND == org ]]; then _t menu.organization_access; else _t menu.repository_access; fi) · $RP_PATH" || return 1
  unset RUNNER_API_TOKEN RUNNER_TOKEN
  [[ -n ${FV[0]} ]] && export RUNNER_API_TOKEN=${FV[0]}
  [[ -n ${FV[1]} ]] && export RUNNER_TOKEN=${FV[1]}
  R_URL=$RP_URL; R_NAME=$RP_NAME; R_LABELS=""; R_EPH=0; R_SOCK=0; R_GROUP=
  REG_ARGS=(--repo "$REPO" --name "$R_NAME")
  case $SYS in
    1|3) R_LABELS=${FV[2]}; R_EPH=${FV[3]}; R_SOCK=${FV[4]:-0}
         [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
         R_GROUP=''; [[ $SYS == 1 && $RP_KIND == org ]] && R_GROUP=${FV[5]:-}
         [[ -n $R_GROUP ]] && REG_ARGS+=(--group "$R_GROUP")
         (( R_EPH )) && REG_ARGS+=(--ephemeral) ;;
    2)   R_EXEC=${FV[2]}; R_IMAGE=${FV[3]}; R_SOCK=${FV[4]}
         REG_ARGS+=(--executor "$R_EXEC"); [[ $R_EXEC == docker ]] && REG_ARGS+=(--image "$R_IMAGE") ;;
  esac
  [[ $MODE == docker ]] && (( R_SOCK )) && { [[ $SYS != 2 || $R_EXEC == docker ]]; } && REG_ARGS+=(--docker-socket)
  FV=(); return 0
}
step_register() {
  (( REPO_MODE )) && { step_register_repo; return; }
  local tok_hint sock_hint
  sock_hint="$(_t menu.needed_docker_jobs_workflows)"
  form_reset
  case $SYS in
    1) UI_INFO=("$(_t menu.token): Settings -> Actions -> Runners -> New self-hosted runner ($(_t menu.valid_about_hour)).")
       form_add text "$(_t menu.repository_or_organization_url)" "${R_URL:-}" 1 "https://github.com/OWNER[/REPO]"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 1 "$(_t menu.input_hidden_token_passed)"
       form_add text "$(_t menu.runner_name)" "${R_NAME:-$(hostname)}" 0 ""
       form_add text "$(_t menu.labels_comma_separated)" "${R_LABELS:-}" 0 "$(_t menu.optional_self_hosted_os)"
       form_add bool "$(_t menu.ephemeral_one_off)" "${R_EPH:-0}" 0 "$(eph_hint) $(_t menu.re_registration_needs_gh)"
       [[ $MODE == docker ]] && form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$sock_hint" ;;
    2) UI_INFO=("$(_t menu.token): Settings -> CI/CD -> Runners -> New project runner (glrt-...).")
       form_add text "URL GitLab" "${R_URL:-https://gitlab.com}" 0 ""
       form_add secret "$(tok_field manual) (glrt-...)" "${RUNNER_TOKEN:-}" 1 "$(_t menu.input_hidden_token_passed)"
       form_add text "$(_t menu.runner_name)" "${R_NAME:-$(hostname)}" 0 ""
       form_add choice "Executor" "${R_EXEC:-shell}" 0 "$(_t menu.shell_jobs_host_docker_2)" "shell/docker"
       form_add text "$(_t menu.default_docker_image)" "${R_IMAGE:-alpine:latest}" 0 ""
       form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$(_t menu.docker_executor_container_needs)" ;;
    3) UI_INFO=("$(_t menu.token): Settings -> Actions -> Runners -> Create new runner.")
       form_add text "URL Gitea/Forgejo" "${R_URL:-}" 1 ""
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 1 "$(_t menu.input_hidden_token_passed_2)"
       form_add text "$(_t menu.runner_name)" "${R_NAME:-$(hostname)}" 0 ""
       form_add text "$(_t menu.labels)" "${R_LABELS:-}" 0 "$(_t menu.optional_required_labels_are) ubuntu-latest:docker://node:20-bookworm"
       form_add bool "$(_t menu.ephemeral_one_off)" "${R_EPH:-0}" 0 "$(eph_hint)"
       [[ $MODE == docker ]] && form_add bool "$(_t menu.pass_docker_sock)" "${R_SOCK:-0}" 0 "$sock_hint" ;;
  esac
  FORM_SHOW=_reg_show
  ui_form 4 "$(_t menu.runner_registration_token)" || return 1
  REG_ARGS=(); R_LABELS=""; R_EPH=0; R_SOCK=0; R_GROUP=; unset RUNNER_API_TOKEN
  R_URL=${FV[0]}; export RUNNER_TOKEN=${FV[1]}; R_NAME=${FV[2]}
  REG_ARGS+=(--url "$R_URL" --name "$R_NAME")
  case $SYS in
    1) R_LABELS=${FV[3]}; R_EPH=${FV[4]}; R_SOCK=${FV[5]:-0}
       [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
       (( R_EPH )) && REG_ARGS+=(--ephemeral)
       [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket) ;;
    2) R_EXEC=${FV[3]}; R_IMAGE=${FV[4]}; R_SOCK=${FV[5]}
       REG_ARGS+=(--executor "$R_EXEC")
       if [[ $R_EXEC == docker ]]; then REG_ARGS+=(--image "$R_IMAGE"); [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket); fi ;;
    3) R_LABELS=${FV[3]}; R_EPH=${FV[4]}; R_SOCK=${FV[5]:-0}
       [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
       (( R_EPH )) && REG_ARGS+=(--ephemeral)
       [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket) ;;
  esac
  FV=(); return 0
}
# Remove-токен GitHub (для удаления раннера). Код 1 — назад.
ask_remove_token() { # $1 — заголовок
  form_reset
  UI_INFO=("Remove $(_t menu.token_2): Settings -> Actions -> Runners -> $(_t menu.your_runner) -> Remove.")
  form_add secret "$(_t menu.github_remove_token)" "" 1 "$(_t menu.input_hidden_3)"
  ui_form 3 "$1" || return 1
  REPLY=${FV[0]}; FV=(); return 0
}
step_remove_token() {
  unset RUNNER_TOKEN
  [[ $SYS == 1 ]] || return 0
  ask_remove_token "$(_t menu.removal_token)" || return 1
  export RUNNER_TOKEN=$REPLY; return 0
}

# Описание выбранного пользователя для сводки
user_desc() {
  local pw="$(_t menu.no_password)"
  [[ -n ${RUNNER_USER_PASSWORD:-} ]] && { [[ $USER_KIND == new ]] && pw="$(_t menu.password_set)" || pw="$(_t menu.password_set_login_verified)"; }
  case $USER_KIND in
    service)  echo "$(_t menu.service_no_sudo_docker): $( (( ${DOCKER_GROUP:-0} )) && _t menu.yes_root || _t menu.no)" ;;
    root)     _t menu.superuser_full_access_host ;;
    current)  echo "$(_t menu.current_not_recommended); $pw" ;;
    existing) echo "$(_t menu.existing); $pw" ;;
    new)      echo "$(_t menu.will_created); $pw; docker: $([[ $NEW_GROUPS == *docker* ]] && echo "$(_t menu.yes)" || echo "$(_t menu.no)"); sudo: $(case $NEW_SUDO in none) _t menu.no ;; password) _t menu.with_password ;; nopasswd) _t menu.passwordless ;; esac)" ;;
  esac
}
# Откуда возьмётся токен self-hosted раннера (для сводки; сами токены не показываются)
token_desc() {
  if [[ $ACTION == install ]]; then
    _t menu.after_environment_prepared_token; return 0
  elif [[ -n ${RUNNER_API_TOKEN:-} ]]; then
    _t menu.automatic_via_api_personal "${#RUNNER_API_TOKEN}"
    (( ${R_EPH:-0} )) && _t menu.kept_etc_runner_setup
  elif [[ -n ${RUNNER_TOKEN:-} ]]; then _t menu.manual_token_entered_chars "${#RUNNER_TOKEN}"
  elif (( REPO_MODE )) && [[ $SYS == 1 ]]; then
    _t menu.automatic_via_gh_logged
    (( ${R_EPH:-0} )) && _t menu.gh_login_token_kept
  else _t menu.not_set; fi
  return 0
}
# Строки сводки -> SR ("Ключ|Значение")
summary_rows() {
  local lbl=("" "GitHub Actions" "GitLab Runner" "Gitea / Forgejo")
  SR=()
  [[ $ACTION == install || $ACTION == prepare ]] && scope_sync
  case $ACTION in
    prepare) SR+=("$(_t menu.action)|$(_t menu.environment_preparation)" "$(_t menu.tools)|$(tools_summary)") ;;
    uninst)  IFS='|' read -r plat user base args mode <<<"$REM_SEL"
             SR+=("$(_t menu.action)|$(_t menu.remove_runner) $plat ($mode)" "$(_t menu.user)|$user" "$(_t menu.directory)|$base $([[ " ${REM_ARGS[*]} " == *" --keep-dir "* ]] && _t menu.keep || _t menu.delete)")
             [[ $plat == github ]] && SR+=("$(_t menu.token)|$([[ " ${REM_ARGS[*]} " == *" --local "* ]] && _t menu.none_remove_this_machine || _t menu.entered_hidden)") ;;
    purge)   SR+=("$(_t menu.action)|$(_t menu.remove_runner_environment)")
             SR+=("$(_t menu.packages)|$([[ " ${PURGE_ARGS[*]} " == *" --keep-packages "* ]] && _t menu.keep_2 || _t menu.remove_only_those_runner)")
             while IFS= read -r l; do [[ -n $l ]] && SR+=("|$l"); done <<<"$PURGE_PLAN" ;;
    remove)  SR+=("$(_t menu.action)|$(_t menu.remove_runner) ${lbl[SYS]}" "$(_t menu.user)|$RUSER" "$(_t menu.directory)|$DIRDESC")
             [[ $SYS == 1 ]] && SR+=("$(_t menu.token)|$(_t menu.entered_chars_hidden "${#RUNNER_TOKEN}")") ;;
    install) SR+=("$(_t menu.platform)|${lbl[SYS]}" "$(_t menu.mode)|$([[ $MODE == docker ]] && echo Docker || _t menu.native_systemd)"
                  "$(_t menu.user)|$RUSER  ($(user_desc))" "$(_t menu.directory)|$DIRDESC" "$(_t menu.tools)|$(tools_summary)"
                  "URL|$R_URL" "$(_t menu.token)|$(token_desc)" "$(_t menu.runner_name)|$R_NAME")
             (( REPO_MODE )) && SR+=("$(_t menu.registration)|$(repo_target_desc) ($RP_SERVER)")
             [[ -n ${R_GROUP:-} ]] && SR+=("$(_t menu.runner_group)|$R_GROUP")
             # итоговые метки: обязательные (self-hosted, ОС, архитектура, docker) + свои; по ним раннер получает задания
             local forge; forge=$(sys_forge)
             SR+=("$(labels_title "$forge")|$(runner_labels "$forge" Linux "$MODE" "") $(_t menu.your_own_after_environment)")
             (( ${R_EPH:-0} )) && SR+=("Ephemeral|$(_t menu.yes_new_registration_every)") ;;
  esac
  if [[ $ACTION == install || $ACTION == prepare ]]; then
    SR+=("$(_t menu.scope)|$([[ ${SCOPE_ARGS[1]:-all} == user ]] && echo "$(_t menu.user_only) ${SCOPE_ARGS[3]} (~/.local)" || _t menu.all_users_2)")
    [[ ${SCOPE_ARGS[1]:-all} == user ]] && SR+=("|! $(_t menu.system_packages_docker_repositories)")
    tui_busy "$(_t menu.estimating_disk_space)" space_estimate
    local bad=''; (( SPACE_BAD )) && bad=$(_t menu.not_enough_install_will)
    SR+=("$(_t menu.disk_space)|$bad$SPACE_DESC")
  fi
  lic_rows
  act_rows
  return 0
}
# Шаги, где нужен ваш ввод или действие кроме лицензий (каталог ACT_DB — linux/licenses.sh) -> строки сводки
act_rows() {
  [[ $ACTION == install || $ACTION == prepare ]] || return 0
  act_needed "${ENV_ARGS[@]}" "${SCOPE_ARGS[@]}"
  local id first=1
  for id in "${ACT_NEED[@]}"; do
    act_text "$id"
    if (( first )); then SR+=("! $(_t menu.needed_from_you)|$LF"); first=0; else SR+=("|$LF"); fi
  done
  return 0
}
# Лицензии сторонних компаний, которые встретятся при установке (каталог — linux/licenses.sh) -> строки сводки
MENU_LIC_AUTO=0
lic_rows() {
  [[ $ACTION == install || $ACTION == prepare ]] || return 0
  lic_needed "${ENV_ARGS[@]}" --base
  (( ${#LIC_NEED[@]} )) || return 0
  local id first=1
  for id in "${LIC_NEED[@]}"; do
    lic_vendor "$id"; local v=$LF; lic_terms "$id"
    if (( first )); then SR+=("$SYM_LIC $(_t menu.licenses)|$v — $LF"); first=0; else SR+=("|$v — $LF"); fi
  done
  if (( MENU_LIC_AUTO )); then SR+=("|$(_t menu.accepted_automatically_enabled_below)")
  else SR+=("|$(_t menu.consent_asked_at_each)"); fi
  return 0
}
# флаг для prepare-env.sh; LIC_AUTO=1 в окружении — для остальных скриптов (zypper в скриптах раннеров)
lic_menu_args() { LIC_ARGS=(); (( MENU_LIC_AUTO )) && { LIC_ARGS=(--accept-licenses); export LIC_AUTO=1; }; return 0; }
# Окно во время установки: скрипт ждёт согласия с условиями (pg_run в tui.sh вызывает pg_ask ID) -> REPLY=y|n
pg_ask() {
  local id=$1 v t u n
  lic_vendor "$id"; v=$LF; lic_terms "$id"; t=$LF; lic_url "$id"; u=$LF; lic_note "$id"; n=$LF
  TUI_TITLE="$SYM_LIC $(_t menu.license_agreement)"; TUI_INFO=()
  tui_info_add "$(_t menu.this_step_needs_your)" "$T_DM"
  TUI_INFO+=("")
  tui_info_add "$v — $t" "$T_B"
  [[ -n $u ]] && tui_info_add "$u" "$T_C"
  [[ -n $n ]] && tui_info_add "$n" "$T_DM"
  TUI_FOOT="$(_t menu.v_move_enter_answer)"
  REPLY=n
  if tui_menu n "y|$(_t menu.accept_terms)||" "n|$(_t menu.decline_component_skipped)||"; then
    [[ $MENU_KEY == y ]] && REPLY=y
  fi
  TUI_INFO=()
  return 0
}
# Шаг 5: сводка -> SUM_CHOICE: run | place | tools | token | restart | cancel
row() { printf '  %s%s%s %s\n' "$D" "$(_pad "$1" 14)" "$RS" "$2"; }
step_summary() {
  local r
  summary_rows
  if (( TUI )); then
    UI_INFO=(); TUI_INFO=()
    for r in "${SR[@]}"; do tui_fit "${r%%|*}" 14; tui_fit "$T_DM$FIT$T_0 ${r#*|}" $(( TUI_IW + ${#T_DM} + ${#T_0} )); TUI_INFO+=("$FIT"); done
    TUI_STEP=5; TUI_TITLE="$(_t menu.review_settings)"
    TUI_FOOT="$(_t menu.v_move_enter_select)"
    if ! tui_menu r "r|> $(_t menu.run)||" \
         "1|$(_t menu.start_over)||" \
         "2|$(_t menu.change_user_directory)||$([[ $ACTION == prepare || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "3|$(_t menu.change_tools)||$([[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "4|$(_t menu.change_token_registration)||$([[ $ACTION == prepare || $ACTION == install || $ACTION == uninst || $ACTION == purge || ( $ACTION == remove && $SYS != 1 ) ]] && echo off)" \
         "l|$( (( MENU_LIC_AUTO )) && echo '[x]' || echo '[ ]') $(_t menu.automatically_accept_license_terms)||$([[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "0|$(_t menu.cancel)||"; then TUI_INFO=(); SUM_CHOICE=back; return 0; fi
    TUI_INFO=()
  else
    header 5 "$(_t menu.review_settings)"
    for r in "${SR[@]}"; do row "${r%%|*}" "${r#*|}"; done
    echo; hr
    hint "$(_t menu.enter_run_2_user)"
    [[ $ACTION != remove ]] && hint "$(_t menu.l_automatically_accept_license): $( (( MENU_LIC_AUTO )) && _t menu.on || _t menu.off)"
    ask "$(_t menu.choice)" "$(_t menu.run_2)"
    case $REPLY in запустить|run|y|Y|д|Д|"") MENU_KEY=r ;; *) MENU_KEY=$REPLY ;; esac
  fi
  case $MENU_KEY in
    r) SUM_CHOICE=run ;; 0) SUM_CHOICE=cancel ;; 1) SUM_CHOICE=restart ;;
    l|L|д|Д) [[ $ACTION != remove && $ACTION != uninst && $ACTION != purge ]] && MENU_LIC_AUTO=$(( 1 - MENU_LIC_AUTO )); SUM_CHOICE=stay ;;
    2) [[ $ACTION == prepare || $ACTION == uninst || $ACTION == purge ]] && SUM_CHOICE=stay || SUM_CHOICE=place ;;
    3) [[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && SUM_CHOICE=stay || SUM_CHOICE=tools ;;
    4) case $ACTION in remove) SUM_CHOICE=remtoken ;; *) SUM_CHOICE=stay ;; esac ;;
    *) SUM_CHOICE=stay ;;
  esac
  return 0
}

# ───────────────────────── мастер: переходы между шагами ─────────────────────────
# Esc в TUI возвращает к предыдущему шагу; после правки из сводки — снова сводка.
run_wizard() {
  local st=platform edit=0
  while :; do
    case $st in
      platform) step_platform || { tui_stop; menu_signal quit; exit 0; }; edit=0   # явный «Выход»: главный цикл закрывает программу
                case $ACTION in prepare) st=tools ;; uninst|purge) st=summary ;; *) st=place ;; esac ;;
      place)    if step_place; then
                  if (( edit )); then st=summary; elif [[ $ACTION == install ]]; then st=tools; else st=remtoken; fi
                elif (( edit )); then st=summary; else st=platform; fi ;;
      tools)    if step_tools; then
                  # установка: токен, метки и регистрация — после подготовки окружения (reg_after_env), не в мастере
                  if (( edit )) || [[ $ACTION == prepare || $ACTION == install ]]; then st=summary; else st=register; fi
                elif (( edit )); then st=summary; elif [[ $ACTION == prepare ]]; then st=platform; else st=place; fi ;;
      register) if step_register || (( edit )); then st=summary; else st=tools; fi ;;
      remtoken) if step_remove_token || (( edit )); then st=summary; else st=place; fi ;;
      summary)  step_summary
                case $SUM_CHOICE in
                  run) return 0 ;;
                  cancel|restart) unset RUNNER_TOKEN RUNNER_API_TOKEN RUNNER_USER_PASSWORD; R_URL=; R_NAME=; R_LABELS=; R_EPH=0; R_GROUP=; REPO=; REPO_IN=; REPO_ORG=0; RP_KIND=; REPO_MODE=0; st=platform ;;
                  back) case $ACTION in install) st=tools ;; remove) st=remtoken; [[ $SYS == 1 ]] || st=place ;; prepare) st=tools ;; uninst|purge) st=platform ;; esac; edit=1 ;;
                  place|tools|register|remtoken) st=$SUM_CHOICE; edit=1 ;;
                esac ;;
    esac
  done
}

# ───────────────────────── выполнение ─────────────────────────
place_args() { PLACE=(); local i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --user|--dir|--folder) PLACE+=("${ARGS[i]}" "${ARGS[i+1]}") ;; esac; done; }
# Другое имя: новая папка; в пути «по ссылке» — и новое имя раннера (иначе регистрация заменит раннер с прежним именем)
set_folder() { local new=() i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --dir|--folder) i=$((i+1)) ;; --name) if (( REPO_MODE )); then i=$((i+1)); else new+=("${ARGS[i]}"); fi ;; *) new+=("${ARGS[i]}") ;; esac; done
  ARGS=("${new[@]}" --folder "$1"); (( REPO_MODE )) && ARGS+=(--name "$1"); RENAMED=$1; return 0; }
# GitHub, путь «по ссылке» с личным токеном (PAT) или входом gh: remove-токен скрипт получит сам
sys_forge() { case $SYS in 2) echo gitlab ;; 3) echo gitea ;; *) echo github ;; esac; }   # площадка выбранной системы (1 GitHub, 2 GitLab, 3 Gitea)
auto_remove_token() { (( REPO_MODE )) && [[ $SYS == 1 ]] && { [[ -n ${RUNNER_API_TOKEN:-} ]] || gh_logged_in "$RP_SERVER"; }; }
stage() { echo; printf '%s── %s ──%s\n' "$B$GR" "$*" "$RS"; }
WSL_RESTART_MSG() { _t menu.systemd_was_enabled_wsl; }

# Обычный режим: как раньше, вывод скриптов идёт прямо в терминал
# ── Порядок установки: проверки -> окружение -> сразу настройка раннера ──
# Всё, что требует ответа человека, спрашивается ДО подготовки окружения (она может идти час и больше): раннер с таким
# именем уже есть? — другое имя или удаление текущего (удаление идёт отдельным этапом перед окружением). После окружения
# раннер регистрируется сразу, без возврата в меню; если окружение не поставилось (код != 0) — раннер не ставится.
# Каталог раннера по ARGS — так же, как resolve_runner_dir в linux/common.sh
args_base_dir() {
  local i u=$RUSER d='' f='' home
  for ((i=0; i<${#ARGS[@]}; i++)); do case ${ARGS[i]} in --user) u=${ARGS[i+1]} ;; --dir) d=${ARGS[i+1]} ;; --folder) f=${ARGS[i+1]} ;; esac; done
  home=$(getent passwd "$u" | cut -d: -f6); [[ -n $home ]] || home=/home/$u
  if [[ -n $d ]]; then printf '%s' "${d/#\~/$home}"; elif [[ -n $f ]]; then printf '%s' "$home/git-runner/${f,,}/$PLAT"; else printf '%s' "$home/runner"; fi
}
runner_present() { local b; b=$(args_base_dir); [[ -f $b/.runner-setup || -f $b/docker/.runner-setup ]]; }
# Ответ на «такой раннер уже есть» -> CONFLICT=rename (ARGS уже с новым именем) | remove | exit
conflict_ask() {
  CONFLICT=exit
  if (( TUI )); then
    UI_INFO=("$(_t menu.runner_with_this_name "$(args_base_dir)")")
    ui_menu 5 "$(_t menu.this_runner_already_exists)" 1 \
      "1|$(_t menu.choose_another_name)||" \
      "2|$(_t menu.remove_current_runner_reinstall)||" \
      "0|$(_t menu.exit)||" || MENU_KEY=0
    case $MENU_KEY in
      1) form_reset
         form_add name "$(_t menu.new_runner_name)" "" 1 "$(_t menu.lowercase_latin_letters_digits_3)"
         ui_form 5 "$(_t menu.another_name)" || return 0
         set_folder "${FV[0]}"; CONFLICT=rename ;;
      2) CONFLICT=remove ;;
    esac
    return 0
  fi
  echo; warn "$(_t menu.runner_with_this_name_2 "$(args_base_dir)")"
  echo "  1) $(_t menu.choose_another_name)"
  echo "  2) $(_t menu.remove_current_runner_reinstall)"
  echo "  0) $(_t menu.exit)"
  ask_required "$(_t menu.choice)"
  case $REPLY in
    1) ask_name "$(_t menu.new_name_lowercase_latin)"; set_folder "$REPLY"; CONFLICT=rename ;;
    2) CONFLICT=remove ;;
  esac
  return 0
}
# Remove-токен для удаления текущего раннера: GitHub по ссылке с PAT/gh — скрипт получит сам. Выход: RM_TOKEN, PLACE.
remove_prepare() {
  place_args; recheck_names "${PLACE[@]}"; RM_TOKEN=${RUNNER_TOKEN:-}
  if tui_busy "$(_t menu.checking_gh_login)" auto_remove_token; then RM_TOKEN=""; PLACE+=(--repo "$REPO")
  elif [[ $SYS == 1 ]]; then
    if (( TUI )); then ask_remove_token "$(_t menu.remove_token_delete_current)" || return 1
    else ask_secret "$(_t menu.github_remove_token_delete)"; fi
    RM_TOKEN=$REPLY
  fi
  return 0
}
# До подготовки окружения: решить конфликт имён. Выход: PRE_REMOVE=1 — удалить текущий раннер перед окружением.
precheck_runner() {
  PRE_REMOVE=0
  while :; do
    recheck_names "${ARGS[@]}"
    runner_present || return 0
    conflict_ask
    case $CONFLICT in
      rename) continue ;;
      remove) remove_prepare || return 1; PRE_REMOVE=1; return 0 ;;
      *) return 1 ;;
    esac
  done
}
# Решение владельца: в мастере задаётся только ссылка (имя, площадка, каталог); токены, метки/теги и запуск раннера —
# только после проверки и установки окружения. Форма регистрации (step_register) открывается сразу после окружения,
# доступ проверяется тут же, затем раннер ставится без возврата в меню. Токен self-hosted раннера (живёт около часа)
# поэтому не успевает истечь. Esc в форме — вопрос «прервать настройку раннера?» (окружение остаётся).
reg_after_env() {
  while :; do
    step_register && break
    ui_confirm "$(_t menu.stop_runner_setup)" "$(_t menu.environment_already_installed_stays)" n && return 1
  done
  ARGS=("${COMMON_ARGS[@]}" "${REG_ARGS[@]}")
  [[ -n ${RENAMED:-} ]] && set_folder "$RENAMED"   # новое имя из проверки до окружения важнее имени из ссылки
  return 0
}
reg_cancel_msg() { _t menu.runner_setup_stopped_environment; }
env_failed_msg() { _t menu.environment_preparation_failed_code "$1"; }

run_plain() {
  if [[ $ACTION == prepare ]]; then stage "$(_t menu.environment_preparation)"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == uninst ]]; then stage "$(_t menu.removing_runner)"; "$DIR/uninstall.sh" runner "${REM_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == purge ]]; then stage "$(_t menu.removing_runner_environment)"; "$DIR/uninstall.sh" all "${PURGE_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == remove ]]; then
    recheck_names "${COMMON_ARGS[@]}"; stage "$(_t menu.removing_runner)"
    "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}"; exit $?
  fi
  ARGS=("${COMMON_ARGS[@]}"); RENAMED=''
  precheck_runner || exit 0   # «Выход» — назад в главное меню
  if [[ $USER_KIND == new ]]; then
    stage "$(_t menu.creating_user) $RUSER"
    "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || die "$(_t menu.could_not_create_user) $RUSER"
  fi
  if scope_user_missing; then
    stage "$(_t menu.creating_user) $RUSER"
    scope_user_cmd; "${SCOPE_UCMD[@]}" || die "$(_t menu.could_not_create_user) $RUSER"
  fi
  if (( PRE_REMOVE )); then
    stage "$(_t menu.removing_current_runner)"
    RUNNER_TOKEN=$RM_TOKEN "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "$(_t menu.could_not_remove_current)"
  fi
  local rc=0
  stage "$(_t menu.step_1_2_environment)"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?
  (( rc == 5 )) && die "$(_t menu.not_enough_disk_space)"
  (( rc == 0 )) || die "$(env_failed_msg "$rc")"
  reg_after_env || { warn "$(reg_cancel_msg)"; exit 0; }
  while :; do
    recheck_names "${ARGS[@]}"
    stage "$(_t menu.step_2_2_setting)"
    rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
    [[ $rc -eq 0 ]] && { stage "$(_t menu.done)"; exit 0; }
    if [[ $rc -eq 4 ]]; then echo; warn "$(WSL_RESTART_MSG)"; exit 4; fi
    [[ $rc -eq 3 ]] || exit "$rc"
    # запасной путь: раннер появился уже после проверки до окружения
    conflict_ask
    case $CONFLICT in
      rename) ;;
      remove) remove_prepare || exit 0
              RUNNER_TOKEN=$RM_TOKEN "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "$(_t menu.could_not_remove_current)" ;;
      *) exit 0 ;;   # «Выход» в этом вопросе — назад в главное меню
    esac
  done
}

# TUI: этапы выполняются в фоне, экран показывает шаги, команды и вывод; в конце — итог, который остаётся в терминале
tui_done() { # $1 код выхода, $2 сообщение
  pg_finish "$(if (( $1 == 0 )); then _t menu.done; else _t menu.finished_with_error; fi)" "${2:-}"
  tui_stop; pg_print_summary
  [[ -n ${2:-} ]] && warn "$2"
  menu_signal shown   # Enter на экране итога уже нажат: второй раз «Enter — главное меню» не спрашиваем
  exit "$1"
}
run_tui() {
  local ph rc
  TUI_STEP=5
  case $ACTION in
    prepare) pg_init "$(_t menu.environment_preparation)"
             rc=0; pg_run 0 "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    remove)  recheck_names "${COMMON_ARGS[@]}"
             pg_init "$(_t menu.removing_runner)"
             rc=0; pg_run 0 "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    uninst)  pg_init "$(_t menu.removing_runner)"
             rc=0; pg_run 0 "$DIR/uninstall.sh" runner "${REM_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    purge)   pg_init "$(_t menu.removing_runner_environment)"
             rc=0; pg_run 0 "$DIR/uninstall.sh" all "${PURGE_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
  esac
  ARGS=("${COMMON_ARGS[@]}"); RENAMED=''
  precheck_runner || { menu_signal shown; exit 0; }   # «Выход» — назад в главное меню
  local phases=()
  { [[ $USER_KIND == new ]] || scope_user_missing; } && phases+=("$(_t menu.step_user) $RUSER")
  (( PRE_REMOVE )) && phases+=("$(_t menu.removing_current)")
  phases+=("$(_t menu.environment_preparation)" "$(_t menu.runner_setup)")
  pg_init "${phases[@]}"; ph=0
  if [[ $USER_KIND == new ]]; then
    pg_run 0 "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || tui_done 1 "$(_t menu.could_not_create_user) $RUSER"
    ph=1
  elif scope_user_missing; then
    scope_user_cmd; pg_run 0 "${SCOPE_UCMD[@]}" || tui_done 1 "$(_t menu.could_not_create_user) $RUSER"
    ph=1
  fi
  if (( PRE_REMOVE )); then
    rc=0; RUNNER_TOKEN=$RM_TOKEN pg_run "$ph" "$DIR/$SCRIPT" remove "${PLACE[@]}" || rc=$?
    (( rc == 0 )) || tui_done "$rc" "$(_t menu.could_not_remove_current)"
    ph=$(( ph + 1 ))
  fi
  rc=0; pg_run "$ph" "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?
  (( rc == 5 )) && tui_done 5 "$(_t menu.not_enough_disk_space)"
  (( rc == 0 )) || tui_done "$rc" "$(env_failed_msg "$rc")"
  reg_after_env || tui_done 0 "$(reg_cancel_msg)"
  ph=$(( ph + 1 ))
  while :; do
    recheck_names "${ARGS[@]}"
    rc=0; pg_run "$ph" "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
    (( rc == 0 )) && tui_done 0
    (( rc == 4 )) && tui_done 4 "$(WSL_RESTART_MSG)"
    (( rc == 3 )) || tui_done "$rc"
    # запасной путь: раннер появился уже после проверки до окружения
    PG_PS[ph]=warn
    conflict_ask
    case $CONFLICT in
      rename) pg_add_phase "$(_t menu.runner_setup) ($(args_base_dir))"; ph=$(( ${#PG_PH[@]} - 1 )) ;;
      remove) remove_prepare || tui_done 3
              pg_add_phase "$(_t menu.removing_current)"; ph=$(( ${#PG_PH[@]} - 1 ))
              rc=0; RUNNER_TOKEN=$RM_TOKEN pg_run "$ph" "$DIR/$SCRIPT" remove "${PLACE[@]}" || rc=$?
              (( rc == 0 )) || tui_done "$rc" "$(_t menu.could_not_remove_current)"
              pg_add_phase "$(_t menu.runner_setup)"; ph=$(( ${#PG_PH[@]} - 1 )) ;;
      *) tui_done 3 ;;
    esac
  done
}

# ───────────────────────── главный цикл ─────────────────────────
# Каждый проход (мастер + операция) выполняется в отдельном подпроцессе: любая ошибка (die), отмена, Esc на сводке
# и завершение операции только заканчивают проход, и меню открывается снова с чистым состоянием.
# Закрывают программу только: пункт «Выход» / Esc на первом экране, Ctrl+C (130) и запуск без консоли
# (RUNNER_NONINTERACTIVE=1, перенаправленный ввод) — после первой операции с её кодом возврата.
# Проход сообщает главному циклу о «Выходе» и о показанном итоге через файл MENU_SIG (menu_signal), а не кодом
# возврата: коды дочерних скриптов пробрасываются как есть и не должны совпадать со служебными.
menu_pass() {
  trap 'pg_abort; tui_stop' EXIT
  trap 'pg_abort; tui_stop; printf "\n%s\n" "$(_t menu.interrupted)" >&2; exit 130' INT
  R_URL=; R_NAME=; R_LABELS=; MODE=native; REPO=; REPO_IN=; REPO_ORG=0; RP_KIND=; REPO_MODE=0; RP_NAME=; RP_PATH=; RP_SERVER=; ENV_ARGS=(); LIC_ARGS=()
  (( TUI )) && tui_start
  run_wizard
  lic_menu_args
  if (( TUI )); then run_tui; else run_plain; fi
}
# menu_signal quit|shown — из прохода (подпроцесса) главному циклу: quit — закрыть программу, shown — итог уже подтверждён
menu_signal() { [[ -n ${MENU_SIG:-} ]] && printf '%s' "$1" > "$MENU_SIG"; return 0; }
# После прохода: Enter (или любая клавиша) — главное меню; закрывает программу только пункт «Выход»
back_to_menu() {
  local k
  echo; read -r -s -n1 -p "${D}$(_t menu.enter_main_menu)${RS}" k || return 1
  echo
  return 0
}
INTERACTIVE=1; { [[ -t 0 && ${RUNNER_NONINTERACTIVE:-0} != 1 ]]; } || INTERACTIVE=0
MENU_SIG=$(mktemp); trap 'pg_abort; tui_stop; rm -f "$MENU_SIG"' EXIT
while :; do
  : > "$MENU_SIG"
  rc=0; ( menu_pass ) || rc=$?
  sig=$(<"$MENU_SIG")
  [[ $sig == quit ]] && exit 0
  (( rc == 130 )) && exit 130
  (( INTERACTIVE )) || exit "$rc"
  [[ $sig == shown ]] || back_to_menu || exit 0
  unset RUNNER_TOKEN RUNNER_API_TOKEN RUNNER_USER_PASSWORD
done
