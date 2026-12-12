#!/usr/bin/env bash
# Лицензионные соглашения сторонних компаний: каталог, вопрос на шаге установки, строка «принята/отклонена», итог.
# Подключается из common.sh. Флаг --accept-licenses (LIC_AUTO=1) принимает условия без вопроса; без него
# установка спрашивает на каждом шаге, где нужно согласие: в терминале — вопрос y/N, под меню (TUI) — окно меню
# (через RS_ASK, см. lic_ask), без терминала — условия отклоняются и компонент пропускается.
#
# Каталог: id|флаги|производитель|условия (ru)|условия (en)|ссылка|примечание (ru)|примечание (en)
#   флаги — шаги prepare-env.sh через пробел: «ФЛАГ» — шаг целиком пропускается без согласия (проверяет section),
#   «~ФЛАГ» — шаг показывается в списке, а вопрос задаёт сам код шага (lic_ask), «@zypper» — если пакетный менеджер zypper.
LIC_DB=(
"android|ANDROID|Google|Лицензионное соглашение Android SDK (и остальные лицензии, которые показывает sdkmanager --licenses)|Android SDK License Agreement (and the other licenses shown by sdkmanager --licenses)|https://developer.android.com/studio/terms|Нужно для Android SDK, NDK и дополнительных пакетов Android. После согласия ответы «y» в sdkmanager --licenses даёт скрипт.|Needed for the Android SDK, NDK and extra Android packages. Once you agree, the script answers 'y' in sdkmanager --licenses."
"chrome|CHROME|Google|Условия использования Google Chrome|Google Chrome Terms of Service|https://www.google.com/chrome/terms/||"
"edge|edge|Microsoft|Условия лицензии Microsoft Edge|Microsoft Edge license terms|https://explore.microsoft.com/edge/terms|Также msedgedriver: https://developer.microsoft.com/microsoft-edge/tools/webdriver/eula|Also msedgedriver: https://developer.microsoft.com/microsoft-edge/tools/webdriver/eula"
"miniconda|miniconda|Anaconda Inc.|Условия использования Anaconda (установщик Miniconda запускается с -b, это согласие с лицензией)|Anaconda Terms of Service (the Miniconda installer runs with -b, which accepts its license)|https://www.anaconda.com/legal/terms/terms-of-service|Организациям от 200 сотрудников для каналов Anaconda (defaults) нужна платная лицензия; conda-forge бесплатен.|Organizations with 200+ employees need a paid license for Anaconda channels (defaults); conda-forge is free."
"codeql|codeql|GitHub|Условия CodeQL (GitHub CodeQL Terms and Conditions)|GitHub CodeQL Terms and Conditions|https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md|Бесплатно для открытого кода и исследований; для закрытого кода нужна лицензия GitHub Code Security / Advanced Security.|Free for open source and research; private code needs a GitHub Code Security / Advanced Security license."
"mongodb|mongodb|MongoDB Inc.|Server Side Public License (SSPL) v1|Server Side Public License (SSPL) v1|https://www.mongodb.com/legal/licensing/server-side-public-license|Ограничивает предоставление MongoDB как сервиса третьим лицам.|Restricts offering MongoDB as a service to third parties."
"zypper|@zypper|SUSE / openSUSE|Лицензии пакетов, которые zypper просит подтвердить (--auto-agree-with-licenses)|Package licenses that zypper asks to confirm (--auto-agree-with-licenses)||Если отклонить, zypper ставит пакеты без этого ключа: пакет, требующий согласия, не установится.|If declined, zypper runs without this option: a package that needs consent will not install."
)
LIC_AUTO=${LIC_AUTO:-0}
declare -A LIC_ANS=()      # id → y|n (ответ за этот запуск)
LIC_ROWS=()                # для итога: «id|y|кем»

lic_field() { # lic_field id N -> LF (поля: 1 флаги, 2 производитель, 3 ru, 4 en, 5 ссылка, 6 прим. ru, 7 прим. en)
  local r f; LF=""
  for r in "${LIC_DB[@]}"; do
    [[ ${r%%|*} == "$1" ]] || continue
    IFS='|' read -r -a f <<<"$r"; LF=${f[$2]:-}; return 0
  done
  return 1
}
lic_terms() { if [[ ${MENU_LANG:-ru} == en ]]; then lic_field "$1" 4; else lic_field "$1" 3; fi; }
lic_note()  { if [[ ${MENU_LANG:-ru} == en ]]; then lic_field "$1" 7; else lic_field "$1" 6; fi; }
lic_vendor() { lic_field "$1" 2; }
lic_url()   { lic_field "$1" 5; }

