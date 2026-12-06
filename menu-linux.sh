#!/usr/bin/env bash
# Интерактивное меню: выбор системы CI, запрос параметров и запуск нужного скрипта.
# Использование: sudo ./menu-linux.sh
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/linux   # скрипты лежат в linux/ рядом с этим меню
source "$DIR/common.sh"
require_root

ask() { # ask "Вопрос" [значение_по_умолчанию] -> REPLY
  local p=$1 d=${2:-}
  read -r -p "$p${d:+ [$d]}: " REPLY; REPLY=${REPLY:-$d}
}
ask_required() { while :; do ask "$@"; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }
# Имя раннера: только строчная кириллица, цифры и тире
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
ask_name() {
  local prompt=$1 buf="" c
  while :; do
    if [[ -t 0 ]]; then
      printf '%s: ' "$prompt" >&2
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
ask_secret_opt() { read -r -s -p "$1: " REPLY; echo; }   # скрытый ввод, можно пустое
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
ask_secret() { while :; do read -r -s -p "$1: " REPLY; echo; [[ -n $REPLY ]] && return; warn "Поле обязательно"; done; }


# Режим установки, пользователь и каталог -> COMMON_ARGS
choose_placement() { # $1: github|gitlab|gitea, $2: пользователь по умолчанию, $3: remove|install
  local plat=$1 defuser=$2 action=${3:-install}
  COMMON_ARGS=()
  if [[ $action == install ]]; then
    echo "Способ установки:  1) Нативно (systemd-сервис)  2) В Docker-контейнере"
    ask "Выбор" 1
    case $REPLY in 1) COMMON_ARGS+=(--mode native) ;; 2) COMMON_ARGS+=(--mode docker) ;; *) die "Неизвестный пункт" ;; esac
  fi
  ask "Пользователь, от которого ставится раннер (создастся, если нет)" "$defuser"; COMMON_ARGS+=(--user "$REPLY")
  local u=$REPLY home
  [[ $action == install ]] && ask_user_password "$u"
   home=$(getent passwd "$u" | cut -d: -f6 || true); home=${home:-/home/$u}
  echo "Каталог раннера (в Docker-режиме файлы лежат в подпапке docker):"
  echo "  1) $home/runner (по умолчанию)"
  echo "  2) $home/git-runner/<имя>/$plat"
  echo "  3) Свой путь"
  ask "Выбор" 1
  case $REPLY in
    1) ;;
    2) ask_name "Имя — строчная кириллица, цифры, тире (git-runner/<имя>/$plat)"; COMMON_ARGS+=(--folder "$REPLY") ;;
    3) ask_required "Полный путь"; COMMON_ARGS+=(--dir "$REPLY") ;;
    *) die "Неизвестный пункт" ;;
  esac
}

