#!/usr/bin/env bash
set -u
export LC_ALL=C.UTF-8
cd "$(dirname "$0")/../../.."
out=$(git ls-files '*.sh' '*.ps1' '*.py' '*.cmd' 'docker/*/*/Dockerfile' | while read -r f; do
  awk -v f="$f" '
    FNR == 1 { sub(/^\xef\xbb\xbf/, "") }
    /^[[:space:]]*#!/ { next }
    /^[[:space:]]*# shellcheck / { next }
    /^[[:space:]]*(#|<#|(@?[Rr][Ee][Mm]|::)([[:space:]]|$))/ { print f ":" FNR ": " $0 }' "$f"
done)
if [[ -n $out ]]; then echo "FAIL комментарии в коде (пояснения - в data/docs/INDEX.md):"; printf '%s\n' "$out" | cut -c1-200; exit 1; fi
echo "ok   в коде нет строк-комментариев"
