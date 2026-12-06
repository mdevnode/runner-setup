#!/usr/bin/env bash
# Подготовка Linux-хоста к работе раннера.
# Использование: sudo ./prepare-env.sh [--full] [--docker] [--node] [--python] [--go] [--java] [--dotnet] [--rust] [--cloud] [--installers]
#                         [--ruby] [--php] [--terraform] [--aws] [--azure] [--android] [--chrome] [--firefox]
#   (без флагов) базовый набор: git, git-lfs, curl, jq, сборочные инструменты, cmake, python3+pip+venv
#   --full       всё перечисленное ниже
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
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

DOCKER=0 NODE=0 GO=0 JAVA=0 DOTNET=0 RUST=0 CLOUD=0 INSTALLERS=0
RUBY=0 PHP=0 TERRAFORM=0 AWS=0 AZURE=0 ANDROID=0 CHROME=0 FIREFOX=0
for a in "$@"; do case $a in
  --full) DOCKER=1 NODE=1 GO=1 JAVA=1 DOTNET=1 RUST=1 CLOUD=1 INSTALLERS=1 RUBY=1 PHP=1 TERRAFORM=1 AWS=1 AZURE=1 ANDROID=1 CHROME=1 FIREFOX=1 ;;
  --docker) DOCKER=1 ;; --node) NODE=1 ;; --go) GO=1 ;; --java) JAVA=1 ;;
  --dotnet) DOTNET=1 ;; --rust) RUST=1 ;; --cloud) CLOUD=1 ;; --installers) INSTALLERS=1 ;;
  --ruby) RUBY=1 ;; --php) PHP=1 ;; --terraform) TERRAFORM=1 ;; --aws) AWS=1 ;; --azure) AZURE=1 ;;
  --android) ANDROID=1 ;; --chrome) CHROME=1 ;; --firefox) FIREFOX=1 ;;
  --python) ;;  # python входит в базовый набор
  -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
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
if [[ $RUBY -eq 1 ]] && ! have ruby; then
  log "Ruby"
  if have apt-get; then pkg_install ruby-full
  elif have dnf || have yum || have zypper; then pkg_install ruby ruby-devel
  elif have pacman; then pkg_install ruby
  else warn "Ruby: неизвестный пакетный менеджер"; fi
fi

if [[ $PHP -eq 1 ]] && ! have php; then
  log "PHP + Composer"
  if have apt-get; then pkg_install php-cli php-mbstring php-xml php-curl php-zip
  elif have dnf || have yum || have zypper; then pkg_install php-cli php-mbstring php-xml php-zip
  elif have pacman; then pkg_install php
  else warn "PHP: неизвестный пакетный менеджер"; fi
  have composer || pkg_install composer || warn "composer не найден в репозиториях"
fi

if [[ $TERRAFORM -eq 1 ]] && ! have terraform; then
  log "Terraform"
  TV=$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform | jq -r .current_version)
  curl -fsSL -o /tmp/terraform.zip "https://releases.hashicorp.com/terraform/$TV/terraform_${TV}_linux_${ARCH_GO}.zip"
  unzip -oq /tmp/terraform.zip terraform -d /usr/local/bin; rm -f /tmp/terraform.zip
fi

if [[ $AWS -eq 1 ]] && ! have aws; then
  log "AWS CLI v2"
  case $(uname -m) in x86_64) AA=x86_64 ;; aarch64) AA=aarch64 ;; *) AA="" ;; esac
  if [[ -n $AA ]]; then
    curl -fsSL -o /tmp/awscliv2.zip "https://awscli.amazonaws.com/awscli-exe-linux-$AA.zip"
    rm -rf /tmp/aws-install; unzip -oq /tmp/awscliv2.zip -d /tmp/aws-install
    /tmp/aws-install/aws/install --update; rm -rf /tmp/aws-install /tmp/awscliv2.zip
  else warn "AWS CLI: неподдерживаемая архитектура $(uname -m)"; fi
fi

if [[ $AZURE -eq 1 ]] && ! have az; then
  log "Azure CLI"
  if have apt-get; then curl -fsSL https://aka.ms/InstallAzureCLIDeb | bash
  else
    python3 -m venv /opt/azure-cli && /opt/azure-cli/bin/pip install --quiet azure-cli && ln -sf /opt/azure-cli/bin/az /usr/local/bin/az
  fi
fi

if [[ $ANDROID -eq 1 ]]; then
  log "Android SDK (command-line tools, platform-tools, build-tools 34, platform 34)"
  have java || { warn "JDK не найден — ставлю OpenJDK 17"; pkg_install $(have apt-get && echo openjdk-17-jdk || echo java-17-openjdk-devel); }
  export ANDROID_HOME=/opt/android-sdk
  if [[ $(uname -m) != x86_64 ]]; then warn "Android command-line tools для Linux доступны только для x86_64 — пропускаю"
  elif [[ ! -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]]; then
    mkdir -p "$ANDROID_HOME/cmdline-tools"
    curl -fsSL -o /tmp/cmdline-tools.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
    unzip -oq /tmp/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools"; rm -f /tmp/cmdline-tools.zip
    rm -rf "$ANDROID_HOME/cmdline-tools/latest"; mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    SDKM=$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager
    yes | "$SDKM" --licenses >/dev/null || true
    "$SDKM" "platform-tools" "platforms;android-34" "build-tools;34.0.0"
    printf 'export ANDROID_HOME=%s\nexport ANDROID_SDK_ROOT=%s\nexport PATH="$PATH:%s/cmdline-tools/latest/bin:%s/platform-tools"\n' \
      "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" "$ANDROID_HOME" > /etc/profile.d/android-sdk.sh
    log "ANDROID_HOME=$ANDROID_HOME (переменные в /etc/profile.d/android-sdk.sh; для systemd-раннера добавьте их в окружение сервиса)"
  fi
fi

if [[ $CHROME -eq 1 ]] && ! have google-chrome && ! have google-chrome-stable; then
  log "Google Chrome"
  if [[ $(uname -m) == x86_64 ]] && have apt-get; then
    curl -fsSL -o /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    DEBIAN_FRONTEND=noninteractive apt-get install -y /tmp/chrome.deb; rm -f /tmp/chrome.deb
  elif [[ $(uname -m) == x86_64 ]] && { have dnf || have yum; }; then
    pkg_install https://dl.google.com/linux/direct/google-chrome-stable_current_x86_64.rpm
  else
    warn "Chrome доступен только для x86_64 (apt/dnf) — ставлю Chromium из репозитория"
    pkg_install chromium || pkg_install chromium-browser || warn "Chromium не установлен"
  fi
fi

if [[ $FIREFOX -eq 1 ]] && ! have firefox; then
  log "Firefox (официальный архив Mozilla)"
  case $(uname -m) in x86_64) FO=linux64 ;; aarch64) FO=linux64-aarch64 ;; *) FO="" ;; esac
  if [[ -n $FO ]]; then
    if have apt-get; then pkg_install libgtk-3-0t64 libdbus-glib-1-2 libasound2t64 libx11-xcb1 2>/dev/null || pkg_install libgtk-3-0 libdbus-glib-1-2 libasound2 libx11-xcb1 || true; fi
    curl -fsSL "https://download.mozilla.org/?product=firefox-latest&os=$FO&lang=en-US" | tar -xJ -C /opt
    ln -sf /opt/firefox/firefox /usr/local/bin/firefox
  else warn "Firefox: неподдерживаемая архитектура $(uname -m)"; fi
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
