#!/usr/bin/env bash
# Проверка текстов интерфейса (data/lang/*.lang) без сети и без root: bash tools/tests/lang.test.sh
#  - в каждом языке те же ключи, что в русском, и те же подстановки {1}, {2} …;
#  - каждый ключ из кода (_t КЛЮЧ, T КЛЮЧ, подписи «@КЛЮЧ», ключи из каталогов лицензий, действий и групп) есть в файлах;
#  - в файлах нет ключей, которых код не использует;
#  - в коде не осталось текстов вида _t 'по-русски' 'English' и старых функций _l, _fl, _tt, L, TT, Get-ForgeText.
set -u
HERE=$(cd "$(dirname "$0")/../.." && pwd); cd "$HERE" || exit 1
export LC_ALL=C.UTF-8
fail=0
bad() { echo "FAIL $*"; fail=1; }
CODE=(menu-linux.sh linux/*.sh windows/*.ps1)
keys() { sed -n 's/^\([^#=][^=]*\)=.*/\1/p' "$1" | sort; }
phs() { grep -o '{[0-9]}' <<<"$1" | sort -u | tr -d '\n'; }

# 1. одинаковые ключи и подстановки во всех языках
[[ -r data/lang/ru.lang ]] || { echo "FAIL нет data/lang/ru.lang"; exit 1; }
dups=$(keys data/lang/ru.lang | uniq -d); [[ -z $dups ]] || bad "ru: повторяются ключи: $dups"
for f in data/lang/*.lang; do
  [[ $f == data/lang/ru.lang ]] && continue
  d=$(diff <(keys data/lang/ru.lang) <(keys "$f") | grep '^[<>]')
  if [[ -n $d ]]; then bad "$f: ключи отличаются от ru (< только в ru, > только в $f):"; echo "$d" | head -n 20
  else echo "ok   $f: те же $(keys "$f" | wc -l) ключей, что в ru"; fi
  dups=$(keys "$f" | uniq -d); [[ -z $dups ]] || bad "$f: повторяются ключи: $dups"
  declare -A RU=() OT=()
  while IFS= read -r l; do [[ $l == \#* || $l != *=* ]] && continue; RU[${l%%=*}]=${l#*=}; done < data/lang/ru.lang
  while IFS= read -r l; do [[ $l == \#* || $l != *=* ]] && continue; OT[${l%%=*}]=${l#*=}; done < "$f"
  n=0
  for k in "${!RU[@]}"; do
    [[ -n ${OT[$k]+x} ]] || continue
    [[ $(phs "${RU[$k]}") == "$(phs "${OT[$k]}")" ]] || { bad "$f: $k — другие подстановки {N}, чем в ru"; n=1; }
  done
  (( n )) || echo "ok   $f: подстановки {N} совпадают с ru"
  unset RU OT
done

# 2. ключи, которые использует код
USED=$(
  # прямые вызовы: _t КЛЮЧ / T КЛЮЧ (КЛЮЧ — с точкой, без кавычек)
  grep -h -o -E '(^|[^A-Za-z0-9_$.:-])(_t|T) +[a-z][a-z0-9_]*(\.[a-z0-9_]+)+' "${CODE[@]}" | sed -E 's/.*(_t|T) +//'
  # подписи стеков «@КЛЮЧ» (menu-linux.sh, windows/menu.ps1)
  grep -h -o -E "[=\"']@[a-z][a-z0-9_]*(\.[a-z0-9_]+)+" menu-linux.sh windows/menu.ps1 | sed 's/^..//'
  # подписи пунктов меню «@КЛЮЧ» из каталога (data/catalog/stacks.tsv, 4-й столбец)
  awk -F'\t' '!/^#/ && $4 ~ /^@/ { print substr($4, 2) }' data/catalog/stacks.tsv
  # каталоги лицензий и действий: lic.linux.ID.terms|note, act.linux.ID, lic.win.ID.terms|note, act.win.ID
  for id in $(awk -F'\t' '!/^#/ && $1 == "lic" && $2 == "linux" { print $3 }' data/catalog/licenses.tsv); do echo "lic.linux.$id.terms"; echo "lic.linux.$id.note"; done
  for id in $(awk -F'\t' '!/^#/ && $1 == "act" && $2 == "linux" { print $3 }' data/catalog/licenses.tsv); do echo "act.linux.$id"; done
  for id in $(awk -F'\t' '!/^#/ && $1 == "lic" && $2 == "windows" { print $3 }' data/catalog/licenses.tsv); do echo "lic.win.$id.terms"; echo "lic.win.$id.note"; done
  for id in $(awk -F'\t' '!/^#/ && $1 == "act" && $2 == "windows" { print $3 }' data/catalog/licenses.tsv); do echo "act.win.$id"; done
  # группы инструментов Windows: T "menu.group_$g" по ключам $script:Groups
  for g in $(sed -n '/^\$script:Groups = \[ordered\]@{/,/^}/s/^ *\([a-z]*\) *=.*/\1/p' windows/menu.ps1); do echo "menu.group_$g"; done
  echo lang.name   # название языка в меню выбора
)
USED=$(sort -u <<<"$USED")
missing=$(comm -23 <(echo "$USED") <(keys data/lang/ru.lang))
if [[ -n $missing ]]; then bad "ключи из кода, которых нет в data/lang/ru.lang:"; echo "$missing" | head -n 20
else echo "ok   все $(wc -l <<<"$USED") ключей из кода есть в data/lang/ru.lang"; fi
unused=$(comm -13 <(echo "$USED") <(keys data/lang/ru.lang))
if [[ -n $unused ]]; then bad "ключи в data/lang/ru.lang, которые код не использует:"; echo "$unused" | head -n 20
else echo "ok   в data/lang/ru.lang нет неиспользуемых ключей"; fi

# 3. тексты в коде — только через ключи
old=$(grep -n -P '(^|[^A-Za-z0-9_$.:-])(_t|_l|_fl|_tt|T|L|TT|Get-ForgeText) +[\x22\x27][^\x22\x27]*[\x{0400}-\x{04FF}]' "${CODE[@]}" | grep -v -E '^[^:]+:[0-9]+:\s*#')
if [[ -n $old ]]; then bad "текст прямо в коде вместо ключа:"; echo "$old" | head -n 10; else echo "ok   в коде нет текстов вида _t 'по-русски' 'English'"; fi
defs=$(grep -n -E '^\s*(_l|_fl|_tt)\(\)|^\s*function (L|TT|Get-ForgeText)\b' "${CODE[@]}")
if [[ -n $defs ]]; then bad "остались старые функции перевода:"; echo "$defs"; else echo "ok   старых функций _l, _fl, _tt, L, TT, Get-ForgeText нет"; fi

# 4. загрузка: _t на каждом языке отдаёт текст, а не ключ; подстановки работают
source linux/lang.sh
for f in data/lang/*.lang; do
  c=${f##*/}; c=${c%.lang}
  v=$(MENU_LANG=$c _t lang.name); [[ -n $v && $v != lang.name ]] || bad "$c: _t lang.name вернул «$v»"
done
v=$(MENU_LANG=ru _t common.task_started_log_ephemeral 'r1' 'C:\d'); [[ $v == *'r1'*'C:\d\ephemeral.log'* ]] || bad "подстановка {1}/{2}: «$v»"
v=$(MENU_LANG=xx _t menu.state_checking); [[ $v == "$(MENU_LANG=ru _t menu.state_checking)" ]] || bad "нет языка xx — должен быть русский текст: «$v»"
(( fail )) || echo "ok   _t: все языки загружаются, подстановки и запасной русский работают"
exit $fail
