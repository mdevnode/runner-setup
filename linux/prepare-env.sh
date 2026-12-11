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
ARGV=("$@"); i=0
while (( i < ${#ARGV[@]} )); do
  a=${ARGV[i]}; i=$((i+1)); val=""; hasval=0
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

# ── кэш инструментов раннера (tool cache) ──
# Раскладка как у GitHub-hosted: $TOOLCACHE/<Инструмент>/<версия>/<arch> + файл <arch>.complete.
# setup-python/node/java/go сначала ищут версию здесь и только потом скачивают.
TOOLCACHE=${AGENT_TOOLSDIRECTORY:-/opt/hostedtoolcache}
case $ARCH_GH in x64) TCA=x64 ;; arm64) TCA=arm64 ;; *) TCA=arm ;; esac
TC_READY=0
tc_init() { # каталог и переменные окружения (раннер читает их при старте; github-runner.sh пишет их и в .env)
  (( TC_READY )) && return 0; TC_READY=1
  mkdir -p "$TOOLCACHE"; chmod 755 "$TOOLCACHE"
  printf 'export AGENT_TOOLSDIRECTORY=%s\nexport RUNNER_TOOL_CACHE=%s\n' "$TOOLCACHE" "$TOOLCACHE" > /etc/profile.d/toolcache.sh
  local k; for k in AGENT_TOOLSDIRECTORY RUNNER_TOOL_CACHE; do
    sed -i "/^$k=/d" /etc/environment 2>/dev/null || true; echo "$k=$TOOLCACHE" >> /etc/environment
  done
}
tc_has() { [[ -f $TOOLCACHE/$1/$2/$TCA.complete ]]; }   # tc_has Инструмент версия
tc_put() { # tc_put Инструмент версия КАТАЛОГ [copy|move|link] — положить готовый каталог в кэш
  local dst=$TOOLCACHE/$1/$2/$TCA
  tc_init; rm -rf "$dst" "$dst.complete"; mkdir -p "$(dirname "$dst")"
  case ${4:-move} in copy) cp -a "$3" "$dst" ;; link) ln -sfn "$3" "$dst" ;; *) mv "$3" "$dst" ;; esac
  touch "$dst.complete"; log "$(_l 'в кэше инструментов' 'in the tool cache'): $1 $2 → $dst"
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
  tar -xzf "$TMPD/uv.tar.gz" -C "$TMPD"; install -m 0755 "$TMPD/$t/uv" "$TMPD/$t/uvx" /usr/local/bin/; rm -rf "${TMPD:?}/$t" "${TMPD:?}/uv.tar.gz"
}
NODE_INDEX='[]'
node_resolve() { # 22 → v22.x.y (последний выпуск major-версии); NODE_INDEX загружается заранее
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
go_resolve() { # 1.26 → go1.26.x (последний патч; «1.26.3» — точная версия); GO_JSON загружается заранее
  jq -r --arg v "go$1" '[.[]|select(.stable and (.version==$v or (.version|startswith($v+"."))))][0].version // empty' <<<"$GO_JSON"
}
go_fetch() { # go_fetch go1.X.Y КАТАЛОГ (содержимое архивного каталога go/)
  local f="$1.linux-$ARCH_GO.tar.gz"
  run curl -fsSL -o "$TMPD/$f" "https://go.dev/dl/$f" || return 1
  sha256_check "$TMPD/$f" "$(jq -r --arg f "$f" '.[].files[]|select(.filename==$f)|.sha256' <<<"$GO_JSON" | head -n1)"
  mkdir -p "$2"; tar -xz -C "$2" --strip-components=1 -f "$TMPD/$f"; rm -f "$TMPD/$f"
}

BASE=1
lic_banner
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
    # версия по умолчанию — в /usr/local (как раньше), если там другая major-версия или Node нет
    NV=$(node_resolve "${DEFV[node]}")
    if [[ -n $NV ]] && [[ $(node -v 2>/dev/null | cut -d. -f1) != "v${DEFV[node]}" ]]; then
      log "$(_l 'Node.js по умолчанию' 'Default Node.js'): $NV"
      if tc_has node "${NV#v}"; then cp -a "$TOOLCACHE/node/${NV#v}/$TCA/." /usr/local/
      else node_fetch "$NV" /usr/local; fi
      corepack enable 2>/dev/null || true
    elif [[ -n $NV ]]; then present node; fi
  elif ! present node; then
    NV=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[]|select(.lts!=false)][0].version')
    node_fetch "$NV" /usr/local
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
    if [[ -n $GV && $(/usr/local/go/bin/go env GOVERSION 2>/dev/null) != "$GV" ]]; then
      log "$(_l 'Go по умолчанию' 'Default Go'): $GV"
      rm -rf /usr/local/go
      if tc_has go "${GV#go}"; then cp -a "$TOOLCACHE/go/${GV#go}/$TCA" /usr/local/go; else go_fetch "$GV" /usr/local/go; fi
    elif [[ -n $GV ]]; then present /usr/local/go/bin/go; fi
  elif ! present go; then
    GJ=$(curl -fsSL 'https://go.dev/dl/?mode=json'); GV=$(jq -r '.[0].version' <<<"$GJ")
    run curl -fsSL -o $TMPD/go.tar.gz "https://go.dev/dl/$GV.linux-$ARCH_GO.tar.gz"
    sha256_check $TMPD/go.tar.gz "$(jq -r --arg f "$GV.linux-$ARCH_GO.tar.gz" '.[0].files[]|select(.filename==$f)|.sha256' <<<"$GJ")"
    tar -xz -C /usr/local -f $TMPD/go.tar.gz; rm -f $TMPD/go.tar.gz
  fi
  [[ -x /usr/local/go/bin/go ]] && { ln -sf /usr/local/go/bin/go /usr/local/bin/go; ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt; }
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
  run bash $TMPD/dotnet-install.sh --channel LTS --install-dir /usr/share/dotnet; rm -f $TMPD/dotnet-install.sh
  ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet
