#!/usr/bin/env bash
# Каталог пакетов: чтение таблиц data/catalog/*.tsv (packages.tsv — размеры и проверки, versions.tsv — стеки с версиями).
# Подключается из common.sh. Формат: поля через табуляцию, строки с # и пустые пропускаются, «-» — пустое значение.
# Без sqlite3 и jq: достаточно awk и read. Тот же формат читает windows/Common.ps1 (Get-CatalogRows).
RS_CATALOG=${RS_CATALOG:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data/catalog}

# cat_rows ФАЙЛ → строки таблицы без комментариев и пустых (код 1, если файла нет)
cat_rows() {
  local f=$RS_CATALOG/$1; [[ -f $f ]] || return 1
  awk '/^[[:space:]]*#/ || !NF { next } { print }' "$f"
}
# cat_get ФАЙЛ КЛЮЧ НОМЕР_ПОЛЯ → поле строки с первым столбцом КЛЮЧ («-» → пусто)
cat_get() {
  local f=$RS_CATALOG/$1; [[ -f $f ]] || return 1
  awk -F'\t' -v k="$2" -v n="$3" '/^[[:space:]]*#/ || !NF { next } $1 == k { print ($n == "-" ? "" : $n); exit }' "$f"
}
# cat_load_versions: заполняет VER_KEYS, VER_FLAG, VER_OPTS, VER_SEL, VER_DEF, VER_NAME, VER_PREF, VER_LIST из versions.tsv.
# Ассоциативные массивы вызывающий объявляет заранее (declare -A), иначе они стали бы локальными.
cat_load_versions() {
  local k fl pa nm ol ow sl sw md pf ll lw
  VER_KEYS=()
  while IFS=$'\t' read -r k fl pa nm ol ow sl sw md pf ll lw; do
    [[ $md == - ]] && md=""; [[ $pf == - ]] && pf=""; [[ $ll == - ]] && ll=""
    VER_KEYS+=("$k"); VER_FLAG[$k]=$fl; VER_NAME[$k]=$nm; VER_OPTS[$k]=$ol; VER_SEL[$k]=$sl
    VER_DEF[$k]=$md; VER_PREF[$k]=$pf; VER_LIST[$k]=$ll
  done < <(cat_rows versions.tsv)
}
