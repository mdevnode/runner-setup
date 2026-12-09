#!/usr/bin/env bash
# Интерактивное меню-мастер: площадка → пользователь → инструменты → регистрация → запуск.
# Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются только после подтверждения.
# Использование: sudo ./menu-linux.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/linux   # скрипты лежат в linux/ рядом с этим меню
source "$DIR/common.sh"
require_root

# ───────────────────────── оформление ─────────────────────────
COLS=$(tput cols 2>/dev/null || echo 80); ((COLS > 100)) && COLS=100; ((COLS < 60)) && COLS=60
if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; CY=$'\e[36m'; GR=$'\e[32m'; YE=$'\e[33m'; RS=$'\e[0m'; else B=; D=; CY=; GR=; YE=; RS=; fi
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
pad() { local s=$1 w=$2; ((${#s} > w)) && s="${s:0:w-1}…"; printf '%s%*s' "$s" $((w - ${#s})) ''; }
cls() { [[ -t 1 ]] && printf '\e[H\e[2J\e[3J'; return 0; }
STEPS=("Площадка" "Пользователь" "Инструменты" "Токен" "Запуск")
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
pause() { [[ -t 0 ]] && read -r -s -n1 -p "${D}Нажмите любую клавишу…${RS}" _ && echo; return 0; }

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "${B}›${RS} $p${d:+ ${D}[$d]${RS}}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }
ask_secret() { while :; do read -r -s -p "${B}›${RS} $1 ${D}(ввод скрыт)${RS}: " REPLY; echo; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }
# Имя раннера: только строчная кириллица, цифры и тире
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
    warn "Имя не может быть пустым: допустимы строчные кириллические буквы, цифры и тире"
  done
}
ask_secret_opt() { read -r -s -p "${B}›${RS} $1: " REPLY; echo; }   # скрытый ввод, можно пустое
# Пароль пользователя (необязателен): вводится скрыто, передаётся скрипту через RUNNER_USER_PASSWORD (не аргументом);
# для существующего пользователя пароль проверяется сразу, с тремя попытками.
ask_user_password() { # $1 пользователь
  local u=$1 i
  unset RUNNER_USER_PASSWORD
  for i in 1 2 3; do
    ask_secret_opt "Пароль пользователя $u (Enter — пропустить: тогда проверка входа только через sudo -u)"
    [[ -z $REPLY ]] && return 0
    if ! id "$u" >/dev/null 2>&1; then export RUNNER_USER_PASSWORD=$REPLY; log "Пользователь будет создан с этим паролем"; return 0; fi
    USER_PASSWORD=$REPLY
    if check_password "$u"; then export RUNNER_USER_PASSWORD=$REPLY; log "Вход пользователя $u проверен"; USER_PASSWORD=""; return 0; fi
    USER_PASSWORD=""; warn "Неверный пароль (попытка $i из 3)"
  done
  die "Не удалось войти от имени $u"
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

# ───────────────────────── инструменты: группы ─────────────────────────
# Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты; он отмечен, только когда отмечены все.
declare -A SEL=()
GROUP_NAMES=("Языки и рантаймы" "Сборка и компиляторы" "Контейнеры и облако" "Базы и сервисы" "Android и мобильные" "Браузеры и тесты" "Установщики" "Безопасность" "Инструменты")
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
    header 3 "Инструменты · ${GROUP_NAMES[g]}"
    group_count "$g"; m=$(group_mark "$g")
    printf '  %s[%s]%s Все в группе (%d/%d)   %s«a» — отметить/снять все%s\n\n' "$B" "$m" "$RS" "$GN" "$GT" "$D" "$RS"
    for ((i = 0; i < ${#keys[@]}; i += (two ? 2 : 1))); do
      line=""
      for ((n = i; n < i + 1 + two && n < ${#keys[@]}; n++)); do
        k=${keys[n]}; [[ ${SEL[$k]} -eq 1 ]] && m="${GR}x${RS}" || m=' '
        line+="$(printf '  %2d) [%s] ' $((n + 1)) "$m")$(pad "${STACK_LABEL[$k]}" $((colw - 10)))"
      done
      echo "$line"
    done
    echo; hr
    hint "Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам"
    read -r -p "${B}›${RS} Выбор: " line; line=${line//,/ }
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
    header 3 "Набор инструментов"
    printf '  %s[x]%s %sБазовая группа%s — git, jq, сборка, Python, установка раннера %s(заблокирована)%s\n' "$D" "$RS" "$B" "$RS" "$D" "$RS"
    all_selected && mark=x || mark=' '
    printf '  %s 0) [%s] Full package%s — все группы целиком  %s(выбрано %d из %d)%s\n\n' "$B" "$mark" "$RS" "$D" "$(selected_count)" "$total" "$RS"
    for g in "${!GROUP_NAMES[@]}"; do
      group_count "$g"; mark=$(group_mark "$g")
      printf '  %2d) [%s] %s %s(%d/%d)%s\n' $((g + 1)) "$mark" "$(pad "${GROUP_NAMES[g]}" 26)" "$D" "$GN" "$GT" "$RS"
    done
    echo; hr
    hint "N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить"
    [[ -n $msg ]] && { warn "$msg"; msg=""; }
    read -r -p "${B}›${RS} Выбор: " line; line=${line//,/ }
    [[ -z ${line// /} ]] && break
    for n in $line; do
      if [[ $n == 0 ]]; then all_selected && set_all 0 || set_all 1
      elif [[ $n =~ ^[tTтТ]([0-9]+)$ && ${BASH_REMATCH[1]} -ge 1 && ${BASH_REMATCH[1]} -le ${#GROUP_NAMES[@]} ]]; then group_toggle $((BASH_REMATCH[1] - 1))
      elif [[ $n =~ ^[0-9]+$ && $n -ge 1 && $n -le ${#GROUP_NAMES[@]} ]]; then group_screen $((n - 1))
      elif [[ $n == b || $n == B ]]; then msg="Базовую группу снять нельзя"
      else msg="Неизвестный пункт: $n"; fi
    done
  done
  ENV_ARGS=(); local k
  if all_selected; then ENV_ARGS=(--full)
  else for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]} -eq 1 ]] && ENV_ARGS+=("--$k"); done; fi
  return 0
}
tools_summary() { if all_selected; then echo "Full package (все $(selected_count) пунктов) + базовая группа"; else echo "выбрано $(selected_count) из ${#STACK_KEYS[@]} + базовая группа"; fi; }

# ───────────────────────── шаги мастера ─────────────────────────
# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "Имя раннера не прошло проверку — установка/удаление отменены"; fi
done; }

# Шаг 1: площадка и действие
step_platform() {
  header 1 "Куда подключаем раннер?"
  if is_wsl; then
    printf '  %sWSL обнаружен%s (%s). systemd: %s\n\n' "$YE" "$RS" "${WSL_DISTRO_NAME:-?}" "$(has_systemd && echo включён || echo "выключен — для нативного режима будет предложено включить")"
  fi
  echo "  1) GitHub Actions"
  echo "  2) GitLab Runner"
  echo "  3) Gitea / Forgejo"
  echo "  4) Только подготовить окружение (без раннера)"
  echo "  5) Удалить раннер"
  echo "  0) Выход"
  echo; hr
  while :; do
    ask_required "Выбор"; SYS=$REPLY
    case $SYS in 0) exit 0 ;; 1|2|3|4) break ;; 5) break ;; *) warn "Неизвестный пункт: $SYS" ;; esac
  done
  ACTION=install
  if [[ $SYS == 5 ]]; then
    ACTION=remove
    echo; echo "Какой раннер удалить?  1) GitHub  2) GitLab  3) Gitea"
    while :; do ask_required "Выбор"; case $REPLY in 1|2|3) SYS=$REPLY; break ;; *) warn "Неизвестный пункт" ;; esac; done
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
  echo "${B}Пользователь${RS}, от которого будет работать раннер"
  echo "  1) Текущий пользователь: ${B}$cur${RS}$([[ $cur == root ]] && echo " ${YE}(root — не рекомендуется)${RS}")"
  echo "  2) Выбрать существующего"
  [[ $ACTION == install ]] && echo "  3) Создать нового с нужными правами"
  while :; do
    ask "Выбор" 1; choice=$REPLY
    case $choice in 1|2) break ;; 3) [[ $ACTION == install ]] && break ;; esac
    warn "Неизвестный пункт: $choice"
  done
  case $choice in
    1) RUSER=$cur; USER_KIND=current
       [[ $cur == root ]] && warn "Раннер от root выполняет чужой код с полными правами — лучше выбрать или создать отдельного пользователя." ;;
    2) mapfile -t users < <(list_users)
       if ((${#users[@]})); then
         echo; echo "${B}Существующие пользователи${RS}:"; for i in "${!users[@]}"; do printf '  %2d) %s\n' $((i+1)) "${users[i]}"; done
         hint "Номер из списка или имя пользователя."
       fi
       while :; do
         ask "Пользователь" "${users[0]:-$DEFUSER}"; line=$REPLY
         [[ $line =~ ^[0-9]+$ && $line -ge 1 && $line -le ${#users[@]} ]] && line=${users[line-1]}
         if id "$line" >/dev/null 2>&1; then RUSER=$line; break; else warn "Пользователь $line не найден"; fi
       done
       [[ $ACTION == install ]] && ask_user_password "$RUSER" ;;
    3) USER_KIND=new
       while :; do
         ask "Имя нового пользователя" "$DEFUSER"; u=$REPLY
         [[ $u =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { warn "Допустимо: строчные латинские буквы, цифры, _ и - (до 32 символов)"; continue; }
         id "$u" >/dev/null 2>&1 && { warn "Пользователь $u уже существует — выберите «существующего» или другое имя"; continue; }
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
    read -r -s -p "${B}›${RS} Пароль для $1 ${D}(ввод скрыт, Enter — без пароля)${RS}: " p1; echo
    [[ -z $p1 ]] && return 0
    read -r -s -p "${B}›${RS} Повторите пароль: " p2; echo
    [[ $p1 == "$p2" ]] && { export RUNNER_USER_PASSWORD=$p1; return 0; }
    warn "Пароли не совпали"
  done
}
# Права нового пользователя (чекбоксы): docker / sudo / sudo без пароля
choose_rights() {
  local d=1 s=0 n=0 line t
  while :; do
    echo; echo "${B}Права нового пользователя${RS} ${D}(номер — переключить, Enter — готово)${RS}"
    printf '  1) [%s] Группа docker — запуск контейнеров без sudo\n' "$([[ $d == 1 ]] && echo x || echo ' ')"
    printf '  2) [%s] Администратор (группа sudo/wheel, команды sudo с паролем)\n' "$([[ $s == 1 ]] && echo x || echo ' ')"
    printf '  3) [%s] sudo без пароля (NOPASSWD) — нужно, если задачи ставят пакеты\n' "$([[ $n == 1 ]] && echo x || echo ' ')"
    read -r -p "${B}›${RS} Выбор: " line; [[ -z ${line// /} ]] && break
    for t in $line; do case $t in 1) d=$((1-d)) ;; 2) s=$((1-s)) ;; 3) n=$((1-n)) ;; esac; done
  done
  NEW_GROUPS=""; [[ $d == 1 ]] && NEW_GROUPS="docker"
  NEW_SUDO=none; [[ $s == 1 ]] && NEW_SUDO=password; [[ $n == 1 ]] && NEW_SUDO=nopasswd
  return 0
}

# Шаг 2: способ установки, ПОЛЬЗОВАТЕЛЬ (с проверкой входа и паролем) и каталог -> COMMON_ARGS
step_place() {
  COMMON_ARGS=(); MODE=native
  header 2 "Способ установки, пользователь, каталог"
  if [[ $ACTION == install ]]; then
    echo "${B}Способ установки${RS}"
    echo "  1) Нативно (systemd-сервис)"
    echo "  2) В Docker-контейнере"
    ask "Выбор" 1
    case $REPLY in 2) MODE=docker ;; *) MODE=native ;; esac
    COMMON_ARGS+=(--mode "$MODE"); echo
  fi
  step_user; COMMON_ARGS+=(--user "$RUSER")
  local home; home=$(getent passwd "$RUSER" | cut -d: -f6 || true); home=${home:-/home/$RUSER}; [[ $RUSER == root && -z $(getent passwd root) ]] && home=/root
  echo; echo "${B}Каталог раннера${RS} ${D}(в Docker-режиме файлы лежат в подпапке docker)${RS}"
  echo "  1) $home/runner (по умолчанию)"
  echo "  2) $home/git-runner/<имя>/$PLAT"
  echo "  3) Свой путь"
  DIRDESC="$home/runner"
  ask "Выбор" 1
  case $REPLY in
    2) ask_name "Имя — строчная кириллица, цифры, тире"; COMMON_ARGS+=(--folder "$REPLY"); DIRDESC="$home/git-runner/$REPLY/$PLAT" ;;
    3) ask_required "Полный путь"; COMMON_ARGS+=(--dir "$REPLY"); DIRDESC=$REPLY ;;
  esac
  return 0
}

# Шаг 4: регистрация (токен вводится здесь, скрыто) -> REG_ARGS
step_register() {
  REG_ARGS=(); unset RUNNER_TOKEN
  header 4 "Регистрация раннера и токен"
  case $SYS in
    1)
      hint "Токен: Settings → Actions → Runners → New self-hosted runner (действует около часа)."
      ask_required "URL репозитория или организации (https://github.com/OWNER[/REPO])"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
      ask "Имя раннера" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "Метки через запятую (необязательно)"; [[ -n $REPLY ]] && REG_ARGS+=(--labels "$REPLY"); R_LABELS=$REPLY
      ask "Одноразовый (ephemeral)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--ephemeral)
      if [[ $MODE == docker ]]; then ask "Пробросить docker.sock в контейнер (docker-задачи в workflow)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && REG_ARGS+=(--docker-socket); fi ;;
    2)
      hint "Токен: Settings → CI/CD → Runners → New project runner (glrt-…)."
      ask "URL GitLab" "https://gitlab.com"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "Runner-токен (glrt-...)"; export RUNNER_TOKEN=$REPLY
      ask "Имя раннера" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "Executor (shell/docker)" shell; REG_ARGS+=(--executor "$REPLY")
      if [[ $REPLY == docker ]]; then ask "Docker-образ по умолчанию" alpine:latest; REG_ARGS+=(--image "$REPLY"); fi ;;
    3)
      hint "Токен: Settings → Actions → Runners → Create new runner."
      ask_required "URL Gitea/Forgejo"; REG_ARGS+=(--url "$REPLY"); R_URL=$REPLY
      ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
      ask "Имя раннера" "$(hostname)"; REG_ARGS+=(--name "$REPLY"); R_NAME=$REPLY
      ask "Метки (необязательно, напр. ubuntu-latest:docker://node:20-bookworm)"; [[ -n $REPLY ]] && REG_ARGS+=(--labels "$REPLY"); R_LABELS=$REPLY ;;
  esac
  return 0
}
step_remove_token() { unset RUNNER_TOKEN
  if [[ $SYS == 1 ]]; then header 3 "Токен удаления"; hint "Remove-токен: Settings → Actions → Runners → ваш раннер → Remove."; ask_secret "Remove-токен GitHub"; export RUNNER_TOKEN=$REPLY; fi; }

# Описание выбранного пользователя для сводки
user_desc() {
  local pw="пароль не задан"
  [[ -n ${RUNNER_USER_PASSWORD:-} ]] && { [[ $USER_KIND == new ]] && pw="пароль задан" || pw="пароль задан, вход проверен"; }
  case $USER_KIND in
    current)  echo "текущий; $pw" ;;
    existing) echo "существующий; $pw" ;;
    new)      echo "будет создан; $pw; docker: $([[ $NEW_GROUPS == *docker* ]] && echo да || echo нет); sudo: $(case $NEW_SUDO in none) echo нет ;; password) echo с паролем ;; nopasswd) echo без пароля ;; esac)" ;;
  esac
}
# Шаг 5: сводка и подтверждение
row() { printf '  %s%s%s %s\n' "$D" "$(pad "$1" 14)" "$RS" "$2"; }
summary() {
  header 5 "Проверьте параметры"
  local lbl=("" "GitHub Actions" "GitLab Runner" "Gitea / Forgejo")
  case $ACTION in
    prepare) row "Действие" "Подготовка окружения"; row "Инструменты" "$(tools_summary)" ;;
    remove)  row "Действие" "Удаление раннера ${lbl[SYS]}"; row "Пользователь" "$RUSER"; row "Каталог" "$DIRDESC"
             [[ $SYS == 1 ]] && row "Токен" "введён (${#RUNNER_TOKEN} симв., скрыт)" ;;
    install) row "Площадка" "${lbl[SYS]}"; row "Способ" "$([[ $MODE == docker ]] && echo Docker || echo 'нативно (systemd)')"
             row "Пользователь" "$RUSER  ($(user_desc))"
             row "Каталог" "$DIRDESC"; row "Инструменты" "$(tools_summary)"
             row "URL" "$R_URL"; row "Токен" "введён (${#RUNNER_TOKEN} симв., скрыт)"; row "Имя раннера" "$R_NAME"
             [[ -n ${R_LABELS:-} ]] && row "Метки" "$R_LABELS" ;;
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
  hint "Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен/регистрация · 1 — начать заново · 0 — отмена"
  ask "Выбор" "запустить"
  case $REPLY in
    запустить|y|Y|д|Д|"") break ;;
    0) echo "Отменено."; exit 0 ;;
    1) exec "$0" ;;
    2) [[ $ACTION == prepare ]] || step_place ;;
    3) [[ $ACTION == remove ]] || choose_env ;;
    4) if [[ $ACTION == install ]]; then step_register; elif [[ $ACTION == remove ]]; then step_remove_token; fi ;;
  esac