fi

if section RUST "Rust" && ! present rustc; then
  export RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo
  run_sh 'curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal -c clippy -c rustfmt --no-modify-path'
  for b in "$CARGO_HOME"/bin/*; do ln -sf "$b" "/usr/local/bin/$(basename "$b")"; done
fi

if section CLOUD "kubectl, Helm"; then
  if ! have kubectl; then
    log "kubectl"
    KV=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    run curl -fsSL -o $TMPD/kubectl "https://dl.k8s.io/release/$KV/bin/linux/$ARCH_GO/kubectl"
    sha256_check $TMPD/kubectl "$(curl -fsSL "https://dl.k8s.io/release/$KV/bin/linux/$ARCH_GO/kubectl.sha256" | cut -d' ' -f1)"
    install -m 0755 $TMPD/kubectl /usr/local/bin/kubectl; rm -f $TMPD/kubectl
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
  unzip -oq $TMPD/terraform.zip terraform -d /usr/local/bin; rm -f $TMPD/terraform.zip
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
    run python3 -m venv /opt/azure-cli && run /opt/azure-cli/bin/pip install --quiet --disable-pip-version-check --no-input azure-cli && ln -sf /opt/azure-cli/bin/az /usr/local/bin/az
  fi
fi

# sdkmanager: только после согласия пользователя (lic_ask android) принять лицензии (ответы «y» из файла на stdin), затем ставить пакеты. После ответов — конец ввода,
# поэтому новый вопрос не ждёт клавиатуру; тайм-аут и «нет вывода 15 мин» снимают зависший sdkmanager/java.
sdkm_install() {
  local s=/opt/android-sdk/cmdline-tools/latest/bin/sdkmanager y=$TMPD/sdkmanager-yes
  lic_ask android || { warn "$(_l 'Android: условия лицензии не приняты, пакеты не устанавливаются' 'Android: license terms not accepted, packages are not installed')"; return 1; }
  printf 'y\n%.0s' {1..200} > "$y"
  RUN_INPUT=$y RUN_TIMEOUT=600 RUN_STALL=300 RUN_BEAT=30 run "$s" --sdk_root=/opt/android-sdk --licenses || true
  RUN_INPUT=$y RUN_TIMEOUT=3600 RUN_STALL=900 RUN_BEAT=30 run "$s" --sdk_root=/opt/android-sdk "$@"
}
if section ANDROID "Android SDK (command-line tools, platform-tools, build-tools 34, platform 34)"; then
  have java || { warn "JDK не найден — ставлю OpenJDK 17"; if have apt-get; then pkg_install openjdk-17-jdk; else pkg_install java-17-openjdk-devel; fi; }
  export ANDROID_HOME=/opt/android-sdk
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
      "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" > /etc/profile.d/android-sdk.sh
    log "ANDROID_HOME=$ANDROID_HOME (переменные в /etc/profile.d/android-sdk.sh; для systemd-раннера добавьте их в окружение сервиса)"
  fi
  if [[ $NDK -eq 1 && -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]]; then
    log "Android NDK 27.3.13750724"
    sdkm_install "ndk;27.3.13750724"
    grep -q ANDROID_NDK_HOME /etc/profile.d/android-sdk.sh 2>/dev/null || \
      printf 'export ANDROID_NDK_HOME=%s/ndk/27.3.13750724\nexport ANDROID_NDK_ROOT=%s/ndk/27.3.13750724\n' "$ANDROID_HOME" "$ANDROID_HOME" >> /etc/profile.d/android-sdk.sh
  fi
fi

if section CHROME "Google Chrome" && ! present google-chrome google-chrome-stable; then
  if [[ $(uname -m) == x86_64 ]] && have apt-get; then
    run curl -fsSL -o $TMPD/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    run apt-get install -y $TMPD/chrome.deb; rm -f $TMPD/chrome.deb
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
    run_sh "curl -fsSL 'https://download.mozilla.org/?product=firefox-latest&os=$FO&lang=en-US' | tar -xJ -C /opt"
    ln -sf /opt/firefox/firefox /usr/local/bin/firefox
  else warn "Firefox: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section GH "GitHub CLI" && ! present gh; then
  case $ARCH_GO in arm) GHA=armv6 ;; *) GHA=$ARCH_GO ;; esac
  GHV=$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | jq -r .tag_name | sed 's/^v//')
  rm -rf $TMPD/gh-dl; mkdir -p $TMPD/gh-dl
  run curl -fsSL -o $TMPD/gh.tar.gz "https://github.com/cli/cli/releases/download/v$GHV/gh_${GHV}_linux_${GHA}.tar.gz"
  sha256_check $TMPD/gh.tar.gz "$(sums_lookup "https://github.com/cli/cli/releases/download/v$GHV/gh_${GHV}_checksums.txt" "gh_${GHV}_linux_${GHA}.tar.gz")"
  tar -xz -C $TMPD/gh-dl -f $TMPD/gh.tar.gz; rm -f $TMPD/gh.tar.gz
  install -m 0755 $TMPD/gh-dl/gh_*/bin/gh /usr/local/bin/gh; rm -rf $TMPD/gh-dl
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
    run curl -fsSL -o /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${ARCH_GO}"; chmod +x /usr/local/bin/yq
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
  rm -rf "/opt/gradle-$GRV"; unzip -oq $TMPD/gradle.zip -d /opt; rm -f $TMPD/gradle.zip
  ln -sfn "/opt/gradle-$GRV" /opt/gradle; ln -sf /opt/gradle/bin/gradle /usr/local/bin/gradle
