#!/usr/bin/env bash
# Полноэкранный текстовый интерфейс (TUI) для меню: только bash 4+, stty и ANSI-последовательности —
# ни dialog/whiptail, ни ncurses-библиотек ставить не нужно. Подключается через `source` после common.sh.
#
# Виджеты: tui_list (список с курсором — меню, чекбоксы, дерево), tui_menu, tui_form (поля ввода: текст, скрытый ввод,
# имя с фильтром, флажок, выбор из вариантов), tui_confirm, tui_msg и экран хода установки tui_progress_*.
# Клавиши: ^v PgUp PgDn Home End — перемещение, Enter — выбрать/готово, Esc — назад, Пробел — отметить, Tab — следующее поле.
# Условия работы: интерактивный терминал, TERM не dumb, RUNNER_NONINTERACTIVE и RUNNER_PLAIN не равны 1.
shopt -s extglob

# ── оформление ──
T_FR=$'\e[36m' T_B=$'\e[1m' T_DM=$'\e[2m' T_RV=$'\e[7m' T_G=$'\e[32m' T_Y=$'\e[33m' T_R=$'\e[31m' T_C=$'\e[36m' T_0=$'\e[0m'
TUI_ON=0 TUI_APP="RUNNER SETUP" TUI_TITLE="" TUI_FOOT="" TUI_STEP=0
TUI_STEPS=() TUI_INFO=() BODY=()
TUI_RESIZED=0 TUI_STTY=""
TUI_MIN_W=70 TUI_MIN_H=40   # меньше окна TUI не рассчитан: вместо экрана — просьба увеличить окно, меню продолжится само (клавиши в это время не действуют)
TUI_CUR_ROW=0 TUI_CUR_COL=0   # где показать курсор после отрисовки (0 — скрыть)
# Значки (SPIN, SYM_ELL, SYM_LIC) и обрезка строк (str_fit) — общие, в common.sh

# Тексты интерфейса — _t КЛЮЧ (linux/lang.sh, подключается из common.sh)

