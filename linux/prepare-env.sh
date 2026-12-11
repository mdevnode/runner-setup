#!/usr/bin/env bash
# Подготовка Linux-хоста к работе раннера.
# Использование: sudo ./prepare-env.sh [--full] [--docker] [--node] [--python] [--go] [--java] [--dotnet] [--rust] [--cloud] [--installers]
#                         [--ruby] [--php] [--terraform] [--aws] [--azure] [--android] [--chrome] [--firefox]
#                         [--gh] [--utils] [--llvm] [--gradle] [--pwsh] [--webdrivers] [--podman] [--packer] [--gcloud] [--ndk]
#   (без флагов) базовый набор: git, git-lfs, curl, jq, сборочные инструменты, cmake, python3+pip+venv
#   --full       всё перечисленное ниже
#   --accept-licenses  автоматически принимать условия лицензий сторонних компаний (Android SDK, Chrome, Edge, Miniconda,
#                CodeQL, MongoDB, zypper). Без флага установка спрашивает на каждом таком шаге; без терминала —
#                условия отклоняются, компонент пропускается. Строка «Лицензия …: принята/отклонена» печатается всегда.
#   --docker     Docker Engine + compose + buildx
#   --node       Node.js LTS (+ npm, corepack)
#   --go         последний Go
#   --java       OpenJDK 17 + Maven
#   --dotnet     .NET SDK (LTS)
#   --rust       Rust (rustup, stable) — глобально в /usr/local
#   --cloud      kubectl + Helm
#   --ruby / --php (+composer) / --terraform / --aws (CLI v2) / --azure (CLI)
#   --android    Android SDK (cmdline-tools, platform-tools, build-tools 34, platform 34; ставит JDK при необходимости), x86_64
#   --chrome / --firefox  браузеры (Chrome: x86_64, иначе Chromium; Firefox — архив Mozilla)
#   --installers инструменты создания пакетов: dpkg-deb (dpkg-dev, fakeroot) для .deb и appimagetool для AppImage
#   --gh GitHub CLI | --utils yq, shellcheck, zstd, xvfb, rpm, autotools, libicu/sqlite/yaml-dev | --llvm clang, clang-format, clang-tidy, lld
#   --gradle | --pwsh PowerShell 7 + Pester + PSScriptAnalyzer | --webdrivers ChromeDriver + Geckodriver | --podman (+buildah, skopeo)
#   --packer | --gcloud Google Cloud CLI | --ndk Android NDK (подразумевает --android)
#   Дополнительно (паритет с GitHub-hosted): --jdks (JDK 8/11/17/21/25) --dotnetall (.NET 8/9/10) --kotlin --swift --bazel --homebrew
#     --haskell (ghcup: GHC, Cabal, Stack) --julia --r --fortran --miniconda --pipx --vcpkg --ant --sbt
#     --databases (PostgreSQL, MySQL, sqlite3; службы отключены) --webservers (nginx, Apache; службы отключены)
#     --ansible --bicep --azcopy --sam (SAM CLI + Session Manager plugin) --kind (kind, minikube, kustomize) --azdevops
#     --selenium --edge --imagemagick --androidextra (эмулятор, платформы 35/36, build-tools 35/36, CMake) --npmtools (newman, lerna, parcel, yarn) --fastlane --pulumi
#   Третья волна: --gccs (GCC 12/13/14) --nvm --pythons (uv, Python 3.10–3.14, PyPy, Poetry) --phpextras (PHPUnit, Xdebug, PCOV) --codeql --pwshmodules (Az, Graph)
#     --security (trivy, grype, syft, cosign, hadolint, gitleaks) --k8stools (k9s, argocd, flux, skaffold) --iactools (tflint, terragrunt, terraform-docs, checkov)
#     --golangci --buildcache (ccache, sccache) --webtools (pnpm, deno, bun) --zig --lua --erlang (+Elixir) --clojure --ocaml --flutter --playwright
#     --redis --mongodb --rabbitmq (службы отключены) --docs (pandoc, graphviz, doxygen, protobuf, sphinx) --latex
#   Несколько версий рядом (кэш инструментов раннера $AGENT_TOOLSDIRECTORY, по умолчанию /opt/hostedtoolcache:
#   их находят actions/setup-python, setup-node, setup-java, setup-go). Список — через запятую, «=» или пробел:
#     --python 3.9,3.12   CPython через uv (3.8–3.14), то же что --pythons СПИСОК; без списка --pythons = 3.9–3.14
#     --node 22,24        Node.js (последний выпуск каждой major-версии, SHA-256 из SHASUMS256.txt)
#     --java 8,17,21      Temurin JDK, то же что --jdks СПИСОК (без списка: 8, 11, 17, 21, 25); --java без списка — OpenJDK 17 + Maven
#     --go 1.25,1.26      Go (последний патч каждой версии, SHA-256 из go.dev)
#     --dotnet 8.0,10.0   .NET SDK рядом в /usr/share/dotnet, то же что --dotnetall СПИСОК (без списка: 8.0, 9.0, 10.0)
#   Область установки: --scope all (по умолчанию: /usr/local, /opt, /etc/profile.d) | --scope user [--scope-user ИМЯ]
#     (~ИМЯ/.local, ~ИМЯ/.config/runner-setup; без имени — пользователь, вызвавший sudo). Пакеты apt/dnf и службы — всегда в систему.
#   Место на диске: перед установкой оценивается по data/sizes.tsv и сравнивается со свободным местом разделов;
#     при нехватке — остановка (код 5). --estimate — только показать оценку (код 5 — не хватает), --no-space-check — не останавливаться.
#     --python-default 3.12 | --node-default 24 | --java-default 17 | --go-default 1.26   версия «по умолчанию» в PATH
#       (без флага: 3.12 / 24 / 17 / новейшая из списка; --python-default system — не трогать python/python3 системы)
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root
# Рабочий каталог для загрузок: непредсказуемое имя вместо фиксированных путей в /tmp (защита от подмены файлов под root)
TMPD=$(mktemp -d); chmod 755 "$TMPD"; trap 'rm -rf "$TMPD"; summary' EXIT   # итоговая таблица — и при ошибке

DOCKER=0 NODE=0 GO=0 JAVA=0 DOTNET=0 RUST=0 CLOUD=0 INSTALLERS=0
RUBY=0 PHP=0 TERRAFORM=0 AWS=0 AZURE=0 ANDROID=0 CHROME=0 FIREFOX=0
GH=0 UTILS=0 LLVM=0 GRADLE=0 PWSH=0 WEBDRIVERS=0 PODMAN=0 PACKER=0 GCLOUD=0 NDK=0
NEW_FLAGS="jdks dotnetall kotlin swift bazel homebrew haskell julia r fortran miniconda pipx vcpkg ant sbt databases webservers ansible bicep azcopy sam kind azdevops selenium edge imagemagick androidextra npmtools fastlane pulumi gccs nvm pythons phpextras codeql pwshmodules security k8stools iactools golangci buildcache webtools zig lua erlang clojure ocaml flutter playwright redis mongodb rabbitmq docs latex"
declare -A ON=()
# Версии: VERS[ключ]="3.9,3.12", DEFV[ключ]=версия по умолчанию. Ключи — стеки, у которых есть выбор версий.
declare -A VERS=() DEFV=()
declare -A VER_ALIAS=([python]=pythons [pythons]=pythons [node]=node [java]=jdks [jdks]=jdks [go]=go [dotnet]=dotnetall [dotnetall]=dotnetall)
VER_RE='^[0-9][0-9.]*(,[0-9][0-9.]*)*$'
# Списки по умолчанию (для --pythons/--jdks/--dotnetall без списка) и предпочтительная версия «по умолчанию»
declare -A DEF_LIST=([pythons]="3.9,3.10,3.11,3.12,3.13,3.14" [jdks]="8,11,17,21,25" [dotnetall]="8.0,9.0,10.0")
declare -A DEF_PREF=([pythons]=3.12 [node]=24 [jdks]=17)
SCOPE=all SCOPE_USER=${SUDO_USER:-} ESTIMATE=0 NO_SPACE_CHECK=0 EST_EXTRA=()
ARGV=("$@"); i=0
while (( i < ${#ARGV[@]} )); do
  a=${ARGV[i]}; i=$((i+1)); val=""; hasval=0
  case $a in   # область установки и проверка места
    --scope=*) SCOPE=${a#*=}; continue ;;
    --scope) SCOPE=${ARGV[i]:-}; i=$((i+1)); continue ;;
    --scope-user=*) SCOPE_USER=${a#*=}; SCOPE=user; continue ;;
    --scope-user) SCOPE_USER=${ARGV[i]:-}; i=$((i+1)); SCOPE=user; continue ;;
    --estimate) ESTIMATE=1; continue ;;
    --no-space-check) NO_SPACE_CHECK=1; continue ;;
    --estimate-extra) EST_EXTRA+=("${ARGV[i]:-}"); i=$((i+1)); continue ;;   # ПУТЬ:МБ — добавить к оценке (меню: раннер)
  esac
  if [[ $a == --*=* ]]; then val=${a#*=}; a=${a%%=*}; hasval=1
  else n=${a#--}; n=${n%-default}
    # значение — следующим аргументом, если это список версий (или system для --python-default)
    if [[ $a == --* && -n ${VER_ALIAS[$n]:-} && ( ${ARGV[i]:-} =~ $VER_RE || ( $a == *-default && ${ARGV[i]:-} == system ) ) ]]; then val=${ARGV[i]}; i=$((i+1)); hasval=1; fi
  fi
  n=${a#--}
  if [[ $n == *-default ]]; then
    b=${VER_ALIAS[${n%-default}]:-}
    [[ -n $b && $b != dotnetall ]] || die "$(_l 'Неизвестный аргумент' 'Unknown argument'): $a"
    [[ $val =~ ^[0-9][0-9.]*$ || ( $b == pythons && $val == system ) ]] || die "$a: $(_l 'нужна версия, например' 'needs a version, e.g.') $a ${DEF_PREF[$b]:-3.12}"
    DEFV[$b]=$val; continue
  fi
  if (( hasval )); then
    b=${VER_ALIAS[$n]:-}
    [[ -n $b ]] || die "$(_l 'Флаг не принимает список версий' 'This flag takes no version list'): $a=$val"
    [[ $val =~ $VER_RE ]] || die "$a: $(_l 'неверный список версий' 'invalid version list') '$val' ($(_l 'пример' 'example'): 3.9,3.12)"
    VERS[$b]=$val
    case $b in node) NODE=1 ;; go) GO=1 ;; *) ON[$b]=1 ;; esac
    continue
  fi
  case $a in
  --full) DOCKER=1 NODE=1 GO=1 JAVA=1 DOTNET=1 RUST=1 CLOUD=1 INSTALLERS=1 RUBY=1 PHP=1 TERRAFORM=1 AWS=1 AZURE=1 ANDROID=1 CHROME=1 FIREFOX=1 \
         GH=1 UTILS=1 LLVM=1 GRADLE=1 PWSH=1 WEBDRIVERS=1 PODMAN=1 PACKER=1 GCLOUD=1 NDK=1
         for n in $NEW_FLAGS; do ON[$n]=1; done ;;
  --docker) DOCKER=1 ;; --node) NODE=1 ;; --go) GO=1 ;; --java) JAVA=1 ;;
  --dotnet) DOTNET=1 ;; --rust) RUST=1 ;; --cloud) CLOUD=1 ;; --installers) INSTALLERS=1 ;;
  --ruby) RUBY=1 ;; --php) PHP=1 ;; --terraform) TERRAFORM=1 ;; --aws) AWS=1 ;; --azure) AZURE=1 ;;
  --android) ANDROID=1 ;; --chrome) CHROME=1 ;; --firefox) FIREFOX=1 ;;
  --gh) GH=1 ;; --utils) UTILS=1 ;; --llvm) LLVM=1 ;; --gradle) GRADLE=1 ;; --pwsh) PWSH=1 ;;
  --webdrivers) WEBDRIVERS=1 ;; --podman) PODMAN=1 ;; --packer) PACKER=1 ;; --gcloud) GCLOUD=1 ;; --ndk) NDK=1 ;;
  --accept-licenses) LIC_AUTO=1 ;;
  --python) ;;  # python входит в базовый набор; со списком версий — см. выше
  -h|--help) sed -n '2,/^DIR=/p' "$0" | sed '$d'; exit 0 ;;
  --*) n=${a#--}
       if [[ " $NEW_FLAGS " == *" $n "* ]]; then ON[$n]=1; else die "Неизвестный аргумент: $a"; fi ;;
  *) die "Неизвестный аргумент: $a" ;;
  esac
