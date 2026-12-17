#!/usr/bin/env bash
#
mapfile -t LIC_DB < <(cat_rows licenses.tsv | awk -F'\t' '$1 == "lic" && $2 == "linux" { printf "%s|%s|%s|%s\n", $3, $4, $5, ($6 == "-" ? "" : $6) }')
LIC_AUTO=${LIC_AUTO:-0}
declare -A LIC_ANS=()
LIC_ROWS=()

lic_field() {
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

declare -A _LIC_ARGS=()
_lic_on() {
  (( ${#_LIC_ARGS[@]} )) || { flag_on "$1"; return; }
  [[ -n ${_LIC_ARGS[full]:-} || -n ${_LIC_ARGS[${1,,}]:-} ]]
}
lic_needed() {
  local r id fl f a; LIC_NEED=(); _LIC_ARGS=()
  for a in "$@"; do a=${a#--}; _LIC_ARGS[${a,,}]=1; done
  (( $# )) && _LIC_ARGS[-]=1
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
lic_for_flag() {
  local r id fl f; LIC_SEC=()
  for r in "${LIC_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do [[ ${f,,} == "${1,,}" ]] && LIC_SEC+=("$id"); done
  done
  return 0
}

C_M=''; [[ -t 1 ]] && C_M=$'\033[1;35m'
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

lic_ask() {
  local id=$1 a="" by
  if [[ -n ${LIC_ANS[$id]:-} ]]; then [[ ${LIC_ANS[$id]} == y ]]; return; fi
  lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF; lic_url "$id"; local u=$LF
  if (( LIC_AUTO )); then a=y; by=auto
  elif [[ -n ${RS_ASK:-} && -d ${RS_ASK:-} ]]; then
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

mapfile -t ACT_DB < <(cat_rows licenses.tsv | awk -F'\t' '$1 == "act" && $2 == "linux" { printf "%s|%s\n", $3, $4 }')
ACT_NEED=()
act_text() { local r; for r in "${ACT_DB[@]}"; do [[ ${r%%|*} == "$1" ]] || continue; LF=$(_t "act.linux.$1"); return 0; done; LF=''; return 1; }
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
scope_machine_text() {
  _t lic.note_user_only_covers
}
