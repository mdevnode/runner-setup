#!/usr/bin/env bash
# Интерактивное меню-мастер: площадка -> пользователь -> инструменты -> регистрация -> запуск.
# Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются только после подтверждения.
# В интерактивном терминале (не меньше 60x20) меню работает как полноэкранный TUI: стрелки, чекбоксы, формы, скрытый ввод
# секретов, живой экран хода установки. Иначе — прежний режим «вопрос — ответ» (его же включает RUNNER_PLAIN=1;
# RUNNER_NONINTERACTIVE=1 тоже отключает TUI).
# Использование: sudo ./menu-linux.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/linux   # скрипты лежат в linux/ рядом с этим меню
source "$DIR/common.sh"
source "$DIR/tui.sh"
require_root

# Ошибка во время TUI: сначала вернуть обычный экран, иначе сообщение пропадёт вместе с ним
eval "_common_$(declare -f die)"
die() { tui_stop; _common_die "$@"; }
TUI=0; tui_available && TUI=1
trap 'pg_abort; tui_stop' EXIT
trap 'exit 130' INT   # сообщение «Прервано.» печатает проход главного цикла (внизу файла)
TUI_APP="RUNNER SETUP · Linux"

# ───────────────────────── язык интерфейса / UI language ─────────────────────────
# MENU_LANG=ru|en пропускает вопрос о языке. Тексты самих скриптов установки остаются на русском; ход установки (шаги, результаты, итог) — на выбранном языке.
UI_LANG=${MENU_LANG:-}
_t() { if [[ $UI_LANG == en ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }   # _t "по-русски" "English"
choose_language() {
  if [[ $UI_LANG != ru && $UI_LANG != en ]]; then
    if (( TUI )); then
      tui_start; TUI_STEP=0; TUI_SUB="Linux"; TUI_TITLE="Язык / Language"; TUI_INFO=()
      TUI_FOOT="^v · Enter · Esc — выход / exit"
      tui_menu 1 "1|Русский||" "2|English||" || exit 0
      [[ $MENU_KEY == 2 ]] && UI_LANG=en || UI_LANG=ru
    else
      echo; echo "  1) Русский"; echo "  2) English"
      local r; while :; do read -r -p "> Язык / Language [1]: " r; case ${r:-1} in 1|ru|RU) UI_LANG=ru; break ;; 2|en|EN) UI_LANG=en; break ;; esac; done
    fi
  fi
  export MENU_LANG=$UI_LANG
  TUI_LANG=$UI_LANG
  return 0
}
choose_language
(( TUI )) && tui_stop   # TUI включается в каждом проходе главного цикла (внизу файла)