done
# зависимости между флагами
on() { [[ ${ON[$1]:-0} -eq 1 ]]; }
on npmtools && NODE=1
on fastlane && RUBY=1
on azdevops && AZURE=1
on phpextras && PHP=1
on pwshmodules && PWSH=1
on playwright && NODE=1
on nvm && NODE=1
on androidextra && ANDROID=1
[[ $GRADLE -eq 1 ]] && JAVA=1     # Gradle требует JDK
[[ $NDK -eq 1 ]] && ANDROID=1    # NDK ставится через sdkmanager
# версии: списки по умолчанию, сортировка, версия по умолчанию (входит в список)
for b in pythons jdks dotnetall; do on $b && [[ -z ${VERS[$b]:-} ]] && VERS[$b]=${DEF_LIST[$b]}; done
[[ -n ${VERS[dotnetall]:-} ]] && DOTNET=0     # SDK из списка ставит шаг dotnetall
for b in "${!VERS[@]}"; do
  d=${DEFV[$b]:-}
  [[ -n $d && $d != system ]] && VERS[$b]+=",$d"
  VERS[$b]=$(tr ',' '\n' <<<"${VERS[$b]}" | sort -uV | paste -sd, -)
  if [[ -z $d ]]; then
    p=${DEF_PREF[$b]:-}
    if [[ -n $p && ,${VERS[$b]}, == *",$p,"* ]]; then d=$p; else d=${VERS[$b]##*,}; fi
  fi
  DEFV[$b]=$d
done
vlist() { local v=${VERS[$1]:-}; printf '%s' "${v//,/ }"; }   # список версий через пробел
vtitle() { # подпись шага: «3.9 3.10 … (по умолчанию 3.12)»
  local t; t=$(vlist "$1")
  [[ $1 != dotnetall && -n ${DEFV[$1]:-} ]] && t+=" ($(_l 'по умолчанию' 'default') ${DEFV[$1]})"
  printf '%s' "$t"
}
detect_arch
have() { command -v "$1" >/dev/null 2>&1; }

# ── область установки: для всех пользователей (--scope all) или для одного (--scope user [--scope-user ИМЯ]) ──
# all:  /usr/local, /opt, /etc/profile.d, /etc/environment, кэш /opt/hostedtoolcache (как раньше).
# user: ~/.local (bin, opt, share), ~/.config/runner-setup/{profile.d,environment}, кэш ~/.local/opt/hostedtoolcache;
#       подключаются блоком в ~/.profile и ~/.bashrc, для раннеров — в .env (toolcache_env). Пакеты apt/dnf/… и службы
#       (Docker, базы данных) ставятся в систему при любой области: пакетный менеджер общий для машины.
case $SCOPE in
  all) PREFIX=/usr/local OPT=/opt SHAREP=/usr/share PROFILED=/etc/profile.d ENVF=/etc/environment SCOPE_TAG=all ;;
  user)
    [[ -n $SCOPE_USER && $SCOPE_USER != root ]] || die "$(_l "--scope user: укажите пользователя (--scope-user ИМЯ) или запустите через sudo от его имени" "--scope user: name the user (--scope-user NAME) or run it via sudo as that user")"
    if (( ESTIMATE )) && ! id "$SCOPE_USER" >/dev/null 2>&1; then SH=/home/$SCOPE_USER   # пользователь будет создан меню
    else
    id "$SCOPE_USER" >/dev/null 2>&1 || die "$(_l "Пользователь не найден" "User not found"): $SCOPE_USER"
    SH=$(user_home "$SCOPE_USER"); fi
    [[ -n $SH ]] && { [[ -d $SH ]] || (( ESTIMATE )); } || die "$(_l "Нет домашней папки пользователя" "No home directory for user") $SCOPE_USER"
    PREFIX=$SH/.local OPT=$SH/.local/opt SHAREP=$SH/.local/share PROFILED=$SH/.config/runner-setup/profile.d
    ENVF=$SH/.config/runner-setup/environment SCOPE_TAG=user-$SCOPE_USER ;;
  *) die "--scope: all $(_l или or) user" ;;
esac
BIN=$PREFIX/bin
# Блок в ~/.profile и ~/.bashrc пользователя: PATH, profile.d и переменные из файла окружения
scope_user_hook() {
  local f b='# >>> runner-setup >>>' e='# <<< runner-setup <<<'
  for f in "$SH/.profile" "$SH/.bashrc"; do
    [[ -f $f ]] && grep -qxF "$b" "$f" && continue
    { printf '\n%s\n' "$b"
      printf 'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH" ;; esac\n'
      printf 'if [ -r "$HOME/.config/runner-setup/environment" ]; then set -a; . "$HOME/.config/runner-setup/environment"; set +a; fi\n'
      printf 'for _rs in "$HOME"/.config/runner-setup/profile.d/*.sh; do [ -r "$_rs" ] && . "$_rs"; done; unset _rs\n'
      printf '%s\n' "$e"; } >> "$f"
    chown "$SCOPE_USER": "$f"; manifest_add block "$f"
  done
}
scope_finish() { # в конце (и при ошибке): журнал новых путей, владелец файлов пользователя
  snap_record
  if [[ $SCOPE == user ]]; then
    chown -R "$SCOPE_USER": "$SH/.local" "$SH/.config/runner-setup" 2>/dev/null || true
  fi
}

# ── оценка места: размеры из data/sizes.tsv по включённым шагам, по разделам дисков ──
space_plan() {
  local k n w mb dest f v
  local -A seen=()
  for k in base docker node go java dotnet rust cloud installers ruby php terraform aws azure android chrome firefox gh utils llvm gradle pwsh webdrivers podman packer gcloud ndk $NEW_FLAGS; do
    [[ -n ${seen[$k]:-} ]] && continue; seen[$k]=1
    flag_on "$k" || continue
    # уже установленное в оценку не входит: инструмент найден (столбец check) или версия уже в кэше инструментов
    f=$(size_check "$k"); [[ -n $f && $f != - ]] && have "$f" && continue
    n=0
    for v in $(vlist "$k"); do
      case $k in node) compgen -G "$TOOLCACHE/node/$v.*/$TCA.complete" >/dev/null && continue ;;
                 go)   compgen -G "$TOOLCACHE/go/$v*/$TCA.complete" >/dev/null && continue ;;
                 pythons) compgen -G "$TOOLCACHE/Python/$v.*/$TCA.complete" >/dev/null && continue ;; esac
      n=$((n+1))
    done
    mb=$(size_of "$k" "$n"); (( mb > 0 )) || continue
    w=$(size_where "$k")
    case $w in tc) dest=$TOOLCACHE ;; own) dest=$OPT ;; *) dest=/usr ;; esac
    [[ $k == docker ]] && dest=/var/lib/docker
    space_add "$dest" "$mb"
  done
  space_add "${TMPDIR:-/tmp}" 1024   # загрузки во временный каталог
  for f in "${EST_EXTRA[@]}"; do space_add "${f%:*}" "${f##*:}"; done
}

