#!/usr/bin/env bash
RS_CATALOG=${RS_CATALOG:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data/catalog}

cat_rows() {
  local f=$RS_CATALOG/$1; [[ -f $f ]] || return 1
  awk '/^[[:space:]]*#/ || !NF { next } { print }' "$f"
}
cat_get() {
  local f=$RS_CATALOG/$1; [[ -f $f ]] || return 1
  awk -F'\t' -v k="$2" -v n="$3" '/^[[:space:]]*#/ || !NF { next } $1 == k { print ($n == "-" ? "" : $n); exit }' "$f"
}
cat_load_versions() {
  local k fl pa nm ol ow sl sw md pf ll lw
  VER_KEYS=()
  while IFS=$'\t' read -r k fl pa nm ol ow sl sw md pf ll lw; do
    [[ $md == - ]] && md=""; [[ $pf == - ]] && pf=""; [[ $ll == - ]] && ll=""
    VER_KEYS+=("$k"); VER_FLAG[$k]=$fl; VER_NAME[$k]=$nm; VER_OPTS[$k]=$ol; VER_SEL[$k]=$sl
    VER_DEF[$k]=$md; VER_PREF[$k]=$pf; VER_LIST[$k]=$ll
  done < <(cat_rows versions.tsv)
}
cat_load_stacks() {
  local os=$1 o k g l
  STACK_KEYS=()
  while IFS=$'\t' read -r o k g l; do
    [[ $o == "$os" ]] || continue
    STACK_KEYS+=("$k"); STACK_LABEL[$k]=$l; STACK_GROUP[$k]=$g
  done < <(cat_rows stacks.tsv)
}

pkg_mgr_group() {
  if have apt-get; then echo apt
  elif have dnf || have yum; then echo dnf
  elif have zypper; then echo zypper
  elif have pacman; then echo pacman
  else echo other; fi
}
pkg_catalog_rows() {
  [[ -f $RS_CATALOG/methods.tsv ]] || return 1
  awk -F'\t' -v k="$1" -v g="$2" -v it="$3" '/^[[:space:]]*#/ || !NF { next }
    $1 == "linux" && $2 == k && (it == "" || $7 == it) && ($3 == g || $3 == "any") {
      if (!($7 in seen)) { seen[$7] = 1; order[++n] = $7 }
      c[$7 SUBSEP $3]++; row[$7 SUBSEP $3 SUBSEP c[$7 SUBSEP $3]] = $4 "\t" $6 }
    END { for (i = 1; i <= n; i++) { m = ((order[i] SUBSEP g) in c) ? g : "any"
      for (j = 1; j <= c[order[i] SUBSEP m]; j++) print order[i] "\t" row[order[i] SUBSEP m SUBSEP j] } }' "$RS_CATALOG/methods.tsv"
}
pkg_catalog_items() { pkg_catalog_rows "$1" "$(pkg_mgr_group)" "" | cut -f1 | uniq; }
pkg_catalog() {
  local rows it ids fl rc=0
  local -A got=() opt=()
  rows=$(pkg_catalog_rows "$1" "$(pkg_mgr_group)" "${2:-}")
  [[ -n $rows ]] || return 2
  while IFS=$'\t' read -r -u 3 it ids fl; do
    [[ ,$fl, == *,optional,* ]] && opt[$it]=1
    [[ ${got[$it]:-} == 1 ]] && continue
    got[$it]=0
    pkg_install $ids && got[$it]=1
  done 3<<<"$rows"
  for it in "${!got[@]}"; do [[ ${got[$it]} == 1 || -n ${opt[$it]:-} ]] || rc=1; done
  return $rc
}
cat_download() {
  [[ -f $RS_CATALOG/downloads.tsv ]] || return 1
  awk -F'\t' -v k="$1" -v o="$2" -v a="$3" '/^[[:space:]]*#/ || !NF { next }
    $1 == k && $3 == o && $4 == a { u = $5; gsub(/\{version\}/, $2, u); gsub(/\{arch\}/, a, u); print $2 "\t" u "\t" $6; exit }' "$RS_CATALOG/downloads.tsv"
}

