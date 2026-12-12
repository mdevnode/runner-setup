#!/usr/bin/env bash
# Лицензионные соглашения сторонних компаний: каталог, вопрос на шаге установки, строка «принята/отклонена», итог.
# Подключается из common.sh. Флаг --accept-licenses (LIC_AUTO=1) принимает условия без вопроса; без него
# установка спрашивает на каждом шаге, где нужно согласие: в терминале — вопрос y/N, под меню (TUI) — окно меню
# (через RS_ASK, см. lic_ask), без терминала — условия отклоняются и компонент пропускается.
#
# Каталог: id|флаги|производитель|ссылка; название условий и примечание — тексты lic.linux.ID.terms и lic.linux.ID.note (lang/*.lang)
#   флаги — шаги prepare-env.sh через пробел: «ФЛАГ» — шаг целиком пропускается без согласия (проверяет section),
#   «~ФЛАГ» — шаг показывается в списке, а вопрос задаёт сам код шага (lic_ask), «@zypper» — если пакетный менеджер zypper.
LIC_DB=(
"android|ANDROID|Google|https://developer.android.com/studio/terms"
"chrome|CHROME|Google|https://www.google.com/chrome/terms/"
"edge|edge|Microsoft|https://explore.microsoft.com/edge/terms"
"miniconda|miniconda|Anaconda Inc.|https://www.anaconda.com/legal/terms/terms-of-service"
"codeql|codeql|GitHub|https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md"
"mongodb|mongodb|MongoDB Inc.|https://www.mongodb.com/legal/licensing/server-side-public-license"
"zypper|@zypper|SUSE / openSUSE|"
)
LIC_AUTO=${LIC_AUTO:-0}
declare -A LIC_ANS=()      # id → y|n (ответ за этот запуск)
LIC_ROWS=()                # для итога: «id|y|кем»

lic_field() { # lic_field id N -> LF (поля: 1 флаги, 2 производитель, 3 ссылка)
  local r f; LF=""
  for r in "${LIC_DB[@]}"; do
    [[ ${r%%|*} == "$1" ]] || continue
    IFS='|' read -r -a f <<<"$r"; LF=${f[$2]:-}; return 0
  done
  return 1
}
lic_terms() { lic_field "$1" 0 || return 1; LF=$(_t "lic.linux.$1.terms"); }
lic_note()  { lic_field "$1" 0 || return 1; LF=$(_t "lic.linux.$1.note"); }
lic_vendor() { lic_field "$1" 2; }
lic_url()   { lic_field "$1" 3; }