# ───────────────────────── оформление ─────────────────────────
COLS=$(tput cols 2>/dev/null || echo 80); ((COLS > 100)) && COLS=100; ((COLS < 60)) && COLS=60
if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; CY=$'\e[36m'; GR=$'\e[32m'; YE=$'\e[33m'; RS=$'\e[0m'; else B=; D=; CY=; GR=; YE=; RS=; fi
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
cls() { [[ -t 1 ]] && printf '\e[H\e[2J\e[3J'; return 0; }
if [[ $UI_LANG == en ]]; then STEPS=("Platform" "User" "Tools" "Token" "Run"); else STEPS=("Площадка" "Пользователь" "Инструменты" "Токен" "Запуск"); fi
header() { # $1 номер шага (0 — без индикатора), $2 заголовок экрана
  local n=$1 title=$2 i bar="" inner=$((COLS - 2))
  cls
  printf '%s┌%s┐%s\n' "$CY" "$(rep ─ $inner)" "$RS"
  printf '%s│%s %s%s%s%s│%s\n' "$CY" "$RS" "$B" "$(_pad "RUNNER SETUP · Linux · $title" $((inner - 1)))" "$RS" "$CY" "$RS"
  printf '%s└%s┘%s\n' "$CY" "$(rep ─ $inner)" "$RS"
  if ((n > 0)); then
    for i in "${!STEPS[@]}"; do
      if ((i + 1 == n)); then bar+="${B}${GR}* $((i + 1)) ${STEPS[i]}${RS}"
      elif ((i + 1 < n)); then bar+="${D}+ $((i + 1)) ${STEPS[i]}${RS}"
      else bar+="${D}o $((i + 1)) ${STEPS[i]}${RS}"; fi
      ((i < ${#STEPS[@]} - 1)) && bar+="${D} > ${RS}"
    done
    printf ' %s\n' "$bar"
  fi
  echo
}
hint() { printf '%s%s%s\n' "$D" "$*" "$RS"; }
hr() { printf '%s%s%s\n' "$D" "$(rep ─ $((COLS)))" "$RS"; }
pause() { [[ -t 0 ]] && read -r -s -n1 -p "${D}$(_t 'Нажмите любую клавишу' 'Press any key')$SYM_ELL${RS}" _ && echo; return 0; }

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "${B}>${RS} $p${d:+ ${D}[$d]${RS}}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "$(_t "Поле обязательно" "Required field")"; done; }
ask_secret() { while :; do read -r -s -p "${B}>${RS} $1 ${D}$(_t '(ввод скрыт)' '(input hidden)')${RS}: " REPLY; echo; [[ -n $REPLY ]] && return; warn "$(_t "Поле обязательно" "Required field")"; done; }
# Имя раннера: только строчная латиница, цифры и тире
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
ask_name() {
  local prompt=$1 buf="" c
  while :; do
    if [[ -t 0 ]]; then
      printf '%s %s: ' "${B}>${RS}" "$prompt" >&2
      buf=""
      while IFS= read -rsn1 c; do
        if [[ -z $c ]]; then break                                   # Enter
        elif [[ $c == $'\x7f' || $c == $'\b' ]]; then              # Backspace
          [[ -n $buf ]] && { buf=${buf%?}; printf '\b \b' >&2; }
        else
          c=$(clean_name "$c")                                       # lower + фильтр
          [[ -n $c ]] && { buf+=$c; printf '%s' "$c" >&2; }
        fi
      done
      echo >&2
    else
      read -r -p "$prompt: " buf; buf=$(clean_name "$buf")
    fi
    [[ -n $buf ]] && { REPLY=$buf; return; }
    warn "$(_t "Имя не может быть пустым: допустимы строчные латинские буквы, цифры и тире" "The name cannot be empty: lowercase Latin letters, digits and dashes only")"
  done
}
ask_secret_opt() { read -r -s -p "${B}>${RS} $1: " REPLY; echo; }   # скрытый ввод, можно пустое

STACK_KEYS=(docker node go java dotnet rust cloud installers ruby php terraform aws azure android ndk chrome firefox webdrivers gh utils llvm gradle pwsh podman packer gcloud
  jdks dotnetall kotlin swift bazel homebrew haskell julia r fortran miniconda pipx vcpkg ant sbt databases webservers ansible bicep azcopy sam kind azdevops selenium edge imagemagick androidextra npmtools fastlane pulumi
  gccs nvm pythons phpextras codeql pwshmodules security k8stools iactools golangci buildcache webtools zig lua erlang clojure ocaml flutter playwright redis mongodb rabbitmq docs latex)
declare -A STACK_LABEL=(
  [docker]="Docker Engine + compose + buildx"      [node]="Node.js (npm, corepack)"        [go]="Go"
  [java]="OpenJDK 17 + Maven"                       [dotnet]=".NET SDK (LTS)"                  [rust]="Rust (rustup, clippy, rustfmt)"
  [cloud]="kubectl + Helm"                          [installers]="Установщики: dpkg-deb, appimagetool" [ruby]="Ruby"
  [php]="PHP + Composer"                            [terraform]="Terraform"                    [aws]="AWS CLI v2"
  [azure]="Azure CLI"                               [android]="Android SDK"                    [ndk]="Android NDK (включает Android SDK)"
  [chrome]="Google Chrome"                          [firefox]="Firefox"                        [webdrivers]="ChromeDriver + Geckodriver"
  [gh]="GitHub CLI"                                 [utils]="yq, shellcheck, zstd, xvfb, rpm, autotools"  [llvm]="Clang / LLVM"
  [gradle]="Gradle (включает JDK)"                  [pwsh]="PowerShell 7 + Pester + PSScriptAnalyzer"     [podman]="Podman, Buildah, Skopeo"
  [packer]="Packer"                                 [gcloud]="Google Cloud CLI"
  [jdks]="JDK Temurin (несколько версий)"           [dotnetall]=".NET SDK (несколько версий)" [kotlin]="Kotlin"
  [swift]="Swift (только Ubuntu)"                   [bazel]="Bazel (Bazelisk)"                 [homebrew]="Homebrew"
  [haskell]="Haskell: GHC, Cabal, Stack (ghcup)"    [julia]="Julia"                            [r]="R"
  [fortran]="Fortran (gfortran)"                    [miniconda]="Miniconda"                    [pipx]="pipx"
  [vcpkg]="vcpkg"                                   [ant]="Apache Ant"                         [sbt]="sbt"
  [databases]="PostgreSQL, MySQL, sqlite3 (службы выключены)"  [webservers]="nginx, Apache (службы выключены)"  [ansible]="Ansible"
  [bicep]="Bicep"                                   [azcopy]="AzCopy"                          [sam]="AWS SAM CLI + Session Manager plugin"
  [kind]="Kind, Minikube, Kustomize"                [azdevops]="Azure CLI: расширение azure-devops"  [selenium]="Selenium server"
  [edge]="Microsoft Edge"                           [imagemagick]="ImageMagick"                [androidextra]="Android: эмулятор, платформы 35/36, build-tools 35/36, CMake"
  [npmtools]="Node-инструменты: newman, lerna, parcel, yarn"  [fastlane]="Fastlane"  [pulumi]="Pulumi"
  [gccs]="GCC/G++/gfortran 12, 13, 14"             [nvm]="nvm и n (менеджеры Node)"          [pythons]="Python (uv), PyPy, Poetry"
  [phpextras]="PHPUnit, Xdebug, PCOV"               [codeql]="CodeQL bundle (~1 ГБ)"           [pwshmodules]="PowerShell: модули Az, Microsoft.Graph"
  [security]="trivy, grype, syft, cosign, hadolint, gitleaks"  [k8stools]="k9s, argocd, flux, skaffold"  [iactools]="tflint, terragrunt, terraform-docs, checkov"
  [golangci]="golangci-lint"                        [buildcache]="ccache, sccache"             [webtools]="pnpm, Deno, Bun"
  [zig]="Zig"                                       [lua]="Lua, LuaRocks"                      [erlang]="Erlang + Elixir"
  [clojure]="Clojure, Leiningen"                    [ocaml]="OCaml, opam"                      [flutter]="Flutter / Dart"
  [playwright]="Playwright + браузеры"              [redis]="Redis (служба выключена)"         [mongodb]="MongoDB (служба выключена)"
  [rabbitmq]="RabbitMQ (служба выключена)"          [docs]="pandoc, graphviz, doxygen, protobuf, sphinx"  [latex]="LaTeX (texlive)")
if [[ $UI_LANG == en ]]; then
  STACK_LABEL[installers]="Installers: dpkg-deb, appimagetool"; STACK_LABEL[ndk]="Android NDK (includes Android SDK)"
  STACK_LABEL[gradle]="Gradle (includes JDK)"; STACK_LABEL[swift]="Swift (Ubuntu only)"
  STACK_LABEL[databases]="PostgreSQL, MySQL, sqlite3 (services disabled)"; STACK_LABEL[webservers]="nginx, Apache (services disabled)"
  STACK_LABEL[azdevops]="Azure CLI: azure-devops extension"; STACK_LABEL[androidextra]="Android: emulator, platforms 35/36, build-tools 35/36, CMake"
  STACK_LABEL[npmtools]="Node tools: newman, lerna, parcel, yarn"; STACK_LABEL[nvm]="nvm and n (Node managers)"
  STACK_LABEL[codeql]="CodeQL bundle (~1 GB)"; STACK_LABEL[pwshmodules]="PowerShell: Az, Microsoft.Graph modules"
  STACK_LABEL[playwright]="Playwright + browsers"; STACK_LABEL[redis]="Redis (service disabled)"; STACK_LABEL[mongodb]="MongoDB (service disabled)"
  STACK_LABEL[rabbitmq]="RabbitMQ (service disabled)"
  STACK_LABEL[jdks]="Temurin JDK (several versions)"; STACK_LABEL[dotnetall]=".NET SDK (several versions)"
fi

# ───────────────────────── версии: несколько рядом ─────────────────────────
# Стеки с выбором версий: VER_OPTS — что можно выбрать, VER_SEL — отмечено, VER_DEF — версия по умолчанию (в PATH).
# В prepare-env.sh уходят как --python 3.9,3.12 --python-default 3.12 (VER_FLAG). Пустой VER_SEL — прежнее поведение стека.
VER_KEYS=(pythons node jdks go dotnetall)
declare -A VER_FLAG=([pythons]=python [node]=node [jdks]=java [go]=go [dotnetall]=dotnet)
declare -A VER_OPTS=([pythons]="3.8 3.9 3.10 3.11 3.12 3.13 3.14" [node]="18 20 22 24 26" [jdks]="8 11 17 21 25"
  [go]="1.23 1.24 1.25 1.26 1.27" [dotnetall]="6.0 8.0 9.0 10.0 11.0")
declare -A VER_SEL=([pythons]="3.9 3.10 3.11 3.12 3.13 3.14" [node]="22 24 26" [jdks]="8 11 17 21 25" [go]="1.25 1.26" [dotnetall]="8.0 9.0 10.0")
declare -A VER_DEF=([pythons]=3.12 [node]=24 [jdks]=17 [go]=1.26 [dotnetall]="")
declare -A VER_NAME=([pythons]=Python [node]=Node.js [jdks]=JDK [go]=Go [dotnetall]=.NET)
has_vers() { [[ -n ${VER_OPTS[$1]:-} ]]; }
ver_partial() { has_vers "$1" || return 1; local o=(${VER_OPTS[$1]}) v=(${VER_SEL[$1]}); (( ${#v[@]} < ${#o[@]} )); }   # [+]: выбраны не все версии
ver_on() { [[ " ${VER_SEL[$1]} " == *" $2 "* ]]; }
ver_toggle() { # ключ версия: отметить/снять (порядок — как в VER_OPTS)
  local k=$1 v=$2 o out=""
  for o in ${VER_OPTS[$k]}; do
    if [[ $o == "$v" ]]; then ver_on "$k" "$o" || out+="$o "; elif ver_on "$k" "$o"; then out+="$o "; fi
  done
  VER_SEL[$k]=${out% }
  if [[ $k != dotnetall ]] && ! ver_on "$k" "${VER_DEF[$k]}"; then VER_DEF[$k]=${VER_SEL[$k]##* }; fi   # по умолчанию — новейшая из оставшихся
  [[ -n ${VER_SEL[$k]} ]] && SEL[$k]=1
  return 0
}
ver_default() { [[ $1 == dotnetall ]] && return 0; ver_on "$1" "$2" || ver_toggle "$1" "$2"; VER_DEF[$1]=$2; }
ver_summary() { # коротко для строки стека: «3.9 3.10 … *3.12» или «LTS»
  local k=$1 v out=""
  [[ -z ${VER_SEL[$k]} ]] && { printf '%s' "$(_t "набор по умолчанию" "default set")"; return 0; }
  for v in ${VER_SEL[$k]}; do out+="$v "; done
  out=${out% }; [[ -n ${VER_DEF[$k]} && $k != dotnetall ]] && out+=" *${VER_DEF[$k]}"
  printf '%s' "$out"
}
ver_args() { # добавить в ENV_ARGS флаги версий для отмеченных стеков
  local k
  for k in "${VER_KEYS[@]}"; do
    [[ ${SEL[$k]:-0} -eq 1 && -n ${VER_SEL[$k]} ]] || continue
    ENV_ARGS+=("--${VER_FLAG[$k]}" "${VER_SEL[$k]// /,}")
    [[ $k != dotnetall && -n ${VER_DEF[$k]} ]] && ENV_ARGS+=("--${VER_FLAG[$k]}-default" "${VER_DEF[$k]}")
  done
  return 0
}
env_args() { ENV_ARGS=(); local k
  if all_selected; then ENV_ARGS=(--full)
  else for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && ENV_ARGS+=("--$k"); done; fi
  ver_args
  ENV_ARGS+=("${SCOPE_ARGS[@]}")
}
# Экран версий в режиме «вопрос — ответ»: номер — переключить, dN — сделать версией по умолчанию
ver_screen() {
  local k=$1 opts=(${VER_OPTS[$1]}) i v m line t
  while :; do
    header 3 "$(_t Инструменты Tools) · ${VER_NAME[$k]} · $(_t версии versions)"
    for i in "${!opts[@]}"; do
      v=${opts[i]}; ver_on "$k" "$v" && m="${GR}x${RS}" || m=' '
      line="$(printf '  %2d) [%s] %s %s' $((i + 1)) "$m" "${VER_NAME[$k]}" "$v")"
      [[ $v == "${VER_DEF[$k]}" && $k != dotnetall ]] && line+="  ${B}* $(_t "по умолчанию" "default")${RS}"
      echo "$line"
    done
    echo; hr
    if [[ $k == dotnetall ]]; then hint "$(_t 'Номер — отметить/снять (несколько через пробел) · Enter — назад' 'Number — toggle (several separated by spaces) · Enter — back')"
    else hint "$(_t 'Номер — отметить/снять (несколько через пробел) · dN — версия по умолчанию · Enter — назад' 'Number — toggle (several separated by spaces) · dN — default version · Enter — back')"; fi
    read -r -p "${B}>${RS} $(_t Выбор Choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && return 0
    for t in $line; do
      if [[ $t =~ ^[dDвВ]([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 1 && BASH_REMATCH[1] <= ${#opts[@]} )); then ver_default "$k" "${opts[BASH_REMATCH[1]-1]}"
      elif [[ $t =~ ^[0-9]+$ ]] && (( t >= 1 && t <= ${#opts[@]} )); then ver_toggle "$k" "${opts[t-1]}"
      fi
    done
  done
}

# ───────────────────────── инструменты: группы ─────────────────────────
# Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты; он отмечен, только когда отмечены все.
declare -A SEL=()
if [[ $UI_LANG == en ]]; then GROUP_NAMES=("Languages and runtimes" "Build and compilers" "Containers and cloud" "Databases and services" "Android and mobile" "Browsers and testing" "Installers" "Security" "Tools")
else GROUP_NAMES=("Языки и рантаймы" "Сборка и компиляторы" "Контейнеры и облако" "Базы и сервисы" "Android и мобильные" "Браузеры и тесты" "Установщики" "Безопасность" "Инструменты"); fi
declare -A GROUP_KEYS=(
  [0]="node go java dotnet rust ruby php jdks dotnetall kotlin swift haskell julia r fortran miniconda pythons phpextras zig lua erlang clojure ocaml"
  [1]="llvm gccs gradle bazel vcpkg ant sbt buildcache homebrew nvm pipx npmtools webtools"
  [2]="docker podman cloud terraform packer aws azure gcloud bicep azcopy sam kind azdevops pulumi k8stools iactools ansible"
  [3]="databases webservers redis mongodb rabbitmq"
  [4]="android ndk androidextra fastlane flutter"
  [5]="chrome firefox edge webdrivers selenium playwright"
  [6]="installers"
  [7]="security codeql"
  [8]=""   # всё остальное попадает сюда автоматически
)
build_groups() {
  local k g seen=" "
  for g in 0 1 2 3 4 5 6 7; do seen+="${GROUP_KEYS[$g]} "; done
  local rest=""; for k in "${STACK_KEYS[@]}"; do [[ $seen == *" $k "* ]] || rest+="$k "; done
  GROUP_KEYS[8]=${rest% }
}
all_selected() { local k; for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]:-0} -eq 1 ]] || return 1; done; }
set_all() { local k; for k in "${STACK_KEYS[@]}"; do SEL[$k]=$1; done; }
group_count() { # $1 группа -> GN (отмечено), GT (всего)
  local k; GN=0; GT=0
  for k in ${GROUP_KEYS[$1]}; do GT=$((GT + 1)); if [[ ${SEL[$k]} -eq 1 ]]; then GN=$((GN + 1)); fi; done
}
group_mark() { group_count "$1"; if ((GN == GT)); then echo x; elif ((GN == 0)); then echo ' '; else echo '~'; fi; }
group_toggle() { local k mark; mark=$(group_mark "$1"); for k in ${GROUP_KEYS[$1]}; do [[ $mark == x ]] && SEL[$k]=0 || SEL[$k]=1; done; }
selected_count() { local k n=0; for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && n=$((n + 1)); done; echo $n; }

group_screen() { # $1 номер группы: раскрытый список
  local g=$1 keys=(${GROUP_KEYS[$1]}) i k m n line lbl hv="" colw=$((COLS - 6)) two=0
  for k in "${keys[@]}"; do if has_vers "$k"; then hv=1; fi; done
  ((COLS >= 96)) && { two=1; colw=$(((COLS - 8) / 2)); }
  while :; do
    header 3 "$(_t Инструменты Tools) · ${GROUP_NAMES[g]}"
    group_count "$g"; m=$(group_mark "$g")
    printf '  %s[%s]%s %s (%d/%d)   %s%s%s\n\n' "$B" "$m" "$RS" "$(_t 'Все в группе' 'All in group')" "$GN" "$GT" "$D" "$(_t '«a» — отметить/снять все' '«a» — select/clear all')" "$RS"
    for ((i = 0; i < ${#keys[@]}; i += (two ? 2 : 1))); do
      line=""
      for ((n = i; n < i + 1 + two && n < ${#keys[@]}; n++)); do
        k=${keys[n]}; [[ ${SEL[$k]} -eq 1 ]] && m="${GR}x${RS}" || m=' '
        lbl=${STACK_LABEL[$k]}; has_vers "$k" && lbl+=" · $(ver_summary "$k")"
        line+="$(printf '  %2d) [%s] ' $((n + 1)) "$m")$(_pad "$lbl" $((colw - 10)))"
      done
      echo "$line"
    done
    echo; hr
    hint "$(_t 'Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам' 'Number — toggle (several separated by spaces) · a — whole group · Enter — back to groups')"
    [[ -n $hv ]] && hint "$(_t 'vN — выбрать версии (Python, Node.js, JDK, Go, .NET)' 'vN — choose versions (Python, Node.js, JDK, Go, .NET)')"
    read -r -p "${B}>${RS} $(_t Выбор Choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && return 0
    for n in $line; do
      if [[ $n == a || $n == A ]]; then group_toggle "$g"
      elif [[ $n =~ ^[vVмМ]([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 1 && BASH_REMATCH[1] <= ${#keys[@]} )) && has_vers "${keys[BASH_REMATCH[1]-1]}"; then
        ver_screen "${keys[BASH_REMATCH[1]-1]}"
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#keys[@]} ]]; then k=${keys[n-1]}; SEL[$k]=$((1 - SEL[$k]))
      fi
    done
  done
}

choose_env() { # шаг «Инструменты»
  local g line n mark total=${#STACK_KEYS[@]} msg=""
  build_groups
  [[ -z ${SEL[docker]:-} ]] && set_all 1     # по умолчанию отмечено всё (Full package)
  while :; do
    header 3 "$(_t 'Набор инструментов' 'Tool set')"
    printf '  %s[x]%s %s%s%s — %s %s(%s)%s\n' "$D" "$RS" "$B" "$(_t 'Базовая группа' 'Base group')" "$RS" "$(_t 'git, jq, сборка, Python, установка раннера' 'git, jq, build tools, Python, runner install')" "$D" "$(_t 'включено по умолчанию' 'enabled by default')" "$RS"
    all_selected && mark=x || mark=' '
    printf '  %s 0) [%s] Full package%s — %s  %s(%s %d/%d)%s\n\n' "$B" "$mark" "$RS" "$(_t 'все группы целиком' 'all groups')" "$D" "$(_t выбрано selected)" "$(selected_count)" "$total" "$RS"
    for g in "${!GROUP_NAMES[@]}"; do
      group_count "$g"; mark=$(group_mark "$g")
      printf '  %2d) [%s] %s %s(%d/%d)%s\n' $((g + 1)) "$mark" "$(_pad "${GROUP_NAMES[g]}" 26)" "$D" "$GN" "$GT" "$RS"
    done
    echo; hr
    hint "$(_t 'N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить' 'N — open group · tN — toggle whole group · 0 — Full package · Enter — continue')"
    [[ -n $msg ]] && { warn "$msg"; msg=""; }
    read -r -p "${B}>${RS} $(_t Выбор Choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && break
    for n in $line; do
      if [[ $n == 0 ]]; then all_selected && set_all 0 || set_all 1
      elif [[ $n =~ ^[tTтТ]([0-9]+)$ && ${BASH_REMATCH[1]} -ge 1 && ${BASH_REMATCH[1]} -le ${#GROUP_NAMES[@]} ]]; then group_toggle $((BASH_REMATCH[1] - 1))
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#GROUP_NAMES[@]} ]]; then group_screen $((n - 1))
      elif [[ $n == b || $n == B ]]; then msg="$(_t "Базовую группу снять нельзя" "The base group cannot be cleared")"
      else msg="$(_t "Неизвестный пункт" "Unknown option"): $n"; fi
    done
  done
  env_args
  return 0
}
tools_summary() { if all_selected; then echo "Full package ($(_t "все" "all") $(selected_count)) + $(_t "базовая группа" "base group")"; else echo "$(_t "выбрано" "selected") $(selected_count) / ${#STACK_KEYS[@]} + $(_t "базовая группа" "base group")"; fi; }

# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "$(_t "Имя раннера не прошло проверку — установка/удаление отменены" "Runner name failed validation — install/remove cancelled")"; fi
done; }

# ───────────────────────── общий интерфейс шагов: TUI или «вопрос — ответ» ─────────────────────────
TUI_STEPS=("${STEPS[@]}")
UI_INFO=()   # абзацы над списком/формой следующего экрана
# Шаг: «2» — новый экран с полосой шагов; «=2» — в обычном режиме продолжение того же экрана (подзаголовок)
_plain_head() { if [[ $1 == =* ]]; then echo; echo "${B}$2${RS}"; else header "$1" "$2"; fi
  local l; for l in "${UI_INFO[@]}"; do hint "$l"; done; return 0; }
# ui_menu ШАГ "Заголовок" ПО_УМОЛЧАНИЮ "ключ|текст|пояснение|off" ... -> MENU_KEY; код 1 — назад (Esc в TUI)
ui_menu() {
  local step=$1 title=$2 def=$3 it k t n o valid=" "
  shift 3
  if (( TUI )); then
    TUI_STEP=${step#=}; TUI_TITLE=$title; TUI_INFO=(); for k in "${UI_INFO[@]}"; do tui_info_add "$k"; done; UI_INFO=()
    if tui_menu "$def" "$@"; then TUI_INFO=(); return 0; fi
    TUI_INFO=(); return 1
  fi
  _plain_head "$step" "$title"; UI_INFO=()
  for it in "$@"; do
    IFS='|' read -r k t n o <<<"$it"
    [[ $o == off ]] && continue
    if [[ $k == - ]]; then echo "${B}$t${RS}"; continue; fi
    valid+="$k "; echo "  $k) $t${n:+ ${D}($n)${RS}}"
  done
  [[ $step == =* ]] || { echo; hr; }
  while :; do
    if [[ -n $def ]]; then ask "$(_t Выбор Choice)" "$def"; else ask_required "$(_t Выбор Choice)"; fi
    [[ $valid == *" $REPLY "* ]] && { MENU_KEY=$REPLY; return 0; }
    warn "$(_t "Неизвестный пункт" "Unknown option"): $REPLY"
  done
}
# ui_form ШАГ "Заголовок" — поля из form_add (см. tui.sh); код 1 — назад (Esc в TUI)
ui_form() {
  local step=$1 title=$2 i d
  if (( TUI )); then
    TUI_STEP=${step#=}; TUI_INFO=(); for d in "${UI_INFO[@]}"; do tui_info_add "$d" "$T_DM"; done; UI_INFO=()
    if tui_form "$title"; then TUI_INFO=(); return 0; fi
    TUI_INFO=(); return 1
  fi
  _plain_head "$step" "$title"; UI_INFO=()
  while :; do
    for i in "${!FL[@]}"; do
      _form_vis "$i" || continue
      [[ -n ${FH[i]} && ${FT[i]} != bool ]] && hint "${FH[i]}"
      case ${FT[i]} in
        text)   if (( ${FR[i]:-0} )); then ask_required "${FL[i]}" "${FV[i]}"; else ask "${FL[i]}" "${FV[i]}"; fi; FV[i]=$REPLY ;;
        secret) if (( ${FR[i]:-0} )); then ask_secret "${FL[i]}"; else ask_secret_opt "${FL[i]} ${D}($(_t "ввод скрыт" "input hidden"))${RS}"; fi; FV[i]=$REPLY ;;
        name)   ask_name "${FL[i]}"; FV[i]=$REPLY ;;
        bool)   d=n; (( ${FV[i]:-0} )) && d=y
                ask "${FL[i]}? (y/n)" "$d"; if [[ $REPLY =~ ^[yYдД] ]]; then FV[i]=1; else FV[i]=0; fi ;;
        choice) while :; do ask "${FL[i]} (${FO[i]})" "${FV[i]}"; [[ "/${FO[i]}/" == *"/$REPLY/"* ]] && break; warn "$(_t "Допустимо" "Allowed"): ${FO[i]}"; done
                FV[i]=$REPLY ;;
      esac
    done
    FORM_ERR=""
    if [[ -z $FORM_CHECK ]] || $FORM_CHECK; then return 0; fi
    warn "$FORM_ERR"
  done
}
# ui_confirm "Заголовок" "Текст" y|n -> код 0 — да
ui_confirm() {
  if (( TUI )); then TUI_STEP=0; tui_confirm "$1" "$2" "${3:-n}"; return $?; fi
  echo; warn "$2"
  local d="y/N"; [[ ${3:-n} == y ]] && d="Y/n"
  ask "$1 ($d)" "${3:-n}"; [[ $REPLY =~ ^[yYдД] ]]
}

# ───────────────────────── инструменты: дерево групп (TUI) ─────────────────────────
TROWS=(); declare -A EXP=() EXPK=()   # EXPK — раскрытые списки версий у стеков
tools_rows() {
  local g k v
  TROWS=(base full)
  for g in "${!GROUP_NAMES[@]}"; do
    TROWS+=("g:$g")
    if (( ${EXP[$g]:-0} )); then for k in ${GROUP_KEYS[$g]}; do
      TROWS+=("k:$g:$k")
      if (( ${EXPK[$k]:-0} )) && has_vers "$k"; then for v in ${VER_OPTS[$k]}; do TROWS+=("v:$g:$k:$v"); done; fi
    done; fi
  done
  TUI_N=${#TROWS[@]}
  return 0
}
_tools_row() {
  local r=${TROWS[$1]} g k v
  R_MC=$T_G
  case $r in
    base) R_MARK="[x]"; R_MC=$T_DM; R_OFF=1
          R_TEXT="$(_t "Базовая группа — git, jq, сборка, Python, установка раннера" "Base group — git, jq, build tools, Python, runner install")"; R_NOTE="$(_t 'включено по умолчанию' 'enabled by default')" ;;
    full) if all_selected; then R_MARK="[x]"; else R_MARK="[ ]"; fi
          R_TEXT="Full package — $(_t "все группы целиком" "all groups")"; R_NOTE="$(_t выбрано selected) $(selected_count)/${#STACK_KEYS[@]}" ;;
    g:*)  g=${r#g:}; group_count "$g"; R_MARK="[$(group_mark "$g")]"
          if (( ${EXP[$g]:-0} )); then R_TEXT="v ${GROUP_NAMES[g]}"; else R_TEXT="> ${GROUP_NAMES[g]}"; fi; R_NOTE="$GN/$GT" ;;
    k:*)  k=${r##*:}; if [[ ${SEL[$k]:-0} -ne 1 ]]; then R_MARK="    [ ]"; elif ver_partial "$k"; then R_MARK="    [+]"; else R_MARK="    [x]"; fi; R_TEXT=${STACK_LABEL[$k]}
          if has_vers "$k"; then if (( ${EXPK[$k]:-0} )); then R_TEXT="v $R_TEXT"; else R_TEXT="> $R_TEXT"; fi; R_NOTE=$(ver_summary "$k"); fi ;;
    v:*)  k=${r#v:*:}; v=${k#*:}; k=${k%%:*}
          if ver_on "$k" "$v"; then R_MARK="        [x]"; else R_MARK="        [ ]"; fi; R_TEXT="${VER_NAME[$k]} $v"
          [[ $v == "${VER_DEF[$k]}" && $k != dotnetall ]] && R_NOTE="* $(_t "по умолчанию" "default")" ;;
  esac
  return 0
}
_tools_find() { local i; for i in "${!TROWS[@]}"; do [[ ${TROWS[i]} == "$1" ]] && { CUR=$i; return 0; }; done; return 0; }
_tools_key() {
  local r=${TROWS[CUR]} g k v
  case $KEY in
    ENTER) return 1 ;;
    ESC) return 2 ;;
    SPACE)
      case $r in
        full) if all_selected; then set_all 0; else set_all 1; fi ;;
        g:*) group_toggle "${r#g:}" ;;
        k:*) k=${r##*:}; SEL[$k]=$(( 1 - ${SEL[$k]:-0} )) ;;
        v:*) k=${r#v:*:}; ver_toggle "${k%%:*}" "${k#*:}" ;;
      esac ;;
    RIGHT) if [[ $r == g:* ]]; then EXP[${r#g:}]=1; tools_rows
           elif [[ $r == k:* ]] && has_vers "${r##*:}"; then EXPK[${r##*:}]=1; tools_rows; fi ;;
    LEFT)
      if [[ $r == g:* ]]; then EXP[${r#g:}]=0; tools_rows
      elif [[ $r == v:* ]]; then k=${r#v:}; g=${k%%:*}; k=${k#*:}; k=${k%%:*}; EXPK[$k]=0; tools_rows; _tools_find "k:$g:$k"
      elif [[ $r == k:* ]] && (( ${EXPK[${r##*:}]:-0} )); then EXPK[${r##*:}]=0; tools_rows
      elif [[ $r == k:* ]]; then g=${r#k:}; g=${g%%:*}; EXP[$g]=0; tools_rows; _tools_find "g:$g"; fi ;;
    CHAR)
      case $KCH in
        d|D|в|В|'*') [[ $r == v:* ]] && { k=${r#v:*:}; ver_default "${k%%:*}" "${k#*:}"; } ;;
        a|A|ф|Ф) if all_selected; then set_all 0; else set_all 1; fi ;;
        +|=) for g in "${!GROUP_NAMES[@]}"; do EXP[$g]=1; done; tools_rows ;;
        -|_) [[ $r == [kv]:* ]] && { g=${r#?:}; r="g:${g%%:*}"; }
             for g in "${!GROUP_NAMES[@]}"; do EXP[$g]=0; done; EXPK=(); tools_rows; _tools_find "$r" ;;
      esac ;;
  esac
  return 0
}
# Шаг «Инструменты»: в TUI — дерево с чекбоксами, иначе прежний экран с номерами групп. Код 1 — назад.
step_tools() {
  build_groups
  [[ -z ${SEL[docker]:-} ]] && set_all 1     # по умолчанию отмечено всё (Full package)
  if (( TUI )); then
    TUI_STEP=3; TUI_TITLE="$(_t "Набор инструментов" "Tool set")"; TUI_INFO=()
    tui_info_add "$(_t "Отметьте группы или отдельные инструменты. Базовая группа ставится всегда. У стека с > стрелкой -> раскрываются версии, d — версия по умолчанию." "Select groups or single tools. The base group is always installed. For a stack marked > the -> key opens its versions, d sets the default version.")" "$T_DM"
    TUI_FOOT="$(_t "Пробел — отметить · <- -> — раскрыть · d — по умолчанию · a — всё · +/- — все группы · Enter — далее · Esc — назад" "Space — toggle · <- -> — expand · d — default version · a — all · +/- — all groups · Enter — next · Esc — back")"
    tools_rows
    while :; do
      if ! tui_list _tools_row "$TUI_N" _tools_key 1; then TUI_FOOT=""; TUI_INFO=(); return 1; fi
      TUI_FOOT=""; TUI_INFO=()
      step_scope && break
    done
    env_args
    return 0
  fi
  while :; do choose_env || return 1; step_scope && break; done
  env_args
}

# ───────────────────────── шаги мастера ─────────────────────────
# Путь «по ссылке»: ссылка на репозиторий или организацию (owner/repo, ORG) -> площадка, сервер, имя раннера, папка.
# Выход: REPO (однозначная ссылка RP_URL — её получает скрипт раннера), REPO_MODE=1, SYS, RP_* (RP_KIND repo|org).
_chk_repo() { repo_parse "${FV[0]}" "${FV[1]}" "$( (( ${FV[2]:-0} )) && echo org)" && return 0; FORM_ERR=$RP_ERR; FORM_FOCUS=0; [[ $RP_ERR == *GitHub,* ]] && FORM_FOCUS=1; return 1; }
step_repo() { # код 1 — назад
  while :; do
    form_reset
    form_add text "$(_t "Ссылка на репозиторий или организацию" "Repository or organization link")" "${REPO_IN:-}" 1 \
      "https://github.com/owner/repo · https://github.com/ORG · https://gitlab.com/groups/GROUP · https://gitea.example.com/owner/repo · owner/repo · ORG"
    form_add choice "$(_t "Сервис" "Service")" "${REPO_HINT:-auto}" 0 "$(_t "auto — по ссылке; короткая форма owner/repo или ORG — GitHub. Для своего сервера с «безликим» адресом выберите явно." "auto — from the link; the short forms owner/repo and ORG mean GitHub. For a self-hosted server with a neutral host name choose explicitly.")" "auto/github/gitlab/gitea"
    form_add bool "$(_t "Организация" "Organization")" "${REPO_ORG:-0}" 0 "$(_t "Раннер организации (группы GitLab): его видят все её репозитории; нужен владелец организации. Без галочки ссылка на организацию (ORG, /orgs/ORG, /groups/ГРУППА) тоже распознаётся; для группы GitLab с подгруппами отметьте." "An organization (GitLab group) runner: all its repositories see it; the organization owner is needed. Unchecked, an organization link (ORG, /orgs/ORG, /groups/GROUP) is still recognized; for a GitLab group with subgroups, check it.")"
    FORM_CHECK=_chk_repo
    ui_form 1 "$(_t "Репозиторий или организация" "Repository or organization")" || return 1
    REPO_IN=${FV[0]}; REPO_HINT=${FV[1]}; REPO_ORG=${FV[2]:-0}; FV=()
    repo_parse "$REPO_IN" "$REPO_HINT" "$( (( REPO_ORG )) && echo org)" || continue
    REPO=$RP_URL
    REPO_MODE=1; R_NAME=$RP_NAME; R_URL=$RP_URL; R_FOLDER=$RP_NAME
    case $RP_PLAT in github) SYS=1 ;; gitlab) SYS=2 ;; gitea) SYS=3 ;; esac
    return 0
  done
}
# «Что получилось из ссылки» — после выбора способа установки (решение владельца): каталог уже с подпапкой режима
# (Docker — docker). Код 1 — «Изменить ссылку».
docker_sub() { [[ ${MODE:-native} == docker ]] && printf '/docker'; return 0; }
repo_confirm() {
  UI_INFO=("$(_t "Сервис" "Service"): $(case $RP_PLAT in github) echo GitHub ;; gitlab) echo GitLab ;; gitea) echo Gitea / Forgejo ;; esac)"
           "$(_t "Сервер" "Server"): $RP_SERVER" "$(_t "Регистрация" "Registration"): $(repo_target_desc)"
           "$(_t "Способ" "Mode"): $([[ $MODE == docker ]] && _t "Docker-контейнер (Linux)" "Docker container (Linux)" || _t "нативно (systemd)" "native (systemd)")"
           "$(_t "Имя раннера" "Runner name"): $RP_NAME" "$(_t "Каталог" "Directory"): ~/git-runner/$RP_NAME/$RP_PLAT$(docker_sub)")
  ui_menu "=2" "$(_t "Что получилось из ссылки" "What the link gives")" 1 "1|$(_t "Продолжить" "Continue")||" "2|$(_t "Изменить ссылку" "Change the link")||" || return 1
  [[ $MENU_KEY == 1 ]]
}
# «репозиторий o/r», «проект g/p», «организация ORG», «группа G» — для экранов и сводки
repo_target_desc() {
  case $RP_KIND:$RP_PLAT in
    org:gitlab) printf '%s %s' "$(_t "группа" "group")" "$RP_PATH" ;;
    org:*)      printf '%s %s' "$(_t "организация" "organization")" "$RP_PATH" ;;
    *:gitlab)   printf '%s %s' "$(_t "проект" "project")" "$RP_PATH" ;;
    *)          printf '%s %s' "$(_t "репозиторий" "repository")" "$RP_PATH" ;;
  esac
}

# Шаг 1: площадка и действие -> SYS, ACTION, PLAT, SCRIPT, DEFUSER. Код 1 — выход.
# Удаление найденного раннера: список из реестра и поиска маркеров (uninstall.sh list). ACTION=uninst, REM_SEL, REM_ARGS.
_scan_runners() { mapfile -t rs < <(runners_scan); }   # заполняет rs вызывающей функции
step_pick_runner() { # код 1 — назад; ACTION остаётся remove — «указать вручную»
  local rs=() r i=0 items=() plat user base args mode
  tui_busy "$(_t "Поиск установленных раннеров" "Looking for installed runners")" _scan_runners
  for r in "${rs[@]}"; do i=$((i+1)); IFS='|' read -r plat user base args mode <<<"$r"; items+=("$i|$plat · $mode · $user|$base|"); done
  (( ${#rs[@]} )) || UI_INFO=("$(_t "Установленные раннеры не найдены (ищутся в ~/runner и ~/git-runner всех пользователей и в реестре)." "No installed runners found (searched in ~/runner and ~/git-runner of all users and in the registry).")")
  ui_menu 1 "$(_t "Какой раннер удалить?" "Which runner to remove?")" "$( (( ${#rs[@]} )) && echo 1 || echo m)" "${items[@]}" \
    "m|$(_t "Указать вручную (площадка, пользователь, каталог)" "Enter manually (platform, user, directory)")||" || return 1
  [[ $MENU_KEY == m ]] && return 0
  REM_SEL=${rs[MENU_KEY-1]}; IFS='|' read -r plat user base args mode <<<"$REM_SEL"
  ACTION=uninst; REM_ARGS=("$base" --yes); unset RUNNER_TOKEN
  ui_confirm "$(_t "Удалить каталог?" "Delete the directory?")" "$(_t "Удалить вместе с раннером и его каталог" "Delete the runner directory too"): $base" y || REM_ARGS+=(--keep-dir)
  if [[ $plat == github ]]; then
    form_reset
    UI_INFO=("$(_t "Без токена раннер удаляется только на этой машине; регистрацию тогда удалите в Settings -> Actions -> Runners." "Without a token the runner is removed on this machine only; then delete the registration in Settings -> Actions -> Runners.")")
    form_add secret "$(_t "Remove-токен GitHub (можно пусто)" "GitHub remove token (may be empty)")" "" 0 "$(_t "Ввод скрыт." "Input is hidden.")"
    ui_form "=1" "$(_t "Токен удаления" "Removal token")" || return 1
    if [[ -n ${FV[0]} ]]; then export RUNNER_TOKEN=${FV[0]}; else REM_ARGS+=(--local); fi; FV=()
  fi
  return 0
}
# Удаление окружения раннера: найти, что поставил runner-setup (uninstall.sh items: раннеры, инструменты по шагам,
# служебные файлы, логи), отметить пункты (по умолчанию — всё), затем план (uninstall.sh all --only … --dry-run).
# Выход: ACTION=purge, PURGE_ARGS, PURGE_PLAN. Код 1 — назад.
PITEMS=(); PSEL=()
_purge_items() { mapfile -t PITEMS < <("$DIR/uninstall.sh" items 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | awk 'NF'); }
_purge_plan() { PURGE_PLAN=$("$DIR/uninstall.sh" all --dry-run "${PURGE_ARGS[@]}" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'); }
_purge_all_on() { local i; for i in "${!PITEMS[@]}"; do (( PSEL[i] )) || return 1; done; return 0; }
_purge_row() { # строка 0 — «всё», дальше пункты
  local k l d
  if (( $1 == 0 )); then R_MARK=$(_purge_all_on && echo '[x]' || echo '[ ]'); R_TEXT=$(_t "Всё найденное" "Everything found"); R_NOTE="${#PITEMS[@]}"; return 0; fi
  IFS=$'\t' read -r k l d <<<"${PITEMS[$1-1]}"
  if (( PSEL[$1-1] )); then R_MARK="    [x]"; else R_MARK="    [ ]"; fi
  R_TEXT=$l; R_NOTE=$d; return 0
}
_purge_key() {
  local i v
  case $KEY in
    ENTER) return 1 ;; ESC) return 2 ;;
    SPACE) if (( CUR == 0 )); then v=1; _purge_all_on && v=0; for i in "${!PITEMS[@]}"; do PSEL[i]=$v; done
           else PSEL[CUR-1]=$(( 1 - PSEL[CUR-1] )); fi ;;
    CHAR) case $KCH in a|A|ф|Ф) v=1; _purge_all_on && v=0; for i in "${!PITEMS[@]}"; do PSEL[i]=$v; done ;; esac ;;
  esac
  return 0
}
_purge_pick() { # отметить пункты: TUI — список с чекбоксами, иначе номера через пробел. Код 1 — назад.
  local i k l d n
  if (( TUI )); then
    TUI_STEP=1; TUI_TITLE="$(_t "Удаление окружения раннера" "Remove the runner environment")"; TUI_INFO=()
    tui_info_add "$(_t "Найдено, что поставил runner-setup. Отметьте, что удалить. Пакет или путь, нужный и неотмеченному шагу, останется." "What runner-setup installed. Mark what to remove. A package or path that an unmarked step also needs is kept.")" "$T_DM"
    TUI_FOOT="$(_t "Пробел — отметить · a — всё · Enter — далее · Esc — назад" "Space — toggle · a — all · Enter — next · Esc — back")"
    if ! tui_list _purge_row $(( ${#PITEMS[@]} + 1 )) _purge_key 0; then TUI_FOOT=""; TUI_INFO=(); return 1; fi
    TUI_FOOT=""; TUI_INFO=(); return 0
  fi
  _plain_head 1 "$(_t "Удаление окружения раннера" "Remove the runner environment")"
  for i in "${!PITEMS[@]}"; do IFS=$'\t' read -r k l d <<<"${PITEMS[i]}"; echo "  $((i + 1))) $l ${D}($d)${RS}"; done
  echo; hr
  while :; do
    ask "$(_t "Номера через пробел (Enter — всё, 0 — назад)" "Numbers separated by spaces (Enter — all, 0 — back)")" ""
    [[ $REPLY == 0 ]] && return 1
    if [[ -z $REPLY ]]; then for i in "${!PITEMS[@]}"; do PSEL[i]=1; done; return 0; fi
    for i in "${!PITEMS[@]}"; do PSEL[i]=0; done
    for n in $REPLY; do
      [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#PITEMS[@]} )) || { warn "$(_t "Неизвестный номер" "Unknown number"): $n"; continue 2; }
      PSEL[n-1]=1
    done
    return 0
  done
}
step_purge_all() {
  local i k
  ACTION=purge
  tui_busy "$(_t "Поиск того, что поставил runner-setup" "Looking for what runner-setup installed")" _purge_items
  if (( ! ${#PITEMS[@]} )); then
    UI_INFO=("$(_t "runner-setup ничего не записал на этой машине (или установка была до появления журналов)." "runner-setup has recorded nothing on this machine (or the install predates install logs).")")
    ui_menu 1 "$(_t "Удаление окружения раннера" "Remove the runner environment")" 0 "0|$(_t Назад Back)||" || true
    return 1
  fi
  PSEL=(); for i in "${!PITEMS[@]}"; do PSEL[i]=1; done
  while :; do
    _purge_pick || return 1
    PONLY=(); for i in "${!PITEMS[@]}"; do (( PSEL[i] )) && PONLY+=(--only "${PITEMS[i]%%$'\t'*}"); done
    (( ${#PONLY[@]} )) && break
    warn "$(_t "Ничего не отмечено" "Nothing is marked")"
  done
  _purge_all_on && PONLY=()   # всё отмечено — как прежнее «удалить всё»
  PURGE_ARGS=(--yes --local "${PONLY[@]}")
  ui_confirm "$(_t "Удалить и пакеты?" "Remove packages too?")" "$(_t "Удалять пакеты, которые поставил runner-setup (только те, которых не было до установки)?" "Remove packages installed by runner-setup (only those that were not there before)?")" y || PURGE_ARGS+=(--keep-packages)
  tui_busy "$(_t "Сбор списка того, что будет удалено" "Collecting what will be removed")" _purge_plan
  return 0
}

# Область установки инструментов: все пользователи или один -> SCOPE_ARGS. «Только для пользователя» — это
# пользователь, выбранный для раннера (RUSER, шаг «Пользователь»), а не тот, кто запустил меню; в «Подготовке
# окружения» без раннера — текущий пользователь. root своего ~/.local для раннера не даёт: там только «для всех».
SCOPE_ARGS=()
scope_user() { if [[ $ACTION == prepare ]]; then printf '%s' "${SUDO_USER:-}"; else printf '%s' "${RUSER:-}"; fi; }
# Привести SCOPE_ARGS к выбранному пользователю (после смены пользователя из сводки и т. п.)
scope_sync() {
  [[ ${SCOPE_ARGS[1]:-all} == user ]] || return 0
  local u; u=$(scope_user)
  if [[ -n $u && $u != root ]]; then SCOPE_ARGS=(--scope user --scope-user "$u"); else SCOPE_ARGS=(--scope all); fi
  env_args
}
step_scope() { # код 1 — назад
  local u; u=$(scope_user)
  [[ -n $u && $u != root ]] || { SCOPE_ARGS=(); return 0; }
  UI_INFO=("$(_t "Для одного пользователя инструменты ставятся в ~/.local и ~/.config/runner-setup (кэш инструментов — ~/.local/opt/hostedtoolcache)." "For one user, tools go to ~/.local and ~/.config/runner-setup (tool cache: ~/.local/opt/hostedtoolcache).")" "$(scope_machine_text)")
  [[ $ACTION == install ]] && UI_INFO+=("$(_t "Пользователь — тот, от которого будет работать раннер" "The user is the one the runner will run as"): $u$(id "$u" >/dev/null 2>&1 || _t " (будет создан до установки инструментов)" " (created before the tools are installed)").")
  ui_menu "=3" "$(_t "Для кого ставить инструменты?" "Install tools for whom?")" "$([[ ${SCOPE_ARGS[1]:-all} == user ]] && echo 2 || echo 1)" \
    "1|$(_t "Для всех пользователей" "For all users")|/usr/local, /opt|" \
    "2|$(_t "Только для пользователя" "Only for user") $u|~$u/.local|" || return 1
  if [[ $MENU_KEY == 2 ]]; then SCOPE_ARGS=(--scope user --scope-user "$u"); else SCOPE_ARGS=(--scope all); fi
  return 0
}
# Служебный пользователь раннера создаётся скриптом раннера уже после окружения; при области «только пользователь»
# его домашняя папка нужна раньше — создаём так же, как ensure_user в common.sh (useradd --system, /home/ИМЯ).
scope_user_missing() { [[ $ACTION == install && ${SCOPE_ARGS[1]:-all} == user && $USER_KIND != new ]] && ! id "$RUSER" >/dev/null 2>&1; }
scope_user_cmd() { SCOPE_UCMD=(useradd --system --create-home --home-dir "/home/$RUSER" --shell /bin/bash "$RUSER"); }
# Оценка места: prepare-env.sh --estimate по выбранным инструментам (+ раннер) -> SPACE_DESC, SPACE_BAD
space_estimate() {
  local extra=() out mb
  if [[ $ACTION == install && -n ${DIRDESC:-} ]]; then
    mb=$(( $(size_of "runner-$PLAT") + $(size_of runner-work) )); [[ $MODE == docker ]] && mb=$(( mb + $(size_of runner-docker) ))
    extra=(--estimate-extra "$DIRDESC:$mb")
  fi
  SPACE_BAD=0; out=$("$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${extra[@]}" --estimate 2>&1) || SPACE_BAD=1
  SPACE_DESC=$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out" | sed -n '2,$p' | sed 's/^ *//; s/  */ /g' | paste -sd ';' - | sed 's/;/; /g')
}

# Папка логов: открыть в файловом менеджере (если есть графика), иначе показать путь и последние файлы
step_logs() {
  local d=$RS_LOG_DIR files=() opened=0 f
  [[ -d $d ]] || mkdir -p "$d" 2>/dev/null || true
  if [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]] && command -v xdg-open >/dev/null 2>&1; then
    if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then sudo -u "$SUDO_USER" -- xdg-open "$d" >/dev/null 2>&1 & opened=1
    else xdg-open "$d" >/dev/null 2>&1 & opened=1; fi
  fi
  mapfile -t files < <(ls -1t -- "$d" 2>/dev/null | head -n 12)
  if (( TUI )); then
    local p=("$(_t "Папка логов:" "Log folder:") $d")
    (( opened )) && p+=("$(_t "Открыта в файловом менеджере." "Opened in the file manager.")")
    for f in "${files[@]}"; do p+=("  $f"); done
    tui_msg "$(_t "Логи установки" "Install logs")" "${p[@]}"
  else
    echo; echo "$(_t "Папка логов:" "Log folder:") $d"
    for f in "${files[@]}"; do echo "  $f"; done
    (( opened )) && echo "$(_t "Открыта в файловом менеджере." "Opened in the file manager.")"
  fi
  return 0
}
step_platform() {
  while :; do
    UI_INFO=()
    if is_wsl; then
      UI_INFO+=("$(_t "WSL обнаружен" "WSL detected") (${WSL_DISTRO_NAME:-?}). systemd: $(has_systemd && echo "$(_t включён enabled)" || echo "$(_t "выключен — для нативного режима будет предложено включить" "disabled — you will be offered to enable it for native mode")")")
    fi
    REPO_MODE=0
    # Главное меню (решение владельца): пункты GitHub/GitLab/Gitea «вручную» убраны — площадку, сервер и токен
    # (в т.ч. токен self-hosted раннера, введённый вручную) задаёт путь «r». Номера на экране -> внутренние SYS:
    # 1 -> 4 (окружение), 2 -> 5 (удаление раннеров), 3 -> 6 (удаление окружения), 4 -> 7 (логи).
    ui_menu 1 "$(_t "Что делаем?" "What are we doing?")" r \
      "r|$(_t "Начать подготовку раннера" "Start runner setup")|$(_t "GitHub, GitLab, Gitea: ссылка на репозиторий или организацию" "GitHub, GitLab, Gitea: repository or organization link")|" \
      "1|$(_t "Подготовка окружения для раннера" "Prepare the environment for a runner")|$(_t "инструменты без регистрации раннера" "tools without registering a runner")|" \
      "2|$(_t "Удаление раннеров" "Remove runners")||" \
      "3|$(_t "Удаление окружения раннера" "Remove the runner environment")|$(_t "найти установленное и выбрать, что удалить" "find what is installed and pick what to remove")|" \
      "4|$(_t "Открыть папку логов" "Open the log folder")|${RS_LOG_DIR}|" "0|$(_t Выход Exit)||" || return 1
    case $MENU_KEY in 1) SYS=4 ;; 2) SYS=5 ;; 3) SYS=6 ;; 4) SYS=7 ;; *) SYS=$MENU_KEY ;; esac
    [[ $SYS == 0 ]] && return 1
    if [[ $SYS == 7 ]]; then step_logs; continue; fi
    ACTION=install
    if [[ $SYS == r ]]; then step_repo || continue; fi
    if [[ $SYS == 6 ]]; then step_purge_all || continue; return 0; fi
    if [[ $SYS == 5 ]]; then
      ACTION=remove
      step_pick_runner || continue
      [[ $ACTION == uninst ]] && return 0
      ui_menu "=1" "$(_t "Какой раннер удалить?" "Which runner to remove?")" "" "1|GitHub||" "2|GitLab||" "3|Gitea||" || continue
      SYS=$MENU_KEY
    fi
    [[ $SYS == 4 ]] && ACTION=prepare
    case $SYS in 1) PLAT=github; SCRIPT=github-runner.sh; DEFUSER=runner ;; 2) PLAT=gitlab; SCRIPT=gitlab-runner.sh; DEFUSER=gitlab-runner ;; 3) PLAT=gitea; SCRIPT=gitea-runner.sh; DEFUSER=act_runner ;; esac
    return 0
  done
}

# Выбор пользователя: служебный (по умолчанию) / текущий / существующий / новый с нужными правами / root.
# Заполняет RUSER, USER_KIND (service|current|existing|new|root), NEW_GROUPS, NEW_SUDO, DOCKER_GROUP;
# пароль — в RUNNER_USER_PASSWORD (скрытый ввод).
list_users() { getent passwd | awk -F: '$3>=1000 && $3<60000 && $7!~/(nologin|false)$/ {print $1}'; }
# Пароль существующего пользователя (необязателен): проверяется сразу, три попытки
PW_TRIES=0
_chk_user_pw() {
  local p=${FV[0]}
  [[ -z $p ]] && return 0
  USER_PASSWORD=$p
  if tui_busy "$(_t "Проверка пароля" "Checking the password")" check_password "$RUSER"; then USER_PASSWORD=""; return 0; fi
  USER_PASSWORD=""; PW_TRIES=$(( PW_TRIES + 1 )); FV[0]=""
  (( PW_TRIES >= 3 )) && die "$(_t "Не удалось войти от имени $RUSER" "Could not log in as $RUSER")"
  FORM_ERR="$(_t "Неверный пароль (попытка $PW_TRIES из 3)" "Wrong password (attempt $PW_TRIES of 3)")"; FORM_FOCUS=0
  return 1
}
ask_user_password() { # $1 пользователь; код 1 — назад
  unset RUNNER_USER_PASSWORD; PW_TRIES=0
  form_reset
  form_add secret "$(_t "Пароль пользователя" "Password of user") $1" "" 0 \
    "$(_t "Необязательно. Пусто — вход проверяется только через sudo -u. Пароль проверяется сразу, три попытки." "Optional. Empty — login is checked via sudo -u only. The password is verified right away, three attempts.")"
  FORM_CHECK=_chk_user_pw
  ui_form "=2" "$(_t "Пароль пользователя" "User password") $1" || return 1
  if [[ -n ${FV[0]} ]]; then export RUNNER_USER_PASSWORD=${FV[0]}; (( TUI )) || log "$(_t "Вход пользователя $1 проверен" "Login of user $1 verified")"; fi
  FV=(); return 0
}
_new_show() { [[ $1 != 2 || -n ${FV[1]} ]]; }   # «повторите пароль» — только если пароль введён
_chk_new_user() {
  local u=${FV[0]}
  if ! [[ $u =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then FORM_ERR="$(_t "Допустимо: строчные латинские буквы, цифры, _ и - (до 32 символов)" "Allowed: lowercase Latin letters, digits, _ and - (up to 32 characters)")"; FORM_FOCUS=0; return 1; fi
  if id "$u" >/dev/null 2>&1; then FORM_ERR="$(_t "Пользователь $u уже существует — выберите «существующего» или другое имя" "User $u already exists — choose an existing user or another name")"; FORM_FOCUS=0; return 1; fi
  if [[ ${FV[1]} != "${FV[2]}" ]]; then FORM_ERR="$(_t "Пароли не совпали" "Passwords do not match")"; FV[2]=""; FORM_FOCUS=2; return 1; fi
  return 0
}
step_new_user() { # код 1 — назад
  form_reset
  form_add text "$(_t "Имя нового пользователя" "New user name")" "${NEW_NAME:-$DEFUSER}" 1 "$(_t "Строчные латинские буквы, цифры, _ и - (до 32 символов)." "Lowercase Latin letters, digits, _ and - (up to 32 characters).")"
  form_add secret "$(_t "Пароль" "Password")" "" 0 "$(_t "Необязательно. Пусто — без пароля, вход только через sudo -u." "Optional. Empty — no password, login via sudo -u only.")"
  form_add secret "$(_t "Повторите пароль" "Repeat password")" "" 0 ""
  form_add bool "$(_t "Группа docker" "docker group")" 0 0 "$(_t "Запуск контейнеров без sudo. Доступ к docker-сокету равен root на хосте." "Run containers without sudo. Docker socket access equals root on the host.")"
  form_add bool "$(_t "Администратор (sudo с паролем)" "Administrator (sudo with password)")" 0 0 "$(_t "Группа sudo/wheel." "The sudo/wheel group.")"
  form_add bool "$(_t "sudo без пароля (NOPASSWD)" "Passwordless sudo (NOPASSWD)")" 0 0 "$(_t "Нужно, если задачи ставят пакеты." "Needed if jobs install packages.")"
  FORM_SHOW=_new_show FORM_CHECK=_chk_new_user
  ui_form "=2" "$(_t "Новый пользователь и его права" "New user and its rights")" || return 1
  RUSER=${FV[0]}; NEW_NAME=$RUSER
  unset RUNNER_USER_PASSWORD; [[ -n ${FV[1]} ]] && export RUNNER_USER_PASSWORD=${FV[1]}
  NEW_GROUPS=""; (( FV[3] )) && NEW_GROUPS="docker"
  NEW_SUDO=none; (( FV[4] )) && NEW_SUDO=password; (( FV[5] )) && NEW_SUDO=nopasswd
  FV=(); return 0
}
# Существующий пользователь: в TUI — список, в обычном режиме — номер или имя
pick_existing_user() { # код 1 — назад
  local users=() i items=() line
  mapfile -t users < <(list_users)
  if (( TUI )); then
    for i in "${!users[@]}"; do items+=("$((i + 1))|${users[i]}||"); done
    items+=("m|$(_t "Ввести имя вручную" "Enter a name manually")$SYM_ELL||")
    ui_menu 2 "$(_t "Существующие пользователи" "Existing users")" 1 "${items[@]}" || return 1
    if [[ $MENU_KEY == m ]]; then
      form_reset; form_add text "$(_t Пользователь User)" "${RUSER:-$DEFUSER}" 1 ""
      FORM_CHECK=_chk_exists
      ui_form 2 "$(_t "Имя существующего пользователя" "Existing user name")" || return 1
      RUSER=${FV[0]}
    else RUSER=${users[MENU_KEY - 1]}; fi
    return 0
  fi
  if ((${#users[@]})); then
    echo; echo "${B}$(_t "Существующие пользователи" "Existing users")${RS}:"; for i in "${!users[@]}"; do printf '  %2d) %s\n' $((i+1)) "${users[i]}"; done
    hint "$(_t "Номер из списка или имя пользователя." "A number from the list or a user name.")"
  fi
  while :; do
    ask "$(_t Пользователь User)" "${users[0]:-$DEFUSER}"; line=$REPLY
    [[ $line =~ ^[0-9]+$ && $line -ge 1 && $line -le ${#users[@]} ]] && line=${users[line-1]}
    if id "$line" >/dev/null 2>&1; then RUSER=$line; break; else warn "$(_t "Пользователь $line не найден" "User $line not found")"; fi
  done
  return 0
}
_chk_exists() { id "${FV[0]}" >/dev/null 2>&1 && return 0; FORM_ERR="$(_t "Пользователь ${FV[0]} не найден" "User ${FV[0]} not found")"; FORM_FOCUS=0; return 1; }

# Доступ раннера GitHub к Docker (группа docker) для служебного пользователя в нативном режиме: по умолчанию нет
ask_docker_group() {
  DOCKER_GROUP=0
  [[ $ACTION == install && $PLAT == github && ${MODE:-native} == native ]] || return 0
  ui_confirm "$(_t "Доступ к Docker" "Docker access")" "$(_t "Добавить $RUSER в группу docker? Нужно для заданий с container:/services: и docker-actions, но доступ к docker-сокету равен root на хосте." "Add $RUSER to the docker group? Needed for jobs with container:/services: and docker actions, but docker socket access equals root on the host.")" n && DOCKER_GROUP=1
  return 0
}
# Предупредить, если у выбранного пользователя есть sudo или группа docker (это равно root)
warn_user_groups() {
  local g bad=()
  [[ $ACTION == install ]] || return 0
  for g in $(id -nG "$1" 2>/dev/null); do case $g in sudo|wheel|admin|docker) bad+=("$g") ;; esac; done
  ((${#bad[@]})) || return 0
  ui_confirm "$(_t "Права пользователя" "User rights")" "$(_t "Пользователь $1 в группах ${bad[*]}: задания смогут получить права root. Лучше служебный пользователь без sudo и docker. Продолжить с $1?" "User $1 is in groups ${bad[*]}: jobs can gain root rights. A service user without sudo and docker is better. Continue with $1?")" n
}
step_user() { # код 1 — назад
  local cur=${SUDO_USER:-root} svc=$DEFUSER items
  while :; do
    unset RUNNER_USER_PASSWORD; USER_KIND=service; NEW_GROUPS=""; NEW_SUDO=none; DOCKER_GROUP=0
    UI_INFO=("$(_t "Доступ к docker-сокету и sudo по сути равны root: раннеру лучше отдельный пользователь без них." "Docker socket access and sudo effectively equal root: a dedicated user without them is better for the runner.")")
    items=("1|$(_t "Служебный пользователь" "Service user"): $svc|$(_t "без sudo и без группы docker; создаётся, если его нет" "no sudo and no docker group; created if missing")|")
    [[ $cur != root ]] && items+=("2|$(_t "Текущий пользователь" "Current user"): $cur|$(_t "не рекомендуется: задания видят его файлы и ключи" "not recommended: jobs see the user's files and keys")|")
    items+=("3|$(_t "Выбрать существующего" "Choose an existing user")||"
      "4|$(_t "Создать нового с нужными правами" "Create a new user with the required rights")||$([[ $ACTION == install ]] || echo off)"
      "5|$(_t "Суперпользователь" "Superuser"): root|$(_t "полный доступ к хосту — не рекомендуется" "full access to the host: not recommended")|")
    ui_menu "=2" "$(_t "Пользователь, от которого будет работать раннер" "User the runner will run as")" 1 "${items[@]}" || return 1
    case $MENU_KEY in
      1) RUSER=$svc; USER_KIND=service
         if id "$svc" >/dev/null 2>&1; then warn_user_groups "$svc" || continue; fi
         ask_docker_group; return 0 ;;
      2) RUSER=$cur; USER_KIND=current
         warn_user_groups "$cur" || continue
         [[ $ACTION == install ]] && { ask_user_password "$RUSER" || continue; }
         return 0 ;;
      3) pick_existing_user || continue
         USER_KIND=existing
         if [[ $RUSER == root ]]; then USER_KIND=root; else warn_user_groups "$RUSER" || continue; fi
         [[ $ACTION == install && $USER_KIND == existing ]] && { ask_user_password "$RUSER" || continue; }
         return 0 ;;
      4) USER_KIND=new; step_new_user || continue; return 0 ;;
      5) RUSER=root; USER_KIND=root
         if [[ $ACTION == install ]]; then
           ui_confirm "$(_t "Раннер от root?" "Runner as root?")" "$(_t "Раннер от root выполняет чужой код с полными правами на хосте — лучше служебный пользователь. Продолжить от root?" "A runner as root executes untrusted code with full rights on the host: a service user is better. Continue as root?")" n || continue
         fi
         return 0 ;;
    esac
  done
}

# Шаг 2: способ установки, пользователь (с проверкой входа и паролем) и каталог -> COMMON_ARGS. Код 1 — назад.
step_place() {
  local s=0 home
  [[ $ACTION == install ]] || { s=1; (( TUI )) || header 2 "$(_t "Пользователь и каталог" "User and directory")"; }
  while :; do
    case $s in
      0) ui_menu 2 "$(_t "Способ установки" "Install mode")" "$([[ ${MODE:-native} == docker ]] && echo 2 || echo 1)" \
           "1|$(_t "Нативно (systemd-сервис)" "Native (systemd service)")||" \
           "2|$(_t "В Docker-контейнере" "In a Docker container")||" || return 1
         if [[ $MENU_KEY == 2 ]]; then MODE=docker; else MODE=native; fi
         if (( REPO_MODE )) && ! repo_confirm; then step_repo || return 1; continue; fi   # «Изменить ссылку» — снова форма ссылки
         s=1 ;;
      1) if step_user; then s=2; elif [[ $ACTION == install ]]; then s=0; else return 1; fi ;;
      2) home=$(getent passwd "$RUSER" | cut -d: -f6 || true); home=${home:-/home/$RUSER}; [[ $RUSER == root && -z $(getent passwd root) ]] && home=/root
         # по ссылке каталог по умолчанию — от ссылки, отдельного экрана нет (он уже показан в «Что получилось из ссылки»);
         # выбрать другой — «2 — пользователь и каталог» в сводке (тогда DIR_KIND уже задан и экран показывается)
         if (( REPO_MODE )) && [[ $ACTION == install && -z ${DIR_KIND:-} ]]; then
           DIR_KIND=2; R_FOLDER=$RP_NAME; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)"
           COMMON_ARGS=(--mode "$MODE" --user "$RUSER" --folder "$DIR_VAL"); (( ${DOCKER_GROUP:-0} )) && COMMON_ARGS+=(--docker-group); return 0
         fi
         UI_INFO=("$(_t "В Docker-режиме файлы лежат в подпапке docker (она показана в путях)." "In Docker mode the files are in the docker subfolder (shown in the paths).")")
         ui_menu "=2" "$(_t "Каталог раннера" "Runner directory")" "$( (( REPO_MODE )) && echo r || echo 1)" \
           "r|$home/git-runner/$RP_NAME/$PLAT$(docker_sub)|$(_t "по ссылке" "from the link")|$( (( REPO_MODE )) || echo off)" \
           "1|$home/runner$(docker_sub)|$( (( REPO_MODE )) || _t "по умолчанию" "default")|" \
           "2|$home/git-runner/<$(_t имя name)>/$PLAT$(docker_sub)||" \
           "3|$(_t "Свой путь" "Custom path")||" || { s=1; continue; }
         DIR_KIND=$MENU_KEY; DIRDESC="$home/runner$(docker_sub)"; DIR_VAL=""
         case $DIR_KIND in
           r) DIR_KIND=2; R_FOLDER=$RP_NAME; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)" ;;
           2) form_reset
              form_add name "$(_t "Имя раннера (папка)" "Runner name (folder)")" "${R_FOLDER:-}" 1 "$(_t "Только строчная латиница, цифры и тире: остальные символы не вводятся, заглавные становятся строчными." "Lowercase Latin letters, digits and dashes only: other characters are not typed, capitals become lowercase.")"
              ui_form "=2" "$(_t "Имя раннера" "Runner name")" || continue
              R_FOLDER=${FV[0]}; DIR_VAL=$R_FOLDER; DIRDESC="$home/git-runner/$R_FOLDER/$PLAT$(docker_sub)" ;;
           3) form_reset; form_add text "$(_t "Полный путь" "Full path")" "${R_DIR:-}" 1 ""
              ui_form "=2" "$(_t "Каталог раннера" "Runner directory")" || continue
              R_DIR=${FV[0]}; DIR_VAL=$R_DIR; DIRDESC=$R_DIR ;;
         esac
         COMMON_ARGS=(); [[ $ACTION == install ]] && COMMON_ARGS+=(--mode "$MODE")
         COMMON_ARGS+=(--user "$RUSER"); [[ $ACTION == install ]] && (( ${DOCKER_GROUP:-0} )) && COMMON_ARGS+=(--docker-group)
         case $DIR_KIND in 2) COMMON_ARGS+=(--folder "$DIR_VAL") ;; 3) COMMON_ARGS+=(--dir "$DIR_VAL") ;; esac
         return 0 ;;
    esac
  done
}

# Шаг 4: регистрация (токен вводится здесь, скрыто) -> REG_ARGS. Код 1 — назад.
_reg_show() { # GitLab: образ — только для executor docker; docker.sock — только в Docker-режиме
  case $SYS:$1 in
    2:4) [[ ${FV[3]} == docker ]] ;;
    2:5) [[ ${FV[3]} == docker && $MODE == docker ]] ;;
    *) return 0 ;;
  esac
}
# Одноразовый раннер: кратко о плюсах и минусах (то же — в README)
eph_hint() { _t "Одно задание на регистрацию, затем раннер регистрируется заново: каждое задание в чистой среде (в Docker — новый контейнер), но без кэша между заданиями (зависимости, Docker-слои, _work) — сборки дольше. Нужен systemd." \
  "One job per registration, then the runner registers again: every job starts clean (a new container in Docker mode), but nothing is cached between jobs (dependencies, Docker layers, _work), so builds take longer. Needs systemd."; }
# Путь «по ссылке»: личный токен (PAT) / вход gh / токен self-hosted раннера — проверяются сразу
_repo_reg_show() {
  case $SYS:$1 in
    2:3) [[ ${FV[2]} == docker ]] ;;
    2:4) [[ ${FV[2]} == docker && $MODE == docker ]] ;;
    1:4|3:4) [[ $MODE == docker ]] ;;
    1:5) [[ $RP_KIND == org ]] ;;   # группа раннеров — только у раннера организации GitHub
    *) return 0 ;;
  esac
}
# Проверка доступа идёт по сети (gh, API площадки) — пока она идёт, в углу крутится значок (tui_busy)
_chk_repo_reg() { tui_busy "$(if [[ $RP_KIND == org ]]; then _t "Проверка доступа к организации" "Checking organization access"; else _t "Проверка доступа к репозиторию" "Checking repository access"; fi)" _check_repo_access; }
_check_repo_access() {
  local kind eph=0
  [[ $SYS != 2 ]] && eph=${FV[3]:-0}
  RUNNER_API_TOKEN=${FV[0]} RUNNER_TOKEN=${FV[1]}
  kind=$(forge_auth_kind "$RP_PLAT" "$RP_SERVER")
  if [[ -z $kind ]]; then
    FORM_ERR=$(case $SYS in 1) _t "Нужен $(tok_pat), вход в gh (gh auth login) или $(tok_runner)" "A $(tok_pat), a gh login (gh auth login) or a $(tok_runner) is needed" ;;
                            *) _t "Нужен $(tok_pat) или $(tok_runner)" "A $(tok_pat) or a $(tok_runner) is needed" ;; esac)
    FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1
  fi
  if [[ $SYS == 1 && $eph == 1 && $kind == reg ]]; then
    FORM_ERR=$(_t "Одноразовому раннеру GitHub нужен личный токен (PAT) или вход gh: токен self-hosted раннера живёт час, а регистрироваться нужно перед каждым заданием" "An ephemeral GitHub runner needs a personal access token (PAT) or a gh login: a self-hosted runner token lives one hour, but the runner registers before every job")
    FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1
  fi
  if [[ $kind != reg ]] && ! forge_check "$RP_PLAT" "$RP_SERVER" "$RP_PATH"; then FORM_ERR=$RP_ERR; FORM_FOCUS=0; unset RUNNER_API_TOKEN RUNNER_TOKEN; return 1; fi
  unset RUNNER_API_TOKEN RUNNER_TOKEN
  return 0
}
step_register_repo() {
  local tok_hint sock_hint ghn pat_gh pat_gl pat_gt
  sock_hint="$(_t "Нужно для docker-задач в workflow." "Needed for docker jobs in workflows.")"
  tok_hint="$(_t "Ввод скрыт; в скрипт токен уходит через окружение, в запросы — через stdin curl, не аргументом." "Input is hidden; the token goes to the script via the environment and to requests via curl stdin, never as an argument.")"
  # Права личного токена (PAT): для репозитория — администратор репозитория, для организации — её владелец (см. forge.sh _org_need)
  if [[ $RP_KIND == org ]]; then
    pat_gh=$(_t "Classic: admin:org; fine-grained: эта организация, Self-hosted runners — Read and write. Вы — владелец организации. Пусто — через gh (gh auth refresh -s admin:org) или токен self-hosted раннера ниже." "Classic: admin:org; fine-grained: this organization, Self-hosted runners — Read and write. You own the organization. Empty — via gh (gh auth refresh -s admin:org) or the self-hosted runner token below.")
    pat_gl=$(_t "Scope create_runner, роль Owner в группе. Пусто — токен self-hosted раннера ниже." "create_runner scope, Owner role in the group. Empty — the self-hosted runner token below.")
    pat_gt=$(_t "Права write:organization, вы — владелец или администратор организации. Пусто — токен self-hosted раннера ниже." "write:organization scope, you own or administer the organization. Empty — the self-hosted runner token below.")
  else
    pat_gh=$(_t "По нему меню само проверит права и получит токен self-hosted раннера. Fine-grained: этот репозиторий, Administration — Read and write (classic: repo). Пусто — через gh или токен self-hosted раннера ниже." "Fine-grained: this repository, Administration — Read and write (classic: repo). The menu uses it to check access and fetch the self-hosted runner token itself. Empty — via gh or the self-hosted runner token below.")
    pat_gl=$(_t "Scope create_runner, роль Maintainer в проекте. Пусто — токен self-hosted раннера ниже." "create_runner scope, Maintainer role in the project. Empty — the self-hosted runner token below.")
    pat_gt=$(_t "Права write:repository, вы — администратор репозитория. Пусто — токен self-hosted раннера ниже." "write:repository scope, you administer the repository. Empty — the self-hosted runner token below.")
  fi
  form_reset
  case $SYS in
    1) ghn=""; tui_busy "$(_t "Проверка входа в gh" "Checking the gh login")" gh_logged_in "$RP_SERVER" && ghn=" $(_t "Сейчас вход в gh выполнен — можно оставить пустым." "gh is logged in now — you can leave it empty.")"
       UI_INFO=("$(_t "Токен можно получить двумя способами — заполните один: автоматически (личный токен (PAT) или вход gh; меню само получит токен self-hosted раннера) или вручную (токен self-hosted раннера из веб-интерфейса)." "The token can be obtained in two ways — fill in one: automatically (a personal access token (PAT) or a gh login; the menu fetches the self-hosted runner token itself) or manually (the self-hosted runner token from the web interface).")$ghn")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gh $tok_hint"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 0 "$(_t "Только если нет личного токена (PAT) и входа gh: Settings -> Actions -> Runners -> New self-hosted runner (в репозитории или организации; живёт около часа)." "Only without a personal access token (PAT) and gh login: Settings -> Actions -> Runners -> New self-hosted runner (repository or organization; lives about an hour).")"
       form_add text "$(_t "Метки через запятую" "Labels, comma-separated")" "${R_LABELS:-}" 0 "$(_t "Необязательно. self-hosted, ОС, архитектура и docker добавятся сами." "Optional. self-hosted, OS, architecture and docker are added automatically.")"
       form_add bool "$(_t "Одноразовый (ephemeral)" "Ephemeral (one-off)")" "${R_EPH:-0}" 0 "$(eph_hint)"
       form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$sock_hint"
       form_add text "$(_t "Группа раннеров" "Runner group")" "${R_GROUP:-}" 0 "$(_t "Необязательно, только для организации: группа из Settings -> Actions -> Runner groups (пусто — Default). Группа Default по умолчанию не пускает публичные репозитории." "Optional, organization only: a group from Settings -> Actions -> Runner groups (empty — Default). The Default group does not allow public repositories by default.")" ;;
    2) UI_INFO=("$(_t "Два способа — заполните один: автоматически (личный токен (PAT): раннер проекта создаётся через API, его токен self-hosted раннера (glrt-...) и теги меню получит само) или вручную (токен self-hosted раннера glrt-... из веб-интерфейса, теги задаются там же)." "Two ways — fill in one: automatic (a personal access token (PAT): the project runner is created via the API, the menu gets its self-hosted runner token (glrt-...) and tags itself) or manual (the self-hosted runner token glrt-... from the web interface, tags are set there).")")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gl $tok_hint"
       form_add secret "$(tok_field manual) (glrt-...)" "${RUNNER_TOKEN:-}" 0 "$(_t "Только без личного токена (PAT): Settings -> CI/CD -> Runners -> New project runner (у группы: Build -> Runners -> New group runner)." "Only without a personal access token (PAT): Settings -> CI/CD -> Runners -> New project runner (for a group: Build -> Runners -> New group runner).")"
       form_add choice "Executor" "${R_EXEC:-shell}" 0 "$(_t "shell — задания на хосте; docker — каждое задание в новом контейнере (одноразового режима у GitLab нет, чистоту даёт docker)." "shell — jobs on the host; docker — each job in a new container (GitLab has no ephemeral mode; docker gives a clean environment).")" "shell/docker"
       form_add text "$(_t "Docker-образ по умолчанию" "Default Docker image")" "${R_IMAGE:-alpine:latest}" 0 ""
       form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$(_t "Без него executor docker в контейнере не работает." "The docker executor in a container needs it.")" ;;
    3) UI_INFO=("$(_t "Токен можно получить двумя способами — заполните один: автоматически (личный токен (PAT) или вход gh; меню само получит токен self-hosted раннера) или вручную (токен self-hosted раннера из веб-интерфейса)." "The token can be obtained in two ways — fill in one: automatically (a personal access token (PAT) or a gh login; the menu fetches the self-hosted runner token itself) or manually (the self-hosted runner token from the web interface).")")
       form_add secret "$(tok_field auto)" "${RUNNER_API_TOKEN:-}" 0 "$pat_gt $tok_hint"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 0 "$(_t "Только без личного токена (PAT): Settings -> Actions -> Runners -> Create new runner (в репозитории или организации)." "Only without a personal access token (PAT): Settings -> Actions -> Runners -> Create new runner (repository or organization).")"
       form_add text "$(_t Метки Labels)" "${R_LABELS:-}" 0 "$(_t "Необязательно; обязательные метки добавятся сами, напр." "Optional; required labels are added automatically, e.g.") ubuntu-latest:docker://node:20-bookworm"
       form_add bool "$(_t "Одноразовый (ephemeral)" "Ephemeral (one-off)")" "${R_EPH:-0}" 0 "$(eph_hint)"
       form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$sock_hint" ;;
  esac
  FORM_SHOW=_repo_reg_show FORM_CHECK=_chk_repo_reg
  ui_form 4 "$(if [[ $RP_KIND == org ]]; then _t "Доступ к организации" "Organization access"; else _t "Доступ к репозиторию" "Repository access"; fi) · $RP_PATH" || return 1
  unset RUNNER_API_TOKEN RUNNER_TOKEN
  [[ -n ${FV[0]} ]] && export RUNNER_API_TOKEN=${FV[0]}
  [[ -n ${FV[1]} ]] && export RUNNER_TOKEN=${FV[1]}
  R_URL=$RP_URL; R_NAME=$RP_NAME; R_LABELS=""; R_EPH=0; R_SOCK=0; R_GROUP=
  REG_ARGS=(--repo "$REPO" --name "$R_NAME")
  case $SYS in
    1|3) R_LABELS=${FV[2]}; R_EPH=${FV[3]}; R_SOCK=${FV[4]:-0}
         [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
         R_GROUP=''; [[ $SYS == 1 && $RP_KIND == org ]] && R_GROUP=${FV[5]:-}
         [[ -n $R_GROUP ]] && REG_ARGS+=(--group "$R_GROUP")
         (( R_EPH )) && REG_ARGS+=(--ephemeral) ;;
    2)   R_EXEC=${FV[2]}; R_IMAGE=${FV[3]}; R_SOCK=${FV[4]}
         REG_ARGS+=(--executor "$R_EXEC"); [[ $R_EXEC == docker ]] && REG_ARGS+=(--image "$R_IMAGE") ;;
  esac
  [[ $MODE == docker ]] && (( R_SOCK )) && { [[ $SYS != 2 || $R_EXEC == docker ]]; } && REG_ARGS+=(--docker-socket)
  FV=(); return 0
}
step_register() {
  (( REPO_MODE )) && { step_register_repo; return; }
  local tok_hint sock_hint
  sock_hint="$(_t "Нужно для docker-задач в workflow." "Needed for docker jobs in workflows.")"
  form_reset
  case $SYS in
    1) UI_INFO=("$(_t Токен Token): Settings -> Actions -> Runners -> New self-hosted runner ($(_t "действует около часа" "valid for about an hour")).")
       form_add text "$(_t "URL репозитория или организации" "Repository or organization URL")" "${R_URL:-}" 1 "https://github.com/OWNER[/REPO]"
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 1 "$(_t "Ввод скрыт; токен передаётся скрипту через окружение, не аргументом." "Input is hidden; the token is passed via the environment, not as an argument.")"
       form_add text "$(_t "Имя раннера" "Runner name")" "${R_NAME:-$(hostname)}" 0 ""
       form_add text "$(_t "Метки через запятую" "Labels, comma-separated")" "${R_LABELS:-}" 0 "$(_t "Необязательно. self-hosted, ОС, архитектура и docker добавятся сами." "Optional. self-hosted, OS, architecture and docker are added automatically.")"
       form_add bool "$(_t "Одноразовый (ephemeral)" "Ephemeral (one-off)")" "${R_EPH:-0}" 0 "$(eph_hint) $(_t "Для перерегистрации нужен вход gh или путь «по ссылке» с личным токеном (PAT)." "Re-registration needs a gh login or the by-link path with a personal access token (PAT).")"
       [[ $MODE == docker ]] && form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$sock_hint" ;;
    2) UI_INFO=("$(_t Токен Token): Settings -> CI/CD -> Runners -> New project runner (glrt-...).")
       form_add text "URL GitLab" "${R_URL:-https://gitlab.com}" 0 ""
       form_add secret "$(tok_field manual) (glrt-...)" "${RUNNER_TOKEN:-}" 1 "$(_t "Ввод скрыт; токен передаётся скрипту через окружение, не аргументом." "Input is hidden; the token is passed via the environment, not as an argument.")"
       form_add text "$(_t "Имя раннера" "Runner name")" "${R_NAME:-$(hostname)}" 0 ""
       form_add choice "Executor" "${R_EXEC:-shell}" 0 "$(_t "shell — задания на хосте; docker — в контейнерах." "shell — jobs on the host; docker — in containers.")" "shell/docker"
       form_add text "$(_t "Docker-образ по умолчанию" "Default Docker image")" "${R_IMAGE:-alpine:latest}" 0 ""
       form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$(_t "Без него executor docker в контейнере не работает." "The docker executor in a container needs it.")" ;;
    3) UI_INFO=("$(_t Токен Token): Settings -> Actions -> Runners -> Create new runner.")
       form_add text "URL Gitea/Forgejo" "${R_URL:-}" 1 ""
       form_add secret "$(tok_field manual)" "${RUNNER_TOKEN:-}" 1 "$(_t "Ввод скрыт; токен передаётся скрипту через окружение." "Input is hidden; the token is passed via the environment.")"
       form_add text "$(_t "Имя раннера" "Runner name")" "${R_NAME:-$(hostname)}" 0 ""
       form_add text "$(_t Метки Labels)" "${R_LABELS:-}" 0 "$(_t "Необязательно; обязательные метки добавятся сами, напр." "Optional; required labels are added automatically, e.g.") ubuntu-latest:docker://node:20-bookworm"
       form_add bool "$(_t "Одноразовый (ephemeral)" "Ephemeral (one-off)")" "${R_EPH:-0}" 0 "$(eph_hint)"
       [[ $MODE == docker ]] && form_add bool "$(_t "Пробросить docker.sock" "Pass docker.sock")" "${R_SOCK:-0}" 0 "$sock_hint" ;;
  esac
  FORM_SHOW=_reg_show
  ui_form 4 "$(_t "Регистрация раннера и токен" "Runner registration and token")" || return 1
  REG_ARGS=(); R_LABELS=""; R_EPH=0; R_SOCK=0; R_GROUP=; unset RUNNER_API_TOKEN
  R_URL=${FV[0]}; export RUNNER_TOKEN=${FV[1]}; R_NAME=${FV[2]}
  REG_ARGS+=(--url "$R_URL" --name "$R_NAME")
  case $SYS in
    1) R_LABELS=${FV[3]}; R_EPH=${FV[4]}; R_SOCK=${FV[5]:-0}
       [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
       (( R_EPH )) && REG_ARGS+=(--ephemeral)
       [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket) ;;
    2) R_EXEC=${FV[3]}; R_IMAGE=${FV[4]}; R_SOCK=${FV[5]}
       REG_ARGS+=(--executor "$R_EXEC")
       if [[ $R_EXEC == docker ]]; then REG_ARGS+=(--image "$R_IMAGE"); [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket); fi ;;
    3) R_LABELS=${FV[3]}; R_EPH=${FV[4]}; R_SOCK=${FV[5]:-0}
       [[ -n $R_LABELS ]] && REG_ARGS+=(--labels "$R_LABELS")
       (( R_EPH )) && REG_ARGS+=(--ephemeral)
       [[ $MODE == docker ]] && (( R_SOCK )) && REG_ARGS+=(--docker-socket) ;;
  esac
  FV=(); return 0
}
# Remove-токен GitHub (для удаления раннера). Код 1 — назад.
ask_remove_token() { # $1 — заголовок
  form_reset
  UI_INFO=("Remove $(_t токен token): Settings -> Actions -> Runners -> $(_t "ваш раннер" "your runner") -> Remove.")
  form_add secret "$(_t "Remove-токен GitHub" "GitHub remove token")" "" 1 "$(_t "Ввод скрыт." "Input is hidden.")"
  ui_form 3 "$1" || return 1
  REPLY=${FV[0]}; FV=(); return 0
}
step_remove_token() {
  unset RUNNER_TOKEN
  [[ $SYS == 1 ]] || return 0
  ask_remove_token "$(_t "Токен удаления" "Removal token")" || return 1
  export RUNNER_TOKEN=$REPLY; return 0
}

