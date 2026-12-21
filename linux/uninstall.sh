#!/usr/bin/env bash
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
YES=0 DRY=0 KEEP_PKG=0 KEEP_RUN=0 KEEP_LOGS=0 KEEP_DIR=0 KEEP_IMG=0 KEEP_CACHE=0 U_LOCAL=0 F_SCOPE='' F_USER='' F_STORE='' TARGET='' ONLY=()
while [[ $# -gt 0 ]]; do case $1 in
  --yes) YES=1; shift ;; --dry-run) DRY=1; shift ;; --keep-packages) KEEP_PKG=1; shift ;; --keep-runners) KEEP_RUN=1; shift ;;
  --keep-logs) KEEP_LOGS=1; shift ;; --keep-dir) KEEP_DIR=1; shift ;; --local) U_LOCAL=1; shift ;;
  --keep-images) KEEP_IMG=1; shift ;; --keep-cache) KEEP_CACHE=1; shift ;; --store) F_STORE=${2:?}; shift 2 ;;
  --only) ONLY+=("${2:?}"); shift 2 ;;
  --scope) F_SCOPE=${2:?}; shift 2 ;; --scope-user) F_USER=${2:?}; F_SCOPE=user; shift 2 ;;
  -h|--help) _t help.uninstall; echo; exit 0 ;;
  -*) die "$(_t uninst.unknown_argument): $1" ;;
  *) TARGET=$1; shift ;;
esac; done

RUNNERS=()
load_runners() { mapfile -t RUNNERS < <(runners_scan); }
confirm() {
  (( YES )) && return 0
  [[ -t 0 ]] || die "$(_t uninst.no_terminal_confirm_add)"
  local a; read -r -p "$1 [y/N] " a; [[ ${a,,} == y || ${a,,} == yes || ${a,,} == д || ${a,,} == да ]]
}
remove_runner() {
  local plat user base args mode a=()
  IFS='|' read -r plat user base args mode <<<"$1"
  [[ $plat == unknown ]] && { warn "$(_t uninst.runner_platform_unknown_deleting): $base"; (( KEEP_DIR )) || rm -rf -- "$base"; registry_del "$base"; return 0; }
  read -ra a <<<"$args"
  a+=(--user "$user"); (( KEEP_DIR )) || a+=(--purge); (( U_LOCAL || ${2:-0} )) && a+=(--local)
  log "$(_t uninst.removing_runner) $plat: $base"
  "$DIR/$plat-runner.sh" remove "${a[@]}"
}

