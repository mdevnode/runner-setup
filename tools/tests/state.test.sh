#!/usr/bin/env bash
# Проверка без сети и без root: таблица размеров, оценка места с запасом 5%, журнал установки (снимок каталогов),
# реестр и поиск раннеров. bash tools/tests/state.test.sh
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
source "$(dirname "$0")/../../linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }

chk 'size_of node без версий'      "$(size_of node)" 210
chk 'size_of node, 2 версии'       "$(size_of node 2)" 630
chk 'size_of только Windows'       "$(size_of buildtools)" 0
chk 'size_of нет ключа'            "$(size_of nope)" 0
chk 'size_where jdks'              "$(size_where jdks)" tc
chk 'size_check docker'            "$(size_check docker)" docker
bad=$(awk -F'\t' '!/^#/ && NF && NF != 3' "$RS_SIZES" | head -n1); chk 'packages.tsv: 3 столбца' "$bad" ''

# место: огромная потребность — нехватка (код 1), маленькая — OK; запас 5% объёма учитывается
space_add "$T" 1; RS_RESERVE_PCT=0 space_report >/dev/null; chk 'хватает без запаса' $? 0
SPACE_NEED=(); space_add "$T" 1; RS_RESERVE_PCT=100 space_report >/dev/null; chk 'запас 100% — не хватает' $? 1
SPACE_NEED=(); space_add "$T/нет/такого" 99999999; space_report >/dev/null; chk 'огромная потребность' $? 1
out=$(SPACE_NEED=(); space_add "$T" 10; space_report); [[ $out == *'+5%'* ]]; chk 'в отчёте запас 5%' $? 0

# журнал: новые пути в отслеживаемых каталогах, корни сами не записываются
mkdir -p "$T/w/bin"; touch "$T/w/bin/old"
manifest_init test; snap_take "$T/w/bin" "$T/w/opt"
touch "$T/w/bin/new"; mkdir -p "$T/w/opt/tool"
snap_record
chk 'журнал: новый файл'      "$(grep -c "^path	$T/w/bin/new	" "$MANIFEST")" 1
chk 'журнал: новый каталог'   "$(grep -c "^path	$T/w/opt/tool	" "$MANIFEST")" 1
chk 'журнал: старое не пишется' "$(grep -c "old\$" "$MANIFEST")" 0
chk 'журнал: корень не пишется' "$(grep -c "^path	$T/w/opt$" "$MANIFEST")" 0
manifest_add env K /f; manifest_add env K /f; chk 'журнал без дублей' "$(grep -c '^env' "$MANIFEST")" 1
# группы: запись получает шаг (SEC_FLAG) или MF_GROUP; снимок по шагам — каждому шагу его пути
SEC_FLAG=node; touch "$T/w/bin/nodejs"; snap_record
chk 'журнал: путь с группой шага' "$(grep -c "^path	$T/w/bin/nodejs		node$" "$MANIFEST")" 1
SEC_FLAG=go; touch "$T/w/bin/go"; snap_record
chk 'журнал: следующий шаг — своя группа' "$(grep -c "	go$" "$MANIFEST")" 1
MF_GROUP=runner manifest_add path /usr/local/bin/act_runner; chk 'журнал: MF_GROUP' "$(grep -c "act_runner		runner$" "$MANIFEST")" 1
SEC_FLAG=''; snap_done
mf_split "pkg	x		node"; chk 'mf_split: пустое поле сохраняется' "$MF_T|$MF_A|$MF_B|$MF_G" 'pkg|x||node'
mf_split "env	K	/f"; chk 'mf_split: старая строка без группы' "$MF_T|$MF_A|$MF_B|$MF_G" 'env|K|/f|'

# реестр и поиск раннеров (каталог вне домашних папок — аргумент --dir)
mkdir -p "$T/r1/docker"; printf 'MODE=docker\nCONTAINER=gitlab-runner-x\n' > "$T/r1/docker/.runner-setup"
registry_add gitlab "$(id -un)" "$T/r1"
line=$(runners_scan | grep -F "$T/r1")
chk 'раннер найден по реестру' "$line" "gitlab|$(id -un)|$T/r1|--dir $T/r1|docker"
registry_del "$T/r1"; chk 'запись удалена из реестра' "$(grep -c . "$RS_STATE/runners.tsv")" 0
chk 'площадка по файлам' "$(mkdir -p "$T/r2"; touch "$T/r2/config.sh"; runner_platform "$T/r2")" github

exit $fail
