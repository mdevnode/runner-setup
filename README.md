# runner-setup

Скрипты и меню, которые за один проход готовят машину под self-hosted раннер CI (GitHub Actions, GitLab Runner, Gitea / Forgejo act_runner): ставят нужные инструменты, создают пользователя, регистрируют раннер по ссылке на репозиторий или организацию и умеют всё это убрать обратно. Работает на Linux и Windows, в том числе внутри WSL и в Docker.

## Что понадобится

| | Linux | Windows |
|---|---|---|
| Права | root (`sudo`) | PowerShell / `menu-windows.cmd` от администратора |
| Оболочка | bash 4+, `stty` | Windows PowerShell 5.1 (есть в системе) |
| Менеджер пакетов | apt, dnf/yum, zypper, pacman или apk | winget (запасной способ — Chocolatey, Scoop, если уже стоит) |
| Сеть | доступ к площадке (GitHub / GitLab / Gitea) и серверам загрузки; без интернета — после шага `--save-packages` (см. ниже) | то же, `-SavePackages` |
| Архитектура | x64, arm64 | x64, arm64 |
| Токен | личный токен (PAT) или вход `gh` — раннер получит токен регистрации сам; либо токен self-hosted раннера вручную | то же |

Скрипты не проверялись на реальных хостах в CI-окружении разработки: сначала попробуйте на тестовой машине.

## Быстрый старт

Нужен только клон репозитория (`git clone https://github.com/mdevnode/runner-setup`). Проще всего — меню: оно спрашивает язык, ссылку на репозиторий или организацию, пользователя, инструменты, показывает сводку и после подтверждения ставит окружение, регистрирует раннер и запускает его.

```bash
sudo ./menu-linux.sh          # Linux (или WSL)
```
```bat
menu-windows.cmd              :: Windows: двойной клик или cmd, сам запросит администратора
```

Без меню, одной командой (подробнее — «Linux» и «Windows» ниже):

```bash
sudo ./linux/prepare-env.sh --docker --node 22,24 --python 3.12                 # только инструменты
sudo ./linux/github-runner.sh install --repo https://github.com/owner/repo      # раннер; токен — через gh auth login или RUNNER_API_TOKEN
```
```powershell
.\windows\Prepare-Env.ps1 -Docker -NodeVersion 22,24 -PythonVersion 3.12
.\windows\GitHub-Runner.ps1 -Action Install -Repo owner/repo                    # токен — RUNNER_API_TOKEN или вход gh
```

Удаление: пункты меню «Удаление раннеров» и «Удаление окружения раннера», либо `linux/uninstall.sh` / `windows/Uninstall.ps1` (см. «Удаление»).

## Что поддерживается

**Раннеры.**

| Раннер | Linux (`linux/`) | Windows (`windows/`) | Как работает |
|---|---|---|---|
| GitHub Actions | `github-runner.sh` | `GitHub-Runner.ps1` | systemd-сервис / служба Windows; нативно или в Docker |
| GitLab Runner | `gitlab-runner.sh` | `GitLab-Runner.ps1` | `gitlab-runner install`; нативно или в Docker |
| Gitea / Forgejo (act_runner) | `gitea-runner.sh` | `Gitea-Runner.ps1` | systemd / задача планировщика; нативно или в Docker |
| Меню (в корне репозитория) | `menu-linux.sh` | `menu-windows.cmd` | выбирает и запускает нужный скрипт из `linux/` или `windows/` |
| Подготовка среды | `prepare-env.sh [--full\|флаги]` | `Prepare-Env.ps1 [-Full\|флаги]` | набор инструментов, см. ниже |
| Удаление | `uninstall.sh list\|runner\|all` | `Uninstall.ps1 -Action List\|Runner\|All` | всё, что поставил runner-setup, или раннеры по одному |

Режимы раннера: репозиторий, организация или группа GitLab; обычный или одноразовый (`--ephemeral`); служебный пользователь по умолчанию; обязательные метки. Каждый скрипт принимает действие `install` / `remove`, сам скачивает последнюю версию раннера под вашу архитектуру и регистрирует его. Токен self-hosted раннера можно передать аргументом или переменной `RUNNER_TOKEN` (так он не попадёт в историю команд).

**Инструменты и версии** (полная таблица флагов — в разделе «Стек» ниже; сравнение с GitHub-hosted образами — [docs/hosted-image-comparison.md](docs/hosted-image-comparison.md)).

| Группа | Что входит | Версии |
|---|---|---|
| Несколько версий рядом (кэш инструментов раннера) | Python, Node.js, JDK (Temurin), Go, .NET SDK | Python 3.8–3.14 (по умолчанию 3.9–3.14, основная 3.12), PyPy 3.10/3.11; Node.js 18–26 (22, 24, 26; основная 24); JDK 8, 11, 17, 21, 25 (основная 17); Go 1.23–1.27 (1.25, 1.26); .NET 6–11 (8, 9, 10) |
| Сборка и языки | gcc/g++/make/cmake/ninja, MSVC Build Tools, LLVM, MinGW, Rust, Ruby, PHP, Kotlin, Swift, Haskell, Julia, R, Perl, Zig, Lua, Erlang, OCaml, Flutter, Bazel, Gradle, Ant, sbt | последние доступные; Rust — stable, Gradle и Bazelisk — последние |
| Контейнеры и облака | Docker (Engine / Desktop), Podman, kubectl, Helm, kind, Terraform, Packer, AWS CLI, Azure CLI, gcloud, Pulumi, k9s и др. | последние доступные |
| Браузеры и тесты | Chrome, Firefox, Edge, ChromeDriver, Geckodriver, Selenium, Playwright | Stable |
| Мобильная разработка | Android SDK и NDK, Flutter | build-tools 34.0.0, android-34, NDK 27.3.13750724 (extra: 35/36) |
| Базы данных и серверы | PostgreSQL, MySQL, MongoDB, Redis, RabbitMQ, nginx, Apache | службы остановлены, запускаются в job |
| Безопасность и качество | trivy, grype, syft, cosign, hadolint, gitleaks, CodeQL, golangci-lint, tflint | последние доступные |

Язык меню — русский и English (`MENU_LANG=ru|en`). Установка идемпотентна: поставленное пропускается.

## Куда смотреть дальше

- Карта файлов, флагов скриптов, точек входа меню, места текстов (`lang/`) и известные ограничения — [docs/INDEX.md](docs/INDEX.md).
- Как работает меню и ссылка → раннер, токены, метки, пользователь, лицензии, место на диске, удаление, логи — разделы ниже.
- Сопоставление с образами GitHub-hosted — [docs/hosted-image-comparison.md](docs/hosted-image-comparison.md).

---

Дальше — подробное описание.

## Стек, который подготавливается для раннера

**Без интернета (Linux, шаг 1).** `prepare-env.sh --save-packages` сохраняет скачанные архивы (uv, Node.js, Go) в `~/.cache/runner-setup/packages` (или `--store ПАПКА`) с `index.tsv` (хеш, размер, дата); `--offline` ставит только из этой папки с проверкой SHA-256, системные пакеты apt и dnf/yum тоже сохраняются со всеми зависимостями и ставятся из папки (zypper, pacman, apk без сети не ставятся). Новый патч Node.js/Go заменяет старый патч той же линии в кэше инструментов только после успешной установки.

**Без интернета (Windows).** `Prepare-Env.ps1 -SavePackages` после установки сохраняет установщики пакетов каталога (winget, choco, scoop) в `%LOCALAPPDATA%\runner-setup\packages` (или `-Store ПАПКА`) с `index.tsv`: способ, id, версия, SHA-256, размер, дата. `-Offline` ставит только из этой папки с проверкой хеша (winget — из файла с тихим ключом из манифеста; для `zip`/portable — нет). Через папку идут также zip Node.js и Go и все пакеты winget (JDK, Python, .NET …). Установка из файла без сети ещё не проверена на реальном хосте.

