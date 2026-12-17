#!/usr/bin/env bash
HERE=$(cd "$(dirname "$0")/../../.." && pwd)
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
chk() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: получено «$2», ожидалось «$3»"; fi; }

check_file() {
  local f=$1 out
  out=$(awk '
    function flush() { if (n > 1) { for (i = 2; i <= n; i++) if (k[i] != k[i-1] + 1) { printf "%s:%d: после %d идёт %d\n", FILENAME, ln[i], k[i-1], k[i]; bad = 1 } } n = 0 }
    {
      line = $0; found = 0
      while (match(line, /"[1-9]\|/)) { found = 1; n++; k[n] = substr(line, RSTART + 1, 1) + 0; ln[n] = NR; line = substr(line, RSTART + RLENGTH) }
      if (!found && $0 !~ /(^|[^a-z])(items|"[rlbm0]\|)/) flush()
    }
    END { flush(); exit bad }' "$f")
  if [[ $? -eq 0 ]]; then ok "$(basename "$f"): цифровые ключи пунктов в коде идут подряд"; else bad "$(basename "$f"): $out"; fi
}
check_file "$HERE/menu-linux.sh"
check_file "$HERE/windows/menu.ps1"

_t() { echo "$1"; }
eval "$(sed -n '/^MENU_DISP=()/,/^tui_menu()/p' "$HERE/linux/tui.sh" | sed '$d')"
eval "$(sed -n '/^plain_menu()/,/^ui_form()/p' "$HERE/menu-linux.sh" | sed '$d')"
B="" RS="" D="" T_DM=""

shown() {
  local i out="" k
  MENU_ITEMS=(); for i in "$@"; do [[ $i == *'|off' ]] || MENU_ITEMS+=("$i"); done
  menu_number "${MENU_ITEMS[@]}"
  for i in "${!MENU_ITEMS[@]}"; do R_MARK=""; _menu_row "$i"; k=${R_MARK%)}; out+="${out:+ }$k"; done
  SHOWN=$out
}
press() {
  local c
  MENU_NBUF=""; CUR=-1; RC=0
  for c in "$@"; do
    if [[ $c == ENTER ]]; then KEY=ENTER; else KEY=CHAR; KCH=$c; fi
    RC=0; _menu_key || RC=$?
    (( RC )) && break
  done
  PICKED=""; (( RC == 1 && CUR >= 0 )) && PICKED=${MENU_ITEMS[CUR]%%|*}
}
consecutive() {
  local d n=0
  for d in $1; do [[ $d =~ ^[0-9]+$ && $d != 0 ]] || continue; n=$(( n + 1 )); [[ $d == "$n" ]] || return 1; done
  return 0
}

summary_items() {
  ACTION=$1 SYS=${2:-1} MENU_LIC_AUTO=0
  eval "$(sed -n '/^step_summary()/,/^}/p' "$HERE/menu-linux.sh" | sed -n '/^  items=("r|/,/"0|\$(_t menu.cancel)||")/p')"
}
for a in install prepare remove:1 remove:2 uninst purge; do
  summary_items "${a%%:*}" "${a#*:}"
  shown "${items[@]}"
  consecutive "$SHOWN" && ok "Linux сводка ($a): номера по порядку на экране — $SHOWN" || bad "Linux сводка ($a): номера с пропуском — $SHOWN"
done
summary_items prepare; shown "${items[@]}"
chk 'Linux сводка prepare: на экране' "$SHOWN" 'r 1 2 l 0'
press 2; chk 'Linux сводка prepare: цифра 2 выбирает «инструменты» (ключ 3)' "$PICKED" 3
summary_items remove 1; shown "${items[@]}"
chk 'Linux сводка remove GitHub: на экране' "$SHOWN" 'r 1 2 3 0'
press 3; chk 'Linux сводка remove: цифра 3 выбирает «токен» (ключ 4)' "$PICKED" 4
press 0; chk 'Linux сводка: 0 — отмена' "$PICKED" 0
press r; chk 'Linux сводка: r — запустить' "$PICKED" r

user_items() {
  local cur=$1 svc=runner; ACTION=$2
  eval "$(sed -n '/^step_user()/,/^}/p' "$HERE/menu-linux.sh" | sed -n '/items=("1|/,/"5|/p' | sed 's/^ *//')"
}
user_items root install; shown "${items[@]}"
chk 'Linux пользователь (root, установка): на экране' "$SHOWN" '1 2 3 4'
press 2; chk 'Linux пользователь (root): цифра 2 — «выбрать существующего» (ключ 3)' "$PICKED" 3
press 4; chk 'Linux пользователь (root): цифра 4 — root (ключ 5)' "$PICKED" 5
user_items alice remove; shown "${items[@]}"
chk 'Linux пользователь (alice, удаление): на экране' "$SHOWN" '1 2 3 4'
press 4; chk 'Linux пользователь (alice, удаление): цифра 4 — root (ключ 5)' "$PICKED" 5
user_items alice install; shown "${items[@]}"
chk 'Linux пользователь (alice, установка): на экране' "$SHOWN" '1 2 3 4 5'

main_items() { eval "$(sed -n '/^step_platform()/,/^}/p' "$HERE/menu-linux.sh" | sed -n '/ui_menu 1 /,/"0|/p' | sed 's/^ *ui_menu 1 "[^"]*" r/items=(/; s/ || return 1$/)/; s/\\$//')"; }
RS_LOG_DIR=/tmp; main_items; shown "${items[@]}"
chk 'Linux главное меню: на экране' "$SHOWN" 'r 1 2 3 4 0'

fin=$(grep -o 'tui_menu 1 "1|$(_t tui.back_to_main_menu)[^|]*||" "2|[^"]*" "l|[^"]*"' "$HERE/linux/tui.sh")
[[ -n $fin ]] && ok 'Linux экран ошибки: пункты 1, 2, l' || bad 'Linux экран ошибки: не найден список 1 / 2 / l'

shown "1|a||" "2|b||" "3|c||" "4|d||" "5|e||" "6|f||" "7|g||" "8|h||" "9|i||" "10|j||" "11|k||" "12|l||" "b|back||"
chk 'длинный список: номера 1–12' "$SHOWN" '1 2 3 4 5 6 7 8 9 10 11 12 b'
press 5; chk 'длинный список: 5 выбирает сразу' "$PICKED" 5
press 1; chk 'длинный список: 1 только ставит курсор (ждёт вторую цифру)' "$RC:$CUR" 0:0
press 1 2; chk 'длинный список: 1 и 2 — пункт 12' "$PICKED" 12
press 1 0; chk 'длинный список: 1 и 0 — пункт 10' "$PICKED" 10
press 1 ENTER; chk 'длинный список: 1 и Enter — пункт 1' "$PICKED" 1
press 1 7; chk 'длинный список: 1 и 7 — нет «17», выбран 7' "$PICKED" 7
press b; chk 'длинный список: буква b' "$PICKED" b
shown "1|a||" "2|b||" "3|c||" "0|back||"
press 0; chk 'короткий список: 0 — свой пункт' "$PICKED" 0
press 9; chk 'короткий список: цифра без пункта ничего не выбирает' "$RC" 0

ask() { local p=$1 d=${2:-}; read -r REPLY; [[ -z $REPLY ]] && REPLY=$d; return 0; }
ask_required() { read -r REPLY; }
warn() { echo "warn $*"; }
out=$(printf '2\n' | { plain_menu "" "1|a||" "2|b||off" "3|c||"; plain_menu_ask; echo "KEY=$MENU_KEY"; })
chk 'без TUI: на экране номера по порядку' "$(grep -o '^  [0-9a-z]*)' <<<"$out" | tr -d ' )' | tr '\n' ' ')" '1 2 '
chk 'без TUI: ввод 2 — пункт с ключом 3' "$(grep -o 'KEY=.*' <<<"$out")" KEY=3
out=$(printf '\n' | { plain_menu 3 "1|a||" "2|b||off" "3|c||"; plain_menu_ask; echo "KEY=$MENU_KEY"; })
chk 'без TUI: Enter берёт пункт по умолчанию' "$(grep -o 'KEY=.*' <<<"$out")" KEY=3
exit $fail
