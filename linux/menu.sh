#!/usr/bin/env bash
# Интерактивное меню: выбор системы CI, запрос параметров и запуск нужного скрипта.
# Использование: sudo ./menu.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "$p${d:+ [$d]}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }
# Имя раннера: только строчная кириллица, цифры и тире
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
ask_name() {
  local prompt=$1 buf="" c
  while :; do
    if [[ -t 0 ]]; then
      printf '%s: ' "$prompt" >&2
      buf=""
      while IFS= read -rsn1 c; do
        if [[ -z $c ]]; then break                                   # Enter
        elif [[ $c == $'\x7f' || $c == $'\b' ]]; then              # Backspace
          [[ -n $buf ]] && { buf=${buf%?}; printf '\b \b' >&2; }
        else
          c=$(clean_name "$c")                                       # lower + фильтр
          [[ -n $c ]] && { buf+=$c; printf '%s' "$c" >&2; }
        fi
      done
      echo >&2
    else
      read -r -p "$prompt: " buf; buf=$(clean_name "$buf")
    fi
    [[ -n $buf ]] && { REPLY=$buf; return; }
    warn "Имя не может быть пустым: допустимы строчные кириллические буквы, цифры и тире"
  done
}
ask_secret() { while :; do read -r -s -p "$1: " REPLY; echo; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }


# Режим установки, пользователь и каталог -> COMMON_ARGS
choose_placement() { # $1: github|gitlab|gitea, $2: пользователь по умолчанию, $3: remove|install
  local plat=$1 defuser=$2 action=${3:-install}
  COMMON_ARGS=()
  if [[ $action == install ]]; then
    echo "Способ установки:  1) Нативно (systemd-сервис)  2) В Docker-контейнере"
    ask "Выбор" 1
    case $REPLY in 1) COMMON_ARGS+=(--mode native) ;; 2) COMMON_ARGS+=(--mode docker) ;; *) die "Неизвестный пункт" ;; esac
  fi
  ask "Пользователь, от которого ставится раннер (создастся, если нет)" "$defuser"; COMMON_ARGS+=(--user "$REPLY")
  local u=$REPLY home; home=$(getent passwd "$u" | cut -d: -f6 || true); home=${home:-/home/$u}
  echo "Каталог раннера (в Docker-режиме файлы лежат в подпапке docker):"
  echo "  1) $home/runner (по умолчанию)"
  echo "  2) $home/git-runner/<имя>/$plat"
  echo "  3) Свой путь"
  ask "Выбор" 1
  case $REPLY in
    1) ;;
    2) ask_name "Имя — строчная кириллица, цифры, тире (git-runner/<имя>/$plat)"; COMMON_ARGS+=(--folder "$REPLY") ;;
    3) ask_required "Полный путь"; COMMON_ARGS+=(--dir "$REPLY") ;;
    *) die "Неизвестный пункт" ;;
  esac
}

# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "Имя раннера не прошло проверку — установка/удаление отменены"; fi
done; }
# Выбор набора инструментов -> ENV_ARGS
choose_env() {
  echo "Набор инструментов для раннера:"
  echo "  1) Полный: git, сборка, Python, Node, Go, Java, .NET, Rust, Docker, kubectl/helm, инструменты пакетов .deb/AppImage, Ruby, PHP, Terraform, AWS/Azure CLI, Android SDK, Chrome, Firefox (рекомендуется)"
  echo "  2) Базовый: git, git-lfs, jq, компиляторы, cmake, Python"
  echo "  3) Выборочно"
  ask "Выбор" 1
  ENV_ARGS=()
  case $REPLY in
    1) ENV_ARGS=(--full) ;;
    2) ;;
    3) local t; for t in docker node go java dotnet rust cloud installers ruby php terraform aws azure android chrome firefox; do
         ask "  Установить $t? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ENV_ARGS+=("--$t")
       done ;;
    *) die "Неизвестный пункт" ;;
  esac
}