# Описание выбранного пользователя для сводки
user_desc() {
  local pw="$(_t "пароль не задан" "no password")"
  [[ -n ${RUNNER_USER_PASSWORD:-} ]] && { [[ $USER_KIND == new ]] && pw="$(_t "пароль задан" "password set")" || pw="$(_t "пароль задан, вход проверен" "password set, login verified")"; }
  case $USER_KIND in
    service)  echo "$(_t "служебный: без sudo; docker" "service: no sudo; docker"): $( (( ${DOCKER_GROUP:-0} )) && _t "да (= root)" "yes (= root)" || _t нет no)" ;;
    root)     _t "суперпользователь: полный доступ к хосту, не рекомендуется" "superuser: full access to the host, not recommended" ;;
    current)  echo "$(_t "текущий, не рекомендуется" "current, not recommended"); $pw" ;;
    existing) echo "$(_t существующий existing); $pw" ;;
    new)      echo "$(_t "будет создан" "will be created"); $pw; docker: $([[ $NEW_GROUPS == *docker* ]] && echo "$(_t да yes)" || echo "$(_t нет no)"); sudo: $(case $NEW_SUDO in none) _t нет no ;; password) _t "с паролем" "with password" ;; nopasswd) _t "без пароля" "passwordless" ;; esac)" ;;
  esac
}
# Откуда возьмётся токен self-hosted раннера (для сводки; сами токены не показываются)
token_desc() {
  if [[ $ACTION == install ]]; then
    _t "после подготовки окружения: форма токена, меток и регистрации откроется сразу после неё" "after the environment is prepared: the token, labels and registration form opens right after it"; return 0
  elif [[ -n ${RUNNER_API_TOKEN:-} ]]; then
    _t "автоматически, через API (личный токен введён, ${#RUNNER_API_TOKEN} симв., скрыт)" "automatic, via the API (personal access token entered, ${#RUNNER_API_TOKEN} chars, hidden)"
    (( ${R_EPH:-0} )) && _t "; хранится в /etc/runner-setup (0600, root) для перерегистрации" "; kept in /etc/runner-setup (0600, root) for re-registration"
  elif [[ -n ${RUNNER_TOKEN:-} ]]; then _t "вручную: токен введён (${#RUNNER_TOKEN} симв., скрыт)" "manual: token entered (${#RUNNER_TOKEN} chars, hidden)"
  elif (( REPO_MODE )) && [[ $SYS == 1 ]]; then
    _t "автоматически, через gh (вход выполнен)" "automatic, via gh (logged in)"
    (( ${R_EPH:-0} )) && _t "; токен входа gh сохранится в /etc/runner-setup (0600, root) для перерегистрации" "; the gh login token is kept in /etc/runner-setup (0600, root) for re-registration"
  else _t "не задан" "not set"; fi
  return 0
}
# Строки сводки -> SR ("Ключ|Значение")
summary_rows() {
  local lbl=("" "GitHub Actions" "GitLab Runner" "Gitea / Forgejo")
  SR=()
  [[ $ACTION == install || $ACTION == prepare ]] && scope_sync
  case $ACTION in
    prepare) SR+=("$(_t Действие Action)|$(_t "Подготовка окружения" "Environment preparation")" "$(_t Инструменты Tools)|$(tools_summary)") ;;
    uninst)  IFS='|' read -r plat user base args mode <<<"$REM_SEL"
             SR+=("$(_t Действие Action)|$(_t "Удаление раннера" "Remove runner") $plat ($mode)" "$(_t Пользователь User)|$user" "$(_t Каталог Directory)|$base $([[ " ${REM_ARGS[*]} " == *" --keep-dir "* ]] && _t "(оставить)" "(keep)" || _t "(удалить)" "(delete)")")
             [[ $plat == github ]] && SR+=("$(_t Токен Token)|$([[ " ${REM_ARGS[*]} " == *" --local "* ]] && _t "нет: удаление только на этой машине" "none: remove on this machine only" || _t "введён (скрыт)" "entered (hidden)")") ;;
    purge)   SR+=("$(_t Действие Action)|$(_t "Удаление окружения раннера" "Remove the runner environment")")
             SR+=("$(_t Пакеты Packages)|$([[ " ${PURGE_ARGS[*]} " == *" --keep-packages "* ]] && _t "оставить" "keep" || _t "удалить (только поставленные runner-setup)" "remove (only those runner-setup installed)")")
             while IFS= read -r l; do [[ -n $l ]] && SR+=("|$l"); done <<<"$PURGE_PLAN" ;;
    remove)  SR+=("$(_t Действие Action)|$(_t "Удаление раннера" "Remove runner") ${lbl[SYS]}" "$(_t Пользователь User)|$RUSER" "$(_t Каталог Directory)|$DIRDESC")
             [[ $SYS == 1 ]] && SR+=("$(_t Токен Token)|$(_t "введён (${#RUNNER_TOKEN} симв., скрыт)" "entered (${#RUNNER_TOKEN} chars, hidden)")") ;;
    install) SR+=("$(_t Площадка Platform)|${lbl[SYS]}" "$(_t Способ Mode)|$([[ $MODE == docker ]] && echo Docker || _t 'нативно (systemd)' 'native (systemd)')"
                  "$(_t Пользователь User)|$RUSER  ($(user_desc))" "$(_t Каталог Directory)|$DIRDESC" "$(_t Инструменты Tools)|$(tools_summary)"
                  "URL|$R_URL" "$(_t Токен Token)|$(token_desc)" "$(_t "Имя раннера" "Runner name")|$R_NAME")
             (( REPO_MODE )) && SR+=("$(_t Регистрация Registration)|$(repo_target_desc) ($RP_SERVER)")
             [[ -n ${R_GROUP:-} ]] && SR+=("$(_t "Группа раннеров" "Runner group")|$R_GROUP")
             # итоговые метки: обязательные (self-hosted, ОС, архитектура, docker) + свои; по ним раннер получает задания
             local forge; forge=$(sys_forge)
             SR+=("$(labels_title "$forge")|$(runner_labels "$forge" Linux "$MODE" "") $(_t "+ свои — после окружения" "+ your own — after the environment")")
             (( ${R_EPH:-0} )) && SR+=("Ephemeral|$(_t "да: новая регистрация на каждое задание, без кэша между заданиями" "yes: a new registration for every job, no cache between jobs")") ;;
  esac
  if [[ $ACTION == install || $ACTION == prepare ]]; then
    SR+=("$(_t Область Scope)|$([[ ${SCOPE_ARGS[1]:-all} == user ]] && echo "$(_t "только пользователь" "user only") ${SCOPE_ARGS[3]} (~/.local)" || _t "все пользователи" "all users")")
    [[ ${SCOPE_ARGS[1]:-all} == user ]] && SR+=("|! $(_t "системные пакеты, Docker, репозитории и службы всё равно ставятся на всю машину" "system packages, Docker, repositories and services are still installed machine-wide")")
    tui_busy "$(_t "Оценка места на диске" "Estimating disk space")" space_estimate
    local bad=''; (( SPACE_BAD )) && bad=$(_t "НЕ ХВАТАЕТ — установка остановится: " "NOT ENOUGH — the install will stop: ")
    SR+=("$(_t "Место" "Disk space")|$bad$SPACE_DESC")
  fi
  lic_rows
  act_rows
  return 0
}
# Шаги, где нужен ваш ввод или действие кроме лицензий (каталог ACT_DB — linux/licenses.sh) -> строки сводки
act_rows() {
  [[ $ACTION == install || $ACTION == prepare ]] || return 0
  act_needed "${ENV_ARGS[@]}" "${SCOPE_ARGS[@]}"
  local id first=1
  for id in "${ACT_NEED[@]}"; do
    act_text "$id"
    if (( first )); then SR+=("! $(_t "Нужно от вас" "Needed from you")|$LF"); first=0; else SR+=("|$LF"); fi
  done
  return 0
}
# Лицензии сторонних компаний, которые встретятся при установке (каталог — linux/licenses.sh) -> строки сводки
MENU_LIC_AUTO=0
lic_rows() {
  [[ $ACTION == install || $ACTION == prepare ]] || return 0
  lic_needed "${ENV_ARGS[@]}" --base
  (( ${#LIC_NEED[@]} )) || return 0
  local id first=1
  for id in "${LIC_NEED[@]}"; do
    lic_vendor "$id"; local v=$LF; lic_terms "$id"
    if (( first )); then SR+=("$SYM_LIC $(_t Лицензии Licenses)|$v — $LF"); first=0; else SR+=("|$v — $LF"); fi
  done
  if (( MENU_LIC_AUTO )); then SR+=("|$(_t "принимаются автоматически (включено ниже)" "accepted automatically (enabled below)")")
  else SR+=("|$(_t "согласие спросят на каждом таком шаге во время установки" "consent is asked at each such step during the install")"); fi
  return 0
}
# флаг для prepare-env.sh; LIC_AUTO=1 в окружении — для остальных скриптов (zypper в скриптах раннеров)
lic_menu_args() { LIC_ARGS=(); (( MENU_LIC_AUTO )) && { LIC_ARGS=(--accept-licenses); export LIC_AUTO=1; }; return 0; }
# Окно во время установки: скрипт ждёт согласия с условиями (pg_run в tui.sh вызывает pg_ask ID) -> REPLY=y|n
pg_ask() {
  local id=$1 v t u n
  lic_vendor "$id"; v=$LF; lic_terms "$id"; t=$LF; lic_url "$id"; u=$LF; lic_note "$id"; n=$LF
  TUI_TITLE="$SYM_LIC $(_t "Лицензионное соглашение" "License agreement")"; TUI_INFO=()
  tui_info_add "$(_t "Для этого шага нужно ваше согласие с условиями другой компании. Если отклонить, компонент будет пропущен." "This step needs your consent to another company's terms. If you decline, the component is skipped.")" "$T_DM"
  TUI_INFO+=("")
  tui_info_add "$v — $t" "$T_B"
  [[ -n $u ]] && tui_info_add "$u" "$T_C"
  [[ -n $n ]] && tui_info_add "$n" "$T_DM"
  TUI_FOOT="$(_t "^v — выбор · Enter — ответить · y — принять · n — отклонить" "^v — move · Enter — answer · y — accept · n — decline")"
  REPLY=n
  if tui_menu n "y|$(_t "Принять условия" "Accept the terms")||" "n|$(_t "Отклонить (компонент будет пропущен)" "Decline (the component is skipped)")||"; then
    [[ $MENU_KEY == y ]] && REPLY=y
  fi
  TUI_INFO=()
  return 0
}
# Шаг 5: сводка -> SUM_CHOICE: run | place | tools | token | restart | cancel
row() { printf '  %s%s%s %s\n' "$D" "$(_pad "$1" 14)" "$RS" "$2"; }
step_summary() {
  local r
  summary_rows
  if (( TUI )); then
    UI_INFO=(); TUI_INFO=()
    for r in "${SR[@]}"; do tui_fit "${r%%|*}" 14; tui_fit "$T_DM$FIT$T_0 ${r#*|}" $(( TUI_IW + ${#T_DM} + ${#T_0} )); TUI_INFO+=("$FIT"); done
    TUI_STEP=5; TUI_TITLE="$(_t "Проверьте параметры" "Review the settings")"
    TUI_FOOT="$(_t "^v — выбор · Enter — выполнить · Esc — назад к последнему шагу" "^v — move · Enter — select · Esc — back to the last step")"
    if ! tui_menu r "r|> $(_t "Запустить" "Run")||" \
         "2|$(_t "Изменить пользователя и каталог" "Change user and directory")||$([[ $ACTION == prepare || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "3|$(_t "Изменить инструменты" "Change tools")||$([[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "4|$(_t "Изменить токен и регистрацию" "Change token and registration")||$([[ $ACTION == prepare || $ACTION == install || $ACTION == uninst || $ACTION == purge || ( $ACTION == remove && $SYS != 1 ) ]] && echo off)" \
         "l|$( (( MENU_LIC_AUTO )) && echo '[x]' || echo '[ ]') $(_t "Автоматически принимать условия лицензий" "Automatically accept license terms")||$([[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && echo off)" \
         "1|$(_t "Начать заново" "Start over")||" "0|$(_t "Отмена" "Cancel")||"; then TUI_INFO=(); SUM_CHOICE=back; return 0; fi
    TUI_INFO=()
  else
    header 5 "$(_t "Проверьте параметры" "Review the settings")"
    for r in "${SR[@]}"; do row "${r%%|*}" "${r#*|}"; done
    echo; hr
    hint "$(_t "Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен (удаление) · 1 — начать заново · 0 — отмена" "Enter — run · 2 — user/directory · 3 — tools · 4 — token (removal) · 1 — start over · 0 — cancel")"
    [[ $ACTION != remove ]] && hint "$(_t "l — автоматически принимать условия лицензий" "l — automatically accept license terms"): $( (( MENU_LIC_AUTO )) && _t вкл on || _t выкл off)"
    ask "$(_t Выбор Choice)" "$(_t запустить run)"
    case $REPLY in запустить|run|y|Y|д|Д|"") MENU_KEY=r ;; *) MENU_KEY=$REPLY ;; esac
  fi
  case $MENU_KEY in
    r) SUM_CHOICE=run ;; 0) SUM_CHOICE=cancel ;; 1) SUM_CHOICE=restart ;;
    l|L|д|Д) [[ $ACTION != remove && $ACTION != uninst && $ACTION != purge ]] && MENU_LIC_AUTO=$(( 1 - MENU_LIC_AUTO )); SUM_CHOICE=stay ;;
    2) [[ $ACTION == prepare || $ACTION == uninst || $ACTION == purge ]] && SUM_CHOICE=stay || SUM_CHOICE=place ;;
    3) [[ $ACTION == remove || $ACTION == uninst || $ACTION == purge ]] && SUM_CHOICE=stay || SUM_CHOICE=tools ;;
    4) case $ACTION in remove) SUM_CHOICE=remtoken ;; *) SUM_CHOICE=stay ;; esac ;;
    *) SUM_CHOICE=stay ;;
  esac
  return 0
}

