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
store_cached_mb() {
  local ix k=$1; shift; ix=$(store_root)/index.tsv; [[ -f $ix ]] || { echo 0; return 0; }
  awk -F'\t' -v k="$k" -v vs="$*" 'BEGIN { n = split(vs, v, " ") }
    $1 != k { next }
    { ok = (n == 0); for (i = 1; i <= n; i++) if ($2 == v[i] || index($2, v[i] ".") == 1) ok = 1 }
    ok && !seen[$3]++ { t += $5 }
    END { printf "%d\n", t / 1048576 }' "$ix"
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
store_mgr() {
  if command -v apt-get >/dev/null; then echo apt
  elif command -v dnf >/dev/null || command -v yum >/dev/null; then echo dnf
  elif command -v zypper >/dev/null; then echo zypper
  elif command -v pacman >/dev/null; then echo pacman
  elif command -v apk >/dev/null; then echo apk
  else return 1; fi
}
store_files() { [[ -d $1 ]] && find "$1" -type f \( -name '*.deb' -o -name '*.rpm' -o -name '*.pkg.tar.*' -o -name '*.apk' \) ! -name '*.sig' -printf '%P\n' | sort; }
zypper_lic() { if lic_ask zypper; then echo --auto-agree-with-licenses; fi; }
store_pkgs() {
  local mgr sd root files=() f; root=$(store_root)
  mgr=$(store_mgr) || return 2
  sd=$root/$mgr
  if (( OFFLINE )); then
    [[ -d $sd ]] || { warn "$(_t env.offline_missing "$*" "$sd")"; return 1; }
    store_verify_dir "$mgr" || return 1
    while IFS= read -r f; do files+=("$sd/$f"); done < <(store_files "$sd")
    case $mgr in
      apt) run apt-get install -y --no-download -o "Dir::Cache::archives=$sd/" "$@" ;;
      dnf) run "$(command -v dnf || command -v yum)" install -y --disablerepo='*' "${files[@]}" ;;
      zypper) run zypper --non-interactive --no-refresh install $(zypper_lic) "${files[@]}" ;;
      pacman) run pacman -U --needed --noconfirm "${files[@]}" ;;
      apk) run apk add --no-network "${files[@]}" ;;
    esac
    return
  fi
  mkdir -p "$sd"
  local before; before=$(store_files "$sd")
  case $mgr in
    apt)
      if [[ ${APT_UPDATED:-0} -eq 0 ]]; then run apt-get update -y && APT_UPDATED=1; fi
      run apt-get install -y --download-only -o "Dir::Cache::archives=$sd/" "$@" || return 1
      store_index_dir apt "$sd" "$before" "$*"
      run apt-get install -y -o "Dir::Cache::archives=$sd/" -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@" ;;
    dnf)
      local d; d=$(command -v dnf || command -v yum)
      run "$d" install -y --downloadonly --downloaddir="$sd" "$@" || return 1
      store_index_dir dnf "$sd" "$before" "$*"
      run "$d" install -y "$@" ;;
    zypper)
      run zypper --non-interactive --pkg-cache-dir "$sd" install --download-only $(zypper_lic) "$@" || return 1
      store_index_dir zypper "$sd" "$before" "$*"
      run zypper --non-interactive --pkg-cache-dir "$sd" install $(zypper_lic) "$@" ;;
    pacman)
      run pacman -Syw --needed --noconfirm --cachedir "$sd" "$@" || return 1
      store_index_dir pacman "$sd" "$before" "$*"
      run pacman -S --needed --noconfirm --cachedir "$sd" "$@" ;;
    apk)
      run apk fetch --recursive --output "$sd" "$@" || return 1
      store_index_dir apk "$sd" "$before" "$*"
      run apk add --no-cache "$@" ;;
  esac
}
store_index_dir() {
  local mgr=$1 sd=$2 before=$3 pk=$4 f ver root; root=$(store_root)
  while IFS= read -r f; do
    grep -qxF -- "$f" <<<"$before" && continue
    ver=$(basename "$f"); if [[ $ver == *.pkg.tar.* ]]; then ver=${ver%.pkg.tar.*}; else ver=${ver%.*}; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$mgr" "$ver" "$mgr/$f" "$(sha256sum "$sd/$f" | cut -d' ' -f1)" "$(stat -c %s "$sd/$f")" "$(date -u +%Y-%m-%d)" "$mgr:$pk" >> "$root/index.tsv"
  done < <(store_files "$sd")
  log "$(_t common.beta) $(_t env.store_saved "$sd")"
}
store_verify_dir() {
  local mgr=$1 root f h; root=$(store_root)
  while IFS= read -r f; do
    h=$(store_sha "$mgr" "$f")
    if [[ -z $h || $(sha256sum "$root/$mgr/$f" | cut -d' ' -f1) != "${h,,}" ]]; then warn "$(_t env.store_bad_hash "$root/$mgr/$f")"; return 1; fi
  done < <(store_files "$root/$mgr")
}
