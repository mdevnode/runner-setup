#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C.UTF-8

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 UCF_FORCE_CONFFOLD=1

source "$(dirname "${BASH_SOURCE[0]}")/lang.sh"
if [[ -t 1 ]]; then C_B=$'\033[1;34m' C_Y=$'\033[1;33m' C_R=$'\033[1;31m' C_G=$'\033[1;32m' C_D=$'\033[2m' C_H=$'\033[1m' C_0=$'\033[0m'
else C_B='' C_Y='' C_R='' C_G='' C_D='' C_H='' C_0=''; fi
_IND=''
SYM_ELL='...'
SYM_LIC='!'
SPIN=('|' '/' '-' '\')
str_fit() {
  local s=$1 w=$2
  (( w < 1 )) && { FIT=""; return 0; }
  if (( ${#s} > w )); then if (( w > ${#SYM_ELL} )); then s="${s:0:w-${#SYM_ELL}}$SYM_ELL"; else s=${s:0:w}; fi; fi
  printf -v FIT '%s%*s' "$s" $(( w - ${#s} )) ''
}
_pad() { str_fit "$1" "$2"; printf '%s' "$FIT"; }
tok_pat()    { _t common.personal_access_token_pat; }
tok_runner() { _t common.self_hosted_runner_token; }
tok_field()  { if [[ $1 == auto ]]; then printf '%s: %s' "$(_t common.automatic)" "$(tok_pat)"; else printf '%s: %s' "$(_t common.manual)" "$(tok_runner)"; fi; }
rtype_label() { case $1 in once) _t common.rtype_once ;; auto) _t common.rtype_auto ;; *) _t common.rtype_persistent ;; esac; }
rtype_opts()  { printf '%s/%s/%s' "$(rtype_label persistent)" "$(rtype_label once)" "$(rtype_label auto)"; }
rtype_key()   { local k; for k in persistent once auto; do [[ $1 == "$(rtype_label "$k")" || $1 == "$k" ]] && { printf '%s' "$k"; return 0; }; done; printf persistent; }
rtype_token() { if [[ $1 == auto ]]; then printf pat; else printf runner; fi; }
rtype_args()  { case $1 in once) printf '%s' --once ;; auto) printf '%s' --ephemeral ;; esac; }
source "$(dirname "${BASH_SOURCE[0]}")/catalog.sh"
source "$(dirname "${BASH_SOURCE[0]}")/store.sh"
source "$(dirname "${BASH_SOURCE[0]}")/licenses.sh"

_ev() { [[ -n ${RS_EVENTS:-} ]] || return 0; local IFS=$'\t' a=("$@"); a=("${a[@]//[$'\t\n']/ }"); printf '%s\n' "${a[*]}" >> "$RS_EVENTS" 2>/dev/null || true; }

log()  { printf '%s%s[+]%s %s\n' "$_IND" "$C_B" "$C_0" "$*"; _ev msg "$*"; }
warn() { printf '%s%s[!]%s %s\n' "$_IND" "$C_Y" "$C_0" "$*" >&2; _ev warn "$*"; [[ -n ${SEC_CUR:-} ]] && SEC_WARN=1; return 0; }
die()  { printf '%s%s[x]%s %s\n' "$_IND" "$C_R" "$C_0" "$*" >&2; _ev err "$*"; exit "${DIE_RC:-1}"; }

RS_LOG_DIR=${RS_LOG_DIR:-/var/log/runner-setup}
RS_LOG=${RS_LOG:-}
_EV_LOG=0
_log_init() {
  if [[ -z $RS_LOG ]]; then
    mkdir -p "$RS_LOG_DIR" 2>/dev/null || RS_LOG_DIR=${TMPDIR:-/tmp}
    RS_LOG=$RS_LOG_DIR/install-$(date +%Y%m%d-%H%M%S).log
    : >> "$RS_LOG"; chmod 600 "$RS_LOG" 2>/dev/null || true
    export RS_LOG
  fi
  (( _EV_LOG )) || { _EV_LOG=1; _ev logfile "$RS_LOG"; }
  return 0
}
_dur() { local s=$1; if (( s < 60 )); then printf '%s %s' "$s" "$(_t common.s)"; else printf '%d %s %02d %s' $((s/60)) "$(_t common.m)" $((s%60)) "$(_t common.s)"; fi; }
mask_cmd() {
  local out=() hide=0 a
  for a in "$@"; do
    if (( hide )); then out+=('***'); hide=0; continue; fi
    case ${a,,} in
      --*token|--*password|--*secret|--pat|-p) out+=("$a"); hide=1 ;;
      --*token=*|--*password=*|--*secret=*) out+=("${a%%=*}=***") ;;
      *://*:*@*) out+=("$(sed -E 's#(://[^:/]+):[^@]*@#\1:***@#' <<<"$a")") ;;
      *) [[ $a == *' '* ]] && out+=("'$a'") || out+=("$a") ;;
    esac
  done
  printf '%s' "${out[*]}"
}