fi

if section PWSH "PowerShell 7 + модули Pester, PSScriptAnalyzer" && ! present pwsh; then
  case $ARCH_GH in x64) PA=x64 ;; arm64) PA=arm64 ;; *) PA=arm32 ;; esac
  PV=$(curl -fsSL https://api.github.com/repos/PowerShell/PowerShell/releases/latest | jq -r .tag_name | sed 's/^v//')
  mkdir -p /opt/microsoft/powershell/7
  run_sh "curl -fsSL 'https://github.com/PowerShell/PowerShell/releases/download/v$PV/powershell-$PV-linux-$PA.tar.gz' | tar -xz -C /opt/microsoft/powershell/7"
  chmod +x /opt/microsoft/powershell/7/pwsh; ln -sf /opt/microsoft/powershell/7/pwsh /usr/local/bin/pwsh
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
  unzip -oq $TMPD/packer.zip packer -d /usr/local/bin; rm -f $TMPD/packer.zip
fi

if section GCLOUD "Google Cloud CLI" && ! present gcloud; then
  case $(uname -m) in x86_64) GA=x86_64 ;; aarch64) GA=arm ;; *) GA="" ;; esac
  if [[ -n $GA ]]; then
    run_sh "curl -fsSL 'https://dl.google.com/dl/cloudsdk/channels/rapid/downloads/google-cloud-cli-linux-$GA.tar.gz' | tar -xz -C /opt"
    run /opt/google-cloud-sdk/install.sh --quiet --usage-reporting=false --path-update=false --command-completion=false
    for b in gcloud gsutil bq; do ln -sf /opt/google-cloud-sdk/bin/$b /usr/local/bin/$b; done
  else warn "gcloud: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section WEBDRIVERS "ChromeDriver и Geckodriver"; then
  if [[ $(uname -m) == x86_64 ]] && ! have chromedriver; then
    CDU=$(curl -fsSL https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json | jq -r '.channels.Stable.downloads.chromedriver[]|select(.platform=="linux64").url')
    rm -rf $TMPD/cd; mkdir -p $TMPD/cd; run curl -fsSL -o $TMPD/cd.zip "$CDU"; unzip -oq $TMPD/cd.zip -d $TMPD/cd
    install -m 0755 $TMPD/cd/chromedriver-linux64/chromedriver /usr/local/bin/chromedriver; rm -rf $TMPD/cd $TMPD/cd.zip
  elif [[ $(uname -m) != x86_64 ]]; then warn "ChromeDriver для Linux — только x86_64"; fi
  if ! have geckodriver; then
    case $(uname -m) in x86_64) GK=linux64 ;; aarch64) GK=linux-aarch64 ;; *) GK="" ;; esac
    if [[ -n $GK ]]; then
      GKV=$(curl -fsSL https://api.github.com/repos/mozilla/geckodriver/releases/latest | jq -r .tag_name)
      run_sh "curl -fsSL 'https://github.com/mozilla/geckodriver/releases/download/$GKV/geckodriver-$GKV-$GK.tar.gz' | tar -xz -C /usr/local/bin geckodriver"
    else warn "Geckodriver: неподдерживаемая архитектура $(uname -m)"; fi
  fi
  printf 'export CHROMEWEBDRIVER=/usr/local/bin\nexport GECKOWEBDRIVER=/usr/local/bin\n' > /etc/profile.d/webdrivers.sh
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
    : > /etc/profile.d/java-homes.sh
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
      echo "export JAVA_HOME_${v}_${JS}=$d" >> /etc/profile.d/java-homes.sh
      # версия для кэша: 17.0.13+11 → 17.0.13-11, 1.8.0_432-b06 → 8.0.432-6 (как у setup-java)
      JR=$(sed -n 's/^JAVA_RUNTIME_VERSION="\(.*\)"/\1/p' "$d/release" 2>/dev/null); JR=${JR%-LTS}
      if [[ $JR =~ ^1\.8\.0_([0-9]+)-b0*([0-9]+) ]]; then JR="8.0.${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
      elif [[ $JR =~ ^([0-9][0-9.]*)\+([0-9]+) ]]; then m=${BASH_REMATCH[1]}; [[ $m == *.* ]] || m="$m.0.0"; JR="$m-${BASH_REMATCH[2]}"
      else JR=""; fi
      [[ -n $JR ]] && { tc_has Java_Temurin-Hotspot_jdk "$JR" || tc_put Java_Temurin-Hotspot_jdk "$JR" "$d" link; }
      if [[ $v == "${DEFV[jdks]}" ]]; then
        log "$(_l 'JDK по умолчанию' 'Default JDK'): $v ($d)"
        echo "export JAVA_HOME=$d" >> /etc/profile.d/java-homes.sh
        sed -i '/^JAVA_HOME=/d' /etc/environment 2>/dev/null || true; echo "JAVA_HOME=$d" >> /etc/environment
        for b in java javac jar jarsigner javadoc jshell keytool jcmd jps; do [[ -x $d/bin/$b ]] && ln -sf "$d/bin/$b" "/usr/local/bin/$b"; done
      fi
    done
  else warn "JDK: неподдерживаемая архитектура $(uname -m)"; fi
fi

if section dotnetall ".NET SDK $(vtitle dotnetall)"; then
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o $TMPD/dotnet-install.sh
  for ch in $(vlist dotnetall); do run bash $TMPD/dotnet-install.sh --channel "$ch" --install-dir /usr/share/dotnet || warn ".NET $ch не установился"; done
  rm -f $TMPD/dotnet-install.sh; ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet
  /usr/share/dotnet/dotnet tool install nbgv --tool-path /usr/local/bin 2>/dev/null || true
fi

if section kotlin "Kotlin" && ! present kotlinc; then
  ensure_jdk
  KU=$(dl_gh_asset JetBrains/kotlin '^kotlin-compiler-[0-9.]+\.zip$')
  run curl -fsSL -o $TMPD/kotlin.zip "$KU"; rm -rf /opt/kotlinc; unzip -oq $TMPD/kotlin.zip -d /opt; rm -f $TMPD/kotlin.zip
  for b in kotlinc kotlin kotlin-dce-js; do [[ -x /opt/kotlinc/bin/$b ]] && ln -sf /opt/kotlinc/bin/$b /usr/local/bin/$b; done
fi

if section swift "Swift (swift.org, только Ubuntu)" && ! present swift; then
  . /etc/os-release
  if [[ ${ID:-} == ubuntu ]]; then
    pkg_install binutils libcurl4-openssl-dev libxml2-dev libedit-dev libsqlite3-dev libncurses-dev libpython3-dev tzdata unzip zlib1g-dev git gnupg2 || true
    SV=$(curl -fsSL https://www.swift.org/api/v1/install/releases.json | jq -r '.[-1].name')
    [[ $(uname -m) == aarch64 ]] && SUF=-aarch64 || SUF=""
    DIRP=ubuntu${VERSION_ID//./}$SUF; FILEP=ubuntu$VERSION_ID$SUF
    run_sh "curl -fsSL 'https://download.swift.org/swift-$SV-release/$DIRP/swift-$SV-RELEASE/swift-$SV-RELEASE-$FILEP.tar.gz' | tar -xz -C /opt" \
      && ln -sfn "/opt/swift-$SV-RELEASE-$FILEP/usr/bin" /opt/swift-bin \
      || warn "Swift не установился (проверьте поддержку вашей версии Ubuntu на swift.org)"
    [[ -d /opt/swift-bin ]] && for b in /opt/swift-bin/*; do ln -sf "$b" "/usr/local/bin/$(basename "$b")"; done
  else warn "Swift: автоматическая установка только для Ubuntu"; fi
fi

if section bazel "Bazelisk (bazel)" && ! present bazelisk; then
  BU=$(dl_gh_asset bazelbuild/bazelisk "^bazelisk-linux-$ARCH_GO\$")
  run curl -fsSL -o /usr/local/bin/bazelisk "$BU"; chmod +x /usr/local/bin/bazelisk; ln -sf /usr/local/bin/bazelisk /usr/local/bin/bazel
fi

if section homebrew "Homebrew (пользователь linuxbrew; в PATH не добавляется)" && ! present /home/linuxbrew/.linuxbrew/bin/brew; then
  id linuxbrew >/dev/null 2>&1 || useradd -m -s /bin/bash linuxbrew
  pkg_install procps file
  run_sh 'sudo -u linuxbrew -H env NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"' || warn "Homebrew не установился"
  log 'Для использования: eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"'
fi

if section haskell "Haskell (ghcup: GHC, Cabal, Stack)" && ! present /opt/ghcup/.ghcup/bin/ghc /opt/ghcup/.ghcup/bin/ghcup; then
  if have apt-get; then pkg_install libgmp-dev libffi-dev libncurses-dev zlib1g-dev; elif have dnf || have yum; then pkg_install gmp-devel libffi-devel ncurses-devel zlib-devel; fi
  export GHCUP_INSTALL_BASE_PREFIX=/opt/ghcup BOOTSTRAP_HASKELL_NONINTERACTIVE=1 BOOTSTRAP_HASKELL_INSTALL_STACK=1 BOOTSTRAP_HASKELL_ADJUST_BASHRC=0
  run_sh 'curl -fsSL https://get-ghcup.haskell.org | sh' || warn "ghcup не установился"
  for b in /opt/ghcup/.ghcup/bin/*; do [[ -x $b ]] && ln -sf "$b" "/usr/local/bin/$(basename "$b" | sed 's/-[0-9][0-9.]*$//')"; done
fi

if section julia "Julia" && ! present julia; then
  case $(uname -m) in x86_64) JU=x64; JF=x86_64 ;; aarch64) JU=aarch64; JF=aarch64 ;; *) JU="" ;; esac
  if [[ -n $JU ]]; then
    JV=$(curl -fsSL https://api.github.com/repos/JuliaLang/julia/releases/latest | jq -r .tag_name | sed 's/^v//'); JM=${JV%.*}
    mkdir -p /opt/julia; run_sh "curl -fsSL 'https://julialang-s3.julialang.org/bin/linux/$JU/$JM/julia-$JV-linux-$JF.tar.gz' | tar -xz -C /opt/julia --strip-components=1"
    ln -sf /opt/julia/bin/julia /usr/local/bin/julia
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

if section miniconda "Miniconda (/usr/share/miniconda, в PATH не добавляется)" && ! present /usr/share/miniconda; then
  case $(uname -m) in x86_64) MA=x86_64 ;; aarch64) MA=aarch64 ;; *) MA="" ;; esac
  if [[ -n $MA ]]; then
    run curl -fsSL -o $TMPD/miniconda.sh "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-$MA.sh"
    bash $TMPD/miniconda.sh -b -p /usr/share/miniconda; rm -f $TMPD/miniconda.sh
    echo 'export CONDA=/usr/share/miniconda' > /etc/profile.d/conda-home.sh
  else warn "Miniconda: неподдерживаемая архитектура"; fi
fi

if section pipx "pipx" && ! present pipx; then
  if have apt-get; then pkg_install pipx; elif have dnf || have yum; then pkg_install pipx; else python3 -m pip install --quiet --disable-pip-version-check --no-input --break-system-packages pipx || pip3 install --quiet --disable-pip-version-check --no-input pipx; fi
fi

if section vcpkg "vcpkg (/usr/local/share/vcpkg)" && ! present /usr/local/share/vcpkg; then
  run git clone --depth 1 https://github.com/microsoft/vcpkg /usr/local/share/vcpkg
  run /usr/local/share/vcpkg/bootstrap-vcpkg.sh -disableMetrics && ln -sf /usr/local/share/vcpkg/vcpkg /usr/local/bin/vcpkg
  echo 'export VCPKG_INSTALLATION_ROOT=/usr/local/share/vcpkg' > /etc/profile.d/vcpkg.sh
fi

if section ant "Apache Ant" && ! present ant; then ensure_jdk; pkg_install ant; fi

if section sbt "sbt" && ! present sbt; then
  ensure_jdk
  SU=$(dl_gh_asset sbt/sbt '^sbt-[0-9.]+\.tgz$')
  run_sh "curl -fsSL '$SU' | tar -xz -C /opt" && ln -sf /opt/sbt/bin/sbt /usr/local/bin/sbt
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

if section ansible "Ansible (venv /opt/ansible)" && ! present ansible; then
  run python3 -m venv /opt/ansible && run /opt/ansible/bin/pip install --quiet --disable-pip-version-check --no-input ansible
  for b in ansible ansible-playbook ansible-galaxy ansible-vault; do ln -sf /opt/ansible/bin/$b /usr/local/bin/$b; done
fi

if section bicep "Bicep" && ! present bicep; then
  case $(uname -m) in x86_64) BA=x64 ;; aarch64) BA=arm64 ;; *) BA="" ;; esac
  [[ -n $BA ]] && { run curl -fsSL -o /usr/local/bin/bicep "https://github.com/Azure/bicep/releases/latest/download/bicep-linux-$BA"; chmod +x /usr/local/bin/bicep; } || warn "Bicep: неподдерживаемая архитектура"
fi

if section azcopy "AzCopy" && ! present azcopy; then
  AU=https://aka.ms/downloadazcopy-v10-linux; [[ $(uname -m) == aarch64 ]] && AU=https://aka.ms/downloadazcopy-v10-linux-arm64
  rm -rf $TMPD/azcopy-dl; mkdir -p $TMPD/azcopy-dl; run_sh "curl -fsSL '$AU' | tar -xz -C $TMPD/azcopy-dl"
  install -m 0755 $TMPD/azcopy-dl/azcopy_linux_*/azcopy /usr/local/bin/azcopy; ln -sf /usr/local/bin/azcopy /usr/local/bin/azcopy10; rm -rf $TMPD/azcopy-dl
fi

if section sam "AWS SAM CLI + Session Manager plugin" && ! present sam; then
  case $(uname -m) in x86_64) SA=x86_64; SP=ubuntu_64bit ;; aarch64) SA=arm64; SP=ubuntu_arm64 ;; *) SA=""; SP="" ;; esac
  if [[ -n $SA ]]; then
    run curl -fsSL -o $TMPD/sam.zip "https://github.com/aws/aws-sam-cli/releases/latest/download/aws-sam-cli-linux-$SA.zip"
    rm -rf $TMPD/sam-install; unzip -oq $TMPD/sam.zip -d $TMPD/sam-install; $TMPD/sam-install/install --update; rm -rf $TMPD/sam-install $TMPD/sam.zip
    if have apt-get; then
      run curl -fsSL -o $TMPD/ssm.deb "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/$SP/session-manager-plugin.deb"
      run apt-get install -y $TMPD/ssm.deb || warn "session-manager-plugin не установился"; rm -f $TMPD/ssm.deb
    else warn "Session Manager plugin: автоматическая установка только для apt"; fi
  else warn "SAM CLI: неподдерживаемая архитектура"; fi
