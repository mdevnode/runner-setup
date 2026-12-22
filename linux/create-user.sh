#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
require_root
U=""; GROUPS_CSV=""; SUDO_MODE=none; OPT_PASSWORD_FILE=""
while [[ $# -gt 0 ]]; do case $1 in
  --user) U=$2; shift 2 ;; --groups) GROUPS_CSV=$2; shift 2 ;; --sudo) SUDO_MODE=$2; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=$2; shift 2 ;; *) die "$(_t user.unknown_param "$1")" ;; esac; done
[[ $U =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "$(_t user.bad_name "$U")"
[[ $SUDO_MODE =~ ^(none|password|nopasswd)$ ]] || die "$(_t user.bad_sudo)"
id "$U" >/dev/null 2>&1 && die "$(_t user.exists "$U")"
read_user_password
log "$(_t common.creating_user "$U")"
useradd --create-home --shell /bin/bash "$U"
if [[ -n $USER_PASSWORD ]]; then
  printf '%s:%s\n' "$U" "$USER_PASSWORD" | chpasswd || die "$(_t user.password_failed)"
  log "$(_t user.password_set)"
fi
unset USER_PASSWORD
IFS=, read -ra G <<<"$GROUPS_CSV"
for g in "${G[@]}"; do
  [[ -z $g ]] && continue
  getent group "$g" >/dev/null || groupadd "$g"
  usermod -aG "$g" "$U"; log "$(_t user.added_to_group "$g")"
done
if [[ $SUDO_MODE != none ]]; then
  adm=sudo; getent group sudo >/dev/null || adm=wheel
  getent group "$adm" >/dev/null || groupadd "$adm"
  usermod -aG "$adm" "$U"; log "$(_t user.added_to_group "$adm")"
fi
if [[ $SUDO_MODE == nopasswd ]]; then
  warn "$(_t user.sudo_nopasswd_warn)"
  f=/etc/sudoers.d/90-runner-$U; tmp=$(mktemp)
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$U" > "$tmp"
  if command -v visudo >/dev/null && ! visudo -cf "$tmp" >/dev/null; then rm -f "$tmp"; die "$(_t user.bad_sudoers)"; fi
  install -m 0440 "$tmp" "$f"; rm -f "$tmp"; log "$(_t user.sudo_nopasswd "$f")"
fi
sudo -u "$U" -H true || die "$(_t user.cannot_run)"
log "$(_t user.ready "$U")"
