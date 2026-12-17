#!/usr/bin/env bash
set -u
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
export MENU_LANG=ru RS_LOG=
source "$ROOT/linux/common.sh"
source "$ROOT/linux/tui.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: «$2» != «$3»"; fail=1; fi; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
PG_OUT=$tmp/menu.out; : > "$PG_OUT"
PG_PART=$PG_OUT.part; printf '[1/1] x\n  \e[32m[OK]\e[0m done\r\n50%%\r100%%\n' > "$PG_PART"
pg_save_out 'Подготовка окружения'
chk 'phase header and raw lines' "$(cat "$PG_OUT")" $'== Подготовка окружения ==\n[1/1] x\n  [OK] done\n100%'
chk 'part file removed' "$( [[ -e $tmp/menu.out.part ]] && echo yes || echo no)" no
chk 'no box drawing in .out' "$(grep -c '[─│┌┐└┘├┤]' "$PG_OUT")" 0
RS_LOG=$tmp/install.log; SEC_TOTAL=1; FLAG_TEST=1
flag_on() { return 0; }; manifest_add() { :; }; lic_for_flag() { LIC_SEC=(); }; act_note() { :; }
section Test 'Шаг' >/dev/null
chk 'step marker in install log' "$(grep -c '##### .* \[1/1\] Шаг (Test)' "$RS_LOG")" 1
chk 'no per-step log folder' "$( [[ -d $tmp/install ]] && echo yes || echo no)" no
exit $fail