fi

if section kind "Kind, Minikube, Kustomize"; then
  have kind || { KU=$(dl_gh_asset kubernetes-sigs/kind "^kind-linux-$ARCH_GO\$"); run curl -fsSL -o /usr/local/bin/kind "$KU"; chmod +x /usr/local/bin/kind; }
  have minikube || { run curl -fsSL -o /usr/local/bin/minikube "https://storage.googleapis.com/minikube/releases/latest/minikube-linux-$ARCH_GO"; chmod +x /usr/local/bin/minikube; }
  have kustomize || run_sh 'cd /usr/local/bin && curl -fsSL https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh | bash'
fi

if section azdevops "Расширение azure-devops для Azure CLI"; then
  have az && az extension add -n azure-devops --yes || warn "az не найден — расширение не установлено"
fi

if section selenium "Selenium server (/usr/share/java/selenium-server.jar)"; then
  ensure_jdk
  SJ=$(dl_gh_asset SeleniumHQ/selenium '^selenium-server-[0-9.]+\.jar$')
  mkdir -p /usr/share/java; run curl -fsSL -o /usr/share/java/selenium-server.jar "$SJ"
  echo 'export SELENIUM_JAR_PATH=/usr/share/java/selenium-server.jar' > /etc/profile.d/selenium.sh