RS_SIZE_IDX=${RS_SIZE_IDX:-$(dirname "${RS_SIZES:-$RS_CATALOG/packages.tsv}")/sizes.tsv}
declare -A SZ_BASE=() SZ_PERV=() SZ_WHERE=() SZ_CHECK=() SZ_MEAS=() SZ_DL=() SZ_INSTV=()
SZ_LOADED=0
cat_load_sizes() {
  local os=${1:-linux} out; SZ_BASE=() SZ_PERV=() SZ_WHERE=() SZ_CHECK=() SZ_MEAS=() SZ_DL=() SZ_INSTV=()
  out=$(awk -F'\t' -v os="$os" -v pk="${RS_SIZES:-$RS_CATALOG/packages.tsv}" -v ix="$RS_SIZE_IDX" '
    BEGIN {
      while ((getline l < pk) > 0) { if (l ~ /^[[:space:]]*#/ || l == "") continue; split(l, a, "\t"); k = tolower(a[1])
        printf "SZ_BASE[%s]=0 SZ_PERV[%s]=0 SZ_WHERE[%s]=%s SZ_CHECK[%s]=%s\n", k, k, k, a[2], k, (a[3] == "" ? "-" : a[3]) }
      close(pk)
      while ((getline l < ix) > 0) { if (l ~ /^[[:space:]]*#/ || l == "") continue; split(l, a, "\t"); if (a[3] != os) continue; k = tolower(a[1])
        if (a[4] == "-") {
          if (a[6] ~ /^[0-9]+$/) { if (a[2] == "-") printf "SZ_BASE[%s]=%d\n", k, int((a[6] + 1023) / 1024); else if (a[2] == "*") printf "SZ_PERV[%s]=%d\n", k, int((a[6] + 1023) / 1024) }
          continue }
        if (a[5] ~ /^[0-9]+$/) printf "SZ_DL[%s|%s]=%d\n", k, a[2], int((a[5] + 1023) / 1024)
        if (a[6] ~ /^[0-9]+$/ && a[2] != "-") printf "SZ_INSTV[%s|%s]=%d\n", k, a[2], int((a[6] + 1023) / 1024)
        if (a[6] ~ /^[0-9]+$/ && a[2] == "-") printf "SZ_MEAS[%s]=%d\n", k, int((a[6] + 1023) / 1024) }
    }' 2>/dev/null) || return 0
  eval "${out//$'\n'/;}"; SZ_LOADED=1
}
cat_sz_ready() { (( SZ_LOADED )) || cat_load_sizes "${RS_OS:-linux}"; }
size_est() { cat_sz_ready; [[ -z ${SZ_MEAS[${1,,}]:-} ]]; }
size_dl() {
  cat_sz_ready; local k=${1,,} v t=0; shift
  if (( $# == 0 )); then [[ -n ${SZ_DL[$k|-]:-} ]] && echo "${SZ_DL[$k|-]}"; return 0; fi
  for v in "$@"; do [[ -n ${SZ_DL[$k|$v]:-} ]] || return 0; t=$(( t + SZ_DL[$k|$v] )); done; echo "$t"
}

ver_stack() { case ${1,,} in node|go|pythons|jdks|dotnetall) return 0 ;; esac; return 1; }
ver_present() {
  local k=${1,,} v=$2 tc=${TC_ROOT:-${AGENT_TOOLSDIRECTORY:-/opt/hostedtoolcache}} a=${TC_ARCH:-} d
  if [[ -z $a ]]; then case $(uname -m) in x86_64|amd64) a=x64 ;; aarch64|arm64) a=arm64 ;; *) a=arm ;; esac; fi
  case $k in
    node) compgen -G "$tc/node/$v.*/$a.complete" >/dev/null ;;
    go) compgen -G "$tc/go/$v.*/$a.complete" >/dev/null || [[ -f $tc/go/$v/$a.complete ]] ;;
    pythons) compgen -G "$tc/Python/$v.*/$a.complete" >/dev/null ;;
    jdks) [[ -x ${JDK_ROOT:-/usr/lib/jvm}/temurin-$v-jdk/bin/java ]] || compgen -G "$tc/Java_Temurin-Hotspot_jdk/$v.*/$a.complete" >/dev/null ;;
    dotnetall) for d in ${DOTNET_DIRS:-/usr/share/dotnet /usr/lib/dotnet}; do compgen -G "$d/sdk/$v.*" >/dev/null && return 0; done; return 1 ;;
    *) return 1 ;;
  esac
}
ver_missing() {
  local k=$1 v; shift
  for v in "$@"; do ver_present "$k" "$v" || printf '%s\n' "$v"; done
}
declare -A TS_CACHE=() KS_MEMO=()
TS_INSTALLED=0 TS_VERSION='' TS_SOURCE='' TS_BROKEN=0 TS_PROBE=''
tool_state_reset() { TS_CACHE=(); KS_MEMO=(); }
tool_state_warm() {
  local k d n=0 f; d=$(mktemp -d 2>/dev/null) || return 0
  for k in "$@"; do
    k=${k,,}; [[ -n ${TS_CACHE[$k]+x} ]] && continue
    ( tool_state "$k" >/dev/null; printf '%s' "${TS_CACHE[$k]:--}" > "$d/$k" ) &
    (( ++n % 8 )) || wait -n 2>/dev/null || true
  done
  wait
  for f in "$d"/*; do [[ -f $f ]] && TS_CACHE[${f##*/}]=$(cat "$f"); done
  rm -rf "$d"
  return 0
}
_ts_log() {
  declare -F _log_init >/dev/null 2>&1 || return 0; _log_init
  printf '%s state: %s\n' "$(date '+%F %T')" "$*" >> "${RS_LOG:-/dev/null}" 2>/dev/null || true
}
tool_state() {
  local k=${1,,} row key os pk cmd va re pa p inst=0 cmdok=0 ver='' out f
  if [[ -n ${TS_CACHE[$k]+x} ]]; then
    [[ ${TS_CACHE[$k]} == - ]] && return 1
    IFS=$'\x1f' read -r TS_INSTALLED TS_VERSION TS_SOURCE TS_BROKEN TS_PROBE <<<"${TS_CACHE[$k]}"; return 0
  fi
  TS_INSTALLED=0 TS_VERSION='' TS_SOURCE='' TS_BROKEN=0 TS_PROBE=''
  row=$(cat_rows state.tsv 2>/dev/null | awk -F'\t' -v k="$k" '$1 == k && $2 == "linux" { print; exit }')
  [[ -n $row ]] || { TS_CACHE[$k]=-; return 1; }
  IFS=$'\t' read -r key os pk cmd va re pa <<<"$row"
  [[ $pk == - ]] && pk=''; [[ $va == - ]] && va=''; [[ $re == - ]] && re=''; [[ $pa == - ]] && pa=''
  local pkgs=($pk)
  for f in "${RS_STATE:-/var/lib/runner-setup}"/manifest-*.tsv; do
    [[ -f $f ]] || continue
    while IFS= read -r p; do [[ -n $p ]] && pkgs+=("$p"); done < <(awk -F'\t' -v g="$k" '$1 == "pkg" && tolower($4) == g { print $2 }' "$f")
  done
  for p in "${pkgs[@]}"; do declare -F pkg_installed >/dev/null && pkg_installed "$p" && { inst=1; break; }; done
  if command -v "$cmd" >/dev/null 2>&1; then
    out=$(timeout 10 "$cmd" $va 2>&1 </dev/null) && cmdok=1
    if (( cmdok )) && [[ -n $re ]]; then ver=$(grep -oE "$re" <<<"$out" | head -n1); fi
    if (( cmdok )) && [[ -n $pa ]]; then if timeout 10 "$cmd" $pa >/dev/null 2>&1 </dev/null; then TS_PROBE=ok; else TS_PROBE=fail; fi; fi
  fi
  if (( inst && cmdok )); then TS_INSTALLED=1 TS_SOURCE=installer TS_VERSION=$ver
  elif (( inst )); then TS_INSTALLED=1 TS_SOURCE=installer TS_BROKEN=1
  elif (( cmdok )); then TS_INSTALLED=1 TS_SOURCE=command TS_VERSION=$ver; fi
  TS_CACHE[$k]=$TS_INSTALLED$'\x1f'$TS_VERSION$'\x1f'$TS_SOURCE$'\x1f'$TS_BROKEN$'\x1f'$TS_PROBE
  _ts_log "$(_t common.tool_state_log "$k" "$( ((TS_INSTALLED)) && _t common.ts_installed || _t common.ts_missing )" "${TS_VERSION:-?}" "${TS_SOURCE:--}" "$( ((TS_BROKEN)) && _t common.ts_broken )" "${TS_PROBE:--}" "$cmd ${va}")"
  return 0
}
ts_note() {
  local src t
  src=$([[ $TS_SOURCE == installer ]] && _t menu.state_src_installer || _t menu.state_src_command)
  if (( TS_BROKEN )); then t=$(_t menu.state_broken "$src")
  elif [[ -n $TS_VERSION ]]; then t=$(_t menu.state_have "$src" "$TS_VERSION")
  else t=$(_t menu.state_have_nov "$src"); fi
  [[ $TS_PROBE == fail ]] && t+=" / $(_t menu.state_probe_fail)"
  printf '%s' "$t"
}
