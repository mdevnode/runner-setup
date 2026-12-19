#!/usr/bin/env bash
STORE_DIR=${RS_STORE:-}
KEEP_PKGS=${KEEP_PKGS:-0}
OFFLINE=${OFFLINE:-0}

store_root() {
  [[ -n $STORE_DIR ]] && { printf '%s' "$STORE_DIR"; return; }
  local h; h=$(user_home "${SUDO_USER:-root}"); printf '%s/.cache/runner-setup/packages' "${h:-/root}"
}
store_sha() {
  local ix; ix=$(store_root)/index.tsv; [[ -f $ix ]] || return 0
  awk -F'\t' -v k="$1" -v f="$1/$2" '$1 == k && $3 == f { h = $4 } END { if (h != "") print h }' "$ix"
}
store_version() {
  local ix; ix=$(store_root)/index.tsv; [[ -f $ix ]] || return 0
  awk -F'\t' -v k="$1" -v p="$2" '$1 == k && ($2 == p || index($2, p ".") == 1) { print $2 }' "$ix" | sort -uV | tail -n 1
}
fetch_pkg() {
  local key=$1 ver=$2 url=$3 dest=$4 sha=${5:-} f root got
  f=${url##*/}; f=${f%%\?*}; root=$(store_root)
  [[ -n $sha ]] || sha=$(store_sha "$key" "$f")
  if [[ -f $root/$key/$f ]]; then
    got=$(sha256sum "$root/$key/$f" | cut -d' ' -f1)
    if [[ -n $sha && ${got,,} == "${sha,,}" ]]; then cp -f -- "$root/$key/$f" "$dest"; log "$(_t env.store_hit "$root/$key/$f")"; return 0; fi
    warn "$(_t env.store_bad_hash "$root/$key/$f")"
  fi
  if (( OFFLINE )); then
    if [[ -z $sha ]]; then warn "$(_t env.offline_no_hash "$f" "$root")"; else warn "$(_t env.offline_missing "$f" "$root/$key")"; fi
    return 1
  fi
  run curl -fsSL -o "$dest" "$url" || return 1
  sha256_check "$dest" "$sha"
  if (( KEEP_PKGS )); then
    mkdir -p "$root/$key"; cp -f -- "$dest" "$root/$key/$f"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$key" "$ver" "$key/$f" "$(sha256sum "$dest" | cut -d' ' -f1)" "$(stat -c %s "$dest")" "$(date -u +%Y-%m-%d)" "$url" >> "$root/index.tsv"
    log "$(_t common.beta) $(_t env.store_saved "$root/$key/$f")"
  fi
}

tc_prune() {
  local t=$1 new=$2 line=$3 d v n=0
  for d in "$TOOLCACHE/$t"/*/; do
    [[ -d $d ]] || continue
    v=$(basename "$d")
    [[ $v == "$new" ]] && continue
    [[ $v == "$line" || $v == "$line".* ]] || continue
    [[ -f $d$TCA.complete ]] || continue
    command rm -rf -- "$d" && n=$((n + 1)) && log "$(_t env.patch_removed "$t" "$v" "$new")"
  done
  return 0
}
store_pkgs() {
  local mgr sd root; root=$(store_root)
  if command -v apt-get >/dev/null; then mgr=apt; elif command -v dnf >/dev/null || command -v yum >/dev/null; then mgr=dnf; else return 2; fi
  sd=$root/$mgr
  if (( OFFLINE )); then
    [[ -d $sd ]] || { warn "$(_t env.offline_missing "$*" "$sd")"; return 1; }
    store_verify_dir "$mgr" || return 1
    if [[ $mgr == apt ]]; then run apt-get install -y --no-download -o "Dir::Cache::archives=$sd/" "$@"
    else run "$(command -v dnf || command -v yum)" install -y --disablerepo='*' "$sd"/*.rpm; fi
    return
  fi
  mkdir -p "$sd"
  local before; before=$(ls "$sd" 2>/dev/null)
  if [[ $mgr == apt ]]; then
    if [[ ${APT_UPDATED:-0} -eq 0 ]]; then run apt-get update -y && APT_UPDATED=1; fi
    run apt-get install -y --download-only -o "Dir::Cache::archives=$sd/" "$@" || return 1
    store_index_dir apt "$sd" "$before" "$*"
    run apt-get install -y -o "Dir::Cache::archives=$sd/" -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
  else
    local d; d=$(command -v dnf || command -v yum)
    run "$d" install -y --downloadonly --downloaddir="$sd" "$@" || return 1
    store_index_dir dnf "$sd" "$before" "$*"
    run "$d" install -y "$@"
  fi
}
store_index_dir() {
  local mgr=$1 sd=$2 before=$3 pk=$4 f ver root; root=$(store_root)
  for f in "$sd"/*.deb "$sd"/*.rpm; do
    [[ -f $f ]] || continue
    grep -qxF -- "$(basename "$f")" <<<"$before" && continue
    ver=$(basename "$f"); ver=${ver%.*}
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$mgr" "$ver" "$mgr/$(basename "$f")" "$(sha256sum "$f" | cut -d' ' -f1)" "$(stat -c %s "$f")" "$(date -u +%Y-%m-%d)" "$mgr:$pk" >> "$root/index.tsv"
  done
  log "$(_t common.beta) $(_t env.store_saved "$sd")"
}
store_verify_dir() {
  local mgr=$1 root f h; root=$(store_root)
  for f in "$root/$mgr"/*.deb "$root/$mgr"/*.rpm; do
    [[ -f $f ]] || continue
    h=$(store_sha "$mgr" "$(basename "$f")")
    if [[ -z $h || $(sha256sum "$f" | cut -d' ' -f1) != "${h,,}" ]]; then warn "$(_t env.store_bad_hash "$f")"; return 1; fi
  done
}
