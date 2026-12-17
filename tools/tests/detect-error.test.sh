#!/usr/bin/env bash
# Проверка без сети и без root: ошибка индексации по токену остаётся на форме (FORM_ERR0), «Инструменты» открываются только после успеха или по Esc.
# bash tools/tests/detect-error.test.sh
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
export MENU_LANG=ru RS_LOG=
source "$ROOT/linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: «$2» != «$3»"; fail=1; fi; }
eval "$(sed -n '/^_step_detect_run()/,/^# Шаг «Инструменты»/p' "$ROOT/menu-linux.sh" | sed '$d')"
TUI=0 DT_TOKEN='' RP_PLAT=github RP_SERVER=github.com RP_PATH=o/r RP_KIND=repo RP_URL=https://github.com/o/r
FL=() FV=() DT_SUMMARY=() DT_LIST=() DT_LIST_ERR=none DT_JSON='' FORM_ERR0=''
form_reset() { FL=(); FV=(); }; form_add() { FV[0]=''; }; repo_target_desc() { echo o/r; }
tui_busy() { shift; "$@"; }
FORMS=0 SEEN=(); ESC_AT=3
ui_form() { FORMS=$((FORMS + 1)); SEEN+=("$FORM_ERR0"); FORM_ERR0=''; FV[0]=''; (( FORMS < ESC_AT )); }
_dr_kind() { echo user; }; _dr_name() { echo o/r; }; _dr_vis() { echo current; }; _dr_url() { echo https://github.com/o/r; }
ui_menu() { MENU_KEY=1; return 0; }
detect_list() { DT_LIST=(); DT_LIST_ERR=auth; }
detect_apply_many() { :; }; _dt_mark_set() { :; }
WHY=''; detect_why() { printf '%s' "$WHY"; }

echo "== список пуст: причина на форме, выход только по Esc"
_step_detect_run; rc=$?
chk "форма открыта трижды, затем Esc" "$FORMS,$rc" "3,1"
chk "первая форма без ошибки" "${SEEN[0]}" ""
chk "после неудачи форма показывает причину" "${SEEN[1]}" "$(_t detect.no_access)"

echo "== индексация не удалась: причина индексации на форме"
FORMS=0 SEEN=(); ESC_AT=3
detect_list() { DT_LIST=("github:o/r"$'\t'"https://github.com/o/r"$'\t'current); DT_LIST_ERR=none; }
WHY='boom'
_step_detect_run; rc=$?
chk "форма открыта повторно и закрыта по Esc" "$FORMS,$rc" "3,1"
chk "текст ошибки индексации" "${SEEN[1]}" "$(_t detect.index_failed boom)"

echo "== успех: возврат к инструментам"
FORMS=0 SEEN=(); WHY=''; ESC_AT=9
_step_detect_run; rc=$?
chk "одна форма, код 0" "$FORMS,$rc" "1,0"
exit $fail