tui_size() {
  local s; s=$(stty size 2>/dev/null) || s=""
  [[ $s =~ ^[0-9]+\ [0-9]+$ ]] || s="$(tput lines 2>/dev/null || echo 24) $(tput cols 2>/dev/null || echo 80)"
  TUI_H0=${s% *}; TUI_W0=${s#* }
  TUI_W=$(( TUI_W0 - 1 > 110 ? 110 : TUI_W0 - 1 ))   # последний столбец и строку не трогаем: иначе терминал прокрутит экран
  TUI_H=$(( TUI_H0 - 1 ))
  TUI_IW=$(( TUI_W - 4 ))                            # ширина содержимого внутри рамки «│ … │»
  TUI_BH=$(( TUI_H - 8 ))                            # высота области содержимого
}

# Можно ли включить TUI: иначе меню работает в прежнем режиме «вопрос — ответ»
tui_available() {
  [[ ${RUNNER_NONINTERACTIVE:-0} == 1 || ${RUNNER_PLAIN:-0} == 1 ]] && return 1
  [[ -t 0 && -t 1 ]] || return 1
  [[ -n ${TERM:-} && $TERM != dumb ]] || return 1
  (( BASH_VERSINFO[0] >= 4 )) || return 1
  command -v stty >/dev/null 2>&1 || return 1
  return 0
}

tui_start() {
  (( TUI_ON )) && return 0
  TUI_STTY=$(stty -g 2>/dev/null || true)
  stty -echo -icanon min 1 time 0 2>/dev/null || true
  printf '\e[?1049h\e[?25l\e[?1007l\e[H\e[2J'   # отдельный экран терминала (прокрутка в нём невозможна), курсор скрыт; колесо мыши не превращается в стрелки
  TUI_ON=1
  trap 'TUI_RESIZED=1' WINCH
  tui_size
  return 0
}
tui_stop() {
  tui_busy_stop
  (( TUI_ON )) || return 0
  TUI_ON=0
  printf '\e[0m\e[?25h\e[?1007h\e[?1049l'
  [[ -n $TUI_STTY ]] && stty "$TUI_STTY" 2>/dev/null
  trap - WINCH
  return 0
}

# ── строки ──
tui_rep() { local s; printf -v s '%*s' "$2" ''; REP=${s// /$1}; }
# FIT — текст, обрезанный или дополненный пробелами до ширины $2 (общий str_fit из common.sh)
tui_fit() { str_fit "$@"; }
# VLEN — видимая длина строки (без ANSI-последовательностей)
tui_vlen() { local s=${1//$'\e'\[*([0-9;?])[a-zA-Z]/}; VLEN=${#s}; }
# WRAP — массив строк: текст $1, разбитый по словам на ширину $2
tui_wrap() {
  local text=$1 w=$2 line="" word
  WRAP=()
  for word in $text; do
    if [[ -z $line ]]; then line=$word
    elif (( ${#line} + 1 + ${#word} <= w )); then line+=" $word"
    else WRAP+=("$line"); line=$word; fi
    while (( ${#line} > w )); do WRAP+=("${line:0:w}"); line=${line:w}; done
  done
  [[ -n $line ]] && WRAP+=("$line")
  return 0
}
# Добавить абзац (с переносом) в TUI_INFO; $2 — цвет
tui_info_add() { local l; tui_wrap "$1" $(( TUI_IW - 2 )); for l in "${WRAP[@]}"; do TUI_INFO+=("${2:-}$l${2:+$T_0}"); done; return 0; }

# ── отрисовка рамки ──
# Строка шагов мастера: + пройденные, * текущий, o следующие; если не помещается — у остальных шагов только номера.
tui_stepbar() {
  local i n=${#TUI_STEPS[@]} plain="" s compact=0 sep=" > "
  STEPBAR=""
  (( TUI_STEP > 0 && n > 0 )) || { STEPBAR="$T_DM$TUI_SUB$T_0"; return 0; }
  for i in "${!TUI_STEPS[@]}"; do plain+="+ $((i + 1)) ${TUI_STEPS[i]}"; (( i < n - 1 )) && plain+=$sep; done
  (( ${#plain} > TUI_IW )) && compact=1
  for i in "${!TUI_STEPS[@]}"; do
    if (( i + 1 == TUI_STEP )); then s="$T_B$T_G* $((i + 1)) ${TUI_STEPS[i]}$T_0"
    elif (( compact )); then if (( i + 1 < TUI_STEP )); then s="$T_DM+ $((i + 1))$T_0"; else s="${T_DM}o $((i + 1))$T_0"; fi
    elif (( i + 1 < TUI_STEP )); then s="$T_DM+ $((i + 1)) ${TUI_STEPS[i]}$T_0"
    else s="${T_DM}o $((i + 1)) ${TUI_STEPS[i]}$T_0"; fi
    STEPBAR+=$s; (( i < n - 1 )) && STEPBAR+="$T_DM$sep$T_0"
  done
  return 0
}
TUI_SUB="" SECONDS_TICK=0
tui_line() { # одна строка содержимого в рамке; $1 — строка (может содержать цвета)
  tui_vlen "$1"
  local pad=$(( TUI_IW - VLEN )); (( pad < 0 )) && pad=0
  printf -v LINE '%s│%s %s%s%*s %s│%s\e[K\n' "$T_FR" "$T_0" "$1" "$T_0" "$pad" '' "$T_FR" "$T_0"
}
# Нарисовать экран: TUI_TITLE, BODY (строки не шире TUI_IW), TUI_FOOT
tui_draw() {
  local out=$'\e[H' i app=" $TUI_APP " tag=${MENU_LANG:-ru} title foot
  tag=" ${tag^^} "
  if (( TUI_W0 < TUI_MIN_W || TUI_H0 < TUI_MIN_H )); then
    printf '\e[H\e[2J%s' "$(_t tui.window_too_small_at "$TUI_MIN_W" "$TUI_MIN_H" "${TUI_W0}" "${TUI_H0}")"
    return 0
  fi
  tui_rep ─ $(( TUI_W - 4 - ${#app} - ${#tag} )); out+="$T_FR┌─$T_0$T_B$app$T_0$T_FR$REP$T_0$T_DM$tag$T_0$T_FR─┐$T_0"$'\e[K\n'
  tui_stepbar; tui_line "$STEPBAR"; out+=$LINE
  tui_rep ─ $(( TUI_W - 2 )); out+="$T_FR├$REP┤$T_0"$'\e[K\n'
  tui_fit "$TUI_TITLE" "$TUI_IW"; tui_line "$T_B$FIT"; out+=$LINE
  tui_line ""; out+=$LINE
  for (( i = 0; i < TUI_BH; i++ )); do tui_line "${BODY[i]:-}"; out+=$LINE; done
  tui_rep ─ $(( TUI_W - 2 )); out+="$T_FR├$REP┤$T_0"$'\e[K\n'
  tui_fit "$TUI_FOOT" "$TUI_IW"; tui_line "$T_DM$FIT"; out+=$LINE
  tui_rep ─ $(( TUI_W - 2 )); out+="$T_FR└$REP┘$T_0"$'\e[K'
  out+=$'\e[J'
  if (( TUI_CUR_ROW > 0 )); then out+=$'\e['"$TUI_CUR_ROW;${TUI_CUR_COL}H"$'\e[?25h'; else out+=$'\e[?25l'; fi
  printf '%s' "$out"
  return 0
}

# ── клавиатура ──
# KEY: UP DOWN LEFT RIGHT HOME END PGUP PGDN DEL ENTER ESC TAB BTAB BS SPACE CHAR (символ в KCH) RESIZE
# $1 — таймаут в десятых долях секунды (по умолчанию ждать нажатия); по таймауту KEY=TIMEOUT
tui_key() {
  local c="" c2="" c3="" rest="" ch="" waited=0 to=${1:-0}
  KEY="" KCH=""
  while :; do
    if (( TUI_RESIZED )); then TUI_RESIZED=0; tui_size; KEY=RESIZE; return 0; fi
    if IFS= read -rsn1 -t 0.2 c; then break; fi
    if (( to > 0 )); then waited=$(( waited + 2 )); if (( waited >= to )); then KEY=TIMEOUT; return 0; fi; fi
    if ! [[ -t 0 ]]; then KEY=ESC; return 0; fi
  done
  case $c in
    $'\e')
      if IFS= read -rsn1 -t 0.05 c2; then
        if [[ $c2 == '[' || $c2 == O ]]; then
          IFS= read -rsn1 -t 0.05 c3 || true
          case $c3 in
            A) KEY=UP ;; B) KEY=DOWN ;; C) KEY=RIGHT ;; D) KEY=LEFT ;; H) KEY=HOME ;; F) KEY=END ;; Z) KEY=BTAB ;;
            [0-9]) rest=$c3; while IFS= read -rsn1 -t 0.05 ch; do rest+=$ch; [[ $ch == '~' ]] && break; done
                   case $rest in 1~|7~) KEY=HOME ;; 4~|8~) KEY=END ;; 5~) KEY=PGUP ;; 6~) KEY=PGDN ;; 3~) KEY=DEL ;; *) KEY=NONE ;; esac ;;
            *) KEY=NONE ;;
          esac
        else KEY=ESC; fi
      else KEY=ESC; fi ;;
    ''|$'\n'|$'\r') KEY=ENTER ;;
    $'\t') KEY=TAB ;;
    ' ') KEY=SPACE ;;
    $'\x7f'|$'\b') KEY=BS ;;
    $'\x15') KEY=CTRLU ;;
    *) KEY=CHAR; KCH=$c ;;
  esac
  (( TUI_W0 < TUI_MIN_W || TUI_H0 < TUI_MIN_H )) && { KEY=NONE; KCH=""; }   # окно мало: на экране только просьба увеличить его, клавиши не действуют
  return 0
}

