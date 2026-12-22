#!/usr/bin/env bash
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

GROUP=""; EPHEMERAL=0; ONCE=0; DOCKER_GROUP=0
runner_opt() { case $1 in
  --labels) LABELS=$2; OPT_N=2 ;; --group) GROUP=$2; OPT_N=2 ;;
  --app-id) export RUNNER_APP_ID=$2; OPT_N=2 ;; --app-key-file) export RUNNER_APP_KEY_FILE=$2; OPT_N=2 ;;
  --ephemeral) EPHEMERAL=1; OPT_N=1 ;; --once) EPHEMERAL=1; ONCE=1; OPT_N=1 ;; --docker-group) DOCKER_GROUP=1; OPT_N=1 ;;
esac; }
runner_init github runner "$@"
EPH_UNIT=${RUNNER_TAG:-github-runner-eph-$RUNNER_ID}

run_as() { sudo -u "$RUNNER_USER" -H --preserve-env=ACTIONS_RUNNER_INPUT_TOKEN bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$@"; }
svc_install() {
  if [[ -z ${RUNNER_TAG:-} ]]; then (cd "$RUNNER_DIR" && ./svc.sh install "$RUNNER_USER" && ./svc.sh start); return; fi
  local unit=$RUNNER_TAG.service
  install -m 0755 -o "$RUNNER_USER" "$RUNNER_DIR/bin/runsvc.sh" "$RUNNER_DIR/runsvc.sh"
  printf '%s\n' "$unit" > "$RUNNER_DIR/.service"; chown "$RUNNER_USER": "$RUNNER_DIR/.service"
  cat > "/etc/systemd/system/$unit" <<UNITEOF
[Unit]
Description=GitHub Actions Runner $RUNNER_TAG
After=network-online.target docker.service
Wants=network-online.target

[Service]
ExecStart=$RUNNER_DIR/runsvc.sh
User=$RUNNER_USER
WorkingDirectory=$RUNNER_DIR
KillMode=process
KillSignal=SIGTERM
TimeoutStopSec=5min

[Install]
WantedBy=multi-user.target
UNITEOF
  systemctl daemon-reload
  run systemctl enable --now "$unit"
  log "$(_t runner.service_installed "$RUNNER_TAG")"
}
svc_remove() {
  local unit=''
  [[ -f $RUNNER_DIR/.service ]] && unit=$(head -n1 "$RUNNER_DIR/.service")
  if [[ -n $unit && $unit != actions.runner.* && -f /etc/systemd/system/$unit ]]; then
    systemctl disable --now "$unit" || true
    rm -f "/etc/systemd/system/$unit" "$RUNNER_DIR/.service"; systemctl daemon-reload
  else
    (cd "$RUNNER_DIR" && { ./svc.sh stop || true; ./svc.sh uninstall || true; })
  fi
}
GH_RUNNER_VER=2.339.1
gh_runner_sha256() {
  case $1 in
    x64)   echo 54f810059f43463d2caf9d57fec2fc04fab8f57fd207c6d77be57ff7f07ba11f ;;
    arm64) echo e281e58381a03c67a5f4387b0323ac57c879e24872a46e14570b1ef0690f49d0 ;;
    *) return 1 ;;
  esac
}

