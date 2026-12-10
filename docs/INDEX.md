# Карта репозитория runner-setup

Справочник для тех, кто правит скрипты: что где лежит, какие у скриптов флаги, где точки входа меню и где тексты на двух языках. Обновляется в каждом PR вместе с README.

## Файлы

| Файл | Назначение |
|---|---|
| `menu-linux.sh` | Мастер для Linux (root): площадка или ссылка на репозиторий → пользователь/каталог → инструменты → токен → сводка → запуск. TUI или режим «вопрос — ответ» |
| `menu-windows.cmd` | Запуск `windows/menu.ps1` от администратора |
| `linux/common.sh` | Общие функции Linux: вывод шагов `[n/N]`, `run`/`run_sh` с маскировкой секретов и логом, пакеты, WSL, пользователь и пароль, каталог раннера, маркер `.runner-setup`, `--repo` и автотокен (`apply_repo`, `ensure_token`), одноразовые службы (`eph_install`, `eph_remove`) |
| `linux/forge.sh` | Разбор ссылки/`owner/repo` (`repo_parse`), API GitHub/GitLab/Gitea и `gh`: проверка доступа, токен регистрации и remove-токен, снятие регистрации по имени. Копия ставится в `/usr/local/lib/runner-setup/` для одноразовых служб |
| `linux/tui.sh` | Полноэкранный интерфейс на bash: списки, формы, экран хода установки (`pg_*`) |
| `linux/github-runner.sh`, `gitlab-runner.sh`, `gitea-runner.sh` | Установка/удаление раннера, нативно (systemd) или в Docker |
| `linux/prepare-env.sh` | Подготовка окружения (наборы инструментов по флагам, `--full`) |
| `linux/create-user.sh` | Создание пользователя раннера с группами и sudo |
| `windows/Common.ps1` | Общие функции Windows: вывод шагов, `Invoke-Logged`/`Invoke-Cmd`, winget (`Invoke-WingetInstall`, всегда `--source winget`), Docker Desktop, WSL, учётная запись службы, маркер, `-Repo` и автотокен (`Resolve-RepoParams`, `Resolve-RegToken`), одноразовые задачи (`Install-EphemeralTask`, `Remove-EphemeralTask`) |
| `windows/Forge.ps1` | То же, что `linux/forge.sh`, на PowerShell 5.1 (`ConvertFrom-RepoRef`, `Test-ForgeAccess`, `Get-ForgeRegToken`, `Remove-ForgeRunner`). Копия кладётся в `%ProgramData%\runner-setup\ЗАДАЧА\` |
| `windows/Tui.ps1` | Полноэкранный интерфейс на консольном API .NET, этапы в дочерних процессах |
| `windows/menu.ps1` | Мастер для Windows (шаги те же, плюс «Раннер внутри WSL») |
| `windows/GitHub-Runner.ps1`, `GitLab-Runner.ps1`, `Gitea-Runner.ps1` | Установка/удаление раннера: служба / задача планировщика / Docker (Linux- или Windows-контейнер) |
| `windows/Prepare-Env.ps1` | Подготовка окружения Windows |
| `docker/github-runner/` | Образ GitHub-раннера (Linux): `Dockerfile`, `entrypoint.sh` (регистрация при первом запуске, `RUNNER_EPHEMERAL=1` — без сохранения регистрации) |
| `docker/*-runner-windows/` | Образы Windows-контейнеров для GitHub, GitLab, Gitea (`GITEA_RUNNER_EPHEMERAL=1` → `--ephemeral`) |
| `tests/forge-parse.test.sh` | Проверка разбора ссылок без сети: `bash tests/forge-parse.test.sh` |
| `docs/hosted-image-comparison.md` | Сравнение набора инструментов с образами GitHub-hosted |

## Флаги скриптов раннеров

Linux: `sudo ./linux/<площадка>-runner.sh install|remove [флаги]`. Windows: `.\windows\<Площадка>-Runner.ps1 -Action Install|Remove [параметры]`.

| Linux | Windows | Площадки | Смысл |
|---|---|---|---|
| `--repo ССЫЛКА\|owner/repo` | `-Repo` | все | URL регистрации, имя и папка из ссылки (явные `--url`/`--name`/`--folder`/`--dir` важнее) |
| `--url URL` | `-Url` | все | GitHub: репозиторий или организация; GitLab/Gitea: сервер |
| `--token T` (`RUNNER_TOKEN`) | `-Token` (`RUNNER_TOKEN`) | все | Токен регистрации (GitHub `remove` — remove-токен). Без него — через `RUNNER_API_TOKEN` или `gh` |
| `RUNNER_API_TOKEN` | `$env:RUNNER_API_TOKEN` | все | Токен API: GitHub PAT (Administration: write), GitLab `create_runner`, Gitea `write:repository` |
| `--mode native\|docker` | `-Mode Native\|Docker`, `-ContainerOs Linux\|Windows` | все | Способ установки |
| `--user U`, `--password-file F` (`RUNNER_USER_PASSWORD`) | `-ServiceUser`, `-ServicePasswordFile` (`RUNNER_SERVICE_PASSWORD`) | все | Учётная запись раннера |
| `--folder NAME` / `--dir PATH` | `-Folder` / `-Dir` | все | `~/git-runner/NAME/<площадка>` / свой путь; по умолчанию `~/runner` |
| `--name N` | `-Name` | все | Имя раннера |
| `--labels L` | `-Labels` | GitHub, Gitea | Метки |
| `--group G` | `-Group` | GitHub | Группа раннеров |
| `--ephemeral` | `-Ephemeral` | GitHub, Gitea | Одно задание на регистрацию + перерегистрация службой/задачей (GitLab: ошибка с подсказкой про executor docker) |
| `--executor`, `--image` | `-Executor`, `-Image` | GitLab | Executor и образ по умолчанию |
| `--docker-socket` | `-DockerSocket` | все | Проброс `docker.sock` в контейнер |

Коды выхода Linux-скриптов, на которые опирается меню: `3` — раннер с таким именем и площадкой уже есть, `4` — в WSL включён systemd, нужен `wsl --shutdown`.

## Точки входа меню

| Шаг | Linux (`menu-linux.sh`) | Windows (`windows/menu.ps1`) |
|---|---|---|
| Язык | `choose_language` | `Select-Language` |
| 1. Площадка / ссылка | `step_platform`, `step_repo` | `Step-Platform`, `Step-Repo` |
| 2. Способ, пользователь, каталог | `step_place`, `step_user` | `Step-Place`, `Step-User` |
| 3. Инструменты | `step_tools` (TUI-дерево), `choose_env` | `Step-Tools`, `Select-ToolsTui` |
| 4. Токен | `step_register` → `step_register_repo` (путь по ссылке), `step_remove_token` | `Step-Register` → `Step-RegisterRepo`, `Step-RemoveToken` |
| 5. Сводка | `step_summary`, `summary_rows`, `token_desc` | `Step-Summary`, `Get-SummaryRows`, `Get-TokenDesc` |
| Переходы | `run_wizard` | `Invoke-Wizard` |
| Выполнение | `run_tui` / `run_plain` | `Invoke-PlanTui` / `Invoke-Plan` |

Общий слой экранов: Linux — `ui_menu`, `ui_form`, `ui_confirm` (поверх `tui_menu`/`tui_form` или вопросов), поля `form_add` с `FORM_CHECK`/`FORM_SHOW`; Windows — `Invoke-Menu`, `Invoke-Form`, `Invoke-Confirm`, `Add-FormField` с `$script:FormCheck`/`$script:FormShow`. TUI включается при терминале не меньше 60×20; `RUNNER_PLAIN=1` — режим «вопрос — ответ», `MENU_LANG=ru|en` — пропустить выбор языка.

## Тексты RU/EN

- Меню: `_t "рус" "eng"` (Linux, `menu-linux.sh`), `T 'рус' 'eng'` (Windows, `menu.ps1`); TUI — `_tt` (`linux/tui.sh`) и `T` (`Tui.ps1`).
- Ход установки в скриптах: `_l` (`linux/common.sh`), `L` (`windows/Common.ps1`); `forge.sh` — `_fl`, `Forge.ps1` — `FL`. Язык берётся из `MENU_LANG`.
- Подписи инструментов: `STACK_LABEL` и `GROUP_NAMES` в `menu-linux.sh`, словари в `menu.ps1` (английские замены — рядом).
- Сообщения самих скриптов установки частично только на русском (исторически).

## Известные ограничения

- PowerShell-скрипты проверяются чтением: в облачной среде разработки нет PowerShell.
- act_runner принимает токен регистрации только аргументом `--token` (переменной окружения нет): в нативном режиме он виден в списке процессов на время регистрации.
- Одноразовый режим: на Linux нужен systemd; на Windows в нативном режиме токен API доступен учётной записи, от которой выполняются задания (используйте fine-grained PAT на один репозиторий). Ephemeral Gitea требует act_runner 0.2.12+.
- GitLab: токен создаётся через API до установки; если установка затем упадёт, раннер проекта останется в GitLab и его нужно удалить вручную.
- На Windows всегда `winget --source winget` (источник `msstore` на части хостов падает с ошибкой сертификата).
