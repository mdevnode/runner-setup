# Сравнение с GitHub-hosted образами

[← README](../../README.md) · [Индекс](INDEX.md)

Сопоставление наших скриптов подготовки (`prepare-env.sh`, `Prepare-Env.ps1`) с образами GitHub-hosted раннеров из [actions/runner-images](https://github.com/actions/runner-images): **Ubuntu 24.04** (образ 20261129.29.1) и **Windows Server 2025** (образ 20261129.346.1). Данные взяты из их README (`images/ubuntu/Ubuntu2404-Readme.md`, `images/windows/Windows2025-Readme.md`) на 2026-12-06.

Каждый инструмент hosted-образа поддерживается нашим флагом. Колонка «Флаг»: имя флага `prepare-env.sh` (Windows: тот же флаг в PowerShell-стиле, `--node` → `-Node`); **база** — ставится всегда; **ОС** — уже есть в операционной системе; **setup-\*** — версии ставят `actions/setup-*` (ставят свои копии в `_work/_tool`, заранее ничего не нужно). `--full` / `-Full` включает все флаги. Сверх hosted-образов добавлено много инструментов — см. последний раздел.

Версии ставятся последние доступные (если не указано иное); у hosted часть инструментов имеет несколько версий — это отмечено в колонке «Примечание».

## Ubuntu 24.04

### Языки и среды

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| GCC / G++ / Fortran 12–14 | `--gccs`, `--fortran` | база: gcc дистрибутива |
| Clang, clang-format, clang-tidy 16/17/18 | `--llvm` | доп. версии, если есть в репозитории дистрибутива |
| Python 3.12 + pip, venv | база | версии 3.8–3.14 рядом в кэше инструментов и PyPy: `--python 3.9,3.12` / `--pythons` (uv); setup-python находит их без скачивания |
| Pipx | `--pipx` |  |
| Node.js 22 + npm, yarn | `--node`, `--npmtools` | yarn через corepack и `--npmtools`; версии: `--nvm`, setup-node |
| n, nvm | `--nvm` |  |
| Go | `--go` | несколько версий: setup-go |
| Java 8, 11, 17, 21, 25 | `--jdks`, `--java` | `--java` — JDK 17 + Maven |
| .NET SDK 8, 9, 10, 11 | `--dotnet`, `--dotnetall` | `--dotnetall` ставит 8/9/10 и 11 preview; nbgv — там же |
| Ruby + RubyGems | `--ruby` | несколько версий: setup-ruby |
| PHP + Composer | `--php` |  |
| PHPUnit, Xdebug, PCOV | `--phpextras` | Xdebug/PCOV — только apt |
| Rust, Cargo, Rustup, Clippy, Rustfmt | `--rust` |  |
| Perl | ОС |  |
| Kotlin | `--kotlin` |  |
| Swift | `--swift` | Ubuntu |
| Julia | `--julia` |  |
| Haskell: GHC, Cabal, Stack, GHCup | `--haskell` | через ghcup |
| Miniconda | `--miniconda` | в PATH не добавляется, как у hosted |
| Homebrew | `--homebrew` | пользователь `linuxbrew` |
| Vcpkg | `--vcpkg` |  |

### Сборка и проекты

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| make, cmake, ninja, pkg-config | база |  |
| Maven | `--java` |  |
| Gradle | `--gradle` |  |
| Ant | `--ant` |  |
| Bazel / Bazelisk | `--bazel` |  |
| autoconf, automake, libtool, m4, bison, flex, swig, patchelf, upx | `--utils` |  |
| libicu-dev, libsqlite3-dev, libyaml-dev, libssl-dev | `--utils`, база | libssl-dev — база |

### Контейнеры, облако, инфраструктура

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Docker (client/server, Compose, Buildx) | `--docker` |  |
| Docker Amazon ECR Credential Helper | `--aws` | apt |
| Podman, Buildah, Skopeo | `--podman` |  |
| Kubectl, Helm | `--cloud` |  |
| Kind, Minikube, Kustomize | `--kind` |  |
| Packer, Pulumi | `--packer`, `--pulumi` |  |
| Ansible | `--ansible` | venv `/opt/ansible` |
| Bicep | `--bicep` |  |
| AWS CLI v2, SAM CLI, Session Manager plugin | `--aws`, `--sam` |  |
| Azure CLI + azure-devops, AzCopy | `--azure`, `--azdevops`, `--azcopy` |  |
| Google Cloud CLI | `--gcloud` |  |
| GitHub CLI | `--gh` |  |

### Утилиты

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| git, git-lfs, curl, wget, jq, zip, unzip, tar, xz, rsync, openssh, gnupg | база |  |
| yq, yamllint, shellcheck | `--utils` |  |
| zstd, p7zip, pigz, aria2, parallel | `--utils` |  |
| Mercurial, git-ftp, sshpass, netcat, telnet, ftp, dnsutils, tree, time, net-tools, haveged | `--utils` | apt |
| dpkg-dev, fakeroot, file | `--installers`, база | file — база |
| rpm | `--utils` |  |
| mediainfo, sphinxsearch, xvfb | `--utils` | apt |
| PowerShell 7 + Pester, PSScriptAnalyzer | `--pwsh` |  |
| Модули PowerShell Az, Microsoft.Graph | `--pwshmodules` |  |
| ImageMagick | `--imagemagick` |  |
| Newman, Parcel, Lerna, Fastlane, CodeQL bundle | `--npmtools`, `--fastlane`, `--codeql` |  |
| sqlite3 | `--utils`, `--databases` |  |

### Браузеры и драйверы

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Google Chrome, ChromeDriver | `--chrome`, `--webdrivers` | Chromium — также через `--playwright` |
| Chromium | `--playwright`, `--chrome` | Chrome на не-x86_64 заменяется Chromium |
| Mozilla Firefox, Geckodriver | `--firefox`, `--webdrivers` |  |
| Microsoft Edge, Edge WebDriver | `--edge` | apt/x86_64 |
| Selenium server | `--selenium` |  |

### Android

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Command-line tools, platform-tools | `--android` |  |
| Build-tools 34–37, SDK Platforms 34–37 | `--android`, `--androidextra` | 34 в `--android`, 35/36 в `--androidextra` |
| NDK, CMake для Android | `--ndk`, `--androidextra` |  |
| Эмулятор, Google Play services, Google/Support Repository | `--androidextra` |  |

### Базы данных и веб-серверы

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| PostgreSQL, MySQL | `--databases` | службы отключены, как у hosted |
| nginx, Apache | `--webservers` | службы отключены, как у hosted |

## Windows Server 2025

### Языки и среды

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Git, Git LFS, Git Bash | база | Git Bash входит в Git for Windows |
| Python 3.12 + pip | база | версии 3.10–3.15 и PyPy: `-Pythons`; также setup-python |
| Pipx | `-Pipx` |  |
| Node 22 + npm, yarn | `-Node`, `-Npmtools` | версии: `-Nvm`, setup-node |
| Go | `-Go` | несколько версий: setup-go |
| Java 8, 11, 17, 21, 25 | `-Jdks`, `-Java` | `-Java` — Temurin 17 + Maven |
| .NET SDK 8–11, .NET Framework 4.8/4.8.1 | `-Dotnet`, `-Dotnetall` | dev pack Framework — в `-Dotnet`; nbgv — в `-Dotnetall` |
| Ruby | `-Ruby` | несколько версий: setup-ruby |
| PHP + Composer | `-Php` |  |
| Rust, Cargo, Rustup, Clippy, Rustfmt | `-Rust` |  |
| LLVM / Clang | `-Llvm` |  |
| gcc, gdb, GNU Binutils, MSYS2 | `-Mingw` |  |
| Visual Studio 2022 (Enterprise) | `-BuildTools`, `-Vs` | `-Vs` — Community с workload'ами, Enterprise — по вашей лицензии; Windows SDK: `-Windowssdk` |
| Perl | `-Perl` |  |
| Julia, Kotlin, R | `-Julia`, `-Kotlin`, `-R` |  |
| Haskell: GHC, Cabal, Stack | `-Haskell` | через Chocolatey |
| Miniconda, Vcpkg | `-Miniconda`, `-Vcpkg` |  |
| Chocolatey, NuGet CLI | `-Chocolatey`, `-Utils` | NuGet — в `-Utils` |
| WSL | `-Wsl` | нужна перезагрузка |

### Сборка, проекты, инструменты

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| CMake, Ninja, 7-Zip, jq | база |  |
| Maven | `-Java` |  |
| Gradle, Ant, sbt | `-Gradle`, `-Ant`, `-Sbt` |  |
| Bazel / Bazelisk | `-Bazel` |  |
| vswhere | `-BuildTools` |  |
| ImageMagick, aria2, SWIG, OpenSSL | `-Imagemagick`, `-Utils` |  |
| OpenSSL, yq, shellcheck, zstd | `-Utils` |  |
| InnoSetup, WiX Toolset 3.14 | `-Installers`, `-Wix3` | `-Installers` ставит также WiX v4+ и NSIS |
| Service Fabric Runtime/SDK | `-Servicefabric` |  |
| WinAppDriver | `-Winappdriver` |  |

### Контейнеры, облако, инфраструктура

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Docker, Compose, Docker-wincred | `-Docker` | Docker Desktop (включает credential helper) |
| Kubectl, Helm | `-Cloud` |  |
| Kind, Packer, Pulumi, Bicep | `-Kind`, `-Packer`, `-Pulumi`, `-Bicep` |  |
| AWS CLI, SAM CLI, Session Manager | `-Aws`, `-Sam` |  |
| Azure CLI + azure-devops, AzCopy | `-Azure`, `-Azdevops`, `-Azcopy` |  |
| GitHub CLI | `-Gh` |  |
| PowerShell 7 + Az, Pester, PSScriptAnalyzer, Microsoft.Graph, AWSPowerShell, PSWindowsUpdate, MarkdownPS | `-Pwsh`, `-Pwshmodules` |  |
| CodeQL bundle | `-Codeql` |  |

### Браузеры и драйверы

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Google Chrome, Chrome Driver | `-Chrome`, `-Webdrivers` |  |
| Mozilla Firefox, Gecko Driver | `-Firefox`, `-Webdrivers` |  |
| Microsoft Edge, Edge Driver | ОС, `-Edge`, `-Webdrivers` | Edge уже в Windows; `-Edge` обновляет |
| IE Driver | `-Iedriver` |  |
| Selenium server | `-Selenium` |  |

### Android

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| Command-line tools, platform-tools, build-tools, платформы | `-Android`, `-Androidextra` |  |
| NDK, эмулятор, CMake для Android, Google Play services | `-Ndk`, `-Androidextra` |  |

### Базы данных и веб-серверы

| Инструмент hosted-образа | Флаг | Примечание |
|---|---|---|
| PostgreSQL, MongoDB, MySQL, mongosh | `-Databases` | службы отключены, как у hosted |
| Cosmos DB Emulator, DacFx, SQL OLEDB, SQLPS | `-Cosmosdb`, `-Sqltools` |  |
| Apache, nginx | `-Webservers` | службы отключены; через Chocolatey |

## Сверх hosted-образов

Флаги, которых нет в hosted-образах: Terraform (`--terraform`), NSIS и appimagetool (`--installers`), Docker-режим раннера, GCC 12–14 и uv/Python 3.8–3.14 (`--gccs`, `--pythons`), инструменты безопасности (`--security`: trivy, grype, syft, cosign, hadolint, gitleaks), Kubernetes (`--k8stools`: k9s, argocd, flux, skaffold), IaC (`--iactools`: tflint, terragrunt, terraform-docs, checkov), `--golangci`, `--buildcache` (ccache, sccache), `--webtools` (pnpm, Deno, Bun), `--zig`, `--lua`, `--erlang` (+ Elixir), `--clojure`, `--ocaml`, `--flutter` (Flutter/Dart), `--playwright`, `--redis`, `--mongodb`, `--rabbitmq` (службы отключены; Windows: `-Redis`, `-Rabbitmq` через Chocolatey, MongoDB — в `-Databases`), `--docs` (pandoc, graphviz, doxygen, protobuf, sphinx), `--latex`.

## Что не устанавливается автоматически

- Платные и лицензируемые продукты (Visual Studio Enterprise, Windows Server ключи): `-Vs` ставит Community, для Enterprise нужна ваша лицензия.
- Предустановленный «кэш инструментов» с несколькими версиями: Python, Node.js, JDK и Go кладутся в него (`--python`, `--node`, `--java`, `--go` со списком версий, `AGENT_TOOLSDIRECTORY`); PyPy и Ruby — нет, их докачивают `actions/setup-*`.
- Ограничения платформ: Swift, Edge, Session Manager plugin на Linux — только apt/Ubuntu; Android SDK и ChromeDriver на Linux — только x86_64; Homebrew, Ansible, Fortran, GCC-версии, Lua, Clojure, OCaml, Redis, MongoDB, RabbitMQ — только Linux; Perl, Windows SDK, Visual Studio, WSL, Service Fabric, Cosmos DB, IE Driver, SQL-инструменты, WinAppDriver, Chocolatey, WiX 3.14, MSYS2 — только Windows.

## Как это сделано и что не проверено

Скрипты не запускались на реальных хостах: проверен синтаксис bash (`bash -n`), логика чекбоксов Linux-меню и баланс скобок PowerShell-файлов. Идентификаторы пакетов winget/choco и URL скачивания указаны по памяти и могут устареть; при неверном id или ссылке скрипт выводит предупреждение и продолжает.
