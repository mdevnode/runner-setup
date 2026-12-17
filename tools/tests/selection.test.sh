#!/usr/bin/env bash
# Проверка без сети и без root: выбор инструментов сохраняется в отдельный файл и читается обратно (sel_save / sel_load в menu-linux.sh).
# bash tools/tests/selection.test.sh
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
source "$ROOT/linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
declare -A SEL=() VER_OPTS=([python]="3.9 3.12" [node]="20 22") VER_SEL=([python]="3.9 3.12" [node]="22") VER_DEF=([python]=3.12 [node]=22)
CACHE_ON=0; STACK_KEYS=(docker python node java)
has_vers() { [[ -n ${VER_OPTS[$1]:-} ]]; }
set_all() { local k; for k in "${STACK_KEYS[@]}"; do SEL[$k]=$1; done; }
SEL_FILE=$T/cfg/tools-selection.conf
eval "$(sed -n '/^sel_load()/,/^sel_init()/p' "$ROOT/menu-linux.sh")"
sel_init
chk 'по умолчанию отмечено всё' "${SEL[java]}" 1
SEL[java]=0; CACHE_ON=1; VER_SEL[python]="3.12"; VER_DEF[python]=3.12; sel_save
chk 'файл создан' "$([[ -f $SEL_FILE ]] && echo yes)" yes
SEL=(); CACHE_ON=0; VER_SEL[python]="3.9 3.12"; sel_init
chk 'снятая галочка вернулась' "${SEL[java]}" 0
chk 'кэш вернулся' "$CACHE_ON" 1
chk 'версии вернулись' "${VER_SEL[python]}" 3.12
printf 'sel.nope=1\nver.python=1.0 3.9\n' >> "$SEL_FILE"
SEL=(); sel_init
chk 'неизвестный ключ пропущен' "${SEL[nope]:-}" ''
chk 'неизвестная версия пропущена' "${VER_SEL[python]}" 3.9

# Отметка у пункта «Определить стек по репозиторию»: видна, пока выбор не менялся вручную
DT_MARK=ok DT_MARK_TXT='выбрано по репозиторию x, инструментов: 2'; DT_MARK_SIG=$(_dt_sig)
_dt_mark_on && chk 'отметка видна сразу после определения' 1 1 || chk 'отметка видна сразу после определения' 0 1
SEL[node]=$(( 1 - SEL[node] ))
_dt_mark_on && chk 'ручная смена галочки скрывает отметку' 1 0 || chk 'ручная смена галочки скрывает отметку' 0 0
DT_MARK_SIG=$(_dt_sig); VER_SEL[node]="20 22"
_dt_mark_on && chk 'смена версии скрывает отметку' 1 0 || chk 'смена версии скрывает отметку' 0 0
DT_MARK=''; _dt_mark_on && chk 'без попытки отметки нет' 1 0 || chk 'без попытки отметки нет' 0 0
exit $fail
