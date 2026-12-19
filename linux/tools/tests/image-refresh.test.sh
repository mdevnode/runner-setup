#!/usr/bin/env bash
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
source "$(dirname "$0")/../../../linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then echo "ok   $1"; else echo "FAIL $1: no '$3' in: $2"; fail=1; fi; }
docker() {
  case $1 in
    image) [[ -f $T/local ]] && cat "$T/local" || return 1 ;;
    pull) printf '%s\n' "$*" > "$T/pull-args"; [[ -f $T/remote ]] || return 1; cp "$T/remote" "$T/local" ;;
  esac
}

cat > "$T/Dockerfile" <<'DF'
FROM --platform=linux/amd64 ubuntu:24.04 AS base
FROM base
from alpine:3.20 as tools
FROM scratch
FROM ${IMG}
FROM ubuntu:24.04
DF
chk 'база из Dockerfile: без псевдонимов, scratch, переменных и повторов' "$(dockerfile_bases "$T/Dockerfile" | paste -sd ' ')" 'ubuntu:24.04 alpine:3.20'
chk 'Dockerfile раннера GitHub' "$(dockerfile_bases "$(dirname "$0")/../../docker/github/Dockerfile")" 'ubuntu:24.04'

echo sha256:aaaaaaaaaaaa0000 > "$T/remote"
out=$(image_refresh img:1 2>&1); chk 'нет локального: загружен, код 0' "$?" 0
has 'нет локального: сообщение' "$out" 'Образ img:1 загружен (aaaaaaaaaaaa)'
chk 'pull --quiet' "$(cat "$T/pull-args")" 'pull --quiet img:1'

out=$(image_refresh img:1 2>&1); has 'тот же digest: актуален' "$out" 'Образ img:1 уже актуален (aaaaaaaaaaaa)'

echo sha256:bbbbbbbbbbbb0000 > "$T/remote"
out=$(image_refresh img:1 2>&1); has 'новый digest: обновлён' "$out" 'Образ img:1 обновлён: aaaaaaaaaaaa -> bbbbbbbbbbbb'

rm -f "$T/remote"
out=$(image_refresh img:1 2>&1); chk 'pull не удался, есть локальный: продолжаю' "$?" 0
has 'pull не удался: предупреждение' "$out" 'продолжаю с локальной копией bbbbbbbbbbbb'
SEC_FAIL=0; image_refresh img:1 >/dev/null 2>&1; chk 'pull не удался: шаг не помечен ошибкой' "$SEC_FAIL" 0

rm -f "$T/local"
out=$( (image_refresh img:1) 2>&1); chk 'pull не удался, локального нет: остановка' "$?" 1
has 'остановка: сообщение' "$out" 'а локальной копии нет'

exit $fail
