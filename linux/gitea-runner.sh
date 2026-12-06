#!/usr/bin/env bash
# Gitea / Forgejo Actions runner (act_runner): установка как systemd-сервис.
#
#   sudo ./gitea-runner.sh install --url https://gitea.example.com --token TOKEN \
#        [--name NAME] [--labels "ubuntu-latest:docker://node:20-bookworm"] [--user act_runner]
#   sudo ./gitea-runner.sh remove
#
# Токен можно передать через переменную окружения RUNNER_TOKEN.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; RUNNER_USER=act_runner
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;; --token) TOKEN=$2; shift 2 ;;
  --name) NAME=$2; shift 2 ;; --labels) LABELS=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
BIN=/usr/local/bin/act_runner; HOME_DIR=/var/lib/act_runner; UNIT=/etc/systemd/system/act_runner.service

case $CMD in
  install)
    [[ -n $URL && -n $TOKEN ]] || die "Нужны --url и --token"
    detect_arch; ensure_cmds curl jq
    if [[ ! -x $BIN ]]; then
      log "Определяю последнюю версию act_runner"
      VER=$(curl -fsSL https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest | jq -r .tag_name | sed 's/^v//')
      [[ -n $VER && $VER != null ]] || die "Не удалось получить версию"
      curl -fsSL -o "$BIN" "https://dl.gitea.com/act_runner/${VER}/act_runner-${VER}-linux-${ARCH_GO}"
      chmod +x "$BIN"
    fi
    ensure_user "$RUNNER_USER" "$HOME_DIR"; grant_docker "$RUNNER_USER"
    sudo -u "$RUNNER_USER" -H bash -c "cd '$HOME_DIR' && '$BIN' generate-config > config.yaml"
    ARGS=(register --no-interactive --instance "$URL" --token "$TOKEN" --name "$NAME")
    [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS")
    log "Регистрирую раннер"
    sudo -u "$RUNNER_USER" -H bash -c "cd '$HOME_DIR' && '$BIN' ${ARGS[*]@Q} --config config.yaml"
    cat > "$UNIT" <<UNITEOF
[Unit]
Description=Gitea Actions runner
After=network-online.target docker.service
Wants=network-online.target

[Service]
User=$RUNNER_USER
WorkingDirectory=$HOME_DIR
ExecStart=$BIN daemon --config $HOME_DIR/config.yaml
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITEOF
    systemctl daemon-reload; systemctl enable --now act_runner
    log "Готово: systemctl status act_runner"
    ;;
  remove)
    systemctl disable --now act_runner 2>/dev/null || true; rm -f "$UNIT"; systemctl daemon-reload
    log "Сервис удалён. Удалите раннер в веб-интерфейсе Gitea; данные: $HOME_DIR"
    ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
