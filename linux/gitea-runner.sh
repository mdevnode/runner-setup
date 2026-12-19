#!/usr/bin/env bash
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
    [[ -n $URL ]] || die "$(_t runner.need_url_or_repo)"
    detect_arch; ensure_cmds curl jq
    LABELS=$(runner_labels gitea Linux "$MODE" "$LABELS"); log_labels "$LABELS"
    [[ $EPHEMERAL -eq 1 ]] && eph_require
    ensure_token gitea
    reg_target gitea
    EPH_KV=("RUNNER_TOKEN=$TOKEN" "T_SERVER=$T_SERVER" "T_PATH=$T_PATH" "R_NAME=$NAME")
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "$(_t runner.dir_user_mode "$RUNNER_DIR" "$RUNNER_USER" "$MODE")"
    if [[ $MODE == native ]]; then
      if [[ ! -x $BIN ]]; then
        VER=$(curl -fsSL https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest | jq -r .tag_name | sed 's/^v//')
        [[ -n $VER && $VER != null ]] || die "$(_t runner.version_failed)"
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
      log "$(_t runner.registering)"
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
      write_marker native; log "$(_t runner.done_systemctl "$UNIT_NAME")"
      fi
    else
      ensure_docker
      log "$(_t runner.building_image_os gitea-runner:latest Linux)"
      build_image linux/gitea gitea-runner:latest
      sock_args "$(_t runner.sock_missing_jobs)"
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      KV=("GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS")
      if [[ $EPHEMERAL -eq 1 ]]; then eph_docker gitea gitea-runner:latest GITEA_RUNNER_REGISTRATION_TOKEN "${KV[@]}" GITEA_RUNNER_EPHEMERAL=1
      elif (( ONCE )); then RS_RESTART=no docker_runner gitea-runner:latest "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN" GITEA_RUNNER_EPHEMERAL=1
      else docker_runner gitea-runner:latest "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN"; fi
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "$(_t runner.dir_not_found "$RUNNER_DIR")"
    if eph_teardown; then :
    elif [[ $(marker_get MODE) == docker ]]; then docker_remove
    else
      systemctl disable --now "$UNIT_NAME" 2>/dev/null || true; rm -f "$UNIT"; systemctl daemon-reload 2>/dev/null || true
    fi
    log "$(_t runner.runner_stopped_delete_gitea)"
    runner_purge
    ;;
  *) _t help.gitea_runner; echo; exit 1 ;;
esac