# ── кэш инструментов раннера (tool cache) ──
# Раскладка как у GitHub-hosted: $TOOLCACHE/<Инструмент>/<версия>/<arch> + файл <arch>.complete.
# setup-python/node/java/go сначала ищут версию здесь и только потом скачивают.
TOOLCACHE=${AGENT_TOOLSDIRECTORY:-/opt/hostedtoolcache}
[[ $SCOPE == user ]] && TOOLCACHE=$OPT/hostedtoolcache   # у пользователя — свой кэш (AGENT_TOOLSDIRECTORY из /etc/environment не берём)
case $ARCH_GH in x64) TCA=x64 ;; arm64) TCA=arm64 ;; *) TCA=arm ;; esac
TC_READY=0
tc_init() { # каталог и переменные окружения (раннер читает их при старте; github-runner.sh пишет их и в .env)
  (( TC_READY )) && return 0; TC_READY=1
  mkdir -p "$TOOLCACHE"; chmod 755 "$TOOLCACHE"
  printf 'export AGENT_TOOLSDIRECTORY=%s\nexport RUNNER_TOOL_CACHE=%s\n' "$TOOLCACHE" "$TOOLCACHE" > $PROFILED/toolcache.sh
  local k; for k in AGENT_TOOLSDIRECTORY RUNNER_TOOL_CACHE; do
    sed -i "/^$k=/d" $ENVF 2>/dev/null || true; echo "$k=$TOOLCACHE" >> $ENVF; manifest_add env "$k" "$ENVF"
  done
}
tc_has() { [[ -f $TOOLCACHE/$1/$2/$TCA.complete ]]; }   # tc_has Инструмент версия
tc_put() { # tc_put Инструмент версия КАТАЛОГ [copy|move|link] — положить готовый каталог в кэш
  local dst=$TOOLCACHE/$1/$2/$TCA
  tc_init; rm -rf "$dst" "$dst.complete"; mkdir -p "$(dirname "$dst")"
  case ${4:-move} in copy) cp -a "$3" "$dst" ;; link) ln -sfn "$3" "$dst" ;; *) mv "$3" "$dst" ;; esac
  touch "$dst.complete"; log "$(_l 'в кэше инструментов' 'in the tool cache'): $1 $2 -> $dst"
}
# uv — закреплённая версия с проверкой SHA-256 (хэши сверены с релизом astral-sh/uv)
UV_VERSION=0.11.32
declare -A UV_SHA=([x86_64]=aab924fd522efd06f1c5f3b93a243864fc453132c94b2dc49f1371b528a4b967 [aarch64]=4d4fa08d95b06642e5800df6a22bd71455f23f988269e18da2847971d8c0bf31)
install_uv() {
  have uv && return 0
  local a; a=$(uname -m)
  [[ -n ${UV_SHA[$a]:-} ]] || { warn "uv: $(_l 'неподдерживаемая архитектура' 'unsupported architecture') $a"; return 1; }
  local t="uv-$a-unknown-linux-gnu"
  run curl -fsSL -o "$TMPD/uv.tar.gz" "https://github.com/astral-sh/uv/releases/download/$UV_VERSION/$t.tar.gz" || return 1
  sha256_check "$TMPD/uv.tar.gz" "${UV_SHA[$a]}"
  tar -xzf "$TMPD/uv.tar.gz" -C "$TMPD"; install -m 0755 "$TMPD/$t/uv" "$TMPD/$t/uvx" $PREFIX/bin/; rm -rf "${TMPD:?}/$t" "${TMPD:?}/uv.tar.gz"
}
NODE_INDEX='[]'
node_resolve() { # 22 -> v22.x.y (последний выпуск major-версии); NODE_INDEX загружается заранее
  jq -r --arg m "v$1." '[.[]|select(.version|startswith($m))][0].version // empty' <<<"$NODE_INDEX"
}
node_fetch() { # node_fetch vX.Y.Z КАТАЛОГ — скачать, проверить SHA-256, распаковать
  local NA; case $ARCH_GH in x64) NA=x64 ;; arm64) NA=arm64 ;; *) NA=armv7l ;; esac
  local f="node-$1-linux-$NA.tar.xz"
  run curl -fsSL -o "$TMPD/$f" "https://nodejs.org/dist/$1/$f" || return 1
  sha256_check "$TMPD/$f" "$(sums_lookup "https://nodejs.org/dist/$1/SHASUMS256.txt" "$f")"
  mkdir -p "$2"; tar -xJ -C "$2" --strip-components=1 -f "$TMPD/$f"; rm -f "$TMPD/$f"
}
GO_JSON='[]'
go_resolve() { # 1.26 -> go1.26.x (последний патч; «1.26.3» — точная версия); GO_JSON загружается заранее
  jq -r --arg v "go$1" '[.[]|select(.stable and (.version==$v or (.version|startswith($v+"."))))][0].version // empty' <<<"$GO_JSON"
}
go_fetch() { # go_fetch go1.X.Y КАТАЛОГ (содержимое архивного каталога go/)
  local f="$1.linux-$ARCH_GO.tar.gz"
  run curl -fsSL -o "$TMPD/$f" "https://go.dev/dl/$f" || return 1
  sha256_check "$TMPD/$f" "$(jq -r --arg f "$f" '.[].files[]|select(.filename==$f)|.sha256' <<<"$GO_JSON" | head -n1)"
  mkdir -p "$2"; tar -xz -C "$2" --strip-components=1 -f "$TMPD/$f"; rm -f "$TMPD/$f"
}

BASE=1
space_plan
if (( ESTIMATE )); then space_report && exit 0; exit 5; fi
if ! space_report; then
  if (( NO_SPACE_CHECK )); then warn "$(_l "Места может не хватить; проверка отключена (--no-space-check)" "There may not be enough space; the check is disabled (--no-space-check)")"
  else _ev err "$(_l "Недостаточно места на диске" "Not enough disk space")"
    printf '%s[x]%s %s\n' "$C_R" "$C_0" "$(_l "Недостаточно места на диске. Освободите место, уберите часть инструментов или запустите с --no-space-check" "Not enough disk space. Free some space, deselect some tools or run with --no-space-check")" >&2
    exit 5; fi
fi
manifest_init "$SCOPE_TAG"
snap_take "$BIN" "$PREFIX" "$PREFIX/lib" "$PREFIX/include" "$PREFIX/share" "$OPT" "$PROFILED" "$SHAREP" "$TOOLCACHE" \
  /etc/apt/sources.list.d /etc/apt/keyrings /usr/share/keyrings /etc/yum.repos.d
trap 'rm -rf "$TMPD"; scope_finish; summary' EXIT
if [[ $SCOPE == user ]]; then
  log "$(_l "Область установки: только пользователь" "Install scope: user only") $SCOPE_USER ($PREFIX)"
  warn "$(scope_machine_text)"
  _log_init; printf '%s SCOPE user %s: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$SCOPE_USER" "$(scope_machine_text)" >> "$RS_LOG"
  [[ -d $SH/.config/runner-setup ]] || manifest_add path "$SH/.config/runner-setup"   # весь каталог — наш
  sudo -u "$SCOPE_USER" mkdir -p "$BIN" "$OPT" "$SHAREP" "$PROFILED"; sudo -u "$SCOPE_USER" touch "$ENVF"; scope_user_hook
  export PATH="$BIN:$PATH"
else log "$(_l "Область установки: все пользователи" "Install scope: all users")"; fi
lic_banner
act_banner
plan_init "$0"
section BASE "$(_l 'Базовый набор' 'Base set')"
if have apt-get; then
  pkg_install ca-certificates curl wget gnupg git git-lfs jq zip unzip tar gzip xz-utils rsync openssh-client \
    build-essential make cmake ninja-build pkg-config libssl-dev python3 python3-pip python3-venv
elif have dnf || have yum; then
  pkg_install ca-certificates curl wget gnupg2 git git-lfs jq zip unzip tar gzip xz rsync openssh-clients \
    gcc gcc-c++ make cmake ninja-build pkgconf-pkg-config openssl-devel python3 python3-pip
elif have zypper; then
  pkg_install ca-certificates curl wget gpg2 git git-lfs jq zip unzip tar gzip xz rsync openssh-clients \
    gcc gcc-c++ make cmake ninja pkg-config libopenssl-devel python3 python3-pip
elif have pacman; then
  pkg_install ca-certificates curl wget gnupg git git-lfs jq zip unzip tar gzip xz rsync openssh \
    base-devel cmake ninja pkgconf openssl python python-pip
else
  pkg_install ca-certificates curl wget git jq zip unzip tar gzip make gcc python3
fi
run git lfs install --system || warn "git lfs install не удалось"

if section DOCKER "Docker" && ! present docker; then
  run_sh 'curl -fsSL https://get.docker.com | sh'
  systemctl enable --now docker 2>/dev/null || true
fi

if section NODE "Node.js $([[ -n ${VERS[node]:-} ]] && vtitle node || echo LTS)"; then
  if [[ -n ${VERS[node]:-} ]]; then
    NODE_INDEX=$(curl -fsSL https://nodejs.org/dist/index.json) || NODE_INDEX='[]'   # один раз: node_resolve вызывается в $(...)
    for v in $(vlist node); do
      NV=$(node_resolve "$v"); [[ -n $NV ]] || { warn "Node.js $v: $(_l 'версия не найдена на nodejs.org' 'version not found on nodejs.org')"; continue; }
      tc_has node "${NV#v}" && { log "Node.js $NV: $(_l 'уже в кэше инструментов' 'already in the tool cache')"; continue; }
      rm -rf "$TMPD/node-x"; node_fetch "$NV" "$TMPD/node-x" && tc_put node "${NV#v}" "$TMPD/node-x" || warn "Node.js $NV $(_l 'не установился' 'failed to install')"
    done
    # версия по умолчанию — в $PREFIX (как раньше), если там другая major-версия или Node нет
    NV=$(node_resolve "${DEFV[node]}")
    if [[ -n $NV ]] && [[ $(node -v 2>/dev/null | cut -d. -f1) != "v${DEFV[node]}" ]]; then
      log "$(_l 'Node.js по умолчанию' 'Default Node.js'): $NV"
      if tc_has node "${NV#v}"; then cp -a "$TOOLCACHE/node/${NV#v}/$TCA/." $PREFIX/
      else node_fetch "$NV" $PREFIX; fi
      corepack enable 2>/dev/null || true
    elif [[ -n $NV ]]; then present node; fi
  elif ! present node; then
    NV=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[]|select(.lts!=false)][0].version')
    node_fetch "$NV" $PREFIX
    corepack enable 2>/dev/null || true
  fi
fi

