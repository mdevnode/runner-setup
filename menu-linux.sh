#!/usr/bin/env bash
# Интерактивное меню-мастер: площадка → пользователь → инструменты → регистрация → запуск.
# Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются только после подтверждения.
# Использование: sudo ./menu-linux.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/linux   # скрипты лежат в linux/ рядом с этим меню
source "$DIR/common.sh"
require_root

# ───────────────────────── язык интерфейса / UI language ─────────────────────────
# MENU_LANG=ru|en пропускает вопрос о языке. Тексты самих скриптов установки остаются на русском; ход установки (шаги, результаты, итог) — на выбранном языке.
UI_LANG=${MENU_LANG:-}
_t() { if [[ $UI_LANG == en ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }   # _t "по-русски" "English"
choose_language() {
  [[ $UI_LANG == ru || $UI_LANG == en ]] && return 0
  echo; echo "  1) Русский"; echo "  2) English"
  local r; while :; do read -r -p "› Язык / Language [1]: " r; case ${r:-1} in 1|ru|RU) UI_LANG=ru; break ;; 2|en|EN) UI_LANG=en; break ;; esac; done
  export MENU_LANG=$UI_LANG
}
choose_language

# ───────────────────────── оформление ─────────────────────────
COLS=$(tput cols 2>/dev/null || echo 80); ((COLS > 100)) && COLS=100; ((COLS < 60)) && COLS=60
if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; CY=$'\e[36m'; GR=$'\e[32m'; YE=$'\e[33m'; RS=$'\e[0m'; else B=; D=; CY=; GR=; YE=; RS=; fi
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
pad() { local s=$1 w=$2; ((${#s} > w)) && s="${s:0:w-1}…"; printf '%s%*s' "$s" $((w - ${#s})) ''; }
cls() { [[ -t 1 ]] && printf '\e[H\e[2J\e[3J'; return 0; }
if [[ $UI_LANG == en ]]; then STEPS=("Platform" "User" "Tools" "Token" "Run"); else STEPS=("Площадка" "Пользователь" "Инструменты" "Токен" "Запуск"); fi
header() { # $1 номер шага (0 — без индикатора), $2 заголовок экрана
  local n=$1 title=$2 i bar="" inner=$((COLS - 2))
  cls
  printf '%s╔%s╗%s\n' "$CY" "$(rep ═ $inner)" "$RS"
  printf '%s║%s %s%s%s%s║%s\n' "$CY" "$RS" "$B" "$(pad "RUNNER SETUP · Linux · $title" $((inner - 1)))" "$RS" "$CY" "$RS"
  printf '%s╚%s╝%s\n' "$CY" "$(rep ═ $inner)" "$RS"
  if ((n > 0)); then
    for i in "${!STEPS[@]}"; do
      if ((i + 1 == n)); then bar+="${B}${GR}● $((i + 1)) ${STEPS[i]}${RS}"
      elif ((i + 1 < n)); then bar+="${D}✓ $((i + 1)) ${STEPS[i]}${RS}"
      else bar+="${D}○ $((i + 1)) ${STEPS[i]}${RS}"; fi
      ((i < ${#STEPS[@]} - 1)) && bar+="${D} › ${RS}"
    done
    printf ' %s\n' "$bar"
  fi
  echo
}
hint() { printf '%s%s%s\n' "$D" "$*" "$RS"; }
hr() { printf '%s%s%s\n' "$D" "$(rep ─ $((COLS)))" "$RS"; }
pause() { [[ -t 0 ]] && read -r -s -n1 -p "${D}$(_t 'Нажмите любую клавишу…' 'Press any key…')${RS}" _ && echo; return 0; }

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "${B}›${RS} $p${d:+ ${D}[$d]${RS}}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "$(_t "Поле обязательно" "Required field")"; done; }
ask_secret() { while :; do read -r -s -p "${B}›${RS} $1 ${D}$(_t '(ввод скрыт)' '(input hidden)')${RS}: " REPLY; echo; [[ -n $REPLY ]] && return; warn "$(_t "Поле обязательно" "Required field")"; done; }
# Имя раннера: только строчная латиница, цифры и тире
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
ask_name() {
  local prompt=$1 buf="" c
  while :; do
    if [[ -t 0 ]]; then
      printf '%s %s: ' "${B}›${RS}" "$prompt" >&2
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
ask_secret_opt() { read -r -s -p "${B}›${RS} $1: " REPLY; echo; }   # скрытый ввод, можно пустое
# Пароль пользователя (необязателен): вводится скрыто, передаётся скрипту через RUNNER_USER_PASSWORD (не аргументом);
# для существующего пользователя пароль проверяется сразу, с тремя попытками.
ask_user_password() { # $1 пользователь
  local u=$1 i
  unset RUNNER_USER_PASSWORD
  for i in 1 2 3; do
    ask_secret_opt "$(_t "Пароль пользователя $u (Enter — пропустить: тогда проверка входа только через sudo -u)" "Password for user $u (Enter to skip: login is then checked via sudo -u only)")"
    [[ -z $REPLY ]] && return 0
    if ! id "$u" >/dev/null 2>&1; then export RUNNER_USER_PASSWORD=$REPLY; log "$(_t "Пользователь будет создан с этим паролем" "The user will be created with this password")"; return 0; fi
    USER_PASSWORD=$REPLY
    if check_password "$u"; then export RUNNER_USER_PASSWORD=$REPLY; log "$(_t "Вход пользователя $u проверен" "Login of user $u verified")"; USER_PASSWORD=""; return 0; fi
    USER_PASSWORD=""; warn "$(_t "Неверный пароль (попытка $i из 3)" "Wrong password (attempt $i of 3)")"
  done
  die "$(_t "Не удалось войти от имени $u" "Could not log in as $u")"
}


STACK_KEYS=(docker node go java dotnet rust cloud installers ruby php terraform aws azure android ndk chrome firefox webdrivers gh utils llvm gradle pwsh podman packer gcloud
  jdks dotnetall kotlin swift bazel homebrew haskell julia r fortran miniconda pipx vcpkg ant sbt databases webservers ansible bicep azcopy sam kind azdevops selenium edge imagemagick androidextra npmtools fastlane pulumi
  gccs nvm pythons phpextras codeql pwshmodules security k8stools iactools golangci buildcache webtools zig lua erlang clojure ocaml flutter playwright redis mongodb rabbitmq docs latex)
declare -A STACK_LABEL=(
  [docker]="Docker Engine + compose + buildx"      [node]="Node.js LTS (npm, corepack)"      [go]="Go"
  [java]="OpenJDK 17 + Maven"                       [dotnet]=".NET SDK (LTS)"                  [rust]="Rust (rustup, clippy, rustfmt)"
  [cloud]="kubectl + Helm"                          [installers]="Установщики: dpkg-deb, appimagetool" [ruby]="Ruby"
  [php]="PHP + Composer"                            [terraform]="Terraform"                    [aws]="AWS CLI v2"
  [azure]="Azure CLI"                               [android]="Android SDK"                    [ndk]="Android NDK (включает Android SDK)"
  [chrome]="Google Chrome"                          [firefox]="Firefox"                        [webdrivers]="ChromeDriver + Geckodriver"
  [gh]="GitHub CLI"                                 [utils]="yq, shellcheck, zstd, xvfb, rpm, autotools"  [llvm]="Clang / LLVM"
  [gradle]="Gradle (включает JDK)"                  [pwsh]="PowerShell 7 + Pester + PSScriptAnalyzer"     [podman]="Podman, Buildah, Skopeo"
  [packer]="Packer"                                 [gcloud]="Google Cloud CLI"
  [jdks]="JDK 8, 11, 17, 21, 25 (Temurin)"          [dotnetall]=".NET SDK 8, 9, 10"            [kotlin]="Kotlin"
  [swift]="Swift (только Ubuntu)"                   [bazel]="Bazel (Bazelisk)"                 [homebrew]="Homebrew"
  [haskell]="Haskell: GHC, Cabal, Stack (ghcup)"    [julia]="Julia"                            [r]="R"
  [fortran]="Fortran (gfortran)"                    [miniconda]="Miniconda"                    [pipx]="pipx"
  [vcpkg]="vcpkg"                                   [ant]="Apache Ant"                         [sbt]="sbt"
  [databases]="PostgreSQL, MySQL, sqlite3 (службы выключены)"  [webservers]="nginx, Apache (службы выключены)"  [ansible]="Ansible"
  [bicep]="Bicep"                                   [azcopy]="AzCopy"                          [sam]="AWS SAM CLI + Session Manager plugin"
  [kind]="Kind, Minikube, Kustomize"                [azdevops]="Azure CLI: расширение azure-devops"  [selenium]="Selenium server"
  [edge]="Microsoft Edge"                           [imagemagick]="ImageMagick"                [androidextra]="Android: эмулятор, платформы 35/36, build-tools 35/36, CMake"
  [npmtools]="Node-инструменты: newman, lerna, parcel, yarn"  [fastlane]="Fastlane"  [pulumi]="Pulumi"
  [gccs]="GCC/G++/gfortran 12, 13, 14"             [nvm]="nvm и n (менеджеры Node)"          [pythons]="uv, Python 3.10–3.14, PyPy, Poetry"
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
fi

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
  local g=$1 keys=(${GROUP_KEYS[$1]}) i k m n line colw=$((COLS - 6)) two=0
  ((COLS >= 96)) && { two=1; colw=$(((COLS - 8) / 2)); }
  while :; do
    header 3 "$(_t Инструменты Tools) · ${GROUP_NAMES[g]}"
    group_count "$g"; m=$(group_mark "$g")
    printf '  %s[%s]%s %s (%d/%d)   %s%s%s\n\n' "$B" "$m" "$RS" "$(_t 'Все в группе' 'All in group')" "$GN" "$GT" "$D" "$(_t '«a» — отметить/снять все' '«a» — select/clear all')" "$RS"
    for ((i = 0; i < ${#keys[@]}; i += (two ? 2 : 1))); do
      line=""
      for ((n = i; n < i + 1 + two && n < ${#keys[@]}; n++)); do
        k=${keys[n]}; [[ ${SEL[$k]} -eq 1 ]] && m="${GR}x${RS}" || m=' '
        line+="$(printf '  %2d) [%s] ' $((n + 1)) "$m")$(pad "${STACK_LABEL[$k]}" $((colw - 10)))"
      done
      echo "$line"
    done
    echo; hr
    hint "$(_t 'Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам' 'Number — toggle (several separated by spaces) · a — whole group · Enter — back to groups')"
    read -r -p "${B}›${RS} $(_t Выбор Choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && return 0
    for n in $line; do
      if [[ $n == a || $n == A ]]; then group_toggle "$g"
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
    printf '  %s[x]%s %s%s%s — %s %s(%s)%s\n' "$D" "$RS" "$B" "$(_t 'Базовая группа' 'Base group')" "$RS" "$(_t 'git, jq, сборка, Python, установка раннера' 'git, jq, build tools, Python, runner install')" "$D" "$(_t заблокирована locked)" "$RS"
    all_selected && mark=x || mark=' '
    printf '  %s 0) [%s] Full package%s — %s  %s(%s %d/%d)%s\n\n' "$B" "$mark" "$RS" "$(_t 'все группы целиком' 'all groups')" "$D" "$(_t выбрано selected)" "$(selected_count)" "$total" "$RS"
    for g in "${!GROUP_NAMES[@]}"; do
      group_count "$g"; mark=$(group_mark "$g")
      printf '  %2d) [%s] %s %s(%d/%d)%s\n' $((g + 1)) "$mark" "$(pad "${GROUP_NAMES[g]}" 26)" "$D" "$GN" "$GT" "$RS"
    done
    echo; hr
    hint "$(_t 'N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить' 'N — open group · tN — toggle whole group · 0 — Full package · Enter — continue')"
    [[ -n $msg ]] && { warn "$msg"; msg=""; }
    read -r -p "${B}›${RS} $(_t Выбор Choice): " line; line=${line//,/ }
    [[ -z ${line// /} ]] && break
    for n in $line; do
      if [[ $n == 0 ]]; then all_selected && set_all 0 || set_all 1
      elif [[ $n =~ ^[tTтТ]([0-9]+)$ && ${BASH_REMATCH[1]} -ge 1 && ${BASH_REMATCH[1]} -le ${#GROUP_NAMES[@]} ]]; then group_toggle $((BASH_REMATCH[1] - 1))
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#GROUP_NAMES[@]} ]]; then group_screen $((n - 1))
      elif [[ $n == b || $n == B ]]; then msg="$(_t "Базовую группу снять нельзя" "The base group cannot be cleared")"
      else msg="$(_t "Неизвестный пункт" "Unknown option"): $n"; fi
    done
  done
  ENV_ARGS=(); local k
  if all_selected; then ENV_ARGS=(--full)
  else for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && ENV_ARGS+=("--$k"); done; fi
  return 0
}
tools_summary() { if all_selected; then echo "Full package ($(_t "все" "all") $(selected_count)) + $(_t "базовая группа" "base group")"; else echo "$(_t "выбрано" "selected") $(selected_count) / ${#STACK_KEYS[@]} + $(_t "базовая группа" "base group")"; fi; }

# ───────────────────────── шаги мастера ─────────────────────────
# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "$(_t "Имя раннера не прошло проверку — установка/удаление отменены" "Runner name failed validation — install/remove cancelled")"; fi
done; }

# Шаг 1: площадка и действие
step_platform() {
  header 1 "$(_t "Куда подключаем раннер?" "Where should the runner connect?")"
  if is_wsl; then
    printf '  %s%s%s (%s). systemd: %s\n\n' "$YE" "$(_t "WSL обнаружен" "WSL detected")" "$RS" "${WSL_DISTRO_NAME:-?}" "$(has_systemd && echo "$(_t включён enabled)" || echo "$(_t "выключен — для нативного режима будет предложено включить" "disabled — you will be offered to enable it for native mode")")"
  fi
  echo "  1) GitHub Actions"
  echo "  2) GitLab Runner"
  echo "  3) Gitea / Forgejo"
  echo "  4) $(_t "Только подготовить окружение (без раннера)" "Only prepare the environment (no runner)")"
  echo "  5) $(_t "Удалить раннер" "Remove a runner")"
  echo "  0) $(_t Выход Exit)"
  echo; hr
  while :; do
    ask_required "$(_t Выбор Choice)"; SYS=$REPLY
    case $SYS in 0) exit 0 ;; 1|2|3|4) break ;; 5) break ;; *) warn "$(_t "Неизвестный пункт" "Unknown option"): $SYS" ;; esac
  done
  ACTION=install
  if [[ $SYS == 5 ]]; then
    ACTION=remove
    echo; echo "$(_t "Какой раннер удалить?" "Which runner to remove?")  1) GitHub  2) GitLab  3) Gitea"
    while :; do ask_required "$(_t Выбор Choice)"; case $REPLY in 1|2|3) SYS=$REPLY; break ;; *) warn "$(_t "Неизвестный пункт" "Unknown option")" ;; esac; done
  fi
  [[ $SYS == 4 ]] && ACTION=prepare
  case $SYS in 1) PLAT=github; SCRIPT=github-runner.sh; DEFUSER=runner ;; 2) PLAT=gitlab; SCRIPT=gitlab-runner.sh; DEFUSER=gitlab-runner ;; 3) PLAT=gitea; SCRIPT=gitea-runner.sh; DEFUSER=act_runner ;; esac
  return 0
}


# Выбор пользователя: текущий / существующий / новый с нужными правами.
# Заполняет RUSER, USER_KIND (current|existing|new), NEW_GROUPS, NEW_SUDO; пароль — в RUNNER_USER_PASSWORD (скрытый ввод).
list_users() { getent passwd | awk -F: '$3>=1000 && $3<60000 && $7!~/(nologin|false)$/ {print $1}'; }
step_user() {
  local cur=${SUDO_USER:-root} choice u i users=() line
  unset RUNNER_USER_PASSWORD; USER_KIND=existing; NEW_GROUPS=""; NEW_SUDO=none
  echo "${B}$(_t Пользователь User)${RS}$(_t ", от которого будет работать раннер" " the runner will run as")"
  echo "  1) $(_t "Текущий пользователь" "Current user"): ${B}$cur${RS}$([[ $cur == root ]] && echo " ${YE}($(_t "root — не рекомендуется" "root is not recommended"))${RS}")"
  echo "  2) $(_t "Выбрать существующего" "Choose an existing user")"
  [[ $ACTION == install ]] && echo "  3) $(_t "Создать нового с нужными правами" "Create a new user with the required rights")"
  while :; do
    ask "$(_t Выбор Choice)" 1; choice=$REPLY
    case $choice in 1|2) break ;; 3) [[ $ACTION == install ]] && break ;; esac
    warn "$(_t "Неизвестный пункт" "Unknown option"): $choice"
  done
  case $choice in
    1) RUSER=$cur; USER_KIND=current
       [[ $cur == root ]] && warn "$(_t "Раннер от root выполняет чужой код с полными правами — лучше выбрать или создать отдельного пользователя." "A runner as root executes untrusted code with full rights — better choose or create a dedicated user.")" ;;
    2) mapfile -t users < <(list_users)
       if ((${#users[@]})); then
         echo; echo "${B}$(_t "Существующие пользователи" "Existing users")${RS}:"; for i in "${!users[@]}"; do printf '  %2d) %s\n' $((i+1)) "${users[i]}"; done
         hint "$(_t "Номер из списка или имя пользователя." "A number from the list or a user name.")"
       fi
       while :; do
         ask "$(_t Пользователь User)" "${users[0]:-$DEFUSER}"; line=$REPLY
         [[ $line =~ ^[0-9]+$ && $line -ge 1 && $line -le ${#users[@]} ]] && line=${users[line-1]}
         if id "$line" >/dev/null 2>&1; then RUSER=$line; break; else warn "$(_t "Пользователь $line не найден" "User $line not found")"; fi
       done
       [[ $ACTION == install ]] && ask_user_password "$RUSER" ;;
    3) USER_KIND=new
       while :; do
         ask "$(_t "Имя нового пользователя" "New user name")" "$DEFUSER"; u=$REPLY
         [[ $u =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { warn "$(_t "Допустимо: строчные латинские буквы, цифры, _ и - (до 32 символов)" "Allowed: lowercase Latin letters, digits, _ and - (up to 32 characters)")"; continue; }
         id "$u" >/dev/null 2>&1 && { warn "$(_t "Пользователь $u уже существует — выберите «существующего» или другое имя" "User $u already exists — choose an existing user or another name")"; continue; }
         break
       done
       RUSER=$u
       ask_new_password "$RUSER"
       choose_rights ;;
  esac
}
# Пароль нового пользователя: дважды, скрыто; Enter — без пароля (вход только через sudo -u)
ask_new_password() {
  local p1 p2
  while :; do
    read -r -s -p "${B}›${RS} $(_t "Пароль для" "Password for") $1 ${D}($(_t "ввод скрыт, Enter — без пароля" "input hidden, Enter for no password"))${RS}: " p1; echo
    [[ -z $p1 ]] && return 0
    read -r -s -p "${B}›${RS} $(_t "Повторите пароль" "Repeat password"): " p2; echo
    [[ $p1 == "$p2" ]] && { export RUNNER_USER_PASSWORD=$p1; return 0; }
    warn "$(_t "Пароли не совпали" "Passwords do not match")"
  done
}
# Права нового пользователя (чекбоксы): docker / sudo / sudo без пароля
choose_rights() {
  local d=1 s=0 n=0 line t
  while :; do
    echo; echo "${B}$(_t "Права нового пользователя" "Rights of the new user")${RS} ${D}($(_t "номер — переключить, Enter — готово" "number — toggle, Enter — done"))${RS}"
    printf '  1) [%s] '"$(_t 'Группа docker — запуск контейнеров без sudo' 'docker group — run containers without sudo')"'\n' "$([[ $d == 1 ]] && echo x || echo ' ')"
    printf '  2) [%s] '"$(_t 'Администратор (группа sudo/wheel, команды sudo с паролем)' 'Administrator (sudo/wheel group, sudo with password)')"'\n' "$([[ $s == 1 ]] && echo x || echo ' ')"
    printf '  3) [%s] '"$(_t 'sudo без пароля (NOPASSWD) — нужно, если задачи ставят пакеты' 'passwordless sudo (NOPASSWD) — needed if jobs install packages')"'\n' "$([[ $n == 1 ]] && echo x || echo ' ')"
    read -r -p "${B}›${RS} $(_t Выбор Choice): " line; [[ -z ${line// /} ]] && break
    for t in $line; do case $t in 1) d=$((1-d)) ;; 2) s=$((1-s)) ;; 3) n=$((1-n)) ;; esac; done
  done
  NEW_GROUPS=""; [[ $d == 1 ]] && NEW_GROUPS="docker"
  NEW_SUDO=none; [[ $s == 1 ]] && NEW_SUDO=password; [[ $n == 1 ]] && NEW_SUDO=nopasswd
  return 0
}

# Шаг 2: способ установки, ПОЛЬЗОВАТЕЛЬ (с проверкой входа и паролем) и каталог -> COMMON_ARGS
step_place() {
  COMMON_ARGS=(); MODE=native
  header 2 "$(_t "Способ установки, пользователь, каталог" "Install mode, user, directory")"
  if [[ $ACTION == install ]]; then
    echo "${B}$(_t "Способ установки" "Install mode")${RS}"
    echo "  1) $(_t "Нативно (systemd-сервис)" "Native (systemd service)")"
    echo "  2) $(_t "В Docker-контейнере" "In a Docker container")"
    ask "$(_t Выбор Choice)" 1
    case $REPLY in 2) MODE=docker ;; *) MODE=native ;; esac
    COMMON_ARGS+=(--mode "$MODE"); echo
  fi
  step_user; COMMON_ARGS+=(--user "$RUSER")
  local home; home=$(getent passwd "$RUSER" | cut -d: -f6 || true); home=${home:-/home/$RUSER}; [[ $RUSER == root && -z $(getent passwd root) ]] && home=/root
  echo; echo "${B}$(_t "Каталог раннера" "Runner directory")${RS} ${D}($(_t "в Docker-режиме файлы лежат в подпапке docker" "in Docker mode the files are in the docker subfolder"))${RS}"
  echo "  1) $home/runner ($(_t "по умолчанию" "default"))"
  echo "  2) $home/git-runner/<$(_t имя name)>/$PLAT"
  echo "  3) $(_t "Свой путь" "Custom path")"
  DIRDESC="$home/runner"
  ask "$(_t Выбор Choice)" 1
  case $REPLY in
    2) ask_name "$(_t "Имя — строчная латиница, цифры, тире" "Name — lowercase Latin letters, digits, dashes")"; COMMON_ARGS+=(--folder "$REPLY"); DIRDESC="$home/git-runner/$REPLY/$PLAT" ;;
    3) ask_required "$(_t "Полный путь" "Full path")"; COMMON_ARGS+=(--dir "$REPLY"); DIRDESC=$REPLY ;;
  esac
  return 0
}

# Шаг 4: регистрация (токен вводится здесь, скрыто) -> REG_ARGS
step_register() {
  REG_ARGS=(); unset RUNNER_TOKEN
  header 4 "$(_t "Регистрация раннера и токен" "Runner registration and token")"
  case $SYS in
    1)
      hint "$(_t Токен Token): Settings → Actions → Runners → New self-hosted runner ($(_t "действует около часа" "valid for about an hour"))."
      ask_required "$(_t "URL репозитория или организации" "Repository or organization URL") (https://github.com/OWNER[/REPO])"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "$(_t Registration-токен "Registration token")"; export RUNNER_TOKEN=$REPLY
      ask "$(_t "Имя раннера" "Runner name")" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "$(_t "Метки через запятую (необязательно)" "Labels, comma-separated (optional)")"; [[ -n $REPLY ]] && REG_ARGS+=(--labels "$REPLY"); R_LABELS=$REPLY
      ask "$(_t "Одноразовый (ephemeral)?" "Ephemeral (one-off)?") (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--ephemeral)
      if [[ $MODE == docker ]]; then ask "$(_t "Пробросить docker.sock в контейнер (docker-задачи в workflow)?" "Pass docker.sock into the container (docker jobs in workflows)?") (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--docker-socket); fi ;;
    2)
      hint "$(_t Токен Token): Settings → CI/CD → Runners → New project runner (glrt-…)."
      ask "URL GitLab" "https://gitlab.com"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "$(_t Runner-токен "Runner token") (glrt-...)"; export RUNNER_TOKEN=$REPLY
      ask "$(_t "Имя раннера" "Runner name")" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "Executor (shell/docker)" shell; REG_ARGS+=(--executor "$REPLY")
      if [[ $REPLY == docker ]]; then ask "$(_t "Docker-образ по умолчанию" "Default Docker image")" alpine:latest; REG_ARGS+=(--image "$REPLY")
        if [[ $MODE == docker ]]; then ask "$(_t "Пробросить docker.sock в контейнер (без него executor docker не работает)?" "Pass docker.sock into the container (executor docker needs it)?") (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--docker-socket); fi
      fi ;;
    3)
      hint "$(_t Токен Token): Settings → Actions → Runners → Create new runner."
      ask_required "URL Gitea/Forgejo"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "$(_t Registration-токен "Registration token")"; export RUNNER_TOKEN=$REPLY
      ask "$(_t "Имя раннера" "Runner name")" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "$(_t Метки Labels) ($(_t "необязательно, напр." "optional, e.g.") ubuntu-latest:docker://node:20-bookworm)"; [[ -n $REPLY ]] && REG_ARGS+=(--labels "$REPLY"); R_LABELS=$REPLY
      if [[ $MODE == docker ]]; then ask "$(_t "Пробросить docker.sock в контейнер (docker-задачи в workflow)?" "Pass docker.sock into the container (docker jobs in workflows)?") (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--docker-socket); fi ;;
  esac
  return 0
}
step_remove_token() { unset RUNNER_TOKEN
  if [[ $SYS == 1 ]]; then header 3 "$(_t "Токен удаления" "Removal token")"; hint "Remove $(_t токен token): Settings → Actions → Runners → $(_t "ваш раннер" "your runner") → Remove."; ask_secret "$(_t "Remove-токен GitHub" "GitHub remove token")"; export RUNNER_TOKEN=$REPLY; fi; }

# Описание выбранного пользователя для сводки
user_desc() {
  local pw="$(_t "пароль не задан" "no password")"
  [[ -n ${RUNNER_USER_PASSWORD:-} ]] && { [[ $USER_KIND == new ]] && pw="$(_t "пароль задан" "password set")" || pw="$(_t "пароль задан, вход проверен" "password set, login verified")"; }
  case $USER_KIND in
    current)  echo "$(_t текущий current); $pw" ;;
    existing) echo "$(_t существующий existing); $pw" ;;
    new)      echo "$(_t "будет создан" "will be created"); $pw; docker: $([[ $NEW_GROUPS == *docker* ]] && echo "$(_t да yes)" || echo "$(_t нет no)"); sudo: $(case $NEW_SUDO in none) _t нет no ;; password) _t "с паролем" "with password" ;; nopasswd) _t "без пароля" "passwordless" ;; esac)" ;;
  esac
}
# Шаг 5: сводка и подтверждение
row() { printf '  %s%s%s %s\n' "$D" "$(pad "$1" 14)" "$RS" "$2"; }
summary() {
  header 5 "$(_t "Проверьте параметры" "Review the settings")"
  local lbl=("" "GitHub Actions" "GitLab Runner" "Gitea / Forgejo")
  case $ACTION in
    prepare) row "$(_t Действие Action)" "$(_t "Подготовка окружения" "Environment preparation")"; row "$(_t Инструменты Tools)" "$(tools_summary)" ;;
    remove)  row "$(_t Действие Action)" "$(_t "Удаление раннера" "Remove runner") ${lbl[SYS]}"; row "$(_t Пользователь User)" "$RUSER"; row "$(_t Каталог Directory)" "$DIRDESC"
             [[ $SYS == 1 ]] && row "$(_t Токен Token)" "$(_t "введён (${#RUNNER_TOKEN} симв., скрыт)" "entered (${#RUNNER_TOKEN} chars, hidden)")" ;;
    install) row "$(_t Площадка Platform)" "${lbl[SYS]}"; row "$(_t Способ Mode)" "$([[ $MODE == docker ]] && echo Docker || _t 'нативно (systemd)' 'native (systemd)')"
             row "$(_t Пользователь User)" "$RUSER  ($(user_desc))"
             row "$(_t Каталог Directory)" "$DIRDESC"; row "$(_t Инструменты Tools)" "$(tools_summary)"
             row "URL" "$R_URL"; row "$(_t Токен Token)" "$(_t "введён (${#RUNNER_TOKEN} симв., скрыт)" "entered (${#RUNNER_TOKEN} chars, hidden)")"; row "$(_t "Имя раннера" "Runner name")" "$R_NAME"
             [[ -n ${R_LABELS:-} ]] && row "$(_t Метки Labels)" "$R_LABELS" ;;
  esac
  echo; hr
}

# ───────────────────────── основной сценарий ─────────────────────────
place_args() { PLACE=(); local i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --user|--dir|--folder) PLACE+=("${ARGS[i]}" "${ARGS[i+1]}") ;; esac; done; }
set_folder() { local new=() i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --dir|--folder) i=$((i+1)) ;; *) new+=("${ARGS[i]}") ;; esac; done
  ARGS=("${new[@]}" --folder "$1"); }
stage() { echo; printf '%s━━ %s ━━%s\n' "$B$GR" "$*" "$RS"; }

R_URL=; R_NAME=; R_LABELS=
step_platform
case $ACTION in
  prepare) choose_env ;;
  remove) step_place; [[ $SYS == 1 ]] && step_remove_token ;;
  install) step_place; choose_env; step_register ;;
