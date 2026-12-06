# runner-setup

Скрипты установки self-hosted раннеров CI на Linux и Windows. Поддерживаются:

| Раннер | Linux (`linux/`) | Windows (`windows/`) | Как работает |
|---|---|---|---|
| GitHub Actions | `github-runner.sh` | `GitHub-Runner.ps1` | systemd-сервис / служба Windows |
| GitLab Runner | `gitlab-runner.sh` | `GitLab-Runner.ps1` | `gitlab-runner install` |
| Gitea / Forgejo (act_runner) | `gitea-runner.sh` | `Gitea-Runner.ps1` | systemd / задача планировщика |
| Меню | `menu.sh` | `Menu.ps1` | выбирает и запускает нужный скрипт |
| Подготовка среды | `prepare-env.sh [--full\|флаги]` | `Prepare-Env.ps1 [-Full\|флаги]` | набор инструментов, см. ниже |

Каждый скрипт принимает действие `install` / `remove`, сам скачивает последнюю версию раннера под вашу архитектуру (x64/arm64) и регистрирует его. Токен регистрации можно передать аргументом или переменной `RUNNER_TOKEN` (так он не попадёт в историю команд).

## Стек, который подготавливается для раннера

Меню предлагает «Полный» (рекомендуется), «Базовый» или «Выборочно» набор; то же делают флаги `prepare-env`. Версии — последние доступные на момент установки (Node — текущий LTS, .NET — LTS, JDK — 17).

| Компонент | Флаг Linux / Windows | Что ставится |
|---|---|---|
| **Базовый** (всегда) | — | git, git-lfs, curl/wget, jq, zip/unzip/tar/xz (Windows: 7-Zip), rsync, ssh-клиент, компиляторы gcc/g++ и make, cmake, ninja, pkg-config, OpenSSL dev, Python 3 + pip + venv |
| MSVC | `-BuildTools` (только Windows) | Visual Studio 2022 Build Tools, workload «Разработка на C++» (на Linux компиляторы входят в базовый набор) |
| Docker | `--docker` / `-Docker` | Linux: Docker Engine + compose + buildx; Windows: Docker Desktop |
| Node.js | `--node` / `-Node` | Node.js LTS, npm, corepack (yarn/pnpm) |
| Go | `--go` / `-Go` | последний Go |
| Java | `--java` / `-Java` | OpenJDK 17 (Windows: Temurin) + Maven |
| .NET | `--dotnet` / `-Dotnet` | .NET SDK (Linux — LTS, Windows — 8) |
| Rust | `--rust` / `-Rust` | rustup + stable toolchain (на Linux — глобально в `/usr/local`) |
| Cloud | `--cloud` / `-Cloud` | kubectl, Helm |
| Всё | `--full` / `-Full` | все пункты выше |

Установка идемпотентна: уже имеющиеся инструменты пропускаются. После установки на Windows перезапустите оболочку (и хост, если ставились Build Tools или Docker). Раннер-пользователь на Linux автоматически добавляется в группу `docker`, если Docker установлен.

## Быстрый старт: меню

В каждой системе есть скрипт-меню: он спрашивает, к какой системе подключается раннер (GitHub Actions, GitLab Runner, Gitea/Forgejo), запрашивает нужные параметры (URL, токен, имя, метки и т. д.), при желании готовит окружение и запускает соответствующий скрипт. Меню также умеет только подготовить окружение и удалить раннер. Токен вводится скрыто и передаётся через `RUNNER_TOKEN`.

```bash
sudo ./linux/menu.sh          # Linux
```
```powershell
.\windows\Menu.ps1            # Windows, PowerShell от администратора
```

Ниже — прямой запуск отдельных скриптов без меню.

## Linux (нужен root)

```bash
sudo ./linux/prepare-env.sh --full
sudo RUNNER_TOKEN=XXXX ./linux/github-runner.sh install --url https://github.com/OWNER/REPO --labels build,linux
sudo RUNNER_TOKEN=glrt-XXXX ./linux/gitlab-runner.sh install --url https://gitlab.example.com --executor docker
sudo RUNNER_TOKEN=XXXX ./linux/gitea-runner.sh install --url https://gitea.example.com
```

## Windows (PowerShell от администратора)

```powershell
.\windows\Prepare-Env.ps1 -Full
$env:RUNNER_TOKEN = 'XXXX'
.\windows\GitHub-Runner.ps1 -Action Install -Url https://github.com/OWNER/REPO -Labels build,win
.\windows\GitLab-Runner.ps1 -Action Install -Url https://gitlab.example.com
.\windows\Gitea-Runner.ps1  -Action Install -Url https://gitea.example.com
```

Удаление: `remove` (Linux) / `-Action Remove` (Windows). Для GitHub нужен remove-токен.

## Примечания

- Скрипты не проверялись на реальных хостах в CI-окружении разработки (там нет Windows и доступа к вашим серверам): сначала попробуйте на тестовой машине.
- Для публичных репозиториев не используйте self-hosted раннеры без изоляции (ephemeral/Docker).
