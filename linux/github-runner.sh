#!/usr/bin/env bash
# GitHub Actions self-hosted runner: установка как systemd-сервис.
#
#   sudo ./github-runner.sh install --url https://github.com/OWNER/REPO --token TOKEN \
#        [--name NAME] [--labels a,b] [--group G] [--user runner] [--dir /opt/actions-runner] [--ephemeral]
#   sudo ./github-runner.sh remove  --token REMOVE_TOKEN [--dir ...] [--user ...]
#
# TOKEN — registration token (Settings → Actions → Runners → New self-hosted runner).
# Токен можно передать через переменную окружения RUNNER_TOKEN.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; GROUP=""
RUNNER_USER=runner; RUNNER_DIR=/opt/actions-runner; EPHEMERAL=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;;   --token) TOKEN=$2; shift 2 ;;
  --name) NAME=$2; shift 2 ;; --labels) LABELS=$2; shift 2 ;;
  --group) GROUP=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) RUNNER_DIR=$2; shift 2 ;; --ephemeral) EPHEMERAL=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ -n $TOKEN ]] || die "Нужен --token (или RUNNER_TOKEN)"

run_as() { sudo -u "$RUNNER_USER" -H bash -c "cd '$RUNNER_DIR' && $*"; }

case $CMD in
  install)
    [[ -n $URL ]] || die "Нужен --url"
    detect_arch; ensure_cmds curl tar jq
    ensure_user "$RUNNER_USER" "/home/$RUNNER_USER"; grant_docker "$RUNNER_USER"
    mkdir -p "$RUNNER_DIR"
    if [[ ! -x $RUNNER_DIR/config.sh ]]; then
      log "Определяю последнюю версию actions/runner"
      VER=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r .tag_name | sed 's/^v//')
      [[ -n $VER && $VER != null ]] || die "Не удалось получить версию"
      log "Скачиваю runner $VER ($ARCH_GH)"
      curl -fsSL "https://github.com/actions/runner/releases/download/v${VER}/actions-runner-linux-${ARCH_GH}-${VER}.tar.gz" | tar xz -C "$RUNNER_DIR"
    fi
    chown -R "$RUNNER_USER": "$RUNNER_DIR"
    "$RUNNER_DIR/bin/installdependencies.sh" || warn "installdependencies.sh завершился с ошибкой"
    ARGS=(--unattended --replace --url "$URL" --token "$TOKEN" --name "$NAME")
    [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS"); [[ -n $GROUP ]] && ARGS+=(--runnergroup "$GROUP")
    [[ $EPHEMERAL -eq 1 ]] && ARGS+=(--ephemeral)
    log "Регистрирую раннер"
    run_as "./config.sh $(printf '%q ' "${ARGS[@]}")"
    log "Устанавливаю systemd-сервис"
    (cd "$RUNNER_DIR" && ./svc.sh install "$RUNNER_USER" && ./svc.sh start)
    log "Готово: $(cd "$RUNNER_DIR" && ./svc.sh status | head -n 3 | tail -n 1)"
    ;;
  remove)
    cd "$RUNNER_DIR" || die "Каталог $RUNNER_DIR не найден"
    ./svc.sh stop || true; ./svc.sh uninstall || true
    run_as "./config.sh remove --token '$TOKEN'"
    log "Раннер удалён (каталог $RUNNER_DIR оставлен)"
    ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
