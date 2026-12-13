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
# Ассоциативные массивы вызывающий объявляет заранее. Подписи с «@» — ключи data/lang/*.lang, переводит вызывающий.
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

# ── размеры: оценки packages.tsv + индекс sizes.tsv (его заполняет tools/refresh-sizes.sh без скачивания пакетов) ──
RS_SIZE_IDX=${RS_SIZE_IDX:-$(dirname "${RS_SIZES:-$RS_CATALOG/packages.tsv}")/sizes.tsv}
declare -A SZ_BASE=() SZ_PERV=() SZ_WHERE=() SZ_CHECK=() SZ_MEAS=() SZ_DL=() SZ_INSTV=()
SZ_LOADED=0
# cat_load_sizes [ОС]: SZ_WHERE/SZ_CHECK ключ → из packages.tsv; SZ_BASE/SZ_PERV ключ → оценка (строки sizes.tsv с источником «-», МБ), SZ_MEAS ключ → установка по индексу (МБ, если есть),
# SZ_INSTV «ключ|версия» → установка версии по индексу, SZ_DL «ключ|версия» → загрузка по индексу (МБ; версия «-» — без версии). Один вызов awk, без циклов bash.
cat_load_sizes() {
  local os=${1:-linux} out; SZ_BASE=() SZ_PERV=() SZ_WHERE=() SZ_CHECK=() SZ_MEAS=() SZ_DL=() SZ_INSTV=()
  out=$(awk -F'\t' -v os="$os" -v pk="${RS_SIZES:-$RS_CATALOG/packages.tsv}" -v ix="$RS_SIZE_IDX" '
    BEGIN {
      while ((getline l < pk) > 0) { if (l ~ /^[[:space:]]*#/ || l == "") continue; split(l, a, "\t"); k = tolower(a[1])
        printf "SZ_BASE[%s]=0 SZ_PERV[%s]=0 SZ_WHERE[%s]=%s SZ_CHECK[%s]=%s\n", k, k, k, a[2], k, (a[3] == "" ? "-" : a[3]) }
      close(pk)
      while ((getline l < ix) > 0) { if (l ~ /^[[:space:]]*#/ || l == "") continue; split(l, a, "\t"); if (a[3] != os) continue; k = tolower(a[1])
        if (a[4] == "-") {   # источник «-» — оценка: версия «-» — база, «*» — за каждую версию
          if (a[6] ~ /^[0-9]+$/) { if (a[2] == "-") printf "SZ_BASE[%s]=%d\n", k, int((a[6] + 1023) / 1024); else if (a[2] == "*") printf "SZ_PERV[%s]=%d\n", k, int((a[6] + 1023) / 1024) }
          continue }
        if (a[5] ~ /^[0-9]+$/) printf "SZ_DL[%s|%s]=%d\n", k, a[2], int((a[5] + 1023) / 1024)
        if (a[6] ~ /^[0-9]+$/ && a[2] != "-") printf "SZ_INSTV[%s|%s]=%d\n", k, a[2], int((a[6] + 1023) / 1024)   # установка конкретной версии
        if (a[6] ~ /^[0-9]+$/ && a[2] == "-") printf "SZ_MEAS[%s]=%d\n", k, int((a[6] + 1023) / 1024) }
    }' 2>/dev/null) || return 0
  eval "${out//$'\n'/;}"; SZ_LOADED=1
}
cat_sz_ready() { (( SZ_LOADED )) || cat_load_sizes "${RS_OS:-linux}"; }
# size_est КЛЮЧ → код 0, если размер — оценка (в индексе нет установленного размера ключа), иначе 1
size_est() { cat_sz_ready; [[ -z ${SZ_MEAS[${1,,}]:-} ]]; }
# size_dl КЛЮЧ [версия…] → загрузка, МБ (сумма по версиям); пусто, если в индексе нет размера хотя бы одной из них
size_dl() {
  cat_sz_ready; local k=${1,,} v t=0; shift
  if (( $# == 0 )); then [[ -n ${SZ_DL[$k|-]:-} ]] && echo "${SZ_DL[$k|-]}"; return 0; fi
  for v in "$@"; do [[ -n ${SZ_DL[$k|$v]:-} ]] || return 0; t=$(( t + SZ_DL[$k|$v] )); done; echo "$t"
}
