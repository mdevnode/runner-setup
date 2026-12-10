#!/usr/bin/env bash
# Gitea / Forgejo Actions runner (act_runner): нативно (systemd) или в Docker-контейнере.
#
#   sudo ./gitea-runner.sh install --url https://gitea.example.com --token TOKEN \
#        [--mode native|docker] [--user act_runner] [--dir PATH | --folder NAME] \
#        [--name NAME] [--labels "ubuntu-latest:docker://node:20-bookworm"] [--docker-socket]
#   sudo ./gitea-runner.sh remove [--user ..] [--dir PATH | --folder NAME]
#
# Каталог: по умолчанию ~/runner; --folder NAME => ~/git-runner/NAME/gitea; Docker-файлы — в подпапке docker.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# Токен можно передать через RUNNER_TOKEN. В Docker-режиме он хранится в env-файле 0600; в нативном act_runner принимает его только аргументом --token (на время регистрации).
# --docker-socket: в Docker-режиме пробросить /var/run/docker.sock в контейнер (даёт контейнеру права root на хосте; по умолчанию выключено).
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; RUNNER_USER=act_runner
OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; MODE=native; SOCK=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;; --token) TOKEN=$2; shift 2 ;;
  --name) NAME=$2; shift 2 ;; --labels) LABELS=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;; --mode) MODE=$2; shift 2 ;;
  --docker-socket) SOCK=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
resolve_runner_dir gitea
BIN=/usr/local/bin/act_runner
UNIT_NAME="act_runner-$RUNNER_ID"; UNIT=/etc/systemd/system/$UNIT_NAME.service
CONTAINER="gitea-runner-$(sanitize "$NAME")"

case $CMD in
  install)
    check_exists
    check_platform "$MODE"
    [[ -n $URL && -n $TOKEN ]] || die "Нужны --url и --token"
    detect_arch; ensure_cmds curl jq
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE)"
    if [[ $MODE == native ]]; then
      if [[ ! -x $BIN ]]; then
        VER=$(curl -fsSL https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest | jq -r .tag_name | sed 's/^v//')
        [[ -n $VER && $VER != null ]] || die "Не удалось получить версию"
        run curl -fsSL -o "$BIN" "https://dl.gitea.com/act_runner/${VER}/act_runner-${VER}-linux-${ARCH_GO}"
        chmod +x "$BIN"
      fi
      grant_docker "$RUNNER_USER"
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && exec "$2" generate-config > config.yaml' _ "$RUNNER_DIR" "$BIN"
      ARGS=(register --no-interactive --instance "$URL" --token "$TOKEN" --name "$NAME")
      [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS")
      log "Регистрирую раннер"
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$BIN" "${ARGS[@]}" --config config.yaml
      cat > "$UNIT" <<UNITEOF
[Unit]
Description=Gitea Actions runner ($RUNNER_DIR)
After=network-online.target docker.service
Wants=network-online.target

[Service]
User=$RUNNER_USER
WorkingDirectory=$RUNNER_DIR
ExecStart=$BIN daemon --config $RUNNER_DIR/config.yaml
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITEOF
      systemctl daemon-reload; systemctl enable --now "$UNIT_NAME"
      write_marker native; log "Готово: systemctl status $UNIT_NAME"
    else
      ensure_docker
      sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/data"
      write_envfile "$RUNNER_DIR/.env" "GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN" \
        "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS"
      DARGS=(-d --name "$CONTAINER" --restart unless-stopped --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data")
      if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then DARGS+=(-v /var/run/docker.sock:/var/run/docker.sock)
      else warn "docker.sock не проброшен (нужен флаг --docker-socket): задания в контейнерах работать не будут"; fi
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      run docker run "${DARGS[@]}" gitea/act_runner:latest
      write_marker docker "$CONTAINER"; log "Готово: docker logs -f $CONTAINER"
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    if [[ $(marker_get MODE) == docker ]]; then
      if docker_ready; then docker rm -f "$(marker_get CONTAINER)" || true
      else warn "Docker не установлен или не запущен: контейнер $(marker_get CONTAINER) не остановлен"; fi
    else
      systemctl disable --now "$UNIT_NAME" 2>/dev/null || true; rm -f "$UNIT"; systemctl daemon-reload
    fi
    log "Раннер остановлен. Удалите его в веб-интерфейсе Gitea; данные: $RUNNER_DIR"
    ;;
  *) sed -n '2,11p' "$0"; exit 1 ;;
esac