# ───────────────────────── мастер: переходы между шагами ─────────────────────────
# Esc в TUI возвращает к предыдущему шагу; после правки из сводки — снова сводка.
run_wizard() {
  local st=platform edit=0
  while :; do
    case $st in
      platform) step_platform || { tui_stop; menu_signal quit; exit 0; }; edit=0   # явный «Выход»: главный цикл закрывает программу
                case $ACTION in prepare) st=tools ;; uninst|purge) st=summary ;; *) st=place ;; esac ;;
      place)    if step_place; then
                  if (( edit )); then st=summary; elif [[ $ACTION == install ]]; then st=tools; else st=remtoken; fi
                elif (( edit )); then st=summary; else st=platform; fi ;;
      tools)    if step_tools; then
                  # установка: токен, метки и регистрация — после подготовки окружения (reg_after_env), не в мастере
                  if (( edit )) || [[ $ACTION == prepare || $ACTION == install ]]; then st=summary; else st=register; fi
                elif (( edit )); then st=summary; elif [[ $ACTION == prepare ]]; then st=platform; else st=place; fi ;;
      register) if step_register || (( edit )); then st=summary; else st=tools; fi ;;
      remtoken) if step_remove_token || (( edit )); then st=summary; else st=place; fi ;;
      summary)  step_summary
                case $SUM_CHOICE in
                  run) return 0 ;;
                  cancel|restart) unset RUNNER_TOKEN RUNNER_API_TOKEN RUNNER_USER_PASSWORD; R_URL=; R_NAME=; R_LABELS=; R_EPH=0; R_GROUP=; REPO=; REPO_IN=; REPO_ORG=0; RP_KIND=; REPO_MODE=0; st=platform ;;
                  back) case $ACTION in install) st=tools ;; remove) st=remtoken; [[ $SYS == 1 ]] || st=place ;; prepare) st=tools ;; uninst|purge) st=platform ;; esac; edit=1 ;;
                  place|tools|register|remtoken) st=$SUM_CHOICE; edit=1 ;;
                esac ;;
    esac
  done
}