if section GO "Go ${VERS[go]:+$(vtitle go)}"; then
  if [[ -n ${VERS[go]:-} ]]; then
    GO_JSON=$(curl -fsSL 'https://go.dev/dl/?mode=json&include=all') || GO_JSON='[]'   # один раз: нужен и для SHA-256 в go_fetch
    for v in $(vlist go); do
      GV=$(go_resolve "$v"); [[ -n $GV ]] || { warn "Go $v: $(_l 'версия не найдена на go.dev' 'version not found on go.dev')"; continue; }
      tc_has go "${GV#go}" && { log "Go $GV: $(_l 'уже в кэше инструментов' 'already in the tool cache')"; continue; }
      rm -rf "$TMPD/go-x"; go_fetch "$GV" "$TMPD/go-x" && tc_put go "${GV#go}" "$TMPD/go-x" || warn "Go $GV $(_l 'не установился' 'failed to install')"
    done
    GV=$(go_resolve "${DEFV[go]}")
    if [[ -n $GV && $($PREFIX/go/bin/go env GOVERSION 2>/dev/null) != "$GV" ]]; then
      log "$(_l 'Go по умолчанию' 'Default Go'): $GV"
      rm -rf $PREFIX/go
      if tc_has go "${GV#go}"; then cp -a "$TOOLCACHE/go/${GV#go}/$TCA" $PREFIX/go; else go_fetch "$GV" $PREFIX/go; fi
    elif [[ -n $GV ]]; then present $PREFIX/go/bin/go; fi
  elif ! present go; then
    GJ=$(curl -fsSL 'https://go.dev/dl/?mode=json'); GV=$(jq -r '.[0].version' <<<"$GJ")
    run curl -fsSL -o $TMPD/go.tar.gz "https://go.dev/dl/$GV.linux-$ARCH_GO.tar.gz"
    sha256_check $TMPD/go.tar.gz "$(jq -r --arg f "$GV.linux-$ARCH_GO.tar.gz" '.[0].files[]|select(.filename==$f)|.sha256' <<<"$GJ")"
    tar -xz -C $PREFIX -f $TMPD/go.tar.gz; rm -f $TMPD/go.tar.gz
  fi
  [[ -x $PREFIX/go/bin/go ]] && { ln -sf $PREFIX/go/bin/go $PREFIX/bin/go; ln -sf $PREFIX/go/bin/gofmt $PREFIX/bin/gofmt; }
fi

if section JAVA "$([[ -n ${VERS[jdks]:-} ]] && echo Maven || echo 'OpenJDK 17 + Maven')"; then
  if [[ -n ${VERS[jdks]:-} ]]; then { have mvn && present mvn; } || pkg_install maven   # JDK — на шаге jdks (Temurin)
  elif present java; then :
  elif have apt-get; then pkg_install openjdk-17-jdk maven
  elif have dnf || have yum; then pkg_install java-17-openjdk-devel maven
  elif have zypper; then pkg_install java-17-openjdk-devel maven
  elif have pacman; then pkg_install jdk17-openjdk maven
  else warn "Java: неизвестный пакетный менеджер"; fi
fi

if section DOTNET ".NET SDK (LTS)" && ! present dotnet; then
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o $TMPD/dotnet-install.sh
  run bash $TMPD/dotnet-install.sh --channel LTS --install-dir $SHAREP/dotnet; rm -f $TMPD/dotnet-install.sh
  ln -sf $SHAREP/dotnet/dotnet $PREFIX/bin/dotnet
fi

if section RUST "Rust" && ! present rustc; then
  export RUSTUP_HOME=$PREFIX/rustup CARGO_HOME=$PREFIX/cargo
  run_sh 'curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal -c clippy -c rustfmt --no-modify-path'
  for b in "$CARGO_HOME"/bin/*; do ln -sf "$b" "$PREFIX/bin/$(basename "$b")"; done
fi

if section CLOUD "kubectl, Helm"; then
  if ! have kubectl; then
    log "kubectl"
    KV=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    run curl -fsSL -o $TMPD/kubectl "https://dl.k8s.io/release/$KV/bin/linux/$ARCH_GO/kubectl"
    sha256_check $TMPD/kubectl "$(curl -fsSL "https://dl.k8s.io/release/$KV/bin/linux/$ARCH_GO/kubectl.sha256" | cut -d' ' -f1)"
    install -m 0755 $TMPD/kubectl $PREFIX/bin/kubectl; rm -f $TMPD/kubectl
  fi
  if ! have helm; then
    log "Helm"; run_sh 'curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash'
  fi
fi
if section RUBY "Ruby" && ! present ruby; then
  if have apt-get; then pkg_install ruby-full
  elif have dnf || have yum || have zypper; then pkg_install ruby ruby-devel
  elif have pacman; then pkg_install ruby
  else warn "Ruby: неизвестный пакетный менеджер"; fi
fi

if section PHP "PHP + Composer" && ! present php; then
  if have apt-get; then pkg_install php-cli php-mbstring php-xml php-curl php-zip
  elif have dnf || have yum || have zypper; then pkg_install php-cli php-mbstring php-xml php-zip
  elif have pacman; then pkg_install php
  else warn "PHP: неизвестный пакетный менеджер"; fi
  have composer || pkg_install composer || warn "composer не найден в репозиториях"
fi

if section TERRAFORM "Terraform" && ! present terraform; then
  TV=$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform | jq -r .current_version)
  run curl -fsSL -o $TMPD/terraform.zip "https://releases.hashicorp.com/terraform/$TV/terraform_${TV}_linux_${ARCH_GO}.zip"
  sha256_check $TMPD/terraform.zip "$(sums_lookup "https://releases.hashicorp.com/terraform/$TV/terraform_${TV}_SHA256SUMS" "terraform_${TV}_linux_${ARCH_GO}.zip")"
  unzip -oq $TMPD/terraform.zip terraform -d $PREFIX/bin; rm -f $TMPD/terraform.zip
fi

if section AWS "AWS CLI v2" && ! present aws; then
  case $(uname -m) in x86_64) AA=x86_64 ;; aarch64) AA=aarch64 ;; *) AA="" ;; esac
  have apt-get && pkg_install amazon-ecr-credential-helper || true
  if [[ -n $AA ]]; then
    run curl -fsSL -o $TMPD/awscliv2.zip "https://awscli.amazonaws.com/awscli-exe-linux-$AA.zip"
    rm -rf $TMPD/aws-install; unzip -oq $TMPD/awscliv2.zip -d $TMPD/aws-install
    $TMPD/aws-install/aws/install --update; rm -rf $TMPD/aws-install $TMPD/awscliv2.zip
  else warn "AWS CLI: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section AZURE "Azure CLI" && ! present az; then
  if have apt-get; then run_sh 'curl -fsSL https://aka.ms/InstallAzureCLIDeb | bash'
  else
    run python3 -m venv $OPT/azure-cli && run $OPT/azure-cli/bin/pip install --quiet --disable-pip-version-check --no-input azure-cli && ln -sf $OPT/azure-cli/bin/az $PREFIX/bin/az
  fi
fi

# sdkmanager: только после согласия пользователя (lic_ask android) принять лицензии (ответы «y» из файла на stdin), затем ставить пакеты. После ответов — конец ввода,
# поэтому новый вопрос не ждёт клавиатуру; тайм-аут и «нет вывода 15 мин» снимают зависший sdkmanager/java.
sdkm_install() {
  local s=$OPT/android-sdk/cmdline-tools/latest/bin/sdkmanager y=$TMPD/sdkmanager-yes
  lic_ask android || { warn "$(_l 'Android: условия лицензии не приняты, пакеты не устанавливаются' 'Android: license terms not accepted, packages are not installed')"; return 1; }
  printf 'y\n%.0s' {1..200} > "$y"
  RUN_INPUT=$y RUN_TIMEOUT=600 RUN_STALL=300 RUN_BEAT=30 run "$s" --sdk_root=$OPT/android-sdk --licenses || true
  RUN_INPUT=$y RUN_TIMEOUT=3600 RUN_STALL=900 RUN_BEAT=30 run "$s" --sdk_root=$OPT/android-sdk "$@"
}
if section ANDROID "Android SDK (command-line tools, platform-tools, build-tools 34, platform 34)"; then
  have java || { warn "JDK не найден — ставлю OpenJDK 17"; if have apt-get; then pkg_install openjdk-17-jdk; else pkg_install java-17-openjdk-devel; fi; }
  export ANDROID_HOME=$OPT/android-sdk
  if [[ $(uname -m) != x86_64 ]]; then warn "Android command-line tools для Linux доступны только для x86_64 — пропускаю"
  else
    if [[ ! -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]]; then
      mkdir -p "$ANDROID_HOME/cmdline-tools"
      run curl -fsSL -o $TMPD/cmdline-tools.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
      unzip -oq $TMPD/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools"; rm -f $TMPD/cmdline-tools.zip
      rm -rf "$ANDROID_HOME/cmdline-tools/latest"; mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    fi
    # пакеты ставятся и при повторном запуске: прошлый запуск мог прерваться после распаковки cmdline-tools
    sdkm_install "platform-tools" "platforms;android-34" "build-tools;34.0.0"
    printf 'export ANDROID_HOME=%s\nexport ANDROID_SDK_ROOT=%s\nexport PATH="$PATH:%s/cmdline-tools/latest/bin:%s/platform-tools"\n' \
      "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" > $PROFILED/android-sdk.sh
    log "ANDROID_HOME=$ANDROID_HOME (переменные в $PROFILED/android-sdk.sh; для systemd-раннера добавьте их в окружение сервиса)"
  fi
  if [[ $NDK -eq 1 && -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]]; then
    log "Android NDK 27.3.13750724"
    sdkm_install "ndk;27.3.13750724"
    grep -q ANDROID_NDK_HOME $PROFILED/android-sdk.sh 2>/dev/null || \
      printf 'export ANDROID_NDK_HOME=%s/ndk/27.3.13750724\nexport ANDROID_NDK_ROOT=%s/ndk/27.3.13750724\n' "$ANDROID_HOME" "$ANDROID_HOME" >> $PROFILED/android-sdk.sh
  fi
fi

if section CHROME "Google Chrome" && ! present google-chrome google-chrome-stable; then
  if [[ $(uname -m) == x86_64 ]] && have apt-get; then
    run curl -fsSL -o $TMPD/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold $TMPD/chrome.deb; rm -f $TMPD/chrome.deb
  elif [[ $(uname -m) == x86_64 ]] && { have dnf || have yum; }; then
    pkg_install https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm
  else
    warn "Chrome доступен только для x86_64 (apt/dnf) — ставлю Chromium из репозитория"
    pkg_install chromium || pkg_install chromium-browser || warn "Chromium не установлен"
  fi
fi

if section FIREFOX "Firefox (официальный архив Mozilla)" && ! present firefox; then
  case $(uname -m) in x86_64) FO=linux64 ;; aarch64) FO=linux64-aarch64 ;; *) FO="" ;; esac
  if [[ -n $FO ]]; then
    if have apt-get; then pkg_install libgtk-3-0t64 libdbus-glib-1-2 libasound2t64 libx11-xcb1 2>/dev/null || pkg_install libgtk-3-0 libdbus-glib-1-2 libasound2 libx11-xcb1 || true; fi
    run_sh "curl -fsSL 'https://download.mozilla.org/?product=firefox-latest&os=$FO&lang=en-US' | tar -xJ -C $OPT"
    ln -sf $OPT/firefox/firefox $PREFIX/bin/firefox
  else warn "Firefox: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section GH "GitHub CLI" && ! present gh; then
  case $ARCH_GO in arm) GHA=armv6 ;; *) GHA=$ARCH_GO ;; esac
  GHV=$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | jq -r .tag_name | sed 's/^v//')
  rm -rf $TMPD/gh-dl; mkdir -p $TMPD/gh-dl
  run curl -fsSL -o $TMPD/gh.tar.gz "https://github.com/cli/cli/releases/download/v$GHV/gh_${GHV}_linux_${GHA}.tar.gz"
  sha256_check $TMPD/gh.tar.gz "$(sums_lookup "https://github.com/cli/cli/releases/download/v$GHV/gh_${GHV}_checksums.txt" "gh_${GHV}_linux_${GHA}.tar.gz")"
  tar -xz -C $TMPD/gh-dl -f $TMPD/gh.tar.gz; rm -f $TMPD/gh.tar.gz
  install -m 0755 $TMPD/gh-dl/gh_*/bin/gh $PREFIX/bin/gh; rm -rf $TMPD/gh-dl
