#!/usr/bin/env bash
set -u
source "$(dirname "$0")/../../../linux/catalog.sh"
source "$(dirname "$0")/../../../linux/common.sh" >/dev/null 2>&1
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }

bad=$(cat_rows packages.tsv | awk -F'\t' 'NF != 3 { print $1; exit }'); chk 'packages.tsv: 3 столбца' "$bad" ''
bad=$(cat_rows versions.tsv | awk -F'\t' 'NF != 12 { print $1; exit }'); chk 'versions.tsv: 12 столбцов' "$bad" ''
bad=$(cat_rows packages.tsv | awk -F'\t' 'seen[$1]++ { print $1; exit }'); chk 'packages.tsv: ключи без повторов' "$bad" ''
bad=$(cat_rows versions.tsv | awk -F'\t' 'seen[$1]++ { print $1; exit }'); chk 'versions.tsv: ключи без повторов' "$bad" ''
bad=$(cat_rows state.tsv | awk -F'\t' 'NF != 7 { print $1; exit }'); chk 'state.tsv: 7 столбцов' "$bad" ''
bad=$(cat_rows state.tsv | awk -F'\t' 'seen[$1 FS $2]++ || $2 !~ /^(linux|windows)$/ { print $1 " " $2; exit }'); chk 'state.tsv: ОС linux|windows, ключ и ОС без повторов' "$bad" ''
bad=$(cat_rows state.tsv | awk -F'\t' 'NR == FNR { k[$1] = 1; next } !($1 in k) { print $1; exit }' <(cat_rows packages.tsv) -); chk 'state.tsv: каждый ключ есть в packages.tsv' "$bad" ''
bad=$(cat_rows packages.tsv | awk -F'\t' '$2 !~ /^(sys|own|tc|runner)$/ { print $1; exit }'); chk 'packages.tsv: where — sys|own|tc|runner' "$bad" ''
bad=$(cat_rows sizes.tsv | awk -F'\t' '$4 == "-" && ($2 !~ /^(-|\*)$/ || $5 != "-" || $6 !~ /^[0-9]+$/) { print $1; exit }'); chk 'sizes.tsv: оценка — источник «-», версия «-» или «*», размер в inst_kb' "$bad" ''
bad=$(cat_rows sizes.tsv | awk -F'\t' 'NF != 7 { print $1; exit }'); chk 'sizes.tsv: 7 столбцов' "$bad" ''
bad=$(cat_rows sizes.tsv | awk -F'\t' '$5 !~ /^[0-9]+$|^-$/ || $6 !~ /^[0-9]+$|^-$/ || $3 !~ /^(linux|windows)$/ || $7 !~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/ { print $1; exit }'); chk 'sizes.tsv: числа, ОС и дата' "$bad" ''
bad=$(cat_rows sizes.tsv | awk -F'\t' 'seen[$1 FS $2 FS $3 FS ($4 == "-")]++ { print $1 " " $2; exit }'); chk 'sizes.tsv: строки без повторов' "$bad" ''
bad=$(cat_rows sizes.tsv | cut -f1 | sort -u | while read -r k; do [[ -n $(cat_get packages.tsv "$k" 1) ]] || echo "$k"; done | head -n1); chk 'sizes.tsv: ключи есть в packages.tsv' "$bad" ''
bad=$(cat_rows size-sources.tsv | awk -F'\t' 'NF != 5 || $4 !~ /^(http|node|go|hashi|k8s|gradle|npm|pypi|apt)$/ { print $1; exit }'); chk 'size-sources.tsv: 5 столбцов, известные источники' "$bad" ''
cat_load_sizes linux
chk 'size_of: база из индекса (apt, ruby)' "$(size_of ruby)" "$(cat_rows sizes.tsv | awk -F'\t' '$1 == "ruby" && $3 == "linux" && $4 != "-" { print int(($6 + 1023) / 1024) }')"
chk 'size_of: нет в индексе — оценка (node)' "$(size_of node)" 210
chk 'size_est: ключ без индекса — оценка' "$(size_est node && echo est)" est
chk 'size_est: ключ из индекса — не оценка' "$(size_est ruby && echo est || echo meas)" meas
chk 'size_dl: сумма по версиям' "$(size_dl node 22 24)" "$(( $(cat_rows sizes.tsv | awk -F'\t' '$1 == "node" && $2 == 22 && $3 == "linux" { print int(($5 + 1023) / 1024) }') + $(cat_rows sizes.tsv | awk -F'\t' '$1 == "node" && $2 == 24 && $3 == "linux" { print int(($5 + 1023) / 1024) }') ))"
chk 'size_dl: версии нет в индексе — пусто' "$(size_dl node 22 19)" ''
chk 'size_dl: ключа нет в индексе — пусто' "$(size_dl docker)" ''
chk 'нет таблицы' "$(cat_rows nope.tsv; echo $?)" 1
chk 'cat_get где node' "$(cat_get packages.tsv node 2)" tc
chk 'cat_get «-» → пусто' "$(cat_get packages.tsv base 3)" ''

