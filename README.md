# runner-setup

Скрипты и меню, которые за один проход готовят машину под self-hosted раннер CI (GitHub Actions, GitLab Runner, Gitea / Forgejo act_runner): ставят нужные инструменты, создают пользователя, регистрируют раннер по ссылке на репозиторий или организацию и умеют всё это убрать обратно. Работает на Linux и Windows, в том числе внутри WSL и в Docker.

## Что понадобится

| | Linux | Windows |
|---|---|---|
| Права | root (`sudo`) | PowerShell / `menu-windows.cmd` от администратора |
| Оболочка | bash 4+, `stty` | Windows PowerShell 5.1 (есть в системе) |
| Менеджер пакетов | apt, dnf/yum, zypper, pacman или apk | winget (запасной способ — Chocolatey, Scoop, если уже стоит) |
| Сеть | доступ к площадке (GitHub / GitLab / Gitea) и серверам загрузки; без интернета — после шага `--save-packages` (см. [stack.md](data/docs/stack.md)) | то же, `-SavePackages` |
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

Без меню, одной командой (подробнее — [platforms.md](data/docs/platforms.md)):

```bash
sudo ./linux/prepare-env.sh --docker --node 22,24 --python 3.12                 # только инструменты
sudo ./linux/github-runner.sh install --repo https://github.com/owner/repo      # раннер; токен — через gh auth login или RUNNER_API_TOKEN
```
```powershell
.\windows\Prepare-Env.ps1 -Docker -NodeVersion 22,24 -PythonVersion 3.12
.\windows\GitHub-Runner.ps1 -Action Install -Repo owner/repo                    # токен — RUNNER_API_TOKEN или вход gh
```

Удаление: пункты меню «Удаление раннеров» и «Удаление окружения раннера», либо `linux/uninstall.sh` / `windows/Uninstall.ps1` (см. [maintenance.md](data/docs/maintenance.md)).

## Что поддерживается

**Раннеры.**

| Раннер | Linux (`linux/`) | Windows (`windows/`) | Как работает |
|---|---|---|---|
| GitHub Actions | `github-runner.sh` | `GitHub-Runner.ps1` | systemd-сервис / служба Windows; нативно или в Docker |
| GitLab Runner | `gitlab-runner.sh` | `GitLab-Runner.ps1` | `gitlab-runner install`; нативно или в Docker |
| Gitea / Forgejo (act_runner) | `gitea-runner.sh` | `Gitea-Runner.ps1` | systemd / задача планировщика; нативно или в Docker |
| Меню (в корне репозитория) | `menu-linux.sh` | `menu-windows.cmd` | выбирает и запускает нужный скрипт из `linux/` или `windows/` |
| Подготовка среды | `prepare-env.sh [--full\|флаги]` | `Prepare-Env.ps1 [-Full\|флаги]` | набор инструментов, см. [stack.md](data/docs/stack.md) |
| Удаление | `uninstall.sh list\|runner\|all` | `Uninstall.ps1 -Action List\|Runner\|All` | всё, что поставил runner-setup, или раннеры по одному |
| Образы контейнеров (6) | `tools/refresh-images.sh [--only github,gitlab,gitea]` | `tools\Refresh-Images.ps1 [-Only …]` | Linux: копии официальных `ghcr.io/actions/actions-runner`, `gitlab/gitlab-runner`, `gitea/act_runner` под тегами `gh-runner`, `gl-runner`, `gitea-runner`; Windows: 3 образа на `servercore`. Установка раннера сверяет свежесть (не дольше 15 с) |

Режимы раннера: репозиторий, организация или группа GitLab; тип: постоянный, одноразовый (`--once`) или одноразовый авто (`--ephemeral`, перерегистрация перед каждым заданием по личному токену (PAT) или входу gh); служебный пользователь по умолчанию; обязательные метки. Каждый скрипт принимает действие `install` / `remove`, сам скачивает последнюю версию раннера под вашу архитектуру и регистрирует его. Токен self-hosted раннера можно передать аргументом или переменной `RUNNER_TOKEN` (так он не попадёт в историю команд).

**Инструменты и версии** (полная таблица флагов — в [stack.md](data/docs/stack.md); сравнение с GitHub-hosted образами — [hosted-image-comparison.md](data/docs/hosted-image-comparison.md)).