# ───────────────────────── выполнение ─────────────────────────
place_args() { PLACE=(); local i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --user|--dir|--folder) PLACE+=("${ARGS[i]}" "${ARGS[i+1]}") ;; esac; done; }
# Другое имя: новая папка; в пути «по ссылке» — и новое имя раннера (иначе регистрация заменит раннер с прежним именем)
set_folder() { local new=() i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --dir|--folder) i=$((i+1)) ;; --name) if (( REPO_MODE )); then i=$((i+1)); else new+=("${ARGS[i]}"); fi ;; *) new+=("${ARGS[i]}") ;; esac; done
  ARGS=("${new[@]}" --folder "$1"); (( REPO_MODE )) && ARGS+=(--name "$1"); RENAMED=$1; return 0; }
# GitHub, путь «по ссылке» с личным токеном (PAT) или входом gh: remove-токен скрипт получит сам
sys_forge() { case $SYS in 2) echo gitlab ;; 3) echo gitea ;; *) echo github ;; esac; }   # площадка выбранной системы (1 GitHub, 2 GitLab, 3 Gitea)
auto_remove_token() { (( REPO_MODE )) && [[ $SYS == 1 ]] && { [[ -n ${RUNNER_API_TOKEN:-} ]] || gh_logged_in "$RP_SERVER"; }; }
stage() { echo; printf '%s── %s ──%s\n' "$B$GR" "$*" "$RS"; }
WSL_RESTART_MSG() { _t "Включён systemd для WSL. Выполните в Windows: wsl --shutdown, затем снова откройте дистрибутив и запустите меню." "systemd was enabled for WSL. In Windows run: wsl --shutdown, then reopen the distribution and start the menu again."; }

