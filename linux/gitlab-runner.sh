#!/usr/bin/env bash
# GitLab Runner: нативно (systemd) или в Docker-контейнере.
#
#   sudo ./gitlab-runner.sh install (--repo ССЫЛКА|group/project | --url https://gitlab.example.com) [--token glrt-XXXX] \
#        [--mode native|docker] [--user gitlab-runner] [--dir PATH | --folder NAME] \
#        [--executor shell|docker] [--image alpine:latest] [--name NAME] [--docker-socket]
#   sudo ./gitlab-runner.sh remove [--purge] [--local] [--user ..] [--dir PATH | --folder NAME]
#
# Каталог: по умолчанию ~/runner; --folder NAME => ~/git-runner/NAME/gitlab; Docker-файлы — в подпапке docker.
# В нём хранятся config/config.toml и (в нативном режиме) каталог сборок.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# Токен (glrt-...) можно передать через RUNNER_TOKEN; в регистрацию он уходит через окружение (CI_SERVER_TOKEN), а не аргументом.
# --repo: ссылка или group/project; из неё — сервер, имя и папка ~/git-runner/<group-project>/gitlab. Без токена раннер
#   создаётся через API (RUNNER_API_TOKEN: личный токен (PAT) со scope create_runner, роль Maintainer) и получает свой токен self-hosted раннера (glrt-...).
# Одноразового режима у GitLab Runner нет: чистую среду на каждое задание даёт executor docker (новый контейнер на задание).
# --docker-socket: в Docker-режиме с executor docker пробросить /var/run/docker.sock в контейнер (даёт контейнеру права root на хосте; по умолчанию выключено).
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=https://gitlab.com; TOKEN=${RUNNER_TOKEN:-}; EXECUTOR=shell; IMAGE=alpine:latest; NAME=$(hostname)
RUNNER_USER=gitlab-runner; OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; MODE=native; SOCK=0; REPO=""; NAME_GIVEN=0; URL_GIVEN=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; URL_GIVEN=1; shift 2 ;; --token) TOKEN=$2; shift 2 ;; --repo) REPO=$2; shift 2 ;;
  --ephemeral) die "$(_l "У GitLab Runner нет одноразового режима: для чистой среды на каждое задание используйте --executor docker" "GitLab Runner has no ephemeral mode: use --executor docker for a clean environment per job")" ;;
  --executor) EXECUTOR=$2; shift 2 ;; --image) IMAGE=$2; shift 2 ;;
  --name) NAME=$2; NAME_GIVEN=1; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;;
  --mode) MODE=$2; shift 2 ;; --docker-socket) SOCK=1; shift ;;
  --purge) PURGE=1; shift ;; --local) LOCAL=1; shift ;; --no-space-check) NO_SPACE_CHECK=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
apply_repo gitlab
resolve_runner_dir gitlab
BIN=/usr/local/bin/gitlab-runner
SERVICE="gitlab-runner-$RUNNER_ID"
CONTAINER="gitlab-runner-$(sanitize "$NAME")"
GL_IMAGE=gitlab/gitlab-runner:latest

case $CMD in
  install)
    check_exists
    check_platform "$MODE"
    runner_space_check gitlab
    detect_arch; ensure_cmds curl git
    TAGS=$(runner_labels gitlab Linux "$MODE" ""); log_labels "$TAGS"   # обязательные теги GitLab
    TOKEN_GIVEN=${TOKEN:+1}
    RS_GITLAB_TAGS=$TAGS ensure_token gitlab   # раннер, созданный через API, сразу получает теги (tag_list)
    setup_runner_user "$RUNNER_USER"
    prepare_dir; sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/config"
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE)"
    export CI_SERVER_TOKEN=$TOKEN   # токен — через окружение, чтобы не светился в списке процессов
    REG=(register --non-interactive --url "$URL" --executor "$EXECUTOR" --description "$NAME")
    [[ $EXECUTOR == docker ]] && REG+=(--docker-image "$IMAGE")
    gitlab_tag_args "$TOKEN" "$TAGS"; REG+=("${TAG_ARGS[@]}")   # старый токен регистрации: теги и задания без тегов
    if [[ $TOKEN == glrt-* && -n $TOKEN_GIVEN ]]; then   # токен glrt-… создан в веб-интерфейсе: теги задаются только там
      warn "$(_l "Токен glrt-... создан в GitLab заранее: GitLab не принимает теги при регистрации. Добавьте их в настройках раннера в GitLab" "The glrt-... token was created in GitLab beforehand: GitLab does not accept tags at registration. Add them in the runner settings in GitLab"): $TAGS"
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
      if [[ $EXECUTOR == docker ]]; then
        if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then DARGS+=(-v /var/run/docker.sock:/var/run/docker.sock)
        else warn "docker.sock не проброшен (нужен флаг --docker-socket): executor docker не сможет запускать задания"; fi
      fi
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      run docker run "${DARGS[@]}" "$GL_IMAGE"
      write_marker docker "$CONTAINER"; log "Готово: docker logs -f $CONTAINER"
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    if [[ $(marker_get MODE) == docker ]]; then
      C=$(marker_get CONTAINER)
      if docker_ready; then
        docker exec "$C" gitlab-runner unregister --all-runners || warn "Не удалось снять регистрацию"
        docker rm -f "$C" || true
      else warn "Docker не установлен или не запущен: контейнер $C не остановлен, регистрацию удалите вручную в веб-интерфейсе"; fi
    else
      CFG=$RUNNER_DIR/config/config.toml
      "$BIN" stop --service "$SERVICE" || true
      "$BIN" unregister --all-runners --config "$CFG" || true
      "$BIN" uninstall --service "$SERVICE" || true
    fi
    log "$(_l "Раннер удалён" "Runner removed")"
    runner_purge
    ;;
  *) sed -n '2,12p' "$0"; exit 1 ;;
esac