Меню показывает стеки чекбоксами (см. ниже); те же наборы выбираются флагами `prepare-env`. Версии — последние доступные на момент установки (Node — текущий LTS, .NET — LTS, JDK — 17). Для Python, Node.js, JDK, Go и .NET можно поставить **несколько версий рядом** (см. [«Несколько версий»](#несколько-версий-python-nodejs-jdk-go-net)).

**Вывод установки.** Подготовка идёт по шагам `[n/N] Название`: для каждого шага видно, какая команда выполняется (`$ winget install ...`, `$ apt-get install ...`; токены и пароли скрыты), и одна строка результата со временем (`[OK]`, `[=] уже установлено`, `[!!] ошибка, код ...` с последними строками вывода). В конце — таблица «Итог»: установлено / уже было / с предупреждениями / ошибки / пропущено. Полный вывод команд (без кадров прогресс-баров и спиннеров winget/choco) пишется в лог: Windows — `%TEMP%\runner-setup\install-*.log`, Linux — `/var/log/runner-setup/install-*.log`; путь показывается в начале, в итоге и при ошибке; рядом — логи по шагам (подробнее — «Логи установки» ниже). Язык этих сообщений совпадает с выбранным в меню (`MENU_LANG`).

**Запасные способы установки (Windows).** Список пакетов и способов — в каталоге [data/catalog/methods.tsv](data/catalog/methods.tsv). Если основной способ (winget) не сработал, пакет автоматически ставится запасным (сейчас Chocolatey для 35 пакетов, Scoop — если он уже установлен); об этом пишется в сводку и журнал, а в журнал установленного идёт способ, которым пакет поставлен на самом деле, и «Удаление окружения» удаляет его тем же способом. Запасные id Chocolatey записаны по общеизвестным именам пакетов и пока не сверялись с живым репозиторием.

| Компонент | Флаг Linux / Windows | Что ставится |
|---|---|---|
| **Базовый** (всегда) | — | git, git-lfs, curl/wget, jq, zip/unzip/tar/xz (Windows: 7-Zip), rsync, ssh-клиент, компиляторы gcc/g++ и make, cmake, ninja, pkg-config, OpenSSL dev, Python 3 + pip + venv |
| MSVC | `-BuildTools` (только Windows) | Visual Studio 2022 Build Tools, workload «Разработка на C++» (на Linux компиляторы входят в базовый набор) |
| Docker | `--docker` / `-Docker` | Linux: Docker Engine + compose + buildx; Windows: Docker Desktop |
| Node.js | `--node` / `-Node` | Node.js LTS, npm, corepack (yarn/pnpm); со списком версий — см. ниже |
| Go | `--go` / `-Go` | последний Go; со списком версий — см. ниже |
| Java | `--java` / `-Java` | OpenJDK 17 (Windows: Temurin) + Maven |
| .NET | `--dotnet` / `-Dotnet` | .NET SDK (Linux — LTS, Windows — 8) |
| Rust | `--rust` / `-Rust` | rustup + stable toolchain с clippy и rustfmt (на Linux — глобально в `/usr/local`) |
| Cloud | `--cloud` / `-Cloud` | kubectl, Helm |
| Ruby | `--ruby` / `-Ruby` | Linux: ruby-full (ruby + dev-заголовки); Windows: Ruby + MSYS2 DevKit 3.3 |
| PHP | `--php` / `-Php` | PHP 8 CLI с mbstring/xml/curl/zip + Composer |
| Terraform | `--terraform` / `-Terraform` | последний Terraform |
| AWS CLI | `--aws` / `-Aws` | AWS CLI v2 |
| Azure CLI | `--azure` / `-Azure` | Azure CLI (Linux не-apt: в venv `/opt/azure-cli`) |
| Android SDK | `--android` / `-Android` | cmdline-tools, platform-tools, build-tools 34.0.0, платформа android-34; лицензии sdkmanager принимаются только с вашего согласия (см. «Лицензионные соглашения»); ставит JDK 17, если Java нет. `ANDROID_HOME`: `/opt/android-sdk` (Linux, только x86_64) / `C:\Android\sdk`. Для systemd-раннера добавьте переменные из `/etc/profile.d/android-sdk.sh` в окружение сервиса |
| Chrome | `--chrome` / `-Chrome` | Google Chrome (Linux: x86_64 через deb/rpm, на других архитектурах — Chromium) |
| Firefox | `--firefox` / `-Firefox` | Firefox (Linux: официальный архив Mozilla в `/opt/firefox`) |
| GitHub CLI | `--gh` / `-Gh` | `gh` |
| Утилиты | `--utils` / `-Utils` | Linux: yq, shellcheck, zstd, xvfb, rpm, autoconf/automake/libtool/m4/bison/flex, libicu/sqlite/yaml-dev, sqlite3, p7zip, parallel. Windows: yq, shellcheck, zstd |
| LLVM | `--llvm` / `-Llvm` | clang, clang-format, clang-tidy, lld, llvm (Windows: LLVM) |
| MinGW | `-Mingw` (только Windows) | MSYS2 + gcc, gdb, make (ucrt64) |
| Gradle | `--gradle` / `-Gradle` | последний Gradle (ставит JDK, если нужно) |
| PowerShell 7 | `--pwsh` / `-Pwsh` | PowerShell 7 + модули Pester и PSScriptAnalyzer |
| Веб-драйверы | `--webdrivers` / `-Webdrivers` | ChromeDriver (Stable) и Geckodriver; переменные `CHROMEWEBDRIVER`, `GECKOWEBDRIVER` |
| Podman | `--podman` / `-Podman` | Podman, Buildah, Skopeo (Windows: Podman) |
| Packer | `--packer` / `-Packer` | HashiCorp Packer |
| Google Cloud CLI | `--gcloud` / `-Gcloud` | gcloud, gsutil, bq |
| Android NDK | `--ndk` / `-Ndk` | NDK 27.3.13750724 (включает `--android`); `ANDROID_NDK_HOME` |
| Chocolatey | `-Chocolatey` (только Windows) | Chocolatey |
| WiX 3.14 | `-Wix3` (только Windows) | WiX Toolset 3.14 (`candle`/`light`); нужен .NET Framework 3.5 |
| JDK (несколько) | `--jdks` / `-Jdks`, список: `--java 8,17` / `-JavaVersion 8,17` | Temurin, по умолчанию 8/11/17/21/25; Linux: `/usr/lib/jvm/temurin-N-jdk`, `JAVA_HOME_N_X64` в `/etc/profile.d/java-homes.sh`; Windows: `JAVA_HOME_N_X64` машины. JDK по умолчанию — 17 |
| .NET SDK (несколько) | `--dotnetall` / `-Dotnetall`, список: `--dotnet 8.0,10.0` / `-DotnetVersion 8,10` | несколько SDK параллельно, по умолчанию 8/9/10 |
| Kotlin | `--kotlin` / `-Kotlin` | компилятор kotlinc (ставит JDK, если нужно) |
| Swift | `--swift` / `-Swift` | Linux: swift.org (только Ubuntu); Windows: Swift toolchain |
| Bazel | `--bazel` / `-Bazel` | Bazelisk (`bazel`, `bazelisk`) |
| Homebrew | `--homebrew` (только Linux) | в `/home/linuxbrew`, пользователь `linuxbrew`; в PATH не добавляется |
| Haskell | `--haskell` / `-Haskell` | GHC, Cabal, Stack (Linux: ghcup в `/opt/ghcup`; Windows: через Chocolatey) |
| Julia, R | `--julia`, `--r` / `-Julia`, `-R` | Julia; R |
| Perl | `-Perl` (только Windows) | Strawberry Perl (на Linux Perl обычно уже есть в системе) |
| Fortran | `--fortran` (только Linux) | gfortran (на Windows — gfortran в MSYS2 через `-Mingw`) |
| Miniconda, pipx, vcpkg | `--miniconda`, `--pipx`, `--vcpkg` / `-Miniconda`, `-Pipx`, `-Vcpkg` | Miniconda в `/usr/share/miniconda` (не в PATH); vcpkg в `/usr/local/share/vcpkg` или `C:\vcpkg` (`VCPKG_INSTALLATION_ROOT`) |
| Ant, sbt | `--ant`, `--sbt` / `-Ant`, `-Sbt` | Apache Ant, sbt (ставят JDK, если нужно) |
| Базы данных | `--databases` / `-Databases` | PostgreSQL, MySQL, sqlite3 (Windows: PostgreSQL, MySQL, MongoDB + mongosh). **Службы остановлены и отключены**, как в hosted-образах; запускайте в job: `systemctl start postgresql` / `mysql` |
| Веб-серверы | `--webservers` / `-Webservers` | nginx и Apache; службы отключены (Windows — через Chocolatey) |
| Ansible | `--ansible` (только Linux) | в venv `/opt/ansible` |
| Bicep, AzCopy | `--bicep`, `--azcopy` / `-Bicep`, `-Azcopy` | Bicep CLI; AzCopy (`azcopy`, `azcopy10`) |
| AWS SAM | `--sam` / `-Sam` | SAM CLI + Session Manager plugin (на Linux плагин — только apt) |
| Kind и др. | `--kind` / `-Kind` | kind, minikube, kustomize |
| azure-devops | `--azdevops` / `-Azdevops` | расширение Azure CLI (включает `--azure`) |
| Selenium server | `--selenium` / `-Selenium` | `selenium-server.jar`, `SELENIUM_JAR_PATH` (ставит JDK) |
| Edge | `--edge` / `-Edge` | Microsoft Edge (Linux: apt/x86_64; на Windows он встроен, пункт обновляет) |
| ImageMagick | `--imagemagick` / `-Imagemagick` | ImageMagick |
| WinAppDriver | `-Winappdriver` (только Windows) | WinAppDriver |
| Android extra | `--androidextra` / `-Androidextra` | эмулятор, платформы 35/36, build-tools 35/36, CMake (включает Android SDK) |
| Node-инструменты | `--npmtools` / `-Npmtools` | newman, lerna, parcel, yarn (включает Node) |
| Fastlane | `--fastlane` / `-Fastlane` | gem fastlane (включает Ruby) |
| Pulumi | `--pulumi` / `-Pulumi` | Pulumi CLI |
| GCC 12/13/14 | `--gccs` (только Linux) | дополнительные версии gcc/g++/gfortran (apt) |
| nvm, n | `--nvm` / `-Nvm` | менеджеры версий Node |
| Python (несколько) | `--pythons` / `-Pythons`, список: `--python 3.9,3.12` / `-PythonVersion 3.9,3.12` | CPython 3.9–3.14 по умолчанию (на выбор 3.8–3.14), PyPy 3.10/3.11, Poetry. Linux: uv; Windows: winget + py launcher. Python по умолчанию — 3.12 |
| PHPUnit | `--phpextras` / `-Phpextras` | PHPUnit (+ Xdebug и PCOV на Linux apt); включает PHP |
| CodeQL | `--codeql` / `-Codeql` | CodeQL bundle (~1 ГБ) |
| Модули PowerShell | `--pwshmodules` / `-Pwshmodules` | Az, Microsoft.Graph (Windows ещё AWSPowerShell, PSWindowsUpdate, MarkdownPS); включает PowerShell 7 |
| Безопасность | `--security` / `-Security` | trivy, grype, syft, cosign, hadolint, gitleaks |
| Kubernetes-инструменты | `--k8stools` / `-K8stools` | k9s, argocd, flux, skaffold |
| IaC-инструменты | `--iactools` / `-Iactools` | tflint, terragrunt, terraform-docs, checkov |
| golangci-lint | `--golangci` / `-Golangci` | golangci-lint |
| Кэш компиляции | `--buildcache` / `-Buildcache` | ccache, sccache |
| Веб-инструменты | `--webtools` / `-Webtools` | pnpm, Deno, Bun |
| Zig, Lua, Erlang, Clojure, OCaml | `--zig`, `--lua`, `--erlang`, `--clojure`, `--ocaml` / `-Zig`, `-Erlang` | Zig; Lua+LuaRocks (Linux); Erlang+Elixir; Clojure+Leiningen (Linux); OCaml+opam (Linux) |
| Flutter | `--flutter` / `-Flutter` | Flutter stable + Dart (`/opt/flutter`, `C:\flutter`) |
| Playwright | `--playwright` / `-Playwright` | Playwright + chromium/firefox/webkit (`PLAYWRIGHT_BROWSERS_PATH`); включает Node |
| Redis, MongoDB, RabbitMQ | `--redis`, `--mongodb`, `--rabbitmq` (только Linux) | службы отключены (MongoDB на Windows — в `-Databases`) |
| Документация | `--docs` / `-Docs` | pandoc, graphviz, doxygen (+ protobuf, sphinx на Linux) |
| LaTeX | `--latex` / `-Latex` | texlive (Linux) / MiKTeX (Windows) |
| Windows SDK, Visual Studio | `-Windowssdk`, `-Vs` (только Windows) | Windows 10/11 SDK; Visual Studio 2022 Community с workload'ами (условия лицензии спрашиваются при установке) |
| SQL-инструменты, Cosmos DB | `-Sqltools`, `-Cosmosdb` (только Windows) | sqlcmd, SqlPackage, OLE DB, модуль SqlServer, mongosh; Cosmos DB Emulator |
| Service Fabric | `-Servicefabric` (только Windows) | Runtime + SDK |
| IE Driver | `-Iedriver` (только Windows) | IEDriverServer |
| WSL | `-Wsl` (только Windows) | включает компоненты WSL; нужна перезагрузка |
| Установщики | `--installers` / `-Installers` | Linux: `dpkg-deb` (dpkg-dev, fakeroot) для .deb и `appimagetool` для AppImage. Windows: WiX Toolset (`wix`, MSI), NSIS и Inno Setup (EXE) |
| Всё | `--full` / `-Full` | все пункты выше |

Установка идемпотентна: уже имеющиеся инструменты пропускаются. После установки на Windows перезапустите оболочку (и хост, если ставились Build Tools или Docker). Раннер-пользователь на Linux автоматически добавляется в группу `docker`, если Docker установлен.

### Несколько версий: Python, Node.js, JDK, Go, .NET

Старым и новым проектам нужны разные версии, поэтому эти стеки ставятся **рядом**, и одна версия назначается версией по умолчанию (в `PATH`). Все версии кладутся в **кэш инструментов раннера** с той же раскладкой, что на GitHub-hosted (`<Инструмент>/<версия>/<arch>` + `<arch>.complete`): `actions/setup-python`, `setup-node`, `setup-java`, `setup-go` находят их там и ничего не скачивают. Каталог — `AGENT_TOOLSDIRECTORY` (по умолчанию `/opt/hostedtoolcache` на Linux и `C:\hostedtoolcache\windows` на Windows); скрипт записывает `AGENT_TOOLSDIRECTORY` и `RUNNER_TOOL_CACHE` в `/etc/environment` (Windows — в переменные машины), а `linux/github-runner.sh` — ещё и в `.env` раннера. Раннер, установленный раньше, увидит кэш после перезапуска службы.

| Стек | Linux | Windows | По умолчанию в меню | Версия по умолчанию |
|---|---|---|---|---|
| Python | `--python 3.9,3.12` (= `--pythons СПИСОК`), `--python-default 3.12` | `-PythonVersion 3.9,3.12`, `-PythonDefault 3.12` | 3.9–3.14 (на выбор 3.8–3.14) | 3.12 |
| Node.js | `--node 22,24`, `--node-default 24` | `-NodeVersion 22,24`, `-NodeDefault 24` | 22, 24, 26 (на выбор 18–26) | 24 |
| JDK (Temurin) | `--java 8,17` (= `--jdks СПИСОК`), `--java-default 17` | `-JavaVersion 8,17`, `-JavaDefault 17` | 8, 11, 17, 21, 25 | 17 |
| Go | `--go 1.25,1.26`, `--go-default 1.26` | `-GoVersion 1.25,1.26`, `-GoDefault 1.26` | 1.25, 1.26 (на выбор 1.23–1.27) | новейшая из списка |
| .NET SDK | `--dotnet 8.0,10.0` (= `--dotnetall СПИСОК`) | `-DotnetVersion 8,10` | 8, 9, 10 (на выбор 6–11) | — (выбирает `global.json`) |

- Версия в списке — линия (`3.12`, `22`, `1.26`): ставится последний выпуск этой линии на момент установки. Значение можно писать через `=` или пробел: `--python=3.9,3.12`.
- **Как ставится.** Linux: Python — через [uv](https://github.com/astral-sh/uv) (закреплённая версия 0.11.32 с проверкой SHA-256; сборки python-build-standalone uv проверяет сам), в кэш кладётся копия без пометки `EXTERNALLY-MANAGED`, чтобы `pip install` в задачах работал как на GitHub-hosted; `python3.X` — в `/usr/local/bin`. Node.js и Go — архивы с nodejs.org и go.dev с проверкой SHA-256 из `SHASUMS256.txt` и манифеста go.dev. JDK — API Adoptium с проверкой SHA-256. .NET — `dotnet-install.sh` в `/usr/share/dotnet`. Windows: Python — winget `Python.Python.3.X` для всех пользователей (`C:\Program Files\Python3XX`) и py launcher; Node.js и Go — zip с проверкой SHA-256; JDK и .NET — winget. Для Python и JDK в кэш на Windows кладётся ссылка (junction) на установленный каталог, Node.js и Go распаковываются прямо в кэш.
- **Версия по умолчанию.** Linux: `python`/`python3`/`pip` (`--python-default system` оставляет системный Python), `node`/`npm` в `/usr/local`, `/usr/local/go`, `java`/`javac` и `JAVA_HOME`. Windows: первым в `PATH` машины, для Python ещё `py.ini` и `PY_PYTHON`, для JDK — `JAVA_HOME`.
- Без списка флаги ставят одну версию (`--node` — текущий LTS, `--go` — последний Go, `--java` — OpenJDK 17 + Maven); `--pythons`, `--jdks`, `--dotnetall` без списка ставят набор по умолчанию из таблицы. `--full` / `-Full` тоже ставит эти наборы.
- В меню у этих стеков рядом показаны выбранные версии (`3.9 3.10 … ★3.12`). В полноэкранном режиме `→` на стеке раскрывает список версий, `Пробел` отмечает версию, `d` делает её версией по умолчанию; в режиме «вопрос — ответ» в открытой группе `vN` открывает версии стека N (номер — отметить, `dN` — по умолчанию).

Сопоставление нашего стека с образами GitHub-hosted раннеров (Ubuntu 24.04, Windows Server 2025): [docs/hosted-image-comparison.md](docs/hosted-image-comparison.md). Карта файлов, флагов и точек входа: [docs/INDEX.md](docs/INDEX.md).

## Раннер по ссылке на репозиторий или организацию (путь по умолчанию)

Главное меню:

| Пункт | Что делает |
|---|---|
| `r` **Начать подготовку раннера** | ссылка на репозиторий или организацию → пользователь и каталог → инструменты → сводка → окружение → сразу токен, метки и регистрация раннера |
| `1` **Подготовка окружения для раннера** | только инструменты, без регистрации |
| `2` **Раннер внутри WSL** (только Windows) | меню Linux внутри WSL |
| `2`/`3` **Удаление раннеров** | найденные раннеры или вручную |
| `3`/`4` **Удаление окружения раннера** | найти, что поставил runner-setup, и выбрать, что удалить (см. «Удаление») |
| `4`/`5` **Открыть папку логов**, `0` **Выход** | |

Площадку, сервер и токен (в том числе токен self-hosted раннера, введённый вручную) задаёт путь `r`: вместо площадки, URL и имени вводится одна строка — ссылка или короткая форма.

**Порядок установки.** В мастере задаётся только ссылка, способ установки (нативно, Linux-контейнер, на Windows ещё Windows-контейнер), пользователь и инструменты. После выбора способа показывается экран «Что получилось из ссылки»: сервис, сервер, цель регистрации, способ, имя раннера и каталог — по умолчанию от ссылки `~/git-runner/<имя>/<площадка>`, в Docker-режиме с подпапкой `docker` (Linux-контейнер) или `docker-win` (Windows-контейнер). Отдельного шага «Каталог раннера» нет: другой каталог выбирается из сводки (`2` — пользователь и каталог). Вопрос «раннер с таким именем уже есть» задаётся тоже до установки (другое имя или удаление текущего — отдельным этапом перед окружением). **Токены, метки/теги и запуск раннера — только после проверки и установки окружения:** сразу после неё открывается форма «Доступ к репозиторию/организации», доступ проверяется тут же, и раннер регистрируется без возврата в меню. Поэтому токен self-hosted раннера (GitHub — живёт около часа) не успевает истечь за долгую установку. Если окружение завершилось с ошибкой, раннер не настраивается; Esc в форме — «прервать настройку раннера?» (окружение остаётся).

| Ввод | Что получится |
|---|---|
| `https://github.com/owner/repo` (а также `…/tree/main`, `git@github.com:owner/repo.git`, `github.com/owner/repo`) | GitHub, регистрация на репозиторий `owner/repo` |
| `owner/repo` | GitHub (по умолчанию); для GitLab или Gitea выберите сервис в поле «Сервис» |
| `https://gitlab.com/group/sub/project/-/tree/main` | GitLab, проект `group/sub/project` (подгруппы допускаются) |
| `https://gitea.example.com/owner/repo`, `https://codeberg.org/owner/repo` | Gitea / Forgejo |
| свой сервер с «безликим» адресом (`https://git.corp.local/owner/repo`) | меню спрашивает API сервера (`/api/v1/version`, `/api/v4/version`), иначе просит выбрать сервис |
| `https://github.com/ORG`, `https://github.com/orgs/ORG/…`, `ORG` | GitHub, **раннер организации** `ORG` |
| `https://gitea.example.com/ORG`, `…/org/ORG/settings` | Gitea / Forgejo, раннер организации |
| `https://gitlab.com/groups/grp/sub/-/runners`, `https://gitlab.com/grp` | GitLab, **раннер группы** (`grp/sub`, `grp`) |
| `https://gitlab.com/grp/sub` + галочка **«Организация»** | GitLab, группа с подгруппой (без галочки — проект `grp/sub`) |

Из ссылки выводятся и показываются до запуска: **сервис**, **сервер**, **цель регистрации** (репозиторий/проект или организация/группа), **имя раннера** (строчная латиница, цифры и тире: `owner/My.Repo` → `owner-my-repo`, `MyOrg` → `myorg`, до 64 символов) и **каталог** `~/git-runner/<имя>/<площадка>`. Ссылка с кириллицей не принимается с понятной ошибкой.

**Раннер организации.** Галочка **«Организация»** рядом со ссылкой (или ссылка на организацию — она распознаётся и без галочки) регистрирует раннер на всю организацию (GitLab — на группу): его видят все её репозитории. Метки те же (`data/labels.tsv`). Нужен владелец организации: GitHub — classic PAT `admin:org` или fine-grained с доступом к организации и правом **Self-hosted runners: Read and write** (`gh auth refresh -s admin:org`); Gitea — владелец или администратор организации, токен `write:organization`; GitLab — роль **Owner** в группе и scope `create_runner`. У личного аккаунта GitHub раннеров уровня аккаунта нет — нужен репозиторий. Для GitHub в форме есть поле **«Группа раннеров»** (`--group`); группа Default по умолчанию не пускает публичные репозитории (Settings → Actions → Runner groups).

**Токен self-hosted раннера — автоматически или вручную.** В меню эти способы подписаны явно: поля «Автоматически: личный токен (PAT)» (или вход `gh`) и «Вручную: токен self-hosted раннера», в сводке — «автоматически, через API/gh» либо «вручную: токен введён». Заполняется один способ (личный токен главнее ручного). В форме «Доступ к репозиторию» (или «Доступ к организации»), которая открывается сразу после установки окружения, вводится одно из (для организации — права из абзаца выше):

| Площадка | Автоматически | Вручную |
|---|---|---|
| GitHub | вход в `gh` (`gh auth login` у пользователя, вызвавшего `sudo`, или у администратора Windows) либо PAT: fine-grained с доступом к репозиторию и правом **Administration: Read and write** (classic — `repo`) | токен self-hosted раннера (живёт около часа) |
| GitLab | личный токен со scope **`create_runner`** и ролью Maintainer: раннер проекта создаётся через `POST /user/runners`, его `glrt-…` получается сам | `glrt-…` из Settings → CI/CD → Runners |
| Gitea / Forgejo | токен доступа с `write:repository` (вы — администратор репозитория): `…/actions/runners/registration-token` | токен self-hosted раннера из Settings → Actions → Runners |

Доступ проверяется сразу в форме (права администратора на репозиторий или владельца организации), а сам токен self-hosted раннера запрашивается скриптом установки в момент регистрации. Секреты не попадают в командную строку: скриптам — через переменные `RUNNER_API_TOKEN` / `RUNNER_TOKEN`, в `curl` — заголовком через stdin (`-K -`), на Windows — `Invoke-WebRequest` внутри процесса; в показанных командах и логах они маскируются. Исключение — act_runner (Gitea): `register` принимает токен только аргументом `--token` (переменной окружения у него нет), поэтому на секунды регистрации токен виден в списке процессов; в Docker-режиме он передаётся через env-файл `0600`.

Скрипты принимают то же самое без меню: `--repo ССЫЛКА|owner/repo|ORG` / `-Repo …` (группа GitLab с подгруппами — ссылкой `https://gitlab.com/groups/grp/sub`) (URL, имя и папку можно переопределить `--url`, `--name`, `--folder`/`--dir`), личный токен (PAT) — в `RUNNER_API_TOKEN`. Для удаления GitHub-раннера с `--repo`/`--url` и личным токеном (PAT; или входом `gh`) remove-токен тоже получается сам.

### Нужна ли регистрация

Да, без неё раннер не получает задания. Раннер сам опрашивает GitHub / GitLab / Gitea («есть ли для меня задание?»), а сервис отвечает только зарегистрированным раннерам: регистрация привязывает машину к репозиторию (или организации, группе, инстансу) и выдаёт ей учётные данные (`.runner` и `.credentials` у GitHub, `config.toml` у GitLab, `.runner` у act_runner). Незарегистрированный раннер не виден в настройках репозитория, и задания с `runs-on: self-hosted` будут стоять в очереди.

- Регистрация делается один раз при установке. Нужен **токен self-hosted раннера** (GitHub — живёт час, GitLab и Gitea — из настроек раннеров) или **личный токен (PAT)** / вход `gh`, по которому меню получит токен self-hosted раннера само.
- После регистрации токен больше не нужен: раннер работает по своим учётным данным, пока его не удалят (`remove` снимает регистрацию).
- Одноразовый раннер (см. ниже) регистрируется заново перед каждым заданием, поэтому ему личный токен (PAT) нужен постоянно.
- Только подготовить машину (пункт меню «Подготовка окружения для раннера» или `prepare-env.sh` / `Prepare-Env.ps1` без скрипта раннера) можно без регистрации и без токена.

## Одноразовые (ephemeral) раннеры

Флажок «Одноразовый (ephemeral)» (`--ephemeral` / `-Ephemeral`) для GitHub и Gitea: раннер берёт **одно задание** и снимается с регистрации, после чего служба регистрирует его заново.

| | Нативно | Docker |
|---|---|---|
| Linux | systemd-служба `github-runner-eph-NAME` / `act_runner-eph-NAME`: перед каждым запуском `ExecStartPre=+` (от root) получает свежий токен self-hosted раннера, чистит `_work` и прежнюю регистрацию, запуск от пользователя раннера | та же служба запускает `docker run --rm` — **на каждое задание новый контейнер** без тома данных |
| Windows | задача планировщика `github-runner-eph-NAME` / `act_runner-eph-NAME` с циклом «регистрация → задание» от учётной записи раннера (`-RunAs`: по умолчанию NETWORK SERVICE с SID задачи `NT TASK\ЗАДАЧА`) | задача (SYSTEM) в цикле запускает `docker run --rm` — новый контейнер на задание |

- **Плюсы:** каждое задание в чистой среде, следы прошлых заданий (файлы, процессы, подменённые инструменты) не доживают до следующего — это рекомендуемый вариант для публичных репозиториев.
- **Минусы:** нет кэша между заданиями — зависимости, Docker-слои и `_work` каждый раз скачиваются и собираются заново, сборки дольше; на регистрацию уходит несколько секунд перед каждым заданием.
- GitHub: для перерегистрации нужен личный токен (PAT) или вход `gh` (токен self-hosted раннера живёт час). Он хранится в `/etc/runner-setup/СЛУЖБА.env` (`0600`, root; задания его не видят) или в `%ProgramData%\runner-setup\ЗАДАЧА\` (доступ: администраторы, SYSTEM и учётная запись раннера — в нативном режиме Windows задания, работающие от той же учётной записи, технически могут его прочитать, поэтому дайте fine-grained PAT только на этот репозиторий). Без личного токена (PAT) раннер выполнит одно задание и снимется с регистрации. Удаление снимает ожидающую регистрацию через API.
- Gitea: нужен act_runner 0.2.12+; токен self-hosted раннера Gitea многоразовый и хранится так же. На старых серверах Gitea act_runner сам переходит в режим «одно задание».
- GitLab Runner одноразового режима не имеет: чистую среду на каждое задание даёт executor `docker` (новый контейнер на задание).
- На Linux нужен systemd (в WSL меню предложит его включить).

## Обязательные метки раннера

При регистрации раннер всегда получает метки, которые нельзя убрать вводом: `self-hosted`; ОС (`Linux` / `Windows`); архитектура по хосту (`X64`, `X86`, `ARM`, `ARM64`; регистр как у GitHub); `docker` — если раннер организован в Docker-контейнере (для контейнера ОС — ОС контейнера). Свои метки (`--labels` / `-Labels`, поле в меню) добавляются после них, повторы (без учёта регистра у GitHub) убираются. Правила одни для Linux, Windows и Docker-образов: `data/labels.tsv`.

| Площадка | Что получается |
|---|---|
| GitHub | `self-hosted,Linux,X64[,docker][,свои]` (`--labels`) |
| Gitea / Forgejo | те же имена со схемой `host`: `self-hosted:host,Linux:host,X64:host[,docker:host]`, затем свои; пусто — ещё метки по умолчанию: на Linux — метки act_runner (Docker-образы `ubuntu-*`), на Windows (нативно и в Windows-контейнере) — `windows:host`, чтобы `runs-on: windows` продолжал работать. Список `labels` в `config.yaml` очищается, иначе он перекрывал бы `--labels` |
| GitLab Runner | теги с теми же именами (в Windows-контейнере — `Windows`): `tag_list` при создании раннера через API или `--tag-list` со старым токеном регистрации; в обоих случаях раннер по-прежнему берёт и задания без тегов (`run_untagged`). Токен self-hosted раннера `glrt-...`, выданный вручную в веб-интерфейсе, теги не принимает: скрипт предупредит, их надо добавить в GitLab |

Итоговый список виден в сводке меню (строка «Метки (обязательные + свои)») и в выводе/логе установки. Одноразовые (ephemeral) раннеры регистрируются перед каждым заданием с теми же метками.

## Способ установки, пользователь и каталог

Меню спрашивает это для каждого раннера, те же параметры есть у отдельных скриптов.

**Способ установки**

| | Linux (`--mode`) | Windows (`-Mode`) |
|---|---|---|
| `native` / `Native` (по умолчанию) | systemd-сервис | служба Windows (GitHub, GitLab) / задача планировщика (Gitea) |
| `docker` / `Docker` | контейнер с `--restart unless-stopped` | Linux-контейнер (`-ContainerOs Linux`, по умолчанию, linux-runner) или Windows-контейнер (`-ContainerOs Windows`, windows-runner; Docker Desktop в режиме Windows containers, образы `docker/*-runner-windows`, GitLab — только executor `shell`, `docker.sock` не применяется) |

В Docker-режиме: GitHub — собирается свой образ из `docker/github-runner` (официального нет; внутри Docker CLI, git, Python, сборочные инструменты), GitLab — `gitlab/gitlab-runner`, Gitea — `gitea/act_runner`. Токены передаются через env-файл с правами 0600 в каталоге раннера. `docker.sock` пробрасывается только по явному флагу `--docker-socket` / `-DockerSocket` (меню спрашивает) — для всех трёх площадок; без него GitLab (executor `docker`) и Gitea не смогут запускать задания в контейнерах. GitLab-токен при регистрации передаётся через окружение (`CI_SERVER_TOKEN`), а не аргументом; нативный `act_runner` принимает токен только аргументом `--token`. Для ряда инструментов (Node.js, Go, kubectl, Terraform, Packer, gh, Gradle, нативный gitlab-runner) `prepare-env.sh` и `gitlab-runner.sh` проверяют SHA-256 по опубликованным разработчиком суммам. Если Docker не установлен, Linux-скрипты поставят его сами. На Windows, если Docker Desktop не установлен или не запущен, Docker-режим останавливается с понятным сообщением (как установить), меню предлагает нативный режим, нативный GitLab с executor `docker-windows` проверяет Docker до регистрации (иначе берите `shell`), а удаление Docker-раннера не падает, а предупреждает, что контейнер не остановлен. Скрипты и меню не только предупреждают, но и предлагают помочь: установить Docker Desktop (winget), запустить его и дождаться демона, переключить режим Linux/Windows-контейнеров, включить WSL (`wsl --install` или dism); в неинтерактивном запуске (`RUNNER_NONINTERACTIVE=1`) или при отказе выводятся точные ручные шаги. После установки Docker Desktop и WSL нужна перезагрузка. Все вызовы winget идут только через источник `winget` (`--source winget`), поэтому сбой источника `msstore` (например, ошибка сертификата 0x8A15005E за прокси или антивирусом) их не ломает; пакеты, которые всё же не установились, перечисляются в конце `Prepare-Env.ps1`. Отсутствие группы `docker-users` без Docker Desktop — штатное предупреждение. Если WSL не установлен, меню предлагает его установить, а `Prepare-Env.ps1 -Docker` предупреждает, что Docker Desktop нужен WSL 2 (`-Wsl`).

**Пользователь, пароль и проверка входа**

Раннер выполняет чужой код, поэтому по умолчанию он работает от **отдельной непривилегированной учётной записи**:

| | По умолчанию | Можно, с предупреждением |
|---|---|---|
| Linux | служебный пользователь `runner` / `gitlab-runner` / `act_runner` без `sudo` и **без группы `docker`** (доступ к docker-сокету равен root) | текущий пользователь (не рекомендуется), `root` и пользователи из групп `sudo`/`wheel`/`docker` — скрипт и меню предупреждают, что задания получат права root |
| Windows | служебная учётная запись без пароля и прав администратора (`-RunAs Virtual`): служба — виртуальная `NT SERVICE\<служба>`, задача планировщика (Gitea, одноразовые) — `NETWORK SERVICE` с собственным SID задачи `NT TASK\<задача>`; права на каталог раннера выдаются ей явно | `-RunAs System` (`NT AUTHORITY\SYSTEM`, полный доступ к хосту — предупреждение и подтверждение в меню), `-ServiceUser` (текущий пользователь — «не рекомендуется», член Administrators — предупреждение) |

Группа `docker` на Linux выдаётся пользователю раннера только когда без неё раннер не работает: act_runner с метками `docker://`, GitLab с executor `docker`, а для GitHub — по флагу `--docker-group` (меню спрашивает, по умолчанию «нет»; нужен для заданий с `container:`/`services:` и docker-actions). Каждый раз выводится предупреждение, что это равно root. На Windows GitLab с executor `docker-windows` и служебной учёткой добавляет её в `docker-users` (тоже с предупреждением). В Docker-режиме Windows задача/контейнер управляются от SYSTEM (Docker Desktop требует прав администратора). Секреты одноразовых раннеров (`/etc/runner-setup`, `%ProgramData%\runner-setup\ЗАДАЧА`) доступны только root/администраторам, SYSTEM и учётке раннера (на Windows — только чтение, запись — лишь в свой журнал).

Ещё безопаснее: эфемерные раннеры (`--ephemeral`) или раннер на отдельной машине/VM без боевых сервисов и ключей, без публичных репозиториев и workflow из форков без одобрения, минимум секретов (OIDC вместо долгоживущих ключей), сторонние actions по SHA и минимальные права `GITHUB_TOKEN`.

- Linux: `--user NAME` (по умолчанию `runner`, `gitlab-runner`, `act_runner`); если пользователя нет, он создаётся (`useradd --system`, без sudo). Раннер, его файлы и сервис принадлежат этому пользователю; в группу `docker` он добавляется только когда это нужно (см. выше). `--user root` работает (для GitHub с `RUNNER_ALLOW_RUNASROOT=1`), но с предупреждением.
  - **Пароль (необязательно)** передаётся только через переменную окружения `RUNNER_USER_PASSWORD` или файл `--password-file ФАЙЛ` (права `0600`/`0400`, владелец root; иначе скрипт отказывается), **никогда аргументом командной строки**. В меню пароль вводится скрыто.
  - Для нового пользователя пароль задаётся через `chpasswd`. Затем всегда проверяется вход: `sudo -u ПОЛЬЗОВАТЕЛЬ -H true`; если пароль указан, дополнительно проверяется сам пароль через PAM (`su` под непривилегированным пользователем в псевдотерминале, поэтому проверка не обходится правами root). Неверный пароль или запрет входа (оболочка `nologin`, заблокированная учётная запись) останавливают установку. Меню для существующего пользователя проверяет пароль сразу и даёт три попытки.
  - Без пароля проверяется только `sudo -u`: для сервисных пользователей этого достаточно.
- Windows: `-RunAs Virtual|System|User` (по умолчанию `Virtual`; без `-RunAs` значение выводится из `-ServiceUser`: пусто или `NT SERVICE\…` — Virtual, `SYSTEM` — System, иначе User). `-ServiceUser DOMAIN\user` — учётная запись службы для `User` (локальный, доменный пользователь или gMSA). Пароль: переменная `RUNNER_SERVICE_PASSWORD` или `-ServicePasswordFile ФАЙЛ` (доступ только у владельца, Administrators и SYSTEM; параметра `-ServicePassword` нет). Перед установкой пароль проверяется через `LogonUser` (advapi32); при неверном пароле или недоступной учётной записи установка останавливается. Меню вводит пароль скрыто и даёт три попытки. Для встроенных записей (`NT AUTHORITY\...`, `SYSTEM`, `LocalService`, `NetworkService`) пароль не нужен. Служебная учётка (`Virtual`): GitHub и GitLab ставят службу и переводят её на `NT SERVICE\<служба>` (`sc.exe config … obj=`), Gitea и одноразовые раннеры — задача от NETWORK SERVICE с SID задачи. В Docker-режиме не применяется.
  - Ограничение: сами установщики `config.cmd` (GitHub) и `gitlab-runner install` принимают пароль только аргументом, поэтому на время установки он виден в списке процессов хоста администраторам. Это ограничение инструментов, наши скрипты на уровне пользователя пароль аргументом не принимают.
- Docker-режим: контейнеры GitLab и Gitea работают от root внутри контейнера, а каталог раннера принадлежит выбранному пользователю; контейнер GitHub работает с UID/GID выбранного пользователя.

**Каталог установки** (`~` — домашняя папка выбранного пользователя / профиль учётной записи службы)

| Параметр | Нативный раннер | Файлы Docker-режима |
|---|---|---|
| по умолчанию | `~/runner` | `~/runner/docker` |
| `--folder NAME` / `-Folder NAME` | `~/git-runner/NAME/<площадка>` | `~/git-runner/NAME/<площадка>/docker` |
| `--dir PATH` / `-Dir PATH` | `PATH` (`~` раскрывается) | `PATH/docker` |

`<площадка>` — `github`, `gitlab` или `gitea`, `NAME` — имя, которое вы задаёте. **Правило для `NAME`:** только строчные латинские буквы (a–z), цифры и тире; кириллица, заглавные буквы, пробелы и прочие символы запрещены (скрипты и меню отклоняют такое имя; меню запрашивает имя повторно). В меню недопустимые символы стираются сразу при наборе (кириллица, пробелы и т. п. просто не появляются), заглавные латинские буквы становятся строчными (`Server` → `server`). Имя проверяется повторно перед установкой и удалением (в меню и в скриптах): пустое имя или не соответствующее правилу останавливает выполнение, ничего не делается. В скриптах (`--folder`) заглавные латинские приводятся к строчным, а имя с недопустимыми символами отклоняется с ошибкой. Это правило не относится к `--dir`. В папке `docker` лежит всё, что нужно контейнеру: `build/` (Dockerfile и entrypoint для GitHub), `data/` или `config/`, `.env` и маркер установки. Сами образы хранит Docker.

**Совпадение имени и площадки.** Если раннер с таким же `NAME` и площадкой уже установлен (нативно или в Docker), скрипт установки не перезаписывает его: он сообщает, что такой раннер уже существует, и завершается с кодом 3 (Linux) или ошибкой (Windows). Меню в этом случае предлагает выбрать другое имя или удалить текущий раннер и установить заново (для GitHub потребуется remove-токен). То же касается `--dir`, если путь уже занят раннером.

Несколько раннеров на одной машине ставьте в разные каталоги: от `NAME` зависят имена сервиса или задачи (`gitlab-runner-NAME`, `act_runner-NAME`). В каталоге лежит файл `.runner-setup` с режимом установки: по нему `remove` понимает, что удалять (сервис или контейнер), поэтому при удалении указывайте тот же `--folder` (или `--dir`) и `--user`.

## Лицензионные соглашения сторонних компаний

Некоторые компоненты ставятся только после согласия с условиями другой компании. Скрипты не соглашаются за вас молча: перед установкой печатается отдельный блок «Лицензионные соглашения сторонних компаний» (§, пурпурный цвет), а на каждом таком шаге печатается строка `§ Лицензия: условия (производитель) — принята/отклонена` при любом режиме. Строка с результатом, ссылкой и способом согласия (`auto`, `user`, `noterm`) пишется в общий лог (`LICENSE ACCEPTED` / `LICENSE DECLINED`), а в конце итога есть таблица «Лицензионные соглашения».

| Производитель | Условия | Где встречается |
|---|---|---|
| Google | Android SDK License Agreement (все лицензии `sdkmanager --licenses`) | `--android`, `--ndk`, `--androidextra` / `-Android`, `-Ndk`, `-Androidextra` |
| Google | Google Chrome Terms of Service | `--chrome` / `-Chrome` |
| Microsoft | Microsoft Edge license terms (и msedgedriver) | `--edge` / `-Edge` |
| Anaconda Inc. | Anaconda Terms of Service (платно для организаций от 200 человек) | `--miniconda` / `-Miniconda` |
| GitHub | CodeQL Terms and Conditions (закрытый код — по лицензии Code Security) | `--codeql` / `-Codeql` |
| MongoDB Inc. | Server Side Public License v1 | `--mongodb` / `-Databases` (только MongoDB Server) |
| SUSE / openSUSE | лицензии пакетов zypper (`--auto-agree-with-licenses`) | любой запуск на хосте с zypper |
| Microsoft | соглашения пакетов и источника winget (`--accept-package-agreements`, `--accept-source-agreements`) | любой запуск `Prepare-Env.ps1` |
| Microsoft | Visual Studio 2022 Build Tools / Community | `-BuildTools`, `-Vs` |
| Docker Inc. | Docker Subscription Service Agreement (платно для компаний больше 250 человек или 10 млн долларов выручки) | `-Docker`, установка Docker Desktop из меню и скриптов раннеров |
| Microsoft | Windows SDK, WinAppDriver, Cosmos DB Emulator, Service Fabric, .NET Framework Developer Pack, SqlPackage, OLE DB Driver | `-Windowssdk`, `-Winappdriver`, `-Cosmosdb`, `-Servicefabric`, `-Dotnet`, `-Sqltools` |
| Microsoft | лицензия базовых образов Windows-контейнеров (servercore) | раннер в Windows-контейнере, executor `docker-windows` |

**Как даётся согласие.** В меню на экране сводки есть отдельная галочка **«Автоматически принимать условия лицензий»** (клавиша `l`, по умолчанию выключена), без меню — флаг `--accept-licenses` (`prepare-env.sh`) / `-AcceptLicenses` (`Prepare-Env.ps1` и скрипты раннеров Windows). Если галочка выключена, установка останавливается на каждом шаге с такими условиями и спрашивает вас: в полноэкранном меню — окном с производителем, названием условий и ссылкой, в обычном терминале — вопросом `[y/N]`. Отклонённые условия означают, что компонент пропускается (в итоге — «пропущено»); для winget и zypper отклонение означает запуск без ключей согласия. Без терминала и без флага условия отклоняются. Chocolatey, rustup, Temurin и остальные открытые инструменты условий не принимают и в список не входят.

## Где нужен ваш ввод (кроме лицензий)

Сами шаги установки ничего не спрашивают и не ждут клавиатуру: каждая команда получает пустой ввод, apt идёт с `DEBIAN_FRONTEND=noninteractive`, `NEEDRESTART_MODE=l` (needrestart только перечисляет службы, без окна) и старыми файлами настроек (`--force-confold`), установщики Windows — с тихими ключами, без перезагрузки. Вопрос без ответа даёт «нет» и жёлтую строку, а не зависание. Ввод, который всё-таки нужен от человека, объявляется заранее: в сводке меню (строка «Нужно от вас»), блоком «Нужен ваш ввод или действие» перед установкой, строкой `[!]` в начале шага и в общем логе (`INPUT NEEDED …`).

| Когда | Что нужно от вас |
|---|---|
| До запуска | Права администратора: `sudo` спросит пароль (Linux), окно UAC (Windows). Токен раннера, пароль пользователя и т. п. вводятся в формах меню до начала установки, скрытым вводом |
| После Docker (Linux) | Пользователям группы `docker` выйти и войти снова (или перезапустить службу раннера) |
| После WSL (Windows) | Перезагрузка; первый запуск Ubuntu спросит имя и пароль пользователя Linux (дистрибутив ставится с `--no-launch`, скрипт за вас их не вводит) |
| После Docker Desktop (Windows) | Перезагрузка, затем первый запуск Docker Desktop: его окно соглашения и выбор режима контейнеров; вход в Docker Hub по желанию |
| После Visual Studio / Build Tools | Иногда перезагрузка (код 3010): скрипт сам не перезагружает, итог пишет «нужна перезагрузка» |
| Область «один пользователь» | Войти снова и перезапустить службу раннера, чтобы подхватились PATH и переменные |
| Вопросы «Установить Docker/WSL сейчас?» | Задаются только в консоли; без неё (этап меню, служба, `RUNNER_NONINTERACTIVE=1`) ответ «нет» и подсказка, как поставить вручную |

## Меню: подробно

В корне репозитория лежат два меню — `menu-linux.sh` и `menu-windows.cmd` (запускает внутренний `windows/menu.ps1`). Это мастер на весь экран терминала (очистка экрана, заголовок в рамке, полоса шагов, подсказки по клавишам): **Площадка → Пользователь → Инструменты → Токен → Запуск**. Ссылка, пользователь, пароль и инструменты задаются **до** установки; токен, метки и регистрация раннера — сразу **после** установки окружения (см. «Порядок установки»). На последнем шаге мастера показывается сводка (пароль скрыт), и тяжёлые операции начинаются только после подтверждения. В сводке перечислены лицензии сторонних компаний, которые встретятся при установке, и галочка «Автоматически принимать условия лицензий» (`l`). Из сводки можно вернуться к любому шагу (`2` — пользователь и каталог, `3` — инструменты, `4` — токен при удалении раннера), начать заново (`1`) или отменить (`0`); в полноэкранном режиме то же выбирается стрелками. Меню также умеет только подготовить окружение и удалить раннер.

**Язык меню.** Перед первым шагом меню спрашивает язык: русский или English (на выбор влияют тексты меню и ход установки; сообщения об ошибках самих скриптов установки остаются на русском). Вопрос можно пропустить, задав переменную `MENU_LANG=ru` или `MENU_LANG=en` (Linux: `sudo MENU_LANG=en ./menu-linux.sh`; Windows: `set MENU_LANG=en` перед `menu-windows.cmd`). Выбранный язык передаётся и в Linux-меню при запуске через WSL. Все тексты лежат в папке `lang/` (`ru.lang`, `en.lang`, строки `КЛЮЧ=значение`); чтобы добавить язык, скопируйте `lang/en.lang` в `lang/КОД.lang` и переведите значения — меню покажет его в выборе языка, проверка — `bash tests/lang.test.sh`.

### Полноэкранный режим (TUI)

В интерактивном терминале не меньше 60×20 меню работает как полноэкранное приложение: рамка, полоса шагов, списки со стрелками, чекбоксы, формы с полями и скрытым вводом, живой экран хода установки. Ничего дополнительно ставить не нужно, меню работает на «голом» хосте сразу после клонирования:

Внизу рамки две строки подсказок клавиш: если подсказки не помещаются в одну строку, они делятся на две по границе « · ».

- **Linux** (`linux/tui.sh`) — чистый bash и ANSI-последовательности (нужны только bash 4+ и `stty`, без dialog/whiptail/ncurses); отдельный экран терминала, после выхода прежнее содержимое терминала возвращается.
- **Windows** (`windows/Tui.ps1`) — консольный API .NET (`[Console]`) в Windows PowerShell 5.1, без модулей; работает в conhost и Windows Terminal. Каждый этап установки запускается отдельным процессом `powershell.exe` в той же консоли, его вывод перенаправлен в файл. Вопросы, которые скрипты задали бы по ходу (например, «установить WSL для Docker Desktop?»), меню задаёт заранее, а вопросы о лицензиях показывает окном прямо во время установки (этап ждёт ответа); помощь с Docker Desktop (установка, запуск, переключение Linux/Windows-контейнеров) и WSL тоже идёт на экране хода.

Почему не один кроссплатформенный бинарник: его пришлось бы собирать, подписывать и скачивать на каждый хост, а антивирусы и политики Windows часто блокируют неподписанные исполняемые файлы. Скрипты же уже лежат в репозитории, читаются и проверяются глазами и не требуют ничего, кроме bash или PowerShell, которые есть на хосте.

```
╭─ RUNNER SETUP · Linux ──────────────────────────────────────────── RU ─╮
│ ✓ 1 › ✓ 2 › ● 3 Инструменты › ○ 4 › ○ 5                                │
├────────────────────────────────────────────────────────────────────────┤
│ Набор инструментов                                                     │
│                                                                        │
│ Отметьте группы или отдельные инструменты. Базовая группа ставится     │
│ всегда.                                                                │
│                                                                        │
│   [x] Базовая группа — git, jq, сборка, Python…  включено по умолчанию │
│   [x] Full package — все группы целиком                  выбрано 80/80 │
│   [x] ▸ Языки и рантаймы                                         23/23 │
│   [x] ▸ Сборка и компиляторы                                     13/13 │
│   [x] ▾ Контейнеры и облако                                      17/17 │
│ ▸     [x] Docker Engine + compose + buildx                             │
│       [x] Podman, Buildah, Skopeo                                      │
│       [x] kubectl + Helm                                               │
│       [x] Terraform                                                    │
│       [x] Packer                                                       │
├────────────────────────────────────────────────────────────────────────┤
│ Пробел — отметить · <- -> — раскрыть · d — по умолчанию · a — всё      │
│ +/- — все группы · Enter — далее · Esc — назад                         │
╰────────────────────────────────────────────────────────────────────────╯
```

| Где | Клавиши |
|---|---|
| Списки и меню | `↑` `↓` `PgUp` `PgDn` `Home` `End` — перемещение, `Enter` — выбрать, цифра — сразу пункт с этим номером, `Esc` — на шаг назад (на первом экране — выход) |
| Инструменты | `Пробел` — отметить пункт или группу целиком, `→` / `←` — раскрыть / свернуть группу (на стеке со значком `▸` — список версий), `d` — версия по умолчанию, `a` — всё (Full package), `+` / `−` — раскрыть / свернуть все группы, `Enter` — дальше |
| Формы | ввод текста, `←` `→` `Home` `End` `Backspace` `Del` `Ctrl+U` — правка, `Enter` / `↓` / `Tab` — следующее поле (в последнем поле `Enter` отправляет форму), `↑` / `Shift+Tab` — предыдущее, `Пробел` — флажок, `←` `→` — вариант выбора |
| Ход установки | `L` — развернуть вывод на весь экран и обратно, `Ctrl+C` — прервать текущий этап (останавливается вся группа процессов; на Windows — дерево процессов через `taskkill /T`) |
| Итог | `L` — пролистать весь экранный вывод, `Enter` — выйти |

- Секреты (токены, пароли) показываются только точками `•••`, хранятся в памяти меню и передаются скриптам через переменные окружения (`RUNNER_TOKEN`, `RUNNER_USER_PASSWORD`), никогда аргументами.
- Имя раннера в поле «Имя раннера (папка)» фильтруется при наборе: кириллица, пробелы и прочие символы не вводятся, заглавные становятся строчными.
- Esc возвращает на предыдущий шаг, значения уже заполненных полей сохраняются (токен тоже). Из сводки можно перейти к любому шагу; после правки меню возвращается к сводке.
- **Проверки перед запуском.** Пока меню проверяет доступ к репозиторию и вход в gh, пароль, ищет установленные раннеры, собирает план удаления или оценивает место на диске, сразу после заголовка экрана крутится значок с названием проверки (без TUI — в строке консоли), чтобы было видно, что меню не зависло.
- **Экран хода установки.** Этапы (создание пользователя → подготовка окружения → установка раннера) идут в фоне; сверху — этапы со значками (`✓` готово, `!` с предупреждениями, `✗` ошибка, спиннер — идёт), ниже — шаги `[n/N]` текущего этапа со временем и выполняемой командой, внизу — последние строки вывода. Скрипты сообщают о шагах через файл событий (`RS_EVENTS`; `_ev` в `linux/common.sh`, `Send-Event` в `windows/Common.ps1`); без меню вывод скриптов прежний — нумерованные шаги `[n/N]` и таблица «Итог».
- Если раннер с таким именем уже есть, меню прямо на этом экране предлагает другое имя или удаление текущего (для GitHub — с remove-токеном) и продолжает.
- В конце показывается итог по этапам и пути к логам; после выхода итог (и таблицы «Итог» скриптов) остаётся в терминале. Весь экранный вывод сохраняется в `/var/log/runner-setup/menu-*.out` (Linux, права 0600) или `%TEMP%\runner-setup\menu-*.out` (Windows), подробный лог команд — в `install-*.log`, как раньше.
- **Запасной режим «вопрос — ответ»** (меню с номерами) включается сам, если терминал не интерактивный (ввод из конвейера или файла), окно меньше 60×20, `TERM=dumb` (Linux), PowerShell ISE или другой не консольный хост (Windows), или задано `RUNNER_PLAIN=1` либо `RUNNER_NONINTERACTIVE=1`: `sudo RUNNER_PLAIN=1 ./menu-linux.sh`, на Windows — `set RUNNER_PLAIN=1` перед `menu-windows.cmd`.
- Пункт Windows-меню «Раннер внутри WSL» отдаёт консоль Linux-меню в дистрибутиве, и оно тоже открывается в полноэкранном режиме.

**Пользователь (шаг 2).** Варианты:

1. **Служебная учётная запись (по умолчанию):** Linux — `runner`/`gitlab-runner`/`act_runner` без sudo и docker (GitHub в нативном режиме спрашивает про группу `docker`, по умолчанию «нет»); Windows — `NT SERVICE\<служба раннера>` (у задач планировщика — NETWORK SERVICE с SID задачи).
2. **Системная учётная запись** (Windows: `NT AUTHORITY\SYSTEM`) / **Суперпользователь** (Linux: `root`) — полный доступ к хосту, меню предупреждает и просит подтверждения.
3. **Текущий пользователь** — помечен «не рекомендуется» (на Linux — тот, кто вызвал `sudo`; на Windows — запись, под которой открыт PowerShell, с проверкой пароля).
4. **Существующий** — выбор из списка или по имени, пароль вводится скрыто и проверяется (три попытки); если пользователь в группах `sudo`/`wheel`/`docker`, меню Linux предупреждает и просит подтверждения.
5. **Создать нового с нужными правами.** Пароль вводится дважды (на Linux необязателен), права отмечаются галочками: Linux — группа `docker` (по умолчанию выключена: равна root), администратор (`sudo`/`wheel`), `sudo` без пароля (`/etc/sudoers.d`, проверяется `visudo`); Windows — группа Administrators, `docker-users` и право «Вход в качестве службы» (выдаётся всегда). После создания вход проверяется. Отдельно пользователя создаёт `linux/create-user.sh --user NAME [--groups docker] [--sudo none|password|nopasswd]` (пароль — через `RUNNER_USER_PASSWORD` или `--password-file`).

**Токен (шаг 4).** В пути «по ссылке» — личный токен (PAT) / вход `gh` / токен self-hosted раннера (см. выше), доступ проверяется сразу. Вводится скрыто, передаётся скриптам через `RUNNER_API_TOKEN` / `RUNNER_TOKEN`; рядом с вводом подсказка, где его взять. Для удаления GitHub-раннера запрашивается remove-токен.

**Инструменты (шаг 3): группы вместо длинного списка.** Девять групп — «Языки и рантаймы», «Сборка и компиляторы», «Контейнеры и облако», «Базы и сервисы», «Android и мобильные», «Браузеры и тесты», «Установщики», «Безопасность», «Инструменты». У каждой есть счётчик и отметка `[x]` (все), `[~]` (часть), `[ ]` (ничего). Номер группы открывает её список; `tN` отмечает или снимает группу целиком; в открытой группе `a` переключает все пункты, номера — отдельные.

- **Базовая группа** (подготовка окружения: git, jq, сборка, Python и т. п., и установка выбранного раннера) всегда отмечена (в списке — «включено по умолчанию»): снять её нельзя, «Full package» её тоже не затрагивает.
- **Full package** (`0`) зависит от остальных пунктов: отмечен, только когда отмечены все; `0` отмечает все пункты, повторно — снимает все.
- По умолчанию отмечено всё. Если отмечены все стеки, скрипту передаётся `--full` / `-Full`, иначе — флаги отмеченных стеков; для стеков с версиями добавляются списки (`--python 3.9,3.12 --python-default 3.12` / `-PythonVersion '3.9,3.12' -PythonDefault 3.12`).
- `vN` в открытой группе — выбор версий стека N (Python, Node.js, JDK, Go, .NET).

### WSL

- **Из Linux (внутри WSL)** меню определяет WSL. Нативный режим использует systemd: если в дистрибутиве он выключен, скрипт добавляет `systemd=true` в `/etc/wsl.conf`, завершается с кодом 4 и просит выполнить `wsl --shutdown`; после перезапуска установка продолжается как на обычном Linux. Docker-режим без systemd запускает dockerd через `service docker start`.
- **Из Windows** пункт меню «Раннер внутри WSL» показывает установленные дистрибутивы (при отсутствии предлагает `wsl --install -d Ubuntu`), запускает в выбранном `menu-linux.sh` от root и предлагает задачу планировщика «WSL-keepalive-…»: WSL останавливается, когда в нём нет процессов, а раннеру нужно, чтобы дистрибутив работал.
- Файлы `*.sh` хранятся с LF-переводами строк (`.gitattributes`), чтобы клонирование на Windows не ломало их внутри WSL.

```bash
sudo ./menu-linux.sh          # Linux
```
```powershell
menu-windows.cmd             # Windows: двойной клик или cmd, сам запросит администратора
```

Ниже — прямой запуск отдельных скриптов без меню.

## Linux (нужен root)

```bash
sudo ./linux/prepare-env.sh --full                     # на шагах с чужими лицензиями спросит согласие
sudo ./linux/prepare-env.sh --android --accept-licenses   # без вопросов (CI, автоматизация)
sudo ./linux/prepare-env.sh --python 3.8,3.10,3.12,3.13 --python-default 3.12 --node 22,24 --java 11,17,21
sudo RUNNER_API_TOKEN=github_pat_XXXX ./linux/github-runner.sh install --repo owner/repo --ephemeral --mode docker
sudo ./linux/github-runner.sh install --repo https://github.com/owner/repo      # токен — через gh (gh auth login)
sudo RUNNER_API_TOKEN=glpat-XXXX ./linux/gitlab-runner.sh install --repo https://gitlab.example.com/group/project --executor docker
sudo RUNNER_TOKEN=XXXX ./linux/github-runner.sh install --url https://github.com/OWNER/REPO --labels build,linux
sudo RUNNER_TOKEN=glrt-XXXX ./linux/gitlab-runner.sh install --url https://gitlab.example.com --executor docker --mode docker --folder ci1 --user ci
sudo RUNNER_TOKEN=XXXX ./linux/gitea-runner.sh install --url https://gitea.example.com
```

## Windows (PowerShell от администратора)

```powershell
.\windows\Prepare-Env.ps1 -Full                    # на шагах с чужими лицензиями спросит согласие
.\windows\Prepare-Env.ps1 -Android -AcceptLicenses  # без вопросов
.\windows\Prepare-Env.ps1 -PythonVersion 3.8,3.10,3.12,3.13 -PythonDefault 3.12 -NodeVersion 22,24 -JavaVersion 11,17,21
$env:RUNNER_API_TOKEN = 'github_pat_XXXX'
.\windows\GitHub-Runner.ps1 -Action Install -Repo owner/repo -Ephemeral
Remove-Item Env:\RUNNER_API_TOKEN
$env:RUNNER_TOKEN = 'XXXX'
.\windows\GitHub-Runner.ps1 -Action Install -Url https://github.com/OWNER/REPO -Labels build,win -Folder main
.\windows\GitLab-Runner.ps1 -Action Install -Url https://gitlab.example.com
.\windows\Gitea-Runner.ps1  -Action Install -Url https://gitea.example.com
```

Удаление: `remove` (Linux) / `-Action Remove` (Windows), с каталогом — `--purge` / `-Purge`; всё сразу — `uninstall.sh` / `Uninstall.ps1` (см. «Удаление»). Для GitHub нужен remove-токен — или `--repo`/`--url` с личным токеном (PAT) либо входом `gh`, тогда он получается сам (адрес берётся и из файла `.runner`).

Проверка разбора ссылок без сети: `bash tests/forge-parse.test.sh`. Таблица размеров, оценка места, журнал установки и поиск раннеров: `bash tests/state.test.sh`. Тексты интерфейса (ключи во всех `lang/*.lang` и в коде): `bash tests/lang.test.sh`. Проверка явных вызовов в PowerShell-скриптах: `pwsh -NoProfile -File tests/ps-explicit.test.ps1`. Общий каркас скриптов раннеров (флаги, Docker, одноразовый режим): `bash tests/runner-cli.test.sh`, `pwsh -NoProfile -File tests/runner-cli.test.ps1`. Карта файлов, флагов и точек входа — [docs/INDEX.md](docs/INDEX.md).

## Для кого ставить: все пользователи или один

Инструменты ставятся либо **для всех пользователей** (по умолчанию), либо **только для одного** — в меню это вопрос после выбора инструментов. «Только для пользователя» — это **пользователь, выбранный для раннера** (шаг «Пользователь»), а не тот, кто запустил меню; если потом сменить пользователя в сводке, область следует за ним. В «Подготовке окружения» без раннера — текущий пользователь. Если раннер работает от служебной учётной записи Windows (`NT SERVICE\…` / NETWORK SERVICE), от SYSTEM, от root или в Docker-режиме на Windows, своего профиля у учётки нет и доступно только «для всех». Служебного пользователя Linux меню создаёт до установки инструментов; на Windows профиль учётной записи, которая ещё ни разу не входила, создаётся автоматически.

| | Все пользователи | Один пользователь |
|---|---|---|
| Linux | `/usr/local`, `/opt`, `/etc/profile.d`, `/etc/environment`, кэш `/opt/hostedtoolcache` | `~/.local` (bin, opt, share), `~/.config/runner-setup/{profile.d,environment}`, кэш `~/.local/opt/hostedtoolcache`; подключается блоком в `~/.profile` и `~/.bashrc`, раннеру GitHub — через `.env` и `.path` |
| Windows | `C:\…` (vcpkg, Android, codeql …), `C:\hostedtoolcache\windows`, переменные и PATH машины | `%USERPROFILE%\runner-tools`, `%USERPROFILE%\hostedtoolcache\windows`, переменные и PATH этого пользователя (если он не вошёл, его раздел реестра подгружается на время установки) |
| Флаги | `--scope all` | Linux `--scope user [--scope-user ИМЯ]`, Windows `-Scope User [-ScopeUser ИМЯ]` |

> **Внимание: «один пользователь» не делает установку полностью личной.** Эта область касается только инструментов (кэш версий, `~/.local` / профиль, переменные и PATH пользователя). При любой области **на всю машину** ставятся:
> - Linux: системные пакеты apt/dnf/zypper/pacman (базовый набор, компиляторы, Java из пакетов, Ruby, PHP, R, базы данных, веб-серверы, Chrome, Edge, Azure CLI и др.), Docker Engine и его служба, репозитории и ключи пакетов, Homebrew (пользователь `linuxbrew`), службы systemd раннеров;
> - Windows: пакеты winget (Git, CMake, Python, Visual Studio / Build Tools, Docker Desktop, Chrome, Edge, .NET SDK и др. — в Program Files), пакеты Chocolatey (`C:\ProgramData\chocolatey`), компоненты Windows (WSL, контейнеры), службы и задачи раннеров.
>
> Их видят все пользователи; убирает их только «Удаление окружения раннера» (всё отмечено) без `--scope`. Меню показывает это предупреждение при выборе области и в сводке, а установка — в начале вывода (жёлтая строка `[!]`) и в общем логе (`SCOPE user …`).

## Место на диске

Перед установкой размер выбранных компонентов оценивается по [data/catalog/sizes.tsv](data/catalog/sizes.tsv) и сравнивается со свободным местом на каждом затронутом диске (системный, кэш инструментов, свои каталоги, `/var/lib/docker`, временный каталог, каталог раннера). Уже установленное в оценку не входит: инструмент найден в системе или версия уже лежит в кэше инструментов. **На каждом диске всегда остаётся 5% его объёма** сверх оценки (`RS_RESERVE_PCT`, по умолчанию 5).

```
Место на диске (оценка)
  /                     нужно 6.7 ГБ (+5% запас 12.5 ГБ) · свободно 59.9 ГБ · OK
```

**В выборе инструментов** (меню, шаг «Инструменты») у каждого пункта справа показан размер: `загр. 61 МБ · 190 МБ` — размер загрузки и место на диске после установки (оба замерены); если замерена только загрузка, показана одна она (`загр. 61 МБ`), а в итоги идёт оценка установки; `~1.1 ГБ` значит «оценка из каталога», без него размер замерен (источник указан в [data/catalog/sizes.tsv](data/catalog/sizes.tsv); у оценок источник `-`). У групп и у «Full package» — сумма отмеченного. Над списком обновляются итоги: сколько всего нужно на диск и скачать, сколько занимает временный кэш загрузок (до 1 ГБ во временной папке, удаляется после установки) и по каждому диску «свободно из всего · нужно + запас 5% · хватает / не хватает N». Уже установленные инструменты в сумму не входят.

Выбор инструментов (галочки, версии, кэш) запоминается в файле `~/.config/runner-setup/tools-selection.conf` (Windows: `%APPDATA%\runner-setup\tools-selection.conf`) и подхватывается при следующем запуске меню; чтобы вернуть «всё отмечено», удалите файл.

Над списком пакетов отдельный блок «Кэш и индекс размеров» из двух строк. **«Включить кэш пакетов для будущих установок»** (по умолчанию выключено): при включении скачанные пакеты сохраняются в локальную папку (`--save-packages` / `-SavePackages`), чтобы раннер потом можно было поставить без интернета; в итогах учитывается место под кэш (по размерам загрузок, где они известны, иначе грубо половина установленного). При выключенном кэше загрузки только временные и удаляются после установки. **«Загрузить индекс размеров»** (клавиша `u`) обновляет `sizes.tsv` из интернета без скачивания пакетов; результат показывается одной строкой над списком, а источник, который не ответил, оставляет прежнее значение.

Индекс размеров (в килобайтах, меню округляет до МБ вверх) заполняется **без скачивания пакетов**: `bash tools/refresh-sizes.sh` читает заголовки `Content-Length` (HEAD), индексы apt (`apt-cache show`: Size, Installed-Size), `index.json` Node.js, модуль `golang.org/toolchain` в proxy.golang.org, `releases.hashicorp.com`, метаданные npm и PyPI. Источники перечислены в [data/catalog/size-sources.tsv](data/catalog/size-sources.tsv). Размер установки у zip/xz-архивов (Node.js, Go, Terraform, Packer, Gradle, AWS CLI) читается из каталога архива запросами `Range` (`tools/archive-size.py`, нужен `python3`), поэтому у них нет значка `~`; у остальных пунктов установка остаётся оценкой. Для пакетов winget поля размера в манифесте нет, нужен HEAD по `InstallerUrl`.

Если не хватает — установка не начинается (код выхода 5, в меню раннер тогда не ставится). `--estimate` / `-Estimate` — только показать оценку; `--no-space-check` / `-NoSpaceCheck` — предупредить и продолжить. В меню оценка показана в сводке перед запуском.

## Удаление

В меню: **«Удаление раннеров»** показывает найденные раннеры (реестр runner-setup и поиск в `~/runner`, `~/git-runner/*/*` всех пользователей). **«Удаление окружения раннера»** сначала находит, что поставил runner-setup, и показывает пункты с галочками (по умолчанию отмечено всё): каждый раннер, инструменты по шагам установки (Node.js, Go, Docker …, с числом пакетов, путей и настроек), «без шага» (общие настройки и записи старых журналов), программы раннеров, служебные файлы, логи. Пакет или путь, который записан и за неотмеченным шагом, остаётся. Перед удалением всегда показан список того, что будет удалено, и нужно подтверждение.

```bash
sudo ./linux/uninstall.sh list                       # раннеры и журналы установки
sudo ./linux/uninstall.sh runner 2                   # раннер №2 из list (или путь к каталогу); --keep-dir — каталог оставить
sudo ./linux/uninstall.sh all --dry-run              # что будет удалено
sudo ./linux/uninstall.sh all                        # всё; --keep-packages, --keep-runners, --keep-logs, --scope user --scope-user ИМЯ
sudo ./linux/uninstall.sh items                      # найденные пункты: КЛЮЧ, подпись, подробно
sudo ./linux/uninstall.sh all --only tool:node --only runner:/home/runner/git-runner/o-r/github   # только выбранное
```
```powershell
.\windows\Uninstall.ps1 -Action List
.\windows\Uninstall.ps1 -Action Runner -Target 2
.\windows\Uninstall.ps1 -Action All -DryRun
.\windows\Uninstall.ps1 -Action Items
.\windows\Uninstall.ps1 -Action All -Only 'tool:Node','tool:Go'
```

Журнал установки записывает каждую строку с шагом, который её поставил (`тип  поле  поле  шаг`), поэтому выбор по шагам работает для установок этой версии и новее; записи старых журналов попадают в пункт «без шага».

Что удаляется «всё»: раннеры (служба/задача/контейнер, регистрация, каталог), пакеты, которых **не было до установки** (журнал `/var/lib/runner-setup/manifest-*.tsv`, `%ProgramData%\runner-setup\state\manifest-*.tsv`), созданные файлы и каталоги, переменные окружения и записи PATH, блок в `~/.profile`, `/etc/runner-setup`, `/usr/local/lib/runner-setup`, `%ProgramData%\runner-setup`, логи. Журнал ведётся с этой версии: то, что ставилось раньше, удаляется только как раннеры. Регистрацию GitHub без remove-токена (`RUNNER_TOKEN`, `RUNNER_API_TOKEN`, вход `gh`) снять нельзя — тогда раннер удаляется только на машине (`--local` / `-Local`), а регистрацию удалите в Settings → Actions → Runners.

Скрипты раннеров: `remove --purge` / `-Action Remove -Purge` удаляет и каталог раннера, `--local` / `-Local` — без remove-токена.

## Логи установки

Все логи лежат в одной папке: **Windows** — `%TEMP%\runner-setup\` (под администратором это `C:\Users\ИМЯ\AppData\Local\Temp\runner-setup\`), **Linux** — `/var/log/runner-setup/` (права 0600; если каталог создать нельзя — `$TMPDIR` или `/tmp`).

| Файл | Что внутри |
|---|---|
| `install-ДАТА.log` | Полный вывод **всех** команд запуска подряд. Каждая команда начинается строкой `===== время $ команда`; кадры прогресс-баров убраны, токены и пароли скрыты |
| `install-ДАТА/NN-флаг.log` | То же, но **отдельно по шагам**: `29-Android.log`, `05-node.log` … — полный лог одного инструмента |
| `menu-ДАТА-N.out` | Всё, что было на экране на этапе N меню (Windows: этап — отдельный процесс PowerShell) |

Путь к общему логу печатается в начале подготовки, при ошибке команды (вместе с логом шага и последними строками вывода) и в таблице «Итог» (там же — папка логов по шагам). В полноэкранном меню пути показаны на итоговом экране, клавиша `L` открывает экранный вывод.

**Как найти лог инструмента:** откройте папку `install-ДАТА` от нужного запуска (дата и время в имени) и файл с номером и названием шага из вывода `[n/N]`. Пример на Windows: `notepad "$env:TEMP\runner-setup\install-20261211-164814\29-Android.log"`; на Linux: `less /var/log/runner-setup/install-*/29-android.log`.

**Если шаг долго идёт.** Каждая программа установки запускается отдельным дочерним процессом без доступа к клавиатуре: неожиданный вопрос (например, лицензия) получает конец ввода, а не ждёт вечно. Пока программа работает, раз в минуту (у `sdkmanager` — раз в 30 секунд) печатается `… идёт N мин · последняя строка: …`. `sdkmanager` получает ответы «y» на лицензии только после вашего согласия (или с `--accept-licenses`) и снимается, если нет вывода 15 минут или прошло больше часа (код 124, причина — в логе). `Ctrl+C` останавливает текущую программу со всеми её дочерними процессами и выходит.

## Примечания

- Для публичных репозиториев не используйте self-hosted раннеры без изоляции (ephemeral/Docker).
