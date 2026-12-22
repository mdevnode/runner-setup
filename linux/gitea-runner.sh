#!/usr/bin/env bash
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

EPHEMERAL=0; ONCE=0; DOCKER_GROUP=0
runner_opt() { case $1 in --labels) LABELS=$2; OPT_N=2 ;; --ephemeral) EPHEMERAL=1; OPT_N=1 ;; --once) ONCE=1; OPT_N=1 ;; --docker-group) DOCKER_GROUP=1; OPT_N=1 ;; esac; }
runner_init gitea act_runner "$@"
(( ONCE )) && EPHEMERAL=0
ACT_VER=6.2.1
act_sha256() {
  case $1 in
    amd64) echo 86e379c4b012f747c764a1e675e53dde6f6b9cccd728d570296f30287b71064e ;;
    arm64) echo d3da600a01553fb0cd26b9ff78768e7bf0d25e546d91a2c00a26964bf0b4a757 ;;
    *) return 1 ;;
  esac
}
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
        SHA=$(act_sha256 "$ARCH_GO") || die "$(_t common.arch_unsupported "$(uname -m)")"
        TMPB=$(mktemp); run curl -fsSL -o "$TMPB" "https://dl.gitea.com/act_runner/${ACT_VER}/gitea-runner-${ACT_VER}-linux-${ARCH_GO}"
        sha256_check "$TMPB" "$SHA"; install -m 0755 "$TMPB" "$BIN"; rm -f "$TMPB"
        manifest_init all; MF_GROUP=runner manifest_add path "$BIN"
      fi
      if [[ $LABELS == *docker://* ]]; then
        if (( DOCKER_GROUP )); then grant_docker "$RUNNER_USER" "$(_t runner.docker_labels)"
        else log "$(_t runner.no_docker_group_jobs)"; fi
      else log "$(_t runner.no_docker_labels_docker)"; fi
      sudo -u "$RUNNER_USER" -H bash -c 'cd "$1" && exec "$2" generate-config > config.yaml' _ "$RUNNER_DIR" "$BIN"
      act_config_clear_labels "$RUNNER_DIR/config.yaml"
      ARGS=(register --no-interactive --instance "$URL" --name "$NAME" --labels "$LABELS")
      (( ONCE )) && ARGS+=(--ephemeral)
      if [[ $EPHEMERAL -eq 1 ]]; then
        eph_native gitea "cd $(printf '%q' "$RUNNER_DIR")
t=\$(<.reg-token); rm -f .reg-token; export GITEA_RUNNER_REGISTRATION_TOKEN=\"\$t\"
$(printf '%q ' "$BIN" "${ARGS[@]}") --ephemeral --config config.yaml
unset t GITEA_RUNNER_REGISTRATION_TOKEN
exec $(printf '%q' "$BIN") daemon --config config.yaml" .runner
      else
      log "$(_t runner.registering)"
      log "\$ GITEA_RUNNER_REGISTRATION_TOKEN=*** act_runner $(mask_cmd "${ARGS[@]}") --config config.yaml"
      GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN sudo -u "$RUNNER_USER" --preserve-env=GITEA_RUNNER_REGISTRATION_TOKEN -H bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$BIN" "${ARGS[@]}" --config config.yaml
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
      log "$(_t runner.building_image_os "$GITEA_IMAGE" Linux)"
      build_image linux/gitea "$GITEA_IMAGE"
      sock_args "$(_t runner.sock_missing_jobs)"
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      KV=("GITEA_INSTANCE_URL=$URL" "GITEA_RUNNER_NAME=$NAME" "GITEA_RUNNER_LABELS=$LABELS")
      if [[ $EPHEMERAL -eq 1 ]]; then eph_docker gitea "$GITEA_IMAGE" GITEA_RUNNER_REGISTRATION_TOKEN "${KV[@]}" GITEA_RUNNER_EPHEMERAL=1
      elif (( ONCE )); then RS_RESTART=no docker_runner "$GITEA_IMAGE" "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN" GITEA_RUNNER_EPHEMERAL=1
      else docker_runner "$GITEA_IMAGE" "${KV[@]}" "GITEA_RUNNER_REGISTRATION_TOKEN=$TOKEN"; fi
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