esac

# Сводка: можно запустить, исправить любой шаг или отменить
while :; do
  summary
  hint "$(_t "Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен/регистрация · 1 — начать заново · 0 — отмена" "Enter — run · 2 — user/directory · 3 — tools · 4 — token/registration · 1 — start over · 0 — cancel")"
  ask "$(_t Выбор Choice)" "$(_t запустить run)"
  case $REPLY in
    запустить|run|y|Y|д|Д|"") break ;;
    0) echo "$(_t Отменено Cancelled)."; exit 0 ;;
    1) exec "$0" ;;
    2) [[ $ACTION == prepare ]] || step_place ;;
    3) [[ $ACTION == remove ]] || choose_env ;;
    4) if [[ $ACTION == install ]]; then step_register; elif [[ $ACTION == remove ]]; then step_remove_token; fi ;;
  esac
done

if [[ $ACTION == prepare ]]; then stage "$(_t "Подготовка окружения" "Environment preparation")"; exec "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"; fi
if [[ $ACTION == remove ]]; then
  recheck_names "${COMMON_ARGS[@]}"; stage "$(_t "Удаление раннера" "Removing the runner")"
  exec "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}"
fi

ARGS=("${COMMON_ARGS[@]}" "${REG_ARGS[@]}")
if [[ $USER_KIND == new ]]; then
  stage "$(_t "Создание пользователя" "Creating user") $RUSER"
  "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || die "$(_t "Не удалось создать пользователя" "Could not create user") $RUSER"