# Какие соглашения нужны при текущих флагах → LIC_NEED (ids). Флаги проверяет flag_on из common.sh (prepare-env.sh)
# или, если переданы аргументы prepare-env.sh (меню: --full, --android, --ndk …), — по ним.
declare -A _LIC_ARGS=()
_lic_on() {
  (( ${#_LIC_ARGS[@]} )) || { flag_on "$1"; return; }
  [[ -n ${_LIC_ARGS[full]:-} || -n ${_LIC_ARGS[${1,,}]:-} ]]
}
lic_needed() {
  local r id fl f a; LIC_NEED=(); _LIC_ARGS=()
  for a in "$@"; do a=${a#--}; _LIC_ARGS[${a,,}]=1; done
  (( $# )) && _LIC_ARGS[-]=1   # аргументы заданы (даже без флагов стеков)
  [[ -n ${_LIC_ARGS[ndk]:-}${_LIC_ARGS[androidextra]:-} ]] && _LIC_ARGS[android]=1
  for r in "${LIC_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      case $f in
        @zypper) command -v zypper >/dev/null 2>&1 && { LIC_NEED+=("$id"); break; } ;;
        *) _lic_on "${f#\~}" && { LIC_NEED+=("$id"); break; } ;;
      esac
    done
  done
  _LIC_ARGS=()
  return 0
}
# Соглашения, без которых шаг ФЛАГ пропускается целиком (флаг без «~»)
lic_for_flag() {
  local r id fl f; LIC_SEC=()
  for r in "${LIC_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do [[ ${f,,} == "${1,,}" ]] && LIC_SEC+=("$id"); done
  done
  return 0
}

C_M=''; [[ -t 1 ]] && C_M=$'\033[1;35m'
# Блок перед установкой: какие условия каких компаний встретятся и как будет получено согласие
lic_banner() {
  lic_needed
  (( ${#LIC_NEED[@]} )) || return 0
  local id
  printf '\n%s== %s ==%s\n' "$C_M" "$(_t lic.third_party_license_agreements)" "$C_0"
  for id in "${LIC_NEED[@]}"; do
    lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF; lic_url "$id"; local u=$LF; lic_note "$id"; local n=$LF
    printf '  %s%s%s %s%s%s — %s\n' "$C_M" "$SYM_LIC" "$C_0" "$C_H" "$v" "$C_0" "$t"
    [[ -n $u ]] && printf '      %s%s%s\n' "$C_D" "$u" "$C_0"
    [[ -n $n ]] && printf '      %s%s%s\n' "$C_D" "$n" "$C_0"
  done
  if (( LIC_AUTO )); then
    printf '  %s%s%s\n' "$C_Y" "$(_t lic.auto_accept_license_terms)" "$C_0"
  elif _lic_can_ask; then
    printf '  %s\n' "$(_t lic.each_step_with_such)"
  else
    printf '  %s%s%s\n' "$C_Y" "$(_t lic.no_terminal_ask_these)" "$C_0"
  fi
  return 0
}
_lic_can_ask() { [[ -n ${RS_ASK:-} && -d ${RS_ASK:-} ]] || { [[ ${RUNNER_NONINTERACTIVE:-0} != 1 ]] && [[ -t 0 ]]; }; }

# lic_ask id → 0 — условия приняты, 1 — отклонены. Спрашивает один раз за запуск, всегда печатает строку итога.
lic_ask() {
  local id=$1 a="" by
  if [[ -n ${LIC_ANS[$id]:-} ]]; then [[ ${LIC_ANS[$id]} == y ]]; return; fi
  lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF; lic_url "$id"; local u=$LF
  if (( LIC_AUTO )); then a=y; by=auto
  elif [[ -n ${RS_ASK:-} && -d ${RS_ASK:-} ]]; then
    # Под меню (TUI): спросить через окно меню и ждать ответа (файл ID.ans в каталоге RS_ASK)
    rm -f "$RS_ASK/$id.ans"; _ev ask "$id"
    while [[ ! -s $RS_ASK/$id.ans ]]; do sleep 0.3; done
    a=$(head -c1 "$RS_ASK/$id.ans"); by=user
  elif _lic_can_ask; then
    printf '\n%s%s'"$SYM_LIC"' %s%s\n' "$_IND" "$C_M" "$(_t lic.your_consent_these_terms)" "$C_0"
    printf '%s  %s%s%s — %s\n' "$_IND" "$C_H" "$v" "$C_0" "$t"
    [[ -n $u ]] && printf '%s  %s\n' "$_IND" "$u"
    lic_note "$id"; [[ -n $LF ]] && printf '%s  %s%s%s\n' "$_IND" "$C_D" "$LF" "$C_0"
    read -r -p "$_IND  $(_t lic.accept_terms_y_accept) [y/N]: " a || a=""
    by=user
  else a=n; by=noterm; fi
  [[ $a =~ ^[yYдД] ]] && a=y || a=n
  LIC_ANS[$id]=$a; LIC_ROWS+=("$id|$a|$by")
  local how st
  case $by in auto) how=$(_t lic.automatically_accept_licenses) ;; user) how=$(_t lic.by_you) ;; *) how=$(_t lic.no_terminal_ask) ;; esac
  if [[ $a == y ]]; then st=$(_t lic.accepted); printf '%s%s'"$SYM_LIC"'%s %s: %s (%s) — %s%s%s, %s\n' "$_IND" "$C_M" "$C_0" "$(_t lic.license)" "$t" "$v" "$C_G" "$st" "$C_0" "$how"
  else st=$(_t lic.declined); printf '%s%s'"$SYM_LIC"'%s %s: %s (%s) — %s%s%s, %s\n' "$_IND" "$C_M" "$C_0" "$(_t lic.license)" "$t" "$v" "$C_Y" "$st" "$C_0" "$how"; fi
  _ev lic "$id" "$a" "$v — $t: $st"
  _log_init; printf '%s LICENSE %s: %s — %s%s (%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$([[ $a == y ]] && echo ACCEPTED || echo DECLINED)" "$v" "$t" "${u:+ <$u>}" "$by" >> "$RS_LOG"
  [[ $a == y ]]
}
# Итог: какие условия приняты и отклонены за этот запуск
lic_summary() {
  (( ${#LIC_ROWS[@]} )) || return 0
  local r id a by
  printf '\n%s%s%s\n' "$C_M" "$(_t lic.license_agreements)" "$C_0"
  for r in "${LIC_ROWS[@]}"; do
    IFS='|' read -r id a by <<<"$r"
    lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF
    if [[ $a == y ]]; then printf '  %s%s%s  %s — %s\n' "$C_G" "$(_pad "$(_t lic.accepted)" 10)" "$C_0" "$v" "$t"
    else printf '  %s%s%s  %s — %s\n' "$C_Y" "$(_pad "$(_t lic.declined)" 10)" "$C_0" "$v" "$t"; fi
  done
  return 0
}

# ── Шаги, где нужен ваш ввод или действие (кроме согласия с лицензией) ──
# Сама установка ничего не спрашивает (stdin — /dev/null, DEBIAN_FRONTEND=noninteractive, NEEDRESTART_MODE=l);
# здесь — то, что нужно сделать до или после неё. Каталог: id|флаги (текст — act.linux.ID в lang/*.lang); флаги как в LIC_DB,
# «@always» — любой запуск prepare-env.sh, «@scopeuser» — область «только пользователь».
ACT_DB=(
"docker|DOCKER"
"scopeuser|@scopeuser"
)
ACT_NEED=()
act_text() { local r; for r in "${ACT_DB[@]}"; do [[ ${r%%|*} == "$1" ]] || continue; LF=$(_t "act.linux.$1"); return 0; done; LF=''; return 1; }
# act_needed [аргументы prepare-env.sh] → ACT_NEED (меню передаёт аргументы, prepare-env.sh — нет)
# shellcheck disable=SC2120
act_needed() {
  local r id fl f a scope=${SCOPE:-all}; ACT_NEED=(); _LIC_ARGS=()
  for a in "$@"; do [[ $a == user ]] && scope=user; a=${a#--}; _LIC_ARGS[${a,,}]=1; done
  (( $# )) && _LIC_ARGS[-]=1
  for r in "${ACT_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      case $f in
        @always) ACT_NEED+=("$id"); break ;;
        @scopeuser) [[ $scope == user ]] && { ACT_NEED+=("$id"); break; } ;;
        *) _lic_on "$f" && { ACT_NEED+=("$id"); break; } ;;
      esac
    done
  done
  _LIC_ARGS=()
  return 0
}
# Блок перед установкой + строка в журнале
act_banner() {
  act_needed
  (( ${#ACT_NEED[@]} )) || return 0
  local id
  printf '\n%s== %s ==%s\n' "$C_Y" "$(_t lic.your_input_or_action)" "$C_0"
  _log_init
  for id in "${ACT_NEED[@]}"; do
    act_text "$id"; printf '  %s!%s %s\n' "$C_Y" "$C_0" "$LF"
    printf '%s INPUT NEEDED: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LF" >> "$RS_LOG"
  done
  return 0
}
# Перед шагом ФЛАГ: напомнить, что после него нужно ваше действие
act_note() {
  local r id fl f
  for r in "${ACT_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      [[ ${f,,} == "${1,,}" ]] || continue
      act_text "$id"; printf '  %s[!]%s %s\n' "$C_Y" "$C_0" "$LF"; _ev msg "! $LF"
      _log_init; printf '%s INPUT NEEDED (%s): %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$LF" >> "$RS_LOG"
    done
  done
  return 0
}
# Что при области «только пользователь» всё равно ставится на всю машину
scope_machine_text() {
  _t lic.note_user_only_covers
}
