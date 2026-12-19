#!/usr/bin/env bash
# Gitea / Forgejo Actions runner (act_runner): нативно (systemd) или в Docker-контейнере.
#
#   sudo ./gitea-runner.sh install (--repo ССЫЛКА|owner/repo | --url https://gitea.example.com) [--token TOKEN] \
#        [--mode native|docker] [--user act_runner] [--dir PATH | --folder NAME] [--number N] \
#        [--name NAME] [--labels "ubuntu-latest:docker://node:20-bookworm"] [--ephemeral | --once] [--docker-socket]
#   sudo ./gitea-runner.sh remove [--purge] [--local] [--user ..] [--dir PATH | --folder NAME]
#
# Имя контейнера и служб: <площадка>.repo.<владелец>.<репозиторий>-N (организация: .org.<орг>.<группа>-N); N — общий номер раннера на машине (тот же, что у папки), --number N — свой. По ссылке имя раннера на площадке — <имя машины>-N.
# Каталог: по умолчанию ~/git-runner/repos.<владелец>/N (организация — orgs.<орг>/N), N — общий номер раннера (первый свободный, --number N — свой); --folder NAME => старое ~/git-runner/NAME/gitea; Docker-файлы — в подпапке docker.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# --repo: ссылка или owner/repo; из неё — сервер, папка ~/git-runner/repos.<владелец>/N (организация — orgs.<орг>/N) (регистрация — на репозиторий).
# Токен: RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: токен доступа с правом write:repository / администратора репозитория).
# В Docker-режиме токен хранится в env-файле 0600. В нативном act_runner принимает токен ТОЛЬКО аргументом --token
# (переменной окружения у register нет): он виден в списке процессов на секунды регистрации; на экране и в логах маскируется.
# --ephemeral: одно задание на регистрацию (act_runner 0.2.12+, на старом Gitea — режим «одно задание»); служба systemd
#   регистрирует раннер заново перед каждым заданием, в Docker-режиме — каждый раз новый контейнер.
# --once: одно задание, затем раннер снимается с регистрации (без повторной регистрации, служба не перезапускается).
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

EPHEMERAL=0; ONCE=0
runner_opt() { case $1 in --labels) LABELS=$2; OPT_N=2 ;; --ephemeral) EPHEMERAL=1; OPT_N=1 ;; --once) ONCE=1; OPT_N=1 ;; esac; }
runner_init gitea act_runner "$@"
(( ONCE )) && EPHEMERAL=0
BIN=/usr/local/bin/act_runner
UNIT_NAME=${RUNNER_TAG:-act_runner-$RUNNER_ID}; UNIT=/etc/systemd/system/$UNIT_NAME.service
EPH_UNIT=${RUNNER_TAG:-act_runner-eph-$RUNNER_ID}

case $CMD in
  install)
    install_checks gitea
    [[ -n $URL ]] || die "Нужен --url или --repo"
    detect_arch; ensure_cmds curl jq
    LABELS=$(runner_labels gitea Linux "$MODE" "$LABELS"); log_labels "$LABELS"
    [[ $EPHEMERAL -eq 1 ]] && eph_require
    ensure_token gitea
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
        chmod +x "$BIN"; manifest_init all; MF_GROUP=runner manifest_add path "$BIN"
      fi
      if [[ $LABELS == *docker://* ]]; then grant_docker "$RUNNER_USER" "$(_t runner.docker_labels)"
      else log "$(_t runner.no_docker_labels_docker)"; fi
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && exec "$2" generate-config > config.yaml' _ "$RUNNER_DIR" "$BIN"
      act_config_clear_labels "$RUNNER_DIR/config.yaml"
      ARGS=(register --no-interactive --instance "$URL" --name "$NAME" --labels "$LABELS")
      (( ONCE )) && ARGS+=(--ephemeral)
      if [[ $EPHEMERAL -eq 1 ]]; then
        eph_native gitea "cd $(printf '%q' "$RUNNER_DIR")
t=\$(<.reg-token); rm -f .reg-token
$(printf '%q ' "$BIN" "${ARGS[@]}") --ephemeral --config config.yaml --token \"\$t\"
unset t
exec $(printf '%q' "$BIN") daemon --config config.yaml" .runner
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
Restart=$( (( ONCE )) && echo on-failure || echo always )
RestartSec=5

[Install]
WantedBy=multi-user.target
UNITEOF
      systemctl daemon-reload; systemctl enable --now "$UNIT_NAME"
      write_marker native; log "Готово: systemctl status $UNIT_NAME"
      fi
    else
      ensure_docker
      sock_args "docker.sock не проброшен (нужен флаг --docker-socket): задания в контейнерах работать не будут"
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      KV=("GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS")
      if [[ $EPHEMERAL -eq 1 ]]; then eph_docker gitea gitea/act_runner:latest GITEA_RUNNER_REGISTRATION_TOKEN "${KV[@]}" GITEA_RUNNER_EPHEMERAL=1
      elif (( ONCE )); then RS_RESTART=no docker_runner gitea/act_runner:latest "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN" GITEA_RUNNER_EPHEMERAL=1
      else docker_runner gitea/act_runner:latest "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN"; fi
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    if eph_teardown; then :
    elif [[ $(marker_get MODE) == docker ]]; then docker_remove
    else
      systemctl disable --now "$UNIT_NAME" 2>/dev/null || true; rm -f "$UNIT"; systemctl daemon-reload 2>/dev/null || true
    fi
    log "$(_t runner.runner_stopped_delete_gitea)"
    runner_purge
    ;;
  *) sed -n '2,17p' "$0"; exit 1 ;;
esac