# Какие соглашения нужны при текущих флагах → LIC_NEED (ids). Флаги проверяет flag_on из common.sh (prepare-env.sh)
# или, если переданы аргументы prepare-env.sh (меню: --full, --android, --ndk …), — по ним.
declare -A _LIC_ARGS=()
_lic_on() {
  (( ${#_LIC_ARGS[@]} )) || { flag_on "$1"; return; }
  [[ -n ${_LIC_ARGS[full]:-} || -n ${_LIC_ARGS[${1,,}]:-} ]]
}
lic_needed() {
  local r id fl f a; LIC_NEED=(); _LIC_ARGS=()
  for a in "$@"; do a=${a#--}; _LIC_ARGS[${a,,}]=1; done
  (( $# )) && _LIC_ARGS[-]=1   # аргументы заданы (даже без флагов стеков)
  [[ -n ${_LIC_ARGS[ndk]:-}${_LIC_ARGS[androidextra]:-} ]] && _LIC_ARGS[android]=1
  for r in "${LIC_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      case $f in
        @zypper) command -v zypper >/dev/null 2>&1 && { LIC_NEED+=("$id"); break; } ;;
        *) _lic_on "${f#\~}" && { LIC_NEED+=("$id"); break; } ;;
      esac
    done
  done
  _LIC_ARGS=()
  return 0
}
# Соглашения, без которых шаг ФЛАГ пропускается целиком (флаг без «~»)
lic_for_flag() {
  local r id fl f; LIC_SEC=()
  for r in "${LIC_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do [[ ${f,,} == "${1,,}" ]] && LIC_SEC+=("$id"); done
  done
  return 0
}

C_M=''; [[ -t 1 ]] && C_M=$'\033[1;35m'
# Блок перед установкой: какие условия каких компаний встретятся и как будет получено согласие
lic_banner() {
  lic_needed
  (( ${#LIC_NEED[@]} )) || return 0
  local id
  printf '\n%s== %s ==%s\n' "$C_M" "$(_l 'Лицензионные соглашения сторонних компаний' 'Third-party license agreements')" "$C_0"
  for id in "${LIC_NEED[@]}"; do
    lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF; lic_url "$id"; local u=$LF; lic_note "$id"; local n=$LF
    printf '  %s%s%s %s%s%s — %s\n' "$C_M" "$SYM_LIC" "$C_0" "$C_H" "$v" "$C_0" "$t"
    [[ -n $u ]] && printf '      %s%s%s\n' "$C_D" "$u" "$C_0"
    [[ -n $n ]] && printf '      %s%s%s\n' "$C_D" "$n" "$C_0"
  done
  if (( LIC_AUTO )); then
    printf '  %s%s%s\n' "$C_Y" "$(_l 'Включено «автоматически принимать условия» (--accept-licenses): согласие даётся без вопроса.' 'Auto-accept license terms is on (--accept-licenses): consent is given without asking.')" "$C_0"
  elif _lic_can_ask; then
    printf '  %s\n' "$(_l 'На каждом шаге с такими условиями установка спросит ваше согласие.' 'Each step with such terms will ask for your consent.')"
  else
    printf '  %s%s%s\n' "$C_Y" "$(_l 'Нет терминала для вопроса: эти условия будут отклонены, компоненты пропущены. Чтобы принять, запустите с --accept-licenses.' 'No terminal to ask: these terms will be declined and the components skipped. To accept, run with --accept-licenses.')" "$C_0"
  fi
  return 0
}
_lic_can_ask() { [[ -n ${RS_ASK:-} && -d ${RS_ASK:-} ]] || { [[ ${RUNNER_NONINTERACTIVE:-0} != 1 ]] && [[ -t 0 ]]; }; }

# lic_ask id → 0 — условия приняты, 1 — отклонены. Спрашивает один раз за запуск, всегда печатает строку итога.
lic_ask() {
  local id=$1 a="" by
  if [[ -n ${LIC_ANS[$id]:-} ]]; then [[ ${LIC_ANS[$id]} == y ]]; return; fi
  lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF; lic_url "$id"; local u=$LF
  if (( LIC_AUTO )); then a=y; by=auto
  elif [[ -n ${RS_ASK:-} && -d ${RS_ASK:-} ]]; then
    # Под меню (TUI): спросить через окно меню и ждать ответа (файл ID.ans в каталоге RS_ASK)
    rm -f "$RS_ASK/$id.ans"; _ev ask "$id"
    while [[ ! -s $RS_ASK/$id.ans ]]; do sleep 0.3; done
    a=$(head -c1 "$RS_ASK/$id.ans"); by=user
  elif _lic_can_ask; then
    printf '\n%s%s'"$SYM_LIC"' %s%s\n' "$_IND" "$C_M" "$(_l 'Нужно ваше согласие с условиями' 'Your consent to these terms is needed')" "$C_0"
    printf '%s  %s%s%s — %s\n' "$_IND" "$C_H" "$v" "$C_0" "$t"
    [[ -n $u ]] && printf '%s  %s\n' "$_IND" "$u"
    lic_note "$id"; [[ -n $LF ]] && printf '%s  %s%s%s\n' "$_IND" "$C_D" "$LF" "$C_0"
    read -r -p "$_IND  $(_l 'Принять условия? (y — принять, Enter — отклонить)' 'Accept the terms? (y — accept, Enter — decline)') [y/N]: " a || a=""
    by=user
  else a=n; by=noterm; fi
  [[ $a =~ ^[yYдД] ]] && a=y || a=n
  LIC_ANS[$id]=$a; LIC_ROWS+=("$id|$a|$by")
  local how st
  case $by in auto) how=$(_l 'автоматически (--accept-licenses)' 'automatically (--accept-licenses)') ;; user) how=$(_l 'вами' 'by you') ;; *) how=$(_l 'нет терминала для вопроса' 'no terminal to ask') ;; esac
  if [[ $a == y ]]; then st=$(_l 'принята' 'accepted'); printf '%s%s'"$SYM_LIC"'%s %s: %s (%s) — %s%s%s, %s\n' "$_IND" "$C_M" "$C_0" "$(_l 'Лицензия' 'License')" "$t" "$v" "$C_G" "$st" "$C_0" "$how"
  else st=$(_l 'отклонена' 'declined'); printf '%s%s'"$SYM_LIC"'%s %s: %s (%s) — %s%s%s, %s\n' "$_IND" "$C_M" "$C_0" "$(_l 'Лицензия' 'License')" "$t" "$v" "$C_Y" "$st" "$C_0" "$how"; fi
  _ev lic "$id" "$a" "$v — $t: $st"
  _log_init; printf '%s LICENSE %s: %s — %s%s (%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$([[ $a == y ]] && echo ACCEPTED || echo DECLINED)" "$v" "$t" "${u:+ <$u>}" "$by" >> "$RS_LOG"
  [[ $a == y ]]
}
# Итог: какие условия приняты и отклонены за этот запуск
lic_summary() {
  (( ${#LIC_ROWS[@]} )) || return 0
  local r id a by
  printf '\n%s%s%s\n' "$C_M" "$(_l '─── Лицензионные соглашения ───' '─── License agreements ───')" "$C_0"
  for r in "${LIC_ROWS[@]}"; do
    IFS='|' read -r id a by <<<"$r"
    lic_vendor "$id"; local v=$LF; lic_terms "$id"; local t=$LF
    if [[ $a == y ]]; then printf '  %s%s%s  %s — %s\n' "$C_G" "$(_pad "$(_l 'принята' 'accepted')" 10)" "$C_0" "$v" "$t"
    else printf '  %s%s%s  %s — %s\n' "$C_Y" "$(_pad "$(_l 'отклонена' 'declined')" 10)" "$C_0" "$v" "$t"; fi
  done
  return 0
}

# ── Шаги, где нужен ваш ввод или действие (кроме согласия с лицензией) ──
# Сама установка ничего не спрашивает (stdin — /dev/null, DEBIAN_FRONTEND=noninteractive, NEEDRESTART_MODE=l);
# здесь — то, что нужно сделать до или после неё. Каталог: id|флаги|ru|en; флаги как в LIC_DB,
# «@always» — любой запуск prepare-env.sh, «@scopeuser» — область «только пользователь».
ACT_DB=(
"docker|DOCKER|После установки Docker: пользователям группы docker нужно выйти и войти снова (или перезапустить службу раннера), иначе docker без sudo не работает|After Docker is installed, users in the docker group must log out and in again (or restart the runner service), otherwise docker does not work without sudo"
"scopeuser|@scopeuser|Только пользователь: чтобы PATH и переменные подхватились, пользователю нужно открыть новый сеанс (войти снова), а службе раннера — перезапуститься|User only: the user must open a new session (log in again) and the runner service must restart to pick up PATH and variables"
)
ACT_NEED=()
act_text() { local r f; for r in "${ACT_DB[@]}"; do [[ ${r%%|*} == "$1" ]] || continue; IFS='|' read -r -a f <<<"$r"; [[ ${MENU_LANG:-ru} == en ]] && LF=${f[3]} || LF=${f[2]}; return 0; done; LF=''; return 1; }
# act_needed [аргументы prepare-env.sh] → ACT_NEED (меню передаёт аргументы, prepare-env.sh — нет)
# shellcheck disable=SC2120
act_needed() {
  local r id fl f a scope=${SCOPE:-all}; ACT_NEED=(); _LIC_ARGS=()
  for a in "$@"; do [[ $a == user ]] && scope=user; a=${a#--}; _LIC_ARGS[${a,,}]=1; done
  (( $# )) && _LIC_ARGS[-]=1
  for r in "${ACT_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      case $f in
        @always) ACT_NEED+=("$id"); break ;;
        @scopeuser) [[ $scope == user ]] && { ACT_NEED+=("$id"); break; } ;;
        *) _lic_on "$f" && { ACT_NEED+=("$id"); break; } ;;
      esac
    done
  done
  _LIC_ARGS=()
  return 0
}
# Блок перед установкой + строка в журнале
act_banner() {
  act_needed
  (( ${#ACT_NEED[@]} )) || return 0
  local id
  printf '\n%s== %s ==%s\n' "$C_Y" "$(_l 'Нужен ваш ввод или действие' 'Your input or action is needed')" "$C_0"
  _log_init
  for id in "${ACT_NEED[@]}"; do
    act_text "$id"; printf '  %s!%s %s\n' "$C_Y" "$C_0" "$LF"
    printf '%s INPUT NEEDED: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$LF" >> "$RS_LOG"
  done
  return 0
}
# Перед шагом ФЛАГ: напомнить, что после него нужно ваше действие
act_note() {
  local r id fl f
  for r in "${ACT_DB[@]}"; do
    id=${r%%|*}; fl=${r#*|}; fl=${fl%%|*}
    for f in $fl; do
      [[ ${f,,} == "${1,,}" ]] || continue
      act_text "$id"; printf '  %s[!]%s %s\n' "$C_Y" "$C_0" "$LF"; _ev msg "! $LF"
      _log_init; printf '%s INPUT NEEDED (%s): %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$LF" >> "$RS_LOG"
    done
  done
  return 0
}
# Что при области «только пользователь» всё равно ставится на всю машину
scope_machine_text() {
  _l 'Внимание: «только пользователь» касается только инструментов (кэш версий, ~/.local, переменные и PATH пользователя). На ВСЮ машину всё равно ставятся: системные пакеты apt/dnf/zypper/pacman (базовый набор, компиляторы, Java из пакетов, Ruby, PHP, R, базы данных, веб-серверы, Chrome, Edge, Azure CLI и др.), Docker Engine и его служба, репозитории и ключи пакетов, Homebrew (пользователь linuxbrew), службы systemd раннеров. Они доступны всем пользователям и удаляются только «Удалением окружения раннера» (всё отмечено) без --scope.' \
     'Note: "user only" covers only the tools (version cache, ~/.local, the user'"'"'s variables and PATH). These are still installed for the WHOLE machine: system apt/dnf/zypper/pacman packages (base set, compilers, packaged Java, Ruby, PHP, R, databases, web servers, Chrome, Edge, Azure CLI and more), Docker Engine and its service, package repositories and keys, Homebrew (user linuxbrew), the runners'"'"' systemd services. All users can use them, and only "Remove the runner environment" (everything marked) without --scope removes them.'
}