# Обычный режим: как раньше, вывод скриптов идёт прямо в терминал
# ── Порядок установки: проверки -> окружение -> сразу настройка раннера ──
# Всё, что требует ответа человека, спрашивается ДО подготовки окружения (она может идти час и больше): раннер с таким
# именем уже есть? — другое имя или удаление текущего (удаление идёт отдельным этапом перед окружением). После окружения
# раннер регистрируется сразу, без возврата в меню; если окружение не поставилось (код != 0) — раннер не ставится.
# Каталог раннера по ARGS — так же, как resolve_runner_dir в linux/common.sh
args_base_dir() {
  local i u=$RUSER d='' f='' home
  for ((i=0; i<${#ARGS[@]}; i++)); do case ${ARGS[i]} in --user) u=${ARGS[i+1]} ;; --dir) d=${ARGS[i+1]} ;; --folder) f=${ARGS[i+1]} ;; esac; done
  home=$(getent passwd "$u" | cut -d: -f6); [[ -n $home ]] || home=/home/$u
  if [[ -n $d ]]; then printf '%s' "${d/#\~/$home}"; elif [[ -n $f ]]; then printf '%s' "$home/git-runner/${f,,}/$PLAT"; else printf '%s' "$home/runner"; fi
}
runner_present() { local b; b=$(args_base_dir); [[ -f $b/.runner-setup || -f $b/docker/.runner-setup ]]; }
# Ответ на «такой раннер уже есть» -> CONFLICT=rename (ARGS уже с новым именем) | remove | exit
conflict_ask() {
  CONFLICT=exit
  if (( TUI )); then
    UI_INFO=("$(_t "Раннер с таким именем и площадкой уже установлен: $(args_base_dir). Скрипт его не перезаписывает." "A runner with this name and platform is already installed: $(args_base_dir). The script does not overwrite it.")")
    ui_menu 5 "$(_t "Такой раннер уже существует" "This runner already exists")" 1 \
      "1|$(_t "Выбрать другое имя" "Choose another name")||" \
      "2|$(_t "Удалить текущий раннер и установить заново" "Remove the current runner and reinstall")||" \
      "0|$(_t Выход Exit)||" || MENU_KEY=0
    case $MENU_KEY in
      1) form_reset
         form_add name "$(_t "Новое имя раннера" "New runner name")" "" 1 "$(_t "Только строчная латиница, цифры и тире." "Lowercase Latin letters, digits and dashes only.")"
         ui_form 5 "$(_t "Другое имя" "Another name")" || return 0
         set_folder "${FV[0]}"; CONFLICT=rename ;;
      2) CONFLICT=remove ;;
    esac
    return 0
  fi
  echo; warn "$(_t "Такой раннер (имя + площадка) уже существует: $(args_base_dir). Что делаем?" "A runner with this name and platform already exists: $(args_base_dir). What now?")"
  echo "  1) $(_t "Выбрать другое имя" "Choose another name")"
  echo "  2) $(_t "Удалить текущий раннер и установить заново" "Remove the current runner and reinstall")"
  echo "  0) $(_t Выход Exit)"
  ask_required "$(_t Выбор Choice)"
  case $REPLY in
    1) ask_name "$(_t "Новое имя — строчная латиница, цифры, тире" "New name — lowercase Latin letters, digits, dashes")"; set_folder "$REPLY"; CONFLICT=rename ;;
    2) CONFLICT=remove ;;
  esac
  return 0
}
# Remove-токен для удаления текущего раннера: GitHub по ссылке с PAT/gh — скрипт получит сам. Выход: RM_TOKEN, PLACE.
remove_prepare() {
  place_args; recheck_names "${PLACE[@]}"; RM_TOKEN=${RUNNER_TOKEN:-}
  if tui_busy "$(_t "Проверка входа в gh" "Checking the gh login")" auto_remove_token; then RM_TOKEN=""; PLACE+=(--repo "$REPO")
  elif [[ $SYS == 1 ]]; then
    if (( TUI )); then ask_remove_token "$(_t "Remove-токен для удаления текущего раннера" "Remove token to delete the current runner")" || return 1
    else ask_secret "$(_t "Remove-токен GitHub для удаления текущего раннера" "GitHub remove token to delete the current runner")"; fi
    RM_TOKEN=$REPLY
  fi
  return 0
}
# До подготовки окружения: решить конфликт имён. Выход: PRE_REMOVE=1 — удалить текущий раннер перед окружением.
precheck_runner() {
  PRE_REMOVE=0
  while :; do
    recheck_names "${ARGS[@]}"
    runner_present || return 0
    conflict_ask
    case $CONFLICT in
      rename) continue ;;
      remove) remove_prepare || return 1; PRE_REMOVE=1; return 0 ;;
      *) return 1 ;;
    esac
  done
}
# Решение владельца: в мастере задаётся только ссылка (имя, площадка, каталог); токены, метки/теги и запуск раннера —
# только после проверки и установки окружения. Форма регистрации (step_register) открывается сразу после окружения,
# доступ проверяется тут же, затем раннер ставится без возврата в меню. Токен self-hosted раннера (живёт около часа)
# поэтому не успевает истечь. Esc в форме — вопрос «прервать настройку раннера?» (окружение остаётся).
reg_after_env() {
  while :; do
    step_register && break
    ui_confirm "$(_t "Прервать настройку раннера?" "Stop the runner setup?")" "$(_t "Окружение уже установлено и останется. Раннер не будет зарегистрирован." "The environment is already installed and stays. The runner will not be registered.")" n && return 1
  done
  ARGS=("${COMMON_ARGS[@]}" "${REG_ARGS[@]}")
  [[ -n ${RENAMED:-} ]] && set_folder "$RENAMED"   # новое имя из проверки до окружения важнее имени из ссылки
  return 0
}
reg_cancel_msg() { _t "Настройка раннера прервана: окружение установлено, раннер не регистрировался." "Runner setup stopped: the environment is installed, the runner was not registered."; }
env_failed_msg() { _t "Подготовка окружения завершилась ошибкой (код $1) — раннер не настраивался. Подробности — в логе." "Environment preparation failed (code $1) — the runner was not set up. See the log for details."; }