done

if [[ $ACTION == prepare ]]; then stage "Подготовка окружения"; exec "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"; fi
if [[ $ACTION == remove ]]; then
  recheck_names "${COMMON_ARGS[@]}"; stage "Удаление раннера"
  exec "$DIR/$SCRIPT" remove "${COMMON_ARGS[@]}"
fi

ARGS=("${COMMON_ARGS[@]}" "${REG_ARGS[@]}")
if [[ $USER_KIND == new ]]; then
  stage "Создание пользователя $RUSER"
  "$DIR/create-user.sh" --user "$RUSER" ${NEW_GROUPS:+--groups "$NEW_GROUPS"} --sudo "$NEW_SUDO" || die "Не удалось создать пользователя $RUSER"
fi
stage "Шаг 1 из 2 · Подготовка окружения"; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"

while :; do
  recheck_names "${ARGS[@]}"
  stage "Шаг 2 из 2 · Установка раннера"
  rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
  [[ $rc -eq 0 ]] && { stage "Готово"; exit 0; }
  if [[ $rc -eq 4 ]]; then echo; warn "Включён systemd для WSL. Выполните в Windows: wsl --shutdown, затем снова откройте дистрибутив и запустите меню."; exit 4; fi
  [[ $rc -eq 3 ]] || exit "$rc"
  echo; warn "Такой раннер (имя + площадка) уже существует. Что делаем?"
  echo "  1) Выбрать другое имя"
  echo "  2) Удалить текущий раннер и установить заново"
  echo "  0) Выход"
  ask_required "Выбор"
  case $REPLY in
    1) ask_name "Новое имя — строчная кириллица, цифры, тире"; set_folder "$REPLY" ;;
    2) place_args; recheck_names "${PLACE[@]}"; RT=${RUNNER_TOKEN}
       if [[ $SYS == 1 ]]; then ask_secret "Remove-токен GitHub для удаления текущего раннера"; RT=$REPLY; fi
       RUNNER_TOKEN=$RT "$DIR/$SCRIPT" remove "${PLACE[@]}" || die "Не удалось удалить текущий раннер" ;;
    *) exit 1 ;;
  esac
done
