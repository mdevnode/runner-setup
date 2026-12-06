#!/usr/bin/env bash
# Общие функции для скриптов раннеров. Подключается через `source`.
set -euo pipefail
export LC_ALL=C.UTF-8   # нужен для кириллических имён раннеров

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

# ---------- пользователь, каталог, Docker ----------

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.\n-' '-' | sed 's/-*$//'; }

user_home() { getent passwd "$1" | cut -d: -f6 || true; }

# Имя раннера (--folder): только строчная кириллица, цифры и тире.
NAME_CHARS='абвгдеёжзийклмнопрстуфхцчшщъыьэюя0-9-'
NAME_RE="^[$NAME_CHARS]+\$"
valid_name() { [[ $1 =~ $NAME_RE ]]; }
# Привести к нижнему регистру и стереть недопустимые символы
clean_name() { local s=${1,,} out="" c i; for ((i=0; i<${#s}; i++)); do c=${s:i:1}; [[ $c =~ ^[$NAME_CHARS]$ ]] && out+=$c; done; printf '%s' "$out"; }
validate_name() {
  valid_name "$1" && return 0
  warn "Недопустимое имя раннера «$1»: разрешены только строчные кириллические буквы, цифры и тире (без латиницы, заглавных букв, пробелов и других символов)."
  return 1
}

# Транслитерация кириллицы для имён systemd-юнитов и Docker-контейнеров (они допускают только ASCII)
translit() {
  local -A m=([а]=a [б]=b [в]=v [г]=g [д]=d [е]=e [ё]=e [ж]=zh [з]=z [и]=i [й]=y [к]=k [л]=l [м]=m [н]=n [о]=o [п]=p [р]=r [с]=s [т]=t [у]=u [ф]=f [х]=kh [ц]=ts [ч]=ch [ш]=sh [щ]=shch [ъ]= [ы]=y [ь]= [э]=e [ю]=yu [я]=ya)
  local s=$1 out="" i c
  for ((i=0; i<${#s}; i++)); do c=${s:i:1}; out+=${m[$c]-$c}; done
  printf '%s' "$out"
}

# Определяет RUNNER_ID, BASE_DIR и RUNNER_DIR. Входные: RUNNER_USER, OPT_DIR, OPT_FOLDER, MODE, CMD, платформа ($1: github|gitlab|gitea).
#   --folder NAME    — ~/git-runner/NAME/<платформа>
#   --dir PATH       — явный каталог (~ = домашняя папка пользователя)
#   по умолчанию     — ~/runner
# Нативный раннер лежит в BASE_DIR, файлы Docker-режима (build, data, config, .env) — в BASE_DIR/docker.
resolve_runner_dir() {
  local platform=$1 home; home=$(user_home "$RUNNER_USER")
  [[ -n $home ]] || home=/home/$RUNNER_USER
  if [[ -n ${OPT_DIR:-} ]]; then
    BASE_DIR=${OPT_DIR/#\~/$home}; RUNNER_ID=$(sanitize "$BASE_DIR")
  elif [[ ${FOLDER_GIVEN:-0} -eq 1 ]]; then
    OPT_FOLDER=${OPT_FOLDER,,}   # заглавные кириллические приводим к строчным
    # Повторная проверка перед использованием: пустое или недопустимое имя — стоп (в т.ч. для install и remove)
    validate_name "$OPT_FOLDER" || exit 2
    RUNNER_ID=$(translit "$OPT_FOLDER"); BASE_DIR=$home/git-runner/$OPT_FOLDER/$platform
  else
    RUNNER_ID=default; BASE_DIR=$home/runner
  fi
  if [[ ${CMD:-} == remove ]]; then
    [[ -f $BASE_DIR/docker/.runner-setup ]] && RUNNER_DIR=$BASE_DIR/docker || RUNNER_DIR=$BASE_DIR
  elif [[ ${MODE:-native} == docker ]]; then
    RUNNER_DIR=$BASE_DIR/docker
  else
    RUNNER_DIR=$BASE_DIR
  fi
}

# Создать каталог от имени пользователя (чтобы родительские каталоги тоже принадлежали ему)
prepare_dir() { sudo -u "$RUNNER_USER" -H mkdir -p "$RUNNER_DIR"; }

ensure_docker() {
  command -v docker >/dev/null && return 0
  log "Docker не найден — устанавливаю"
  "$(dirname "${BASH_SOURCE[0]}")/prepare-env.sh" --docker
}

# Маркер установки: режим и имя контейнера, нужны для remove
write_marker() { printf 'MODE=%s\nCONTAINER=%s\n' "$1" "${2:-}" > "$RUNNER_DIR/.runner-setup"; chown "$RUNNER_USER": "$RUNNER_DIR/.runner-setup"; }
marker_get()   { sed -n "s/^$1=//p" "$RUNNER_DIR/.runner-setup" 2>/dev/null | head -n1; }

# Безопасно записать env-файл (0600) для docker
write_envfile() { local f=$1; shift; ( umask 077; : > "$f"; for kv in "$@"; do printf '%s\n' "$kv" >> "$f"; done ); chown "$RUNNER_USER": "$f"; }

# Раннер с таким же именем и площадкой уже установлен (нативно или в Docker)? Код выхода 3 — для меню.
check_exists() {
  if [[ -f $BASE_DIR/.runner-setup || -f $BASE_DIR/docker/.runner-setup ]]; then
    warn "Раннер с таким именем и площадкой уже существует: $BASE_DIR"
    warn "Выберите другое имя (--folder NAME) или сначала удалите текущий раннер: $0 remove ${OPT_FOLDER:+--folder $OPT_FOLDER }${OPT_DIR:+--dir $OPT_DIR }--user $RUNNER_USER"
    exit 3
  fi
}
