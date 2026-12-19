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
  MENU_ITEMS=("$@")
  menu_number "${MENU_ITEMS[@]}"
  for i in "${!MENU_ITEMS[@]}"; do R_MARK=""; _menu_row "$i"; k=${R_MARK%)}; out+="${out:+ }$k"; done
  SHOWN=$out
}
press() {
  local c
  CUR=-1; RC=0; MENU_FOOT=foot; TUI_FOOT=foot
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
  eval "$(sed -n '/^step_summary()/,/^}/p' "$HERE/menu-linux.sh" | sed -n '/^  case \$ACTION in/,/"0|\$(_t menu.cancel)||")/p')"
}
for a in install prepare remove:1 remove:2 uninst purge; do
  summary_items "${a%%:*}" "${a#*:}"
  shown "${items[@]}"
  consecutive "$SHOWN" && ok "Linux сводка ($a): номера по порядку на экране — $SHOWN" || bad "Linux сводка ($a): номера с пропуском — $SHOWN"
done
summary_items prepare; shown "${items[@]}"
chk 'Linux сводка prepare: недоступные пункты остаются, номера подряд' "$SHOWN" 'r 1 2 3 4 l 0'
press 3; chk 'Linux сводка prepare: цифра 3 выбирает «инструменты»' "$PICKED" 3
press 2; chk 'Linux сводка prepare: цифра 2 (недоступный пункт) ничего не выбирает' "$RC:$PICKED" 0:
chk 'Linux сводка prepare: причина в подвале' "$TUI_FOOT" menu.item_unavailable_why
press 2 3; chk 'Linux сводка prepare: после причины можно выбрать другой пункт' "$PICKED" 3
R_TEXT="" R_OFF=0; _menu_row 2; chk 'Linux сводка prepare: недоступный пункт серый' "$R_OFF" 1
chk 'Linux сводка prepare: причина в скобках после названия' "$R_TEXT" 'menu.change_user_directory (menu.off_not_in_prepare)'
summary_items remove 1; shown "${items[@]}"
chk 'Linux сводка remove GitHub: на экране' "$SHOWN" 'r 1 2 3 4 l 0'
press 4; chk 'Linux сводка remove GitHub: цифра 4 выбирает «токен»' "$PICKED" 4
summary_items remove 2; shown "${items[@]}"
press 4; chk 'Linux сводка remove GitLab: «токен» недоступен' "$RC:$PICKED" 0:
R_TEXT=""; _menu_row 4; chk 'Linux сводка remove GitLab: причина — только GitHub' "$R_TEXT" 'menu.change_token_registration (menu.off_github_only)'
press 0; chk 'Linux сводка: 0 — отмена' "$PICKED" 0
press r; chk 'Linux сводка: r — запустить' "$PICKED" r

user_items() {
  local cur=$1 svc=runner; ACTION=$2
  eval "$(sed -n '/^step_user()/,/^}/p' "$HERE/menu-linux.sh" | sed -n '/items=("1|/,/"5|/p' | sed 's/^ *//')"
}
user_items root install; shown "${items[@]}"
chk 'Linux пользователь (root, установка): на экране' "$SHOWN" '1 2 3 4 5'
press 2; chk 'Linux пользователь (root): цифра 2 недоступна' "$RC:$PICKED" 0:
press 5; chk 'Linux пользователь (root): цифра 5 — root' "$PICKED" 5
user_items alice remove; shown "${items[@]}"
chk 'Linux пользователь (alice, удаление): на экране' "$SHOWN" '1 2 3 4 5'
press 4; chk 'Linux пользователь (alice, удаление): «создать нового» недоступно' "$RC:$PICKED" 0:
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
press 1; chk 'длинный список: 1 выбирает сразу, без ожидания второй цифры' "$PICKED" 1
press 9; chk 'длинный список: 9 выбирает пункт 9' "$PICKED" 9
press 0; chk 'длинный список: 0 не выбирает пункт 10' "$RC" 0
press b; chk 'длинный список: буква b' "$PICKED" b
shown "1|a||" "2|b||" "3|c||" "0|back||"
press 0; chk 'короткий список: 0 — свой пункт' "$PICKED" 0
press 9; chk 'короткий список: цифра без пункта ничего не выбирает' "$RC" 0

ask() { local p=$1 d=${2:-}; read -r REPLY; [[ -z $REPLY ]] && REPLY=$d; return 0; }
ask_required() { read -r REPLY; }
warn() { echo "warn $*"; }
out=$(printf '2\n3\n' | { plain_menu "" "1|a||" "2|b||off:why" "3|c||"; plain_menu_ask; echo "KEY=$MENU_KEY"; })
chk 'без TUI: недоступный пункт виден, номера по порядку' "$(grep -o '^  [0-9a-z]*)' <<<"$out" | tr -d ' )' | tr '\n' ' ')" '1 2 3 '
chk 'без TUI: причина в скобках' "$(grep -c '^  2) b (why)$' <<<"$out")" 1
chk 'без TUI: ввод 2 — причина, пункт не выбран' "$(grep -o '^warn .*' <<<"$out")" 'warn menu.item_unavailable_why'
chk 'без TUI: затем ввод 3 — пункт 3' "$(grep -o 'KEY=.*' <<<"$out")" KEY=3
out=$(printf '\n' | { plain_menu 3 "1|a||" "2|b||off" "3|c||"; plain_menu_ask; echo "KEY=$MENU_KEY"; })
chk 'без TUI: Enter берёт пункт по умолчанию' "$(grep -o 'KEY=.*' <<<"$out")" KEY=3
exit $fail
