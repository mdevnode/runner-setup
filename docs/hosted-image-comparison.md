# Сравнение с GitHub-hosted образами

Сопоставление наших скриптов подготовки (`prepare-env.sh`, `Prepare-Env.ps1`) с образами GitHub-hosted раннеров из [actions/runner-images](https://github.com/actions/runner-images): **Ubuntu 24.04** (образ 20261129.29.1) и **Windows Server 2025** (образ 20261129.346.1). Данные взяты из их README (`images/ubuntu/Ubuntu2404-Readme.md`, `images/windows/Windows2025-Readme.md`) на 2026-12-06; версии в образах обновляются еженедельно.

Обозначения: ✅ есть (в скобках флаг), 🟡 есть частично (комментарий), ❌ нет. «Базовый» — набор без флагов; `--full` / `-Full` включает все флаги.

Что важно знать: `actions/setup-node`, `setup-python`, `setup-go`, `setup-java`, `setup-dotnet`, `ruby/setup-ruby` скачивают нужные версии сами (в `_work/_tool`), поэтому «кэш инструментов» (несколько версий Go/Node/Python/Ruby/Java) на self-hosted раннере не обязателен: достаточно сетевого доступа и базовых библиотек. Реально нужны заранее то, что workflow вызывает напрямую из PATH.

## Ubuntu 24.04

### Языки и среды

| Инструмент | Hosted | У нас |
|---|---|---|
| GCC/G++ | 12, 13, 14 | 🟡 одна версия дистрибутива (базовый) |
| Clang / clang-format / clang-tidy | 16, 17, 18 | ❌ |
| Fortran | gfortran 12–14 | ❌ |
| Python | 3.12 + pip, pipx, venv | 🟡 python3 + pip + venv (базовый); pipx ❌ |
| Node.js | 22 + npm, yarn, n, nvm | 🟡 Node LTS + npm + corepack (`--node`); yarn через corepack; n, nvm ❌ |
| Go | 1.25–1.27 | 🟡 последний Go (`--go`) |
| Java | 8, 11, 17, 21, 25 | 🟡 только OpenJDK 17 (`--java`) |
| .NET SDK | 8, 9, 10, 11 | 🟡 один LTS (`--dotnet`) |
| Ruby | 3.2 + RubyGems | 🟡 ruby-full из дистрибутива (`--ruby`) |
| PHP | 8.3 + Composer, PHPUnit | 🟡 PHP + Composer (`--php`); PHPUnit, Xdebug, PCOV ❌ |
| Rust | Cargo, Rustup, Clippy, Rustfmt | 🟡 rustup, профиль minimal (`--rust`): без Clippy и Rustfmt |
| Perl | 5.38 | 🟡 обычно уже есть в системе, мы не ставим |
| Kotlin, Swift, Julia, Haskell (GHC, Cabal, Stack, GHCup) | да | ❌ |
| Miniconda | да | ❌ |
| Homebrew, Vcpkg | да | ❌ |

### Сборка и проекты

| Инструмент | Hosted | У нас |
|---|---|---|
| make, cmake, ninja, pkg-config | да | ✅ (базовый) |
| Maven | да | ✅ (`--java`) |
| Gradle, Ant | да | ❌ |
| Bazel / Bazelisk | да | ❌ |
| autoconf, automake, libtool, m4, bison, flex, swig, patchelf, upx | да | ❌ |

### Контейнеры, облако, инфраструктура

| Инструмент | Hosted | У нас |
|---|---|---|
| Docker (client/server, Compose, Buildx) | да | ✅ (`--docker`) |
| Podman, Buildah, Skopeo | да | ❌ |
| Kubectl, Helm | да | ✅ (`--cloud`) |
| Kind, Minikube, Kustomize | да | ❌ |
| Terraform | нет (Packer, Pulumi есть) | ✅ (`--terraform`), у hosted отсутствует |
| Packer, Pulumi, Ansible, Bicep | да | ❌ |
| AWS CLI v2 | да | ✅ (`--aws`) |
| AWS SAM CLI, Session Manager plugin, ECR credential helper | да | ❌ |
| Azure CLI | да (+ расширение azure-devops) | 🟡 Azure CLI (`--azure`), расширение ❌ |
| AzCopy | да | ❌ |
| Google Cloud CLI | да | ❌ |
| GitHub CLI (`gh`) | да | ❌ (часто нужен workflows) |

### Инструменты и утилиты

| Инструмент | Hosted | У нас |
|---|---|---|
| git, git-lfs | да | ✅ (базовый) |
| curl, wget, jq, zip, unzip, tar, xz, rsync, openssh-client, gnupg | да | ✅ (базовый) |
| yq, yamllint | да | ❌ |
| zstd, p7zip, pigz, aria2, parallel | да | ❌ |
| shellcheck | да | ❌ |
| dpkg-dev, fakeroot, file | да | ✅ (`--installers`) |
| rpm | да | ❌ |
| Mercurial, git-ftp, sshpass, netcat, telnet, dnsutils, tree, time | да | ❌ |
| libicu-dev, libsqlite3-dev, libyaml-dev, libssl-dev | да | 🟡 только libssl-dev |
| PowerShell 7 + модули (Az, Pester, PSScriptAnalyzer) | да | ❌ |
| xvfb (виртуальный дисплей для UI-тестов) | да | ❌ |
| appimagetool | нет | ✅ (`--installers`) |
| Newman, Parcel, Lerna, Fastlane, CodeQL bundle, nbgv, MediaInfo | да | ❌ |

### Браузеры и драйверы

| Инструмент | Hosted | У нас |
|---|---|---|
| Google Chrome | да | ✅ (`--chrome`) |
| Chromium | да | 🟡 только как запасной вариант вне x86_64 |
| Mozilla Firefox | да | ✅ (`--firefox`) |
| Microsoft Edge | да | ❌ |
| ChromeDriver, Geckodriver, Edge WebDriver, Selenium server | да | ❌ |

### Android

| Инструмент | Hosted | У нас |
|---|---|---|
| Command-line tools, platform-tools | да | ✅ (`--android`) |
| Build-tools | 34–37 | 🟡 только 34.0.0 |
| SDK Platforms | android-36…37 и др. | 🟡 только android-34 |
| NDK, CMake для Android, эмулятор, Google Play services | да | ❌ |
| `ANDROID_HOME` и др. переменные | да | 🟡 `/etc/profile.d/android-sdk.sh` (в сервис добавляется вручную) |

### Базы данных и веб-серверы

| Инструмент | Hosted | У нас |
|---|---|---|
| PostgreSQL 16, MySQL 8, sqlite3 | да | ❌ |
| nginx, apache2 | да | ❌ |

### Установщики пакетов

| Инструмент | Hosted | У нас |
|---|---|---|
| `dpkg-deb` | да (через dpkg-dev) | ✅ (`--installers`) |
| AppImage | нет | ✅ (`--installers`) |

## Windows Server 2025

### Языки и среды

| Инструмент | Hosted | У нас |
|---|---|---|
| Git, Git LFS, Git Bash | да | ✅ (базовый: Git, LFS; Git Bash входит в Git for Windows) |
| Python 3.12 + pip, pipx | да | 🟡 Python 3.12 (базовый); pipx ❌ |
| Node 22 + npm, yarn | да | 🟡 Node LTS + npm (`-Node`); yarn ❌ (corepack доступен) |
| Go | да | ✅ (`-Go`) |
| Java 8–25 | да | 🟡 только Temurin 17 (`-Java`) |
| .NET SDK 8–11, .NET Framework 4.8/4.8.1 | да | 🟡 SDK 8 (`-Dotnet`); Framework targeting packs ❌ |
| Ruby 3.3 | да | ✅ (`-Ruby`, RubyInstaller + DevKit) |
| PHP 8.5 + Composer | да | 🟡 PHP 8.3 + Composer (`-Php`) |
| Rust, Cargo, Rustup, Clippy, Rustfmt | да | 🟡 Rustup (`-Rust`); компоненты Clippy/Rustfmt после первой установки toolchain |
| LLVM / Clang | да | ❌ |
| gcc, gdb, GNU Binutils (MinGW/MSYS2), MSYS2 | да | ❌ |
| Visual Studio 2022 Enterprise (полный) | да | 🟡 только Build Tools с C++ (`-BuildTools`); Windows SDK и .NET desktop workloads ❌ |
| Perl, Julia, Kotlin, R, Haskell (GHC, Cabal, Stack) | да | ❌ |
| Miniconda, Vcpkg | да | ❌ |
| Chocolatey, NuGet CLI | да | ❌ (у нас winget) |

### Сборка, проекты, инструменты

| Инструмент | Hosted | У нас |
|---|---|---|
| CMake, Ninja | да | ✅ (базовый) |
| 7-Zip | да | ✅ (базовый) |
| jq | да | ✅ (базовый) |
| Maven | да | ✅ (`-Java`) |
| Gradle, Ant, sbt | да | ❌ |
| Bazel / Bazelisk | да | ❌ |
| vswhere | да | 🟡 ставится вместе с Visual Studio Installer |
| ImageMagick, aria2, SWIG | да | ❌ |
| OpenSSL | да | ❌ |

### Контейнеры, облако, инфраструктура

| Инструмент | Hosted | У нас |
|---|---|---|
| Docker, Compose | да (Docker Engine) | 🟡 Docker Desktop (`-Docker`) |
| Kubectl, Helm | да | ✅ (`-Cloud`) |
| Kind, Packer, Pulumi, Bicep | да | ❌ |
| Terraform | нет | ✅ (`-Terraform`) |
| AWS CLI v2 | да | ✅ (`-Aws`) |
| AWS SAM, Session Manager | да | ❌ |
| Azure CLI | да (+ azure-devops) | 🟡 `-Azure`, расширение ❌ |
| AzCopy | да | ❌ |
| GitHub CLI | да | ❌ |
| PowerShell 7, модули Az, Pester, PSScriptAnalyzer | да | ❌ (есть встроенный Windows PowerShell 5.1) |
| WSL | да | ❌ |

### Браузеры и драйверы

| Инструмент | Hosted | У нас |
|---|---|---|
| Google Chrome | да | ✅ (`-Chrome`) |
| Mozilla Firefox | да | ✅ (`-Firefox`) |
| Microsoft Edge (в Windows по умолчанию) | да | ✅ встроен в ОС |
| ChromeDriver, Geckodriver, Edge/IE Driver, Selenium, WinAppDriver | да | ❌ |

### Android

| Инструмент | Hosted | У нас |
|---|---|---|
| Command-line tools, platform-tools, build-tools | да (34–37) | 🟡 `-Android`: build-tools 34.0.0, android-34 |
| NDK, эмулятор, CMake для Android | да | ❌ |

### Базы данных и веб-серверы

| Инструмент | Hosted | У нас |
|---|---|---|
| PostgreSQL 17, MongoDB 7, MySQL 8.4, SQL-инструменты, CosmosDB emulator | да | ❌ |
| Apache, nginx | да | ❌ |

### Установщики пакетов

| Инструмент | Hosted | У нас |
|---|---|---|
| Inno Setup | да (6.7) | ✅ (`-Installers`) |
| WiX Toolset | да (3.14) | 🟡 `-Installers` ставит WiX v4+ (`wix`), не v3.14 (`candle`/`light`): старые проекты на WiX 3 не соберутся |
| NSIS | нет | ✅ (`-Installers`) |

## Что добавлено после сравнения

Строки таблиц выше отражают состояние **до** добавления: для перечисленных ниже инструментов «❌» и «🟡» теперь означают «есть под соответствующим флагом» (см. таблицу стека в README).

- **Первая волна** (высокий и средний приоритет): GitHub CLI (`--gh`), утилиты (`--utils`), Clang/LLVM (`--llvm`), Clippy и Rustfmt в `--rust`, Gradle (`--gradle`), PowerShell 7 с Pester и PSScriptAnalyzer (`--pwsh`), ChromeDriver и Geckodriver (`--webdrivers`), Podman/Buildah/Skopeo (`--podman`), Packer (`--packer`), Google Cloud CLI (`--gcloud`), Android NDK (`--ndk`); только Windows: MinGW через MSYS2 (`-Mingw`), Chocolatey (`-Chocolatey`), WiX 3.14 (`-Wix3`).
- **Вторая волна** (оставшееся, включая низкий приоритет): несколько JDK (`--jdks`), несколько .NET SDK (`--dotnetall`), Kotlin, Swift, Bazel, Homebrew, Haskell, Julia, R, Fortran, Miniconda, pipx, vcpkg, Ant, sbt, PostgreSQL/MySQL(/MongoDB) и nginx/Apache с **отключёнными службами**, Ansible, Bicep, AzCopy, AWS SAM + Session Manager plugin, Kind/Minikube/Kustomize, расширение azure-devops, Selenium server, Edge, ImageMagick, эмулятор и дополнительные платформы Android, Newman/Lerna/Parcel/Yarn, Fastlane, Perl и WinAppDriver (Windows). Всё включается через `--full` / `-Full`.

## Что по-прежнему отсутствует

Сознательно не добавлено (нужны специальные условия или нет смысла на self-hosted раннере):

- WSL, Service Fabric Runtime/SDK, Azure Cosmos DB emulator, SQL OLEDB-драйверы, IE Driver, полный Visual Studio Enterprise (у нас Build Tools): требуют перезагрузки/лицензий/GUI-установщиков или специфичны для hosted-образов.
- Предустановленный «кэш инструментов» с несколькими версиями Go/Node/Python/PyPy/Ruby: закрывается `actions/setup-*`.
- Perl на Linux (есть в системе), Haskell/Swift на дистрибутивах, не поддерживаемых их официальными установщиками, Swift и Edge вне Ubuntu/apt, Android-инструменты на ARM Linux.
- Прочие Linux-пакеты из списка apt hosted-образа (mercurial, sshpass, telnet, netcat и т. п.): ставятся вручную через пакетный менеджер.

## Чего нет в hosted, но есть у нас

Terraform, NSIS, appimagetool, Docker-режим раннера и выбора пользователя/каталога.