is_root_dir() { case ${1##*/} in bin|opt|share|lib|include|.local|.config|keyrings|sources.list.d|yum.repos.d|profile.d) return 0 ;; esac; return 1; }
safe_path() {
  case $1 in
    /usr/local/*|/opt/*|/etc/profile.d/*|/usr/share/*|/etc/apt/sources.list.d/*|/etc/apt/keyrings/*|/etc/yum.repos.d/*) return 0 ;;
    /home/*/.local/*|/home/*/.config/runner-setup*|/root/.local/*|/root/.config/runner-setup*) return 0 ;;
  esac
  return 1
}
manifests() {
  local f
  for f in "$RS_STATE"/manifest-*.tsv; do
    [[ -f $f ]] || continue
    case ${F_SCOPE:-any} in
      any) ;; all) [[ $f == */manifest-all.tsv ]] || continue ;;
      user) [[ $f == */manifest-user-* ]] || continue; [[ -z $F_USER || $f == */manifest-user-$F_USER.tsv ]] || continue ;;
    esac
    printf '%s\n' "$f"
  done
}
picked() { (( ${#ONLY[@]} == 0 )) && return 0; local k; for k in "${ONLY[@]}"; do [[ $k == "$1" ]] && return 0; done; return 1; }
declare -A MF_GROUPS=() MF_TITLE=()
MF_ITEMS=()
load_manifests() {
  local f l k g
  while IFS= read -r f; do
    while IFS= read -r l; do
      [[ -n $l ]] || continue
      mf_split "$l"; g=${MF_G:--}
      if [[ $MF_T == group ]]; then MF_TITLE[$MF_A]=$MF_B; continue; fi
      k="$MF_T"$'\t'"$MF_A"$'\t'"$MF_B"
      [[ -v MF_GROUPS[$k] ]] || MF_ITEMS+=("$k")
      [[ " ${MF_GROUPS[$k]:-} " == *" $g "* ]] || MF_GROUPS[$k]="${MF_GROUPS[$k]:-}${MF_GROUPS[$k]:+ }$g"
    done < "$f"
  done < <(manifests)
}
group_title() {
  case $1 in
    -) _t uninst.no_step_shared_settings ;;
    runner) _t uninst.runner_programs_gitlab_runner ;;
    *) printf '%s' "${MF_TITLE[$1]:-$1}" ;;
  esac
}
item_picked() { local g; for g in ${MF_GROUPS[$1]}; do picked "tool:$g" || return 1; done; return 0; }

own_images() {
  docker_ready || return 0
  local i; for i in "$GH_IMAGE" "$GL_IMAGE" "$GITEA_IMAGE"; do docker image inspect "$i" >/dev/null 2>&1 && printf '%s\n' "$i"; done; return 0
}
image_users() { docker ps --all --filter "ancestor=$1" --format '{{.Names}}' 2>/dev/null | paste -sd ' ' || true; }
cache_dirs() {
  local d
  { [[ -n $F_STORE ]] && printf '%s\n' "${F_STORE%/}"
    for d in /root /home/*; do printf '%s/.cache/runner-setup/packages\n' "$d"; done; } | while IFS= read -r d; do [[ -d $d ]] && printf '%s\n' "$d"; done | sort -u
}
cache_foreign() {
  comm -23 <(cd "$1" && find . -type f ! -path './index.tsv' ! -path '*/partial/*' ! -name lock | sed 's|^\./||' | sort) \
    <(awk -F'\t' 'NF >= 3 { print $3 }' "$1/index.tsv" 2>/dev/null | sort -u) | head -n 3 | paste -sd ' ' || true
}
ask_shared() {
  if (( YES )) || [[ ! -t 0 ]]; then warn "$1 - $(_t uninst.kept_shared)"; return 1; fi
  local a; read -r -p "$1. $(_t uninst.remove_anyway) [y/N] " a; [[ ${a,,} == y || ${a,,} == yes || ${a,,} == д || ${a,,} == да ]]
}

pkg_remove() {
  if   command -v apt-get >/dev/null; then run apt-get purge -y "$@" && run apt-get autoremove -y
  elif command -v dnf >/dev/null;     then run dnf remove -y "$@"
  elif command -v yum >/dev/null;     then run yum remove -y "$@"
  elif command -v zypper >/dev/null;  then run zypper --non-interactive remove "$@"
  elif command -v pacman >/dev/null;  then run pacman -Rns --noconfirm "$@"
  elif command -v apk >/dev/null;     then run apk del "$@"
  else warn "$(_t uninst.no_package_manager_found)"; return 1; fi
}

case $CMD in
  list)
    load_runners
    printf '%s%s%s\n' "$C_H" "$(_t uninst.runners)" "$C_0"
    if (( ${#RUNNERS[@]} == 0 )); then echo "  $(_t uninst.none_found)"; fi
    n=0; for r in "${RUNNERS[@]}"; do n=$((n+1)); IFS='|' read -r plat user base args mode <<<"$r"
      printf '  %2d) %-7s %-7s %-14s %s\n' "$n" "$plat" "$mode" "$user" "$base"; done
    printf '\n%s%s%s\n' "$C_H" "$(_t uninst.tool_install_logs)" "$C_0"
    found=0; while IFS= read -r f; do found=1
      printf '  %s: %s %s, %s %s\n' "$(basename "$f" .tsv | sed 's/^manifest-//')" "$(grep -c '^pkg' "$f")" "$(_t uninst.packages)" "$(grep -c '^path' "$f")" "$(_t uninst.paths)"
    done < <(manifests)
    (( found )) || echo "  $(_t uninst.none)"
    ;;
  items)
    load_runners
    for r in "${RUNNERS[@]}"; do IFS='|' read -r plat user base args mode <<<"$r"
      printf 'runner:%s\t%s\t%s\n' "$base" "$(_t uninst.runner) $plat ($mode, $user)" "$base"; done
    load_manifests
    declare -A np=() nf=() ne=()
    gs=()
    for k in "${MF_ITEMS[@]}"; do
      t=${k%%$'\t'*}
      for g in ${MF_GROUPS[$k]}; do
        [[ -v np[$g] ]] || { gs+=("$g"); np[$g]=0; nf[$g]=0; ne[$g]=0; }
        case $t in pkg) np[$g]=$(( np[$g] + 1 )) ;; path) nf[$g]=$(( nf[$g] + 1 )) ;; *) ne[$g]=$(( ne[$g] + 1 )) ;; esac
      done
    done
    for g in "${gs[@]}"; do
      printf 'tool:%s\t%s\t%s\n' "$g" "$(group_title "$g")" "$(_t uninst.packages) ${np[$g]}, $(_t uninst.paths) ${nf[$g]}, $(_t uninst.settings) ${ne[$g]}"
    done
    [[ -z $F_SCOPE ]] && for p in "$EPH_ETC" "$EPH_LIB" "$RS_STATE" /etc/profile.d/toolcache.sh; do
      [[ -e $p ]] && { printf 'own\t%s\t%s\n' "$(_t uninst.runner_setup_own_files)" "$EPH_ETC $EPH_LIB $RS_STATE"; break; }
    done
    [[ -z $F_SCOPE && -d $RS_LOG_DIR ]] && printf 'logs\t%s\t%s\n' "$(_t uninst.install_logs)" "$RS_LOG_DIR"
    if [[ -z $F_SCOPE ]]; then
      mapfile -t IMGS < <(own_images); (( ${#IMGS[@]} )) && printf 'images\t%s\t%s\n' "$(_t uninst.runner_images)" "${IMGS[*]}"
      mapfile -t CACHES < <(cache_dirs); (( ${#CACHES[@]} )) && printf 'cache\t%s\t%s\n' "$(_t uninst.package_cache)" "${CACHES[*]}"
    fi
    true
    ;;
  runner)
    load_runners
    [[ -n $TARGET ]] || die "$(_t uninst.give_runner_number_from)"
    sel=''
    if [[ $TARGET =~ ^[0-9]+$ ]]; then sel=${RUNNERS[TARGET-1]:-}
    else for r in "${RUNNERS[@]}"; do IFS='|' read -r _ _ base _ _ <<<"$r"; [[ $base == "${TARGET%/}" ]] && sel=$r; done; fi
    [[ -n $sel ]] || die "$(_t uninst.runner_not_found): $TARGET ($(_t uninst.see) $0 list)"
    IFS='|' read -r plat user base args mode <<<"$sel"
    echo "$(_t uninst.will_removed):"
    echo "  $(_t uninst.runner_2) $plat ($mode, $(_t uninst.user) $user): $(_t uninst.service_or_container_registration)"
    (( KEEP_DIR )) || echo "  $(_t uninst.directory) $base"
    (( DRY )) && exit 0
    confirm "$(_t uninst.remove)" || { echo "$(_t uninst.cancelled)"; exit 0; }
    remove_runner "$sel"
    ;;
  all)
    load_runners
    (( KEEP_RUN )) && RUNNERS=()
    [[ -n $F_SCOPE ]] && RUNNERS=()
    SEL=(); for r in "${RUNNERS[@]}"; do IFS='|' read -r _ _ base _ _ <<<"$r"; picked "runner:$base" && SEL+=("$r"); done; RUNNERS=("${SEL[@]}")
    PKGS=() PATHS=() ENVS=() BLOCKS=() SKIPPED=0
    load_manifests
    for k in "${MF_ITEMS[@]}"; do
      item_picked "$k" || { SKIPPED=$(( SKIPPED + 1 )); continue; }
      IFS=$'\x1f' read -r t a b <<<"${k//$'\t'/$'\x1f'}"
      case $t in pkg) PKGS+=("$a") ;; path) PATHS+=("$a") ;; env) ENVS+=("$a"$'\t'"$b") ;; block) BLOCKS+=("$a") ;; esac
    done
    (( KEEP_PKG )) && PKGS=()
    mapfile -t PATHS < <(printf '%s\n' "${PATHS[@]}" | awk 'NF' | sort -u -r)
    OWN=()
    [[ -z $F_SCOPE ]] && picked own && for p in "$EPH_ETC" "$EPH_LIB" "$RS_STATE" /etc/profile.d/toolcache.sh; do [[ -e $p ]] && OWN+=("$p"); done
    [[ -z $F_SCOPE ]] && (( ! KEEP_LOGS )) && picked logs && [[ -d $RS_LOG_DIR ]] && OWN+=("$RS_LOG_DIR")
    IMGS=() CACHES=()
    if [[ -z $F_SCOPE ]] && (( ! KEEP_IMG )) && picked images; then mapfile -t IMGS < <(own_images); fi
    if [[ -z $F_SCOPE ]] && (( ! KEEP_CACHE )) && picked cache; then mapfile -t CACHES < <(cache_dirs); fi

    echo "$(_t uninst.will_removed):"
    if (( ${#RUNNERS[@]} )); then echo "  $(_t uninst.runners) (${#RUNNERS[@]}):"
      for r in "${RUNNERS[@]}"; do IFS='|' read -r plat user base args mode <<<"$r"; echo "    $plat $mode $user $base"; done; fi
    if (( ${#PKGS[@]} )); then echo "  $(_t uninst.packages_2) (${#PKGS[@]}): ${PKGS[*]}"; fi
    if (( ${#PATHS[@]} )); then echo "  $(_t uninst.files_directories) (${#PATHS[@]}):"; printf '    %s\n' "${PATHS[@]}"; fi
    if (( ${#ENVS[@]} )); then echo "  $(_t uninst.environment_variables):"; for e in "${ENVS[@]}"; do echo "    ${e%%$'\t'*} ($(_t uninst.in) ${e#*$'\t'})"; done; fi
    if (( ${#BLOCKS[@]} )); then echo "  $(_t uninst.runner_setup_block): ${BLOCKS[*]}"; fi
    if (( ${#OWN[@]} )); then echo "  $(_t uninst.runner_setup_own_files_2): ${OWN[*]}"; fi
    if (( ${#IMGS[@]} )); then echo "  $(_t uninst.runner_images): ${IMGS[*]}"; fi
    if (( ${#CACHES[@]} )); then echo "  $(_t uninst.package_cache): ${CACHES[*]}"; fi
    (( SKIPPED )) && echo "  $(_t uninst.kept_not_selected_or): $SKIPPED"
    if (( ! ${#RUNNERS[@]} && ! ${#PKGS[@]} && ! ${#PATHS[@]} && ! ${#ENVS[@]} && ! ${#BLOCKS[@]} && ! ${#OWN[@]} && ! ${#IMGS[@]} && ! ${#CACHES[@]} )); then
      echo "  $(_t uninst.nothing_runner_setup_has)"; exit 0
    fi
    (( DRY )) && exit 0
    confirm "$(_t uninst.remove_everything_listed)" || { echo "$(_t uninst.cancelled)"; exit 0; }

    fails=0 kept=0
    for r in "${RUNNERS[@]}"; do remove_runner "$r" 1 || { fails=$((fails+1)); warn "$(_t uninst.runner_not_fully_removed): $r"; }; done
    if (( ${#PKGS[@]} )); then log "$(_t uninst.removing_packages)"; pkg_remove "${PKGS[@]}" || fails=$((fails+1)); fi
    for p in "${PATHS[@]}"; do
      [[ -e $p || -L $p ]] || continue
      safe_path "$p" || { warn "$(_t uninst.skipped_outside_allowed_locations): $p"; continue; }
      pkg_owned "$p" && { warn "$(_t uninst.skipped_now_owned_by): $p"; continue; }
      if [[ -d $p && ! -L $p ]] && is_root_dir "$p"; then rmdir -- "$p" 2>/dev/null || true; else rm -rf -- "$p"; fi
    done
    for b in /usr/local/bin /home/*/.local/bin /root/.local/bin; do [[ -d $b ]] && find "$b" -maxdepth 1 -xtype l -delete 2>/dev/null; done
    for e in "${ENVS[@]}"; do k=${e%%$'\t'*}; f=${e#*$'\t'}; [[ -f $f ]] && sed -i "/^$k=/d" "$f"; done
    for f in "${BLOCKS[@]}"; do [[ -f $f ]] && sed -i '/^# >>> runner-setup >>>$/,/^# <<< runner-setup <<<$/d' "$f"; done
    for p in "${OWN[@]}"; do rm -rf -- "$p"; done
    for i in "${IMGS[@]}"; do
      u=$(image_users "$i")
      if [[ -z $u ]]; then run docker rmi "$i" || fails=$((fails+1))
      elif ask_shared "$(_t uninst.image_in_use "$i" "$u")"; then run docker rmi --force "$i" || fails=$((fails+1))
      else kept=$((kept+1)); fi
    done
    for d in "${CACHES[@]}"; do
      x=$(cache_foreign "$d")
      [[ -z $x ]] || ask_shared "$(_t uninst.cache_foreign "$d" "$x")" || { kept=$((kept+1)); continue; }
      rm -rf -- "$d"; log "$(_t uninst.cache_removed "$d")"
    done
    if [[ -n $F_SCOPE ]] && (( ! ${#ONLY[@]} )); then while IFS= read -r f; do rm -f -- "$f"; done < <(manifests)
    elif (( ${#ONLY[@]} )); then
      while IFS= read -r f; do
        [[ -f $f ]] || continue
        tmp=$(mktemp)
        while IFS= read -r l; do
          mf_split "$l"; k="$MF_T"$'\t'"$MF_A"$'\t'"$MF_B"
          if [[ $MF_T != group ]] && [[ -v MF_GROUPS[$k] ]] && item_picked "$k"; then
            case $MF_T in path) [[ -e $MF_A || -L $MF_A ]] || continue ;; pkg) (( KEEP_PKG )) || pkg_installed "$MF_A" || continue ;; *) continue ;; esac
          fi
          printf '%s\n' "$l"
        done < "$f" > "$tmp"
        cat "$tmp" > "$f"; rm -f "$tmp"
      done < <(manifests)
    fi
    systemctl daemon-reload 2>/dev/null || true
    if (( fails )); then warn "$(_t uninst.done_with_errors): $fails"; exit 1; fi
    if (( kept )); then log "$(_t uninst.done_kept_shared "$kept")"; else log "$(_t uninst.done_everything_listed_was)"; fi
    ;;
  *) _t help.uninstall; echo; exit 1 ;;
esac
