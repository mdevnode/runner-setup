#!/usr/bin/env bash
set -euo pipefail
_t() {
  local k=$1 v='' f i=1 a; shift
  local d=${RS_IMAGE_LANG_DIR:-/lang}
  for f in "$d/${MENU_LANG:-ru}.lang" "$d/ru.lang"; do
    [[ -r $f ]] || continue
    v=$(grep -m 1 -F -- "$k=" "$f" | sed -n "s/^${k//./\\.}=//p"); [[ -n $v ]] && break
  done
  [[ -n $v ]] || v=$k
  for a in "$@"; do v=${v//"{$i}"/"$a"}; i=$((i + 1)); done
  printf '%s\n' "$v"
}
cd /home/runner
chmod 700 /data 2>/dev/null || true # fails silently on volumes not owned by runner (старые тома)
FILES=(.runner .credentials .credentials_rsaparams)

if [[ -f /data/.runner ]]; then
  for f in "${FILES[@]}"; do cp -a "/data/$f" . ; done
else
  [[ -n ${RUNNER_URL:-} && -n ${RUNNER_TOKEN:-} ]] || { _t image.need_vars RUNNER_URL RUNNER_TOKEN >&2; exit 1; }
  args=(--unattended --replace --url "$RUNNER_URL" --name "${RUNNER_NAME:-$(hostname)}")
  [[ -n ${RUNNER_LABELS:-} ]] && args+=(--labels "$RUNNER_LABELS")
  [[ -n ${RUNNER_GROUP:-} ]]  && args+=(--runnergroup "$RUNNER_GROUP")
  [[ ${RUNNER_EPHEMERAL:-0} == 1 ]] && args+=(--ephemeral)
  ACTIONS_RUNNER_INPUT_TOKEN=$RUNNER_TOKEN ./config.sh "${args[@]}" || { rc=$?; _t image.step_failed config.sh "$rc" >&2; exit "$rc"; }
  if [[ ${RUNNER_EPHEMERAL:-0} != 1 ]]; then for f in "${FILES[@]}"; do cp -a "$f" /data/; done; fi
fi
[[ -f /data/.credentials_rsaparams ]] && chmod 600 /data/.credentials_rsaparams

./run.sh & PID=$!
trap 'kill -TERM "$PID" 2>/dev/null' TERM INT
wait "$PID"
