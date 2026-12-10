# Индекс репозитория

Карта файлов, флагов и точек входа. Обновляется в каждом PR вместе с README.

## Файлы

| Файл | Назначение |
|---|---|
| `menu-linux.sh` | Меню-мастер Linux (TUI или «вопрос — ответ»): площадка → пользователь → инструменты → токен → запуск. Здесь же список стеков (`STACK_KEYS`, `STACK_LABEL`), группы (`GROUP_KEYS`), версии стеков (`VER_OPTS`, `VER_SEL`, `VER_DEF`) и сборка аргументов (`env_args`) |
| `menu-windows.cmd` | Запуск `windows/menu.ps1` от администратора |
| `linux/common.sh` | Общие функции Linux: вывод шагов `section` / `run` / `summary`, события для TUI (`_ev`), пользователь и каталог раннера, `sha256_check`, `sums_lookup`, `toolcache_env` |
| `linux/tui.sh` | Полноэкранный интерфейс на bash (списки, дерево чекбоксов, формы, экран хода установки) |
| `linux/prepare-env.sh` | Установка инструментов по флагам; несколько версий Python, Node.js, JDK, Go, .NET в кэш инструментов (`tc_put`, `install_uv`, `node_fetch`, `go_fetch`) |
| `linux/github-runner.sh`, `gitlab-runner.sh`, `gitea-runner.sh` | Установка и удаление раннера (native/systemd или Docker) |
| `linux/create-user.sh` | Создание пользователя для раннера с группами и sudo |
| `windows/Common.ps1` | Общие функции Windows: шаги `Section` / `Invoke-Cmd` / `Write-Summary`, `Send-Event`, winget (`Invoke-WingetInstall`, всегда `--source winget`), `Save-File`, `Assert-Sha256`, Docker, WSL, учётные записи |
| `windows/Tui.ps1` | Полноэкранный интерфейс на .NET Console API (`Show-TuiList`, формы, `Start-PgPhase`, `ConvertTo-PsArgs`) |
| `windows/menu.ps1` | Меню-мастер Windows: `$script:Stacks`, группы, версии (`$script:VerOpts` / `VerSel` / `VerDef`), дерево инструментов `Select-ToolsTui`, `Get-EnvArgs` |
| `windows/Prepare-Env.ps1` | Установка инструментов через winget; несколько версий (`Add-ToolCache`, `Set-MachinePathFirst`, `Get-VerifiedZip`) |
| `windows/GitHub-Runner.ps1`, `GitLab-Runner.ps1`, `Gitea-Runner.ps1` | Установка и удаление раннера (служба или Windows-контейнер) |
| `docker/*` | Dockerfile и entrypoint образов раннеров (Linux: GitHub; Windows: GitHub, GitLab, Gitea) |
| `docs/hosted-image-comparison.md` | Сравнение стека с образами GitHub-hosted |
| `.gitattributes` | LF для `*.sh` |

## Точки входа

- Меню: `sudo ./menu-linux.sh`, `menu-windows.cmd`. Режим «вопрос — ответ»: `RUNNER_PLAIN=1` или `RUNNER_NONINTERACTIVE=1`. Язык: `MENU_LANG=ru|en`.
- Шаг «Инструменты» в меню: Linux `step_tools` (TUI-дерево `tools_rows` / `_tools_row` / `_tools_key`, без TUI `choose_env` → `group_screen` → `ver_screen`); Windows `Step-Tools` (`Select-ToolsTui` или `Select-Tools` → `Show-GroupScreen` → `Show-VersionScreen`).
- Без меню: `linux/prepare-env.sh`, `linux/*-runner.sh install|remove`, `windows\Prepare-Env.ps1`, `windows\*-Runner.ps1 -Action Install|Remove`.

## Флаги prepare-env

- Стеки: `--ключ` / `-Ключ` по одному на стек (полный список — `prepare-env.sh --help`, справка в начале `Prepare-Env.ps1`, таблица в README). `--full` / `-Full` — все.
- Версии (Linux): `--python 3.9,3.12` (= `--pythons`), `--node 22,24`, `--java 8,17` (= `--jdks`), `--go 1.25,1.26`, `--dotnet 8.0,10.0` (= `--dotnetall`); версия по умолчанию — `--python-default`, `--node-default`, `--java-default`, `--go-default` (`--python-default system` оставляет системный Python). Без списка `--node`, `--go`, `--java`, `--dotnet` работают как раньше.
- Версии (Windows): `-PythonVersion`, `-NodeVersion`, `-JavaVersion`, `-GoVersion`, `-DotnetVersion` (строка через запятую) и `-PythonDefault`, `-NodeDefault`, `-JavaDefault`, `-GoDefault`.
- Кэш инструментов: `AGENT_TOOLSDIRECTORY` (Linux `/opt/hostedtoolcache`, Windows `C:\hostedtoolcache\windows`); раскладка `<Инструмент>/<версия>/<arch>` + `<arch>.complete`.
- Переменные окружения скриптов: `RUNNER_TOKEN`, `RUNNER_USER_PASSWORD`, `MENU_LANG`, `RS_EVENTS` (файл событий для TUI).

## Где лежат тексты ru/en

- Меню Linux: `_t 'рус' 'eng'` в `menu-linux.sh`; подписи стеков — `STACK_LABEL` (русские) и блок `if [[ $UI_LANG == en ]]` с английскими.
- Меню Windows: `T 'рус' 'eng'` в `windows/menu.ps1`; подписи стеков — `$script:Stacks` и хэш `$en` ниже.
- Ход установки: `_l 'рус' 'eng'` (`linux/common.sh`, `linux/prepare-env.sh`) и `L 'рус' 'eng'` (`windows/Common.ps1`, `windows/Prepare-Env.ps1`); язык берётся из `MENU_LANG`. Сообщения об ошибках самих скриптов установки раннера в основном на русском.

## Известные ограничения

- PowerShell-скрипты в облачном окружении разработки проверяются только чтением (PowerShell там нет); bash-скрипты — `bash -n` и частичным запуском.
- На хосте владельца winget-источник `msstore` не работает (ошибка сертификата): все вызовы winget идут с `--source winget`.
- Кэш инструментов: раннер, установленный до подготовки окружения, видит его после перезапуска службы. Gitea act_runner и GitLab Runner кэш `setup-*` не используют (у act_runner в host-режиме свой каталог кэша).
- Python 3.8 и 3.9, Node.js 18 и 20 вышли из поддержки; оставлены для старых проектов (в меню по умолчанию отмечен только Python 3.9).
- Windows: Node.js и Go из списка версий распаковываются в кэш; версия по умолчанию ставится первой в `PATH` машины (новые сессии и перезапущенные службы).
