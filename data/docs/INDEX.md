# Индекс репозитория

[← README](../../README.md)

Карта для того, кто меняет код: где что лежит, какие у скриптов флаги, откуда стартует меню, где тексты и что известно как ограничение. Поведение для пользователя описано в остальных файлах `data/docs/` (список — в конце карты файлов), здесь только ссылки на них.

Как вести индекс: одна строка на файл, без истории PR и без пересказа кода. Подробности и решения владельца — в тематических документах. Меняется файл, флаг, точка входа или ограничение — правится этот файл в том же PR.

## Содержание

1. [Карта файлов](#карта-файлов)
2. [Точки входа: меню и TUI](#точки-входа-меню-и-tui)
3. [Флаги и параметры](#флаги-и-параметры)
4. [Тексты ru/en](#тексты-ruen)
5. [Состояние на хосте: папки, имена, логи](#состояние-на-хосте-папки-имена-логи)
6. [Правила кода](#правила-кода)
7. [Известные ограничения](#известные-ограничения)
8. [Открытые вопросы](#открытые-вопросы)

## Карта файлов

### Корень

| Файл | Назначение |
|---|---|
| `README.md` | Витрина: что делает проект, требования, быстрый старт, поддерживаемые раннеры, инструменты и версии |
| `menu-linux.sh` | Меню-мастер Linux (TUI или «вопрос — ответ»), главный цикл, сборка аргументов для скриптов |
| `menu-windows.cmd` | Запрашивает права администратора и запускает `windows/menu.ps1` |
| `LICENSE` | Лицензия MIT (правообладатель mworld33) |
| `.gitattributes` | LF для `*.sh`, `*.tsv`, `Dockerfile`; CRLF для `*.cmd` |
| `.gitignore` | Не коммитить то, что скрипты создают при запуске из папки репозитория: логи `*.log`, экранный вывод `*.out`, выбор инструментов `tools-selection.conf` (если `RS_SELECTION_FILE` указывает сюда), временные папки `.tmp-*` папки пакетов Windows, `__pycache__` от `archive-size.py` |
| `.github/workflows/tests.yml` | Ручной прогон тестов (только `workflow_dispatch`): bash-тесты на `ubuntu-latest`, ps1-тесты через `pwsh` на `windows-latest` |

### linux/

| Файл | Назначение |
|---|---|
| `common.sh` | Общая библиотека: шаги и лог (`section`, `run`, `summary`), каркас скриптов раннеров (`runner_init`), имена, папки и номера раннеров, Docker и образы, одноразовые службы, реестр, журнал установки, место на диске. Подключает `lang.sh`, `catalog.sh`, `labels.sh`, `licenses.sh`, `store.sh` |
| `lang.sh` | Загрузка текстов: `_t КЛЮЧ [ЗНАЧЕНИЕ…]`, `lang_load`, `lang_list` |
| `catalog.sh` | Чтение `data/catalog/*.tsv`: версии, дерево меню, способы установки (`pkg_catalog КЛЮЧ [ITEM]`, `pkg_catalog_items`), загрузки, размеры, состояние инструментов (`tool_state`, `tool_state_warm`), версии стеков на хосте (`ver_missing`) |
| `labels.sh` | Метки и теги раннера по `data/labels.tsv` (`runner_labels`) |
| `licenses.sh` | Лицензии (`LIC_DB`, `lic_ask`) и шаги, где нужен ввод человека (`ACT_DB`), по `data/catalog/licenses.tsv` |
| `store.sh` | Локальная папка пакетов: `fetch_pkg`, сохранение и офлайн-установка (`--save-packages`, `--offline`) для apt, dnf, zypper, pacman, apk; `store_cached_mb` — уже сохранённое для оценки места |
| `forge.sh` | Разбор ссылок и API GitHub / GitLab / Gitea: доступ, организация, токен раннера, снятие регистрации. Копия ставится в `/usr/local/lib/runner-setup/` для одноразовых служб |
| `detect.sh` | Детектор стека репозитория для меню: `detect_run`, `detect_list`, `detect_apply` |
| `tui.sh` | Полноэкранный интерфейс на bash: меню, списки, дерево, формы, экран хода установки, значок ожидания `tui_busy` |
| `prepare-env.sh` | Установка инструментов по флагам, несколько версий в кэш инструментов, оценка места |
| `github-runner.sh`, `gitlab-runner.sh`, `gitea-runner.sh` | Установка и удаление раннера площадки (systemd или Docker); общее — в `common.sh` |
| `create-user.sh` | Создание учётной записи раннера: группы, sudo, пароль из файла |
| `uninstall.sh` | Удаление раннеров, всего поставленного по журналам установки, Docker-образов раннеров и кэша пакетов |
| `tools/refresh-sizes.sh` | Пересборка `data/catalog/sizes.tsv` без скачивания пакетов |
| `tools/archive-size.py` | Размер распакованного zip/xz по HTTP Range (для `refresh-sizes.sh`) |
| `tools/refresh-images.sh` | Заранее собирает 3 образа Linux-контейнеров (`gh-runner`, `gl-runner`, `gitea-runner`) |
| `tools/tests/*.test.sh` | Тесты bash, см. [Тесты](#тесты) |
| `tools/tests/detect.fixture.sh` | Локальные bare-репозитории и обёртка над `git` для тестов детектора (его же вызывает `detect.test.ps1` через bash) |

### windows/

| Файл | Назначение |
|---|---|
| `menu.ps1` | Меню-мастер Windows (то же, что `menu-linux.sh`), главный цикл в конце файла |
| `Common.ps1` | Общая библиотека (то же, что `linux/common.sh`): шаги и лог, `Invoke-Logged`, winget, WSL, учётки и задачи, каркас скриптов раннеров (`Initialize-RunnerScript`), имена и папки, образы, реестр, место, состояние инструментов (`Get-ToolState`), чтение каталога, `Path` процесса после установки (`Update-SessionPath`). Подключает остальные библиотеки |
| `Lang.ps1` | Загрузка текстов: `T КЛЮЧ [ЗНАЧЕНИЕ…]`, `Import-LangText`, `Get-LangList` |
| `Labels.ps1` | Метки и теги (`Get-RunnerLabels`) |
| `Licenses.ps1` | Лицензии (`$script:LicDb`, `Test-License`) и шаги с вводом человека (`$script:ActDb`) |
| `Store.ps1` | Локальная папка пакетов winget / choco / scoop и архивов; `Get-StoreCachedMB` — уже сохранённое для оценки места |
| `Forge.ps1` | То же, что `forge.sh`, плюс `Invoke-NativeText` (вывод внешней программы без исключения от stderr) |
| `Detect.ps1` | Детектор стека: `Invoke-RepoDetect`, `Get-DetectList`, `Invoke-DetectApply` |
| `Tui.ps1` | Полноэкранный интерфейс на .NET Console API: `Show-TuiMenu`, `Show-TuiList`, формы, `Start-PgPhase`, `Invoke-TuiBusy` |
| `Prepare-Env.ps1` | Установка инструментов (`Install-Catalog КЛЮЧ [ITEM]` по `methods.tsv`: winget, choco, запасные choco / scoop), несколько версий, оценка места |
| `GitHub-Runner.ps1`, `GitLab-Runner.ps1`, `Gitea-Runner.ps1` | Установка и удаление раннера (служба, задача планировщика или Docker) |
| `Uninstall.ps1` | Удаление раннеров, всего поставленного по журналам, Docker-образов раннеров и кэша пакетов |
| `tools/Refresh-Sizes.ps1` | То же, что `refresh-sizes.sh`, без источника `apt` |
| `tools/Refresh-Images.ps1` | Заранее собирает 3 образа Windows-контейнеров на `servercore:ltsc2022` |
| `tools/tests/*.test.ps1` | Тесты PowerShell, см. [Тесты](#тесты) |

### docker/

Ровно 6 образов: `docker/<linux|windows>/<github|gitea|gitlab>/`. Собираются локально функцией `build_image` (`linux/common.sh`) / `Build-RunnerImage` (`windows/Common.ps1`): папка образа и `data/lang/*.lang` копируются в `<каталог раннера>/build`.

| Файл | Назначение |
|---|---|
| `linux/github/Dockerfile`, `entrypoint.sh` | Официальный `ghcr.io/actions/actions-runner:latest` + git-lfs, сборка, Python, compose; UID/GID учётки раннера (`ARG UID/GID`, 0 не применяется) |
| `linux/gitea/Dockerfile` | `FROM gitea/act_runner:latest` без изменений (свой entrypoint образа) |
| `linux/gitlab/Dockerfile` | `FROM gitlab/gitlab-runner:latest` без изменений |
| `windows/github/Dockerfile`, `entrypoint.ps1` | servercore + MinGit + actions-runner версии `RUNNER_VERSION` |
| `windows/gitea/Dockerfile`, `entrypoint.ps1` | servercore + MinGit + act_runner версии `ACT_VERSION` |
| `windows/gitlab/Dockerfile`, `entrypoint.ps1` | servercore + MinGit + последний gitlab-runner |

Теги: Linux `gh-runner:latest`, `gl-runner:latest`, `gitea-runner:latest` (`GH_IMAGE`, `GL_IMAGE`, `GITEA_IMAGE` / `$script:LinuxImageTags`); Windows `gh-runner-win:<версия>`, `gl-runner-win`, `gitea-runner-win` (`Get-WinImageSpec`). Переменные entrypoint-ов: GitHub — `RUNNER_URL`, `RUNNER_TOKEN`, `RUNNER_NAME`, `RUNNER_LABELS`, `RUNNER_GROUP`, `RUNNER_EPHEMERAL=1`; Gitea — `GITEA_INSTANCE_URL`, `GITEA_RUNNER_REGISTRATION_TOKEN`, `GITEA_RUNNER_NAME`, `GITEA_RUNNER_LABELS`, `GITEA_RUNNER_EPHEMERAL=1`; GitLab (Windows) — `CI_SERVER_URL`, `CI_SERVER_TOKEN`, `RUNNER_NAME`, `RUNNER_TAGS`. Язык — `MENU_LANG` из env-файла, конфигурация — том `/data` (`C:\data`).

### data/

| Файл | Назначение |
|---|---|
| `lang/ru.lang`, `lang/en.lang` | Все тексты интерфейса и скриптов, см. [Тексты ru/en](#тексты-ruen) |
| `labels.tsv` | Правила меток и тегов: обязательные, архитектура, схема площадки, метки по умолчанию |
| `catalog/stacks.tsv` | Дерево инструментов меню по ОС: ключ (= флаг prepare-env), группа, подпись. Порядок строк — порядок в меню |
| `catalog/versions.tsv` | Стеки с несколькими версиями (Python, Node.js, JDK, Go, .NET): варианты, отмеченное, версия по умолчанию |
| `catalog/packages.tsv` | Куда ставится пакет (`sys` / `own` / `tc` / `runner`) и команда «уже установлено» |
| `catalog/state.tsv` | Состояние инструмента: пакет установщика, команда, разбор версии, проба службы |
| `catalog/methods.tsv` | Все установки через менеджеры пакетов по ОС в порядке приоритета (winget, choco, scoop; apt, dnf, zypper, pacman, `any`), флаги `agree`, `lic:ID`, `optional` |
| `tests/labels.cases.tsv` | Общие случаи для тестов меток (Linux и Windows) |
| `catalog/licenses.tsv` | Лицензии (`lic`) и шаги с вводом человека (`act`) по ОС |
| `catalog/downloads.tsv` | Закреплённые загрузки с SHA-256 (пока только `uv`) |
| `catalog/winget-codes.tsv` | Коды возврата winget: `ok`, `reboot`, `cert` |
| `catalog/sizes.tsv` | Индекс размеров в КБ: замеры и оценки (источник `-`). Пишет `refresh-sizes.sh`, руками не правится |
| `catalog/size-sources.tsv` | Откуда брать размер каждой строки `sizes.tsv` |
| `catalog/detect.tsv` | Правила детектора стека: маска файла, стек, регулярка версии, режим |
| `catalog/detect-none.tsv` | Пункты меню без характерных файлов в репозитории (детектор их не отмечает) |
| `docs/*.md` | Документация, список ниже |

Формат каждой таблицы описан строками `#` в начале файла.

### Тесты

Запуск: `bash linux/tools/tests/ИМЯ.test.sh`, `pwsh -NoProfile -File windows/tools/tests/ИМЯ.test.ps1`. Сеть и root не нужны, внешние программы подменяются заглушками. Все сразу на GitHub: Actions → tests → Run workflow (`.github/workflows/tests.yml`, автоматического запуска нет — решение владельца).

| Тест | .sh | .ps1 | Что проверяет |
|---|---|---|---|
| `catalog` | + | + | Форматы таблиц каталога, чтение из bash и PowerShell, способы установки (запасные строки, `any`, `lic:`, `optional`, нет сырых команд установки), индекс размеров |
| `detect` | + | + | Детектор: публичный и приватный репозиторий, кеш, лимиты, замена выбора, полнота правил (`detect.tsv` + `detect-none.tsv`) |
| `detect-error` | + | | Ошибка индексации оставляет форму токена с причиной |
| `forge-parse` | + | + | Разбор ссылок на репозитории, организации, группы GitLab |
| `labels` | + | + | Метки и теги по `data/tests/labels.cases.tsv` |
| `menu-numbering` | + | + | Нумерация пунктов меню, выбор цифрой, недоступные пункты |
| `pg-output` | + | + | Сырой экранный вывод `menu-ДАТА.out` и метки шагов в логе |
| `runner-cli` | + | + | Каркас скриптов раннеров: флаги, контейнеры, одноразовые службы, номера и имена |
| `runner-type` | + | + | Переключатель типа раннера и видимость строк токена |
| `store` | + | + | Локальная папка пакетов (ссылки `file://`) |
| `tool-state` | + | + | Состояние инструментов: установщик, затем команда |
| `lang` | + | | Одинаковые ключи и `{N}` во всех `.lang`, нет неиспользуемых и потерянных ключей, нет текста в коде |
| `ascii-ui` | + | | В коде интерфейса и значениях `.lang` только ASCII и кириллица (тире, точки-разделители, рамки и кавычки-ёлочки тоже запрещены) |
| `no-comments` | + | | Нет строк-комментариев в `.sh`, `.ps1`, `.py`, `.cmd` (кроме shebang и `# shellcheck`); комментарии в конце строки не ловит |
| `docker-images` | + | | 6 образов, теги и сборка в одном месте |
| `image-refresh` | + | | Свежесть базовых образов (заглушка `docker`) |
| `selection` | + | | Сохранение и загрузка выбора инструментов |
| `readme-tools` | + | | Таблица инструментов в README содержит каждый ключ `packages.tsv` (кроме `runner-*`) и ничего лишнего |
| `state` | + | | Размеры, оценка места, журнал установки, реестр раннеров |
| `ps-explicit` | | + | Явные вызовы: нет псевдонимов, именованные аргументы встроенных командлетов, stderr через `Invoke-NativeText` |
| `ps-defined` | | + | Каждая вызываемая функция проекта определена |
| `ps-scope` | | + | Переменные не совпадают с `[switch]`-параметрами скрипта |
| `runner-config` | | + | Каталог в профиле учётки, итог окружения, диагностика службы после `config.cmd` |
| `tui-list` | | + | Списки TUI Windows без консоли |
| `wsl` | | + | Разбор вывода `wsl --status` / `wsl -l -v`, аргументы запуска Linux-меню |

### Документы data/docs/

| Файл | О чём |
|---|---|
| `INDEX.md` | Этот индекс |
| `installer-flow.md` | Порядок шагов установщика, индексация репозитория (детектор), решения владельца |
| `tool-detection.md` | Какие файлы отмечают пункты меню (детектор) и как определяется «уже установлено» |
| `menu.md` | Меню, TUI, клавиши, WSL |
| `runners.md` | Раннер по ссылке, токены, типы раннеров, метки, пользователь и каталог; обновление act_runner вручную (где лежат версия и SHA256) |
| `stack.md` | Инструменты prepare-env, флаги, несколько версий, работа без интернета |
| `platforms.md` | Запуск без меню на Linux и Windows |
| `maintenance.md` | Область установки, место на диске, удаление, логи |
| `licenses-and-input.md` | Лицензии сторонних компаний и шаги, где нужен ввод |
| `hosted-image-comparison.md` | Сравнение стека с образами GitHub-hosted |

## Точки входа: меню и TUI

Запуск: `sudo ./menu-linux.sh`, `menu-windows.cmd`. Без меню: `linux/prepare-env.sh`, `linux/<площадка>-runner.sh install|remove`, `linux/uninstall.sh`, `windows\Prepare-Env.ps1`, `windows\<Площадка>-Runner.ps1 -Action Install|Remove`, `windows\Uninstall.ps1`.

Функции меню в Linux и Windows называются по-разному, но устроены одинаково:

| Что | Linux (`menu-linux.sh`) | Windows (`windows/menu.ps1`) |
|---|---|---|
| Главный цикл | внизу файла: `menu_pass` в подпроцессе, сигнал через файл `MENU_SIG`, `back_to_menu` | внизу файла: `Complete-Tui`, `Read-BackToMenu`, `$script:Quit` |
| Главное меню | `step_platform` | `Step-Platform` |
| Мастер и выполнение | `run_wizard`, затем `run_tui` / `run_plain` | `Invoke-Wizard`, затем `Invoke-PlanTui` / `Invoke-Plan` |
| Ссылка и экран «Что получилось из ссылки» | `step_repo`, `repo_confirm` | `Step-Repo`, `Show-RepoConfirm` |
| Пользователь | `step_user` | `Step-User` |
| Инструменты | `step_tools` (TUI-дерево `tools_rows`) | `Step-Tools` (`Select-ToolsTui`) |
| Определение стека по репозиторию (клавиша `i`) | `step_detect` | `Step-Detect` |
| Для кого ставить | `step_scope` | `Step-Scope` |
| Токен, метки, регистрация после окружения | `reg_after_env` | `Complete-RegAfterEnv` |
| Удаление раннеров / окружения | `step_pick_runner`, `step_purge_all` | `Step-PickRunner`, `Step-PurgeAll` |
| Папка логов | `step_logs` | `Open-LogFolder` |
| Сохранённый выбор инструментов | `sel_load`, `sel_save` | `Import-ToolsSelection`, `Export-ToolsSelection` |
| Проверка места до создания пользователя и удаления раннера (выход 5) | `space_short` (`menu-linux.sh`) | `Test-SpaceShort` (`windows/menu.ps1`) |
| Пункт меню с номером и причиной недоступности | `menu_number`, `menu_off` (`linux/tui.sh`) | `Get-MenuNumbers`, `Get-MenuOff` (`windows/Tui.ps1`) |

**Главное меню** (одинаково на обеих ОС): `r` начать подготовку раннера, `1` подготовка окружения, `2` удаление раннеров, `3` удаление окружения, `4` папка логов, `0` выход. Сразу после выбора номер переводится во внутренний код: Linux `SYS` (1→4, 2→5, 3→6, 4→7), Windows `$c` (1→4, 2→5, 3→7, 4→8; код `6` — скрытый пункт «Раннер внутри WSL»).

**Порядок мастера** (подробно — `installer-flow.md`): ссылка → способ установки → «Что получилось из ссылки» → пользователь → инструменты → для кого ставить → сводка → окружение → форма токена и меток → раннер. Каталог раннера выбирается сам; экран «Каталог раннера» есть только при правке из сводки.

**Номера пунктов.** Все пункты, в том числе буквенные и недоступные, нумеруются подряд `1`, `2`…; `0` — только у последнего (выход, отмена, назад). Метка на экране есть у `1`–`9` и `0`, пункты 10+ выбираются стрелками. Недоступный пункт — четвёртое поле `off:ПРИЧИНА` (ключи `menu.off_*`): виден серым, цифрой не выбирается. Ключи в коде (`r|…`, `l|…`) возвращаются в `MENU_KEY` / `$script:MenuKey`.

**Выход из программы** только по пункту «Выход», Esc на первом экране, Ctrl+C (код 130) и при запуске без консоли. Ошибка, отмена и итоговый экран возвращают в главное меню.

**TUI.** Включается, если консоль интерактивна и не задано `RUNNER_PLAIN=1` / `RUNNER_NONINTERACTIVE=1` (`tui_available`, `Test-TuiAvailable`), иначе режим «вопрос — ответ». Окно меньше 70x40 (`TUI_MIN_W`/`TUI_MIN_H`, `MinW`/`MinH`) — вместо экрана просьба увеличить окно. Этапы установки идут отдельными процессами с пустым stdin: Linux `pg_run`, Windows `Start-PgPhase`; вопрос о лицензии во время этапа — `pg_ask` / `Invoke-PgAsk` через каталог `RS_ASK`. Долгая проверка перед запуском оборачивается в `tui_busy` / `Invoke-TuiBusy` (значок через 0,5 с).

**Символы интерфейса** только ASCII (`+ * o x > < v ^ ->`), рамки `- | +`, разделитель ` / `, тире `-`, кавычки `"`. Значки и обрезка строк в одном месте: `SYM_*`, `str_fit` (`linux/common.sh`), `$script:Sym`, `Get-Fit` (`windows/Common.ps1`).

## Флаги и параметры

Полная справка печатается самими скриптами: `--help` / `-Help` (тексты — ключи `help.*`). Здесь — сводка и то, чего в справке нет.

### Меню

| Переменная | Смысл |
|---|---|
| `MENU_LANG=ru\|en` | Язык (без неё меню спрашивает). Передаётся скриптам и образам |
| `RUNNER_PLAIN=1` | Режим «вопрос — ответ» вместо TUI |
| `RUNNER_NONINTERACTIVE=1` | Без консоли: после первой операции выход с её кодом, вопросы отвечаются «нет» |
| `RS_SELECTION_FILE` | Другой файл сохранённого выбора инструментов |

### prepare-env

Linux `sudo ./linux/prepare-env.sh [флаги]`, Windows `.\windows\Prepare-Env.ps1 [параметры]`.

| Linux | Windows | Смысл |
|---|---|---|
| `--КЛЮЧ` | `-Ключ` | Стек из `data/catalog/stacks.tsv` (ключ = флаг). Без флагов — базовый набор |
| `--full` | `-Full` | Все стеки ОС |
| `--python 3.9,3.12`, `--node`, `--java`, `--go`, `--dotnet` со списком | `-PythonVersion`, `-NodeVersion`, `-JavaVersion`, `-GoVersion`, `-DotnetVersion` | Несколько версий в кэш инструментов (стеки `versions.tsv`) |
| `--python-default`, `--node-default`, `--java-default`, `--go-default` | `-PythonDefault`, `-NodeDefault`, `-JavaDefault`, `-GoDefault` | Версия по умолчанию (`--python-default system` — оставить системный Python) |
| `--accept-licenses` (или `LIC_AUTO=1`) | `-AcceptLicenses` | Принимать условия сторонних компаний без вопроса |
| `--scope all\|user`, `--scope-user ИМЯ` | `-Scope All\|User`, `-ScopeUser` | Для всех или для одного пользователя |
| `--estimate`, `--estimate-extra ПУТЬ:МБ` | `-Estimate`, `-EstimateExtra 'ПУТЬ\|МБ'` | Только оценить место (код 5 — не хватает) |
| `--no-space-check` | `-NoSpaceCheck` | Не останавливаться при нехватке места |
| `--save-packages`, `--offline`, `--store ПАПКА` | `-SavePackages`, `-Offline`, `-Store` | [BETA] Локальная папка пакетов и установка без сети |

Только Linux: `ansible`, `clojure`, `fortran`, `gccs`, `homebrew`, `lua`, `mongodb`, `ocaml` (на Windows MongoDB входит в `-Databases`). Только Windows: `BuildTools`, `Chocolatey`, `Cosmosdb`, `Iedriver`, `Mingw`, `Perl`, `Servicefabric`, `Sqltools`, `Vs`, `Winappdriver`, `Windowssdk`, `Wix3`, `Wsl`.

### Скрипты раннеров

Linux `sudo ./linux/<площадка>-runner.sh install|remove [флаги]`, Windows `.\windows\<Площадка>-Runner.ps1 -Action Install|Remove [параметры]`. Общие флаги разбирает `runner_init` (`linux/common.sh`) / `Initialize-RunnerScript` (`windows/Common.ps1`), флаги площадки — `runner_opt` в скрипте площадки.

| Linux | Windows | Площадки | Смысл |
|---|---|---|---|
| `--repo ССЫЛКА\|owner/repo` | `-Repo` | все | Цель из ссылки: URL, имя, папка |
| `--url URL` | `-Url` | все | GitHub: репозиторий или организация; GitLab, Gitea: сервер |
| `RUNNER_TOKEN` (переменная окружения) | `RUNNER_TOKEN` | все | Токен self-hosted раннера (для `remove` GitHub — remove-токен). Аргументом не передаётся: `--token` завершается с ошибкой `runner.token_arg_removed`, параметра `-Token` нет. Без него — `RUNNER_API_TOKEN` или вход `gh` |
| `RUNNER_API_TOKEN` | `$env:RUNNER_API_TOKEN` | все | Личный токен (PAT): меню и скрипты получают токен раннера сами |
| `--mode native\|docker` | `-Mode Native\|Docker`, `-ContainerOs Linux\|Windows` | все | Способ установки |
| `--user`, `--password-file` (или `RUNNER_USER_PASSWORD`) | `-RunAs Virtual\|System\|User`, `-ServiceUser`, `-ServicePasswordFile` | все | Учётная запись раннера |
| `--number N` (1–999) | `-Number` | все | Свой общий номер раннера (занятый — ошибка) |
| `--dir PATH` / `--folder NAME` | `-Dir` / `-Folder` | все | Свой каталог / старая раскладка `~/git-runner/NAME/<площадка>` |
| `--name` | `-Name` | все | Имя раннера на площадке |
| `--labels` | `-Labels` | GitHub, Gitea | Свои метки (обязательные добавляются всегда) |
| `--group` | `-Group` | GitHub | Группа раннеров организации |
| `--ephemeral` | `-Ephemeral` | GitHub, Gitea | Одноразовый авто: перерегистрация перед каждым заданием. По умолчанию режим постоянный; для недоверенных задач рекомендуется `--ephemeral` |
| `--app-id ID --app-key-file ФАЙЛ` | `-AppId -AppKeyFile` | GitHub | GitHub App вместо PAT (или `RUNNER_APP_ID`, `RUNNER_APP_KEY_FILE` / `RUNNER_APP_KEY`): `gh_app_mint` (`forge.sh`) / `Set-GhAppToken` (`Forge.ps1`) |
| `--once` | `-Once` | GitHub, Gitea | Одноразовый: одно задание, без перерегистрации |
| `--executor`, `--image` | `-Executor`, `-Image` | GitLab | Executor и образ по умолчанию |
| `--docker-socket` | `-DockerSocket` | все | Проброс `docker.sock` |
| `--docker-group` | — | GitHub, Gitea, GitLab (Linux) | Добавить пользователя в группу `docker` (= root); выключено по умолчанию, включается только флагом, выводит предупреждение |
| `--no-space-check` | `-NoSpaceCheck` | все | Не останавливаться при нехватке места |
| — | `-AcceptLicenses` | все | Условия Docker Desktop и базовых Windows-образов |
| `remove --purge` | `-Purge` | все | Удалить и каталог раннера |
| `remove --local` | `-Local` | все | Без remove-токена: удалить только на этой машине |

### Удаление

| Linux `uninstall.sh` | Windows `Uninstall.ps1` | Смысл |
|---|---|---|
| `list` | `-Action List` | Раннеры и журналы установки |
| `items` | `-Action Items` | Найденные пункты: `КЛЮЧ<TAB>ПОДПИСЬ<TAB>ПОДРОБНО` (`runner:КАТАЛОГ`, `tool:ШАГ`, `tool:-`, `tool:runner` (Linux), `own`, `logs`, `images`, `cache`) |
| `runner НОМЕР\|КАТАЛОГ` | `-Action Runner -Target` | Один раннер |
| `all [--only КЛЮЧ …]` | `-Action All [-Only КЛЮЧ,КЛЮЧ]` | Всё или выбранные пункты |
| `--scope`, `--scope-user` | `-Scope`, `-ScopeUser` | Только инструменты области |
| `--keep-packages`, `--keep-runners`, `--keep-logs`, `--keep-dir`, `--keep-images`, `--keep-cache` | `-KeepPackages`, `-KeepRunners`, `-KeepLogs`, `-KeepDir`, `-KeepImages`, `-KeepCache` | Что оставить |
| `--store КАТАЛОГ` | `-Store КАТАЛОГ` | Ещё одна папка кэша `--save-packages` для удаления (по умолчанию `~/.cache/runner-setup/packages` / `%LOCALAPPDATA%\runner-setup\packages` всех пользователей). Образ с чужими контейнерами и папку с файлами не из `index.tsv` удаляет только после вопроса |
| `--local`, `--dry-run`, `--yes` | `-Local`, `-DryRun`, `-Yes` | Без remove-токена, только план, без вопросов |

### Служебные скрипты

| Команда | Смысл |
|---|---|
| `bash linux/tools/refresh-sizes.sh [--only КЛЮЧ] [--dry-run]` | Пересобрать `sizes.tsv` (нужны curl, jq; python3 — для размеров архивов). Последняя строка `updated=N kept=K total=M missing=X`; код 2 — нет curl/jq или источников, 3 — нет прав записи |
| `powershell -File windows\tools\Refresh-Sizes.ps1 [-Only КЛЮЧ]` | То же на Windows |
| `sudo bash linux/tools/refresh-images.sh [--only github,gitlab,gitea]` | Собрать Linux-образы; код 1 — хоть один не готов |
| `powershell -File windows\tools\Refresh-Images.ps1 [-Only …]` | Собрать Windows-образы (нужен Docker Desktop в режиме Windows-контейнеров) |
| `sudo ./linux/create-user.sh --user ИМЯ [--groups a,b] [--sudo РЕЖИМ] [--password-file ФАЙЛ]` | Создать учётку раннера (вызывает меню) |

### Коды выхода

| Код | Где | Смысл |
|---|---|---|
| 3 | Linux, скрипты раннеров | Раннер с таким именем уже есть |
| 4 | Linux в WSL | Включён systemd, нужен `wsl --shutdown` |
| 5 | prepare-env и install раннеров, обе ОС | Не хватает места (запас 5% диска) |
| 124 | `run` / `Invoke-Logged` | Тайм-аут команды или долгое молчание |
| 130 | меню | Ctrl+C |

### Переменные окружения скриптов

`RUNNER_TOKEN`, `RUNNER_API_TOKEN`, `RUNNER_USER_PASSWORD` — секреты, только через окружение. `RS_LOG`, `RS_LOG_DIR` — лог и его папка; `RS_EVENTS` — файл событий для TUI; `RS_ASK` — каталог ответов на вопросы о лицензиях; `RS_STATE` — каталог реестра и журналов; `RS_RESERVE_PCT` — запас места (5); `RS_CATALOG`, `RS_LANG_DIR`, `RS_LABELS_FILE` — другие каталоги данных (тесты); `RS_PULL_TIMEOUT` (15 с), `RS_PULL_FIRST_TIMEOUT` (900 с) — проверка и первая загрузка образа; `RS_DETECT_CACHE`, `DETECT_TIMEOUT` (60), `DETECT_MAX_FILES` (50), `DETECT_MAX_BYTES` (1 МБ) — детектор; `RUN_INPUT`, `RUN_TIMEOUT`, `RUN_STALL`, `RUN_BEAT` — `run` в Linux. Кэш инструментов — `AGENT_TOOLSDIRECTORY` (Linux `/opt/hostedtoolcache`, Windows `C:\hostedtoolcache\windows`).

## Тексты ru/en

- Все тексты — в `data/lang/ru.lang` и `data/lang/en.lang`: `КЛЮЧ=значение`, `{1}` `{2}` — подстановки, `\n` `\t` `\\` — экранирование. В коде только ключи: bash `_t КЛЮЧ`, PowerShell `T КЛЮЧ`. Нет ключа в выбранном языке — русский текст, нет и там — сам ключ.
- Префиксы: `menu.` меню, `tui.` интерфейс, `common.` общие функции, `env.` подготовка окружения, `runner.` скрипты раннеров, `forge.` API площадок, `detect.` детектор, `uninst.` удаление, `labels.` метки, `user.` `create-user.sh`, `help.` справка `--help`, `sizes.` `refresh-sizes.sh`, `images.` сборка образов, `image.` entrypoint-ы образов, `stack.` подписи пунктов меню, `lic.` и `act.` лицензии и ввод, `lang.` выбор языка.
- Ключи, которые собираются в коде (в `.lang` их ищут по шаблону):

| Шаблон | Откуда берётся часть | Где собирается |
|---|---|---|
| `lic.linux.<ID>.terms`, `lic.linux.<ID>.note` | ID строк `lic linux` в `licenses.tsv` | `linux/licenses.sh` |
| `lic.win.<ID>.terms`, `lic.win.<ID>.note` | ID строк `lic windows` | `windows/Licenses.ps1` |
| `act.linux.<ID>`, `act.win.<ID>` | ID строк `act` | `linux/licenses.sh`, `windows/Licenses.ps1` |
| `menu.group_<группа>` | группы `stacks.tsv` (`languages`, `build`, …) | оба меню |
| `@<ключ>` в 4-м столбце `stacks.tsv` | обычно `stack.*` и `stack.win.*` | `cat_load_stacks`, `windows/menu.ps1` |

- Новый текст: ключ в оба файла, значения из кода — через `{N}`. Новый язык: копия `en.lang` в `data/lang/КОД.lang` с переведёнными значениями и `lang.name`, меню покажет его само. Проверка — тест `lang`.
- Пометка `[BETA]` — ключ `common.beta`, ставится в коде перед `menu.sz_cache`, `menu.sz_cache_on`, `env.store_saved`.
- В коде намеренно остаются: буквы-синонимы клавиш (`[yYдД]`), двуязычная строка `menu-windows.cmd` (до загрузки `.lang`), шапка `sizes.tsv` в `refresh-sizes.sh`.
- Термины: «токен self-hosted раннера» / “self-hosted runner token” (`RUNNER_TOKEN`) и «личный токен (PAT)» / “personal access token (PAT)” (`RUNNER_API_TOKEN`). Не писать «registration-токен» и «токен API». Имена токенов в одном месте: `tok_pat`, `tok_runner` (`linux/common.sh`), `Get-TokenName` (`windows/Common.ps1`).

## Состояние на хосте: папки, имена, логи

| Что | Linux | Windows |
|---|---|---|
| Логи (два файла на запуск) | `/var/log/runner-setup/install-ДАТА.log`, `menu-ДАТА.out` | `%TEMP%\runner-setup\` |
| Реестр корней раннеров (`root<TAB>пользователь<TAB>папка`: `~/git-runner` или своя папка `--dir`) и журналы установки | `/var/lib/runner-setup/` (`runners.tsv`, `manifest-*.tsv`) | `%ProgramData%\runner-setup\state\` |
| Секреты одноразовых раннеров | `/etc/runner-setup` | `%ProgramData%\runner-setup\<задача>` |
| Кеш детектора | `/var/cache/runner-setup/detect/` | `%ProgramData%\runner-setup\cache\detect\` |
| Папка пакетов (по умолчанию) | `~/.cache/runner-setup/packages` | `%LOCALAPPDATA%\runner-setup\packages` |
| Выбор инструментов | `~/.config/runner-setup/tools-selection.conf` | `%APPDATA%\runner-setup\tools-selection.conf` |

- **Каталог раннера:** `~/git-runner/repos.<владелец>/N`, `orgs.<организация>/N`, без ссылки `runners/N`; Docker-файлы в подпапке `docker` (Linux-контейнер) или `docker-win`. N — один общий номер раннера на машине. Маркер `.runner-setup` в каталоге: `PLATFORM`, `USER`, `RUNNER`, `NUMBER`, `KIND`, `SERVER`, `ARG1`, `ARG2`, `SLOT`. Карта `~/git-runner/runners.tsv` пересобирается из маркеров.
- **Имя контейнера и служб:** `<площадка>.repo.<владелец>.<репозиторий>-N`, `<площадка>.org.<организация>.<группа>-N`, `<площадка>.runner.<имя>-N`; строчные, без `:`, база не длиннее 60 символов. Имя на площадке по ссылке — `<имя машины>-<ID машины>-N`, ID — 8 знаков `/etc/machine-id` или `MachineGuid`. Постоянный нативный GitHub тоже: свой юнит systemd вместо `svc.sh` (Linux), служба `config.cmd --runasservice` переименовывается (Windows), имя в `.service`. Старые `actions.runner.*` находятся и удаляются по `.service` и по пути.
- **Журнал установки** `manifest-*.tsv`: строка `тип<TAB>поле<TAB>поле<TAB>шаг`, читать через `mf_split`. По нему работает удаление по пунктам.
- Подробно о папках, местах и удалении — `runners.md` и `maintenance.md`.

## Правила кода

- Комментариев в запускаемых скриптах нет (тест `no-comments`): пояснения — здесь и в `data/docs/*.md`. Остаются shebang и `# shellcheck disable`. Строки `#` разрешены в данных (`*.tsv`, `*.lang`) и в Dockerfile (решение владельца 21.12).
- Явные вызовы: в PowerShell полные имена командлетов и именованные аргументы встроенных командлетов (тест `ps-explicit`); у внешних программ длинные ключи, где они есть. `wsl.exe` вызывается только через `&` с массивом аргументов (`Get-WslMenuArgs`).
- Секреты не передаются аргументами и маскируются в выводе (`mask_cmd`). Исключения нет: act_runner `register` получает токен через переменную `GITEA_RUNNER_REGISTRATION_TOKEN`, не аргументом.
- Данные — в `data/`, а не в коде: пакеты, версии, лицензии, метки, тексты.
- Установка через менеджер пакетов (winget, choco, scoop, apt, dnf, zypper, pacman) — только строкой `methods.tsv` и вызовом `Install-Catalog` / `pkg_catalog`; прямые `Install-Pkg 'id'`, `choco install`, `pkg_install` в `Prepare-Env.ps1` и `prepare-env.sh` ловит тест `catalog`. В коде остаются условия вокруг установки (нет JDK, принятая лицензия как `lic:`, отключение служб, предупреждения) и установки другого рода:
  - версии стеков (`Jdks`, `Dotnetall`, `Pythons` на Windows; `node`, `go`, `jdks`, `pythons`, `dotnetall` на Linux): id и путь строятся из выбранной версии, установка идёт в кэш инструментов;
  - загрузки с сайта производителя с проверкой хеша и выбором архитектуры (kubectl, Helm, Terraform, Packer, gh, AWS CLI, Gradle, Chrome `.deb`/`.rpm`, Firefox, драйверы браузеров, Android SDK, Swift, Julia, Zig, MongoDB apt-репозиторий и т. п.);
  - установочные скрипты производителей (Docker `get.docker.com`, rustup, dotnet-install, Homebrew, ghcup, nvm, Azure CLI);
  - пакеты языковых менеджеров: npm (`npmtools`, `playwright`, `n`), pip/venv (`pipx` запасной путь, `ansible`, `checkov`, Azure CLI), gem (`fastlane`), composer (`phpunit`), PSGallery (`Pwsh`, `Pwshmodules`, `Sqltools`), `dotnet tool` (WiX), `uv` (PyPy, Poetry): для них в каталоге ещё нет способа установки;
  - Windows-компоненты без пакета: WSL (`dism`), Service Fabric (msi по ссылке), git-клоны (vcpkg, Flutter).
- Общее для трёх площадок — в `common.sh` / `Common.ps1`; в скрипте площадки только своё (скачивание, регистрация, служба, флаги площадки).
- Новая долгая проверка до запуска — в `tui_busy` / `Invoke-TuiBusy`. Новый пункт меню с лицензией — строка в `licenses.tsv`, с вводом человека — строка `act` там же.
- Проверка bash: `bash -n`, `shellcheck -S warning`; PowerShell: тесты `ps-*` в pwsh 7.

## Известные ограничения

**Не проверено на реальных хостах** (проверено разбором, заглушками или в pwsh 7 на Linux): служба постоянного GitHub под общим именем (юнит systemd, пересоздание службы Windows), офлайн zypper / pacman / apk, GitHub App на живом GitHub, Windows TUI на живой консоли (выбор цифрой, значок ожидания, Ctrl+C), `Uninstall.ps1`, область User и оценка места на Windows, `config.cmd` с диагностикой службы, `Refresh-Images.ps1`, сборка образов на реальном Docker, `winget download` и офлайн-установка из папки, choco `--source`, кэш scoop, dnf/yum офлайн, раннеры организаций на живых организациях, act_runner `--once` в службе и задаче, папки и ID машины (в том числе в WSL без systemd), открытие папки логов на рабочем столе.

**Платформы и установщики**
- На хосте владельца не работает источник winget `msstore` (ошибка сертификата): все вызовы winget идут с `--source winget`.
- Windows PowerShell 5.1 с `$ErrorActionPreference = 'Stop'` превращает stderr внешней программы в исключение: такие вызовы — через `Invoke-NativeText` или `Invoke-Logged`.
- WSL: `Start-Process` с аргументами одной строкой оставляет кавычки в имени дистрибутива (`WSL_E_DISTRO_NOT_FOUND`). Наличие WSL определяется по `wsl --status` и `wsl -l -v` (UTF-16), а не по `wsl.exe`.
- Программы установки не читают клавиатуру: stdin пустой или заданные ответы (`RUN_INPUT`, `Invoke-LoggedTimed`). Ждущая ответа программа получает конец ввода и падает.
- Пакет winget, который не поставился, даёт шагу «с предупреждениями»; раннер всё равно ставится. Останавливают только исключение в скрипте и нехватка места.
- Журнал установки ведётся не с первой версии: раньше поставленное так не удаляется. Пакеты choco и файлы вне отслеживаемых каталогов в журнал не попадают.
- Удаление «всё» убирает только свои теги образов (`gh-runner`, `gl-runner`, `gitea-runner`, `*-runner-win`), базовые образы остаются. Образ, нужный чужому контейнеру, и папку кэша пакетов с чужими файлами удаляет только после вопроса в терминале; с `--yes` / `-Yes` (так запускает меню) они остаются. Папку `--store`, заданную при установке, удаление само не знает: её передают `--store` / `-Store`.
- Состояние Android (`android`, `ndk`, `androidextra`) проверяется по пути области «все пользователи» (`/opt/android-sdk`, `C:\Android\sdk`); при установке «для одного пользователя» пункт показан как не установленный.
- Область «один пользователь»: системные пакеты, Docker, службы, winget и choco всё равно ставятся на машину. У служебных учёток Windows, SYSTEM, root и Docker-режима на Windows — только «для всех».
- Лицензии спрашиваются по каталогу проекта, а не текстом программы. Отказ пропускает шаг целиком (кроме `-Dotnet`, `-Sqltools`, `-Databases` на Windows). Без терминала и без флага условия отклоняются.
- Кэш инструментов раннер видит после перезапуска службы; act_runner и GitLab Runner кэш `setup-*` не используют.
- Python 3.8–3.9 и Node.js 18–20 вышли из поддержки, оставлены для старых проектов.
- Варианты .NET: в Linux `8.0`, в Windows `8` (два столбца в `versions.tsv`, решение владельца оставить).
- Windows: пакеты winget шагов Base, BuildTools, Dotnet, Kotlin, Ant, Sbt, Buildcache, Erlang — в `methods.tsv`; кодом остаются только действия вокруг них (`git lfs install`, `Ensure-Jdk`, DeveloperPack по лицензии, choco-only ccache и elixir, модуль SqlServer для Sqltools).

**Раннеры**
- act_runner (Gitea) читает токен регистрации из переменной `GITEA_RUNNER_REGISTRATION_TOKEN` (Linux и Windows, нативно и в контейнере), а не аргументом: в списке процессов он не виден. Флаг `--token` скрипты отклоняют.
- Одноразовые раннеры: на Linux нужен systemd; на Windows PAT доступен учётке заданий (нужен fine-grained PAT на один репозиторий); Gitea — act_runner 0.2.12+. GitLab одноразового режима не имеет.
- Тип «одноразовый» (`--once`): нативный GitHub-раннер остаётся службой (общее имя), которая завершается после задания.
- Раннер организации «Пересоздаваемый» требует PAT или вход `gh` (перерегистрация перед каждым заданием); вход `gh` администратора не виден служебной учётке Windows. «Постоянный» и «Одноразовый» регистрируются токеном раннера со страницы организации.
- Windows-задачи (Gitea, одноразовые) работают от NETWORK SERVICE с SID задачи: планировщик не поддерживает `NT SERVICE\…`. Docker-режим Windows — от SYSTEM.
- GitLab: токен `glrt-…`, выданный вручную, теги не принимает; раннер, созданный через API до установки, при сбое установки удаляется в GitLab вручную. Группа GitLab с подгруппами без `/groups/` в ссылке неотличима от проекта (галочка «Организация» при проверке).
- GitHub `config.cmd` на Windows: тайм-аут 10 мин, без вывода 5 мин; диагностика службы есть только у GitHub.
- Образ GitHub для Linux-контейнера берёт версию раннера из официального образа. Базы Linux-образов с тегом `latest`: «обновлён» может значить новую версию раннера. Анонимный `docker pull` ограничен по числу запросов: при упоре — предупреждение и локальная копия. Windows-скрипты свежесть баз не проверяют.

**Меню и детектор**
- Детектор: версия — первое число в тексте (`>=3.9` даёт 3.9); матрицы workflow только в одну строку; не больше 50 файлов по 1 МБ; `detect.test.ps1` на Windows требует bash из Git for Windows. Подробно — `tool-detection.md`.
- Оценка места приблизительная: у части пакетов размер — оценка `~`; размеры winget-пакетов в индекс не попадают (список версий `winget-pkgs` недоступен из облака). Размеры apt одинаковы для всех менеджеров Linux.
- Подсказки клавиш внизу TUI: на Windows две строки (`Get-Fit2`), на Linux одна; на узком окне длинные подсказки обрезаются.
- «Раннер внутри WSL» скрыт в меню Windows. Вернуть: строку пункта и `$c = 'N'` → `Invoke-WslSetup` в `windows/menu.ps1` и ключ `menu.runner_inside_wsl_linux` в оба `.lang`.

## Открытые вопросы

Нужны проверка на реальных машинах или решение владельца.

- Почему служба `actions.runner.*` не запустилась в прогоне 17.12 (учётка `runner`, профиль `C:\Users\runner.000`): нужен повторный прогон с новой диагностикой. Старую папку `C:\Users\runner` удалить вручную, если не нужна.
- 35 запасных id choco в `methods.tsv` составлены по памяти и не сверены с репозиторием Chocolatey (недоступен из облака).
- Размеры winget-пакетов и остальных ключей: нужен запуск `refresh-sizes.sh` с доступом к `winget-pkgs` или на Windows.
- Недельное обновление каталога и фоновая подгрузка версий отложены до своего self-hosted раннера (решение владельца).
- Состояние инструментов: нет строк у наборов из нескольких команд, `runner-github` и части пунктов (список — `tool-detection.md`). Версионные стеки проверяются по каждой версии (`ver_missing` / `Get-MissingVersions`).
- Индекс лежит в `data/docs/INDEX.md` (решение владельца): правило проекта про `docs/INDEX.md` читать как этот путь.
