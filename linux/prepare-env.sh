#!/usr/bin/env bash
# Подготовка Linux-хоста к работе раннера.
# Использование: sudo ./prepare-env.sh [--full] [--docker] [--node] [--python] [--go] [--java] [--dotnet] [--rust] [--cloud] [--installers]
#   (без флагов) базовый набор: git, git-lfs, curl, jq, сборочные инструменты, cmake, python3+pip+venv
#   --full       всё перечисленное ниже
#   --docker     Docker Engine + compose + buildx
#   --node       Node.js LTS (+ npm, corepack)
#   --go         последний Go
#   --java       OpenJDK 17 + Maven
#   --dotnet     .NET SDK (LTS)
#   --rust       Rust (rustup, stable) — глобально в /usr/local
#   --cloud      kubectl + Helm
#   --installers инструменты создания пакетов: dpkg-deb (dpkg-dev, fakeroot) для .deb и appimagetool для AppImage
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

DOCKER=0 NODE=0 GO=0 JAVA=0 DOTNET=0 RUST=0 CLOUD=0 INSTALLERS=0
for a in "$@"; do case $a in
  --full) DOCKER=1 NODE=1 GO=1 JAVA=1 DOTNET=1 RUST=1 CLOUD=1 INSTALLERS=1 ;;
  --docker) DOCKER=1 ;; --node) NODE=1 ;; --go) GO=1 ;; --java) JAVA=1 ;;
  --dotnet) DOTNET=1 ;; --rust) RUST=1 ;; --cloud) CLOUD=1 ;; --installers) INSTALLERS=1 ;;
  --python) ;;  # python входит в базовый набор
  -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
  *) die "Неизвестный аргумент: $a" ;;
esac; done
detect_arch
have() { command -v "$1" >/dev/null 2>&1; }

log "Базовый набор"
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
git lfs install --system || warn "git lfs install не удалось"

if [[ $DOCKER -eq 1 ]] && ! have docker; then
  log "Docker"
  curl -fsSL https://get.docker.com | sh
  systemctl enable --now docker 2>/dev/null || true
fi

if [[ $NODE -eq 1 ]] && ! have node; then
  log "Node.js LTS"
  case $ARCH_GH in x64) NA=x64 ;; arm64) NA=arm64 ;; *) NA=armv7l ;; esac
  NV=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[]|select(.lts!=false)][0].version')
  curl -fsSL "https://nodejs.org/dist/$NV/node-$NV-linux-$NA.tar.xz" | tar -xJ -C /usr/local --strip-components=1
  corepack enable 2>/dev/null || true
fi

if [[ $GO -eq 1 ]] && ! have go; then
  log "Go"
  GV=$(curl -fsSL 'https://go.dev/dl/?mode=json' | jq -r '.[0].version')
  curl -fsSL "https://go.dev/dl/$GV.linux-$ARCH_GO.tar.gz" | tar -xz -C /usr/local
  ln -sf /usr/local/go/bin/go /usr/local/bin/go; ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt
fi

if [[ $JAVA -eq 1 ]] && ! have java; then
  log "OpenJDK 17 + Maven"
  if have apt-get; then pkg_install openjdk-17-jdk maven
  elif have dnf || have yum; then pkg_install java-17-openjdk-devel maven
  elif have zypper; then pkg_install java-17-openjdk-devel maven
  elif have pacman; then pkg_install jdk17-openjdk maven
  else warn "Java: неизвестный пакетный менеджер"; fi
fi

if [[ $DOTNET -eq 1 ]] && ! have dotnet; then
  log ".NET SDK (LTS)"
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh
  bash /tmp/dotnet-install.sh --channel LTS --install-dir /usr/share/dotnet; rm -f /tmp/dotnet-install.sh
  ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet
fi

if [[ $RUST -eq 1 ]] && ! have rustc; then
  log "Rust"
  export RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo
  curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path
  for b in "$CARGO_HOME"/bin/*; do ln -sf "$b" "/usr/local/bin/$(basename "$b")"; done
fi

if [[ $CLOUD -eq 1 ]]; then
  if ! have kubectl; then
    log "kubectl"
    KV=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/$KV/bin/linux/$ARCH_GO/kubectl"; chmod +x /usr/local/bin/kubectl
  fi
  if ! have helm; then
    log "Helm"; curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  fi
fi
if [[ $INSTALLERS -eq 1 ]]; then
  log "Инструменты создания пакетов (.deb, AppImage)"
  if have apt-get; then pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils libfuse2 2>/dev/null || pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils libfuse2t64
  else pkg_install dpkg-dev fakeroot file squashfs-tools desktop-file-utils || warn "dpkg-dev недоступен в репозиториях этого дистрибутива"; fi
  if ! have appimagetool; then
    case $(uname -m) in x86_64) AT=x86_64 ;; aarch64) AT=aarch64 ;; armv7l) AT=armhf ;; *) AT="" ;; esac
    if [[ -n $AT ]]; then
      curl -fsSL -o /usr/local/bin/appimagetool "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$AT.AppImage"
      chmod +x /usr/local/bin/appimagetool
      log "appimagetool установлен. В контейнерах/без FUSE запускайте с APPIMAGE_EXTRACT_AND_RUN=1"
    else warn "appimagetool: неподдерживаемая архитектура $(uname -m)"; fi
  fi
fi
log "Готово"
