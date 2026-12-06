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
ask_secret() { while :; do read -r -s -p "$1: " REPLY; echo; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }

# Выбор набора инструментов -> ENV_ARGS
choose_env() {
  echo "Набор инструментов для раннера:"
  echo "  1) Полный: git, сборка, Python, Node, Go, Java, .NET, Rust, Docker, kubectl/helm (рекомендуется)"
  echo "  2) Базовый: git, git-lfs, jq, компиляторы, cmake, Python"
  echo "  3) Выборочно"
  ask "Выбор" 1
  ENV_ARGS=()
  case $REPLY in
    1) ENV_ARGS=(--full) ;;
    2) ;;
    3) local t; for t in docker node go java dotnet rust cloud; do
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
    1) ask_secret "Remove-токен GitHub"; export RUNNER_TOKEN=$REPLY; exec "$DIR/github-runner.sh" remove ;;
    2) exec "$DIR/gitlab-runner.sh" remove ;;
    3) exec "$DIR/gitea-runner.sh" remove ;;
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
    ask_required "URL репозитория или организации (https://github.com/OWNER[/REPO])"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки через запятую (необязательно)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    ask "Одноразовый (ephemeral)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ARGS+=(--ephemeral)
    SCRIPT=github-runner.sh ;;
  2)
    ask "URL GitLab" "https://gitlab.com"; ARGS+=(--url "$REPLY")
    ask_secret "Runner-токен (glrt-...)"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Executor (shell/docker)" shell; ARGS+=(--executor "$REPLY")
    if [[ $REPLY == docker ]]; then ask "Docker-образ по умолчанию" alpine:latest; ARGS+=(--image "$REPLY"); fi
    SCRIPT=gitlab-runner.sh ;;
  3)
    ask_required "URL Gitea/Forgejo"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки (необязательно, напр. ubuntu-latest:docker://node:20-bookworm)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    SCRIPT=gitea-runner.sh ;;
esac

log "Запускаю: $SCRIPT install ${ARGS[*]}"
exec "$DIR/$SCRIPT" install "${ARGS[@]}"