# Повторная проверка: каждое имя после --folder должно соответствовать правилу, иначе не продолжаем
recheck_names() { local i j; for ((i=1; i<=$#; i++)); do
  if [[ ${!i} == --folder ]]; then j=$((i+1)); validate_name "${!j:-}" || die "Имя раннера не прошло проверку — установка/удаление отменены"; fi
done; }
# Выбор набора инструментов -> ENV_ARGS
# Чекбоксы стеков. Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты: нажатие отмечает/снимает все; сам он отмечен, только когда отмечены все.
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
declare -A SEL=()
all_selected() { local k; for k in "${STACK_KEYS[@]}"; do [[ ${SEL[$k]:-0} -eq 1 ]] || return 1; done; }
set_all() { local k; for k in "${STACK_KEYS[@]}"; do SEL[$k]=$1; done; }

choose_env() {
  local i k mark line n
  set_all 1                                   # по умолчанию отмечено всё (Full package)
  while :; do
    echo
    echo "Набор инструментов (номер — переключить, несколько через пробел; Enter — продолжить):"
    echo "  [x] (заблокировано) Базовая группа: подготовка окружения (git, jq, сборка, Python…) и установка раннера"
    all_selected && mark=x || mark=' '
    echo "   0) [$mark] Full package (все остальные пункты)"
    for i in "${!STACK_KEYS[@]}"; do
      k=${STACK_KEYS[i]}; [[ ${SEL[$k]} -eq 1 ]] && mark=x || mark=' '
      printf '  %2d) [%s] %s\n' $((i+1)) "$mark" "${STACK_LABEL[$k]}"
    done
    read -r -p "Выбор: " line; line=${line//,/ }
    [[ -z ${line// /} ]] && break
    for n in $line; do
      if [[ $n == 0 ]]; then all_selected && set_all 0 || set_all 1
      elif [[ $n =~ ^[0-9]+$ && $n -le ${#STACK_KEYS[@]} ]]; then
        k=${STACK_KEYS[n-1]}; SEL[$k]=$(( 1 - SEL[$k] ))
      elif [[ $n == b || $n == B ]]; then warn "Базовую группу снять нельзя"
      else warn "Неизвестный пункт: $n"; fi
    done
  done
  ENV_ARGS=()
  if all_selected; then ENV_ARGS=(--full)
  else for k in "${STACK_KEYS[@]}"; do if [[ ${SEL[$k]} -eq 1 ]]; then ENV_ARGS+=("--$k"); fi; done; fi
  return 0
}

echo "=== Настройка раннера (Linux) ==="
echo "Куда подключаем раннер?"
echo "  1) GitHub Actions"
echo "  2) GitLab Runner"
echo "  3) Gitea / Forgejo"
echo "  4) Только подготовить окружение (git, jq, Docker)"
echo "  5) Удалить раннер"
echo "  0) Выход"
ask_required "Выбор"; SYS=$REPLY

case $SYS in
  0) exit 0 ;;
  4)
    choose_env; exec "$DIR/prepare-env.sh" "${ENV_ARGS[@]}" ;;
  1|2|3|5) ;;
  *) die "Неизвестный пункт: $SYS" ;;
esac

if [[ $SYS == 5 ]]; then
  echo "Какой раннер удалить?  1) GitHub  2) GitLab  3) Gitea"
  ask_required "Выбор"
  case $REPLY in
    1) choose_placement github runner remove; ask_secret "Remove-токен GitHub"; export RUNNER_TOKEN=$REPLY
       recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/github-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    2) choose_placement gitlab gitlab-runner remove; recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/gitlab-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    3) choose_placement gitea act_runner remove; recheck_names "${COMMON_ARGS[@]}"; exec "$DIR/gitea-runner.sh" remove "${COMMON_ARGS[@]}" ;;
    *) die "Неизвестный пункт" ;;
  esac
fi

# Базовая группа заблокирована: окружение готовится всегда (выбор стеков — в чекбоксах)
choose_env; "$DIR/prepare-env.sh" "${ENV_ARGS[@]}"

ARGS=()
case $SYS in
  1)
    choose_placement github runner; ARGS+=("${COMMON_ARGS[@]}")
    ask_required "URL репозитория или организации (https://github.com/OWNER[/REPO])"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки через запятую (необязательно)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    ask "Одноразовый (ephemeral)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ARGS+=(--ephemeral)
    if [[ " ${ARGS[*]} " == *" docker "* ]]; then
      ask "Пробросить docker.sock в контейнер (для docker-задач в workflow)? (y/N)" n; [[ $REPLY =~ ^[yYдД] ]] && ARGS+=(--docker-socket)
    fi
    SCRIPT=github-runner.sh ;;
  2)
    choose_placement gitlab gitlab-runner; ARGS+=("${COMMON_ARGS[@]}")
    ask "URL GitLab" "https://gitlab.com"; ARGS+=(--url "$REPLY")
    ask_secret "Runner-токен (glrt-...)"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Executor (shell/docker)" shell; ARGS+=(--executor "$REPLY")
    if [[ $REPLY == docker ]]; then ask "Docker-образ по умолчанию" alpine:latest; ARGS+=(--image "$REPLY"); fi
    SCRIPT=gitlab-runner.sh ;;
  3)
    choose_placement gitea act_runner; ARGS+=("${COMMON_ARGS[@]}")
    ask_required "URL Gitea/Forgejo"; ARGS+=(--url "$REPLY")
    ask_secret "Registration-токен"; export RUNNER_TOKEN=$REPLY
    ask "Имя раннера" "$(hostname)"; ARGS+=(--name "$REPLY")
    ask "Метки (необязательно, напр. ubuntu-latest:docker://node:20-bookworm)"; [[ -n $REPLY ]] && ARGS+=(--labels "$REPLY")
    SCRIPT=gitea-runner.sh ;;
esac

# Оставить только --user/--dir/--folder (параметры размещения)
place_args() { PLACE=(); local i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --user|--dir|--folder) PLACE+=("${ARGS[i]}" "${ARGS[i+1]}") ;; esac; done; }
# Заменить размещение на --folder NAME
set_folder() { local new=() i; for ((i=0; i<${#ARGS[@]}; i++)); do
  case ${ARGS[i]} in --dir|--folder) i=$((i+1)) ;; *) new+=("${ARGS[i]}") ;; esac; done
  ARGS=("${new[@]}" --folder "$1"); }

while :; do
  recheck_names "${ARGS[@]}"
  log "Запускаю: $SCRIPT install ${ARGS[*]}"
  rc=0; "$DIR/$SCRIPT" install "${ARGS[@]}" || rc=$?
  [[ $rc -eq 0 ]] && exit 0
  [[ $rc -eq 3 ]] || exit "$rc"
  echo "Такой раннер (имя + площадка) уже существует. Что делаем?"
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
