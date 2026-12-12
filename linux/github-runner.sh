#!/usr/bin/env bash
# GitHub Actions self-hosted runner: нативно (systemd) или в Docker-контейнере.
#
#   sudo ./github-runner.sh install (--repo OWNER/REPO|ССЫЛКА | --url https://github.com/OWNER[/REPO]) [--token TOKEN] \
#        [--mode native|docker] [--user runner] [--dir PATH | --folder NAME] \
#        [--name NAME] [--labels a,b] [--group G] [--ephemeral] [--docker-socket] [--docker-group]
#   sudo ./github-runner.sh remove [--purge] [--local] [--token REMOVE_TOKEN] [--user ..] [--dir PATH | --folder NAME]
#
# --repo: ссылка или owner/repo; из неё — URL регистрации, имя раннера и папка ~/git-runner/<owner-repo>/github.
# Каталог: по умолчанию ~/runner; --folder NAME => ~/git-runner/NAME/github; Docker-файлы — в подпапке docker.
# Пароль пользователя (необязателен): RUNNER_USER_PASSWORD или --password-file ФАЙЛ (0600), не аргументом.
# Токен: RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: PAT с правом Administration: write) или gh (gh auth login).
# --ephemeral: одно задание на регистрацию; служба systemd регистрирует раннер заново перед каждым заданием
#   (нужен личный токен (PAT) или вход gh; в Docker-режиме каждый раз — новый контейнер). --docker-socket пробрасывает docker.sock.
# --user: по умолчанию отдельный пользователь runner без sudo и без группы docker (создаётся, если его нет); root и
#   пользователи из групп sudo/docker работают, но с предупреждением (полный доступ к хосту).
# --docker-group (нативный режим): добавить пользователя в группу docker — нужно для заданий с container:/services: и
#   docker-actions, но доступ к docker-сокету равен root на хосте. По умолчанию выключено.
# remove --purge: удалить и каталог раннера; --local: без remove-токена только остановить и удалить службу локально
#   (регистрацию тогда удалите в Settings → Actions → Runners).
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
URL=""; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); LABELS=""; GROUP=""
RUNNER_USER=runner; OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; EPHEMERAL=0; MODE=native; SOCK=0; REPO=""; NAME_GIVEN=0; DOCKER_GROUP=0
while [[ $# -gt 0 ]]; do case $1 in
  --url) URL=$2; shift 2 ;;   --token) TOKEN=$2; shift 2 ;;   --repo) REPO=$2; shift 2 ;;
  --name) NAME=$2; NAME_GIVEN=1; shift 2 ;; --labels) LABELS=$2; shift 2 ;;
  --group) GROUP=$2; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
  --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
  --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;;
  --mode) MODE=$2; shift 2 ;; --ephemeral) EPHEMERAL=1; shift ;;
  --docker-socket) SOCK=1; shift ;; --docker-group) DOCKER_GROUP=1; shift ;;
  --purge) PURGE=1; shift ;; --local) LOCAL=1; shift ;; --no-space-check) NO_SPACE_CHECK=1; shift ;;
  *) die "Неизвестный аргумент: $1" ;;
