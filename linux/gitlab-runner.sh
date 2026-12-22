#!/usr/bin/env bash
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

EXECUTOR=shell; IMAGE=alpine:latest; DOCKER_GROUP=0
runner_opt() { case $1 in
  --ephemeral) die "$(_t runner.gitlab_runner_has_no)" ;;
  --executor) EXECUTOR=$2; OPT_N=2 ;; --image) IMAGE=$2; OPT_N=2 ;;
  --docker-group) DOCKER_GROUP=1; OPT_N=1 ;;
esac; }
runner_init gitlab gitlab-runner "$@"
URL=${URL:-https://gitlab.com}
BIN=/usr/local/bin/gitlab-runner
SERVICE=${RUNNER_TAG:-gitlab-runner-$RUNNER_ID}

case $CMD in
  install)
    install_checks gitlab
    detect_arch; ensure_cmds curl git
    TAGS=$(runner_labels gitlab Linux "$MODE" ""); log_labels "$TAGS"
    TOKEN_GIVEN=${TOKEN:+1}
    RS_GITLAB_TAGS=$TAGS ensure_token gitlab
    setup_runner_user "$RUNNER_USER"
    prepare_dir; sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/config"
    log "$(_t runner.dir_user_mode "$RUNNER_DIR" "$RUNNER_USER" "$MODE")"
    export CI_SERVER_TOKEN=$TOKEN
    REG=(register --non-interactive --url "$URL" --executor "$EXECUTOR" --description "$NAME")
    [[ $EXECUTOR == docker ]] && REG+=(--docker-image "$IMAGE")
    gitlab_tag_args "$TOKEN" "$TAGS"; REG+=("${TAG_ARGS[@]}")
    if [[ $TOKEN == glrt-* && -n $TOKEN_GIVEN ]]; then
      warn "$(_t runner.glrt_token_was_created): $TAGS"
    fi
    if [[ $MODE == native ]]; then
      if [[ ! -x $BIN ]]; then
        log "$(_t runner.downloading_gl "$ARCH_GO")"
        local_tmp=$(mktemp); run curl -fsSL -o "$local_tmp" "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-linux-${ARCH_GO}"
        sha256_check "$local_tmp" "$(sums_lookup https://gitlab-runner-downloads.s3.amazonaws.com/latest/release.sha256 "binaries/gitlab-runner-linux-${ARCH_GO}")"
        install -m 0755 "$local_tmp" "$BIN"; rm -f "$local_tmp"; manifest_init all; MF_GROUP=runner manifest_add path "$BIN"
      fi
      if [[ $EXECUTOR == docker ]]; then
        if (( DOCKER_GROUP )); then grant_docker "$RUNNER_USER" "executor docker"
        else log "$(_t runner.no_docker_group_jobs)"; fi
      fi
      CFG=$RUNNER_DIR/config/config.toml
      log "$(_t runner.registering)"
      sudo --preserve-env=CI_SERVER_TOKEN -u "$RUNNER_USER" -H "$BIN" "${REG[@]}" --config "$CFG"
      "$BIN" install --service "$SERVICE" --user "$RUNNER_USER" --working-directory "$RUNNER_DIR" --config "$CFG" || warn "$(_t runner.service_exists)"
      "$BIN" start --service "$SERVICE" || "$BIN" restart --service "$SERVICE"
      write_marker native; log "$(_t runner.done_service "$SERVICE")"
    else
      ensure_docker
      log "$(_t runner.building_image_os "$GL_IMAGE" Linux)"
      build_image linux/gitlab "$GL_IMAGE"
      log "$(_t runner.registering_container)"
      run docker run --rm -e CI_SERVER_TOKEN -v "$RUNNER_DIR/config:/etc/gitlab-runner" "$GL_IMAGE" "${REG[@]}"
      DARGS=(-d --name "$CONTAINER" --restart unless-stopped -v "$RUNNER_DIR/config:/etc/gitlab-runner")
      SOCK_ARGS=(); [[ $EXECUTOR == docker ]] && sock_args "$(_t runner.sock_missing_executor)"
      DARGS+=("${SOCK_ARGS[@]}")
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      run docker run "${DARGS[@]}" "$GL_IMAGE"
      write_marker docker "$CONTAINER"; log "$(_t common.done_docker_logs "$CONTAINER")"
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "$(_t runner.dir_not_found "$RUNNER_DIR")"
    if [[ $(marker_get MODE) == docker ]]; then docker_remove -- gitlab-runner unregister --all-runners
    else
      CFG=$RUNNER_DIR/config/config.toml
      "$BIN" stop --service "$SERVICE" || true
      "$BIN" unregister --all-runners --config "$CFG" || { (( LOCAL )) || die "$(_t common.unregister_failed)"; warn "$(_t runner.could_not_remove_registration_2)"; }
      "$BIN" uninstall --service "$SERVICE" || true
    fi
    log "$(_t runner.runner_removed)"
    runner_purge
    ;;
  *) _t help.gitlab_runner; echo; exit 1 ;;
esac
