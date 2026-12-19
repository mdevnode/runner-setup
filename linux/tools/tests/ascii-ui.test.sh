#!/usr/bin/env bash
set -u
export LC_ALL=C.UTF-8
cd "$(dirname "$0")/../../.."
BAN='…|§|━|→|•|✓|✔|✗|✘|●|○|▸|▶|►|★|☆|[\x{2800}-\x{28FF}]'
out=$(for f in menu-linux.sh linux/*.sh windows/*.ps1 linux/docker/*/entrypoint.* windows/docker/*/entrypoint.* data/lang/*.lang; do
  awk -v f="$f" '
    FNR == 1 { sub(/^\xef\xbb\xbf/, "") }                              # BOM у .ps1
    /^[[:space:]]*<#/ { blk = 1 } blk { if (/#>/) blk = 0; next }      # блок справки PowerShell
    /^[[:space:]]*#/ { next }                                          # строка-комментарий
    { print f ":" FNR ": " $0 }' "$f"
done | grep -P "$BAN" | grep -vP "^[^:]+:[0-9]+: .*[[:space:]]#[^'\"]*($BAN)[^'\"]*$")
if [[ -n $out ]]; then echo "FAIL не-ASCII значки в интерфейсе:"; printf '%s\n' "$out" | cut -c1-200; exit 1; fi
echo "ok   значки интерфейса только ASCII"