esac; done
[[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
apply_repo github
resolve_runner_dir github
CONTAINER="github-runner-$(sanitize "$NAME")"
EPH_UNIT="github-runner-eph-$RUNNER_ID"

# Выполнить команду от имени пользователя раннера в $RUNNER_DIR. Аргументы передаются как есть (без eval),
# токен — только через окружение ACTIONS_RUNNER_INPUT_TOKEN, чтобы не попадать в ps и журнал sudo.
# От root config.sh/run.sh работают только с RUNNER_ALLOW_RUNASROOT=1 (раннер от root — с предупреждением check_user_rights).
[[ $RUNNER_USER == root ]] && export RUNNER_ALLOW_RUNASROOT=1
run_as() { sudo -u "$RUNNER_USER" -H --preserve-env=ACTIONS_RUNNER_INPUT_TOKEN,RUNNER_ALLOW_RUNASROOT bash -c 'cd "$1" && shift && exec "$@"' _ "$RUNNER_DIR" "$@"; }
latest_ver() {
  local v; v=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r .tag_name | sed 's/^v//')
  [[ -n $v && $v != null ]] || die "Не удалось получить версию actions/runner"; echo "$v"
}

case $CMD in
  install)
    check_exists
    check_platform "$MODE"
    runner_space_check github
    [[ -n $URL ]] || die "Нужен --url или --repo"
    reg_target github
    EPH_API=""
    if [[ $EPHEMERAL -eq 1 ]]; then
      eph_require
      EPH_API=$(forge_api_token github "$T_SERVER")
      [[ -n $EPH_API ]] || warn "$(_l "Для перерегистрации после каждого задания нужен личный токен (PAT; RUNNER_API_TOKEN) или вход gh. Без него раннер выполнит одно задание и снимется с регистрации." "Re-registration after each job needs a personal access token (PAT; RUNNER_API_TOKEN) or a gh login. Without it the runner takes one job and unregisters.")"
    fi
    detect_arch; ensure_cmds curl tar jq
    LABELS=$(runner_labels github Linux "$MODE" "$LABELS"); log_labels "$LABELS"   # обязательные метки + свои
    [[ -n $EPH_API ]] || ensure_token github
    setup_runner_user "$RUNNER_USER"
    prepare_dir
    log "Каталог раннера: $RUNNER_DIR (пользователь $RUNNER_USER, режим $MODE${EPH_API:+, ephemeral})"
    # Секреты одноразовой службы: личный токен (PAT; свежий токен self-hosted раннера берётся перед каждым запуском)
    EPH_KV=("RUNNER_API_TOKEN=$EPH_API" "T_SERVER=$T_SERVER" "T_PATH=$T_PATH" "R_NAME=$NAME")
    if [[ $MODE == native ]]; then
      if (( DOCKER_GROUP )); then grant_docker "$RUNNER_USER" "--docker-group"
      else log "$(_l "Группа docker не выдана: задания с container:/services: и docker-actions требуют --docker-group" "No docker group: jobs with container:/services: and docker actions need --docker-group")"; fi
      if [[ ! -x $RUNNER_DIR/config.sh ]]; then
        VER=$(latest_ver); log "Скачиваю runner $VER ($ARCH_GH)"
        run_sh "curl -fsSL 'https://github.com/actions/runner/releases/download/v${VER}/actions-runner-linux-${ARCH_GH}-${VER}.tar.gz' | tar -xz -C '$RUNNER_DIR'"
      fi
      chown -R "$RUNNER_USER": "$RUNNER_DIR"
      "$RUNNER_DIR/bin/installdependencies.sh" || warn "installdependencies.sh завершился с ошибкой"
      ARGS=(--unattended --replace --url "$URL" --name "$NAME")
      [[ -n $LABELS ]] && ARGS+=(--labels "$LABELS"); [[ -n $GROUP ]] && ARGS+=(--runnergroup "$GROUP")
      [[ $EPHEMERAL -eq 1 ]] && ARGS+=(--ephemeral)
      if [[ -n $EPH_API ]]; then
        log "$(_l "Одноразовый раннер: служба $EPH_UNIT регистрирует его перед каждым заданием" "Ephemeral runner: service $EPH_UNIT registers it before each job")"
        # pre (root): свежий токен → .reg-token (0600, владелец — пользователь раннера); старую регистрацию и _work — убрать
        PRE="cd $(printf '%q' "$RUNNER_DIR")
