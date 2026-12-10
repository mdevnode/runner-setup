#!/usr/bin/env bash
# GitHub Actions self-hosted runner: нативно (systemd) или в Docker-контейнере.
#
#   sudo ./github-runner.sh install --url https://github.com/OWNER[/REPO] --token TOKEN \
#        [--mode native|docker] [--user runner] [--dir PATH | --folder NAME] \
#        [--name NAME] [--labels a,b] [--group G] [--ephemeral] [--docker-socket]
#   sudo ./github-runner.sh remove --token REMOVE_TOKEN [--user ..] [--dir PATH | --folder NAME]
#
# Каталог: по умолчанию ~/runner; --folder NAME => ~/git-runner/NAME/github; Docker-файлы — в подпапке docker.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# Токен можно передать через RUNNER_TOKEN. --docker-socket пробрасывает docker.sock в контейнер.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; GROUP=""
RUNNER_USER=runner; OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; EPHEMERAL=0; MODE=native; SOCK=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;;   --token) TOKEN=$2; shift 2 ;;
  --name) NAME=$2; shift 2 ;; --labels) LABELS=$2; shift 2 ;;
  --group) GROUP=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;;
  --mode) MODE=$2; shift 2 ;; --ephemeral) EPHEMERAL=1; shift ;;
  --docker-socket) SOCK=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
[[ -n $TOKEN ]] || die "Нужен --token (или RUNNER_TOKEN)"
resolve_runner_dir github
CONTAINER="github-runner-$(sanitize "$NAME")"

# Выполнить команду от имени пользователя раннера в $RUNNER_DIR. Аргументы передаются как есть (без eval),
# токен — только через окружение ACTIONS_RUNNER_INPUT_TOKEN, чтобы не попадать в ps и журнал sudo.
run_as() { sudo -u "$RUNNER_USER" -H --preserve-env=ACTIONS_RUNNER_INPUT_TOKEN bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$@"; }
latest_ver() {
  local v; v=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r .tag_name | sed 's/^v//')
  [[ -n $v && $v != null ]] || die "Не удалось получить версию actions/runner"; echo "$v"
}

case $CMD in
  install)
    check_exists
    check_platform "$MODE"
    [[ -n $URL ]] || die "Нужен --url"
    detect_arch; ensure_cmds curl tar jq
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE)"
    if [[ $MODE == native ]]; then
      grant_docker "$RUNNER_USER"
      if [[ ! -x $RUNNER_DIR/config.sh ]]; then
        VER=$(latest_ver); log "Скачиваю runner $VER ($ARCH_GH)"
        run_sh "curl -fsSL 'https://github.com/actions/runner/releases/download/v${VER}/actions-runner-linux-${ARCH_GH}-${VER}.tar.gz' | tar xz -C '$RUNNER_DIR'"
      fi
      chown -R "$RUNNER_USER": "$RUNNER_DIR"
      "$RUNNER_DIR/bin/installdependencies.sh" || warn "installdependencies.sh завершился с ошибкой"
      ARGS=(--unattended --replace --url "$URL" --name "$NAME")
      [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS"); [[ -n $GROUP ]] && ARGS+=(--runnergroup "$GROUP")
      [[ $EPHEMERAL -eq 1 ]] && ARGS+=(--ephemeral)
      log "Регистрирую раннер"
      ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh "${ARGS[@]}"
      toolcache_env "$RUNNER_DIR/.env"
      (cd "$RUNNER_DIR" && ./svc.sh install "$RUNNER_USER" && ./svc.sh start)
      write_marker native
      log "Готово"
    else
      ensure_docker; VER=$(latest_ver)
      log "Собираю образ gh-runner:$VER"
      sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/build"
      cp "$DIR/../docker/github-runner/"{Dockerfile,entrypoint.sh} "$RUNNER_DIR/build/"; chown -R "$RUNNER_USER": "$RUNNER_DIR/build"
      run docker build -t "gh-runner:$VER" --build-arg RUNNER_VERSION="$VER" --build-arg ARCH="$ARCH_GH" \
        --build-arg UID="$(id -u "$RUNNER_USER")" --build-arg GID="$(id -g "$RUNNER_USER")" "$RUNNER_DIR/build"
      sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/data"
      write_envfile "$RUNNER_DIR/.env" "RUNNER_URL=$URL" "RUNNER_TOKEN=$TOKEN" "RUNNER_NAME=$NAME" \
        "RUNNER_LABELS=$LABELS" "RUNNER_GROUP=$GROUP" "RUNNER_EPHEMERAL=$EPHEMERAL"
      DARGS=(-d --name "$CONTAINER" --restart unless-stopped --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data")
      if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then
        DARGS+=(-v /var/run/docker.sock:/var/run/docker.sock --group-add "$(stat -c %g /var/run/docker.sock)")
      fi
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      run docker run "${DARGS[@]}" "gh-runner:$VER"
      write_marker docker "$CONTAINER"
      log "Готово: docker logs -f $CONTAINER"
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    if [[ $(marker_get MODE) == docker ]]; then
      C=$(marker_get CONTAINER)
      if docker_ready; then
        ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN docker exec -e ACTIONS_RUNNER_INPUT_TOKEN -w /actions-runner "$C" ./config.sh remove || warn "Не удалось снять регистрацию"
        docker rm -f "$C" || true
      else warn "Docker не установлен или не запущен: контейнер $C не остановлен, регистрацию удалите вручную в веб-интерфейсе"; fi
    else
      cd "$RUNNER_DIR"; ./svc.sh stop || true; ./svc.sh uninstall || true
      ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh remove
    fi
    log "Раннер удалён (каталог $RUNNER_DIR оставлен)"
    ;;
  *) sed -n '2,11p' "$0"; exit 1 ;;
esac
