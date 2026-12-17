#!/usr/bin/env bash
# Проверка нумерации пунктов мастера: цифровые ключи списков идут подряд (1, 2, 3 …) и в подсказках стоят в том же порядке, что на экране.
# Читает menu-linux.sh и windows/menu.ps1 как текст: список пунктов — подряд идущие строки с «"ЦИФРА|…» (ключи r, l, b, m и 0 не считаются).
#   bash tools/tests/menu-numbering.test.sh
HERE=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

check_file() { # файл
  local f=$1 out
  out=$(awk '
    function flush() { if (n > 1) { for (i = 2; i <= n; i++) if (k[i] != k[i-1] + 1) { printf "%s:%d: после %d идёт %d\n", FILENAME, ln[i], k[i-1], k[i]; bad = 1 } } n = 0 }
    {
      line = $0; found = 0
      while (match(line, /"[1-9]\|/)) { found = 1; n++; k[n] = substr(line, RSTART + 1, 1) + 0; ln[n] = NR; line = substr(line, RSTART + RLENGTH) }
      if (!found && $0 !~ /(^|[^a-z])(items|"[rlbm0]\|)/) flush()
    }
    END { flush(); exit bad }' "$f")
  if [[ $? -eq 0 ]]; then ok "$(basename "$f"): цифровые ключи пунктов идут подряд"; else bad "$(basename "$f"): $out"; fi
}
check_file "$HERE/menu-linux.sh"
check_file "$HERE/windows/menu.ps1"

# Подсказки сводки: числа перед « — » растут слева направо (1, 2, 3, 4), 0 — в конце
for l in ru en; do
  for key in menu.enter_run_2_user menu.enter_run_2_user_2; do
    line=$(grep -m1 "^$key=" "$HERE/data/lang/$l.lang"); nums=$(grep -o '[0-9] —' <<<"$line" | tr -d ' —' | tr -d '\n')
    [[ $nums == 12340 ]] && ok "$l $key: порядок $nums" || bad "$l $key: порядок «$nums», ожидалось 12340"
  done
done

# Экран сводки: порядок пунктов в коде совпадает с подсказкой (r, 1, 2, 3, 4, l, 0)
for f in "$HERE/menu-linux.sh" "$HERE/windows/menu.ps1"; do
  seq=$(awk '/menu\.review_settings/ { on = 1 } on && match($0, /"[r0-9l]\|/) { printf "%s", substr($0, RSTART + 1, 1) } /menu\.cancel/ && on { exit }' "$f")
  [[ $seq == r1234l0 || $seq == r12340 ]] && ok "$(basename "$f"): сводка r…0 в порядке ($seq)" || bad "$(basename "$f"): порядок пунктов сводки «$seq»"
done
exit $fail
