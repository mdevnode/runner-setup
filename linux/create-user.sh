#!/usr/bin/env bash
# Создание пользователя для раннера с нужными правами.
# Использование: sudo ./create-user.sh --user NAME [--groups docker,...] [--sudo none|password|nopasswd] [--password-file FILE]
# Пароль — через переменную RUNNER_USER_PASSWORD или файл 0600 (не аргументом).
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
require_root
U=""; GROUPS_CSV=""; SUDO_MODE=none; OPT_PASSWORD_FILE=""
while [[ $# -gt 0 ]]; do case $1 in
  --user) U=$2; shift 2 ;; --groups) GROUPS_CSV=$2; shift 2 ;; --sudo) SUDO_MODE=$2; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=$2; shift 2 ;; *) die "Неизвестный параметр: $1" ;; esac; done
[[ $U =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "Недопустимое имя пользователя: '$U'"
[[ $SUDO_MODE =~ ^(none|password|nopasswd)$ ]] || die "--sudo: none, password или nopasswd"
id "$U" >/dev/null 2>&1 && die "Пользователь $U уже существует"
read_user_password
log "Создаю пользователя $U"
useradd --create-home --shell /bin/bash "$U"
if [[ -n $USER_PASSWORD ]]; then
  printf '%s:%s\n' "$U" "$USER_PASSWORD" | chpasswd || die "Не удалось задать пароль"
  log "Пароль задан"
fi
unset USER_PASSWORD
IFS=, read -ra G <<<"$GROUPS_CSV"
for g in "${G[@]}"; do
  [[ -z $g ]] && continue
  getent group "$g" >/dev/null || groupadd "$g"
  usermod -aG "$g" "$U"; log "Добавлен в группу $g"
done
if [[ $SUDO_MODE != none ]]; then
  adm=sudo; getent group sudo >/dev/null || adm=wheel
  getent group "$adm" >/dev/null || groupadd "$adm"
  usermod -aG "$adm" "$U"; log "Добавлен в группу $adm"
fi
if [[ $SUDO_MODE == nopasswd ]]; then
  f=/etc/sudoers.d/90-runner-$U; tmp=$(mktemp)
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$U" > "$tmp"
  if command -v visudo >/dev/null && ! visudo -cf "$tmp" >/dev/null; then rm -f "$tmp"; die "Некорректный sudoers"; fi
  install -m 0440 "$tmp" "$f"; rm -f "$tmp"; log "sudo без пароля: $f"
fi
sudo -u "$U" -H true || die "Созданный пользователь не может выполнять команды"
log "Пользователь $U готов"
