#!/usr/bin/env bash
if [[ -z ${RS_LANG_DIR:-} ]]; then
  RS_LANG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  if [[ -d $RS_LANG_DIR/lang ]]; then RS_LANG_DIR+=/lang; else RS_LANG_DIR=$(cd "$RS_LANG_DIR/.." && pwd)/data/lang; fi
fi
declare -gA RS_TXT=() RS_TXT_RU=()
RS_TXT_LANG=''

lang_read() {
  local -n _lr_a=$2; local k v
  [[ -r $1 ]] || return 0
  while IFS= read -r k || [[ -n $k ]]; do
    [[ -z $k || $k == '#'* || $k != *=* ]] && continue
    v=${k#*=}; k=${k%%=*}; v=${v%$'\r'}
    if [[ $v == *\\* ]]; then v=${v//\\\\/$'\x01'}; v=${v//\\n/$'\n'}; v=${v//\\t/$'\t'}; v=${v//$'\x01'/\\}; fi
    _lr_a[$k]=$v
  done < "$1"
}
lang_load() {
  local l=${MENU_LANG:-ru}
  RS_TXT=(); lang_read "$RS_LANG_DIR/$l.lang" RS_TXT
  if [[ $l != ru && ${#RS_TXT_RU[@]} -eq 0 ]]; then lang_read "$RS_LANG_DIR/ru.lang" RS_TXT_RU; fi
  RS_TXT_LANG=$l
}
_t() {
  local _k=$1 _v _i=1 _a; shift
  [[ $RS_TXT_LANG == "${MENU_LANG:-ru}" ]] || lang_load
  if [[ -n ${RS_TXT[$_k]+x} ]]; then _v=${RS_TXT[$_k]}
  elif [[ -n ${RS_TXT_RU[$_k]+x} ]]; then _v=${RS_TXT_RU[$_k]}
  else _v=$_k; fi
  for _a in "$@"; do _v=${_v//"{$_i}"/"$_a"}; _i=$((_i + 1)); done
  printf '%s' "$_v"
}
lang_list() {
  local f n c
  for f in "$RS_LANG_DIR/ru.lang" "$RS_LANG_DIR"/*.lang; do
    c=${f##*/}; c=${c%.lang}
    [[ -r $f ]] || continue
    [[ $c == ru && -n ${n+x} ]] && continue
    n=$(sed -n 's/^lang\.name=//p' "$f" | head -n 1)
    printf '%s|%s\n' "$c" "${n:-$c}"
  done
}
lang_load