fi
stage "$(_t "Шаг 1 из 2 · Подготовка окружения" "Step 1 of 2 · Environment preparation")"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"

while :; do
  recheck_names "${ARGS[@]}"
  stage "$(_t "Шаг 2 из 2 · Установка раннера" "Step 2 of 2 · Installing the runner")"
  rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
  [[ $rc -eq 0 ]] && { stage "$(_t Готово Done)"; exit 0; }
  if [[ $rc -eq 4 ]]; then echo; warn "$(_t "Включён systemd для WSL. Выполните в Windows: wsl --shutdown, затем снова откройте дистрибутив и запустите меню." "systemd was enabled for WSL. In Windows run: wsl --shutdown, then reopen the distribution and start the menu again.")"; exit 4; fi
  [[ $rc -eq 3 ]] || exit "$rc"
  echo; warn "$(_t "Такой раннер (имя + площадка) уже существует. Что делаем?" "A runner with this name and platform already exists. What now?")"
  echo "  1) $(_t "Выбрать другое имя" "Choose another name")"
  echo "  2) $(_t "Удалить текущий раннер и установить заново" "Remove the current runner and reinstall")"
  echo "  0) $(_t Выход Exit)"
  ask_required "$(_t Выбор Choice)"
  case $REPLY in
    1) ask_name "$(_t "Новое имя — строчная латиница, цифры, тире" "New name — lowercase Latin letters, digits, dashes")"; set_folder "$REPLY" ;;
    2) place_args; recheck_names "${PLACE[@]}"; RT=${RUNNER_TOKEN}
       if [[ $SYS == 1 ]]; then ask_secret "$(_t "Remove-токен GitHub для удаления текущего раннера" "GitHub remove token to delete the current runner")"; RT=$REPLY; fi
       RUNNER_TOKEN=$RT "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "$(_t "Не удалось удалить текущий раннер" "Could not remove the current runner")" ;;
    *) exit 1 ;;
  esac
done
