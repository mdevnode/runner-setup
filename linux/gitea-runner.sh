#!/usr/bin/env bash
# Gitea / Forgejo Actions runner (act_runner): нативно (systemd) или в Docker-контейнере.
#
#   sudo ./gitea-runner.sh install (--repo ССЫЛКА|owner/repo | --url https://gitea.example.com) [--token TOKEN] \
#        [--mode native|docker] [--user act_runner] [--dir PATH | --folder NAME] \
#        [--name NAME] [--labels "ubuntu-latest:docker://node:20-bookworm"] [--ephemeral] [--docker-socket]
#   sudo ./gitea-runner.sh remove [--purge] [--local] [--user ..] [--dir PATH | --folder NAME]
#
# Каталог: по умолчанию ~/runner; --folder NAME => ~/git-runner/NAME/gitea; Docker-файлы — в подпапке docker.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# --repo: ссылка или owner/repo; из неё — сервер, имя раннера и папка ~/git-runner/<owner-repo>/gitea (регистрация — на репозиторий).
# Токен: RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: токен доступа с правом write:repository / администратора репозитория).
# В Docker-режиме токен хранится в env-файле 0600. В нативном act_runner принимает токен ТОЛЬКО аргументом --token
# (переменной окружения у register нет): он виден в списке процессов на секунды регистрации; на экране и в логах маскируется.
# --ephemeral: одно задание на регистрацию (act_runner 0.2.12+, на старом Gitea — режим «одно задание»); служба systemd
#   регистрирует раннер заново перед каждым заданием, в Docker-режиме — каждый раз новый контейнер.
# --docker-socket: в Docker-режиме пробросить /var/run/docker.sock в контейнер (даёт контейнеру права root на хосте; по умолчанию выключено).
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; RUNNER_USER=act_runner
OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; MODE=native; SOCK=0; REPO=""; NAME_GIVEN=0; URL_GIVEN=0; EPHEMERAL=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; URL_GIVEN=1; shift 2 ;; --token) TOKEN=$2; shift 2 ;; --repo) REPO=$2; shift 2 ;; --ephemeral) EPHEMERAL=1; shift ;;
  --name) NAME=$2; NAME_GIVEN=1; shift 2 ;; --labels) LABELS=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;; --mode) MODE=$2; shift 2 ;;
  --docker-socket) SOCK=1; shift ;;
  --purge) PURGE=1; shift ;; --local) LOCAL=1; shift ;; --no-space-check) NO_SPACE_CHECK=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
apply_repo gitea
resolve_runner_dir gitea
BIN=/usr/local/bin/act_runner
UNIT_NAME="act_runner-$RUNNER_ID"; UNIT=/etc/systemd/system/$UNIT_NAME.service
CONTAINER="gitea-runner-$(sanitize "$NAME")"
EPH_UNIT="act_runner-eph-$RUNNER_ID"

