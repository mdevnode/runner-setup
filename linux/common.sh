#!/usr/bin/env bash
# Общие функции для скриптов раннеров. Подключается через `source`.
set -euo pipefail
export LC_ALL=C.UTF-8

export DEBIAN_FRONTEND=noninteractive
# needrestart (Ubuntu 22.04+) после apt: только список служб, без окна-вопроса и без перезапуска служб посреди установки
export NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 UCF_FORCE_CONFFOLD=1

# ── вывод установки ──
# Язык сообщений о ходе установки: MENU_LANG=ru|en (задаёт меню), по умолчанию русский.
_l() { [[ ${MENU_LANG:-ru} == en ]] && printf '%s' "$2" || printf '%s' "$1"; }
if [[ -t 1 ]]; then C_B=$'\033[1;34m' C_Y=$'\033[1;33m' C_R=$'\033[1;31m' C_G=$'\033[1;32m' C_D=$'\033[2m' C_H=$'\033[1m' C_0=$'\033[0m'
else C_B='' C_Y='' C_R='' C_G='' C_D='' C_H='' C_0=''; fi
_IND=''   # отступ сообщений внутри шага установки
# ── общее для скриптов и меню: символы интерфейса, обрезка строк, имена токенов ──
# Только ASCII: в части консолей (cp866, старые шрифты) символы вроде «…», «§», «✓» и кадров braille выводятся как «?».
# Новые значки добавлять сюда, а не в строки; tests/ascii-ui.test.sh проверяет, что других нет.
SYM_ELL='...'               # многоточие: обрезанный текст, «идёт…»
SYM_LIC='!'                 # пометка лицензионного соглашения
SPIN=('|' '/' '-' '\')      # кадры значка ожидания (tui_busy, экран хода установки)
# str_fit ТЕКСТ ШИРИНА → FIT: текст, обрезанный (с SYM_ELL) или дополненный пробелами до ширины (в символах, без подпроцесса)
str_fit() {
  local s=$1 w=$2
  (( w < 1 )) && { FIT=""; return 0; }
  if (( ${#s} > w )); then if (( w > ${#SYM_ELL} )); then s="${s:0:w-${#SYM_ELL}}$SYM_ELL"; else s=${s:0:w}; fi; fi
  printf -v FIT '%s%*s' "$s" $(( w - ${#s} )) ''
}
_pad() { str_fit "$1" "$2"; printf '%s' "$FIT"; }   # то же, выводом: "$(_pad ТЕКСТ ШИРИНА)"
# str_fit2 ТЕКСТ ШИРИНА → FIT1 FIT2: две строки по ШИРИНЕ (подсказки клавиш внизу экрана). Текст делится по « · »:
# если он не влезает в одну строку — на две части примерно поровну (по границе подсказок); что не влезло и так,
# обрезается (str_fit).
str_fit2() {
  local s=$1 w=$2 rest=$1 p a="" b="" k best=-1 bd n i
  local -a parts=()
  while [[ -n $rest ]]; do
    if [[ $rest == *" · "* ]]; then parts+=("${rest%%" · "*}"); rest=${rest#*" · "}; else parts+=("$rest"); rest=""; fi
  done
  n=${#parts[@]}
  if (( ${#s} <= w || n < 2 )); then str_fit "$s" "$w"; FIT1=$FIT; str_fit "" "$w"; FIT2=$FIT; return 0; fi
  for (( k = 1; k < n; k++ )); do   # граница после k-й подсказки: самая длинная из двух строк — как можно короче
    a=${parts[0]}; for (( i = 1; i < k; i++ )); do a+=" · ${parts[i]}"; done
    b=${parts[k]}; for (( i = k + 1; i < n; i++ )); do b+=" · ${parts[i]}"; done
    p=$(( ${#a} > ${#b} ? ${#a} : ${#b} ))
    if (( best < 0 || p < bd )); then best=$k; bd=$p; fi
  done
  a=${parts[0]}; for (( i = 1; i < best; i++ )); do a+=" · ${parts[i]}"; done
  b=${parts[best]}; for (( i = best + 1; i < n; i++ )); do b+=" · ${parts[i]}"; done
  str_fit "$a" "$w"; FIT1=$FIT; str_fit "$b" "$w"; FIT2=$FIT
}
# Имена токенов — единые во всех текстах (решение владельца, PR #27): RUNNER_API_TOKEN и RUNNER_TOKEN
tok_pat()    { _l "личный токен (PAT)" "personal access token (PAT)"; }
tok_runner() { _l "токен self-hosted раннера" "self-hosted runner token"; }
tok_field()  { if [[ $1 == auto ]]; then printf '%s: %s' "$(_l Автоматически Automatic)" "$(tok_pat)"; else printf '%s: %s' "$(_l Вручную Manual)" "$(tok_runner)"; fi; }   # подпись поля формы
# лицензионные соглашения сторонних компаний (каталог и вопрос на шаге)
source "$(dirname "${BASH_SOURCE[0]}")/licenses.sh"

# События для экрана хода установки в меню (TUI): если задан RS_EVENTS, в этот файл пишутся строки «тип<TAB>поля».
# plan N ЛОГ · logfile ЛОГ · step n Заголовок · done n состояние секунды · cmd команда · res код секунды · msg/warn/err текст
# ask ID (ждём ответ о лицензии в RS_ASK/ID.ans) · lic ID y|n текст
_ev() { [[ -n ${RS_EVENTS:-} ]] || return 0; local IFS=$'\t' a=("$@"); a=("${a[@]//[$'\t\n']/ }"); printf '%s\n' "${a[*]}" >> "$RS_EVENTS" 2>/dev/null || true; }

log()  { printf '%s%s[+]%s %s\n' "$_IND" "$C_B" "$C_0" "$*"; _ev msg "$*"; }
warn() { printf '%s%s[!]%s %s\n' "$_IND" "$C_Y" "$C_0" "$*" >&2; _ev warn "$*"; [[ -n ${SEC_CUR:-} ]] && SEC_WARN=1; return 0; }
die()  { printf '%s%s[x]%s %s\n' "$_IND" "$C_R" "$C_0" "$*" >&2; _ev err "$*"; exit 1; }

# Полный вывод команд пишется в лог; на экран — только команда и одна строка результата.
RS_LOG_DIR=${RS_LOG_DIR:-/var/log/runner-setup}
RS_LOG=${RS_LOG:-}
_EV_LOG=0
_log_init() {
  if [[ -z $RS_LOG ]]; then
    mkdir -p "$RS_LOG_DIR" 2>/dev/null || RS_LOG_DIR=${TMPDIR:-/tmp}
    RS_LOG=$RS_LOG_DIR/install-$(date +%Y%m%d-%H%M%S).log
    : >> "$RS_LOG"; chmod 600 "$RS_LOG" 2>/dev/null || true
    export RS_LOG
  fi
  (( _EV_LOG )) || { _EV_LOG=1; _ev logfile "$RS_LOG"; }
  return 0
}
# Время в читаемом виде: 7 с, 2 мин 05 с
_dur() { local s=$1; if (( s < 60 )); then printf '%s %s' "$s" "$(_l с s)"; else printf '%d %s %02d %s' $((s/60)) "$(_l мин m)" $((s%60)) "$(_l с s)"; fi; }
# Скрыть секреты в показываемой команде: значения после --token/--password/... и user:pass@ в URL
mask_cmd() {
  local out=() hide=0 a
  for a in "$@"; do
    if (( hide )); then out+=('***'); hide=0; continue; fi
    case ${a,,} in
      --*token|--*password|--*secret|--pat|-p) out+=("$a"); hide=1 ;;
      --*token=*|--*password=*|--*secret=*) out+=("${a%%=*}=***") ;;
      *://*:*@*) out+=("$(sed -E 's#(://[^:/]+):[^@]*@#\1:***@#' <<<"$a")") ;;
      *) [[ $a == *' '* ]] && out+=("'$a'") || out+=("$a") ;;
    esac
  done
  printf '%s' "${out[*]}"
}

# Шаги установки: section ФЛАГ "Заголовок" — печатает «[n/N] Заголовок», если флаг включён.
# ФЛАГ — имя переменной (NODE=1) или ключ ON[...] (on jdks). N считается по вызовам section в скрипте.
SEC_N=0 SEC_TOTAL=0 SEC_CUR='' SEC_T0=0 SEC_WARN=0 SEC_OK=0 SEC_FAIL=0 SEC_PRESENT=0 SEC_SKIP=0
SUM_ROWS=()
flag_on() { local v=${1^^}; [[ ${!v:-0} == 1 ]] && return 0; [[ ${ON[${1,,}]:-0} == 1 ]] 2>/dev/null; }
plan_init() { # $1 — путь к скрипту с вызовами section
  local f
  _log_init
  SEC_TOTAL=0
  for f in $(grep -oE '\bsection [A-Za-z_]+' "$1" | awk '{print $2}'); do flag_on "$f" && SEC_TOTAL=$((SEC_TOTAL+1)); done
  printf '%s%s%s %s\n' "$C_H" "$(_l 'Подготовка окружения' 'Environment setup')" "$C_0" "$C_D($(_l 'шагов' 'steps'): $SEC_TOTAL, $(_l 'лог' 'log'): $RS_LOG)$C_0"
  _ev plan "$SEC_TOTAL" "$RS_LOG"
}
_sec_close() {
  [[ -n $SEC_CUR ]] || return 0
  snap_record   # что поставил шаг — в журнал с его группой
  local st
  # ошибка, после которой сработал запасной вариант (pkg_install a || pkg_install b), — предупреждение
  if   (( SEC_SKIP ));     then st=skipped
  elif (( SEC_FAIL && ! SEC_OK )); then st=fail
  elif (( SEC_FAIL || SEC_WARN )); then st=warn
  elif (( SEC_OK ));      then st=ok
  elif (( SEC_PRESENT )); then st=present
  else st='done'; fi
  SUM_ROWS+=("$SEC_N|$SEC_CUR|$st|$(( $(date +%s) - SEC_T0 ))")
  _ev "done" "$SEC_N" "$st" $(( $(date +%s) - SEC_T0 ))
  SEC_CUR=''; SEC_LOG=''; _IND=''
}
section() { # section ФЛАГ "Заголовок"
  flag_on "$1" || return 1
  _sec_close
  SEC_N=$((SEC_N+1)); SEC_CUR=${2:-$1}; SEC_FLAG=$1; SEC_LOG=''; SEC_T0=$(date +%s); SEC_WARN=0 SEC_OK=0 SEC_FAIL=0 SEC_PRESENT=0 SEC_SKIP=0
  manifest_add group "$1" "$SEC_CUR"   # подпись группы для «Удаления окружения раннера»
  printf '\n%s[%d/%d]%s %s%s%s\n' "$C_B" "$SEC_N" "$SEC_TOTAL" "$C_0" "$C_H" "$SEC_CUR" "$C_0"
  _ev step "$SEC_N" "$SEC_CUR"
  _IND='  '
  # условия сторонних компаний, без которых шаг не выполняется (каталог — linux/licenses.sh)
  local id; lic_for_flag "$1"
  for id in "${LIC_SEC[@]}"; do
    lic_ask "$id" && continue
    printf '  %s[-]%s %s\n' "$C_Y" "$C_0" "$(_l 'пропущено: условия лицензии не приняты' 'skipped: license terms not accepted')"
    SEC_SKIP=1; return 1
  done
  act_note "$1"   # шаг, после которого нужно ваше действие (каталог ACT_DB — linux/licenses.sh)
  return 0
}
# present КОМАНДА|/ПУТЬ ... — уже установлено (хотя бы одно найдено): печатает это и возвращает 0
present() {
  local x
  for x in "$@"; do
    if [[ $x == /* ]] && [[ -e $x ]] || [[ $x != /* ]] && command -v "$x" >/dev/null 2>&1; then
      printf '  %s[=]%s %s %s\n' "$C_G" "$C_0" "$(_l 'уже установлено:' 'already installed:')" "$x"; SEC_PRESENT=1; return 0
    fi
  done
  return 1
}
# Отдельный лог шага: рядом с общим логом, в каталоге install-ДАТА/NN-флаг.log (тот же вывод, только этого шага)
_step_log() {
  [[ -n ${SEC_CUR:-} ]] || return 0
  if [[ -z ${SEC_LOG:-} ]]; then
    local d=${RS_LOG%.log}
    [[ -d $d ]] || { mkdir -p "$d"; chmod 700 "$d" 2>/dev/null; _ev logfile "$d"; }
    SEC_LOG=$(printf '%s/%02d-%s.log' "$d" "$SEC_N" "${SEC_FLAG,,}")
  fi
  printf '%s' "$SEC_LOG"
}
# run КОМАНДА [АРГ...] — показать команду, выполнить с выводом в лог, напечатать результат и время.
# Код возврата — код команды. Для конвейеров: run_sh 'curl ... | sh'.
# Команда — отдельный процесс в своей группе (setsid) без доступа к терминалу: stdin — файл RUN_INPUT (по умолчанию
# /dev/null), Ctrl+C снимает всю группу. RUN_TIMEOUT / RUN_STALL (секунды; 0 — без ограничения): по истечении
# или без вывода столько секунд группа снимается, код 124. Каждые RUN_BEAT секунд (60) — «идёт N · последняя строка».
_RUN_PID=''
_run_kill() {
  [[ -n $_RUN_PID ]] || return 0
  kill -TERM -- "-$_RUN_PID" 2>/dev/null || kill -TERM "$_RUN_PID" 2>/dev/null
  sleep 2; kill -KILL -- "-$_RUN_PID" 2>/dev/null || true
}
_run_int() {
  _run_kill
  printf '\n%s%s%s %s %s\n' "$C_Y" "$(_l 'Прервано.' 'Interrupted.')" "$C_0" "$(_l 'Полный лог:' 'Full log:')" "$RS_LOG" >&2
  _ev err "$(_l 'Прервано' 'Interrupted')"
  exit 130
}
run() {
  _log_init
  local t0 rc d e=$- out sl now last ll sz lsz=0 lt reason=''
  local beat=${RUN_BEAT:-60} tmo=${RUN_TIMEOUT:-0} stall=${RUN_STALL:-0}
  local shown=${RUN_SHOW:-$(mask_cmd "$@")}
  out=$(mktemp "${TMPDIR:-/tmp}/rs-run.XXXXXX")
  sl=$(_step_log)
  printf '%s%s$%s %s\n' "$_IND" "$C_D" "$C_0" "$shown"
  printf '\n===== %s $ %s\n' "$(date '+%F %T')" "$shown" | tee -a ${sl:+"$sl"} >> "$RS_LOG"
  _ev cmd "$shown"
  t0=$(date +%s); lt=$t0; last=$t0
  set +e
  local old_int old_term; old_int=$(trap -p INT); old_term=$(trap -p TERM)
  trap _run_int INT TERM
  if command -v setsid >/dev/null 2>&1 && [[ $(type -t "$1") == file ]]; then
    setsid "$@" < "${RUN_INPUT:-/dev/null}" > "$out" 2>&1 &
  else
    "$@" < "${RUN_INPUT:-/dev/null}" > "$out" 2>&1 &
  fi
  _RUN_PID=$!
  while kill -0 "$_RUN_PID" 2>/dev/null; do
    sleep 0.2; now=$(date +%s)
    sz=$(stat -c %s "$out" 2>/dev/null || echo 0)
    (( sz != lsz )) && { lsz=$sz; lt=$now; }
    if (( beat > 0 && now - last >= beat )); then
      last=$now
      ll=$(tr '\r' '\n' < "$out" | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c1-100)
      printf '%s  %s%s %s %s · %s: %s%s\n' "$_IND" "$C_D" "$SYM_ELL" "$(_l 'идёт' 'running')" "$(_dur $(( now - t0 )))" "$(_l 'последняя строка' 'last line')" "$ll" "$C_0"
      _ev msg "$(_l 'идёт' 'running') $(_dur $(( now - t0 ))): $ll"
    fi
    if (( tmo > 0 && now - t0 >= tmo )); then reason="$(_l 'превышено время' 'timed out after') $(_dur "$tmo")"
    elif (( stall > 0 && now - lt >= stall )); then reason="$(_l 'нет вывода' 'no output for') $(_dur "$stall")"; fi
    [[ -n $reason ]] && { _run_kill; break; }
  done
  wait "$_RUN_PID" 2>/dev/null; rc=$?
  _RUN_PID=''
  trap - INT TERM; eval "$old_int"; eval "$old_term"   # вернуть ловушки вызывающего скрипта (меню)
  if [[ -n $reason ]]; then
    rc=124
    printf '[runner-setup] %s: %s; %s\n' "$(_l 'Остановлено' 'Stopped')" "$reason" \
      "$(_l 'вероятно, программа ждёт ввода или зависла загрузка' 'the program is probably waiting for input or a download stalled')" >> "$out"
  fi
  # в лог — без кадров полос прогресса (\r)
  sed -e 's/\r$//' -e 's/.*\r//' "$out" | tee -a ${sl:+"$sl"} >> "$RS_LOG"
  [[ $e == *e* ]] && set -e
  _ev res "$rc" $(( $(date +%s) - t0 ))
  d=$(_dur $(( $(date +%s) - t0 )))
  if (( rc == 0 )); then
    printf '%s  %s[OK]%s %s\n' "$_IND" "$C_G" "$C_0" "$d"; SEC_OK=1
  else
    printf '%s  %s[!!]%s %s %s · %s\n' "$_IND" "$C_R" "$C_0" "$(_l 'ошибка, код' 'failed, code')" "$rc" "$d"
    sed -e 's/\r$//' -e 's/.*\r//' "$out" | grep -vE '^\s*$' | tail -n 8 | sed "s/^/$_IND     | /"
    [[ -n $sl ]] && printf '%s     %s%s %s%s\n' "$_IND" "$C_D" "$(_l 'Лог шага:' 'Step log:')" "$sl" "$C_0"
    printf '%s     %s%s %s%s\n' "$_IND" "$C_D" "$(_l 'Полный лог:' 'Full log:')" "$RS_LOG" "$C_0"
    SEC_FAIL=1
  fi
  rm -f "$out"
  return $rc
}
# Конвейер одной строкой; на экране — сама строка (с замаскированными секретами), а не «bash -c ...»
run_sh() { RUN_SHOW=$(sed -E 's#(://[^:/ ]+):[^@ ]*@#\1:***@#g; s#((token|password|secret)[=: ]+)[^ ]+#\1***#Ig' <<<"$1") run bash -o pipefail -c "$1"; }
# Дополнить строку пробелами до ширины в символах (printf %-Ns считает байты, а не буквы)
# Итоговая таблица по шагам
summary() {
  _sec_close
  (( ${#SUM_ROWS[@]} )) || return 0
  local r n t st d lbl ok=0 pr=0 fl=0 wr=0 c
  printf '\n%s%s%s\n' "$C_H" "$(_l '─── Итог ───' '─── Summary ───')" "$C_0"
  for r in "${SUM_ROWS[@]}"; do
    IFS='|' read -r n t st d <<<"$r"
    case $st in
      ok)      lbl=$(_l 'установлено' 'installed');      c=$C_G; ok=$((ok+1)) ;;
      done)    lbl=$(_l 'выполнено' 'done');              c=$C_G; ok=$((ok+1)) ;;
      present) lbl=$(_l 'уже было' 'already present');   c=$C_D; pr=$((pr+1)) ;;
      warn)    lbl=$(_l 'с предупреждениями' 'with warnings'); c=$C_Y; wr=$((wr+1)) ;;
      fail)    lbl=$(_l 'ошибка' 'failed');               c=$C_R; fl=$((fl+1)) ;;
      skipped) lbl=$(_l 'пропущено' 'skipped');            c=$C_Y ;;
    esac
    printf '  %3s  %s %s%s%s %s\n' "$n" "$(_pad "$t" 44)" "$c" "$(_pad "$lbl" 18)" "$C_0" "$(_dur "$d")"
  done
  printf '  %s: %d · %s: %d · %s: %d · %s: %d · %s: %d\n' \
    "$(_l 'установлено' 'installed')" "$ok" "$(_l 'уже было' 'present')" "$pr" "$(_l 'с предупреждениями' 'warnings')" "$wr" \
    "$(_l 'ошибки' 'failed')" "$fl" "$(_l 'пропущено' 'skipped')" $(( SEC_TOTAL - ok - pr - wr - fl ))
  lic_summary
  printf '  %s%s %s%s\n' "$C_D" "$(_l 'Полный лог:' 'Full log:')" "$RS_LOG" "$C_0"
  [[ -d ${RS_LOG%.log} ]] && printf '  %s%s %s%s\n' "$C_D" "$(_l 'Логи по шагам:' 'Per-step logs:')" "${RS_LOG%.log}" "$C_0"
  SUM_ROWS=()
}

require_root() { [[ $EUID -eq 0 ]] || die "Запустите от root (sudo $0 ...)"; }

# Архитектура в терминах разных проектов
detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  ARCH_GH=x64;   ARCH_GO=amd64 ;;
    aarch64|arm64) ARCH_GH=arm64; ARCH_GO=arm64 ;;
    armv7l|armv6l) ARCH_GH=arm;   ARCH_GO=arm   ;;
    *) die "Неподдерживаемая архитектура: $(uname -m)" ;;
  esac
}

source "$(dirname "${BASH_SOURCE[0]}")/labels.sh"   # метки и теги раннера (правила — data/labels.tsv)

APT_UPDATED=0
pkg_install() {
  pkg_watch "$@"
  if   command -v apt-get >/dev/null; then
    if [[ $APT_UPDATED -eq 0 ]]; then run apt-get update -y && APT_UPDATED=1; fi   # индекс обновляем один раз за запуск
    run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
  elif command -v dnf     >/dev/null; then run dnf install -y "$@"
  elif command -v yum     >/dev/null; then run yum install -y "$@"
  elif command -v zypper  >/dev/null; then
    # согласие с лицензиями пакетов — только если пользователь его дал (linux/licenses.sh)
    if lic_ask zypper; then run zypper --non-interactive install --auto-agree-with-licenses "$@"; else run zypper --non-interactive install "$@"; fi
  elif command -v pacman  >/dev/null; then run pacman -Sy --needed --noconfirm "$@"
  elif command -v apk     >/dev/null; then run apk add --no-cache "$@"
  else die "Не найден поддерживаемый пакетный менеджер"; fi
}

ensure_cmds() {
  local missing=() c
  for c in "$@"; do command -v "$c" >/dev/null || missing+=("$c"); done
  [[ ${#missing[@]} -eq 0 ]] || { log "Устанавливаю: ${missing[*]}"; pkg_install "${missing[@]}"; }
}

# ── WSL ──
is_wsl() { [[ -n ${WSL_DISTRO_NAME:-} ]] || grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; }
has_systemd() { [[ -d /run/systemd/system ]]; }
# Включить systemd в WSL через /etc/wsl.conf (вступает в силу после `wsl --shutdown`)
enable_wsl_systemd() {
  local f=${WSL_CONF:-/etc/wsl.conf}
  grep -qE '^\s*systemd\s*=\s*true' "$f" 2>/dev/null && return 0
  if grep -q '^\[boot\]' "$f" 2>/dev/null; then sed -i '/^\[boot\]/a systemd=true' "$f"
  else printf '\n[boot]\nsystemd=true\n' >> "$f"; fi
  log "В $f включён systemd"
}
# Проверка окружения перед установкой. $1 — режим (native|docker). Код 4 — нужен перезапуск WSL.
check_platform() {
  is_wsl || return 0
  log "Обнаружен WSL (${WSL_DISTRO_NAME:-?})"
  if [[ $1 == native ]] && ! has_systemd; then
    warn "Нативный режим использует systemd, а в этом WSL он не запущен."
    enable_wsl_systemd
    warn "Выполните в Windows: wsl --shutdown, затем снова откройте дистрибутив и повторите установку."
    exit 4
  fi
  has_systemd || warn "systemd в WSL выключен: службы Docker запускаются через 'service'."
  return 0
}

# Создать системного пользователя для раннера, если его нет
ensure_user() {
  local u=$1 home=$2
  id "$u" >/dev/null 2>&1 && return 0
  log "Создаю пользователя $u"
  useradd --system --create-home --home-dir "$home" --shell /bin/bash "$u"
}

# Добавить пользователя в группу docker, если Docker установлен. $2 — зачем нужен доступ (для предупреждения).
# Доступ к docker-сокету по сути равен root на хосте, поэтому по умолчанию пользователь раннера в группу не добавляется:
# только когда без Docker раннер не работает (act_runner с метками docker://, executor docker) или по --docker-group.
grant_docker() {
  local u=$1 why=${2:-}
  [[ $u == root ]] && return 0
  getent group docker >/dev/null || return 0
  id -nG "$u" 2>/dev/null | tr ' ' '\n' | grep -qx docker && { warn "$(_l "Пользователь $u уже в группе docker: доступ к docker-сокету равен root на хосте" "User $u is already in the docker group: docker socket access equals root on the host")"; return 0; }
  usermod -aG docker "$u" || return 0
  warn "$(_l "Пользователь $u добавлен в группу docker${why:+ ($why)}: доступ к docker-сокету равен root на хосте" "User $u added to the docker group${why:+ ($why)}: docker socket access equals root on the host")"
}

# Права учётной записи раннера: root, sudo/wheel и docker дают заданиям полный доступ к хосту — предупредить.
check_user_rights() { # $1 пользователь
  local u=$1 g bad=()
  if [[ $u == root || $(id -u "$u" 2>/dev/null) == 0 ]]; then
    warn "$(_l "Раннер работает от root: код из заданий получает полный доступ к хосту. Лучше отдельный пользователь без sudo и без группы docker (--user runner)." "The runner runs as root: job code gets full access to the host. Better use a dedicated user without sudo and the docker group (--user runner).")"
    return 0
  fi
  for g in $(id -nG "$u" 2>/dev/null); do case $g in sudo|wheel|admin|docker) bad+=("$g") ;; esac; done
  if ((${#bad[@]})); then
    warn "$(_l "Пользователь $u в группах ${bad[*]}: задания смогут получить права root (docker-сокет и sudo равны root)" "User $u is in groups ${bad[*]}: jobs can gain root rights (the docker socket and sudo equal root)")"
  elif [[ -n ${SUDO_USER:-} && $u == "$SUDO_USER" ]]; then
    warn "$(_l "Раннер работает от текущего пользователя $u: задания видят его файлы и ключи. Не рекомендуется — лучше отдельный пользователь." "The runner runs as the current user $u: jobs see the user's files and keys. Not recommended: better use a dedicated user.")"
  else
    log "$(_l "Пользователь раннера $u: без sudo и без группы docker" "Runner user $u: no sudo and no docker group")"
  fi
}

# ---------- пользователь, каталог, Docker ----------

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.\n-' '-' | sed 's/-*$//'; }

user_home() { getent passwd "$1" | cut -d: -f6 || true; }

# Имя раннера (--folder): только строчная латиница, цифры и тире.
NAME_CHARS='a-z0-9-'
NAME_RE="^[$NAME_CHARS]+\$"
valid_name() { [[ $1 =~ $NAME_RE ]]; }
# Привести к нижнему регистру и стереть недопустимые символы
clean_name() { local s=${1,,} out="" c i; for ((i=0; i<${#s}; i++)); do c=${s:i:1}; [[ $c =~ ^[$NAME_CHARS]$ ]] && out+=$c; done; printf '%s' "$out"; }
validate_name() {
  valid_name "$1" && return 0
  warn "Недопустимое имя раннера «$1»: разрешены только строчные латинские буквы, цифры и тире (без кириллицы, заглавных букв, пробелов и других символов)."
  return 1
}

# Определяет RUNNER_ID, BASE_DIR и RUNNER_DIR. Входные: RUNNER_USER, OPT_DIR, OPT_FOLDER, MODE, CMD, платформа ($1: github|gitlab|gitea).
#   --folder NAME    — ~/git-runner/NAME/<платформа>
#   --dir PATH       — явный каталог (~ = домашняя папка пользователя)
#   по умолчанию     — ~/runner
# Нативный раннер лежит в BASE_DIR, файлы Docker-режима (build, data, config, .env) — в BASE_DIR/docker.
resolve_runner_dir() {
  local platform=$1 home; home=$(user_home "$RUNNER_USER")
  [[ -n $home ]] || home=/home/$RUNNER_USER
  if [[ -n ${OPT_DIR:-} ]]; then
    BASE_DIR=${OPT_DIR/#\~/$home}; RUNNER_ID=$(sanitize "$BASE_DIR")
  elif [[ ${FOLDER_GIVEN:-0} -eq 1 ]]; then
    OPT_FOLDER=${OPT_FOLDER,,}   # заглавные латинские приводим к строчным
    # Повторная проверка перед использованием: пустое или недопустимое имя — стоп (в т.ч. для install и remove)
    validate_name "$OPT_FOLDER" || exit 2
    RUNNER_ID=$OPT_FOLDER; BASE_DIR=$home/git-runner/$OPT_FOLDER/$platform
  else
    RUNNER_ID=default; BASE_DIR=$home/runner
  fi
  if [[ ${CMD:-} == remove ]]; then
    [[ -f $BASE_DIR/docker/.runner-setup ]] && RUNNER_DIR=$BASE_DIR/docker || RUNNER_DIR=$BASE_DIR
  elif [[ ${MODE:-native} == docker ]]; then
    RUNNER_DIR=$BASE_DIR/docker
  else
    RUNNER_DIR=$BASE_DIR
  fi
}

# Создать каталог от имени пользователя (чтобы родительские каталоги тоже принадлежали ему)
prepare_dir() { sudo -u "$RUNNER_USER" -H mkdir -p "$RUNNER_DIR"; }

# Docker установлен и демон отвечает
docker_ready() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }

ensure_docker() {
  if ! command -v docker >/dev/null; then
    log "Docker не найден — устанавливаю"
    "$(dirname "${BASH_SOURCE[0]}")/prepare-env.sh" --docker || warn "Установка Docker завершилась с ошибкой"
    command -v docker >/dev/null || die "Docker не установлен. Установите вручную (https://docs.docker.com/engine/install/) или запустите: sudo ./linux/prepare-env.sh --docker. Либо используйте нативный режим: --mode native."
  fi
  if ! docker info >/dev/null 2>&1; then
    if is_wsl && ! has_systemd; then service docker start || warn "Не удалось запустить dockerd: service docker start"
    else systemctl start docker 2>/dev/null || true; fi
    docker info >/dev/null 2>&1 || die "Docker установлен, но демон не запущен. Запустите: sudo systemctl start docker (в WSL без systemd: sudo service docker start)."
  fi
}

# Маркер установки: режим, имя контейнера и площадка (нужны для remove и списка раннеров); запись в реестре раннеров
write_marker() {
  local plat; plat=$(basename "$0" -runner.sh)
  printf 'MODE=%s\nCONTAINER=%s\nEPHEMERAL=%s\nPLATFORM=%s\nUSER=%s\n' "$1" "${2:-}" "${3:-}" "$plat" "$RUNNER_USER" > "$RUNNER_DIR/.runner-setup"
  chown "$RUNNER_USER": "$RUNNER_DIR/.runner-setup"
  registry_add "$plat" "$RUNNER_USER" "$BASE_DIR"
}
marker_get()   { sed -n "s/^$1=//p" "$RUNNER_DIR/.runner-setup" 2>/dev/null | head -n1; }

# Безопасно записать env-файл (0600) для docker
write_envfile() { local f=$1; shift; ( umask 077; : > "$f"; for kv in "$@"; do printf '%s\n' "$kv" >> "$f"; done ); chown "$RUNNER_USER": "$f"; }

# Проверка SHA-256 скачанного файла: sha256_check ФАЙЛ ОЖИДАЕМЫЙ_ХЭШ (при несовпадении или пустом хэше — ошибка)
sha256_check() {
  local got; got=$(sha256sum "$1" | cut -d' ' -f1)
  [[ -n ${2:-} && ${got,,} == "${2,,}" ]] || die "Контрольная сумма не совпала: $1 (ожидалось '${2:-пусто}', получено $got)"
}
# Кэш инструментов из prepare-env.sh (AGENT_TOOLSDIRECTORY в /etc/environment) — в .env раннера GitHub,
# чтобы setup-python/node/java/go находили заранее установленные версии. toolcache_env ПУТЬ_К_.env
# Если инструменты поставлены только для пользователя раннера (prepare-env.sh --scope user), берутся его переменные
# (~/.config/runner-setup/environment) и ~/.local/bin добавляется в начало .path раннера.
toolcache_env() {
  local t k h uenv; h=$(user_home "${RUNNER_USER:-}"); uenv=${h:+$h/.config/runner-setup/environment}
  t=$(sed -n 's/^AGENT_TOOLSDIRECTORY=//p' ${uenv:+"$uenv"} /etc/environment 2>/dev/null | head -n1)
  if [[ -n $uenv && -f $uenv ]]; then
    while IFS='=' read -r k _; do [[ $k =~ ^[A-Z_][A-Z0-9_]*$ ]] && ! grep -q "^$k=" "$1" 2>/dev/null && grep -m1 "^$k=" "$uenv" >> "$1"; done < "$uenv"
    local p; p=$(dirname "$1")/.path
    if [[ -d $h/.local/bin && -f $p ]] && ! grep -q "$h/.local/bin" "$p"; then sed -i "1s|^|$h/.local/bin:|" "$p"; fi
    log "$(_l 'Переменные инструментов пользователя' 'User tool variables'): $uenv"
  fi
  [[ -n $t && -d $t ]] || return 0
  for k in AGENT_TOOLSDIRECTORY RUNNER_TOOL_CACHE; do grep -q "^$k=" "$1" 2>/dev/null || echo "$k=$t" >> "$1"; done
  log "$(_l 'Кэш инструментов для задач' 'Tool cache for jobs'): $t"
}
# Хэш файла ИМЯ из списка «хэш  имя» (SHA256SUMS и т.п.) по URL: sums_lookup URL ИМЯ
sums_lookup() { curl -fsSL "$1" | awk -v n="$2" '$2==n || $2=="*" n {print $1; exit}'; }

# Раннер с таким же именем и площадкой уже установлен (нативно или в Docker)? Код выхода 3 — для меню.
check_exists() {
  if [[ -f $BASE_DIR/.runner-setup || -f $BASE_DIR/docker/.runner-setup ]]; then
    warn "Раннер с таким именем и площадкой уже существует: $BASE_DIR"
    warn "Выберите другое имя (--folder NAME) или сначала удалите текущий раннер: $0 remove ${OPT_FOLDER:+--folder $OPT_FOLDER }${OPT_DIR:+--dir $OPT_DIR }--user $RUNNER_USER"
    exit 3
  fi
}

# ---------- ссылка на репозиторий и токен self-hosted раннера ----------
source "$(dirname "${BASH_SOURCE[0]}")/forge.sh"

# Применить --repo: из ссылки или owner/repo вывести URL регистрации, имя и папку (если не заданы явно).
# Вход: REPO, PLAT_HINT (если по ссылке не понять), $1 — площадка скрипта. Выход: URL, NAME, OPT_FOLDER/FOLDER_GIVEN, RP_*.
apply_repo() {
  [[ -n ${REPO:-} ]] || return 0
  repo_parse "$REPO" "${PLAT_HINT:-$1}" || die "--repo: $RP_ERR"
  [[ $RP_PLAT == "$1" ]] || die "$(_l "Ссылка ведёт на $RP_PLAT, а это скрипт для $1" "The link points to $RP_PLAT, but this script is for $1")"
  case $1 in github) URL=${URL:-$RP_URL} ;; *) [[ ${URL_GIVEN:-0} -eq 1 ]] || URL=$RP_SERVER ;; esac
  [[ ${NAME_GIVEN:-0} -eq 1 ]] || NAME=$RP_NAME
  if [[ -z ${OPT_DIR:-} && ${FOLDER_GIVEN:-0} -eq 0 ]]; then OPT_FOLDER=$RP_NAME; FOLDER_GIVEN=1; fi
}
# Сервер и путь репозитория/организации для API: из --repo или из --url
reg_target() { # $1 площадка
  if [[ -n ${REPO:-} ]]; then T_SERVER=$RP_SERVER; T_PATH=$RP_PATH
  elif [[ $1 == github ]]; then url_split "$URL"; T_SERVER=$US_SERVER; T_PATH=$US_PATH
  else T_SERVER=${URL%/}; T_PATH=''; fi
}
# Токен self-hosted раннера: заданный (--token / RUNNER_TOKEN) или полученный через API (RUNNER_API_TOKEN, вход gh). Выход: TOKEN.
ensure_token() { # $1 площадка
  [[ -n $TOKEN ]] && return 0
  reg_target "$1"
  [[ -n $T_PATH ]] || die "$(_l "Нужен --token (или RUNNER_TOKEN), либо --repo с RUNNER_API_TOKEN" "Need --token (or RUNNER_TOKEN), or --repo with RUNNER_API_TOKEN")"
  case $(forge_auth_kind "$1" "$T_SERVER") in
    api) log "$(_l "Получаю токен self-hosted раннера через API" "Getting a self-hosted runner token via the API") ($T_PATH)" ;;
    gh)  log "$(_l "Получаю токен self-hosted раннера через gh" "Getting a self-hosted runner token via gh") ($T_PATH)" ;;
    *)   die "$(_l "Нужен --token (RUNNER_TOKEN), личный токен (PAT; RUNNER_API_TOKEN) или вход в gh" "Need --token (RUNNER_TOKEN), a personal access token (PAT; RUNNER_API_TOKEN) or a gh login")" ;;
  esac
  TOKEN=$(forge_reg_token "$1" "$T_SERVER" "$T_PATH" "$NAME") || die "$(_l "Токен self-hosted раннера не получен" "No self-hosted runner token")"
}

# ---------- одноразовые (ephemeral) раннеры ----------
# systemd-служба «свежая регистрация → одно задание → выход → перезапуск». Секреты (личный токен (PAT) или токен self-hosted раннера) лежат
# в /etc/runner-setup/СЛУЖБА.env (0600, root); перед каждым запуском ExecStartPre=+ (от root) получает свежий токен
# регистрации и кладёт его туда, где его прочитает запуск (файл 0600 у пользователя раннера или env-файл docker).
EPH_LIB=/usr/local/lib/runner-setup EPH_ETC=/etc/runner-setup
eph_require() {
  has_systemd && return 0
  if is_wsl; then check_platform native; fi
  die "$(_l "Одноразовому раннеру нужен systemd (служба перезапускает раннер после каждого задания)" "An ephemeral runner needs systemd (the service restarts the runner after each job)")"
}
# eph_install СЛУЖБА ПОЛЬЗОВАТЕЛЬ|"" КАТАЛОГ ТЕЛО_PRE ТЕЛО_RUN [КЛЮЧ=ЗНАЧЕНИЕ ...] — ПОЛЬЗОВАТЕЛЬ "" значит root
eph_install() {
  local unit=$1 user=$2 wd=$3 pre=$4 body=$5 kv run; shift 5
  install -d -m 0755 "$EPH_LIB"; install -m 0644 "$(dirname "${BASH_SOURCE[0]}")/forge.sh" "$EPH_LIB/forge.sh"
  install -d -m 0700 "$EPH_ETC"
  ( umask 077; : > "$EPH_ETC/$unit.env"; for kv in "$@"; do printf '%s=%q\n' "${kv%%=*}" "${kv#*=}" >> "$EPH_ETC/$unit.env"; done )
  { printf '#!/usr/bin/env bash\n# Перед каждым запуском %s (от root): свежий токен self-hosted раннера\nset -euo pipefail\nsource %s/forge.sh\nset -a; source %s/%s.env; set +a\n' "$unit" "$EPH_LIB" "$EPH_ETC" "$unit"
    printf '%s\n' "$pre"; } > "$EPH_ETC/$unit.pre"
  chmod 0700 "$EPH_ETC/$unit.pre"
  if [[ -n $user ]]; then run=$wd/.ephemeral-run.sh; else run=$EPH_ETC/$unit.run; fi
  printf '#!/usr/bin/env bash\n# Один цикл одноразового раннера; служба %s запускает его снова\nset -euo pipefail\n%s\n' "$unit" "$body" > "$run"
  chmod 0755 "$run"
  cat > "/etc/systemd/system/$unit.service" <<UNITEOF
[Unit]
Description=Ephemeral runner $unit ($wd)
After=network-online.target docker.service
Wants=network-online.target

[Service]
${user:+User=$user}
WorkingDirectory=$wd
ExecStartPre=+$EPH_ETC/$unit.pre
ExecStart=$run
Restart=always
RestartSec=5
TimeoutStopSec=90

[Install]
WantedBy=multi-user.target
UNITEOF
  systemctl daemon-reload
  run systemctl enable --now "$unit"
}
eph_remove() { # СЛУЖБА
  systemctl disable --now "$1" 2>/dev/null || true
  rm -f "/etc/systemd/system/$1.service" "$EPH_ETC/$1.pre" "$EPH_ETC/$1.run" "$EPH_ETC/$1.env"
  systemctl daemon-reload 2>/dev/null || true
}
# Секреты одноразовой службы (для снятия регистрации при удалении): в окружение текущего процесса
eph_load_env() { [[ -f $EPH_ETC/$1.env ]] && { set -a; source "$EPH_ETC/$1.env"; set +a; }; return 0; }

# ---------- общий каркас скриптов раннеров (github / gitea / gitlab-runner.sh) ----------
# runner_init ПЛОЩАДКА ПОЛЬЗОВАТЕЛЬ_ПО_УМОЛЧАНИЮ "$@" — разбор общих флагов, --repo и каталог раннера.
# Общие флаги: --url --token --repo --name --user --dir --folder --password-file --mode --docker-socket --purge --local
# --no-space-check. Свои флаги площадки скрипт разбирает функцией runner_opt (определить до вызова): она получает
# оставшиеся аргументы и пишет в OPT_N, сколько из них взяла (0 — флаг не её). Выход: CMD, URL, TOKEN, NAME, LABELS,
# RUNNER_USER, MODE, SOCK, REPO, RUNNER_ID, BASE_DIR, RUNNER_DIR, CONTAINER (<площадка>-runner-<имя>).
runner_init() {
  local forge=$1; RUNNER_USER=$2; shift 2
  CMD=${1:-}; shift || true
  URL=""; URL_GIVEN=0; TOKEN=${RUNNER_TOKEN:-}; NAME=$(hostname); NAME_GIVEN=0; LABELS=""
  OPT_DIR=""; OPT_FOLDER=""; FOLDER_GIVEN=0; MODE=native; SOCK=0; REPO=""
  while [[ $# -gt 0 ]]; do
    OPT_N=0; declare -F runner_opt >/dev/null && runner_opt "$@"
    if (( OPT_N )); then shift "$OPT_N"; continue; fi
    case $1 in
      --url) URL=$2; URL_GIVEN=1; shift 2 ;; --token) TOKEN=$2; shift 2 ;; --repo) REPO=$2; shift 2 ;;
      --name) NAME=$2; NAME_GIVEN=1; shift 2 ;; --user) RUNNER_USER=$2; shift 2 ;;
      --dir) OPT_DIR=$2; shift 2 ;; --folder) OPT_FOLDER=${2:?нет значения для --folder}; FOLDER_GIVEN=1; shift 2 ;;
      --password-file) OPT_PASSWORD_FILE=${2:?нет значения для --password-file}; shift 2 ;;
      --mode) MODE=$2; shift 2 ;; --docker-socket) SOCK=1; shift ;;
      --purge) PURGE=1; shift ;; --local) LOCAL=1; shift ;; --no-space-check) NO_SPACE_CHECK=1; shift ;;
      *) die "Неизвестный аргумент: $1" ;;
    esac
  done
  [[ $MODE == native || $MODE == docker ]] || die "--mode: native или docker"
  apply_repo "$forge"
  resolve_runner_dir "$forge"
  CONTAINER="$forge-runner-$(sanitize "$NAME")"
}

# Общее начало install: раннер ещё не установлен, платформа подходит, места хватает
install_checks() { check_exists; check_platform "$MODE"; runner_space_check "$1"; }

# sock_args [--group-add] [ПРЕДУПРЕЖДЕНИЕ] — SOCK_ARGS для docker run: проброс docker.sock, если задан --docker-socket.
# --group-add: добавить в контейнер группу сокета. Без проброса печатается ПРЕДУПРЕЖДЕНИЕ (если задано).
sock_args() {
  local grp=0; [[ ${1:-} == --group-add ]] && { grp=1; shift; }
  SOCK_ARGS=()
  if [[ $SOCK -eq 1 && -S /var/run/docker.sock ]]; then
    SOCK_ARGS=(-v /var/run/docker.sock:/var/run/docker.sock)
    (( grp )) && SOCK_ARGS+=(--group-add "$(stat -c %g /var/run/docker.sock)")
  elif [[ -n ${1:-} ]]; then warn "$1"; fi
  return 0
}

# Строка ExecStartPre одноразовой службы: свежий токен self-hosted раннера -> .reg-token (0600, владелец — пользователь
# раннера); перед этим удалить файлы прошлой регистрации. eph_token_pre ПЛОЩАДКА [ФАЙЛ ...]
eph_token_pre() {
  local forge=$1; shift
  printf '%s\n' "cd $(printf '%q' "$RUNNER_DIR")" "rm -rf $(printf '%q ' "$@")" \
    "t=\$(forge_reg_token $forge \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")" \
    "( umask 077; printf '%s' \"\$t\" > .reg-token ); chown $(printf '%q' "$RUNNER_USER"): .reg-token"
}
# Нативный одноразовый раннер: служба $EPH_UNIT регистрирует его перед каждым заданием и запускает ТЕЛО.
# eph_native ПЛОЩАДКА ТЕЛО ФАЙЛ_РЕГИСТРАЦИИ... (секреты службы — массив EPH_KV)
eph_native() {
  local forge=$1 body=$2; shift 2
  log "$(_l "Одноразовый раннер: служба $EPH_UNIT регистрирует его перед каждым заданием" "Ephemeral runner: service $EPH_UNIT registers it before each job")"
  eph_install "$EPH_UNIT" "$RUNNER_USER" "$RUNNER_DIR" "$(eph_token_pre "$forge" "$@")" "$body" "${EPH_KV[@]}"
  write_marker native "" "$EPH_UNIT"; log "Готово: journalctl -u $EPH_UNIT -f"
}
# Одноразовый раннер в Docker: каждое задание — новый контейнер (docker run --rm) с новой регистрацией и без тома
# данных (кэша между заданиями нет). eph_docker ПЛОЩАДКА ОБРАЗ КЛЮЧ_ТОКЕНА [КЛЮЧ=ЗНАЧЕНИЕ ...] — env контейнера;
# свежий токен служба пишет в env-файл под КЛЮЧ_ТОКЕНА перед каждым запуском. Использует CONTAINER, SOCK_ARGS, EPH_KV.
eph_docker() {
  local forge=$1 img=$2 tkey=$3 envf=$RUNNER_DIR/.env pre; shift 3
  log "$(_l "Одноразовый раннер: служба $EPH_UNIT запускает новый контейнер на каждое задание" "Ephemeral runner: service $EPH_UNIT starts a new container for each job")"
  pre="docker rm -f $(printf '%q' "$CONTAINER") >/dev/null 2>&1 || true
t=\$(forge_reg_token $forge \"\$T_SERVER\" \"\$T_PATH\" \"\$R_NAME\")
( umask 077; printf '%s\\n' $(printf '%q ' "$@") \"$tkey=\$t\" > $(printf '%q' "$envf") )"
  eph_install "$EPH_UNIT" "" "$RUNNER_DIR" "$pre" \
    "exec docker run --rm --name $(printf '%q ' "$CONTAINER" --env-file "$envf" "${SOCK_ARGS[@]}" "$img")" "${EPH_KV[@]}"
  write_marker docker "$CONTAINER" "$EPH_UNIT"; log "Готово: journalctl -u $EPH_UNIT -f"
}
# Постоянный контейнер раннера: env-файл (0600) + том data + перезапуск unless-stopped.
# docker_runner ОБРАЗ [КЛЮЧ=ЗНАЧЕНИЕ ...] — env контейнера (с токеном). Использует CONTAINER, SOCK_ARGS.
docker_runner() {
  local img=$1; shift
  sudo -u "$RUNNER_USER" mkdir -p "$RUNNER_DIR/data"
  write_envfile "$RUNNER_DIR/.env" "$@"
  run docker run -d --name "$CONTAINER" --restart unless-stopped --env-file "$RUNNER_DIR/.env" -v "$RUNNER_DIR/data:/data" "${SOCK_ARGS[@]}" "$img"
  write_marker docker "$CONTAINER"; log "Готово: docker logs -f $CONTAINER"
}
# remove: остановить контейнер из маркера; перед этим (если задано) выполнить в нём КОМАНДУ — например, снять регистрацию.
# Docker недоступен — только предупреждение. docker_remove [ОПЦИЯ_DOCKER_EXEC ...] [-- КОМАНДА ...]
docker_remove() {
  local c opts=(); c=$(marker_get CONTAINER)
  while [[ $# -gt 0 && $1 != -- ]]; do opts+=("$1"); shift; done; [[ ${1:-} == -- ]] && shift
  if docker_ready; then
    (( $# )) && { docker exec "${opts[@]}" "$c" "$@" || warn "Не удалось снять регистрацию"; }
    docker rm -f "$c" || true
  else warn "Docker не установлен или не запущен: контейнер $c не остановлен, регистрацию удалите вручную в веб-интерфейсе"; fi
}
# remove одноразового раннера: служба и её контейнер; возвращает 1, если раннер не одноразовый (EU — имя службы)
eph_teardown() {
  EU=$(marker_get EPHEMERAL); [[ -n $EU ]] || return 1
  eph_load_env "$EU"; eph_remove "$EU"
  local c; c=$(marker_get CONTAINER); [[ -n $c ]] && docker rm -f "$c" >/dev/null 2>&1 || true
  return 0
}

# ---------- пароль пользователя и проверка входа ----------
# Пароль никогда не передаётся аргументом командной строки: только через переменную окружения
# RUNNER_USER_PASSWORD или файл --password-file (права 0600/0400, владелец root).
USER_PASSWORD=""
read_user_password() {
  if [[ -n ${OPT_PASSWORD_FILE:-} ]]; then
    [[ -f $OPT_PASSWORD_FILE ]] || die "Файл с паролем не найден: $OPT_PASSWORD_FILE"
    local perm owner; perm=$(stat -c %a "$OPT_PASSWORD_FILE"); owner=$(stat -c %u "$OPT_PASSWORD_FILE")
    [[ $perm == 600 || $perm == 400 ]] || die "Файл с паролем должен иметь права 0600 или 0400 (сейчас $perm): chmod 600 $OPT_PASSWORD_FILE"
    [[ $owner -eq 0 ]] || die "Файл с паролем должен принадлежать root"
    IFS= read -r USER_PASSWORD < "$OPT_PASSWORD_FILE" || true
  elif [[ -n ${RUNNER_USER_PASSWORD:-} ]]; then
    USER_PASSWORD=$RUNNER_USER_PASSWORD
  fi
  unset RUNNER_USER_PASSWORD
}

# Проверка пароля через PAM: `su` под непривилегированным пользователем (root вводить пароль не просят)
# в псевдотерминале. Код возврата 0 — пароль верный и вход выполнен.
check_password() { # $1 пользователь; пароль в USER_PASSWORD
  command -v python3 >/dev/null || { warn "python3 не найден — проверка пароля невозможна"; return 2; }
  PW=$USER_PASSWORD python3 - "$1" <<'PYEOF'
import os, pty, sys, time, select
user = sys.argv[1]; pw = os.environ["PW"]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("sudo", ["sudo", "-n", "-u", "nobody", "su", user, "-c", "true"])
buf = b""; sent = False; end = time.time() + 20
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try: data = os.read(fd, 1024)
        except OSError: break
        if not data: break
        buf += data
        if not sent and b"assword" in buf:
            os.write(fd, (pw + "\n").encode()); sent = True
_, status = os.waitpid(pid, 0)
sys.exit(0 if os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0 else 1)
PYEOF
}

# Создать пользователя при необходимости, задать пароль (если указан) и проверить вход.
setup_runner_user() { # $1 пользователь
  local u=$1 existed=1
  id "$u" >/dev/null 2>&1 || existed=0
  ensure_user "$u" "/home/$u"
  read_user_password
  if [[ -n $USER_PASSWORD ]]; then
    if [[ $existed -eq 0 ]]; then
      printf '%s:%s\n' "$u" "$USER_PASSWORD" | chpasswd || die "Не удалось задать пароль пользователю $u"
      log "Пароль пользователя $u задан"
    fi
  fi
  # 1) вход без пароля от root: sudo -u
  sudo -u "$u" -H true || die "Не удалось выполнить команду от имени $u (sudo -u). Проверьте оболочку пользователя (не nologin)."
  # 2) вход по паролю (PAM), если пароль указан
  if [[ -n $USER_PASSWORD ]]; then
    if check_password "$u"; then log "Вход пользователя $u по паролю проверен"
    else die "Неверный пароль пользователя $u (или вход по паролю запрещён: оболочка nologin, заблокирована учётная запись)"; fi
  else
    log "Пароль не задан: проверен только вход через sudo -u (для сервисных пользователей этого достаточно)"
  fi
  unset USER_PASSWORD
  check_user_rights "$u"
}

# ---------- состояние runner-setup: реестр раннеров, журнал установленного (manifest), место на диске ----------
# /var/lib/runner-setup/runners.tsv — площадка, пользователь, каталог раннера (BASE_DIR) по одному на строку.
# /var/lib/runner-setup/manifest-all.tsv (для всех пользователей) или manifest-user-ИМЯ.tsv (для одного пользователя):
#   pkg<TAB>пакет        — пакет, которого не было до установки (удаляется пакетным менеджером)
#   path<TAB>путь        — файл или каталог, созданный скриптом (не принадлежит пакету)
#   env<TAB>ключ<TAB>файл — строка КЛЮЧ=… в файле окружения (/etc/environment или файл пользователя)
#   block<TAB>файл       — блок «# >>> runner-setup >>> … # <<< runner-setup <<<» в ~/.profile, ~/.bashrc
RS_STATE=${RS_STATE:-/var/lib/runner-setup}
RS_SIZES=${RS_SIZES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data/sizes.tsv}
registry_add() { # площадка пользователь каталог
  mkdir -p "$RS_STATE"; touch "$RS_STATE/runners.tsv"
  grep -qxF "$1"$'\t'"$2"$'\t'"$3" "$RS_STATE/runners.tsv" || printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RS_STATE/runners.tsv"
}
registry_del() { # каталог
  [[ -f $RS_STATE/runners.tsv ]] || return 0
  awk -F'\t' -v d="$1" '$3 != d' "$RS_STATE/runners.tsv" > "$RS_STATE/runners.tsv.new" && mv "$RS_STATE/runners.tsv.new" "$RS_STATE/runners.tsv"
}
# Площадка раннера по каталогу: из маркера, а у старых маркеров — по файлам и имени контейнера
runner_platform() { # BASE_DIR
  local b=$1 m p c
  for m in "$b/.runner-setup" "$b/docker/.runner-setup"; do
    [[ -f $m ]] || continue
    p=$(sed -n 's/^PLATFORM=//p' "$m" | head -n1); [[ -n $p ]] && { echo "$p"; return; }
    c=$(sed -n 's/^CONTAINER=//p' "$m" | head -n1)
    case $c in github-runner-*) echo github; return ;; gitlab-runner-*) echo gitlab; return ;; gitea-runner-*) echo gitea; return ;; esac
  done
  case $b in */git-runner/*/github|*/git-runner/*/gitlab|*/git-runner/*/gitea) echo "${b##*/}"; return ;; esac
  if [[ -f $b/config.sh || -f $b/run.sh ]]; then echo github
  elif [[ -f $b/config/config.toml ]]; then echo gitlab
  elif [[ -f $b/config.yaml || -f $b/.runner ]]; then echo gitea
  else echo unknown; fi
}
# Все установленные раннеры: «площадка|пользователь|каталог|аргументы для remove|режим».
# Источники: реестр и поиск маркеров в ~/runner и ~/git-runner/*/* всех пользователей (раннеры, поставленные до реестра).
runners_scan() {
  local seen=' ' u home b plat user args mode m
  {
    [[ -f $RS_STATE/runners.tsv ]] && cut -f2,3 "$RS_STATE/runners.tsv"
    while IFS=: read -r u _ _ _ _ home _; do
      [[ -n $home && -d $home ]] || continue
      for b in "$home/runner" "$home"/git-runner/*/*; do printf '%s\t%s\n' "$u" "$b"; done
    done < <(getent passwd)
  } | while IFS=$'\t' read -r user b; do
    [[ $seen == *" $b "* ]] && continue
    m=$b/.runner-setup; [[ -f $m ]] || m=$b/docker/.runner-setup; [[ -f $m ]] || continue
    seen+="$b "
    plat=$(runner_platform "$b"); mode=$(sed -n 's/^MODE=//p' "$m" | head -n1)
    u=$(sed -n 's/^USER=//p' "$m" | head -n1); [[ -n $u ]] && user=$u
    home=$(user_home "$user")
    if [[ $b == "$home/runner" ]]; then args=""
    elif [[ $b == "$home/git-runner/"*/"$plat" ]]; then args="--folder ${b#"$home/git-runner/"}"; args=${args%/*}
    else args="--dir $b"; fi
    printf '%s|%s|%s|%s|%s\n' "$plat" "$user" "$b" "$args" "${mode:-native}"
  done
}

MANIFEST=''
manifest_init() { mkdir -p "$RS_STATE"; chmod 755 "$RS_STATE"; MANIFEST=$RS_STATE/manifest-$1.tsv; touch "$MANIFEST"; }
# Строка журнала: тип, поле, [поле], группа. Группа — шаг prepare-env (SEC_FLAG) или MF_GROUP; по ней «Удаление окружения
# раннера» показывает, что поставлено, и удаляет выбранное. Строка «group ФЛАГ Заголовок» — подпись группы.
# Старые журналы (до групп): 2–3 поля без группы. Читать — mf_split (пустые поля сохраняются).
manifest_add() { # тип поле [поле]
  [[ -n $MANIFEST ]] || return 0
  local l; l=$(printf '%s\t%s\t%s\t%s' "$1" "$2" "${3:-}" "${MF_GROUP:-${SEC_FLAG:-}}")
  grep -qxF "$l" "$MANIFEST" 2>/dev/null || printf '%s\n' "$l" >> "$MANIFEST"
}
# Пакет установлен? Владелец пути — пакет?
pkg_installed() {
  if   command -v dpkg-query >/dev/null 2>&1; then dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'ok installed'
  elif command -v rpm >/dev/null 2>&1;        then rpm -q "$1" >/dev/null 2>&1
  elif command -v pacman >/dev/null 2>&1;     then pacman -Q "$1" >/dev/null 2>&1
  elif command -v apk >/dev/null 2>&1;        then apk info -e "$1" >/dev/null 2>&1
  else return 1; fi
}
pkg_owned() {
  if   command -v dpkg >/dev/null 2>&1;   then dpkg -S "$1" >/dev/null 2>&1
  elif command -v rpm >/dev/null 2>&1;    then rpm -qf "$1" >/dev/null 2>&1
  elif command -v pacman >/dev/null 2>&1; then pacman -Qo "$1" >/dev/null 2>&1
  else return 1; fi
}
# Пакеты, которых не было до установки: запоминаются здесь, в журнал попадают те, что в конце установлены
PKG_NEW=()
mf_split() { local l=${1//$'\t'/$'\x1f'}; IFS=$'\x1f' read -r MF_T MF_A MF_B MF_G <<<"$l"; return 0; }   # строка журнала -> MF_T MF_A MF_B MF_G
pkg_watch() { local p; for p in "$@"; do [[ $p == -* || $p == */* ]] && continue; pkg_installed "$p" || PKG_NEW+=("$p"); done; return 0; }
# Снимок каталогов до установки и разница после: новые пути (не из пакетов) — в журнал
SNAP_DIRS=() SNAP_FILE=''
_snap_list() { local d; for d in "$@"; do if [[ -d $d ]]; then find "$d" -mindepth 1 -maxdepth 1 2>/dev/null || true; fi; done | sort -u; }
snap_take() { # каталоги...
  SNAP_DIRS=("$@"); SNAP_FILE=$(mktemp "${TMPDIR:-/tmp}/rs-snap.XXXXXX")
  _snap_list "$@" > "$SNAP_FILE"
}
# Новые пути и пакеты — в журнал с группой текущего шага; вызывается при закрытии каждого шага (_sec_close) и в конце
snap_record() {
  [[ -n $SNAP_FILE && -f $SNAP_FILE && -n $MANIFEST ]] || return 0
  local p now; now=$(mktemp "${TMPDIR:-/tmp}/rs-snap.XXXXXX")
  _snap_list "${SNAP_DIRS[@]}" > "$now"
  comm -13 "$SNAP_FILE" "$now" | while IFS= read -r p; do pkg_owned "$p" || manifest_add path "$p"; done
  for p in "${PKG_NEW[@]}"; do if pkg_installed "$p"; then manifest_add pkg "$p"; fi; done
  PKG_NEW=(); mv -f "$now" "$SNAP_FILE"
}
snap_done() { snap_record; rm -f "${SNAP_FILE:-}"; SNAP_FILE=''; }

# Место на диске: space_add ПУТЬ МБ — добавить потребность на раздел, где будет ПУТЬ; space_report — таблица и код 1 при нехватке.
declare -A SPACE_NEED=() SPACE_FREE=()
_mount_of() { # ближайший существующий родитель -> «точка_монтирования свободно_МБ»
  local p=$1; while [[ ! -e $p && $p != / ]]; do p=$(dirname "$p"); done
  df -Pk "$p" 2>/dev/null | awk 'NR==2 {printf "%s %d %d\n", $6, $4/1024, $2/1024}'
}
# Запас: на каждом разделе всегда остаётся RS_RESERVE_PCT % его объёма (по умолчанию 5)
RS_RESERVE_PCT=${RS_RESERVE_PCT:-5}
declare -A SPACE_TOTAL=()
space_add() {
  (( ${2:-0} > 0 )) || return 0
  local m f t; read -r m f t < <(_mount_of "$1"); [[ -n $m ]] || return 0
  SPACE_NEED[$m]=$(( ${SPACE_NEED[$m]:-0} + $2 )); SPACE_FREE[$m]=$f; SPACE_TOTAL[$m]=${t:-0}
}
# Размер компонента из data/sizes.tsv: size_of КЛЮЧ [число_версий] → МБ (0 — нет данных)
size_of() {
  [[ -f $RS_SIZES ]] || { echo 0; return; }
  awk -F'\t' -v k="${1,,}" -v n="${2:-0}" '$1 == k { b = ($2 == "-" ? 0 : $2); printf "%d\n", b + n * $4; f = 1; exit } END { if (!f) print 0 }' "$RS_SIZES"
}
size_check() { [[ -f $RS_SIZES ]] && awk -F'\t' -v k="${1,,}" '$1 == k { print $6; exit }' "$RS_SIZES"; }
size_where() { [[ -f $RS_SIZES ]] && awk -F'\t' -v k="${1,,}" '$1 == k { print $5; exit }' "$RS_SIZES"; }
_mb() { local m=$1; if (( m >= 1024 )); then printf '%d.%d %s' $((m/1024)) $(( (m%1024)*10/1024 )) "$(_l ГБ GB)"; else printf '%d %s' "$m" "$(_l МБ MB)"; fi; }
SPACE_SHORT=0
space_report() {
  local m need free st rc=0 res
  SPACE_SHORT=0
  printf '%s%s%s\n' "$C_H" "$(_l 'Место на диске (оценка)' 'Disk space (estimate)')" "$C_0"
  for m in "${!SPACE_NEED[@]}"; do
    res=$(( ${SPACE_TOTAL[$m]:-0} * RS_RESERVE_PCT / 100 )); need=$(( SPACE_NEED[$m] + res )); free=${SPACE_FREE[$m]:-0}
    if (( need > free )); then st="${C_R}$(_l 'НЕ ХВАТАЕТ' 'NOT ENOUGH') $(_mb $(( need - free )))${C_0}"; rc=1; SPACE_SHORT=1
    else st="${C_G}OK${C_0}"; fi
    printf '  %s  %s %s (+%s%% %s %s) · %s %s · %s\n' "$(_pad "$m" 20)" "$(_l нужно need)" "$(_mb "${SPACE_NEED[$m]}")" "$RS_RESERVE_PCT" "$(_l запас reserve)" "$(_mb "$res")" "$(_l свободно free)" "$(_mb "$free")" "$st"
    _ev msg "$(_l 'Место' 'Space') $m: $(_l нужно need) $(_mb "$need"), $(_l свободно free) $(_mb "$free")"
  done
  return $rc
}

# После remove с --purge: удалить каталог раннера, пустые родительские каталоги ~/git-runner/ИМЯ и запись в реестре.
PURGE=0 LOCAL=0
runner_purge() {
  if (( ! PURGE )); then log "$(_l "Каталог $BASE_DIR оставлен (удалить вместе с ним: --purge)" "Directory $BASE_DIR kept (to delete it too: --purge)")"; return 0; fi
  local home; home=$(user_home "$RUNNER_USER")
  case $BASE_DIR in /|/home|/root|/opt|/usr|/usr/*|/etc|/etc/*|/var|"$home"|"") die "$(_l "Отказ удалять каталог $BASE_DIR" "Refusing to delete $BASE_DIR")" ;; esac
  rm -rf -- "$BASE_DIR"
  [[ -n $home ]] && rmdir -- "$(dirname "$BASE_DIR")" "$home/git-runner" 2>/dev/null || true
  registry_del "$BASE_DIR"
  log "$(_l "Каталог удалён" "Directory deleted"): $BASE_DIR"
}
# Перед установкой раннера: хватит ли места под раннер и рабочий каталог (_work), в Docker-режиме — под образ.
NO_SPACE_CHECK=0
runner_space_check() { # площадка
  space_add "$BASE_DIR" $(( $(size_of "runner-$1") + $(size_of runner-work) ))
  [[ ${MODE:-native} == docker ]] && space_add "$(docker info --format '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)" "$(size_of runner-docker)"
  space_report && return 0
  (( NO_SPACE_CHECK )) && { warn "$(_l "Места может не хватить; проверка отключена (--no-space-check)" "There may not be enough space; the check is disabled (--no-space-check)")"; return 0; }
  printf '%s[x]%s %s\n' "$C_R" "$C_0" "$(_l "Недостаточно места на диске для раннера. Освободите место или запустите с --no-space-check" "Not enough disk space for the runner. Free some space or run with --no-space-check")" >&2
  _ev err "$(_l "Недостаточно места на диске" "Not enough disk space")"; exit 5
}