declare -A VER_FLAG=() VER_OPTS=() VER_SEL=() VER_DEF=() VER_NAME=() VER_PREF=() VER_LIST=()
cat_load_versions
chk 'порядок стеков' "${VER_KEYS[*]}" 'pythons node jdks go dotnetall'
chk 'флаги' "${VER_FLAG[pythons]} ${VER_FLAG[node]} ${VER_FLAG[jdks]} ${VER_FLAG[go]} ${VER_FLAG[dotnetall]}" 'python node java go dotnet'
chk 'названия' "${VER_NAME[pythons]}|${VER_NAME[node]}|${VER_NAME[jdks]}|${VER_NAME[go]}|${VER_NAME[dotnetall]}" 'Python|Node.js|JDK|Go|.NET'
chk 'python: варианты' "${VER_OPTS[pythons]}" '3.8 3.9 3.10 3.11 3.12 3.13 3.14'
chk 'python: отмечено' "${VER_SEL[pythons]}" '3.9 3.10 3.11 3.12 3.13 3.14'
chk 'node: варианты' "${VER_OPTS[node]}" '18 20 22 24 26'
chk 'node: отмечено' "${VER_SEL[node]}" '22 24 26'
chk 'jdk: варианты' "${VER_OPTS[jdks]}" '8 11 17 21 25'
chk 'go: варианты' "${VER_OPTS[go]}" '1.23 1.24 1.25 1.26 1.27'
chk 'go: отмечено' "${VER_SEL[go]}" '1.25 1.26'
chk '.NET: варианты (Linux)' "${VER_OPTS[dotnetall]}" '6.0 8.0 9.0 10.0 11.0'
chk '.NET: отмечено (Linux)' "${VER_SEL[dotnetall]}" '8.0 9.0 10.0'
chk 'по умолчанию в меню' "${VER_DEF[pythons]}|${VER_DEF[node]}|${VER_DEF[jdks]}|${VER_DEF[go]}|${VER_DEF[dotnetall]}" '3.12|24|17|1.26|'
chk 'предпочтительная версия prepare-env' "${VER_PREF[pythons]}|${VER_PREF[node]}|${VER_PREF[jdks]}|${VER_PREF[go]}|${VER_PREF[dotnetall]}" '3.12|24|17||'
chk 'набор без списка' "${VER_LIST[pythons]}|${VER_LIST[node]}|${VER_LIST[jdks]}|${VER_LIST[dotnetall]}" '3.9,3.10,3.11,3.12,3.13,3.14||8,11,17,21,25|8.0,9.0,10.0'
for k in "${VER_KEYS[@]}"; do
  for v in ${VER_SEL[$k]} ${VER_DEF[$k]}; do [[ " ${VER_OPTS[$k]} " == *" $v "* ]] || { echo "FAIL $k: $v нет среди вариантов"; fail=1; }; done
done