fi

if section UTILS "Утилиты: yq, shellcheck, zstd, xvfb, rpm, autotools, dev-библиотеки"; then
  if have apt-get; then
    pkg_install shellcheck zstd xvfb rpm autoconf automake libtool m4 bison flex libicu-dev libsqlite3-dev libyaml-dev sqlite3 p7zip-full parallel
    pkg_install mercurial sshpass telnet netcat-openbsd dnsutils tree aria2 pigz patchelf swig mediainfo || warn "часть дополнительных утилит не установилась"
    pkg_install upx-ucl || pkg_install upx || true
    pkg_install time ftp net-tools iputils-ping iproute2 texinfo tk acl brotli lz4 libnss3-dev fonts-noto-color-emoji libnss3-tools || true
    pkg_install haveged git-ftp yamllint sphinxsearch || warn "haveged/git-ftp/yamllint/sphinxsearch: часть недоступна"
  elif have dnf || have yum; then
    pkg_install ShellCheck zstd xorg-x11-server-Xvfb rpm-build autoconf automake libtool m4 bison flex libicu-devel sqlite-devel libyaml-devel sqlite p7zip parallel
  elif have zypper; then
    pkg_install ShellCheck zstd xvfb-run rpm-build autoconf automake libtool m4 bison flex libicu-devel sqlite3-devel libyaml-devel sqlite3
  elif have pacman; then
    pkg_install shellcheck zstd xorg-server-xvfb rpm-tools autoconf automake libtool m4 bison flex icu sqlite libyaml
  else warn "utils: неизвестный пакетный менеджер"; fi
  if ! have yq; then
    run curl -fsSL -o $PREFIX/bin/yq "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${ARCH_GO}"; chmod +x $PREFIX/bin/yq
  fi
fi

if section LLVM "Clang / LLVM (clang-format, clang-tidy, lld)" && ! present clang; then
  if have apt-get; then pkg_install clang clang-format clang-tidy lld llvm
    for v in 16 17 18; do pkg_install clang-$v clang-format-$v clang-tidy-$v || true; done   # доп. версии, если есть в дистрибутиве
  elif have dnf || have yum; then pkg_install clang clang-tools-extra lld llvm
  elif have zypper; then pkg_install clang clang-tools lld llvm
  elif have pacman; then pkg_install clang lld llvm
  else warn "LLVM: неизвестный пакетный менеджер"; fi
fi

if section GRADLE "Gradle" && ! present gradle; then
  GRV=$(curl -fsSL https://services.gradle.org/versions/current | jq -r .version)
  run curl -fsSL -o $TMPD/gradle.zip "https://services.gradle.org/distributions/gradle-$GRV-bin.zip"
  sha256_check $TMPD/gradle.zip "$(curl -fsSL "https://services.gradle.org/distributions/gradle-$GRV-bin.zip.sha256")"
  rm -rf "$OPT/gradle-$GRV"; unzip -oq $TMPD/gradle.zip -d $OPT; rm -f $TMPD/gradle.zip
  ln -sfn "$OPT/gradle-$GRV" $OPT/gradle; ln -sf $OPT/gradle/bin/gradle $PREFIX/bin/gradle
fi

if section PWSH "PowerShell 7 + модули Pester, PSScriptAnalyzer" && ! present pwsh; then
  case $ARCH_GH in x64) PA=x64 ;; arm64) PA=arm64 ;; *) PA=arm32 ;; esac
  PV=$(curl -fsSL https://api.github.com/repos/PowerShell/PowerShell/releases/latest | jq -r .tag_name | sed 's/^v//')
  mkdir -p $OPT/microsoft/powershell/7
  run_sh "curl -fsSL 'https://github.com/PowerShell/PowerShell/releases/download/v$PV/powershell-$PV-linux-$PA.tar.gz' | tar -xz -C $OPT/microsoft/powershell/7"
  chmod +x $OPT/microsoft/powershell/7/pwsh; ln -sf $OPT/microsoft/powershell/7/pwsh $PREFIX/bin/pwsh
  if have apt-get; then pkg_install libicu-dev; elif have dnf || have yum; then pkg_install libicu; fi
  run pwsh -NoProfile -Command "Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Pester,PSScriptAnalyzer -Scope AllUsers -Force -SkipPublisherCheck" || warn "Модули PowerShell не установились"
fi

if section PODMAN "Podman, Buildah, Skopeo" && ! present podman; then
  pkg_install podman buildah skopeo
fi

if section PACKER "Packer" && ! present packer; then
  PKV=$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/packer | jq -r .current_version)
  run curl -fsSL -o $TMPD/packer.zip "https://releases.hashicorp.com/packer/$PKV/packer_${PKV}_linux_${ARCH_GO}.zip"
  sha256_check $TMPD/packer.zip "$(sums_lookup "https://releases.hashicorp.com/packer/$PKV/packer_${PKV}_SHA256SUMS" "packer_${PKV}_linux_${ARCH_GO}.zip")"
  unzip -oq $TMPD/packer.zip packer -d $PREFIX/bin; rm -f $TMPD/packer.zip
fi

if section GCLOUD "Google Cloud CLI" && ! present gcloud; then
  case $(uname -m) in x86_64) GA=x86_64 ;; aarch64) GA=arm ;; *) GA="" ;; esac
  if [[ -n $GA ]]; then
    run_sh "curl -fsSL 'https://dl.google.com/dl/cloudsdk/channels/rapid/downloads/google-cloud-cli-linux-$GA.tar.gz' | tar -xz -C $OPT"
    run $OPT/google-cloud-sdk/install.sh --quiet --usage-reporting=false --path-update=false --command-completion=false
    for b in gcloud gsutil bq; do ln -sf $OPT/google-cloud-sdk/bin/$b $PREFIX/bin/$b; done
  else warn "gcloud: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section WEBDRIVERS "ChromeDriver и Geckodriver"; then
  if [[ $(uname -m) == x86_64 ]] && ! have chromedriver; then
    CDU=$(curl -fsSL https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json | jq -r '.channels.Stable.downloads.chromedriver[]|select(.platform=="linux64").url')
    rm -rf $TMPD/cd; mkdir -p $TMPD/cd; run curl -fsSL -o $TMPD/cd.zip "$CDU"; unzip -oq $TMPD/cd.zip -d $TMPD/cd
    install -m 0755 $TMPD/cd/chromedriver-linux64/chromedriver $PREFIX/bin/chromedriver; rm -rf $TMPD/cd $TMPD/cd.zip
  elif [[ $(uname -m) != x86_64 ]]; then warn "ChromeDriver для Linux — только x86_64"; fi
  if ! have geckodriver; then
    case $(uname -m) in x86_64) GK=linux64 ;; aarch64) GK=linux-aarch64 ;; *) GK="" ;; esac
    if [[ -n $GK ]]; then
      GKV=$(curl -fsSL https://api.github.com/repos/mozilla/geckodriver/releases/latest | jq -r .tag_name)
      run_sh "curl -fsSL 'https://github.com/mozilla/geckodriver/releases/download/$GKV/geckodriver-$GKV-$GK.tar.gz' | tar -xz -C $PREFIX/bin geckodriver"
    else warn "Geckodriver: неподдерживаемая архитектура $(uname -m)"; fi
  fi
  printf 'export CHROMEWEBDRIVER=%s\nexport GECKOWEBDRIVER=%s\n' "$BIN" "$BIN" > $PROFILED/webdrivers.sh
fi

# ---------- дополнительные стеки (паритет с GitHub-hosted образами) ----------
ensure_jdk() { have java || { warn "JDK не найден — ставлю OpenJDK 17"; if have apt-get; then pkg_install openjdk-17-jdk; else pkg_install java-17-openjdk-devel; fi; }; }
dl_gh_asset() { # repo, шаблон имени (grep -E) -> URL последнего релиза
  curl -fsSL "https://api.github.com/repos/$1/releases/latest" | jq -r --arg re "$2" '.assets[]|select(.name|test($re))|.browser_download_url' | head -n1
}
svc_off() { have systemctl && systemctl disable --now "$@" >/dev/null 2>&1 || true; }

if section jdks "Temurin JDK $(vtitle jdks)"; then
  case $(uname -m) in x86_64) JA=x64; JS=X64 ;; aarch64) JA=aarch64; JS=ARM64 ;; *) JA=""; JS="" ;; esac
  if [[ -n $JA ]]; then
    : > $PROFILED/java-homes.sh
    for v in $(vlist jdks); do
      d=/usr/lib/jvm/temurin-$v-jdk
      if [[ ! -x $d/bin/java ]]; then
        JJ=$(curl -fsSL "https://api.adoptium.net/v3/assets/latest/$v/hotspot?architecture=$JA&image_type=jdk&os=linux&vendor=eclipse") || JJ='[]'
        JU=$(jq -r '.[0].binary.package.link // empty' <<<"$JJ"); JH=$(jq -r '.[0].binary.package.checksum // empty' <<<"$JJ")
        if [[ -z $JU ]]; then warn "JDK $v: $(_l 'нет сборки Temurin' 'no Temurin build')"; continue; fi
        run curl -fsSL -o "$TMPD/jdk.tar.gz" "$JU" || { warn "JDK $v $(_l 'не скачался' 'download failed')"; continue; }
        sha256_check "$TMPD/jdk.tar.gz" "$JH"
        rm -rf "$d"; mkdir -p "$d"; tar -xz -C "$d" --strip-components=1 -f "$TMPD/jdk.tar.gz"; rm -f "$TMPD/jdk.tar.gz"
      fi
      echo "export JAVA_HOME_${v}_${JS}=$d" >> $PROFILED/java-homes.sh
      # версия для кэша: 17.0.13+11 → 17.0.13-11, 1.8.0_432-b06 → 8.0.432-6 (как у setup-java)
      JR=$(sed -n 's/^JAVA_RUNTIME_VERSION="\(.*\)"/\1/p' "$d/release" 2>/dev/null); JR=${JR%-LTS}
      if [[ $JR =~ ^1\.8\.0_([0-9]+)-b0*([0-9]+) ]]; then JR="8.0.${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
      elif [[ $JR =~ ^([0-9][0-9.]*)\+([0-9]+) ]]; then m=${BASH_REMATCH[1]}; [[ $m == *.* ]] || m="$m.0.0"; JR="$m-${BASH_REMATCH[2]}"
      else JR=""; fi
      [[ -n $JR ]] && { tc_has Java_Temurin-Hotspot_jdk "$JR" || tc_put Java_Temurin-Hotspot_jdk "$JR" "$d" link; }
      if [[ $v == "${DEFV[jdks]}" ]]; then
        log "$(_l 'JDK по умолчанию' 'Default JDK'): $v ($d)"
        echo "export JAVA_HOME=$d" >> $PROFILED/java-homes.sh
        sed -i '/^JAVA_HOME=/d' $ENVF 2>/dev/null || true; echo "JAVA_HOME=$d" >> $ENVF; manifest_add env JAVA_HOME "$ENVF"
        for b in java javac jar jarsigner javadoc jshell keytool jcmd jps; do [[ -x $d/bin/$b ]] && ln -sf "$d/bin/$b" "$PREFIX/bin/$b"; done
      fi
    done
  else warn "JDK: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section dotnetall ".NET SDK $(vtitle dotnetall)"; then
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o $TMPD/dotnet-install.sh
  for ch in $(vlist dotnetall); do run bash $TMPD/dotnet-install.sh --channel "$ch" --install-dir $SHAREP/dotnet || warn ".NET $ch не установился"; done
  rm -f $TMPD/dotnet-install.sh; ln -sf $SHAREP/dotnet/dotnet $PREFIX/bin/dotnet
  $SHAREP/dotnet/dotnet tool install nbgv --tool-path $PREFIX/bin 2>/dev/null || true