rm -rf _work .runner .credentials .credentials_rsaparams
t=\$(forge_reg_token github \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s' \"\$t\" > .reg-token ); chown $(printf '%q' "$RUNNER_USER"): .reg-token"
        BODY="cd $(printf '%q' "$RUNNER_DIR")${RUNNER_ALLOW_RUNASROOT:+
export RUNNER_ALLOW_RUNASROOT=1}
ACTIONS_RUNNER_INPUT_TOKEN=\$(<.reg-token); rm -f .reg-token; export ACTIONS_RUNNER_INPUT_TOKEN
./config.sh $(printf '%q ' "${ARGS[@]}")
unset ACTIONS_RUNNER_INPUT_TOKEN
exec ./run.sh"
        toolcache_env "$RUNNER_DIR/.env"   # run.sh читает .env: кэш инструментов для setup-*
        eph_install "$EPH_UNIT" "$RUNNER_USER" "$RUNNER_DIR" "$PRE" "$BODY" "${EPH_KV[@]}"
        write_marker native "" "$EPH_UNIT"
      else
        log "Регистрирую раннер"
        ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh "${ARGS[@]}"
        toolcache_env "$RUNNER_DIR/.env"
        (cd "$RUNNER_DIR" && ./svc.sh install "$RUNNER_USER" && ./svc.sh start)
        write_marker native
      fi
      log "Готово"
    else
      ensure_docker; VER=$(latest_ver)
      log "Собираю образ gh-runner:$VER"
      sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/build"
      cp "$DIR/../docker/github-runner/"{Dockerfile,entrypoint.sh} "$RUNNER_DIR/build/"; chown -R "$RUNNER_USER": "$RUNNER_DIR/build"
      run docker build -t "gh-runner:$VER" --build-arg RUNNER_VERSION="$VER" --build-arg ARCH="$ARCH_GH" \
        --build-arg UID="$(id -u "$RUNNER_USER")" --build-arg GID="$(id -g "$RUNNER_USER")" "$RUNNER_DIR/build"
      SOCK_ARGS=()
      if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then
        SOCK_ARGS=(-v /var/run/docker.sock:/var/run/docker.sock --group-add "$(stat -c %g /var/run/docker.sock)")
      fi
      docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
      if [[ -n $EPH_API ]]; then
        # Каждое задание — новый контейнер (docker run --rm) с новой регистрацией; кэша между заданиями нет
        log "$(_l "Одноразовый раннер: служба $EPH_UNIT запускает новый контейнер на каждое задание" "Ephemeral runner: service $EPH_UNIT starts a new container for each job")"
        PRE="docker rm -f $(printf '%q' "$CONTAINER") >/dev/null 2>&1 || true