bad=$(cat_rows stacks.tsv | awk -F'\t' 'NF != 4 { print $2; exit }'); chk 'stacks.tsv: 4 столбца' "$bad" ''
bad=$(cat_rows stacks.tsv | awk -F'\t' '$1 !~ /^(linux|windows)$/ { print $2; exit }'); chk 'stacks.tsv: ОС linux|windows' "$bad" ''
bad=$(cat_rows stacks.tsv | awk -F'\t' '$3 !~ /^(languages|build|containers|databases|android|browsers|installers|security|tools)$/ { print $2; exit }'); chk 'stacks.tsv: группы известны' "$bad" ''
bad=$(cat_rows stacks.tsv | awk -F'\t' 'seen[$1 FS tolower($2)]++ { print $2; exit }'); chk 'stacks.tsv: пункты без повторов' "$bad" ''
bad=$(cat_rows stacks.tsv | awk -F'\t' '$4 == "" || $4 == "@" { print $2; exit }'); chk 'stacks.tsv: подписи не пустые' "$bad" ''
declare -A STACK_LABEL=() STACK_GROUP=()
cat_load_stacks linux
chk 'Linux: число пунктов' "${#STACK_KEYS[@]}" 80
chk 'Linux: первый и последний пункт' "${STACK_KEYS[0]} ${STACK_KEYS[-1]}" 'node latex'
chk 'Linux: подпись и группа docker' "${STACK_LABEL[docker]} / ${STACK_GROUP[docker]}" 'Docker Engine + compose + buildx / containers'
chk 'Linux: подпись-ключ lang' "${STACK_LABEL[installers]}" '@stack.installers'
for k in "${VER_KEYS[@]}"; do [[ -n ${STACK_GROUP[$k]:-} ]] || { echo "FAIL Linux: у стека версий $k нет пункта в меню"; fail=1; }; done
for k in "${STACK_KEYS[@]}"; do
  [[ ${STACK_LABEL[$k]} == @* ]] || continue
  grep -q "^${STACK_LABEL[$k]#@}=" "$(dirname "$0")/../../../data/lang/ru.lang" || { echo "FAIL Linux: нет ключа ${STACK_LABEL[$k]#@} в data/lang/ru.lang"; fail=1; }
done
declare -A STACK_LABEL=() STACK_GROUP=()
cat_load_stacks windows
chk 'Windows: число пунктов' "${#STACK_KEYS[@]}" 85
chk 'Windows: первый и последний пункт' "${STACK_KEYS[0]} ${STACK_KEYS[-1]}" 'Node Wsl'
chk 'Windows: подпись и группа BuildTools' "${STACK_LABEL[BuildTools]} / ${STACK_GROUP[BuildTools]}" 'Visual Studio Build Tools (MSVC) / build'
for k in "${STACK_KEYS[@]}"; do
  [[ ${STACK_LABEL[$k]} == @* ]] || continue
  grep -q "^${STACK_LABEL[$k]#@}=" "$(dirname "$0")/../../../data/lang/ru.lang" || { echo "FAIL Windows: нет ключа ${STACK_LABEL[$k]#@} в data/lang/ru.lang"; fail=1; }
done

bad=$(cat_rows methods.tsv | awk -F'\t' 'NF != 7 { print $2; exit }'); chk 'methods.tsv: 7 столбцов' "$bad" ''
bad=$(cat_rows methods.tsv | awk -F'\t' '!(($1 == "windows" && $3 ~ /^(winget|choco|scoop)$/) || ($1 == "linux" && $3 ~ /^(apt|dnf|zypper|pacman|other|any)$/)) { print $2; exit }'); chk 'methods.tsv: ОС и способ известны' "$bad" ''
bad=$(cat_rows methods.tsv | awk -F'\t' 'seen[$1 FS $2 FS $3 FS $4]++ { print $4; exit }'); chk 'methods.tsv: пакеты без повторов' "$bad" ''
bad=$(cat_rows methods.tsv | awk -F'\t' '$1 == "windows" && $4 !~ /^[A-Za-z0-9][A-Za-z0-9.+_-]*$/ { print $4; exit }'); chk 'methods.tsv: id winget и choco' "$bad" ''
bad=$(cat_rows methods.tsv | awk -F'\t' '$1 == "linux" && $4 !~ /^[A-Za-z0-9][A-Za-z0-9.+_ -]*$/ { print $2; exit }'); chk 'methods.tsv: пакеты Linux' "$bad" ''
chk 'methods.tsv: число строк windows' "$(cat_rows methods.tsv | awk -F'\t' '$1 == "windows"' | wc -l)" 146
chk 'methods.tsv: строк choco' "$(cat_rows methods.tsv | awk -F'\t' '$3 == "choco"' | wc -l)" 44
bad=$(cat_rows methods.tsv | awk -F'\t' '$3 == "winget" { w[$2 FS $7] = 1 } $3 == "choco" && !(($2 FS $7) in w) && $4 != $7 { print $7; exit }'); chk 'methods.tsv: choco без основной строки winget только с item = id' "$bad" ''
bad=$(cat_rows methods.tsv | awk -F'\t' '$1 == "windows" && $3 == "winget" && $4 != $7 { print $4; exit }'); chk 'methods.tsv: item основной строки = её id' "$bad" ''
used=$(grep -o "Install-Catalog '[A-Za-z0-9]*'" "$(dirname "$0")/../../../windows/Prepare-Env.ps1" | sed "s/Install-Catalog '//;s/'//" | sort -u)
have=$(cat_rows methods.tsv | awk -F'\t' '$1 == "windows" { print $2 }' | sort -u)
chk 'Prepare-Env.ps1: вызовы Install-Catalog = ключи каталога' "$(diff <(echo "$used") <(echo "$have") | wc -l)" 0
chk 'шагов из каталога' "$(wc -l <<<"$have")" 64
chk 'Kind: id и порядок' "$(cat_rows methods.tsv | awk -F'\t' '$2 == "Kind" && $3 == "winget" { printf "%s ", $4 }')" 'Kubernetes.kind Kubernetes.minikube Kubernetes.kustomize '