run_plain() {
  if [[ $ACTION == prepare ]]; then stage "$(_t "Подготовка окружения" "Environment preparation")"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == uninst ]]; then stage "$(_t "Удаление раннера" "Removing the runner")"; "$DIR/uninstall.sh" runner "${REM_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == purge ]]; then stage "$(_t "Удаление окружения раннера" "Removing the runner environment")"; "$DIR/uninstall.sh" all "${PURGE_ARGS[@]}"; exit $?; fi
  if [[ $ACTION == remove ]]; then
    recheck_names "${COMMON_ARGS[@]}"; stage "$(_t "Удаление раннера" "Removing the runner")"
    "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}"; exit $?
  fi
  ARGS=("${COMMON_ARGS[@]}"); RENAMED=''
  precheck_runner || exit 0   # «Выход» — назад в главное меню
  if [[ $USER_KIND == new ]]; then
    stage "$(_t "Создание пользователя" "Creating user") $RUSER"
    "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || die "$(_t "Не удалось создать пользователя" "Could not create user") $RUSER"
  fi
  if scope_user_missing; then
    stage "$(_t "Создание пользователя" "Creating user") $RUSER"
    scope_user_cmd; "${SCOPE_UCMD[@]}" || die "$(_t "Не удалось создать пользователя" "Could not create user") $RUSER"
  fi
  if (( PRE_REMOVE )); then
    stage "$(_t "Удаление текущего раннера" "Removing the current runner")"
    RUNNER_TOKEN=$RM_TOKEN "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "$(_t "Не удалось удалить текущий раннер" "Could not remove the current runner")"
  fi
  local rc=0
  stage "$(_t "Шаг 1 из 2 · Подготовка окружения" "Step 1 of 2 · Environment preparation")"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?
  (( rc == 5 )) && die "$(_t "Недостаточно места на диске: раннер не устанавливается" "Not enough disk space: the runner is not installed")"
  (( rc == 0 )) || die "$(env_failed_msg "$rc")"
  reg_after_env || { warn "$(reg_cancel_msg)"; exit 0; }
  while :; do
    recheck_names "${ARGS[@]}"
    stage "$(_t "Шаг 2 из 2 · Настройка раннера" "Step 2 of 2 · Setting up the runner")"
    rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
    [[ $rc -eq 0 ]] && { stage "$(_t Готово Done)"; exit 0; }
    if [[ $rc -eq 4 ]]; then echo; warn "$(WSL_RESTART_MSG)"; exit 4; fi
    [[ $rc -eq 3 ]] || exit "$rc"
    # запасной путь: раннер появился уже после проверки до окружения
    conflict_ask
    case $CONFLICT in
      rename) ;;
      remove) remove_prepare || exit 0
              RUNNER_TOKEN=$RM_TOKEN "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "$(_t "Не удалось удалить текущий раннер" "Could not remove the current runner")" ;;
      *) exit 0 ;;   # «Выход» в этом вопросе — назад в главное меню
    esac
  done
}