| Группа | Что входит | Версии |
|---|---|---|
| Несколько версий рядом (кэш инструментов раннера) | Python, Node.js, JDK (Temurin), Go, .NET SDK | Python 3.8–3.14 (по умолчанию 3.9–3.14, основная 3.12), PyPy 3.10/3.11; Node.js 18–26 (22, 24, 26; основная 24); JDK 8, 11, 17, 21, 25 (основная 17); Go 1.23–1.27 (1.25, 1.26); .NET 6–11 (8, 9, 10) |
| Сборка и языки | gcc/g++/make/cmake/ninja, MSVC Build Tools, LLVM, MinGW, Rust, Ruby, PHP, Kotlin, Swift, Haskell, Julia, R, Perl, Zig, Lua, Erlang, OCaml, Flutter, Bazel, Gradle, Ant, sbt | последние доступные; Rust — stable, Gradle и Bazelisk — последние |
| Контейнеры и облака | Docker (Engine / Desktop), Podman, kubectl, Helm, kind, Terraform, Packer, AWS CLI, Azure CLI, gcloud, Pulumi, k9s и др. | последние доступные |
| Браузеры и тесты | Chrome, Firefox, Edge, ChromeDriver, Geckodriver, Selenium, Playwright | Stable |
| Мобильная разработка | Android SDK и NDK, Flutter | build-tools 34.0.0, android-34, NDK 27.3.13750724 (extra: 35/36) |
| Базы данных и серверы | PostgreSQL, MySQL, MongoDB, Redis, RabbitMQ, nginx, Apache | службы остановлены, запускаются в job |
| Безопасность и качество | trivy, grype, syft, cosign, hadolint, gitleaks, CodeQL, golangci-lint, tflint | последние доступные |

**Определение стека по репозиторию (необязательно).** В дереве инструментов меню есть пункт «Определить стек по репозиторию» (рядом с индексом размеров): в отдельном меню вводится токен (для приватного), нажимается «Проверить», выбирается репозиторий из списка `сервис:автор/репозиторий`; скачиваются только список файлов и манифесты (`package.json`, `go.mod`, `pyproject.toml`, `pom.xml`, `*.csproj`, `Dockerfile`, workflow GitHub/Gitea, `.gitlab-ci.yml` и др., не больше 50 файлов), по ним отмечаются инструменты и версии Python, Node.js, JDK, Go, .NET. Публичный репозиторий читается без токена, приватный — с личным токеном (PAT); результат кешируется (по SHA ветки). Подробности — [installer-flow.md](data/docs/installer-flow.md).

Раннер внутри WSL: пункт убран из главного Windows-меню (решение владельца). Внутри WSL запускайте `menu-linux.sh` как на обычном Linux.

Язык меню — русский и English (`MENU_LANG=ru|en`). Установка идемпотентна: поставленное пропускается.

Если какой-то пакет не поставился (например, winget не нашёл его), подготовка окружения заканчивается «с предупреждениями»: в итоге видно «не установлено пакетов: N» и их список, а настройка раннера продолжается. Регистрацию раннера останавливают только ошибка самого скрипта и нехватка места на диске.

## Документация

Подробности разложены по файлам в [data/docs](data/docs):

| Файл | О чём |
|---|---|
| [stack.md](data/docs/stack.md) | какие инструменты ставит `prepare-env`, флаги, несколько версий Python / Node.js / JDK / Go / .NET, работа без интернета |
| [runners.md](data/docs/runners.md) | раннер по ссылке на репозиторий или организацию, токены, одноразовые раннеры, метки, пользователь и каталог |
| [licenses-and-input.md](data/docs/licenses-and-input.md) | лицензии сторонних компаний и всё, где установка ждёт вашего ввода |
| [menu.md](data/docs/menu.md) | меню и полноэкранный режим (TUI), WSL |
| [installer-flow.md](data/docs/installer-flow.md) | порядок шагов установщика от запуска до итога, индексация репозитория и автовыбор стека, решения владельца |
| [platforms.md](data/docs/platforms.md) | запуск без меню: Linux и Windows |
| [maintenance.md](data/docs/maintenance.md) | для кого ставить, место на диске, удаление, логи (два файла на запуск: `install-ДАТА.log` и `menu-ДАТА.out`) |
| [hosted-image-comparison.md](data/docs/hosted-image-comparison.md) | сравнение с образами GitHub-hosted |
| [INDEX.md](data/docs/INDEX.md) | карта репозитория: файлы, флаги, точки входа, тексты (`data/lang/`), ограничения |

Для разработчиков: тесты лежат в [linux/tools/tests](linux/tools/tests) и [windows/tools/tests](windows/tools/tests) (`bash linux/tools/tests/lang.test.sh`, `pwsh -NoProfile -File windows/tools/tests/catalog.test.ps1`), тексты интерфейса — в [data/lang](data/lang), данные каталога — в [data/catalog](data/catalog).

## Безопасность

- Для публичных репозиториев не используйте self-hosted раннеры без изоляции (ephemeral/Docker).