case $CMD in
  install)
    install_checks github
    [[ -n $URL ]] || die "$(_t runner.need_url_or_repo)"
    reg_target github
    EPH_API=""
    if [[ $EPHEMERAL -eq 1 && $ONCE -eq 0 ]]; then
      eph_require
      if gh_app_set; then gh_app_mint github "$T_SERVER" "$T_PATH" || die "$RP_ERR"; EPH_API=app
      else EPH_API=$(forge_api_token github "$T_SERVER"); fi
      [[ -n $EPH_API ]] || warn "$(_t runner.re_registration_after_each)"
    fi
    detect_arch; ensure_cmds curl tar jq
    LABELS=$(runner_labels github Linux "$MODE" "$LABELS"); log_labels "$LABELS"
    [[ -n $EPH_API ]] || ensure_token github
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "$(_t runner.dir_user_mode_eph "$RUNNER_DIR" "$RUNNER_USER" "$MODE" "${EPH_API:+, ephemeral}")"
    EPH_KV=("RUNNER_API_TOKEN=$EPH_API" "T_SERVER=$T_SERVER" "T_PATH=$T_PATH" "R_NAME=$NAME")
    if [[ $EPH_API == app ]]; then
      EPH_KV=("RUNNER_APP_ID=$RUNNER_APP_ID" "RUNNER_APP_KEY=${RUNNER_APP_KEY:-$(cat -- "$RUNNER_APP_KEY_FILE")}" "T_SERVER=$T_SERVER" "T_PATH=$T_PATH" "R_NAME=$NAME")
    fi
    if [[ $MODE == native ]]; then
      if (( DOCKER_GROUP )); then grant_docker "$RUNNER_USER" "--docker-group"
      else log "$(_t runner.no_docker_group_jobs)"; fi
      if [[ ! -x $RUNNER_DIR/config.sh ]]; then
        VER=$GH_RUNNER_VER; SHA=$(gh_runner_sha256 "$ARCH_GH") || die "$(_t common.arch_unsupported "$(uname -m)")"
        log "$(_t runner.downloading_gh "$VER" "$ARCH_GH")"
        TGZ=$(mktemp); run curl -fsSL -o "$TGZ" "https://github.com/actions/runner/releases/download/v${VER}/actions-runner-linux-${ARCH_GH}-${VER}.tar.gz"
        sha256_check "$TGZ" "$SHA"; tar -xzf "$TGZ" -C "$RUNNER_DIR"; rm -f "$TGZ"
      fi
      chown -R "$RUNNER_USER": "$RUNNER_DIR"
      "$RUNNER_DIR/bin/installdependencies.sh" || warn "$(_t runner.installdeps_failed)"
      ARGS=(--unattended --replace --url "$URL" --name "$NAME")
      [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS"); [[ -n $GROUP ]] && ARGS+=(--runnergroup "$GROUP")
      [[ $EPHEMERAL -eq 1 ]] && ARGS+=(--ephemeral)
      if [[ -n $EPH_API ]]; then
        toolcache_env "$RUNNER_DIR/.env"
        eph_native github "cd $(printf '%q' "$RUNNER_DIR")
ACTIONS_RUNNER_INPUT_TOKEN=\$(<.reg-token); rm -f .reg-token; export ACTIONS_RUNNER_INPUT_TOKEN
./config.sh $(printf '%q ' "${ARGS[@]}")
unset ACTIONS_RUNNER_INPUT_TOKEN
exec ./run.sh" _work .runner .credentials .credentials_rsaparams
      else
        log "$(_t runner.registering)"
        ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh "${ARGS[@]}"
        toolcache_env "$RUNNER_DIR/.env"
        svc_install
        write_marker native; log "$(_t runner.done)"
      fi
    else
      ensure_docker
      log "$(_t runner.building_image_os "$GH_IMAGE" Linux)"
      build_image linux/github "$GH_IMAGE" --build-arg UID="$(id -u "$RUNNER_USER")" --build-arg GID="$(id -g "$RUNNER_USER")"
      sock_args --group-add
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      KV=("RUNNER_URL=$URL" "RUNNER_NAME=$NAME" "RUNNER_LABELS=$LABELS" "RUNNER_GROUP=$GROUP")
      if [[ -n $EPH_API ]]; then eph_docker github "$GH_IMAGE" RUNNER_TOKEN "${KV[@]}" RUNNER_EPHEMERAL=1
      else RS_RESTART=$( (( EPHEMERAL )) && echo no || echo unless-stopped ) docker_runner "$GH_IMAGE" "${KV[@]}" "RUNNER_TOKEN=$TOKEN" "RUNNER_EPHEMERAL=$EPHEMERAL"; fi
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "$(_t runner.dir_not_found "$RUNNER_DIR")"
    if eph_teardown; then
      if forge_delete_runner github "${T_SERVER:-}" "${T_PATH:-}" "${R_NAME:-$NAME}"; then log "$(_t runner.registration_removed)"
      else warn "$(_t runner.could_not_remove_registration)"; fi
    else
      if [[ -z $TOKEN ]]; then
        if [[ -z $URL && -f $RUNNER_DIR/.runner ]]; then
          URL=$(sed '1s/^\xEF\xBB\xBF//' "$RUNNER_DIR/.runner" | jq -r '.gitHubUrl // empty' 2>/dev/null) || URL=''
          (( NAME_GIVEN )) || NAME=$(sed '1s/^\xEF\xBB\xBF//' "$RUNNER_DIR/.runner" | jq -r '.agentName // empty' 2>/dev/null) || true
          [[ -n $NAME ]] || NAME=$(hostname)
        fi
        reg_target github
        if [[ -n $T_PATH && -n $(forge_auth_kind github "$T_SERVER") ]]; then TOKEN=$(forge_reg_token github "$T_SERVER" "$T_PATH" "$NAME" remove-token) || true; fi
        if [[ -z $TOKEN ]]; then
          (( LOCAL )) || die "$(_t runner.need_token_remove_token)"
          warn "$(_t runner.no_remove_token_runner)"
        fi
      fi
      if [[ $(marker_get MODE) == docker ]]; then
        if [[ -n $TOKEN ]]; then ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN docker_remove -e ACTIONS_RUNNER_INPUT_TOKEN -- ./config.sh remove
        else docker_remove; fi
      else
        cd "$RUNNER_DIR" || die "$(_t runner.no_dir "$RUNNER_DIR")"; svc_remove
        if [[ -n $TOKEN ]]; then ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh remove || { (( LOCAL )) || die "$(_t runner.config_sh_remove_failed)"; warn "$(_t runner.could_not_remove_registration_2)"; }; fi
        cd /
      fi
    fi
    log "$(_t runner.runner_removed)"
    runner_purge
    ;;
  *) _t help.github_runner; echo; exit 1 ;;
esac
