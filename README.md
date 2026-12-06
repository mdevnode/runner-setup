# runner-setup

Скрипты установки self-hosted раннеров CI на Linux и Windows. Поддерживаются:

| Раннер | Linux (`linux/`) | Windows (`windows/`) | Как работает |
|---|---|---|---|
| GitHub Actions | `github-runner.sh` | `GitHub-Runner.ps1` | systemd-сервис / служба Windows |
| GitLab Runner | `gitlab-runner.sh` | `GitLab-Runner.ps1` | `gitlab-runner install` |
| Gitea / Forgejo (act_runner) | `gitea-runner.sh` | `Gitea-Runner.ps1` | systemd / задача планировщика |
| Меню | `menu.sh` | `Menu.ps1` | выбирает и запускает нужный скрипт |
| Подготовка среды | `prepare-env.sh [--docker]` | `Prepare-Env.ps1 [-Docker]` | git, jq, сборочные инструменты, Docker |

Каждый скрипт принимает действие `install` / `remove`, сам скачивает последнюю версию раннера под вашу архитектуру (x64/arm64) и регистрирует его. Токен регистрации можно передать аргументом или переменной `RUNNER_TOKEN` (так он не попадёт в историю команд).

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
sudo ./linux/prepare-env.sh --docker
sudo RUNNER_TOKEN=XXXX ./linux/github-runner.sh install --url https://github.com/OWNER/REPO --labels build,linux
sudo RUNNER_TOKEN=glrt-XXXX ./linux/gitlab-runner.sh install --url https://gitlab.example.com --executor docker
sudo RUNNER_TOKEN=XXXX ./linux/gitea-runner.sh install --url https://gitea.example.com
```

## Windows (PowerShell от администратора)

```powershell
.\windows\Prepare-Env.ps1 -Docker
$env:RUNNER_TOKEN = 'XXXX'
.\windows\GitHub-Runner.ps1 -Action Install -Url https://github.com/OWNER/REPO -Labels build,win
.\windows\GitLab-Runner.ps1 -Action Install -Url https://gitlab.example.com
.\windows\Gitea-Runner.ps1  -Action Install -Url https://gitea.example.com
```

Удаление: `remove` (Linux) / `-Action Remove` (Windows). Для GitHub нужен remove-токен.

## Примечания

- Скрипты не проверялись на реальных хостах в CI-окружении разработки (там нет Windows и доступа к вашим серверам): сначала попробуйте на тестовой машине.
- Для публичных репозиториев не используйте self-hosted раннеры без изоляции (ephemeral/Docker).
