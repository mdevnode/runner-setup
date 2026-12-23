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
chk 'Dockerfile раннера GitHub: официальный образ' "$(dockerfile_bases "$(dirname "$0")/../../../docker/linux/github/Dockerfile")" 'ghcr.io/actions/actions-runner:latest@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f'
chk 'наши теги копий' "$(linux_image_tag github) $(linux_image_tag gitlab) $(linux_image_tag gitea)" 'gh-runner:latest gl-runner:latest gitea-runner:latest'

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

echo sha256:dddddddddddd0000 > "$T/remote"; docker() { case $1 in image) cat "$T/local" ;; pull) sleep 5; touch "$T/late" ;; esac; }
out=$(RS_PULL_TIMEOUT=1 image_refresh img:1 2>&1); chk 'медленный pull при локальной копии: продолжаю' "$?" 0
has 'медленный pull: сообщение с тайм-аутом' "$out" 'не обновился за 1 с, использую локальную копию bbbbbbbbbbbb'
chk 'медленный pull: локальная копия не изменилась' "$(cat "$T/local")" sha256:bbbbbbbbbbbb0000
chk 'тайм-аут по умолчанию 15 с, первая загрузка 900 с' "$RS_PULL_TIMEOUT/$RS_PULL_FIRST_TIMEOUT" 15/900
docker() {
  case $1 in
    image) [[ -f $T/local ]] && cat "$T/local" || return 1 ;;
    pull) printf '%s\n' "$*" > "$T/pull-args"; [[ -f $T/remote ]] || return 1; cp "$T/remote" "$T/local" ;;
  esac
}
rm -f "$T/remote"

rm -f "$T/local"
out=$( (image_refresh img:1) 2>&1); chk 'pull не удался, локального нет: остановка' "$?" 1
has 'остановка: сообщение' "$out" 'а локальной копии нет'

chk 'список образов по умолчанию' "$(linux_images | paste -sd ' ')" 'ghcr.io/actions/actions-runner:latest@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f gitlab/gitlab-runner:latest@sha256:38e4920459df37a1ead36c8d02116c876e584134ce99bfe7dea2e50e7d81afdf gitea/act_runner:latest@sha256:b5c35d6bdbb9bb25e531230bfc7cc663cb751406cbec90a2a891b85fea54de86'
chk 'список образов --only' "$(linux_images gitea github | paste -sd ' ')" 'gitea/act_runner:latest@sha256:b5c35d6bdbb9bb25e531230bfc7cc663cb751406cbec90a2a891b85fea54de86 ghcr.io/actions/actions-runner:latest@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f'
linux_images nope >/dev/null; chk 'неизвестная площадка' "$?" 2

mkdir -p "$T/bin"; cat > "$T/bin/docker" <<'SH'
#!/usr/bin/env bash
case $1 in
  info) exit 0 ;;
  image) f="$FAKE/$(tr '/:' '__' <<<"$5")"; [[ -f $f ]] && cat "$f" || exit 1 ;;
  pull) [[ $3 == gitea* ]] && exit 1; echo "sha256:cccccccccccc0000" > "$FAKE/$(tr '/:' '__' <<<"$3")" ;;
  build) ctx=${!#}; b=$(awk 'toupper($1)=="FROM" { print $2; exit }' "$ctx/Dockerfile")
         [[ -f $FAKE/$(tr '/:' '__' <<<"$b") && -f $ctx/lang/ru.lang ]] || exit 1; echo "sha256:eeeeeeeeeeee0000" > "$FAKE/$(tr '/:' '__' <<<"$3")" ;;
esac
SH
chmod +x "$T/bin/docker"
SCRIPT=$(dirname "$0")/../refresh-images.sh
out=$(FAKE=$T PATH=$T/bin:$PATH RS_LOG_DIR=$T/log bash "$SCRIPT" --only github,gitlab 2>&1); chk 'скрипт: github,gitlab готовы' "$?" 0
has 'скрипт: официальный загружен' "$out" 'Образ ghcr.io/actions/actions-runner:latest@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f загружен (cccccccccccc)'
has 'скрипт: наши копии собраны' "$out" 'Готовы образы: gh-runner:latest gl-runner:latest'
chk 'скрипт: копия gh-runner есть' "$(cat "$T/gh-runner_latest")" sha256:eeeeeeeeeeee0000
out=$(FAKE=$T PATH=$T/bin:$PATH RS_LOG_DIR=$T/log bash "$SCRIPT" 2>&1); chk 'скрипт: gitea не загрузился, код 1' "$?" 1
has 'скрипт: остальные актуальны' "$out" 'Образ gitlab/gitlab-runner:latest@sha256:38e4920459df37a1ead36c8d02116c876e584134ce99bfe7dea2e50e7d81afdf уже актуален'
has 'скрипт: сбой gitea без остановки' "$out" 'Не удалось подготовить: gitea-runner:latest'
has 'скрипт: остальные готовы' "$out" 'Готовы образы: gh-runner:latest gl-runner:latest'
out=$(bash "$SCRIPT" --only nope 2>&1); chk 'скрипт: неизвестная площадка' "$?" 1
out=$(bash "$SCRIPT" --help 2>&1); has 'скрипт: справка' "$out" 'refresh-images.sh [--only'

unset -f docker
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
eval "$(sed -n '/^IMG_INFO=()/,/^step_place()/p' "$ROOT/menu-linux.sh" | sed '$d')"
sys_forge() { echo gitlab; }
rm -f "$T"/gitlab_gitlab-runner_latest*
docker_ready() { false; }; menu_images_check
chk 'меню: Docker ещё нет — образы при установке' "${IMG_INFO[*]}" 'Docker ещё не установлен: образы загрузятся и проверятся при установке раннера'
docker_ready() { true; }; FAKE=$T PATH=$T/bin:$PATH menu_images_check
chk 'меню: образ площадки загружен тихо' "${IMG_INFO[*]}" 'Образ gitlab/gitlab-runner:latest@sha256:38e4920459df37a1ead36c8d02116c876e584134ce99bfe7dea2e50e7d81afdf загружен (cccccccccccc)'
FAKE=$T PATH=$T/bin:$PATH menu_images_check
chk 'меню: повторно — актуален' "${IMG_INFO[*]}" 'Образ gitlab/gitlab-runner:latest@sha256:38e4920459df37a1ead36c8d02116c876e584134ce99bfe7dea2e50e7d81afdf уже актуален (cccccccccccc)'

exit $fail
