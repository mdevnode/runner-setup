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
# cat_load_stacks ОС (linux|windows): заполняет STACK_KEYS (порядок строк), STACK_LABEL и STACK_GROUP (ключ → группа) из stacks.tsv.
# Ассоциативные массивы вызывающий объявляет заранее. Подписи с «@» — ключи lang/*.lang, переводит вызывающий.
cat_load_stacks() {
  local os=$1 o k g l
  STACK_KEYS=()
  while IFS=$'\t' read -r o k g l; do
    [[ $o == "$os" ]] || continue
    STACK_KEYS+=("$k"); STACK_LABEL[$k]=$l; STACK_GROUP[$k]=$g
  done < <(cat_rows stacks.tsv)
}

# cat_method_ids ОС КЛЮЧ СПОСОБ → пакеты (4-е поле) первой строки methods.tsv; пусто, если строки нет
cat_method_ids() {
  [[ -f $RS_CATALOG/methods.tsv ]] || return 1
  awk -F'\t' -v o="$1" -v k="$2" -v m="$3" '/^[[:space:]]*#/ || !NF { next } $1 == o && $2 == k && $3 == m { print $4; exit }' "$RS_CATALOG/methods.tsv"
}
# pkg_mgr_group → apt | dnf (dnf и yum) | zypper | pacman | other; порядок проверки такой же, как раньше в лесенках if have …
pkg_mgr_group() {
  if have apt-get; then echo apt
  elif have dnf || have yum; then echo dnf
  elif have zypper; then echo zypper
  elif have pacman; then echo pacman
  else echo other; fi
}
# pkg_catalog КЛЮЧ: ставит пакеты шага (section КЛЮЧ) для менеджера хоста одним pkg_install. Нет строки для распознанного менеджера —
# ничего не делает (как лесенка без else); менеджер не распознан и строки other нет — код 1 (вызывающий пишет warn).
pkg_catalog() {
  local g ids; g=$(pkg_mgr_group); ids=$(cat_method_ids linux "$1" "$g")
  if [[ -n $ids ]]; then pkg_install $ids; return; fi
  [[ $g != other ]]
}
# cat_download КЛЮЧ ОС АРХ → «версия<TAB>ссылка<TAB>sha256» из downloads.tsv ({version} и {arch} в ссылке уже подставлены); пусто, если нет строки
cat_download() {
  [[ -f $RS_CATALOG/downloads.tsv ]] || return 1
  awk -F'\t' -v k="$1" -v o="$2" -v a="$3" '/^[[:space:]]*#/ || !NF { next }
    $1 == k && $3 == o && $4 == a { u = $5; gsub(/\{version\}/, $2, u); gsub(/\{arch\}/, a, u); print $2 "\t" u "\t" $6; exit }' "$RS_CATALOG/downloads.tsv"
}