SEC_N=0 SEC_TOTAL=0 SEC_CUR='' SEC_T0=0 SEC_WARN=0 SEC_OK=0 SEC_FAIL=0 SEC_PRESENT=0 SEC_SKIP=0
SUM_ROWS=()
flag_on() { local v=${1^^}; [[ ${!v:-0} == 1 ]] && return 0; [[ ${ON[${1,,}]:-0} == 1 ]] 2>/dev/null; }
plan_init() {
  local f
  _log_init
  SEC_TOTAL=0
  for f in $(grep -oE '\bsection [A-Za-z_]+' "$1" | awk '{print $2}'); do flag_on "$f" && SEC_TOTAL=$((SEC_TOTAL+1)); done
  printf '%s%s%s %s\n' "$C_H" "$(_t common.environment_setup)" "$C_0" "$C_D($(_t common.steps): $SEC_TOTAL, $(_t common.log): $RS_LOG)$C_0"
  _ev plan "$SEC_TOTAL" "$RS_LOG"
}
_sec_close() {
  [[ -n $SEC_CUR ]] || return 0
  snap_record
  local st
  if   (( SEC_SKIP ));     then st=skipped
  elif (( SEC_FAIL && ! SEC_OK )); then st=fail
  elif (( SEC_FAIL || SEC_WARN )); then st=warn
  elif (( SEC_OK ));      then st=ok
  elif (( SEC_PRESENT )); then st=present
  else st='done'; fi
  SUM_ROWS+=("$SEC_N|$SEC_CUR|$st|$(( $(date +%s) - SEC_T0 ))")
  _ev "done" "$SEC_N" "$st" $(( $(date +%s) - SEC_T0 ))
  SEC_CUR=''; _IND=''
}
section() {
  flag_on "$1" || return 1
  _sec_close
  SEC_N=$((SEC_N+1)); SEC_CUR=${2:-$1}; SEC_FLAG=$1; SEC_T0=$(date +%s); SEC_WARN=0 SEC_OK=0 SEC_FAIL=0 SEC_PRESENT=0 SEC_SKIP=0
  manifest_add group "$1" "$SEC_CUR"
  printf '\n%s[%d/%d]%s %s%s%s\n' "$C_B" "$SEC_N" "$SEC_TOTAL" "$C_0" "$C_H" "$SEC_CUR" "$C_0"
  _ev step "$SEC_N" "$SEC_CUR"
  _log_init; printf '\n##### %s [%d/%d] %s (%s)\n' "$(date '+%F %T')" "$SEC_N" "$SEC_TOTAL" "$SEC_CUR" "$1" >> "$RS_LOG"
  _IND='  '
  local id; lic_for_flag "$1"
  for id in "${LIC_SEC[@]}"; do
    lic_ask "$id" && continue
    printf '  %s[-]%s %s\n' "$C_Y" "$C_0" "$(_t common.skipped_license_terms_not)"
    SEC_SKIP=1; return 1
  done
  act_note "$1"
  return 0
}
present() {
  local x
  for x in "$@"; do
    if [[ $x == /* ]] && [[ -e $x ]] || [[ $x != /* ]] && command -v "$x" >/dev/null 2>&1; then
      printf '  %s[=]%s %s %s\n' "$C_G" "$C_0" "$(_t common.already_installed)" "$x"; SEC_PRESENT=1; return 0
    fi
  done
  return 1
}
_RUN_PID=''
_run_kill() {
  [[ -n $_RUN_PID ]] || return 0
  kill -TERM -- "-$_RUN_PID" 2>/dev/null || kill -TERM "$_RUN_PID" 2>/dev/null
  sleep 2; kill -KILL -- "-$_RUN_PID" 2>/dev/null || true
}
_run_int() {
  _run_kill
  printf '\n%s%s%s %s %s\n' "$C_Y" "$(_t common.interrupted)" "$C_0" "$(_t common.full_log)" "$RS_LOG" >&2
  _ev err "$(_t common.interrupted_2)"
  exit 130
}
run() {
  _log_init
  local t0 rc d e=$- out now last ll sz lsz=0 lt reason=''
  local beat=${RUN_BEAT:-60} tmo=${RUN_TIMEOUT:-0} stall=${RUN_STALL:-0}
  local shown=${RUN_SHOW:-$(mask_cmd "$@")}
  out=$(mktemp "${TMPDIR:-/tmp}/rs-run.XXXXXX")
  printf '%s%s$%s %s\n' "$_IND" "$C_D" "$C_0" "$shown"
  printf '\n===== %s $ %s\n' "$(date '+%F %T')" "$shown" >> "$RS_LOG"
  _ev cmd "$shown"
  t0=$(date +%s); lt=$t0; last=$t0
  set +e
  local old_int old_term; old_int=$(trap -p INT); old_term=$(trap -p TERM)
  trap _run_int INT TERM
  if command -v setsid >/dev/null 2>&1 && [[ $(type -t "$1") == file ]]; then
    setsid "$@" < "${RUN_INPUT:-/dev/null}" > "$out" 2>&1 &
  else
    "$@" < "${RUN_INPUT:-/dev/null}" > "$out" 2>&1 &
  fi
  _RUN_PID=$!
  while kill -0 "$_RUN_PID" 2>/dev/null; do
    sleep 0.2; now=$(date +%s)
    sz=$(stat -c %s "$out" 2>/dev/null || echo 0)
    (( sz != lsz )) && { lsz=$sz; lt=$now; }
    if (( beat > 0 && now - last >= beat )); then
      last=$now
      ll=$(tr '\r' '\n' < "$out" | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c1-100)
      printf '%s  %s%s %s %s / %s: %s%s\n' "$_IND" "$C_D" "$SYM_ELL" "$(_t common.running)" "$(_dur $(( now - t0 )))" "$(_t common.last_line)" "$ll" "$C_0"
      _ev msg "$(_t common.running) $(_dur $(( now - t0 ))): $ll"
    fi
    if (( tmo > 0 && now - t0 >= tmo )); then reason="$(_t common.timed_out_after) $(_dur "$tmo")"
    elif (( stall > 0 && now - lt >= stall )); then reason="$(_t common.no_output) $(_dur "$stall")"; fi
    [[ -n $reason ]] && { _run_kill; break; }
  done
  wait "$_RUN_PID" 2>/dev/null; rc=$?
  _RUN_PID=''
  trap - INT TERM; eval "$old_int"; eval "$old_term"
  if [[ -n $reason ]]; then
    rc=124
    printf '[runner-setup] %s: %s; %s\n' "$(_t common.stopped)" "$reason" \
      "$(_t common.program_probably_waiting_input)" >> "$out"
  fi
  sed -e 's/\r$//' -e 's/.*\r//' "$out" >> "$RS_LOG"
  [[ $e == *e* ]] && set -e
  _ev res "$rc" $(( $(date +%s) - t0 ))
  d=$(_dur $(( $(date +%s) - t0 )))
  if (( rc == 0 )); then
    printf '%s  %s[OK]%s %s\n' "$_IND" "$C_G" "$C_0" "$d"; SEC_OK=1
  else
    printf '%s  %s[!!]%s %s %s / %s\n' "$_IND" "$C_R" "$C_0" "$(_t common.failed_code)" "$rc" "$d"
    sed -e 's/\r$//' -e 's/.*\r//' "$out" | grep -vE '^\s*$' | tail -n 8 | sed "s/^/$_IND     | /"
    printf '%s     %s%s %s%s\n' "$_IND" "$C_D" "$(_t common.full_log)" "$RS_LOG" "$C_0"
    SEC_FAIL=1
  fi
  rm -f "$out"
  return $rc
}
run_sh() { RUN_SHOW=$(sed -E 's#(://[^:/ ]+):[^@ ]*@#\1:***@#g; s#((token|password|secret)[=: ]+)[^ ]+#\1***#Ig' <<<"$1") run bash -o pipefail -c "$1"; }
summary() {
  _sec_close
  (( ${#SUM_ROWS[@]} )) || return 0
  local r n t st d lbl ok=0 pr=0 fl=0 wr=0 c
  printf '\n%s%s%s\n' "$C_H" "$(_t common.summary)" "$C_0"
  for r in "${SUM_ROWS[@]}"; do
    IFS='|' read -r n t st d <<<"$r"
    case $st in
      ok)      lbl=$(_t common.installed);      c=$C_G; ok=$((ok+1)) ;;
      done)    lbl=$(_t common.done);              c=$C_G; ok=$((ok+1)) ;;
      present) lbl=$(_t common.already_present);   c=$C_D; pr=$((pr+1)) ;;
      warn)    lbl=$(_t common.with_warnings); c=$C_Y; wr=$((wr+1)) ;;
      fail)    lbl=$(_t common.failed);               c=$C_R; fl=$((fl+1)) ;;
      skipped) lbl=$(_t common.skipped);            c=$C_Y ;;
    esac
    printf '  %3s  %s %s%s%s %s\n' "$n" "$(_pad "$t" 44)" "$c" "$(_pad "$lbl" 18)" "$C_0" "$(_dur "$d")"
  done
  printf '  %s: %d / %s: %d / %s: %d / %s: %d / %s: %d\n' \
    "$(_t common.installed)" "$ok" "$(_t common.present)" "$pr" "$(_t common.warnings)" "$wr" \
    "$(_t common.failed_2)" "$fl" "$(_t common.skipped)" $(( SEC_TOTAL - ok - pr - wr - fl ))
  lic_summary
  printf '  %s%s %s%s\n' "$C_D" "$(_t common.full_log)" "$RS_LOG" "$C_0"
  SUM_ROWS=()
}

require_root() { [[ $EUID -eq 0 ]] || die "$(_t common.need_root "$0")"; }

detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  ARCH_GH=x64;   ARCH_GO=amd64 ;;
    aarch64|arm64) ARCH_GH=arm64; ARCH_GO=arm64 ;;
    armv7l|armv6l) ARCH_GH=arm;   ARCH_GO=arm   ;;
    *) die "$(_t common.arch_unsupported "$(uname -m)")" ;;
  esac
}

source "$(dirname "${BASH_SOURCE[0]}")/labels.sh"

APT_UPDATED=0
pkg_install() {
  pkg_watch "$@"
  if (( ${OFFLINE:-0} || ${KEEP_PKGS:-0} )); then
    local rc=0; store_pkgs "$@" || rc=$?
    if (( rc != 2 )); then return $rc; fi
    (( ${OFFLINE:-0} )) && die "$(_t env.offline_system_pkgs "$*")"
  fi
  if   command -v apt-get >/dev/null; then
    if [[ $APT_UPDATED -eq 0 ]]; then run apt-get update -y && APT_UPDATED=1; fi
    run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
  elif command -v dnf     >/dev/null; then run dnf install -y "$@"
  elif command -v yum     >/dev/null; then run yum install -y "$@"
  elif command -v zypper  >/dev/null; then
    if lic_ask zypper; then run zypper --non-interactive install --auto-agree-with-licenses "$@"; else run zypper --non-interactive install "$@"; fi
  elif command -v pacman  >/dev/null; then run pacman -Sy --needed --noconfirm "$@"
  elif command -v apk     >/dev/null; then run apk add --no-cache "$@"
  else die "$(_t common.no_pkg_manager)"; fi
}

ensure_cmds() {
  local missing=() c
  for c in "$@"; do command -v "$c" >/dev/null || missing+=("$c"); done
  [[ ${#missing[@]} -eq 0 ]] || { log "$(_t common.installing_pkgs "${missing[*]}")"; pkg_install "${missing[@]}"; }
}

is_wsl() { [[ -n ${WSL_DISTRO_NAME:-} ]] || grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; }
has_systemd() { [[ -d /run/systemd/system ]]; }
enable_wsl_systemd() {
  local f=${WSL_CONF:-/etc/wsl.conf}
  grep -qE '^\s*systemd\s*=\s*true' "$f" 2>/dev/null && return 0
  if grep -q '^\[boot\]' "$f" 2>/dev/null; then sed -i '/^\[boot\]/a systemd=true' "$f"
  else printf '\n[boot]\nsystemd=true\n' >> "$f"; fi
  log "$(_t common.systemd_enabled_in "$f")"
}
check_platform() {
  is_wsl || return 0
  log "$(_t common.wsl_detected "${WSL_DISTRO_NAME:-?}")"
  if [[ $1 == native ]] && ! has_systemd; then
    warn "$(_t common.wsl_native_needs_systemd)"
    enable_wsl_systemd
    warn "$(_t common.wsl_shutdown_hint)"
    exit 4
  fi
  has_systemd || warn "$(_t common.wsl_no_systemd_service)"
  return 0
}

ensure_user() {
  local u=$1 home=$2
  id "$u" >/dev/null 2>&1 && return 0
  log "$(_t common.creating_user "$u")"
  useradd --system --create-home --home-dir "$home" --shell /bin/bash "$u"
}

grant_docker() {
  local u=$1 why=${2:-}
  [[ $u == root ]] && return 0
  getent group docker >/dev/null || return 0
  id -nG "$u" 2>/dev/null | tr ' ' '\n' | grep -qx docker && { warn "$(_t common.user_already_docker_group "$u")"; return 0; }
  usermod -aG docker "$u" || return 0
  warn "$(_t common.user_added_docker_group "$u" "${why:+ ($why)}")"
  warn "$(_t common.docker_group_root_warn "$u")"
}

check_user_rights() {
  local u=$1 g bad=()
  if [[ $u == root || $(id -u "$u" 2>/dev/null) == 0 ]]; then
    warn "$(_t common.runner_runs_as_root)"
    return 0
  fi
  for g in $(id -nG "$u" 2>/dev/null); do case $g in sudo|wheel|admin|docker) bad+=("$g") ;; esac; done
  if ((${#bad[@]})); then
    warn "$(_t common.user_groups_jobs_can "$u" "${bad[*]}")"
  elif [[ -n ${SUDO_USER:-} && $u == "$SUDO_USER" ]]; then
    warn "$(_t common.runner_runs_as_current "$u")"
  else
    log "$(_t common.runner_user_no_sudo "$u")"
  fi
}

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.\n-' '-' | sed 's/-*$//'; }

user_home() { getent passwd "$1" | cut -d: -f6 || true; }

NAME_CHARS='a-z0-9-'
NAME_RE="^[$NAME_CHARS]+\$"
valid_name() { [[ $1 =~ $NAME_RE ]]; }
clean_name() { local s=${1,,} out="" c i; for ((i=0; i<${#s}; i++)); do c=${s:i:1}; [[ $c =~ ^[$NAME_CHARS]$ ]] && out+=$c; done; printf '%s' "$out"; }
validate_name() {
  valid_name "$1" && return 0
  warn "$(_t common.bad_runner_name "$1")"
  return 1
}

resolve_runner_dir() {
  local platform=$1 home; home=$(user_home "$RUNNER_USER")
  [[ -n $home ]] || home=/home/$RUNNER_USER
  RUNNER_SLOT=''
  if [[ -n ${OPT_DIR:-} ]]; then
    BASE_DIR=${OPT_DIR/#\~/$home}; RUNNER_ID=$(sanitize "$BASE_DIR")
  elif [[ ${FOLDER_GIVEN:-0} -eq 1 ]]; then
    OPT_FOLDER=${OPT_FOLDER,,}
    validate_name "$OPT_FOLDER" || exit 2
    RUNNER_ID=$OPT_FOLDER; BASE_DIR=$home/git-runner/$OPT_FOLDER/$platform
  elif [[ ${CMD:-} == remove ]]; then
    BASE_DIR=''
    [[ -n ${OPT_NUM:-} ]] && BASE_DIR=$(runner_by_num "$home" "$OPT_NUM")
    [[ -n $BASE_DIR ]] || BASE_DIR=$(runner_find "$home") || BASE_DIR=''
    if [[ -z $BASE_DIR && -n ${REPO:-} && -n ${RP_NAME:-} ]] && [[ -f $home/git-runner/$RP_NAME/$platform/.runner-setup || -f $home/git-runner/$RP_NAME/$platform/docker/.runner-setup ]]; then
      BASE_DIR=$home/git-runner/$RP_NAME/$platform
    fi
    [[ -n $BASE_DIR ]] || BASE_DIR=$home/runner
    RUNNER_ID=default; slot_of "$BASE_DIR" "$home" && RUNNER_ID=${RUNNER_SLOT//[.\/]/-}
  else
    BASE_DIR=$SLOT_PATH; slot_of "$BASE_DIR" "$home"; RUNNER_ID=${RUNNER_SLOT//[.\/]/-}
  fi
  if [[ ${CMD:-} == remove ]]; then
    [[ -f $BASE_DIR/docker/.runner-setup ]] && RUNNER_DIR=$BASE_DIR/docker || RUNNER_DIR=$BASE_DIR
  elif [[ ${MODE:-native} == docker ]]; then
    RUNNER_DIR=$BASE_DIR/docker
  else
    RUNNER_DIR=$BASE_DIR
  fi
}
slot_group() {
  case ${RUNNER_KIND:-runner} in
    org)  printf 'orgs.%s' "$(rs_part "$RUNNER_ARG1")" ;;
    repo) printf 'repos.%s' "$(rs_part "$RUNNER_ARG1")" ;;
    *)    printf 'runners' ;;
  esac
}
slot_of() {
  local b=$1 home=$2 r
  r=${b#"$home/git-runner/"}
  if [[ $r =~ ^((repos|orgs)(\.[^/]+)?|runners)/([1-9][0-9]*)$ ]]; then RUNNER_SLOT=$r; return 0; fi
  RUNNER_SLOT=''; return 1
}
slot_dir_busy() { [[ -e $1 && ! ( -d $1 && -z $(ls -A -- "$1" 2>/dev/null) ) ]]; }
slot_claim() {
  local root=$1 n=$2 d=$1/$2
  mkdir -p -- "$root" || return 1
  chown "$RUNNER_USER": "$(dirname "$root")" "$root" 2>/dev/null || true
  if mkdir -- "$d" 2>/dev/null || [[ -d $d && -z $(ls -A -- "$d" 2>/dev/null) ]]; then
    chown "$RUNNER_USER": "$d" 2>/dev/null || true
    SLOT_PATH=$d; return 0
  fi
  return 1
}
runner_num_taken() {
  local n=$1 d
  runner_used_load
  [[ $RUNNER_NUMS == *" $n "* ]] && return 0
  runner_tag_taken "$RUNNER_BASE-$n" && return 0
  grep -qxE "[a-z]+\.(repo|org|runner)\..*-$n" <<<"$RUNNER_USED" && return 0
  for d in "${RN_HOME:-/nonexistent}"/git-runner/*/"$n"; do slot_dir_busy "$d" && return 0; done
  return 1
}
runner_pick_num() {
  local n claim=$1 root
  root=${RN_HOME:-/nonexistent}/git-runner/$(slot_group)
  RUNNER_NUM=''; SLOT_PATH=''
  if [[ -n ${OPT_NUM:-} ]]; then
    runner_num_taken "$OPT_NUM" && die "$(_t common.runner_number_taken "$RUNNER_BASE-$OPT_NUM")"
    (( claim )) && { slot_claim "$root" "$OPT_NUM" || die "$(_t common.runner_number_taken "$RUNNER_BASE-$OPT_NUM")"; }
    RUNNER_NUM=$OPT_NUM; return 0
  fi
  for ((n = 1; n <= 999; n++)); do
    runner_num_taken "$n" && continue
    (( claim )) && { slot_claim "$root" "$n" || continue; }
    RUNNER_NUM=$n; return 0
  done
  return 1
}
runner_by_num() {
  local home=$1 n=$2 b hits=()
  for b in "$home"/git-runner/*/"$n"; do
    [[ -f $b/.runner-setup || -f $b/docker/.runner-setup ]] && hits+=("$b")
  done
  (( ${#hits[@]} == 1 )) || return 1
  printf '%s' "${hits[0]}"
}
runner_find() {
  local home=$1 m t want=${RUNNER_BASE:-} hits=() b
  [[ -n $want ]] || return 1
  [[ -n ${OPT_NUM:-} ]] && want=$want-$OPT_NUM
  while IFS= read -r m; do
    t=$(sed -n 's/^RUNNER=//p' "$m" | head -n1)
    if [[ -n ${OPT_NUM:-} && $t == "$want" ]] || [[ -z ${OPT_NUM:-} && $t == "$want"-* && ${t##*-} =~ ^[0-9]+$ ]]; then
      b=$(dirname "$m"); [[ ${b##*/} == docker ]] && b=$(dirname "$b")
      [[ " ${hits[*]} " == *" $b "* ]] || hits+=("$b")
    fi
  done < <(runner_markers "$home")
  (( ${#hits[@]} == 1 )) || return 1
  printf '%s' "${hits[0]}"
}
mk_get() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n1; }
runners_map() {
  local home=$1 root=$1/git-runner b m slot rows=0 seen=' ' tmp
  [[ -d $root ]] || return 0
  tmp=$(mktemp "$root/.runners.XXXXXX") || return 0
  printf '#slot\tplatform\tkind\tserver\targ1\targ2\tnumber\trunner\tmode\tuser\tdir\n' > "$tmp"
  for b in "$root"/repos/* "$root"/orgs/* "$root"/*/*; do
    [[ -d $b && $seen != *" $b "* ]] || continue
    m=$b/.runner-setup; [[ -f $m ]] || m=$b/docker/.runner-setup; [[ -f $m ]] || continue
    seen+="$b "; slot=-; slot_of "$b" "$home" && slot=$RUNNER_SLOT
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$slot" "$(mk_get "$m" PLATFORM)" "$(mk_get "$m" KIND)" "$(mk_get "$m" SERVER)" \
      "$(mk_get "$m" ARG1)" "$(mk_get "$m" ARG2)" "$(mk_get "$m" NUMBER)" "$(mk_get "$m" RUNNER)" "$(mk_get "$m" MODE)" "$(mk_get "$m" USER)" "$b" >> "$tmp"
    rows=$((rows + 1))
  done
  if (( rows )); then chmod 644 "$tmp"; mv -f -- "$tmp" "$root/runners.tsv"; chown --reference="$root" "$root/runners.tsv" 2>/dev/null || true
  else rm -f -- "$tmp" "$root/runners.tsv"; fi
}

prepare_dir() { sudo -u "$RUNNER_USER" -H mkdir -p "$RUNNER_DIR"; }

docker_ready() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }
image_id() { docker image inspect --format '{{.Id}}' "$1" 2>/dev/null; }
dockerfile_bases() {
  awk 'toupper($1)=="FROM" { img=""; for (i = 2; i <= NF; i++) if ($i !~ /^--/) { img=$i; break }
         for (j = i + 1; j < NF; j++) if (toupper($j)=="AS") alias[$(j+1)]=1
         if (img != "" && img != "scratch" && img !~ /\$/ && !(img in alias) && !(img in seen)) { seen[img]=1; print img } }' "$1"
}
RS_PULL_TIMEOUT=${RS_PULL_TIMEOUT:-15}
RS_PULL_FIRST_TIMEOUT=${RS_PULL_FIRST_TIMEOUT:-900}
image_pull() {
  local img=$1 sf=$SEC_FAIL rc tmo
  IMG_OLD=$(image_id "$img")
  if [[ -n $IMG_OLD ]]; then tmo=$RS_PULL_TIMEOUT; else tmo=$RS_PULL_FIRST_TIMEOUT; fi
  if (( ${IMAGE_QUIET:-0} )); then timeout "$tmo" docker pull --quiet "$img" >> "${RS_LOG:-/dev/null}" 2>&1; rc=$?
  else RUN_TIMEOUT=$tmo run docker pull --quiet "$img"; rc=$?; (( rc )) && SEC_FAIL=$sf; fi
  IMG_NEW=$(image_id "$img")
  if (( rc == 0 )); then
    if [[ -z $IMG_OLD ]]; then IMG_STATE=downloaded; elif [[ $IMG_OLD == "$IMG_NEW" ]]; then IMG_STATE=current; else IMG_STATE=updated; fi
  elif [[ -n $IMG_OLD ]]; then if (( rc == 124 )); then IMG_STATE=slow; else IMG_STATE=stale; fi
  else IMG_STATE=missing; fi
}
image_msg() {
  case $IMG_STATE in
    downloaded) _t common.image_downloaded "$1" "${IMG_NEW:7:12}" ;;
    current)    _t common.image_current "$1" "${IMG_NEW:7:12}" ;;
    updated)    _t common.image_updated "$1" "${IMG_OLD:7:12}" "${IMG_NEW:7:12}" ;;
    stale)      _t common.image_pull_failed_local "$1" "${IMG_OLD:7:12}" ;;
    slow)       _t common.image_pull_slow_local "$1" "$RS_PULL_TIMEOUT" "${IMG_OLD:7:12}" ;;
    *)          _t common.image_pull_failed_missing "$1" ;;
  esac
}
image_refresh() {
  log "$(_t common.image_checking "$1")"
  image_pull "$1"
  case $IMG_STATE in
    stale|slow) warn "$(image_msg "$1")" ;;
    missing) (( ${IMAGE_SOFT:-0} )) || die "$(image_msg "$1")"; warn "$(image_msg "$1")"; return 1 ;;
    *) log "$(image_msg "$1")" ;;
  esac
}
images_refresh() { local i rc=0; for i in "$@"; do image_refresh "$i" || rc=1; done; return $rc; }
GH_IMAGE=gh-runner:latest
GL_IMAGE=gl-runner:latest
GITEA_IMAGE=gitea-runner:latest
linux_image_tag() { case $1 in github) echo "$GH_IMAGE" ;; gitlab) echo "$GL_IMAGE" ;; gitea) echo "$GITEA_IMAGE" ;; *) return 2 ;; esac; }
linux_images() {
  local f d fs=("$@") root; (( $# )) || fs=(github gitlab gitea)
  root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  for f in "${fs[@]}"; do
    d=$root/docker/linux/$f/Dockerfile
    [[ $f =~ ^(github|gitlab|gitea)$ && -f $d ]] || return 2
    dockerfile_bases "$d"
  done
}

ensure_docker() {
  if ! command -v docker >/dev/null; then
    log "$(_t common.docker_missing_installing)"
    "$(dirname "${BASH_SOURCE[0]}")/prepare-env.sh" --docker || warn "$(_t common.docker_install_failed)"
    command -v docker >/dev/null || die "$(_t common.docker_not_installed_linux)"
  fi
  if ! docker info >/dev/null 2>&1; then
    if is_wsl && ! has_systemd; then service docker start || warn "$(_t common.dockerd_start_failed)"
    else systemctl start docker 2>/dev/null || true; fi
    docker info >/dev/null 2>&1 || die "$(_t common.docker_daemon_down)"
  fi
}

write_marker() {
  local plat; plat=$(basename "$0" -runner.sh)
  printf 'MODE=%s\nCONTAINER=%s\nEPHEMERAL=%s\nPLATFORM=%s\nUSER=%s\nRUNNER=%s\nNUMBER=%s\nKIND=%s\nSERVER=%s\nARG1=%s\nARG2=%s\nSLOT=%s\n' "$1" "${2:-}" "${3:-}" "$plat" "$RUNNER_USER" "${RUNNER_TAG:-}" "${RUNNER_NUM:-}" \
    "${RUNNER_KIND:-}" "${RUNNER_SERVER:-}" "${RUNNER_ARG1:-}" "${RUNNER_ARG2:-}" "${RUNNER_SLOT:-}" > "$RUNNER_DIR/.runner-setup"
  chown "$RUNNER_USER": "$RUNNER_DIR/.runner-setup"
  registry_add "$plat" "$RUNNER_USER" "$BASE_DIR"
  runners_map "$(user_home "$RUNNER_USER")"
}
marker_get()   { sed -n "s/^$1=//p" "$RUNNER_DIR/.runner-setup" 2>/dev/null | head -n1; }

write_envfile() { local f=$1; shift; ( umask 077; : > "$f"; for kv in "$@"; do printf '%s\n' "$kv" >> "$f"; done ); chown "$RUNNER_USER": "$f"; }

sha256_check() {
  local got; got=$(sha256sum "$1" | cut -d' ' -f1)
  [[ -n ${2:-} && ${got,,} == "${2,,}" ]] || die "$(_t common.checksum_mismatch "$1" "${2:-$(_t common.empty)}" "$got")"
}
toolcache_env() {
  local t k h uenv; h=$(user_home "${RUNNER_USER:-}"); uenv=${h:+$h/.config/runner-setup/environment}
  t=$(sed -n 's/^AGENT_TOOLSDIRECTORY=//p' ${uenv:+"$uenv"} /etc/environment 2>/dev/null | head -n1)
  if [[ -n $uenv && -f $uenv ]]; then
    while IFS='=' read -r k _; do [[ $k =~ ^[A-Z_][A-Z0-9_]*$ ]] && ! grep -q "^$k=" "$1" 2>/dev/null && grep -m1 "^$k=" "$uenv" >> "$1"; done < "$uenv"
    local p; p=$(dirname "$1")/.path
    if [[ -d $h/.local/bin && -f $p ]] && ! grep -q "$h/.local/bin" "$p"; then sed -i "1s|^|$h/.local/bin:|" "$p"; fi
    log "$(_t common.user_tool_variables): $uenv"
  fi
  [[ -n $t && -d $t ]] || return 0
  for k in AGENT_TOOLSDIRECTORY RUNNER_TOOL_CACHE; do grep -q "^$k=" "$1" 2>/dev/null || echo "$k=$t" >> "$1"; done
  log "$(_t common.tool_cache_jobs): $t"
}
sums_lookup() { curl -fsSL "$1" | awk -v n="$2" '$2==n || $2=="*" n {print $1; exit}'; }

check_exists() {
  if [[ -f $BASE_DIR/.runner-setup || -f $BASE_DIR/docker/.runner-setup ]]; then
    warn "$(_t common.runner_exists "$BASE_DIR")"
    warn "$(_t common.runner_exists_hint "$0" "${OPT_FOLDER:+--folder $OPT_FOLDER }" "${OPT_DIR:+--dir $OPT_DIR }" "$RUNNER_USER")"
    exit 3
  fi
}

source "$(dirname "${BASH_SOURCE[0]}")/forge.sh"

apply_repo() {
  [[ -n ${REPO:-} ]] || return 0
  repo_parse "$REPO" "${PLAT_HINT:-$1}" || die "--repo: $RP_ERR"
  [[ $RP_PLAT == "$1" ]] || die "$(_t common.link_points_but_this "$RP_PLAT" "$1")"
  case $1 in github) URL=${URL:-$RP_URL} ;; *) [[ ${URL_GIVEN:-0} -eq 1 ]] || URL=$RP_SERVER ;; esac
  [[ ${NAME_GIVEN:-0} -eq 1 ]] || NAME=$RP_NAME
}
reg_target() {
  if [[ -n ${REPO:-} ]]; then T_SERVER=$RP_SERVER; T_PATH=$RP_PATH
  elif [[ $1 == github ]]; then url_split "$URL"; T_SERVER=$US_SERVER; T_PATH=$US_PATH
  else T_SERVER=${URL%/}; T_PATH=''; fi
}
ensure_token() {
  [[ -n $TOKEN ]] && return 0
  reg_target "$1"
  [[ -n $T_PATH ]] || die "$(_t common.need_token_or_runner)"
  case $(forge_auth_kind "$1" "$T_SERVER") in
    api) log "$(_t common.getting_self_hosted_runner) ($T_PATH)" ;;
    gh)  log "$(_t common.getting_self_hosted_runner_2) ($T_PATH)" ;;
    *)   die "$(_t common.need_token_runner_token)" ;;
  esac
  TOKEN=$(forge_reg_token "$1" "$T_SERVER" "$T_PATH" "$NAME") || die "$(_t common.no_self_hosted_runner)"
}