case $CMD in
  install)
    check_exists
    check_platform "$MODE"
    runner_space_check gitea
    [[ -n $URL ]] || die "Нужен --url или --repo"
    detect_arch; ensure_cmds curl jq
    LABELS=$(runner_labels gitea Linux "$MODE" "$LABELS"); log_labels "$LABELS"   # обязательные метки + свои (пусто — метки act_runner по умолчанию)
    [[ $EPHEMERAL -eq 1 ]] && eph_require
    ensure_token gitea   # токен self-hosted раннера Gitea многоразовый: одноразовая служба хранит его (0600, root)
    reg_target gitea
    EPH_KV=("RUNNER_TOKEN=$TOKEN" "T_SERVER=$T_SERVER" "T_PATH=$T_PATH" "R_NAME=$NAME")
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE)"
    if [[ $MODE == native ]]; then
      if [[ ! -x $BIN ]]; then
        VER=$(curl -fsSL https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest | jq -r .tag_name | sed 's/^v//')
        [[ -n $VER && $VER != null ]] || die "Не удалось получить версию"
        run curl -fsSL -o "$BIN" "https://dl.gitea.com/act_runner/${VER}/act_runner-${VER}-linux-${ARCH_GO}"
        chmod +x "$BIN"; manifest_init all; MF_GROUP=runner manifest_add path "$BIN"   # общий бинарник: удаляет «uninstall.sh all»
      fi
      # act_runner с метками docker:// запускает задания в контейнерах: без доступа к Docker он не работает
      if [[ $LABELS == *docker://* ]]; then grant_docker "$RUNNER_USER" "$(_l "метки docker://" "docker:// labels")"
      else log "$(_l "Метки без docker://: группа docker не нужна" "No docker:// labels: the docker group is not needed")"; fi
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && exec "$2" generate-config > config.yaml' _ "$RUNNER_DIR" "$BIN"
      act_config_clear_labels "$RUNNER_DIR/config.yaml"   # иначе метки из config.yaml заменят --labels при регистрации и запуске
      ARGS=(register --no-interactive --instance "$URL" --name "$NAME")
      ARGS+=(--labels "$LABELS")
      if [[ $EPHEMERAL -eq 1 ]]; then
        log "$(_l "Одноразовый раннер: служба $EPH_UNIT регистрирует его перед каждым заданием" "Ephemeral runner: service $EPH_UNIT registers it before each job")"
        PRE="cd $(printf '%q' "$RUNNER_DIR")
rm -f .runner
t=\$(forge_reg_token gitea \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s' \"\$t\" > .reg-token ); chown $(printf '%q' "$RUNNER_USER"): .reg-token"
        BODY="cd $(printf '%q' "$RUNNER_DIR")
t=\$(<.reg-token); rm -f .reg-token
$(printf '%q ' "$BIN" "${ARGS[@]}") --ephemeral --config config.yaml --token \"\$t\"
unset t
exec $(printf '%q' "$BIN") daemon --config config.yaml"
        eph_install "$EPH_UNIT" "$RUNNER_USER" "$RUNNER_DIR" "$PRE" "$BODY" "${EPH_KV[@]}"
        write_marker native "" "$EPH_UNIT"; log "Готово: journalctl -u $EPH_UNIT -f"
      else
      log "Регистрирую раннер"
      log "\$ act_runner $(mask_cmd "${ARGS[@]}" --token "$TOKEN") --config config.yaml"
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$BIN" "${ARGS[@]}" --token "$TOKEN" --config config.yaml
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
      fi
    else
      ensure_docker
      SOCK_ARGS=()
      if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then SOCK_ARGS=(-v /var/run/docker.sock:/var/run/docker.sock)
      else warn "docker.sock не проброшен (нужен флаг --docker-socket): задания в контейнерах работать не будут"; fi
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      if [[ $EPHEMERAL -eq 1 ]]; then
        # Каждое задание — новый контейнер без тома /data: регистрация каждый раз новая, кэша между заданиями нет
        log "$(_l "Одноразовый раннер: служба $EPH_UNIT запускает новый контейнер на каждое задание" "Ephemeral runner: service $EPH_UNIT starts a new container for each job")"
        PRE="docker rm -f $(printf '%q' "$CONTAINER") >/dev/null 2>&1 || true
t=\$(forge_reg_token gitea \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s\\n' $(printf '%q ' "GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS" "GITEA_RUNNER_EPHEMERAL=1") \"GITEA_RUNNER_REGISTRATION_TOKEN=\$t\" > $(printf '%q' "$RUNNER_DIR/.env") )"
        BODY="exec docker run --rm --name $(printf '%q ' "$CONTAINER" --env-file "$RUNNER_DIR/.env" "${SOCK_ARGS[@]}" gitea/act_runner:latest)"
        eph_install "$EPH_UNIT" "" "$RUNNER_DIR" "$PRE" "$BODY" "${EPH_KV[@]}"
        write_marker docker "$CONTAINER" "$EPH_UNIT"; log "Готово: journalctl -u $EPH_UNIT -f"
      else
        sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/data"
        write_envfile "$RUNNER_DIR/.env" "GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN" \
          "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS"
        DARGS=(-d --name "$CONTAINER" --restart unless-stopped --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data" "${SOCK_ARGS[@]}")
        run docker run "${DARGS[@]}" gitea/act_runner:latest
        write_marker docker "$CONTAINER"; log "Готово: docker logs -f $CONTAINER"
      fi
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    EU=$(marker_get EPHEMERAL)
    if [[ -n $EU ]]; then
      eph_remove "$EU"; C=$(marker_get CONTAINER); [[ -n $C ]] && docker rm -f "$C" >/dev/null 2>&1 || true
    elif [[ $(marker_get MODE) == docker ]]; then
      if docker_ready; then docker rm -f "$(marker_get CONTAINER)" || true
      else warn "Docker не установлен или не запущен: контейнер $(marker_get CONTAINER) не остановлен"; fi
    else
      systemctl disable --now "$UNIT_NAME" 2>/dev/null || true; rm -f "$UNIT"; systemctl daemon-reload 2>/dev/null || true
    fi
    log "$(_l "Раннер остановлен. Удалите его в веб-интерфейсе Gitea" "Runner stopped. Delete it in the Gitea web UI")"
    runner_purge
    ;;
  *) sed -n '2,16p' "$0"; exit 1 ;;
esac
