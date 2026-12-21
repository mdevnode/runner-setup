# Стек инструментов и версии

[← README](../../README.md) · [Индекс](INDEX.md)


**Без интернета (Linux, шаг 1).** `prepare-env.sh --save-packages` сохраняет скачанные архивы (uv, Node.js, Go) в `~/.cache/runner-setup/packages` (или `--store ПАПКА`) с `index.tsv` (хеш, размер, дата); `--offline` ставит только из этой папки с проверкой SHA-256, системные пакеты apt, dnf/yum, zypper, pacman и apk тоже сохраняются со всеми зависимостями (подпапка по менеджеру) и ставятся из папки. Уже сохранённое в папке меню не считает ни в загрузке, ни в месте под кэш. Новый патч Node.js/Go заменяет старый патч той же линии в кэше инструментов только после успешной установки.

**Без интернета (Windows).** `Prepare-Env.ps1 -SavePackages` после установки сохраняет установщики пакетов каталога (winget, choco, scoop) в `%LOCALAPPDATA%\runner-setup\packages` (или `-Store ПАПКА`) с `index.tsv`: способ, id, версия, SHA-256, размер, дата. `-Offline` ставит только из этой папки с проверкой хеша (winget — из файла с тихим ключом из манифеста; для `zip`/portable — нет). Через папку идут также zip Node.js и Go и все пакеты winget (JDK, Python, .NET …). Установка из файла без сети ещё не проверена на реальном хосте.

Меню показывает стеки чекбоксами (см. ниже); те же наборы выбираются флагами `prepare-env`. Версии — последние доступные на момент установки (Node — текущий LTS, .NET — LTS, JDK — 17). Для Python, Node.js, JDK, Go и .NET можно поставить **несколько версий рядом** (см. [«Несколько версий»](#несколько-версий-python-nodejs-jdk-go-net)).

**Вывод установки.** Подготовка идёт по шагам `[n/N] Название`: для каждого шага видно, какая команда выполняется (`$ winget install ...`, `$ apt-get install ...`; токены и пароли скрыты), и одна строка результата со временем (`[OK]`, `[=] уже установлено`, `[!!] ошибка, код ...` с последними строками вывода). В конце — таблица «Итог»: установлено / уже было / с предупреждениями / ошибки / пропущено. Полный вывод команд (без кадров прогресс-баров и спиннеров winget/choco) пишется в лог: Windows — `%TEMP%\runner-setup\install-*.log`, Linux — `/var/log/runner-setup/install-*.log`; путь показывается в начале, в итоге и при ошибке; шаги в нём отмечены строками `#####` (подробнее — «Логи установки» ниже). Язык этих сообщений совпадает с выбранным в меню (`MENU_LANG`).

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
| Redis, MongoDB, RabbitMQ | `--redis`, `--mongodb`, `--rabbitmq` / Windows: `-Redis`, `-Rabbitmq` | службы отключены; Windows — через Chocolatey (`redis-64`, `rabbitmq` вместе с Erlang); MongoDB на Windows — только в `-Databases` |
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

Сопоставление нашего стека с образами GitHub-hosted раннеров (Ubuntu 24.04, Windows Server 2025): [data/docs/hosted-image-comparison.md](data/docs/hosted-image-comparison.md). Карта файлов, флагов и точек входа: [data/docs/INDEX.md](INDEX.md).

