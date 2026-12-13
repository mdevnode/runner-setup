#!/usr/bin/env bash
# Тексты интерфейса на нескольких языках. Подключается из common.sh (и из forge.sh, если тот работает без common.sh).
# Тексты лежат в lang/КОД.lang (КЛЮЧ=значение; формат — в начале lang/ru.lang), в коде — только ключи.
#   _t КЛЮЧ [ЗНАЧЕНИЕ …]  печатает текст на языке MENU_LANG (по умолчанию ru); {1}, {2} … заменяются значениями.
#                         Нет ключа в выбранном языке — русский текст, нет и в русском — сам ключ.
#   lang_list             печатает «КОД|название» для каждого lang/*.lang, русский первым (меню выбора языка)
# Каталог: RS_LANG_DIR, иначе lang/ рядом с этим файлом (копия в /usr/local/lib/runner-setup), иначе ../data/lang.
if [[ -z ${RS_LANG_DIR:-} ]]; then
  RS_LANG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  if [[ -d $RS_LANG_DIR/lang ]]; then RS_LANG_DIR+=/lang; else RS_LANG_DIR=$(cd "$RS_LANG_DIR/.." && pwd)/data/lang; fi
fi
declare -gA RS_TXT=() RS_TXT_RU=()
RS_TXT_LANG=''

# lang_read ФАЙЛ МАССИВ — прочитать файл языка в ассоциативный массив (\n, \t, \\ — как в формате файла)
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
# lang_load — загрузить язык MENU_LANG (и русский как запасной); _t вызывает её сам при смене языка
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
    [[ $c == ru && -n ${n+x} ]] && continue   # ru уже был первым
    n=$(sed -n 's/^lang\.name=//p' "$f" | head -n 1)
    printf '%s|%s\n' "$c" "${n:-$c}"
  done
}
lang_load
