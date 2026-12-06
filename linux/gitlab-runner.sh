#!/usr/bin/env bash
# GitLab Runner: установка из официального бинарника, сервис systemd.
#
#   sudo ./gitlab-runner.sh install --url https://gitlab.example.com --token glrt-XXXX \
#        [--executor shell|docker] [--image alpine:latest] [--name NAME]
#   sudo ./gitlab-runner.sh remove
#
# TOKEN — runner authentication token (glrt-...), созданный в GitLab UI.
# Токен можно передать через переменную окружения RUNNER_TOKEN.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=https://gitlab.com; TOKEN=${RUNNER_TOKEN:-}; EXECUTOR=shell; IMAGE=alpine:latest; NAME=$(hostname)
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;; --token) TOKEN=$2; shift 2 ;;
  --executor) EXECUTOR=$2; shift 2 ;; --image) IMAGE=$2; shift 2 ;;
  --name) NAME=$2; shift 2 ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
BIN=/usr/local/bin/gitlab-runner

case $CMD in
  install)
    [[ -n $TOKEN ]] || die "Нужен --token (или RUNNER_TOKEN)"
    detect_arch; ensure_cmds curl git
    if [[ ! -x $BIN ]]; then
      log "Скачиваю gitlab-runner ($ARCH_GO)"
      curl -fsSL -o "$BIN" "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-linux-${ARCH_GO}"
      chmod +x "$BIN"
    fi
    id gitlab-runner >/dev/null 2>&1 || useradd --comment 'GitLab Runner' --create-home gitlab-runner --shell /bin/bash
    [[ $EXECUTOR == docker ]] && grant_docker gitlab-runner
    "$BIN" install --user=gitlab-runner --working-directory=/home/gitlab-runner 2>/dev/null || warn "Сервис уже установлен"
    ARGS=(register --non-interactive --url "$URL" --token "$TOKEN" --executor "$EXECUTOR" --description "$NAME")
    [[ $EXECUTOR == docker ]] && ARGS+=(--docker-image "$IMAGE")
    log "Регистрирую раннер"
    "$BIN" "${ARGS[@]}"
    "$BIN" start || "$BIN" restart
    log "Готово"; "$BIN" status || true
    ;;
  remove)
    "$BIN" stop || true; "$BIN" unregister --all-runners || true; "$BIN" uninstall || true
    log "Раннер удалён (бинарник $BIN оставлен)"
    ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
