#!/usr/bin/env bash
# Общие функции для скриптов раннеров. Подключается через `source`.
set -euo pipefail

log()  { printf '\033[1;34m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

require_root() { [[ $EUID -eq 0 ]] || die "Запустите от root (sudo $0 ...)"; }

# Архитектура в терминах разных проектов
detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  ARCH_GH=x64;   ARCH_GO=amd64 ;;
    aarch64|arm64) ARCH_GH=arm64; ARCH_GO=arm64 ;;
    armv7l|armv6l) ARCH_GH=arm;   ARCH_GO=arm   ;;
    *) die "Неподдерживаемая архитектура: $(uname -m)" ;;
  esac
}

pkg_install() {
  if   command -v apt-get >/dev/null; then DEBIAN_FRONTEND=noninteractive apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
  elif command -v dnf     >/dev/null; then dnf install -y "$@"
  elif command -v yum     >/dev/null; then yum install -y "$@"
  elif command -v zypper  >/dev/null; then zypper --non-interactive install "$@"
  elif command -v pacman  >/dev/null; then pacman -Sy --noconfirm "$@"
  elif command -v apk     >/dev/null; then apk add --no-cache "$@"
  else die "Не найден поддерживаемый пакетный менеджер"; fi
}

ensure_cmds() {
  local missing=() c
  for c in "$@"; do command -v "$c" >/dev/null || missing+=("$c"); done
  [[ ${#missing[@]} -eq 0 ]] || { log "Устанавливаю: ${missing[*]}"; pkg_install "${missing[@]}"; }
}

# Создать системного пользователя для раннера, если его нет
ensure_user() {
  local u=$1 home=$2
  id "$u" >/dev/null 2>&1 && return 0
  log "Создаю пользователя $u"
  useradd --system --create-home --home-dir "$home" --shell /bin/bash "$u"
}

# Добавить пользователя в группу docker, если Docker установлен
grant_docker() {
  getent group docker >/dev/null && usermod -aG docker "$1" && log "Пользователь $1 добавлен в группу docker" || true
}
