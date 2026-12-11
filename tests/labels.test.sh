#!/usr/bin/env bash
# Проверка без сети и без root: обязательные метки (ОС, архитектура, self-hosted, docker) и слияние со своими. bash tests/labels.test.sh
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
source "$(dirname "$0")/../linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
A=$(host_arch_label); [[ -n $A ]] || { echo "FAIL неизвестная архитектура $(uname -m)"; exit 1; }
S=$(sed -n 's/^ACT_DEFAULT_LABELS=//p' "$(dirname "$0")/../linux/common.sh" | tr -d '"')

chk 'github native'            "$(runner_labels github native '')"                "self-hosted,Linux,$A"
chk 'github docker'            "$(runner_labels github docker '')"                "self-hosted,Linux,$A,docker"
chk 'github свои, без повторов' "$(runner_labels github native 'gpu, linux ,self-hosted,gpu')" "self-hosted,Linux,$A,gpu"
chk 'github регистр'           "$(runner_labels github native "${A,,}")"          "self-hosted,Linux,$A"
chk 'github пустые элементы'   "$(runner_labels github native ',, ,')"            "self-hosted,Linux,$A"
chk 'gitlab теги'              "$(runner_labels gitlab docker 'x')"               "self-hosted,Linux,$A,docker,x"
chk 'gitea пусто → метки act_runner' "$(runner_labels gitea native '')"           "self-hosted:host,Linux:host,$A:host,$S"
chk 'gitea свои схемы'         "$(runner_labels gitea docker 'my:docker://img,Linux:docker://x')" "self-hosted:host,Linux:docker://x,$A:host,docker:host,my:docker://img"
chk 'gitea Windows native'     "$(runner_labels gitea native '' Windows)"         "self-hosted:host,Windows:host,$A:host"
printf 'runner:\n  labels:\n    - "a"\n    - "b"\n  x: 1\n' > "$T/c.yaml"; act_config_clear_labels "$T/c.yaml"
chk 'config.yaml: метки очищены' "$(tr '\n' '|' < "$T/c.yaml")" "runner:|  labels: []|  x: 1|"
exit $fail