usedl=$(grep -o 'pkg_catalog [A-Za-z0-9]*' "$(dirname "$0")/../../../linux/prepare-env.sh" | sed 's/pkg_catalog //' | sort -u)
havel=$(cat_rows methods.tsv | awk -F'\t' '$1 == "linux" { print $2 }' | sort -u)
chk 'prepare-env.sh: вызовы pkg_catalog = ключи каталога' "$(diff <(echo "$usedl") <(echo "$havel") | wc -l)" 0
chk 'шагов Linux из каталога' "$(wc -l <<<"$havel")" 34
chk 'число строк linux' "$(cat_rows methods.tsv | awk -F'\t' '$1 == "linux"' | wc -l)" 100
bad=$(cat_rows methods.tsv | awk -F'\t' '$1 == "linux" && $6 !~ /^(-|optional)$/ { print $2; exit }'); chk 'methods.tsv: флаги Linux' "$bad" ''
chk 'prepare-env.sh: нет прямых вызовов pkg_install, кроме rpm Chrome' "$(grep -c 'pkg_install' "$(dirname "$0")/../../../linux/prepare-env.sh")" 1
PKG_FAIL=" "
pkg_install() { echo "INSTALL:$*"; [[ $PKG_FAIL != *" $1 "* ]]; }
mgr_have() { have() { local c; for c in $MGRS; do [[ $1 == "$c" ]] && return 0; done; return 1; }; }
MGRS="apt-get"; mgr_have; chk 'apt: Ruby'            "$(pkg_catalog RUBY)" 'INSTALL:ruby-full'
MGRS="yum";     mgr_have; chk 'yum как dnf: Ruby'    "$(pkg_catalog RUBY)" 'INSTALL:ruby ruby-devel'
MGRS="zypper";  mgr_have; chk 'zypper: R'            "$(pkg_catalog r)" 'INSTALL:R-base'
MGRS="pacman";  mgr_have; chk 'pacman: Fortran'      "$(pkg_catalog fortran)" 'INSTALL:gcc-fortran'
MGRS="apk";     mgr_have; chk 'неизвестный менеджер: BASE — набор other' "$(pkg_catalog BASE)" 'INSTALL:ca-certificates curl wget git jq zip unzip tar gzip make gcc python3'
MGRS="apk";     mgr_have; pkg_catalog RUBY >/dev/null; chk 'неизвестный менеджер: Ruby — код 2 (нет строк)' $? 2
MGRS="apk";     mgr_have; chk 'any для неизвестного менеджера: Podman' "$(pkg_catalog PODMAN)" 'INSTALL:podman buildah skopeo'
MGRS="apt-get"; mgr_have; chk 'строка менеджера важнее any: JDK apt' "$(pkg_catalog JAVA jdk17)" 'INSTALL:openjdk-17-jdk'
MGRS="pacman";  mgr_have; chk 'any без строки менеджера: JDK pacman' "$(pkg_catalog JAVA jdk17)" 'INSTALL:java-17-openjdk-devel'
MGRS="apt-get"; mgr_have; chk 'item: только выбранный' "$(pkg_catalog UTILS upx)" 'INSTALL:upx-ucl'
PKG_FAIL=" upx-ucl "; chk 'item: запасная строка после ошибки' "$(pkg_catalog UTILS upx | tr '\n' ' ')" 'INSTALL:upx-ucl INSTALL:upx '
PKG_FAIL=" upx-ucl upx "; pkg_catalog UTILS upx >/dev/null; chk 'item: все строки упали — код 1' $? 1
PKG_FAIL=" clang-17 "; pkg_catalog LLVM >/dev/null; chk 'optional: ошибка не портит код' $? 0
chk 'optional: версии LLVM по порядку' "$(pkg_catalog LLVM | tr '\n' ' ')" 'INSTALL:clang clang-format clang-tidy lld llvm INSTALL:clang-16 clang-format-16 clang-tidy-16 INSTALL:clang-17 clang-format-17 clang-tidy-17 INSTALL:clang-18 clang-format-18 clang-tidy-18 '
PKG_FAIL=" "
chk 'pkg_catalog_items: версии GCC' "$(pkg_catalog_items gccs | tr '\n' ' ')" '12 13 14 '
MGRS="dnf";     mgr_have; chk 'pkg_catalog_items: GCC только apt' "$(pkg_catalog_items gccs)" ''
pkg_catalog docs proto >/dev/null; chk 'dnf: item есть' $? 0
MGRS="zypper";  mgr_have; pkg_catalog docs proto >/dev/null; chk 'zypper: item нет — код 2' $? 2
MGRS="apt-get dnf"; mgr_have; chk 'порядок менеджеров: apt раньше dnf' "$(pkg_mgr_group)" apt
unset -f have pkg_install