echo "=== Настройка раннера (Linux) ==="
echo "Куда подключаем раннер?"
echo "  1) GitHub Actions"
echo "  2) GitLab Runner"
echo "  3) Gitea / Forgejo"
echo "  4) Только подготовить окружение (git, jq, Docker)"
echo "  5) Удалить раннер"
echo "  0) Выход"
ask_required "Выбор"; SYS=$REPLY

case $SYS in
  0) exit 0 ;;
  4)
    choose_env; exec "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" ;;
  1|2|3|5) ;;
  *) die "Неизвестный пункт: $SYS" ;;
esac

if [[ $SYS == 5 ]]; then
  echo "Какой раннер удалить?  1) GitHub  2) GitLab  3) Gitea"
  ask_required "Выбор"
  case $REPLY in
    1) choose_placement github runner remove; ask_secret "Remove-токен GitHub"; export RUNNER_TOKEN=$REPLY
       recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/github-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    2) choose_placement gitlab gitlab-runner remove; recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/gitlab-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    3) choose_placement gitea act_runner remove; recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/gitea-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    *) die "Неизвестный пункт" ;;
  esac
fi

ask "Подготовить окружение (инструменты сборки и CI) сначала? (Y/n)" y
if [[ $REPLY =~ ^[yYдД] ]]; then
  choose_env; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"
fi

ARGS=()
case $SYS in
  1)
    choose_placement github runner; ARGS+=("${COMMON_ARGS[@]}")
    ask_required "URL репозитория или организации (https://github.com/OWNER[/REPO])"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки через запятую (необязательно)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    ask "Одноразовый (ephemeral)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ARGS+=(--ephemeral)
    if [[ " ${ARGS[*]} " == *" docker "* ]]; then
      ask "Пробросить docker.sock в контейнер (для docker-задач в workflow)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ARGS+=(--docker-socket)
    fi
    SCRIPT=github-runner.sh ;;
  2)
    choose_placement gitlab gitlab-runner; ARGS+=("${COMMON_ARGS[@]}")
    ask "URL GitLab" "https://gitlab.com"; ARGS+=(--url "$REPLY")
    ask_secret "Runner-токен (glrt-...)"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Executor (shell/docker)" shell; ARGS+=(--executor "$REPLY")
    if [[ $REPLY == docker ]]; then ask "Docker-образ по умолчанию" alpine:latest; ARGS+=(--image "$REPLY"); fi
    SCRIPT=gitlab-runner.sh ;;
  3)
    choose_placement gitea act_runner; ARGS+=("${COMMON_ARGS[@]}")
    ask_required "URL Gitea/Forgejo"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки (необязательно, напр. ubuntu-latest:docker://node:20-bookworm)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    SCRIPT=gitea-runner.sh ;;
esac

# Оставить только --user/--dir/--folder (параметры размещения)
place_args() { PLACE=(); local i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --user|--dir|--folder) PLACE+=("${ARGS[i]}" "${ARGS[i+1]}") ;; esac; done; }
# Заменить размещение на --folder NAME
set_folder() { local new=() i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --dir|--folder) i=$((i+1)) ;; *) new+=("${ARGS[i]}") ;; esac; done
  ARGS=("${new[@]}" --folder "$1"); }

while :; do
  recheck_names "${ARGS[@]}"
  log "Запускаю: $SCRIPT install ${ARGS[*]}"
  rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
  [[ $rc -eq 0 ]] && exit 0
  [[ $rc -eq 3 ]] || exit "$rc"
  echo "Такой раннер (имя + площадка) уже существует. Что делаем?"
  echo "  1) Выбрать другое имя"
  echo "  2) Удалить текущий раннер и установить заново"
  echo "  0) Выход"
  ask_required "Выбор"
  case $REPLY in
    1) ask_name "Новое имя — строчная кириллица, цифры, тире"; set_folder "$REPLY" ;;
    2) place_args; recheck_names "${PLACE[@]}"; RT=${RUNNER_TOKEN}
       if [[ $SYS == 1 ]]; then ask_secret "Remove-токен GitHub для удаления текущего раннера"; RT=$REPLY; fi
       RUNNER_TOKEN=$RT "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "Не удалось удалить текущий раннер" ;;
    *) exit 1 ;;
  esac
done