# TUI: этапы выполняются в фоне, экран показывает шаги, команды и вывод; в конце — итог, который остаётся в терминале
tui_done() { # $1 код выхода, $2 сообщение
  pg_finish "$(if (( $1 == 0 )); then _t "Готово" "Done"; else _t "Завершено с ошибкой" "Finished with an error"; fi)" "${2:-}"
  tui_stop; pg_print_summary
  [[ -n ${2:-} ]] && warn "$2"
  menu_signal shown   # Enter на экране итога уже нажат: второй раз «Enter — главное меню» не спрашиваем
  exit "$1"
}
run_tui() {
  local ph rc
  TUI_STEP=5
  case $ACTION in
    prepare) pg_init "$(_t "Подготовка окружения" "Environment preparation")"
             rc=0; pg_run 0 "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    remove)  recheck_names "${COMMON_ARGS[@]}"
             pg_init "$(_t "Удаление раннера" "Removing the runner")"
             rc=0; pg_run 0 "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    uninst)  pg_init "$(_t "Удаление раннера" "Removing the runner")"
             rc=0; pg_run 0 "$DIR/uninstall.sh" runner "${REM_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
    purge)   pg_init "$(_t "Удаление окружения раннера" "Removing the runner environment")"
             rc=0; pg_run 0 "$DIR/uninstall.sh" all "${PURGE_ARGS[@]}" || rc=$?; tui_done "$rc" ;;
  esac
  ARGS=("${COMMON_ARGS[@]}"); RENAMED=''
  precheck_runner || { menu_signal shown; exit 0; }   # «Выход» — назад в главное меню
  local phases=()
  { [[ $USER_KIND == new ]] || scope_user_missing; } && phases+=("$(_t "Пользователь" "User") $RUSER")
  (( PRE_REMOVE )) && phases+=("$(_t "Удаление текущего" "Removing current")")
  phases+=("$(_t "Подготовка окружения" "Environment preparation")" "$(_t "Настройка раннера" "Runner setup")")
  pg_init "${phases[@]}"; ph=0
  if [[ $USER_KIND == new ]]; then
    pg_run 0 "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || tui_done 1 "$(_t "Не удалось создать пользователя" "Could not create user") $RUSER"
    ph=1
  elif scope_user_missing; then
    scope_user_cmd; pg_run 0 "${SCOPE_UCMD[@]}" || tui_done 1 "$(_t "Не удалось создать пользователя" "Could not create user") $RUSER"
    ph=1
  fi
  if (( PRE_REMOVE )); then
    rc=0; RUNNER_TOKEN=$RM_TOKEN pg_run "$ph" "$DIR/$SCRIPT" remove "${PLACE[@]}" || rc=$?
    (( rc == 0 )) || tui_done "$rc" "$(_t "Не удалось удалить текущий раннер" "Could not remove the current runner")"
    ph=$(( ph + 1 ))
  fi
  rc=0; pg_run "$ph" "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" "${LIC_ARGS[@]}" || rc=$?
  (( rc == 5 )) && tui_done 5 "$(_t "Недостаточно места на диске: раннер не устанавливается" "Not enough disk space: the runner is not installed")"
  (( rc == 0 )) || tui_done "$rc" "$(env_failed_msg "$rc")"
  reg_after_env || tui_done 0 "$(reg_cancel_msg)"
  ph=$(( ph + 1 ))
  while :; do
    recheck_names "${ARGS[@]}"
    rc=0; pg_run "$ph" "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
    (( rc == 0 )) && tui_done 0
    (( rc == 4 )) && tui_done 4 "$(WSL_RESTART_MSG)"
    (( rc == 3 )) || tui_done "$rc"
    # запасной путь: раннер появился уже после проверки до окружения
    PG_PS[ph]=warn
    conflict_ask
    case $CONFLICT in
      rename) pg_add_phase "$(_t "Настройка раннера" "Runner setup") ($(args_base_dir))"; ph=$(( ${#PG_PH[@]} - 1 )) ;;
      remove) remove_prepare || tui_done 3
              pg_add_phase "$(_t "Удаление текущего" "Removing current")"; ph=$(( ${#PG_PH[@]} - 1 ))
              rc=0; RUNNER_TOKEN=$RM_TOKEN pg_run "$ph" "$DIR/$SCRIPT" remove "${PLACE[@]}" || rc=$?
              (( rc == 0 )) || tui_done "$rc" "$(_t "Не удалось удалить текущий раннер" "Could not remove the current runner")"
              pg_add_phase "$(_t "Настройка раннера" "Runner setup")"; ph=$(( ${#PG_PH[@]} - 1 )) ;;
      *) tui_done 3 ;;
    esac
  done
}

# ───────────────────────── главный цикл ─────────────────────────
# Каждый проход (мастер + операция) выполняется в отдельном подпроцессе: любая ошибка (die), отмена, Esc на сводке
# и завершение операции только заканчивают проход, и меню открывается снова с чистым состоянием.
# Закрывают программу только: пункт «Выход» / Esc на первом экране, Ctrl+C (130) и запуск без консоли
# (RUNNER_NONINTERACTIVE=1, перенаправленный ввод) — после первой операции с её кодом возврата.
# Проход сообщает главному циклу о «Выходе» и о показанном итоге через файл MENU_SIG (menu_signal), а не кодом
# возврата: коды дочерних скриптов пробрасываются как есть и не должны совпадать со служебными.
menu_pass() {
  trap 'pg_abort; tui_stop' EXIT
  trap 'pg_abort; tui_stop; printf "\n%s\n" "$(_t "Прервано." "Interrupted.")" >&2; exit 130' INT
  R_URL=; R_NAME=; R_LABELS=; MODE=native; REPO=; REPO_IN=; REPO_ORG=0; RP_KIND=; REPO_MODE=0; RP_NAME=; RP_PATH=; RP_SERVER=; ENV_ARGS=(); LIC_ARGS=()
  (( TUI )) && tui_start
  run_wizard
  lic_menu_args
  if (( TUI )); then run_tui; else run_plain; fi
}
# menu_signal quit|shown — из прохода (подпроцесса) главному циклу: quit — закрыть программу, shown — итог уже подтверждён
menu_signal() { [[ -n ${MENU_SIG:-} ]] && printf '%s' "$1" > "$MENU_SIG"; return 0; }
# После прохода: Enter (или любая клавиша) — главное меню; закрывает программу только пункт «Выход»
back_to_menu() {
  local k
  echo; read -r -s -n1 -p "${D}$(_t 'Enter — главное меню' 'Enter — main menu')${RS}" k || return 1
  echo
  return 0
}
INTERACTIVE=1; { [[ -t 0 && ${RUNNER_NONINTERACTIVE:-0} != 1 ]]; } || INTERACTIVE=0
MENU_SIG=$(mktemp); trap 'pg_abort; tui_stop; rm -f "$MENU_SIG"' EXIT
while :; do
  : > "$MENU_SIG"
  rc=0; ( menu_pass ) || rc=$?
  sig=$(<"$MENU_SIG")
  [[ $sig == quit ]] && exit 0
  (( rc == 130 )) && exit 130
  (( INTERACTIVE )) || exit "$rc"
  [[ $sig == shown ]] || back_to_menu || exit 0
  unset RUNNER_TOKEN RUNNER_API_TOKEN RUNNER_USER_PASSWORD
done