t=\$(forge_reg_token github \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s\\n' $(printf '%q ' "RUNNER_URL=$URL" "RUNNER_NAME=$NAME" "RUNNER_LABELS=$LABELS" "RUNNER_GROUP=$GROUP" "RUNNER_EPHEMERAL=1") \"RUNNER_TOKEN=\$t\" > $(printf '%q' "$RUNNER_DIR/.env") )"
        BODY="exec docker run --rm --name $(printf '%q ' "$CONTAINER" --env-file "$RUNNER_DIR/.env" "${SOCK_ARGS[@]}" "gh-runner:$VER")"
        eph_install "$EPH_UNIT" "" "$RUNNER_DIR" "$PRE" "$BODY" "${EPH_KV[@]}"
        write_marker docker "$CONTAINER" "$EPH_UNIT"
        log "Готово: journalctl -u $EPH_UNIT -f"
      else
        sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/data"
        write_envfile "$RUNNER_DIR/.env" "RUNNER_URL=$URL" "RUNNER_TOKEN=$TOKEN" "RUNNER_NAME=$NAME" \
          "RUNNER_LABELS=$LABELS" "RUNNER_GROUP=$GROUP" "RUNNER_EPHEMERAL=$EPHEMERAL"
        DARGS=(-d --name "$CONTAINER" --restart unless-stopped --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data" "${SOCK_ARGS[@]}")
        run docker run "${DARGS[@]}" "gh-runner:$VER"
        write_marker docker "$CONTAINER"
        log "Готово: docker logs -f $CONTAINER"
      fi
    fi
    ;;
  remove)
    [[ -d $RUNNER_DIR ]] || die "Каталог $RUNNER_DIR не найден"
    EU=$(marker_get EPHEMERAL)
    if [[ -n $EU ]]; then
      # Одноразовый: остановить службу и снять текущую (ожидающую задание) регистрацию через API
      eph_load_env "$EU"; eph_remove "$EU"
      C=$(marker_get CONTAINER); [[ -n $C ]] && docker rm -f "$C" >/dev/null 2>&1 || true
      if forge_delete_runner github "${T_SERVER:-}" "${T_PATH:-}" "${R_NAME:-$NAME}"; then log "$(_l "Регистрация снята" "Registration removed")"
      else warn "$(_l "Регистрацию не удалось снять через API: удалите раннер в Settings -> Actions -> Runners (одноразовые офлайн-раннеры GitHub удаляет сам через сутки)" "Could not remove the registration via the API: delete the runner in Settings -> Actions -> Runners (GitHub removes offline ephemeral runners itself after a day)")"; fi
    else
    if [[ -z $TOKEN ]]; then   # remove-токен: задан или через API / gh
      if [[ -z $URL && -f $RUNNER_DIR/.runner ]]; then   # адрес и имя — из регистрации раннера
        URL=$(sed '1s/^\xEF\xBB\xBF//' "$RUNNER_DIR/.runner" | jq -r '.gitHubUrl // empty' 2>/dev/null) || URL=''
        (( NAME_GIVEN )) || NAME=$(sed '1s/^\xEF\xBB\xBF//' "$RUNNER_DIR/.runner" | jq -r '.agentName // empty' 2>/dev/null) || true
        [[ -n $NAME ]] || NAME=$(hostname)
      fi
      reg_target github
      if [[ -n $T_PATH && -n $(forge_auth_kind github "$T_SERVER") ]]; then TOKEN=$(forge_reg_token github "$T_SERVER" "$T_PATH" "$NAME" remove-token) || true; fi
      if [[ -z $TOKEN ]]; then
        (( LOCAL )) || die "$(_l "Нужен --token (remove-токен) или --url/--repo с личным токеном (PAT) / входом gh (или --local: удалить только на этой машине)" "Need --token (remove token) or --url/--repo with a personal access token (PAT) / gh login (or --local: remove on this machine only)")"
        warn "$(_l "Remove-токена нет: раннер удаляется только на этой машине, регистрацию удалите в Settings -> Actions -> Runners" "No remove token: the runner is removed on this machine only; delete the registration in Settings -> Actions -> Runners")"
      fi
    fi
    if [[ $(marker_get MODE) == docker ]]; then
      C=$(marker_get CONTAINER)
      if docker_ready; then
        [[ -n $TOKEN ]] && { ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN docker exec -e ACTIONS_RUNNER_INPUT_TOKEN -w /actions-runner "$C" ./config.sh remove || warn "Не удалось снять регистрацию"; }
        docker rm -f "$C" || true
      else warn "Docker не установлен или не запущен: контейнер $C не остановлен, регистрацию удалите вручную в веб-интерфейсе"; fi
    else
      cd "$RUNNER_DIR" || die "Нет каталога раннера: $RUNNER_DIR"; ./svc.sh stop || true; ./svc.sh uninstall || true
      if [[ -n $TOKEN ]]; then ACTIONS_RUNNER_INPUT_TOKEN=$TOKEN run_as ./config.sh remove || { (( LOCAL )) || die "$(_l "config.sh remove завершился с ошибкой" "config.sh remove failed")"; warn "$(_l "Регистрацию снять не удалось" "Could not remove the registration")"; }; fi
      cd /
    fi
    fi
    log "$(_l "Раннер удалён" "Runner removed")"
    runner_purge
    ;;
  *) sed -n '2,15p' "$0"; exit 1 ;;
esac