# ── список с курсором ──
# tui_list ROWFN N KEYFN [CUR]
#   ROWFN i  — заполняет R_MARK (метка слева, напр. «[x]», может быть пустой), R_MC (её цвет), R_TEXT, R_NOTE (серым справа),
#              R_OFF=1 — строка недоступна (курсор её пропускает), R_HEAD=1 — заголовок раздела.
#   KEYFN    — получает KEY/KCH и CUR; код 0 — продолжить, 1 — готово (выход), 2 — назад (выход).
#   Над списком — строки TUI_INFO. Результат: CUR; код возврата 0 (готово) или 1 (назад).
tui_list() {
  local rowfn=$1 keyfn=$3 top=0 i bh rc ninfo line mark text tw pos
  local -A rcache=()   # готовые строки: строки зависят только от состояния, которое меняют клавиши keyfn, поэтому кэш сбрасывается после каждого их вызова
  TUI_N=$2; CUR=${4:-0}
  tui_list_fix 1
  while :; do
    ninfo=${#TUI_INFO[@]}
    bh=$(( TUI_BH - ninfo - (ninfo ? 1 : 0) )); (( bh < 3 )) && bh=3
    (( CUR < top )) && top=$CUR
    (( CUR >= top + bh )) && top=$(( CUR - bh + 1 ))
    (( top > 0 && TUI_N - top < bh )) && top=$(( TUI_N > bh ? TUI_N - bh : 0 ))
    BODY=("${TUI_INFO[@]}"); (( ninfo )) && BODY+=("")
    for (( i = top; i < TUI_N && i < top + bh; i++ )); do
      _tui_row "$i"
      if (( R_HEAD )); then tui_fit "$R_TEXT" $(( TUI_IW - 2 )); BODY+=("  $T_B$T_C$FIT$T_0"); continue; fi
      mark=""; [[ -n $R_MARK ]] && mark="$R_MC$R_MARK$T_0 "
      tw=$(( TUI_IW - 2 - ${#R_MARK} - (${#R_MARK} ? 1 : 0) ))
      # пояснение — серым у правого края; если не помещается, текст важнее
      (( ${#R_NOTE} + 12 > tw )) && R_NOTE=""
      if [[ -n $R_NOTE ]]; then tui_fit "$R_TEXT" $(( tw - ${#R_NOTE} - 2 )); text="$FIT  "; else tui_fit "$R_TEXT" "$tw"; text=$FIT; fi
      if (( i == CUR )); then line="$T_C$T_B>$T_0 $mark$T_RV$T_B$text$T_0"
      elif (( R_OFF )); then line="  $mark$T_DM$text$T_0"
      else line="  $mark$text"; fi
      [[ -n $R_NOTE ]] && line+="$T_DM$R_NOTE$T_0"
      BODY+=("$line")
    done
    # прокрутка: позиция в списке
    pos=""; (( TUI_N > bh )) && pos=" · $(( CUR + 1 ))/$TUI_N"
    local f=$TUI_FOOT; TUI_FOOT="$f$pos"; TUI_CUR_ROW=0; tui_draw; TUI_FOOT=$f
    tui_key
    # зажатая стрелка: накопившиеся в очереди нажатия обрабатываем без перерисовки, иначе консоль не успевает за повтором клавиши
    while [[ $KEY == UP || $KEY == DOWN || $KEY == PGUP || $KEY == PGDN ]]; do
      case $KEY in UP) tui_list_move -1 ;; DOWN) tui_list_move 1 ;; PGUP) tui_list_move $(( -bh + 1 )) ;; PGDN) tui_list_move $(( bh - 1 )) ;; esac
      IFS= read -rs -t 0 || { KEY=NONE; break; }
      tui_key
    done
    case $KEY in
      HOME) CUR=0; tui_list_fix 1 ;;
      END)  CUR=$(( TUI_N - 1 )); tui_list_fix -1 ;;
      RESIZE|NONE|TIMEOUT) ;;
      *) rc=0; $keyfn || rc=$?; rcache=()
         (( rc == 1 )) && return 0
         (( rc == 2 )) && return 1 ;;
    esac
  done
}
# Курсор только на доступных строках
# Строка списка: из кэша tui_list, иначе вызов ROWFN (результат — R_MARK R_MC R_TEXT R_NOTE R_OFF R_HEAD)
_tui_row() {
  if [[ -n ${rcache[$1]+x} ]]; then IFS=$'\x1f' read -r R_MARK R_MC R_TEXT R_NOTE R_OFF R_HEAD <<<"${rcache[$1]}"; return 0; fi
  R_MARK="" R_MC="" R_TEXT="" R_NOTE="" R_OFF=0 R_HEAD=0
  $rowfn "$1"
  rcache[$1]="$R_MARK"$'\x1f'"$R_MC"$'\x1f'"$R_TEXT"$'\x1f'"$R_NOTE"$'\x1f'"${R_OFF:-0}"$'\x1f'"${R_HEAD:-0}"
}
tui_list_ok() { _tui_row "$1"; (( ! R_OFF && ! R_HEAD )); }
tui_list_fix() { # $1 — направление поиска доступной строки
  local d=$1 i=$CUR
  (( TUI_N == 0 )) && { CUR=0; return 0; }
  (( i < 0 )) && i=0; (( i >= TUI_N )) && i=$(( TUI_N - 1 ))
  while (( i >= 0 && i < TUI_N )); do tui_list_ok "$i" && { CUR=$i; return 0; }; i=$(( i + d )); done
  i=$CUR; d=$(( -d ))
  while (( i >= 0 && i < TUI_N )); do tui_list_ok "$i" && { CUR=$i; return 0; }; i=$(( i + d )); done
  return 0
}
tui_list_move() {
  local step=$1 d=1 i
  (( step < 0 )) && d=-1
  i=$(( CUR + step ))
  (( i < 0 )) && i=0; (( i >= TUI_N )) && i=$(( TUI_N - 1 ))
  while (( i >= 0 && i < TUI_N )); do tui_list_ok "$i" && { CUR=$i; return 0; }; i=$(( i + d )); done
  return 0
}

# ── меню ──
# tui_menu ПО_УМОЛЧАНИЮ "ключ|текст|пояснение|off" ...  -> MENU_KEY (ключ выбранного пункта); код 1 — Esc (назад).
# Пункты с «off» не показываются; ключ «-» — заголовок раздела.
# Цифра на клавиатуре сразу выбирает пункт с этим ключом.
MENU_ITEMS=()
_menu_row() { local IFS='|' k t n o; read -r k t n o <<<"${MENU_ITEMS[$1]}"; R_TEXT=$t; R_NOTE=$n; [[ $o == off ]] && R_OFF=1; [[ $k == '-' ]] && R_HEAD=1; [[ $k != '-' ]] && R_MARK="$k)"; R_MC=$T_DM; return 0; }
_menu_key() {
  local i k o
  case $KEY in
    ENTER) return 1 ;;
    ESC) return 2 ;;
    CHAR) for i in "${!MENU_ITEMS[@]}"; do IFS='|' read -r k _ _ o <<<"${MENU_ITEMS[i]}"
            if [[ $k == "$KCH" && $o != off ]]; then CUR=$i; return 1; fi; done ;;
  esac
  return 0
}
tui_menu() {
  local def=${1:-} i k start=0
  shift; MENU_ITEMS=()
  for i in "$@"; do [[ $i == *'|off' ]] || MENU_ITEMS+=("$i"); done   # недоступные пункты не показываем
  for i in "${!MENU_ITEMS[@]}"; do k=${MENU_ITEMS[i]%%|*}; [[ $k == "$def" ]] && start=$i; done
  [[ -z $TUI_FOOT ]] && TUI_FOOT="$(_t tui.v_move_enter_next)"
  if tui_list _menu_row ${#MENU_ITEMS[@]} _menu_key "$start" && (( CUR >= 0 && CUR < ${#MENU_ITEMS[@]} )); then MENU_KEY=${MENU_ITEMS[CUR]%%|*}; TUI_FOOT=""; return 0; fi
  TUI_FOOT=""; return 1
}

# Да/нет; $1 — заголовок, $2 — текст, $3 — по умолчанию y|n. Код 0 — да, 1 — нет, 2 — Esc
tui_confirm() {
  TUI_TITLE=$1; TUI_INFO=(); tui_info_add "$2"
  local def=2; [[ ${3:-n} == y ]] && def=1
  tui_menu "$def" "1|$(_t tui.yes)||" "2|$(_t tui.no)||" || { TUI_INFO=(); return 2; }
  TUI_INFO=(); [[ $MENU_KEY == 1 ]]
}
# Сообщение; $1 — заголовок, далее абзацы. Любая клавиша (Enter/Esc) — закрыть.
tui_msg() {
  local p
  TUI_TITLE=$1; shift; TUI_INFO=()
  for p in "$@"; do tui_info_add "$p"; TUI_INFO+=(""); done
  BODY=("${TUI_INFO[@]}"); TUI_FOOT="$(_t tui.enter_continue)"; TUI_CUR_ROW=0
  while :; do tui_draw; tui_key; [[ $KEY == ENTER || $KEY == ESC || $KEY == SPACE ]] && break; done
  TUI_INFO=(); TUI_FOOT=""
  return 0
}

# ── индикатор «идёт проверка» ──
# tui_busy "Что делается" КОМАНДА [АРГУМЕНТЫ] — выполнить команду (функцию) в текущей оболочке, а пока она идёт,
# крутить значок с подписью: в TUI — в правом верхнем углу экрана, без TUI — строкой «| подпись...»; значок появляется,
# только если действие длится дольше 0,5 с.
# Значок рисует фоновый подпроцесс прямо в /dev/tty (не в stdout: не держит каналы $(…)), ввод с клавиатуры
# он не трогает; заканчивается вместе с командой, при выходе меню (tui_busy_stop в trap) и если меню снято.
# Код возврата — код команды.
TUI_BUSY_PID="" TUI_BUSY_ROW=0 TUI_BUSY_COL=0 TUI_BUSY_LEN=0
tui_busy_start() {
  tui_busy_stop
  local txt="$1$SYM_ELL" main=$$ w
  [[ -w /dev/tty ]] || return 0
  if (( TUI_ON )); then
    w=$(( TUI_IW / 2 )); (( ${#txt} + 2 > w )) && { str_fit "$txt" $(( w - 2 )); txt=$FIT; }
    # строка заголовка (4-я: рамка, шаги, разделитель, заголовок); значок — в правом верхнем углу рамки, у правого края
    TUI_BUSY_LEN=$(( ${#txt} + 4 )); TUI_BUSY_ROW=4; TUI_BUSY_COL=$(( TUI_W - 1 - TUI_BUSY_LEN ))
  elif [[ -t 2 ]]; then TUI_BUSY_ROW=0
  else return 0; fi
  (
    trap 'exit 0' TERM; trap '' INT
    local i=0 row=$TUI_BUSY_ROW col=$TUI_BUSY_COL
    sleep 0.5   # короткие действия (до 0,5 с) идут без значка
    while kill -0 "$main" 2>/dev/null; do
      if (( row )); then printf '\e7\e[%d;%dH %s%s%s %s%s \e8' "$row" "$col" "$T_C$T_B" "${SPIN[i]}" "$T_0" "$T_DM$txt" "$T_0"
      else printf '\r  %s%s%s %s\e[K' "$T_C" "${SPIN[i]}" "$T_0" "$txt"; fi
      i=$(( (i + 1) % ${#SPIN[@]} )); sleep 0.12
    done
  ) </dev/null >/dev/tty 2>/dev/null &
  TUI_BUSY_PID=$!
  return 0
}
tui_busy_stop() {
  [[ -n $TUI_BUSY_PID ]] || return 0
  kill -TERM "$TUI_BUSY_PID" 2>/dev/null || true; wait "$TUI_BUSY_PID" 2>/dev/null || true; TUI_BUSY_PID=""
  if (( TUI_BUSY_ROW )); then printf '\e7\e[%d;%dH%*s\e8' "$TUI_BUSY_ROW" "$TUI_BUSY_COL" "$TUI_BUSY_LEN" '' >/dev/tty 2>/dev/null
  else printf '\r\e[K' >/dev/tty 2>/dev/null; fi
  return 0
}
tui_busy() { local rc=0; tui_busy_start "$1"; shift; "$@" || rc=$?; tui_busy_stop; return "$rc"; }

# ── форма ──
# Поля задаются массивами одинаковой длины:
#   FL — подпись, FT — тип (text | secret | name | bool | choice), FV — значение (bool: 1/0; choice: один из вариантов),
#   FO — варианты для choice через «/», FR — обязательное (1/0), FH — подсказка к полю.
# Валидация: функция FORM_CHECK (если задана) возвращает ненулевой код и пишет FORM_ERR / FORM_FOCUS.
# FORM_SHOW (если задана) — функция i -> 0, если поле i сейчас нужно показать (например, «образ» только при executor docker).
# tui_form "Заголовок" -> код 0 (Продолжить) или 1 (Esc).
FL=() FT=() FV=() FO=() FR=() FH=()
FORM_CHECK="" FORM_SHOW="" FORM_ERR="" FORM_ERR0="" FORM_FOCUS=-1 FORM_BTN=""
_form_vis() { [[ -z $FORM_SHOW ]] || $FORM_SHOW "$1"; }
tui_form() {
  local title=$1 n=${#FL[@]} f=0 i lw=0 vw v shown row vis=() ninfo req opts o k j
  local -a cpos=()
  TUI_TITLE=$title
  for (( i = 0; i < n; i++ )); do (( ${#FL[i]} + 2 > lw )) && lw=$(( ${#FL[i]} + 2 )); cpos[i]=${#FV[i]}; done
  (( lw > TUI_IW / 2 )) && lw=$(( TUI_IW / 2 ))
  vw=$(( TUI_IW - lw - 3 ))
  [[ -z $FORM_BTN ]] && FORM_BTN="$(_t tui.continue)"
  FORM_ERR=${FORM_ERR0:-}; FORM_ERR0=""   # FORM_ERR0 — ошибка, с которой форма открывается заново (например, индексация не удалась)
  while :; do
    # видимые поля + кнопка
    vis=(); for (( i = 0; i < n; i++ )); do _form_vis "$i" && vis+=("$i"); done; vis+=(-1)
    (( f >= ${#vis[@]} )) && f=$(( ${#vis[@]} - 1 ))
    ninfo=${#TUI_INFO[@]}
    BODY=("${TUI_INFO[@]}"); (( ninfo )) && BODY+=("")
    TUI_CUR_ROW=0
    for (( j = 0; j < ${#vis[@]}; j++ )); do
      i=${vis[j]}
      if (( i < 0 )); then
        BODY+=("")
        if (( j == f )); then BODY+=("  $T_RV${T_B}[ $FORM_BTN ]$T_0"); else BODY+=("  ${T_B}[ $FORM_BTN ]$T_0"); fi
        continue
      fi
      req=""; (( ${FR[i]:-0} )) && req="*"
      tui_fit "${FL[i]}$req" "$lw"
      if (( j == f )); then row="$T_C$T_B$FIT$T_0 "; else row="$FIT "; fi
      v=${FV[i]}
      case ${FT[i]} in
        bool)   if (( v )); then shown="[x] $(_t tui.yes_2)"; else shown="[ ] $(_t tui.no_2)"; fi; tui_fit "$shown" "$vw" ;;
        choice) opts=""; IFS=/ read -ra o <<<"${FO[i]}"; for k in "${o[@]}"; do if [[ $k == "$v" ]]; then opts+="($k) "; else opts+=" $k  "; fi; done
                tui_fit "< ${opts% } >" "$vw" ;;
        secret) tui_rep * ${#v}; shown=$REP ;;&
        text|name) shown=$v ;;&
        secret|text|name)
          # окно ввода: показываем хвост, если не помещается
          local off=0 cp=${cpos[i]}
          (( cp > vw - 1 )) && off=$(( cp - vw + 1 ))
          shown=${shown:off:vw}; printf -v FIT '%s%*s' "$shown" $(( vw - ${#shown} )) ''
          if (( j == f )); then TUI_CUR_ROW=$(( 6 + ${#BODY[@]} )); TUI_CUR_COL=$(( 3 + lw + 1 + cp - off )); fi ;;
      esac
      if (( j == f )); then row+="$T_RV$FIT$T_0"
      elif [[ -z $v && ${FT[i]} != bool && ${FT[i]} != choice ]]; then row+="$T_DM${FIT// /·}$T_0"   # пустое поле — точками
      else row+=$FIT; fi
      BODY+=("$row")
    done
    # подсказка к текущему полю и ошибка
    BODY+=("")
    i=${vis[f]}
    if [[ -n $FORM_ERR ]]; then tui_wrap "$FORM_ERR" $(( TUI_IW - 2 )); for v in "${WRAP[@]}"; do BODY+=("$T_Y$v$T_0"); done; fi
    if (( i >= 0 )) && [[ -n ${FH[i]:-} ]]; then tui_wrap "${FH[i]}" $(( TUI_IW - 2 )); for v in "${WRAP[@]}"; do BODY+=("$T_DM$v$T_0"); done; fi
    if (( i >= 0 )); then
      case ${FT[i]} in
        bool)   TUI_FOOT="$(_t tui.space_toggle_v_tab)" ;;
        choice) TUI_FOOT="$(_t tui.space_option_v_tab)" ;;
        *)      TUI_FOOT="$(_t tui.type_text_enter_v)" ;;
      esac
    else TUI_FOOT="$(_t tui.enter_continue_back_fields)"; fi
    tui_draw
    tui_key
    case $KEY in
      ESC) TUI_CUR_ROW=0; TUI_FOOT=""; FORM_BTN=""; return 1 ;;
      UP|BTAB) (( f > 0 )) && f=$(( f - 1 )) ;;
      DOWN|TAB) (( f < ${#vis[@]} - 1 )) && f=$(( f + 1 )) ;;
      RESIZE|NONE|TIMEOUT) ;;
      *)
        # Enter в последнем поле сразу отправляет форму
        if (( i >= 0 )) && [[ $KEY == ENTER ]] && (( vis[f + 1] < 0 )); then f=$(( f + 1 )); i=-1; fi
        if (( i < 0 )); then
          if [[ $KEY == ENTER || $KEY == SPACE ]]; then
            FORM_ERR=""; FORM_FOCUS=-1
            for j in "${!vis[@]}"; do k=${vis[j]}; (( k >= 0 )) || continue
              if (( ${FR[k]:-0} )) && [[ -z ${FV[k]} ]]; then FORM_ERR="$(_t tui.fill_field): ${FL[k]}"; f=$j; break; fi; done
            if [[ -z $FORM_ERR && -n $FORM_CHECK ]] && ! $FORM_CHECK; then
              [[ -n $FORM_ERR ]] || FORM_ERR="$(_t tui.check_values)"
              if (( FORM_FOCUS >= 0 )); then for j in "${!vis[@]}"; do (( vis[j] == FORM_FOCUS )) && f=$j; done; fi
            fi
            if [[ -z $FORM_ERR ]]; then TUI_CUR_ROW=0; TUI_FOOT=""; FORM_BTN=""; return 0; fi
          fi
          continue
        fi
        FORM_ERR=""
        case ${FT[i]} in
          bool) [[ $KEY == SPACE || $KEY == LEFT || $KEY == RIGHT ]] && FV[i]=$(( 1 - ${FV[i]:-0} ))
                [[ $KEY == ENTER ]] && f=$(( f + 1 )) ;;
          choice)
            IFS=/ read -ra o <<<"${FO[i]}"; k=0; for j in "${!o[@]}"; do [[ ${o[j]} == "${FV[i]}" ]] && k=$j; done
            case $KEY in RIGHT|SPACE) k=$(( (k + 1) % ${#o[@]} )) ;; LEFT) k=$(( (k + ${#o[@]} - 1) % ${#o[@]} )) ;; ENTER) f=$(( f + 1 )) ;; esac
            FV[i]=${o[k]} ;;
          *)
            v=${FV[i]}; k=${cpos[i]}
            case $KEY in
              ENTER) f=$(( f + 1 )) ;;
              LEFT)  (( k > 0 )) && k=$(( k - 1 )) ;;
              RIGHT) (( k < ${#v} )) && k=$(( k + 1 )) ;;
              HOME)  k=0 ;;
              END)   k=${#v} ;;
              BS)    (( k > 0 )) && { v="${v:0:k-1}${v:k}"; k=$(( k - 1 )); } ;;
              DEL)   (( k < ${#v} )) && v="${v:0:k}${v:k+1}" ;;
              CTRLU) v=""; k=0 ;;
              SPACE|CHAR)
                local c=$KCH; [[ $KEY == SPACE ]] && c=" "
                if [[ ${FT[i]} == name ]]; then c=$(clean_name "$c"); fi   # имя раннера: строчная латиница, цифры, тире — остальное не вводится
                [[ -n $c ]] && { v="${v:0:k}$c${v:k}"; k=$(( k + 1 )); } ;;
            esac
            FV[i]=$v; cpos[i]=$k ;;
        esac ;;
    esac
  done
}
# Сбросить описание формы
form_reset() { FL=() FT=() FV=() FO=() FR=() FH=(); FORM_CHECK="" FORM_SHOW="" FORM_ERR="" FORM_FOCUS=-1 FORM_BTN=""; TUI_INFO=(); return 0; }
# form_add ТИП "Подпись" ЗНАЧЕНИЕ ОБЯЗАТЕЛЬНО "подсказка" [варианты]
form_add() { FT+=("$1"); FL+=("$2"); FV+=("$3"); FR+=("${4:-0}"); FH+=("${5:-}"); FO+=("${6:-}"); return 0; }

# ── ход установки ──
# Каждый этап (создание пользователя, подготовка окружения, установка раннера) запускается в фоне; его экранный вывод
# пишется в файл, а скрипты через RS_EVENTS сообщают о шагах (см. _ev в common.sh). Экран показывает этапы, шаги
# с состоянием и временем, текущую команду и последние строки вывода. L — развернуть/свернуть вывод.
PG_PH=() PG_PS=() PG_PT=()     # этапы: заголовок, состояние (wait|run|ok|warn|fail), время
PG_ROWS=() PG_RS=() PG_RT=()   # шаги текущего этапа: заголовок, состояние, время
PG_OUT="" PG_EV="" PG_LOGS=() PG_FULL=0 PG_CMD="" PG_MSG=""
pg_init() { # $@ — заголовки этапов
  PG_PH=("$@"); PG_PS=(); PG_PT=(); local i; for i in "${!PG_PH[@]}"; do PG_PS[i]='wait'; PG_PT[i]=0; done
  PG_LOGS=(); PG_FULL=0
  local d=${RS_LOG_DIR:-/var/log/runner-setup}; mkdir -p "$d" 2>/dev/null || d=${TMPDIR:-/tmp}
  PG_OUT=$d/menu-$(date +%Y%m%d-%H%M%S).out; : > "$PG_OUT"; chmod 600 "$PG_OUT" 2>/dev/null || true
  return 0
}
pg_add_phase() { PG_PH+=("$1"); PG_PS+=(wait); PG_PT+=(0); return 0; }
_pg_mark() { # $1 состояние -> MK (цветной значок)
  case $1 in
    ok|done) MK="$T_G+$T_0" ;; present) MK="$T_DM=$T_0" ;; warn) MK="$T_Y!$T_0" ;; fail) MK="$T_Rx$T_0" ;;
    run) MK="$T_C${SPIN[$(( SECONDS_TICK % ${#SPIN[@]} ))]}$T_0" ;; *) MK="${T_DM}o$T_0" ;;
  esac
}
_pg_events() { # прочитать новые события этапа
  local line typ a b c
  [[ -s $PG_EV ]] || return 0
  local -a lines; mapfile -t lines < <(tail -n +$(( PG_EVN + 1 )) "$PG_EV")
  for line in "${lines[@]}"; do
    PG_EVN=$(( PG_EVN + 1 ))
    IFS=$'\t' read -r typ a b c <<<"$line"
    case $typ in
      plan) PG_TOTAL=$a; [[ -n $b ]] && _pg_log "$b" ;;
      logfile) _pg_log "$a" ;;
      step) PG_SEC=1; PG_ROWS+=("[$a/$PG_TOTAL] $b"); PG_RS+=(run); PG_RT+=("$(date +%s)"); PG_CMD="" ;;
      done) local k=$(( ${#PG_ROWS[@]} - 1 )); (( k >= 0 )) && { PG_RS[k]=$b; PG_RT[k]=-$c; }; PG_CMD="" ;;
      cmd)  if (( PG_SEC )); then PG_CMD=$a; else PG_ROWS+=("\$ $a"); PG_RS+=(run); PG_RT+=("$(date +%s)"); fi ;;
      res)  if (( ! PG_SEC )); then local k=$(( ${#PG_ROWS[@]} - 1 )); (( k >= 0 )) && { if [[ $a == 0 ]]; then PG_RS[k]=ok; else PG_RS[k]=fail; fi; PG_RT[k]=-$b; }; fi; PG_CMD="" ;;
      msg)  PG_MSG=$a ;;
      warn) PG_MSG="! $a"; PG_WARN=$(( PG_WARN + 1 )) ;;
      err)  PG_MSG="x $a" ;;
      ask)  PG_ASKQ+=("$a") ;;   # скрипт ждёт ответа на вопрос о лицензии (linux/licenses.sh, lic_ask)
      lic)  PG_MSG="$SYM_LIC $c" ;;
    esac
  done
  return 0
}
_pg_log() { local x; for x in "${PG_LOGS[@]}"; do [[ $x == "$1" ]] && return 0; done; PG_LOGS+=("$1"); return 0; }
_pg_dur() { local s=$1; if (( s < 60 )); then DUR="${s}$(_t tui.s)"; else printf -v DUR '%d:%02d' $(( s / 60 )) $(( s % 60 )); fi; }
_pg_draw() { # $1 — статус внизу
  local i now line nrows stepsh logh start mk t w
  now=$(date +%s); SECONDS_TICK=$(( SECONDS_TICK + 1 ))
  BODY=()
  # этапы — одной строкой; если не помещаются, первые сворачиваются в SYM_ELL
  local plain=""
  line=""
  for (( i = ${#PG_PH[@]} - 1; i >= 0; i-- )); do
    if (( ${#plain} + ${#PG_PH[i]} + 7 > TUI_IW )) && [[ -n $plain ]]; then line="$T_DM$SYM_ELL  >  $T_0$line"; break; fi
    _pg_mark "${PG_PS[i]}"
    if [[ -n $plain ]]; then line="$MK ${PG_PH[i]}$T_DM  >  $T_0$line"; plain="x ${PG_PH[i]}  >  $plain"; else line="$MK ${PG_PH[i]}"; plain="x ${PG_PH[i]}"; fi
  done
  BODY+=("$line" "")
  nrows=${#PG_ROWS[@]}
  if (( PG_FULL )); then stepsh=0; else stepsh=$(( (TUI_BH - 4) / 2 )); (( stepsh > nrows )) && stepsh=$nrows; (( stepsh < 1 )) && stepsh=1; fi
  logh=$(( TUI_BH - 4 - stepsh ))
  if (( ! PG_FULL )); then
    start=$(( nrows - stepsh )); (( start < 0 )) && start=0
    # держим в окне текущий шаг и пару предыдущих
    for (( i = start; i < nrows; i++ )); do
      _pg_mark "${PG_RS[i]}"; mk=$MK
      if (( PG_RT[i] < 0 )); then _pg_dur $(( -PG_RT[i] )); else _pg_dur $(( now - PG_RT[i] )); fi
      w=$(( TUI_IW - 4 - ${#DUR} )); tui_fit "${PG_ROWS[i]}" "$w"
      if [[ ${PG_RS[i]} == run ]]; then t="$T_B$FIT$T_0"; else t=$FIT; fi
      BODY+=("$mk $t $T_DM$DUR$T_0")
    done
    if (( nrows == 0 )); then tui_fit "${PG_MSG:-$(_t tui.waiting_output)$SYM_ELL}" "$TUI_IW"; BODY+=("$T_DM$FIT$T_0"); fi
    if [[ -n $PG_CMD ]]; then tui_fit "  \$ $PG_CMD" "$TUI_IW"; BODY+=("$T_DM$FIT$T_0"); else BODY+=(""); fi
  fi
  tui_rep ─ "$TUI_IW"; BODY+=("$T_DM$REP$T_0")
  # последние строки вывода
  local -a tail_lines; mapfile -t tail_lines < <(tail -n "$logh" "$PG_OUT" 2>/dev/null | sed -E $'s/\e\\[[0-9;?]*[a-zA-Z]//g; s/\r//g')
  for line in "${tail_lines[@]}"; do
    tui_fit "$line" "$TUI_IW"; t=$FIT
    case $line in
      *'[OK]'*|*'[+]'*) t="$T_G$t$T_0" ;; *'[!!]'*|*'[x]'*) t="$T_R$t$T_0" ;; *'[!]'*) t="$T_Y$t$T_0" ;;
      *'[=]'*|*'$ '*|*'| '*) t="$T_DM$t$T_0" ;; *'['*/*']'*) t="$T_B$t$T_0" ;;
    esac
    BODY+=("$t")
  done
  TUI_FOOT=$1
  TUI_CUR_ROW=0; tui_draw
  return 0
}
# pg_run НОМЕР_ЭТАПА КОМАНДА [АРГ...] — выполнить этап с живым экраном; код возврата — код команды
pg_run() {
  local ph=$1 pid rc=0 t0 foot
  shift
  PG_EV=$(mktemp "${TMPDIR:-/tmp}/rs-events.XXXXXX"); PG_EVN=0
  PG_ROWS=() PG_RS=() PG_RT=() PG_CMD="" PG_MSG="" PG_SEC=0 PG_TOTAL="?" PG_WARN=0
  PG_PS[ph]=run; t0=$(date +%s)
  printf '\n── %s ──\n' "${PG_PH[ph]}" >> "$PG_OUT"
  # Вопросы о лицензиях во время этапа: скрипт пишет событие ask ID и ждёт файл ID.ans в каталоге RS_ASK,
  # меню показывает окно (функция pg_ask, если она есть; без неё — «нет») и пишет ответ y|n.
  local askd q; askd=$(mktemp -d "${TMPDIR:-/tmp}/rs-ask.XXXXXX"); PG_ASKQ=()
  # Новая группа процессов (setsid): Ctrl+C в меню останавливает этап целиком, включая apt/curl
  if command -v setsid >/dev/null 2>&1; then
    RS_ASK=$askd RS_EVENTS=$PG_EV RUNNER_NONINTERACTIVE=1 setsid "$@" </dev/null >>"$PG_OUT" 2>&1 &
  else
    RS_ASK=$askd RS_EVENTS=$PG_EV RUNNER_NONINTERACTIVE=1 "$@" </dev/null >>"$PG_OUT" 2>&1 &
  fi
  pid=$!; PG_PID=$pid
  foot="$(_t tui.l_full_output_steps)"
  while kill -0 "$pid" 2>/dev/null; do
    _pg_events
    while (( ${#PG_ASKQ[@]} )); do
      q=${PG_ASKQ[0]}; PG_ASKQ=("${PG_ASKQ[@]:1}"); REPLY=n
      declare -F pg_ask >/dev/null && pg_ask "$q"
      printf '%s\n' "$REPLY" > "$askd/$q.tmp" && mv -f "$askd/$q.tmp" "$askd/$q.ans"
    done
    TUI_TITLE="${PG_PH[ph]} · $(( $(date +%s) - t0 ))$(_t tui.s)"
    _pg_draw "$foot"
    tui_key 3
    case $KEY in CHAR) [[ $KCH == [lLдД] ]] && PG_FULL=$(( 1 - PG_FULL )) ;; esac
  done
  wait "$pid" || rc=$?
  PG_PID=""; TUI_FOOT=""
  _pg_events
  PG_PT[ph]=$(( $(date +%s) - t0 ))
  local k fails=0
  for k in "${PG_RS[@]}"; do [[ $k == fail ]] && fails=$(( fails + 1 )); done
  if (( rc != 0 )); then PG_PS[ph]=fail; elif (( fails || PG_WARN )); then PG_PS[ph]=warn; else PG_PS[ph]=ok; fi
  rm -f "$PG_EV"; rm -rf "$askd"
  return $rc
}
# Прервать текущий этап (Ctrl+C)
pg_abort() { [[ -n ${PG_PID:-} ]] && { kill -TERM -- "-$PG_PID" 2>/dev/null || kill -TERM "$PG_PID" 2>/dev/null; }; return 0; }
# Итоговый экран: этапы, время, логи; Enter — дальше (главное меню)
pg_finish() {
  local i line
  TUI_TITLE=$1; BODY=()
  for i in "${!PG_PH[@]}"; do
    _pg_mark "${PG_PS[i]}"; _pg_dur "${PG_PT[i]}"
    case ${PG_PS[i]} in fail) line="$(_t tui.failed)" ;; warn) line="$(_t tui.with_warnings)" ;; ok) line="$(_t tui.done)" ;; *) line="$(_t tui.not_run)" ;; esac
    tui_fit "${PG_PH[i]}" $(( TUI_IW - 30 )); BODY+=("$MK $FIT $T_DM$line · $DUR$T_0")
  done
  BODY+=("")
  [[ ${#PG_LOGS[@]} -gt 0 ]] && BODY+=("$(_t tui.detailed_command_log)")
  for line in "${PG_LOGS[@]}"; do BODY+=("  $T_DM$line$T_0"); done
  BODY+=("$(_t tui.screen_output)" "  $T_DM$PG_OUT$T_0")
  [[ -n ${2:-} ]] && { BODY+=(""); tui_wrap "$2" $(( TUI_IW - 2 )); for line in "${WRAP[@]}"; do BODY+=("$T_Y$line$T_0"); done; }
  TUI_FOOT="$(_t tui.enter_main_menu_summary)"
  while :; do
    TUI_CUR_ROW=0; tui_draw; tui_key
    case $KEY in
      ENTER|ESC) break ;;
      CHAR) if [[ $KCH == [lLдД] ]]; then pg_view_out; TUI_TITLE=$1; fi ;;
    esac
  done
  return 0
}
# Просмотр экранного вывода с прокруткой
pg_view_out() {
  local -a all; local top i n save=("${BODY[@]}") sfoot=$TUI_FOOT
  mapfile -t all < <(sed -E $'s/\e\\[[0-9;?]*[a-zA-Z]//g; s/\r//g' "$PG_OUT")
  n=${#all[@]}; top=$(( n > TUI_BH ? n - TUI_BH : 0 ))
  TUI_TITLE="$(_t tui.install_output)"
  TUI_FOOT="$(_t tui.v_pgup_pgdn_home)"
  while :; do
    BODY=(); for (( i = top; i < top + TUI_BH && i < n; i++ )); do tui_fit "${all[i]}" "$TUI_IW"; BODY+=("$FIT"); done
    tui_draw; tui_key
    case $KEY in
      UP) (( top > 0 )) && top=$(( top - 1 )) ;; DOWN) (( top + TUI_BH < n )) && top=$(( top + 1 )) ;;
      PGUP) top=$(( top - TUI_BH )); (( top < 0 )) && top=0 ;; PGDN) top=$(( top + TUI_BH )); (( top + TUI_BH > n )) && top=$(( n > TUI_BH ? n - TUI_BH : 0 )) ;;
      HOME) top=0 ;; END) top=$(( n > TUI_BH ? n - TUI_BH : 0 )) ;;
      ESC|ENTER) break ;; CHAR) [[ $KCH == [qQlLйЙдД] ]] && break ;;
    esac
  done
  BODY=("${save[@]}"); TUI_FOOT=$sfoot
  return 0
}
# После выхода из TUI: итог этапов в обычном терминале (остаётся в истории)
pg_print_summary() {
  local i mk
  printf '\n%s%s%s\n' "$T_B" "$(_t tui.menu_summary)" "$T_0"
  for i in "${!PG_PH[@]}"; do
    case ${PG_PS[i]} in ok) mk="${T_G}[OK]$T_0" ;; warn) mk="${T_Y}[!]$T_0 " ;; fail) mk="${T_R}[!!]$T_0" ;; *) mk="${T_DM}[ ]$T_0 " ;; esac
    _pg_dur "${PG_PT[i]}"; printf '  %s %s %s(%s)%s\n' "$mk" "${PG_PH[i]}" "$T_DM" "$DUR" "$T_0"
  done
  # итоговые таблицы самих скриптов (из экранного вывода)
  awk -v h="$(_t common.summary)" 'index($0, h){p=1} /^── /{p=0} p' "$PG_OUT" 2>/dev/null | sed 's/^/  /' || true
  for i in "${PG_LOGS[@]}"; do printf '  %s%s %s%s\n' "$T_DM" "$(_t tui.command_log)" "$i" "$T_0"; done
  printf '  %s%s %s%s\n' "$T_DM" "$(_t tui.screen_output)" "$PG_OUT" "$T_0"
  return 0
}