EPH_LIB=/usr/local/lib/runner-setup EPH_ETC=/etc/runner-setup
eph_require() {
  has_systemd && return 0
  if is_wsl; then check_platform native; fi
  die "$(_t common.ephemeral_runner_needs_systemd)"
}
eph_install() {
  local unit=$1 user=$2 wd=$3 pre=$4 body=$5 kv run; shift 5
  install -d -m 0755 "$EPH_LIB"; install -m 0644 "$(dirname "${BASH_SOURCE[0]}")/forge.sh" "$(dirname "${BASH_SOURCE[0]}")/lang.sh" "$EPH_LIB/"
  install -d -m 0755 "$EPH_LIB/lang"; install -m 0644 "$RS_LANG_DIR"/*.lang "$EPH_LIB/lang/"
  install -d -m 0700 "$EPH_ETC"
  ( umask 077; : > "$EPH_ETC/$unit.env"; for kv in "$@" "MENU_LANG=${MENU_LANG:-ru}"; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}" >> "$EPH_ETC/$unit.env"; done )
  { printf '#!/usr/bin/env bash\nset -euo pipefail\nsource %s/forge.sh\nset -a; source %s/%s.env; set +a\n' "$EPH_LIB" "$EPH_ETC" "$unit"
    printf '%s\n' "$pre"; } > "$EPH_ETC/$unit.pre"
  chmod 0700 "$EPH_ETC/$unit.pre"
  if [[ -n $user ]]; then run=$wd/.ephemeral-run.sh; else run=$EPH_ETC/$unit.run; fi
  printf '#!/usr/bin/env bash\nset -euo pipefail\n%s\n' "$body" > "$run"
  chmod 0755 "$run"
  cat > "/etc/systemd/system/$unit.service" <<UNITEOF
[Unit]
Description=Ephemeral runner $unit ($wd)
After=network-online.target docker.service
Wants=network-online.target

[Service]
${user:+User=$user}
WorkingDirectory=$wd
ExecStartPre=+$EPH_ETC/$unit.pre
ExecStart=$run
Restart=always
RestartSec=5
TimeoutStopSec=90

[Install]
WantedBy=multi-user.target
UNITEOF
  systemctl daemon-reload
  run systemctl enable --now "$unit"
}
eph_remove() {
  systemctl disable --now "$1" 2>/dev/null || true
  rm -f "/etc/systemd/system/$1.service" "$EPH_ETC/$1.pre" "$EPH_ETC/$1.run" "$EPH_ETC/$1.env"
  systemctl daemon-reload 2>/dev/null || true
}
eph_load_env() { [[ -f $EPH_ETC/$1.env ]] && { set -a; source "$EPH_ETC/$1.env"; set +a; }; return 0; }

runner_init() {
  local forge=$1; RUNNER_USER=$2; shift 2
  CMD=${1:-}; shift || true
  URL=""; URL_GIVEN=0; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); NAME_GIVEN=0; LABELS=""
  OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; MODE=native; SOCK=0; REPO=""; OPT_NUM=""
  while [[ $# -gt 0 ]]; do
    OPT_N=0; declare -F runner_opt >/dev/null && runner_opt "$@"
    if (( OPT_N )); then shift "$OPT_N"; continue; fi
    case $1 in
      --url) URL=$2; URL_GIVEN=1; shift 2 ;; --token) die "$(_t runner.token_arg_removed)" ;; --repo) REPO=$2; shift 2 ;;
      --name) NAME=$2; NAME_GIVEN=1; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
      --number) OPT_NUM=${2:?$(_t common.no_value --number)}; shift 2 ;;
      --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?$(_t common.no_value --folder)}; FOLDER_GIVEN=1; shift 2 ;;
      --password-file) OPT_PASSWORD_FILE=${2:?$(_t common.no_value --password-file)}; shift 2 ;;
      --mode) MODE=$2; shift 2 ;; --docker-socket) SOCK=1; shift ;;
      --purge) PURGE=1; shift ;; --local) LOCAL=1; shift ;; --no-space-check) NO_SPACE_CHECK=1; shift ;;
      *) die "$(_t common.unknown_arg "$1")" ;;
    esac
  done
  [[ $MODE == native || $MODE == docker ]] || die "$(_t common.bad_mode)"
  [[ $CMD == install && $RUNNER_USER == root ]] && die "$(_t runner.user_root_forbidden)"
  [[ -z $OPT_NUM || $OPT_NUM =~ ^[1-9][0-9]{0,2}$ ]] || die "$(_t common.bad_number)"
  apply_repo "$forge"
  runner_base "$forge" "${GROUP:-}"
  if [[ $CMD == install ]]; then
    RN_HOME=$(user_home "$RUNNER_USER"); [[ -n $RN_HOME ]] || RN_HOME=/home/$RUNNER_USER
    runner_pick_num "$([[ -z $OPT_DIR && $FOLDER_GIVEN -eq 0 ]] && echo 1 || echo 0)" || die "$(_t common.runner_numbers_exhausted "$RUNNER_BASE")"
    [[ -n ${REPO:-} && ${NAME_GIVEN:-0} -eq 0 ]] && NAME="$(host_runner_name)-$RUNNER_NUM"
  fi
  resolve_runner_dir "$forge"
  runner_names "$forge"
}

rs_part() { local s=${1,,}; s=${s//\//.}; printf '%s' "$s" | tr -c 'a-z0-9_.\n-' '-' | sed 's/^[.-]*//; s/[.-]*$//'; }
machine_id() {
  local f v
  for f in /etc/machine-id /var/lib/dbus/machine-id /sys/class/dmi/id/product_uuid; do
    v=$(tr -cd '0-9a-fA-F' < "$f" 2>/dev/null) || continue
    v=${v,,}; [[ ${#v} -ge 8 && $v != 00000000* ]] && { printf '%s' "${v:0:8}"; return 0; }
  done
  return 1
}
host_runner_name() { local id; id=$(machine_id) || id=''; printf '%s%s' "$(clean_name "$(hostname)")" "${id:+-$id}"; }
runner_base() {
  local forge=$1 group=${2:-} kind=${RP_KIND:-repo} path=${RP_PATH:-} r
  if [[ -z ${REPO:-} ]]; then
    path=""; kind=repo
    if [[ $forge == github && -n ${URL:-} ]]; then
      r=$( repo_parse "$URL" github >/dev/null 2>&1 && printf '%s %s' "$RP_KIND" "$RP_PATH" ) || r=""
      [[ -n $r ]] && { kind=${r%% *}; path=${r#* }; }
    fi
  fi
  RUNNER_SERVER=${RP_SERVER:-}
  [[ -z ${REPO:-} ]] && RUNNER_SERVER=$(printf '%s' "${URL:-}" | sed -E 's#^([a-zA-Z]+://[^/]+).*#\1#')
  if [[ -z $path ]]; then RUNNER_BASE="$forge.runner.$(rs_part "${NAME:-$(hostname)}")"; RUNNER_KIND=runner; RUNNER_ARG1=${NAME:-}; RUNNER_ARG2=''
  elif [[ $kind == org ]]; then RUNNER_BASE="$forge.org.$(rs_part "$path").$(rs_part "${group:-default}")"; RUNNER_KIND=org; RUNNER_ARG1=$path; RUNNER_ARG2=${group:-default}
  else RUNNER_BASE="$forge.repo.$(rs_part "${path%/*}").$(rs_part "${path##*/}")"; RUNNER_KIND=repo; RUNNER_ARG1=${path%/*}; RUNNER_ARG2=${path##*/}; fi
  RUNNER_BASE=${RUNNER_BASE:0:60}; RUNNER_BASE=${RUNNER_BASE%[.-]}
}
runner_markers() {
  local u home b
  {
    registry_dirs | cut -f2
    for home in "$@"; do for b in "$home/runner" "$home"/git-runner/*/*; do printf '%s\n' "$b"; done; done
    while IFS=: read -r u _ _ _ _ home _; do
      [[ -n $home && -d $home ]] || continue
      for b in "$home/runner" "$home"/git-runner/*/*; do printf '%s\n' "$b"; done
    done < <(getent passwd 2>/dev/null)
  } | sort -u | while IFS= read -r b; do
    for m in "$b/.runner-setup" "$b/docker/.runner-setup"; do [[ -f $m ]] && printf '%s\n' "$m"; done
  done
}
RUNNER_USED=""
RUNNER_NUMS=" "
runner_used_load() {
  [[ -n $RUNNER_USED ]] && return 0
  local m
  RUNNER_USED=$'\n'
  RUNNER_NUMS=' '
  while IFS= read -r m; do
    RUNNER_USED+="$(sed -n 's/^RUNNER=//p' "$m" | head -n1)"$'\n'
    RUNNER_NUMS+="$(sed -n 's/^NUMBER=//p' "$m" | head -n1) "
  done < <(runner_markers ${RN_HOME:+"$RN_HOME"})
  command -v docker >/dev/null 2>&1 && RUNNER_USED+="$(docker ps -a --format '{{.Names}}' 2>/dev/null)"$'\n'
  RUNNER_USED+="$(ls /etc/systemd/system 2>/dev/null | sed -n 's/\.service$//p')"$'\n'
  return 0
}
runner_tag_taken() { runner_used_load; [[ $RUNNER_USED == *$'\n'"$1"$'\n'* ]]; }
runner_free_num() { runner_pick_num 0; }
runner_nums_used() {
  local n out=""; for ((n = 1; n <= 999; n++)); do runner_tag_taken "$RUNNER_BASE-$n" && out+="${out:+, }$n"; done
  printf '%s' "$out"
}
runner_names() {
  local forge=$1
  if [[ $CMD == install ]]; then RUNNER_TAG="$RUNNER_BASE-$RUNNER_NUM"
  else RUNNER_TAG=$(marker_get RUNNER); RUNNER_NUM=$(marker_get NUMBER); fi
  CONTAINER=${RUNNER_TAG:-$forge-runner-$(sanitize "$NAME")}
}

install_checks() { check_exists; check_platform "$MODE"; runner_space_check "$1"; }

sock_args() {
  local grp=0; [[ ${1:-} == --group-add ]] && { grp=1; shift; }
  SOCK_ARGS=()
  if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then
    SOCK_ARGS=(-v /var/run/docker.sock:/var/run/docker.sock)
    (( grp )) && SOCK_ARGS+=(--group-add "$(stat -c %g /var/run/docker.sock)")
    warn "$(_t common.docker_socket_root_warn)"
  elif [[ -n ${1:-} ]]; then warn "$1"; fi
  return 0
}

eph_token_pre() {
  local forge=$1; shift
  printf '%s\n' "cd $(printf '%q' "$RUNNER_DIR")" "rm -rf $(printf '%q ' "$@")" \
    "t=\$(forge_reg_token $forge \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")" \
    "( umask 077; printf '%s' \"\$t\" > .reg-token ); chown $(printf '%q' "$RUNNER_USER"): .reg-token"
}
eph_native() {
  local forge=$1 body=$2; shift 2
  log "$(_t common.ephemeral_runner_service_registers "$EPH_UNIT")"
  eph_install "$EPH_UNIT" "$RUNNER_USER" "$RUNNER_DIR" "$(eph_token_pre "$forge" "$@")" "$body" "${EPH_KV[@]}"
  write_marker native "" "$EPH_UNIT"; log "$(_t common.done_journal "$EPH_UNIT")"
}
eph_docker() {
  local forge=$1 img=$2 tkey=$3 envf=$RUNNER_DIR/.env pre; shift 3
  set -- "$@" "MENU_LANG=${MENU_LANG:-ru}"
  log "$(_t common.ephemeral_runner_service_starts "$EPH_UNIT")"
  pre="docker rm -f $(printf '%q' "$CONTAINER") >/dev/null 2>&1 || true
t=\$(forge_reg_token $forge \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s\\n' $(printf '%q ' "$@") \"$tkey=\$t\" > $(printf '%q' "$envf") )"
  eph_install "$EPH_UNIT" "" "$RUNNER_DIR" "$pre" \
    "exec docker run --rm --name $(printf '%q ' "$CONTAINER" --env-file "$envf" "${SOCK_ARGS[@]}" "$img")" "${EPH_KV[@]}"
  write_marker docker "$CONTAINER" "$EPH_UNIT"; log "$(_t common.done_journal "$EPH_UNIT")"
}
build_image() {
  local src=$1 tag=$2 root; shift 2
  root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  [[ -f $root/docker/$src/Dockerfile ]] || die "$(_t common.image_dir_missing "docker/$src")"
  rm -rf "$RUNNER_DIR/build"; mkdir -p "$RUNNER_DIR/build/lang"
  cp -R "$root/docker/$src/." "$RUNNER_DIR/build/"; cp "$RS_LANG_DIR"/*.lang "$RUNNER_DIR/build/lang/"
  chown -R "$RUNNER_USER": "$RUNNER_DIR/build" 2>/dev/null || true
  if [[ $src == linux/* ]]; then local bases; mapfile -t bases < <(dockerfile_bases "$root/docker/$src/Dockerfile"); images_refresh "${bases[@]}"; fi
  run docker build -t "$tag" "$@" "$RUNNER_DIR/build"
}
docker_runner() {
  local img=$1; shift
  set -- "$@" "MENU_LANG=${MENU_LANG:-ru}"
  sudo -u "$RUNNER_USER" bash -c 'umask 077; mkdir -p "$1"; chmod 700 "$1"' _ "$RUNNER_DIR/data"
  write_envfile "$RUNNER_DIR/.env" "$@"
  run docker run -d --name "$CONTAINER" --restart "${RS_RESTART:-unless-stopped}" --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data" "${SOCK_ARGS[@]}" "$img"
  write_marker docker "$CONTAINER"; log "$(_t common.done_docker_logs "$CONTAINER")"
}
docker_remove() {
  local c opts=(); c=$(marker_get CONTAINER)
  while [[ $# -gt 0 && $1 != -- ]]; do opts+=("$1"); shift; done; [[ ${1:-} == -- ]] && shift
  if docker_ready; then
    (( $# )) && { docker exec "${opts[@]}" "$c" "$@" || warn "$(_t common.unregister_failed)"; }
    docker rm -f "$c" || true
  else warn "$(_t common.docker_down_container_left "$c")"; fi
}
eph_teardown() {
  EU=$(marker_get EPHEMERAL); [[ -n $EU ]] || return 1
  eph_load_env "$EU"; eph_remove "$EU"
  local c; c=$(marker_get CONTAINER); [[ -n $c ]] && docker rm -f "$c" >/dev/null 2>&1 || true
  return 0
}

USER_PASSWORD=""
read_user_password() {
  if [[ -n ${OPT_PASSWORD_FILE:-} ]]; then
    [[ -f $OPT_PASSWORD_FILE ]] || die "$(_t common.password_file_missing "$OPT_PASSWORD_FILE")"
    local perm owner; perm=$(stat -c %a "$OPT_PASSWORD_FILE"); owner=$(stat -c %u "$OPT_PASSWORD_FILE")
    [[ $perm == 600 || $perm == 400 ]] || die "$(_t common.password_file_perm "$perm" "$OPT_PASSWORD_FILE")"
    [[ $owner -eq 0 ]] || die "$(_t common.password_file_owner)"
    IFS= read -r USER_PASSWORD < "$OPT_PASSWORD_FILE" || true
  elif [[ -n ${RUNNER_USER_PASSWORD:-} ]]; then
    USER_PASSWORD=$RUNNER_USER_PASSWORD
  fi
  unset RUNNER_USER_PASSWORD
}

check_password() {
  command -v python3 >/dev/null || { warn "$(_t common.no_python_password_check)"; return 2; }
  PW=$USER_PASSWORD python3 - "$1" <<'PYEOF'
import os, pty, sys, time, select
user = sys.argv[1]; pw = os.environ["PW"]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("sudo", ["sudo", "-n", "-u", "nobody", "su", user, "-c", "true"])
buf = b""; sent = False; end = time.time() + 20
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try: data = os.read(fd, 1024)
        except OSError: break
        if not data: break
        buf += data
        if not sent and b"assword" in buf:
            os.write(fd, (pw + "\n").encode()); sent = True
_, status = os.waitpid(pid, 0)
sys.exit(0 if os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0 else 1)
PYEOF
}

setup_runner_user() {
  local u=$1 existed=1
  id "$u" >/dev/null 2>&1 || existed=0
  ensure_user "$u" "/home/$u"
  read_user_password
  if [[ -n $USER_PASSWORD ]]; then
    if [[ $existed -eq 0 ]]; then
      printf '%s:%s\n' "$u" "$USER_PASSWORD" | chpasswd || die "$(_t common.password_set_failed_user "$u")"
      log "$(_t common.password_set_user "$u")"
    fi
  fi
  sudo -u "$u" -H true || die "$(_t common.sudo_u_failed "$u")"
  if [[ -n $USER_PASSWORD ]]; then
    if check_password "$u"; then log "$(_t common.password_login_ok "$u")"
    else die "$(_t common.password_wrong "$u")"; fi
  else
    log "$(_t common.password_not_set)"
  fi
  unset USER_PASSWORD
  check_user_rights "$u"
}

RS_STATE=${RS_STATE:-/var/lib/runner-setup}
RS_SIZES=${RS_SIZES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data/catalog/packages.tsv}
registry_root() {
  local home; home=$(user_home "$1")
  if [[ -n $home && $2 == "$home/git-runner/"* ]]; then printf '%s' "$home/git-runner"; else printf '%s' "$2"; fi
}
registry_add() {
  local r; r=$(registry_root "$2" "$3")
  mkdir -p "$RS_STATE"; touch "$RS_STATE/runners.tsv"
  grep -qxF "root"$'\t'"$2"$'\t'"$r" "$RS_STATE/runners.tsv" || printf 'root\t%s\t%s\n' "$2" "$r" >> "$RS_STATE/runners.tsv"
}
registry_del() {
  [[ -f $RS_STATE/runners.tsv ]] || return 0
  local u d keep=() line
  while IFS= read -r line; do
    IFS=$'\t' read -r _ u d <<< "$line"
    [[ $d == "$1" || ! -d $d ]] && continue
    keep+=("$line")
  done < "$RS_STATE/runners.tsv"
  if (( ${#keep[@]} )); then printf '%s\n' "${keep[@]}" > "$RS_STATE/runners.tsv.new"; else : > "$RS_STATE/runners.tsv.new"; fi
  mv "$RS_STATE/runners.tsv.new" "$RS_STATE/runners.tsv"
}
registry_dirs() {
  [[ -f $RS_STATE/runners.tsv ]] || return 0
  local u d b
  while IFS=$'\t' read -r _ u d; do
    [[ -n $d && -d $d ]] || continue
    for b in "$d" "$d"/*/*; do printf '%s\t%s\n' "$u" "$b"; done
  done < "$RS_STATE/runners.tsv"
}
runner_platform() {
  local b=$1 m p c
  for m in "$b/.runner-setup" "$b/docker/.runner-setup"; do
    [[ -f $m ]] || continue
    p=$(sed -n 's/^PLATFORM=//p' "$m" | head -n1); [[ -n $p ]] && { echo "$p"; return; }
    c=$(sed -n 's/^CONTAINER=//p' "$m" | head -n1)
    case $c in github-runner-*|github.*) echo github; return ;; gitlab-runner-*|gitlab.*) echo gitlab; return ;; gitea-runner-*|gitea.*) echo gitea; return ;; esac
  done
  case $b in */git-runner/*/github|*/git-runner/*/gitlab|*/git-runner/*/gitea) echo "${b##*/}"; return ;; esac
  if [[ -f $b/config.sh || -f $b/run.sh ]]; then echo github
  elif [[ -f $b/config/config.toml ]]; then echo gitlab
  elif [[ -f $b/config.yaml || -f $b/.runner ]]; then echo gitea
  else echo unknown; fi
}
runners_scan() {
  local seen=' ' u home b plat user args mode m
  {
    registry_dirs
    while IFS=: read -r u _ _ _ _ home _; do
      [[ -n $home && -d $home ]] || continue
      for b in "$home/runner" "$home"/git-runner/*/*; do printf '%s\t%s\n' "$u" "$b"; done
    done < <(getent passwd)
  } | while IFS=$'\t' read -r user b; do
    [[ $seen == *" $b "* ]] && continue
    m=$b/.runner-setup; [[ -f $m ]] || m=$b/docker/.runner-setup; [[ -f $m ]] || continue
    seen+="$b "
    plat=$(runner_platform "$b"); mode=$(sed -n 's/^MODE=//p' "$m" | head -n1)
    u=$(sed -n 's/^USER=//p' "$m" | head -n1); [[ -n $u ]] && user=$u
    home=$(user_home "$user")
    if [[ $b == "$home/runner" ]]; then args=""
    elif [[ $b == "$home/git-runner/"*/"$plat" ]]; then args="--folder ${b#"$home/git-runner/"}"; args=${args%/*}
    else args="--dir $b"; fi
    printf '%s|%s|%s|%s|%s\n' "$plat" "$user" "$b" "$args" "${mode:-native}"
  done
}

MANIFEST=''
manifest_init() { mkdir -p "$RS_STATE"; chmod 755 "$RS_STATE"; MANIFEST=$RS_STATE/manifest-$1.tsv; touch "$MANIFEST"; }
manifest_add() {
  [[ -n $MANIFEST ]] || return 0
  local l; l=$(printf '%s\t%s\t%s\t%s' "$1" "$2" "${3:-}" "${MF_GROUP:-${SEC_FLAG:-}}")
  grep -qxF "$l" "$MANIFEST" 2>/dev/null || printf '%s\n' "$l" >> "$MANIFEST"
}
pkg_installed() {
  if   command -v dpkg-query >/dev/null 2>&1; then dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'ok installed'
  elif command -v rpm >/dev/null 2>&1;        then rpm -q "$1" >/dev/null 2>&1
  elif command -v pacman >/dev/null 2>&1;     then pacman -Q "$1" >/dev/null 2>&1
  elif command -v apk >/dev/null 2>&1;        then apk info -e "$1" >/dev/null 2>&1
  else return 1; fi
}
pkg_owned() {
  if   command -v dpkg >/dev/null 2>&1;   then dpkg -S "$1" >/dev/null 2>&1
  elif command -v rpm >/dev/null 2>&1;    then rpm -qf "$1" >/dev/null 2>&1
  elif command -v pacman >/dev/null 2>&1; then pacman -Qo "$1" >/dev/null 2>&1
  else return 1; fi
}
PKG_NEW=()
mf_split() { local l=${1//$'\t'/$'\x1f'}; IFS=$'\x1f' read -r MF_T MF_A MF_B MF_G <<<"$l"; return 0; }
pkg_watch() { local p; for p in "$@"; do [[ $p == -* || $p == */* ]] && continue; pkg_installed "$p" || PKG_NEW+=("$p"); done; return 0; }
SNAP_DIRS=() SNAP_FILE=''
_snap_list() { local d; for d in "$@"; do if [[ -d $d ]]; then find "$d" -mindepth 1 -maxdepth 1 2>/dev/null || true; fi; done | sort -u; }
snap_take() {
  SNAP_DIRS=("$@"); SNAP_FILE=$(mktemp "${TMPDIR:-/tmp}/rs-snap.XXXXXX")
  _snap_list "$@" > "$SNAP_FILE"
}
snap_record() {
  [[ -n $SNAP_FILE && -f $SNAP_FILE && -n $MANIFEST ]] || return 0
  local p now; now=$(mktemp "${TMPDIR:-/tmp}/rs-snap.XXXXXX")
  _snap_list "${SNAP_DIRS[@]}" > "$now"
  comm -13 "$SNAP_FILE" "$now" | while IFS= read -r p; do pkg_owned "$p" || manifest_add path "$p"; done
  for p in "${PKG_NEW[@]}"; do if pkg_installed "$p"; then manifest_add pkg "$p"; fi; done
  PKG_NEW=(); mv -f "$now" "$SNAP_FILE"
}
snap_done() { snap_record; rm -f "${SNAP_FILE:-}"; SNAP_FILE=''; }

declare -A SPACE_NEED=() SPACE_FREE=()
_mount_of() {
  local p=$1; while [[ ! -e $p && $p != / ]]; do p=$(dirname "$p"); done
  df -Pk "$p" 2>/dev/null | awk 'NR==2 {printf "%s %d %d\n", $6, $4/1024, $2/1024}'
}
RS_RESERVE_PCT=${RS_RESERVE_PCT:-5}
declare -A SPACE_TOTAL=()
space_add() {
  (( ${2:-0} > 0 )) || return 0
  local m f t; read -r m f t < <(_mount_of "$1"); [[ -n $m ]] || return 0
  SPACE_NEED[$m]=$(( ${SPACE_NEED[$m]:-0} + $2 )); SPACE_FREE[$m]=$f; SPACE_TOTAL[$m]=${t:-0}
}
size_of() { cat_sz_ready; local k=${1,,}; [[ -n ${SZ_BASE[$k]+x} ]] || { echo 0; return; }; echo $(( ${SZ_MEAS[$k]:-${SZ_BASE[$k]}} + ${2:-0} * SZ_PERV[$k] )); }
size_check() { cat_sz_ready; echo "${SZ_CHECK[${1,,}]:-}"; }
size_where() { cat_sz_ready; echo "${SZ_WHERE[${1,,}]:-}"; }
_mb() { local m=$1; if (( m >= 1024 )); then printf '%d.%d %s' $((m/1024)) $(( (m%1024)*10/1024 )) "$(_t common.gb)"; else printf '%d %s' "$m" "$(_t common.mb)"; fi; }
SPACE_SHORT=0
space_report() {
  local m need free st rc=0 res
  SPACE_SHORT=0
  printf '%s%s%s\n' "$C_H" "$(_t common.disk_space_estimate)" "$C_0"
  for m in "${!SPACE_NEED[@]}"; do
    res=$(( ${SPACE_TOTAL[$m]:-0} * RS_RESERVE_PCT / 100 )); need=$(( SPACE_NEED[$m] + res )); free=${SPACE_FREE[$m]:-0}
    if (( need > free )); then st="${C_R}$(_t common.not_enough) $(_mb $(( need - free )))${C_0}"; rc=1; SPACE_SHORT=1
    else st="${C_G}OK${C_0}"; fi
    printf '  %s  %s %s (+%s%% %s %s) / %s %s / %s\n' "$(_pad "$m" 20)" "$(_t common.need)" "$(_mb "${SPACE_NEED[$m]}")" "$RS_RESERVE_PCT" "$(_t common.reserve)" "$(_mb "$res")" "$(_t common.free)" "$(_mb "$free")" "$st"
    _ev msg "$(_t common.space) $m: $(_t common.need) $(_mb "$need"), $(_t common.free) $(_mb "$free")"
  done
  return $rc
}

PURGE=0 LOCAL=0
runner_purge() {
  if (( ! PURGE )); then log "$(_t common.directory_kept_delete_too "$BASE_DIR")"; return 0; fi
  local home; home=$(user_home "$RUNNER_USER")
  case $BASE_DIR in /|/home|/root|/opt|/usr|/usr/*|/etc|/etc/*|/var|"$home"|"") die "$(_t common.refusing_delete "$BASE_DIR")" ;; esac
  rm -rf -- "$BASE_DIR"
  registry_del "$BASE_DIR"
  [[ -n $home ]] && runners_map "$home"
  [[ -n $home ]] && rmdir -- "$(dirname "$BASE_DIR")" "$home/git-runner" 2>/dev/null || true
  log "$(_t common.directory_deleted): $BASE_DIR"
}
NO_SPACE_CHECK=0
runner_space_check() {
  space_add "$BASE_DIR" $(( $(size_of "runner-$1") + $(size_of runner-work) ))
  [[ ${MODE:-native} == docker ]] && space_add "$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)" "$(size_of runner-docker)"
  space_report && return 0
  (( NO_SPACE_CHECK )) && { warn "$(_t common.there_may_not_enough)"; return 0; }
  printf '%s[x]%s %s\n' "$C_R" "$C_0" "$(_t common.not_enough_disk_space)" >&2
  _ev err "$(_t common.not_enough_disk_space_2)"; exit 5
}