fi

if section edge "Microsoft Edge" && ! present microsoft-edge microsoft-edge-stable; then
  if [[ $(uname -m) == x86_64 ]] && have apt-get; then
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o /usr/share/keyrings/microsoft-edge.gpg
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-edge.gpg] https://packages.microsoft.com/repos/edge stable main" > /etc/apt/sources.list.d/microsoft-edge.list
    run apt-get update -y && run apt-get install -y microsoft-edge-stable
    EV=$(microsoft-edge --version 2>/dev/null | grep -oE '[0-9.]+' | head -n1)
    if [[ -n $EV ]]; then
      run curl -fsSL -o $TMPD/edgedriver.zip "https://msedgedriver.microsoft.com/$EV/edgedriver_linux64.zip" && unzip -oq $TMPD/edgedriver.zip msedgedriver -d /usr/local/bin && chmod +x /usr/local/bin/msedgedriver || warn "msedgedriver не установился"
      rm -f $TMPD/edgedriver.zip; echo 'export EDGEWEBDRIVER=/usr/local/bin' > /etc/profile.d/edgedriver.sh
    fi
  else warn "Edge: автоматическая установка только для apt/x86_64"; fi
fi

if section imagemagick "ImageMagick" && ! present convert magick; then pkg_install imagemagick || pkg_install ImageMagick; fi

