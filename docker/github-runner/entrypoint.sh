#!/usr/bin/env bash
# Переменные: RUNNER_URL, RUNNER_TOKEN, RUNNER_NAME, [RUNNER_LABELS], [RUNNER_GROUP], [RUNNER_EPHEMERAL=1]
# Конфигурация раннера сохраняется в /data, чтобы переживать перезапуск контейнера.
set -euo pipefail
cd /actions-runner
FILES=(.runner .credentials .credentials_rsaparams)

if [[ -f /data/.runner ]]; then
  for f in "${FILES[@]}"; do cp -a "/data/$f" . ; done
else
  : "${RUNNER_URL:?}" "${RUNNER_TOKEN:?}"
  args=(--unattended --replace --url "$RUNNER_URL" --name "${RUNNER_NAME:-$(hostname)}")
  [[ -n ${RUNNER_LABELS:-} ]] && args+=(--labels "$RUNNER_LABELS")
  [[ -n ${RUNNER_GROUP:-} ]]  && args+=(--runnergroup "$RUNNER_GROUP")
  [[ ${RUNNER_EPHEMERAL:-0} == 1 ]] && args+=(--ephemeral)
  ACTIONS_RUNNER_INPUT_TOKEN=$RUNNER_TOKEN ./config.sh "${args[@]}"
  if [[ ${RUNNER_EPHEMERAL:-0} != 1 ]]; then for f in "${FILES[@]}"; do cp -a "$f" /data/; done; fi
fi

./run.sh & PID=$!
trap 'kill -TERM "$PID" 2>/dev/null' TERM INT
wait "$PID"
