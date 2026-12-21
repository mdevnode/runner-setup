#!/usr/bin/env bash
set -u
HERE=$(cd "$(dirname "$0")/../../.." && pwd); cd "$HERE" || exit 1
export LC_ALL=C.UTF-8
fail=0
keys=$(awk -F'\t' '!/^#/ && NF && $1 !~ /^runner-/ { print $1 }' data/catalog/packages.tsv)
table=$(sed -n '/^| Группа | Что входит | Ключи | Версии |$/,/^$/p' README.md)
[[ -n $table ]] || { echo "FAIL README.md: нет таблицы «Группа | Что входит | Ключи | Версии»"; exit 1; }
n=0
for k in $keys; do
  n=$((n + 1))
  grep -qF -- "\`$k\`" <<<"$table" || { echo "FAIL README.md: ключа \`$k\` из packages.tsv нет в таблице инструментов"; fail=1; }
done
for k in $(grep -o '`[a-z0-9]*`' <<<"$table" | tr -d '`' | sort -u); do
  grep -qxF -- "$k" <<<"$keys" || { echo "FAIL README.md: ключ \`$k\` есть в таблице, но не в packages.tsv"; fail=1; }
done
(( fail )) || echo "ok   README.md: все $n ключей packages.tsv есть в таблице инструментов"
exit $fail
