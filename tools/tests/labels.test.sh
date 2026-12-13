#!/usr/bin/env bash
# Проверка без сети и без root: метки и теги раннера (linux/labels.sh по правилам data/labels.tsv).
# Случаи — в tools/tests/labels.cases.tsv (те же проверяет tools/tests/labels.test.ps1 для Windows). bash tools/tests/labels.test.sh
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/../../linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
A=$(host_arch_label); [[ -n $A ]] || { echo "FAIL неизвестная архитектура $(uname -m)"; exit 1; }

while IFS=$'\t' read -r name forge os mode usr want; do
  [[ -z $name || $name == \#* ]] && continue
  [[ $usr == - ]] && usr=""; usr=${usr//\{arch_lc\}/${A,,}}
  want=${want//\{arch\}/$A}; want=${want//\{default\}/$(labels_rule default "$forge" "$os")}
  chk "$name" "$(runner_labels "$forge" "$os" "$mode" "$usr")" "$want"
done < "$HERE/labels.cases.tsv"

chk 'arch x86_64'   "$(host_arch_label x86_64)"  X64
chk 'arch AMD64'    "$(host_arch_label AMD64)"   X64
chk 'arch aarch64'  "$(host_arch_label aarch64)" ARM64
chk 'arch armv7l'   "$(host_arch_label armv7l)"  ARM
chk 'arch i686'     "$(host_arch_label i686)"    X86
chk 'ОС: native'          "$(label_os native Windows)"        Linux
chk 'ОС: docker Windows'  "$(label_os docker Windows Linux)"  Windows
gitlab_tag_args glrt-x a,b; chk 'gitlab glrt: без тегов' "${TAG_ARGS[*]-}" ""
gitlab_tag_args old a,b;    chk 'gitlab старый токен: теги + untagged' "${TAG_ARGS[*]}" "--tag-list a,b --run-untagged"
printf 'runner:\n  labels:\n    - "a"\n    - "b"\n  x: 1\n' > "$T/c.yaml"; act_config_clear_labels "$T/c.yaml"
chk 'config.yaml: метки очищены' "$(tr '\n' '|' < "$T/c.yaml")" "runner:|  labels: []|  x: 1|"
exit $fail