fi

if section kotlin "Kotlin" && ! present kotlinc; then
  ensure_jdk
  KU=$(dl_gh_asset JetBrains/kotlin '^kotlin-compiler-[0-9.]+\.zip$')
  run curl -fsSL -o $TMPD/kotlin.zip "$KU"; rm -rf $OPT/kotlinc; unzip -oq $TMPD/kotlin.zip -d $OPT; rm -f $TMPD/kotlin.zip
  for b in kotlinc kotlin kotlin-dce-js; do [[ -x $OPT/kotlinc/bin/$b ]] && ln -sf $OPT/kotlinc/bin/$b $PREFIX/bin/$b; done
fi

if section swift "Swift (swift.org, только Ubuntu)" && ! present swift; then
  . /etc/os-release
  if [[ ${ID:-} == ubuntu ]]; then
    pkg_install binutils libcurl4-openssl-dev libxml2-dev libedit-dev libsqlite3-dev libncurses-dev libpython3-dev tzdata unzip zlib1g-dev git gnupg2 || true
    SV=$(curl -fsSL https://www.swift.org/api/v1/install/releases.json | jq -r '.[-1].name')
    [[ $(uname -m) == aarch64 ]] && SUF=-aarch64 || SUF=""
    DIRP=ubuntu${VERSION_ID//./}$SUF; FILEP=ubuntu$VERSION_ID$SUF
    run_sh "curl -fsSL 'https://download.swift.org/swift-$SV-release/$DIRP/swift-$SV-RELEASE/swift-$SV-RELEASE-$FILEP.tar.gz' | tar -xz -C $OPT" \
      && ln -sfn "$OPT/swift-$SV-RELEASE-$FILEP/usr/bin" $OPT/swift-bin \
      || warn "Swift не установился (проверьте поддержку вашей версии Ubuntu на swift.org)"
    [[ -d $OPT/swift-bin ]] && for b in $OPT/swift-bin/*; do ln -sf "$b" "$PREFIX/bin/$(basename "$b")"; done
  else warn "Swift: автоматическая установка только для Ubuntu"; fi
fi

if section bazel "Bazelisk (bazel)" && ! present bazelisk; then
  BU=$(dl_gh_asset bazelbuild/bazelisk "^bazelisk-linux-$ARCH_GO\$")
  run curl -fsSL -o $PREFIX/bin/bazelisk "$BU"; chmod +x $PREFIX/bin/bazelisk; ln -sf $PREFIX/bin/bazelisk $PREFIX/bin/bazel
fi

if section homebrew "Homebrew (пользователь linuxbrew; в PATH не добавляется)" && ! present /home/linuxbrew/.linuxbrew/bin/brew; then
  id linuxbrew >/dev/null 2>&1 || useradd -m -s /bin/bash linuxbrew
  pkg_install procps file
  run_sh 'sudo -u linuxbrew -H env NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' || warn "Homebrew не установился"
  log 'Для использования: eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"'
fi

if section haskell "Haskell (ghcup: GHC, Cabal, Stack)" && ! present $OPT/ghcup/.ghcup/bin/ghc $OPT/ghcup/.ghcup/bin/ghcup; then
  if have apt-get; then pkg_install libgmp-dev libffi-dev libncurses-dev zlib1g-dev; elif have dnf || have yum; then pkg_install gmp-devel libffi-devel ncurses-devel zlib-devel; fi
  export GHCUP_INSTALL_BASE_PREFIX=$OPT/ghcup BOOTSTRAP_HASKELL_NONINTERACTIVE=1 BOOTSTRAP_HASKELL_INSTALL_STACK=1 BOOTSTRAP_HASKELL_ADJUST_BASHRC=0
  run_sh 'curl -fsSL https://get-ghcup.haskell.org | sh' || warn "ghcup не установился"
  for b in $OPT/ghcup/.ghcup/bin/*; do [[ -x $b ]] && ln -sf "$b" "$PREFIX/bin/$(basename "$b" | sed 's/-[0-9][0-9.]*$//')"; done
fi

if section julia "Julia" && ! present julia; then
  case $(uname -m) in x86_64) JU=x64; JF=x86_64 ;; aarch64) JU=aarch64; JF=aarch64 ;; *) JU="" ;; esac
  if [[ -n $JU ]]; then
    JV=$(curl -fsSL https://api.github.com/repos/JuliaLang/julia/releases/latest | jq -r .tag_name | sed 's/^v//'); JM=${JV%.*}
    mkdir -p $OPT/julia; run_sh "curl -fsSL 'https://julialang-s3.julialang.org/bin/linux/$JU/$JM/julia-$JV-linux-$JF.tar.gz' | tar -xz -C $OPT/julia --strip-components=1"
    ln -sf $OPT/julia/bin/julia $PREFIX/bin/julia
  else warn "Julia: неподдерживаемая архитектура"; fi
fi

if section r "R" && ! present R; then
  if have apt-get; then pkg_install r-base r-base-dev
  elif have dnf || have yum; then pkg_install R
  elif have zypper; then pkg_install R-base
  elif have pacman; then pkg_install r
  else warn "R: неизвестный пакетный менеджер"; fi
fi

if section fortran "Fortran (gfortran)" && ! present gfortran; then
  if have apt-get; then pkg_install gfortran; elif have dnf || have yum || have zypper; then pkg_install gcc-gfortran; elif have pacman; then pkg_install gcc-fortran; fi
fi

if section miniconda "Miniconda ($SHAREP/miniconda, в PATH не добавляется)" && ! present $SHAREP/miniconda; then
  case $(uname -m) in x86_64) MA=x86_64 ;; aarch64) MA=aarch64 ;; *) MA="" ;; esac
  if [[ -n $MA ]]; then
    run curl -fsSL -o $TMPD/miniconda.sh "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-$MA.sh"
    bash $TMPD/miniconda.sh -b -p $SHAREP/miniconda; rm -f $TMPD/miniconda.sh
    echo "export CONDA=$SHAREP/miniconda" > $PROFILED/conda-home.sh
  else warn "Miniconda: неподдерживаемая архитектура"; fi
fi

if section pipx "pipx" && ! present pipx; then
  if have apt-get; then pkg_install pipx; elif have dnf || have yum; then pkg_install pipx; else python3 -m pip install --quiet --disable-pip-version-check --no-input --break-system-packages pipx || pip3 install --quiet --disable-pip-version-check --no-input pipx; fi
fi

if section vcpkg "vcpkg ($PREFIX/share/vcpkg)" && ! present $PREFIX/share/vcpkg; then
  run git clone --depth 1 https://github.com/microsoft/vcpkg $PREFIX/share/vcpkg
  run $PREFIX/share/vcpkg/bootstrap-vcpkg.sh -disableMetrics && ln -sf $PREFIX/share/vcpkg/vcpkg $PREFIX/bin/vcpkg
  echo "export VCPKG_INSTALLATION_ROOT=$PREFIX/share/vcpkg" > $PROFILED/vcpkg.sh
fi

if section ant "Apache Ant" && ! present ant; then ensure_jdk; pkg_install ant; fi

if section sbt "sbt" && ! present sbt; then
  ensure_jdk
  SU=$(dl_gh_asset sbt/sbt '^sbt-[0-9.]+\.tgz$')
  run_sh "curl -fsSL '$SU' | tar -xz -C $OPT" && ln -sf $OPT/sbt/bin/sbt $PREFIX/bin/sbt
fi

if section databases "PostgreSQL, MySQL, sqlite3 (службы отключены; запуск: systemctl start postgresql / mysql)"; then
  if have apt-get; then pkg_install postgresql mysql-server sqlite3
  elif have dnf || have yum; then pkg_install postgresql-server mysql-server sqlite
  else warn "Базы данных: поддерживаются apt и dnf/yum"; fi
  svc_off postgresql mysql mysqld
fi

if section webservers "nginx, Apache (службы отключены)"; then
  if have apt-get; then pkg_install nginx apache2; svc_off nginx apache2
  elif have dnf || have yum; then pkg_install nginx httpd; svc_off nginx httpd
  else warn "Веб-серверы: поддерживаются apt и dnf/yum"; fi
fi

if section ansible "Ansible (venv $OPT/ansible)" && ! present ansible; then
  run python3 -m venv $OPT/ansible && run $OPT/ansible/bin/pip install --quiet --disable-pip-version-check --no-input ansible
  for b in ansible ansible-playbook ansible-galaxy ansible-vault; do ln -sf $OPT/ansible/bin/$b $PREFIX/bin/$b; done
fi

if section bicep "Bicep" && ! present bicep; then
  case $(uname -m) in x86_64) BA=x64 ;; aarch64) BA=arm64 ;; *) BA="" ;; esac
  [[ -n $BA ]] && { run curl -fsSL -o $PREFIX/bin/bicep "https://github.com/Azure/bicep/releases/latest/download/bicep-linux-$BA"; chmod +x $PREFIX/bin/bicep; } || warn "Bicep: неподдерживаемая архитектура"
fi

if section azcopy "AzCopy" && ! present azcopy; then
  AU=https://aka.ms/downloadazcopy-v10-linux; [[ $(uname -m) == aarch64 ]] && AU=https://aka.ms/downloadazcopy-v10-linux-arm64
  rm -rf $TMPD/azcopy-dl; mkdir -p $TMPD/azcopy-dl; run_sh "curl -fsSL '$AU' | tar -xz -C $TMPD/azcopy-dl"
  install -m 0755 $TMPD/azcopy-dl/azcopy_linux_*/azcopy $PREFIX/bin/azcopy; ln -sf $PREFIX/bin/azcopy $PREFIX/bin/azcopy10; rm -rf $TMPD/azcopy-dl
fi

if section sam "AWS SAM CLI + Session Manager plugin" && ! present sam; then
  case $(uname -m) in x86_64) SA=x86_64; SP=ubuntu_64bit ;; aarch64) SA=arm64; SP=ubuntu_arm64 ;; *) SA=""; SP="" ;; esac
  if [[ -n $SA ]]; then
    run curl -fsSL -o $TMPD/sam.zip "https://github.com/aws/aws-sam-cli/releases/latest/download/aws-sam-cli-linux-$SA.zip"
    rm -rf $TMPD/sam-install; unzip -oq $TMPD/sam.zip -d $TMPD/sam-install; $TMPD/sam-install/install --update; rm -rf $TMPD/sam-install $TMPD/sam.zip
    if have apt-get; then
      run curl -fsSL -o $TMPD/ssm.deb "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/$SP/session-manager-plugin.deb"
      run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold $TMPD/ssm.deb || warn "session-manager-plugin не установился"; rm -f $TMPD/ssm.deb
    else warn "Session Manager plugin: автоматическая установка только для apt"; fi
  else warn "SAM CLI: неподдерживаемая архитектура"; fi
