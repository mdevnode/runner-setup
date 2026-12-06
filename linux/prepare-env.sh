#!/usr/bin/env bash
# Подготовка Linux-хоста к работе раннера: базовые пакеты и (опционально) Docker.
# Использование: sudo ./prepare-env.sh [--docker]
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

WITH_DOCKER=0
for a in "$@"; do case $a in
  --docker) WITH_DOCKER=1 ;;
  -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
  *) die "Неизвестный аргумент: $a" ;;
esac; done

log "Устанавливаю базовые пакеты"
if command -v apt-get >/dev/null; then
  pkg_install ca-certificates curl git jq tar unzip gzip build-essential
else
  pkg_install ca-certificates curl git jq tar unzip gzip make gcc
fi

if [[ $WITH_DOCKER -eq 1 ]] && ! command -v docker >/dev/null; then
  log "Устанавливаю Docker (официальный скрипт get.docker.com)"
  curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
  sh /tmp/get-docker.sh; rm -f /tmp/get-docker.sh
  systemctl enable --now docker
fi
log "Готово"
