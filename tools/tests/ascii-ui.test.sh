#!/usr/bin/env bash
# Проверка без сети: в коде меню и скриптов (кроме комментариев) и в текстах data/lang/*.lang нет значков, которые часть консолей показывает как «?»:
# многоточие, параграф, галочки, точки, стрелки-треугольники, звёзды и кадры braille. Нужные значки — общие:
# SYM_ELL / SYM_LIC / SPIN в linux/common.sh и $script:Sym в windows/Common.ps1. bash tools/tests/ascii-ui.test.sh
set -u
export LC_ALL=C.UTF-8
cd "$(dirname "$0")/../.."
BAN='…|§|━|→|•|✓|✔|✗|✘|●|○|▸|▶|►|★|☆|[\x{2800}-\x{28FF}]'
out=$(for f in menu-linux.sh linux/*.sh windows/*.ps1 docker/*/entrypoint.* data/lang/*.lang; do
  awk -v f="$f" '
    FNR == 1 { sub(/^\xef\xbb\xbf/, "") }                              # BOM у .ps1
    /^[[:space:]]*<#/ { blk = 1 } blk { if (/#>/) blk = 0; next }      # блок справки PowerShell
    /^[[:space:]]*#/ { next }                                          # строка-комментарий
    { print f ":" FNR ": " $0 }' "$f"
done | grep -P "$BAN" | grep -vP "^[^:]+:[0-9]+: .*[[:space:]]#[^'\"]*($BAN)[^'\"]*$")
if [[ -n $out ]]; then echo "FAIL не-ASCII значки в интерфейсе:"; printf '%s\n' "$out" | cut -c1-200; exit 1; fi
echo "ok   значки интерфейса только ASCII"