fi

if section kind "Kind, Minikube, Kustomize"; then
  have kind || { KU=$(dl_gh_asset kubernetes-sigs/kind "^kind-linux-$ARCH_GO\$"); run curl -fsSL -o $PREFIX/bin/kind "$KU"; chmod +x $PREFIX/bin/kind; }
  have minikube || { run curl -fsSL -o $PREFIX/bin/minikube "https://storage.googleapis.com/minikube/releases/latest/minikube-linux-$ARCH_GO"; chmod +x $PREFIX/bin/minikube; }
  have kustomize || run_sh "cd '$BIN' && curl -fsSL https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh | bash"
fi

if section azdevops "Расширение azure-devops для Azure CLI"; then
  have az && az extension add -n azure-devops --yes || warn "az не найден — расширение не установлено"
fi

if section selenium "Selenium server ($SHAREP/java/selenium-server.jar)"; then
  ensure_jdk
  SJ=$(dl_gh_asset SeleniumHQ/selenium '^selenium-server-[0-9.]+\.jar$')
  mkdir -p $SHAREP/java; run curl -fsSL -o $SHAREP/java/selenium-server.jar "$SJ"
  echo "export SELENIUM_JAR_PATH=$SHAREP/java/selenium-server.jar" > $PROFILED/selenium.sh
fi

if section edge "Microsoft Edge" && ! present microsoft-edge microsoft-edge-stable; then
  if [[ $(uname -m) == x86_64 ]] && have apt-get; then
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o /usr/share/keyrings/microsoft-edge.gpg
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-edge.gpg] https://packages.microsoft.com/repos/edge stable main" > /etc/apt/sources.list.d/microsoft-edge.list
    run apt-get update -y && run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold microsoft-edge-stable
    EV=$(microsoft-edge --version 2>/dev/null | grep -oE '[0-9.]+' | head -n1)
    if [[ -n $EV ]]; then
      run curl -fsSL -o $TMPD/edgedriver.zip "https://msedgedriver.microsoft.com/$EV/edgedriver_linux64.zip" && unzip -oq $TMPD/edgedriver.zip msedgedriver -d $PREFIX/bin && chmod +x $PREFIX/bin/msedgedriver || warn "msedgedriver не установился"
      rm -f $TMPD/edgedriver.zip; echo "export EDGEWEBDRIVER=$BIN" > $PROFILED/edgedriver.sh
    fi
  else warn "Edge: автоматическая установка только для apt/x86_64"; fi
fi

if section imagemagick "ImageMagick" && ! present convert magick; then pkg_install imagemagick || pkg_install ImageMagick; fi

if section androidextra "Android: дополнительные платформы, build-tools, CMake и эмулятор" && [[ -x $OPT/android-sdk/cmdline-tools/latest/bin/sdkmanager ]]; then
  sdkm_install "emulator" "platforms;android-35" "platforms;android-36" "build-tools;35.0.0" "build-tools;36.0.0" "cmake;3.31.5" "extras;google;m2repository" "extras;android;m2repository" "extras;google;google_play_services"
fi

if section npmtools "Node-инструменты: newman, lerna, parcel, yarn"; then
  have npm && run npm install -g --no-fund --no-audit newman lerna parcel yarn || warn "npm не найден"
fi

if section pulumi "Pulumi" && ! present pulumi; then
  run_sh "curl -fsSL https://get.pulumi.com | sh -s -- --install-root '$OPT/pulumi' --no-edit-path"
  for b in $OPT/pulumi/bin/*; do ln -sf "$b" "$PREFIX/bin/$(basename "$b")"; done
fi

if section fastlane "Fastlane" && ! present fastlane; then
  have gem && run gem install fastlane --no-document || warn "gem не найден"
fi

# ---------- третья волна: остальное из hosted-образов и инструменты сверх них ----------
gh_install() { # имя репозиторий regex-имени-ассета: скачать бинарник из последнего релиза GitHub в $PREFIX/bin
  local name=$1 repo=$2 re=$3 url tmp f
  have "$name" && return 0
  url=$(dl_gh_asset "$repo" "$re"); [[ -n $url ]] || { warn "$name: подходящий релиз не найден ($repo)"; return 0; }
  tmp=$(mktemp -d); run curl -fsSL -o "$tmp/dl" "$url" || { warn "$name: не скачался"; rm -rf "$tmp"; return 0; }
  case $url in *.tar.gz|*.tgz) tar -xzf "$tmp/dl" -C "$tmp" ;; *.zip) unzip -oq "$tmp/dl" -d "$tmp" ;; *) cp "$tmp/dl" "$tmp/$name" ;; esac
  f=$(find "$tmp" -type f -name "$name" | head -n1)
  if [[ -n $f ]]; then install -m 0755 "$f" "$PREFIX/bin/$name"; else warn "$name: бинарник не найден в архиве"; fi
  rm -rf "$tmp"
}
AX=$(uname -m)   # x86_64 | aarch64

if section gccs "Дополнительные версии GCC/G++/gfortran (12, 13, 14)"; then
  if have apt-get; then for v in 12 13 14; do pkg_install "gcc-$v" "g++-$v" "gfortran-$v" || warn "GCC $v недоступен в этом дистрибутиве"; done
  else warn "GCC: несколько версий — только apt"; fi
fi

if section nvm "nvm и n" && ! present $PREFIX/nvm; then
  mkdir -p $PREFIX/nvm
  run_sh "curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/master/install.sh | NVM_DIR='$PREFIX/nvm' PROFILE=/dev/null bash"
  printf 'export NVM_DIR=%s\n[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"\n' "$PREFIX/nvm" > $PROFILED/nvm.sh
  have npm && run npm install -g --no-fund --no-audit n || warn "n не установлен (нужен Node: --node)"
fi

if section pythons "Python $(vtitle pythons) (uv), PyPy, Poetry"; then
  install_uv || warn "uv $(_l 'не установлен' 'not installed')"
  export UV_PYTHON_INSTALL_DIR=$OPT/uv-python UV_TOOL_DIR=$OPT/uv-tools UV_TOOL_BIN_DIR=$PREFIX/bin
  printf 'export UV_PYTHON_INSTALL_DIR=%s\n' "$OPT/uv-python" > $PROFILED/uv.sh
  if have uv; then
    for v in $(vlist pythons); do
      run uv python install "$v" || { warn "Python $v $(_l 'не установился' 'failed to install')"; continue; }
      PX=$(uv python find --managed-python "$v" 2>/dev/null) || { warn "Python $v: $(_l 'не найден после установки' 'not found after install')"; continue; }
      PX=$(readlink -f "$PX"); PR=$(dirname "$(dirname "$PX")"); PF=$("$PX" -c 'import platform; print(platform.python_version())')
      # копия в кэш инструментов без пометки EXTERNALLY-MANAGED: в задачах pip install работает как на GitHub-hosted
      if ! tc_has Python "$PF"; then
        tc_put Python "$PF" "$PR" copy
        rm -f "$TOOLCACHE/Python/$PF/$TCA"/lib/python*/EXTERNALLY-MANAGED
      fi
      ln -sf "$TOOLCACHE/Python/$PF/$TCA/bin/python$v" "$PREFIX/bin/python$v"
      if [[ $v == "${DEFV[pythons]}" ]]; then
        log "$(_l 'Python по умолчанию' 'Default Python'): $PF ($PREFIX/bin/python, python3, pip, pip3)"
        for b in python python3 pip pip3; do ln -sf "$TOOLCACHE/Python/$PF/$TCA/bin/$b" "$PREFIX/bin/$b"; done
      fi
    done
    run uv python install pypy3.10 pypy3.11 || warn "PyPy $(_l 'не установился' 'failed to install')"
    have poetry || run uv tool install poetry || warn "poetry не установился"
  fi
