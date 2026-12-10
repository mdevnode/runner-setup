#!/usr/bin/env bash
# Общие функции для скриптов раннеров. Подключается через `source`.
set -euo pipefail
export LC_ALL=C.UTF-8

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

APT_UPDATED=0
pkg_install() {
  if   command -v apt-get >/dev/null; then
    if [[ $APT_UPDATED -eq 0 ]]; then DEBIAN_FRONTEND=noninteractive apt-get update -y && APT_UPDATED=1; fi   # индекс обновляем один раз за запуск
    DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
  elif command -v dnf     >/dev/null; then dnf install -y "$@"
  elif command -v yum     >/dev/null; then yum install -y "$@"
  elif command -v zypper  >/dev/null; then zypper --non-interactive install --auto-agree-with-licenses "$@"
  elif command -v pacman  >/dev/null; then pacman -Sy --needed --noconfirm "$@"
  elif command -v apk     >/dev/null; then apk add --no-cache "$@"
  else die "Не найден поддерживаемый пакетный менеджер"; fi
}

ensure_cmds() {
  local missing=() c
  for c in "$@"; do command -v "$c" >/dev/null || missing+=("$c"); done
  [[ ${#missing[@]} -eq 0 ]] || { log "Устанавливаю: ${missing[*]}"; pkg_install "${missing[@]}"; }
}

# ── WSL ──
is_wsl() { [[ -n ${WSL_DISTRO_NAME:-} ]] || grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; }
has_systemd() { [[ -d /run/systemd/system ]]; }
# Включить systemd в WSL через /etc/wsl.conf (вступает в силу после `wsl --shutdown`)
enable_wsl_systemd() {
  local f=${WSL_CONF:-/etc/wsl.conf}
  grep -qE '^\s*systemd\s*=\s*true' "$f" 2>/dev/null && return 0
  if grep -q '^\[boot\]' "$f" 2>/dev/null; then sed -i '/^\[boot\]/a systemd=true' "$f"
  else printf '\n[boot]\nsystemd=true\n' >> "$f"; fi
  log "В $f включён systemd"
}
# Проверка окружения перед установкой. $1 — режим (native|docker). Код 4 — нужен перезапуск WSL.
check_platform() {
  is_wsl || return 0
  log "Обнаружен WSL (${WSL_DISTRO_NAME:-?})"
  if [[ $1 == native ]] && ! has_systemd; then
    warn "Нативный режим использует systemd, а в этом WSL он не запущен."
    enable_wsl_systemd
    warn "Выполните в Windows: wsl --shutdown, затем снова откройте дистрибутив и повторите установку."
    exit 4
  fi
  has_systemd || warn "systemd в WSL выключен: службы Docker запускаются через 'service'."
  return 0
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

# Имя раннера (--folder): только строчная латиница, цифры и тире.
NAME_CHARS='a-z0-9-'
NAME_RE="^[$NAME_CHARS]+\$"
valid_name() { [[ $1 =~ $NAME_RE ]]; }
# Привести к нижнему регистру и стереть недопустимые символы
clean_name() { local s=${1,,} out="" c i; for ((i=0; i<${#s}; i++)); do c=${s:i:1}; [[ $c =~ ^[$NAME_CHARS]$ ]] && out+=$c; done; printf '%s' "$out"; }
validate_name() {
  valid_name "$1" && return 0
  warn "Недопустимое имя раннера «$1»: разрешены только строчные латинские буквы, цифры и тире (без кириллицы, заглавных букв, пробелов и других символов)."
  return 1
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
    OPT_FOLDER=${OPT_FOLDER,,}   # заглавные латинские приводим к строчным
    # Повторная проверка перед использованием: пустое или недопустимое имя — стоп (в т.ч. для install и remove)
    validate_name "$OPT_FOLDER" || exit 2
    RUNNER_ID=$OPT_FOLDER; BASE_DIR=$home/git-runner/$OPT_FOLDER/$platform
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

# Docker установлен и демон отвечает
docker_ready() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }

ensure_docker() {
  if ! command -v docker >/dev/null; then
    log "Docker не найден — устанавливаю"
    "$(dirname "${BASH_SOURCE[0]}")/prepare-env.sh" --docker || warn "Установка Docker завершилась с ошибкой"
    command -v docker >/dev/null || die "Docker не установлен. Установите вручную (https://docs.docker.com/engine/install/) или запустите: sudo ./linux/prepare-env.sh --docker. Либо используйте нативный режим: --mode native."
  fi
  if ! docker info >/dev/null 2>&1; then
    if is_wsl && ! has_systemd; then service docker start || warn "Не удалось запустить dockerd: service docker start"
    else systemctl start docker 2>/dev/null || true; fi
    docker info >/dev/null 2>&1 || die "Docker установлен, но демон не запущен. Запустите: sudo systemctl start docker (в WSL без systemd: sudo service docker start)."
  fi
}

# Маркер установки: режим и имя контейнера, нужны для remove
write_marker() { printf 'MODE=%s\nCONTAINER=%s\n' "$1" "${2:-}" > "$RUNNER_DIR/.runner-setup"; chown "$RUNNER_USER": "$RUNNER_DIR/.runner-setup"; }
marker_get()   { sed -n "s/^$1=//p" "$RUNNER_DIR/.runner-setup" 2>/dev/null | head -n1; }

# Безопасно записать env-файл (0600) для docker
write_envfile() { local f=$1; shift; ( umask 077; : > "$f"; for kv in "$@"; do printf '%s\n' "$kv" >> "$f"; done ); chown "$RUNNER_USER": "$f"; }

# Проверка SHA-256 скачанного файла: sha256_check ФАЙЛ ОЖИДАЕМЫЙ_ХЭШ (при несовпадении или пустом хэше — ошибка)
sha256_check() {
  local got; got=$(sha256sum "$1" | cut -d' ' -f1)
  [[ -n ${2:-} && ${got,,} == "${2,,}" ]] || die "Контрольная сумма не совпала: $1 (ожидалось '${2:-пусто}', получено $got)"
}
# Хэш файла ИМЯ из списка «хэш  имя» (SHA256SUMS и т.п.) по URL: sums_lookup URL ИМЯ
sums_lookup() { curl -fsSL "$1" | awk -v n="$2" '$2==n || $2=="*" n {print $1; exit}'; }

# Раннер с таким же именем и площадкой уже установлен (нативно или в Docker)? Код выхода 3 — для меню.
check_exists() {
  if [[ -f $BASE_DIR/.runner-setup || -f $BASE_DIR/docker/.runner-setup ]]; then
    warn "Раннер с таким именем и площадкой уже существует: $BASE_DIR"
    warn "Выберите другое имя (--folder NAME) или сначала удалите текущий раннер: $0 remove ${OPT_FOLDER:+--folder $OPT_FOLDER }${OPT_DIR:+--dir $OPT_DIR }--user $RUNNER_USER"
    exit 3
  fi
}

# ---------- пароль пользователя и проверка входа ----------
# Пароль никогда не передаётся аргументом командной строки: только через переменную окружения
# RUNNER_USER_PASSWORD или файл --password-file (права 0600/0400, владелец root).
USER_PASSWORD=""
read_user_password() {
  if [[ -n ${OPT_PASSWORD_FILE:-} ]]; then
    [[ -f $OPT_PASSWORD_FILE ]] || die "Файл с паролем не найден: $OPT_PASSWORD_FILE"
    local perm owner; perm=$(stat -c %a "$OPT_PASSWORD_FILE"); owner=$(stat -c %u "$OPT_PASSWORD_FILE")
    [[ $perm == 600 || $perm == 400 ]] || die "Файл с паролем должен иметь права 0600 или 0400 (сейчас $perm): chmod 600 $OPT_PASSWORD_FILE"
    [[ $owner -eq 0 ]] || die "Файл с паролем должен принадлежать root"
    IFS= read -r USER_PASSWORD < "$OPT_PASSWORD_FILE" || true
  elif [[ -n ${RUNNER_USER_PASSWORD:-} ]]; then
    USER_PASSWORD=$RUNNER_USER_PASSWORD
  fi
  unset RUNNER_USER_PASSWORD
}

# Проверка пароля через PAM: `su` под непривилегированным пользователем (root вводить пароль не просят)
# в псевдотерминале. Код возврата 0 — пароль верный и вход выполнен.
check_password() { # $1 пользователь; пароль в USER_PASSWORD
  command -v python3 >/dev/null || { warn "python3 не найден — проверка пароля невозможна"; return 2; }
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

# Создать пользователя при необходимости, задать пароль (если указан) и проверить вход.
setup_runner_user() { # $1 пользователь
  local u=$1 existed=1
  id "$u" >/dev/null 2>&1 || existed=0
  ensure_user "$u" "/home/$u"
  read_user_password
  if [[ -n $USER_PASSWORD ]]; then
    if [[ $existed -eq 0 ]]; then
      printf '%s:%s\n' "$u" "$USER_PASSWORD" | chpasswd || die "Не удалось задать пароль пользователю $u"
      log "Пароль пользователя $u задан"
    fi
  fi
  # 1) вход без пароля от root: sudo -u
  sudo -u "$u" -H true || die "Не удалось выполнить команду от имени $u (sudo -u). Проверьте оболочку пользователя (не nologin)."
  # 2) вход по паролю (PAM), если пароль указан
  if [[ -n $USER_PASSWORD ]]; then
    if check_password "$u"; then log "Вход пользователя $u по паролю проверен"
    else die "Неверный пароль пользователя $u (или вход по паролю запрещён: оболочка nologin, заблокирована учётная запись)"; fi
  else
    log "Пароль не задан: проверен только вход через sudo -u (для сервисных пользователей этого достаточно)"
  fi
  unset USER_PASSWORD
}