bad=$(cat_rows licenses.tsv | awk -F'\t' 'NF != 6 { print $3; exit }'); chk 'licenses.tsv: 6 столбцов' "$bad" ''
bad=$(cat_rows licenses.tsv | awk -F'\t' '$1 !~ /^(lic|act)$/ || $2 !~ /^(linux|windows)$/ { print $3; exit }'); chk 'licenses.tsv: kind и ОС известны' "$bad" ''
bad=$(cat_rows licenses.tsv | awk -F'\t' 'seen[$1 FS $2 FS $3]++ { print $3; exit }'); chk 'licenses.tsv: записи без повторов' "$bad" ''
bad=$(cat_rows licenses.tsv | awk -F'\t' '$1 == "lic" && ($5 == "-" || $5 == "") { print $3; exit }'); chk 'licenses.tsv: у условий есть производитель' "$bad" ''
chk 'LIC_DB: число условий Linux' "${#LIC_DB[@]}" 7
chk 'LIC_DB: формат zypper' "$(printf '%s\n' "${LIC_DB[@]}" | grep '^zypper|')" 'zypper|@zypper|SUSE / openSUSE|'
chk 'ACT_DB: действия Linux' "${ACT_DB[*]}" 'docker|DOCKER scopeuser|@scopeuser'
chk 'licenses.tsv: число строк' "$(cat_rows licenses.tsv | wc -l)" 25

bad=$(cat_rows downloads.tsv | awk -F'\t' 'NF != 6 || $6 !~ /^[0-9a-f]{64}$/ || $5 !~ /^https:\/\// { print $1; exit }'); chk 'downloads.tsv: 6 столбцов, https, SHA-256' "$bad" ''
chk 'cat_download uv x86_64' "$(cat_download uv linux x86_64)" $'0.11.32\thttps://github.com/astral-sh/uv/releases/download/0.11.32/uv-x86_64-unknown-linux-gnu.tar.gz\taab924fd522efd06f1c5f3b93a243864fc453132c94b2dc49f1371b528a4b967'
chk 'cat_download uv aarch64 (хеш)' "$(cat_download uv linux aarch64 | cut -f3)" 4d4fa08d95b06642e5800df6a22bd71455f23f988269e18da2847971d8c0bf31
chk 'cat_download: нет архитектуры' "$(cat_download uv linux riscv64)" ''
exit $fail