fi

if section phpextras "PHPUnit, Xdebug, PCOV"; then
  have apt-get && { pkg_install php-xdebug php-pcov || warn "xdebug/pcov недоступны"; }
  if have composer; then
    COMPOSER_HOME=$OPT/composer composer global require phpunit/phpunit --no-interaction && ln -sf $OPT/composer/vendor/bin/phpunit $PREFIX/bin/phpunit
  else warn "composer не найден (--php)"; fi
fi

if section codeql "CodeQL bundle (~1 ГБ)" && ! present $OPT/codeql; then
  CQ=$(dl_gh_asset github/codeql-action '^codeql-bundle-linux64\.tar\.gz$')
  [[ -n $CQ ]] && { run_sh "curl -fsSL '$CQ' | tar -xz -C $OPT" && ln -sf $OPT/codeql/codeql $PREFIX/bin/codeql; } || warn "CodeQL не установился"
fi

if section pwshmodules "Модули PowerShell: Az, Microsoft.Graph"; then
  have pwsh && run pwsh -NoProfile -Command "Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Az,Microsoft.Graph -Scope AllUsers -Force -SkipPublisherCheck" || warn "pwsh не найден (--pwsh) или модули не установились"
fi

if section security "Безопасность: trivy, grype, syft, cosign, hadolint, gitleaks"; then
  case $AX in x86_64) TA=64bit; HA=x86_64; GA=x64 ;; *) TA=ARM64; HA=arm64; GA=arm64 ;; esac
  gh_install trivy aquasecurity/trivy "^trivy_[0-9.]+_Linux-$TA\\.tar\\.gz\$"
  gh_install grype anchore/grype "^grype_[0-9.]+_linux_$ARCH_GO\\.tar\\.gz\$"
  gh_install syft anchore/syft "^syft_[0-9.]+_linux_$ARCH_GO\\.tar\\.gz\$"
  gh_install cosign sigstore/cosign "^cosign-linux-$ARCH_GO\$"
  gh_install hadolint hadolint/hadolint "^hadolint-Linux-$HA\$"
  gh_install gitleaks gitleaks/gitleaks "^gitleaks_[0-9.]+_linux_$GA\\.tar\\.gz\$"
fi

if section k8stools "Kubernetes: k9s, argocd, flux, skaffold"; then
  gh_install k9s derailed/k9s "^k9s_Linux_$ARCH_GO\\.tar\\.gz\$"
  gh_install argocd argoproj/argo-cd "^argocd-linux-$ARCH_GO\$"
  gh_install flux fluxcd/flux2 "^flux_[0-9.]+_linux_$ARCH_GO\\.tar\\.gz\$"
  gh_install skaffold GoogleContainerTools/skaffold "^skaffold-linux-$ARCH_GO\$"
fi

if section iactools "IaC: tflint, terragrunt, terraform-docs, checkov"; then
  gh_install tflint terraform-linters/tflint "^tflint_linux_$ARCH_GO\\.zip\$"
  gh_install terragrunt gruntwork-io/terragrunt "^terragrunt_linux_$ARCH_GO\$"
  gh_install terraform-docs terraform-docs/terraform-docs "^terraform-docs-v[0-9.]+-linux-$ARCH_GO\\.tar\\.gz\$"
  if ! have checkov; then run python3 -m venv $OPT/checkov && run $OPT/checkov/bin/pip install --quiet --disable-pip-version-check --no-input checkov && ln -sf $OPT/checkov/bin/checkov $PREFIX/bin/checkov || warn "checkov не установился"; fi
fi

if section golangci "golangci-lint"; then
  gh_install golangci-lint golangci/golangci-lint "^golangci-lint-[0-9.]+-linux-$ARCH_GO\\.tar\\.gz\$"
fi

if section buildcache "ccache, sccache"; then
  pkg_install ccache || warn "ccache недоступен"
  gh_install sccache mozilla/sccache "^sccache-v[0-9.]+-$AX-unknown-linux-musl\\.tar\\.gz\$"
fi

if section webtools "pnpm, Deno, Bun"; then
  case $AX in x86_64) WA=x64 ;; *) WA=arm64 ;; esac
  gh_install pnpm pnpm/pnpm "^pnpm-linux-$WA\$"
  gh_install deno denoland/deno "^deno-$AX-unknown-linux-gnu\\.zip\$"
  gh_install bun oven-sh/bun "^bun-linux-$([[ $AX == x86_64 ]] && echo x64 || echo aarch64)\\.zip\$"
fi

if section zig "Zig" && ! present zig; then
  ZU=$(curl -fsSL https://ziglang.org/download/index.json | jq -r --arg a "$AX-linux" 'to_entries|map(select(.key!="master"))|.[0].value[$a].tarball')
  [[ -n $ZU && $ZU != null ]] && { mkdir -p $OPT/zig; run_sh "curl -fsSL '$ZU' | tar -xJ -C $OPT/zig --strip-components=1"; ln -sf $OPT/zig/zig $PREFIX/bin/zig; } || warn "Zig не установился"
fi

if section lua "Lua, LuaRocks" && ! present lua; then
  if have apt-get; then pkg_install lua5.4 luarocks; elif have dnf || have yum || have zypper; then pkg_install lua luarocks; elif have pacman; then pkg_install lua luarocks; fi
fi

if section erlang "Erlang и Elixir" && ! present erl; then
  if have apt-get; then pkg_install erlang elixir; elif have dnf || have yum; then pkg_install erlang elixir; elif have pacman; then pkg_install erlang elixir; elif have zypper; then pkg_install erlang elixir; fi
fi

if section clojure "Clojure, Leiningen" && ! present clojure; then
  ensure_jdk
  if have apt-get; then pkg_install clojure leiningen; else warn "Clojure: автоматическая установка только для apt"; fi
fi

if section ocaml "OCaml и opam" && ! present ocaml; then
  if have apt-get; then pkg_install ocaml opam; elif have dnf || have yum || have zypper; then pkg_install ocaml opam; elif have pacman; then pkg_install ocaml opam; fi
fi

if section flutter "Flutter / Dart (stable)" && ! present $OPT/flutter; then
  pkg_install clang cmake ninja-build pkg-config libgtk-3-dev 2>/dev/null || true
  run git clone --depth 1 -b stable https://github.com/flutter/flutter.git $OPT/flutter
  ln -sf $OPT/flutter/bin/flutter $PREFIX/bin/flutter; ln -sf $OPT/flutter/bin/dart $PREFIX/bin/dart
  git config --system --add safe.directory $OPT/flutter
  flutter --disable-analytics >/dev/null 2>&1 || true; run flutter precache || warn "flutter precache завершился с ошибкой"
fi

if section playwright "Playwright (браузеры в $OPT/ms-playwright)"; then
  if have npm; then
    run npm install -g --no-fund --no-audit playwright && run env PLAYWRIGHT_BROWSERS_PATH=$OPT/ms-playwright playwright install --with-deps chromium firefox webkit || warn "playwright install завершился с ошибкой"
    echo "export PLAYWRIGHT_BROWSERS_PATH=$OPT/ms-playwright" > $PROFILED/playwright.sh
  else warn "npm не найден (--node)"; fi
fi

if section redis "Redis (служба отключена)"; then
  if have apt-get; then pkg_install redis-server; svc_off redis-server redis; elif have dnf || have yum; then pkg_install redis; svc_off redis; elif have pacman; then pkg_install redis; svc_off redis; fi
fi

if section mongodb "MongoDB (служба отключена)" && ! present mongod; then
  if have apt-get; then
    . /etc/os-release
    curl -fsSL https://pgp.mongodb.com/server-8.0.asc | gpg --dearmor --yes -o /usr/share/keyrings/mongodb-server-8.0.gpg
    echo "deb [signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg] https://repo.mongodb.org/apt/${ID} ${VERSION_CODENAME}/mongodb-org/8.0 $([[ $ID == ubuntu ]] && echo multiverse || echo main)" > /etc/apt/sources.list.d/mongodb-org-8.0.list
    run apt-get update -y && run apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold mongodb-org || warn "MongoDB не установился (проверьте поддержку дистрибутива)"
    svc_off mongod
  else warn "MongoDB: автоматическая установка только для apt"; fi
fi

if section rabbitmq "RabbitMQ (служба отключена)"; then
  if have apt-get || have dnf || have yum || have zypper || have pacman; then pkg_install rabbitmq-server || warn "rabbitmq-server недоступен"; svc_off rabbitmq-server; fi
fi

if section docs "Документация: pandoc, graphviz, doxygen, protobuf, sphinx"; then
  pkg_install pandoc graphviz doxygen || warn "часть пакетов документации недоступна"
  if have apt-get; then pkg_install protobuf-compiler python3-sphinx || true; elif have dnf || have yum; then pkg_install protobuf-compiler python3-sphinx || true; fi
fi

if section latex "LaTeX (texlive, большой объём)"; then
  if have apt-get; then pkg_install texlive-latex-base texlive-latex-extra texlive-fonts-recommended texlive-xetex latexmk
  elif have dnf || have yum; then pkg_install texlive-scheme-medium latexmk
  else warn "LaTeX: поддерживаются apt и dnf"; fi
fi

if section INSTALLERS "Инструменты создания пакетов (.deb, AppImage)"; then
  if have apt-get; then pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils libfuse2 2>/dev/null || pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils libfuse2t64
  else pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils || warn "dpkg-dev недоступен в репозиториях этого дистрибутива"; fi
  if ! have appimagetool; then
    case $(uname -m) in x86_64) AT=x86_64 ;; aarch64) AT=aarch64 ;; armv7l) AT=armhf ;; *) AT="" ;; esac
    if [[ -n $AT ]]; then
      run curl -fsSL -o $PREFIX/bin/appimagetool "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$AT.AppImage"
      chmod +x $PREFIX/bin/appimagetool
      log "appimagetool установлен. В контейнерах/без FUSE запускайте с APPIMAGE_EXTRACT_AND_RUN=1"
    else warn "appimagetool: неподдерживаемая архитектура $(uname -m)"; fi
  fi
fi

