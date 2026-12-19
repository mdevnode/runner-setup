#!/usr/bin/env bash
# GitLab Runner: нативно (systemd) или в Docker-контейнере.
#
#   sudo ./gitlab-runner.sh install (--repo ССЫЛКА|group/project | --url https://gitlab.example.com) [--token glrt-XXXX] \
#        [--mode native|docker] [--user gitlab-runner] [--dir PATH | --folder NAME] [--number N] \
#        [--executor shell|docker] [--image alpine:latest] [--name NAME] [--docker-socket]
#   sudo ./gitlab-runner.sh remove [--purge] [--local] [--user ..] [--dir PATH | --folder NAME]
#
# Имя контейнера и служб: <площадка>.repo.<владелец>.<репозиторий>-N (организация: .org.<орг>.<группа>-N); N — общий номер раннера на машине (тот же, что у папки), --number N — свой. По ссылке имя раннера на площадке — <имя машины>-N.
# Каталог: по умолчанию ~/git-runner/repos.<владелец>/N (организация — orgs.<орг>/N), N — общий номер раннера (первый свободный, --number N — свой); --folder NAME => старое ~/git-runner/NAME/gitlab; Docker-файлы — в подпапке docker.
# В нём хранятся config/config.toml и (в нативном режиме) каталог сборок.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# Токен (glrt-...) можно передать через RUNNER_TOKEN; в регистрацию он уходит через окружение (CI_SERVER_TOKEN), а не аргументом.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

EXECUTOR=shell; IMAGE=alpine:latest
runner_opt() { case $1 in
  --ephemeral) die "$(_t runner.gitlab_runner_has_no)" ;;
  --executor) EXECUTOR=$2; OPT_N=2 ;; --image) IMAGE=$2; OPT_N=2 ;;
esac; }
runner_init gitlab gitlab-runner "$@"
URL=${URL:-https://gitlab.com}
BIN=/usr/local/bin/gitlab-runner
SERVICE=${RUNNER_TAG:-gitlab-runner-$RUNNER_ID}
GL_IMAGE=gitlab/gitlab-runner:latest

case $CMD in
  install)
    install_checks gitlab
    detect_arch; ensure_cmds curl git
    TAGS=$(runner_labels gitlab Linux "$MODE" ""); log_labels "$TAGS"
    TOKEN_GIVEN=${TOKEN:+1}
    RS_GITLAB_TAGS=$TAGS ensure_token gitlab
    setup_runner_user "$RUNNER_USER"
    prepare_dir; sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/config"
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE)"
    export CI_SERVER_TOKEN=$TOKEN
    REG=(register --non-interactive --url "$URL" --executor "$EXECUTOR" --description "$NAME")
    [[ $EXECUTOR == docker ]] && REG+=(--docker-image "$IMAGE")
    gitlab_tag_args "$TOKEN" "$TAGS"; REG+=("${TAG_ARGS[@]}")
    if [[ $TOKEN == glrt-* && -n $TOKEN_GIVEN ]]; then
      warn "$(_t runner.glrt_token_was_created): $TAGS"
    fi
    if [[ $MODE == native ]]; then
      if [[ ! -x $BIN ]]; then
        log "Скачиваю gitlab-runner ($ARCH_GO)"
        local_tmp=$(mktemp); run curl -fsSL -o "$local_tmp" "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-linux-${ARCH_GO}"
        sha256_check "$local_tmp" "$(sums_lookup https://gitlab-runner-downloads.s3.amazonaws.com/latest/release.sha256 "binaries/gitlab-runner-linux-${ARCH_GO}")"
        install -m 0755 "$local_tmp" "$BIN"; rm -f "$local_tmp"; manifest_init all; MF_GROUP=runner manifest_add path "$BIN"
      fi
      [[ $EXECUTOR == docker ]] && grant_docker "$RUNNER_USER" "executor docker"
      CFG=$RUNNER_DIR/config/config.toml
      log "Регистрирую раннер"
      sudo --preserve-env=CI_SERVER_TOKEN -u "$RUNNER_USER" -H "$BIN" "${REG[@]}" --config "$CFG"
      "$BIN" install --service "$SERVICE" --user "$RUNNER_USER" --working-directory "$RUNNER_DIR" --config "$CFG" || warn "Сервис уже установлен"
      "$BIN" start --service "$SERVICE" || "$BIN" restart --service "$SERVICE"
      write_marker native; log "Готово: сервис $SERVICE"
    else
      ensure_docker
      log "Регистрирую раннер в контейнере"
      run docker run --rm -e CI_SERVER_TOKEN -v "$RUNNER_DIR/config:/etc/gitlab-runner" "$GL_IMAGE" "${REG[@]}"
      DARGS=(-d --name "$CONTAINER" --restart unless-stopped -v "$RUNNER_DIR/config:/etc/gitlab-runner")
      SOCK_ARGS=(); [[ $EXECUTOR == docker ]] && sock_args "docker.sock не проброшен (нужен флаг --docker-socket): executor docker не сможет запускать задания"
      DARGS+=("${SOCK_ARGS[@]}")
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      run docker run "${DARGS[@]}" "$GL_IMAGE"
      write_marker docker "$CONTAINER"; log "Готово: docker logs -f $CONTAINER"
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    if [[ $(marker_get MODE) == docker ]]; then docker_remove -- gitlab-runner unregister --all-runners
    else
      CFG=$RUNNER_DIR/config/config.toml
      "$BIN" stop --service "$SERVICE" || true
      "$BIN" unregister --all-runners --config "$CFG" || true
      "$BIN" uninstall --service "$SERVICE" || true
    fi
    log "$(_t runner.runner_removed)"
    runner_purge
    ;;
  *) sed -n '2,12p' "$0"; exit 1 ;;
esac