if section androidextra "Android: дополнительные платформы, build-tools, CMake и эмулятор" && [[ -x /opt/android-sdk/cmdline-tools/latest/bin/sdkmanager ]]; then
  sdkm_install "emulator" "platforms;android-35" "platforms;android-36" "build-tools;35.0.0" "build-tools;36.0.0" "cmake;3.31.5" "extras;google;m2repository" "extras;android;m2repository" "extras;google;google_play_services"
fi

if section npmtools "Node-инструменты: newman, lerna, parcel, yarn"; then
  have npm && run npm install -g --no-fund --no-audit newman lerna parcel yarn || warn "npm не найден"
fi

if section pulumi "Pulumi" && ! present pulumi; then
  run_sh 'curl -fsSL https://get.pulumi.com | sh -s -- --install-root /opt/pulumi --no-edit-path'
  for b in /opt/pulumi/bin/*; do ln -sf "$b" "/usr/local/bin/$(basename "$b")"; done
fi

if section fastlane "Fastlane" && ! present fastlane; then
  have gem && run gem install fastlane --no-document || warn "gem не найден"
fi

# ---------- третья волна: остальное из hosted-образов и инструменты сверх них ----------
gh_install() { # имя репозиторий regex-имени-ассета: скачать бинарник из последнего релиза GitHub в /usr/local/bin
  local name=$1 repo=$2 re=$3 url tmp f
  have "$name" && return 0
  url=$(dl_gh_asset "$repo" "$re"); [[ -n $url ]] || { warn "$name: подходящий релиз не найден ($repo)"; return 0; }
  tmp=$(mktemp -d); run curl -fsSL -o "$tmp/dl" "$url" || { warn "$name: не скачался"; rm -rf "$tmp"; return 0; }
  case $url in *.tar.gz|*.tgz) tar -xzf "$tmp/dl" -C "$tmp" ;; *.zip) unzip -oq "$tmp/dl" -d "$tmp" ;; *) cp "$tmp/dl" "$tmp/$name" ;; esac
  f=$(find "$tmp" -type f -name "$name" | head -n1)
  if [[ -n $f ]]; then install -m 0755 "$f" "/usr/local/bin/$name"; else warn "$name: бинарник не найден в архиве"; fi
  rm -rf "$tmp"
}
AX=$(uname -m)   # x86_64 | aarch64

if section gccs "Дополнительные версии GCC/G++/gfortran (12, 13, 14)"; then
  if have apt-get; then for v in 12 13 14; do pkg_install "gcc-$v" "g++-$v" "gfortran-$v" || warn "GCC $v недоступен в этом дистрибутиве"; done
  else warn "GCC: несколько версий — только apt"; fi
fi

if section nvm "nvm и n" && ! present /usr/local/nvm; then
  mkdir -p /usr/local/nvm
  run_sh 'curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/master/install.sh | NVM_DIR=/usr/local/nvm PROFILE=/dev/null bash'
  printf 'export NVM_DIR=/usr/local/nvm\n[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"\n' > /etc/profile.d/nvm.sh
  have npm && run npm install -g --no-fund --no-audit n || warn "n не установлен (нужен Node: --node)"
fi

if section pythons "Python $(vtitle pythons) (uv), PyPy, Poetry"; then
  install_uv || warn "uv $(_l 'не установлен' 'not installed')"
  export UV_PYTHON_INSTALL_DIR=/opt/uv-python UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin
  printf 'export UV_PYTHON_INSTALL_DIR=/opt/uv-python\n' > /etc/profile.d/uv.sh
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
      ln -sf "$TOOLCACHE/Python/$PF/$TCA/bin/python$v" "/usr/local/bin/python$v"
      if [[ $v == "${DEFV[pythons]}" ]]; then
        log "$(_l 'Python по умолчанию' 'Default Python'): $PF (/usr/local/bin/python, python3, pip, pip3)"
        for b in python python3 pip pip3; do ln -sf "$TOOLCACHE/Python/$PF/$TCA/bin/$b" "/usr/local/bin/$b"; done
      fi
    done
    run uv python install pypy3.10 pypy3.11 || warn "PyPy $(_l 'не установился' 'failed to install')"
    have poetry || run uv tool install poetry || warn "poetry не установился"
  fi
fi

if section phpextras "PHPUnit, Xdebug, PCOV"; then
  have apt-get && { pkg_install php-xdebug php-pcov || warn "xdebug/pcov недоступны"; }
  if have composer; then
    COMPOSER_HOME=/opt/composer composer global require phpunit/phpunit --no-interaction && ln -sf /opt/composer/vendor/bin/phpunit /usr/local/bin/phpunit
  else warn "composer не найден (--php)"; fi
fi

if section codeql "CodeQL bundle (~1 ГБ)" && ! present /opt/codeql; then
  CQ=$(dl_gh_asset github/codeql-action '^codeql-bundle-linux64\.tar\.gz$')
  [[ -n $CQ ]] && { run_sh "curl -fsSL '$CQ' | tar -xz -C /opt" && ln -sf /opt/codeql/codeql /usr/local/bin/codeql; } || warn "CodeQL не установился"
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
  if ! have checkov; then run python3 -m venv /opt/checkov && run /opt/checkov/bin/pip install --quiet --disable-pip-version-check --no-input checkov && ln -sf /opt/checkov/bin/checkov /usr/local/bin/checkov || warn "checkov не установился"; fi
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
  [[ -n $ZU && $ZU != null ]] && { mkdir -p /opt/zig; run_sh "curl -fsSL '$ZU' | tar -xJ -C /opt/zig --strip-components=1"; ln -sf /opt/zig/zig /usr/local/bin/zig; } || warn "Zig не установился"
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

if section flutter "Flutter / Dart (stable)" && ! present /opt/flutter; then
  pkg_install clang cmake ninja-build pkg-config libgtk-3-dev 2>/dev/null || true
  run git clone --depth 1 -b stable https://github.com/flutter/flutter.git /opt/flutter
  ln -sf /opt/flutter/bin/flutter /usr/local/bin/flutter; ln -sf /opt/flutter/bin/dart /usr/local/bin/dart
  git config --system --add safe.directory /opt/flutter
  flutter --disable-analytics >/dev/null 2>&1 || true; run flutter precache || warn "flutter precache завершился с ошибкой"
fi

if section playwright "Playwright (браузеры в /opt/ms-playwright)"; then
  if have npm; then
    run npm install -g --no-fund --no-audit playwright && run env PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright playwright install --with-deps chromium firefox webkit || warn "playwright install завершился с ошибкой"
    echo 'export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright' > /etc/profile.d/playwright.sh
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
    run apt-get update -y && run apt-get install -y mongodb-org || warn "MongoDB не установился (проверьте поддержку дистрибутива)"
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
      run curl -fsSL -o /usr/local/bin/appimagetool "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$AT.AppImage"
      chmod +x /usr/local/bin/appimagetool
      log "appimagetool установлен. В контейнерах/без FUSE запускайте с APPIMAGE_EXTRACT_AND_RUN=1"
    else warn "appimagetool: неподдерживаемая архитектура $(uname -m)"; fi
  fi
fi

