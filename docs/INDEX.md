# Индекс репозитория

Карта файлов, флагов и точек входа. Обновляется в каждом PR вместе с README.

## Файлы

| Файл | Назначение |
|---|---|
| `menu-linux.sh` | Меню-мастер Linux (TUI или «вопрос — ответ», главный цикл с возвратом в меню): площадка или ссылка на репозиторий → пользователь → инструменты → токен → запуск. Здесь же список стеков (`STACK_KEYS`, `STACK_LABEL`), группы (`GROUP_KEYS`), версии стеков (`VER_OPTS`, `VER_SEL`, `VER_DEF`) и сборка аргументов (`env_args`) |
| `menu-windows.cmd` | Запуск `windows/menu.ps1` от администратора |
| `linux/common.sh` | Общие функции Linux: вывод шагов `section` / `run` / `summary`, события для TUI (`_ev`); `run` запускает команду в своей группе процессов (`setsid`, stdin — `RUN_INPUT` или `/dev/null`), печатает «идёт N · последняя строка» (`RUN_BEAT`), снимает её по `RUN_TIMEOUT` / `RUN_STALL` и по Ctrl+C (`_run_kill`, `_run_int`), пишет вывод в общий лог и лог шага (`_step_log`), пользователь и каталог раннера, `sha256_check`, `sums_lookup`, `toolcache_env`, `--repo` и автотокен (`apply_repo`, `reg_target`, `ensure_token`), одноразовые службы (`eph_install`, `eph_remove`); состояние runner-setup: реестр раннеров (`registry_add`, `runners_scan`, `runner_platform`), журнал установки (`manifest_init`, `manifest_add`, `pkg_watch`, `snap_take`/`snap_record`), место на диске (`size_of`, `space_add`, `space_report` с запасом `RS_RESERVE_PCT`=5%, `runner_space_check`), `runner_purge`; `toolcache_env` берёт и переменные `--scope user` |
| `linux/licenses.sh` | Лицензии сторонних компаний: каталог `LIC_DB` (id, флаги шагов, производитель, условия ru/en, ссылка, примечание), `lic_needed` (по флагам или аргументам меню), блок перед установкой `lic_banner`, вопрос на шаге `lic_ask` (авто `LIC_AUTO`, окно меню через `RS_ASK`, терминал `[y/N]`, иначе «отклонена»), строка «принята/отклонена» и запись `LICENSE …` в лог, итог `lic_summary`. Подключается из `common.sh`; `section` пропускает шаг без согласия. Там же каталог `ACT_DB` — шаги, где нужен ваш ввод или действие кроме лицензий (`act_needed`, блок `act_banner`, строка `act_note` перед шагом из `section`, лог `INPUT NEEDED`), и текст `scope_machine_text` (что при области «один пользователь» всё равно ставится на машину) |
| `linux/uninstall.sh` | Удаление: `list`, `runner НОМЕР\|КАТАЛОГ`, `all` (раннеры, пакеты и пути из журналов, переменные, блоки в `~/.profile`, служебные файлы); `--dry-run`, `--yes`, `--keep-packages/-runners/-logs/-dir`, `--local`, `--scope` |
| `data/sizes.tsv` | Оценка размеров компонентов (МБ) для Linux и Windows: базовый размер, за версию, куда ставится (`sys`/`own`/`tc`/`runner`), команда «уже установлено». Общая для `prepare-env.sh`, `Prepare-Env.ps1`, скриптов раннеров и меню |
| `linux/forge.sh` | Разбор ссылки/`owner/repo` (`repo_parse`), API GitHub/GitLab/Gitea и `gh`: проверка доступа (`forge_check`), токен self-hosted раннера и remove-токен (`forge_reg_token`), снятие регистрации по имени. Копия ставится в `/usr/local/lib/runner-setup/` для одноразовых служб |
| `linux/tui.sh` | Полноэкранный интерфейс на bash (списки, дерево чекбоксов, формы, экран хода установки); `tui_busy "подпись" команда …` — значок ожидания с подписью в правом нижнем углу рамки (без TUI — строкой) на время проверки перед запуском, рисует фоновый подпроцесс в `/dev/tty` (`tui_busy_start` / `tui_busy_stop`, снимается и в `tui_stop`) |
| `linux/prepare-env.sh` | Установка инструментов по флагам; несколько версий Python, Node.js, JDK, Go, .NET в кэш инструментов (`tc_put`, `install_uv`, `node_fetch`, `go_fetch`); Android-пакеты через `sdkm_install` (лицензии после `lic_ask android`, тайм-аут) |
| `linux/github-runner.sh`, `gitlab-runner.sh`, `gitea-runner.sh` | Установка и удаление раннера (native/systemd или Docker) |
| `linux/create-user.sh` | Создание пользователя для раннера с группами и sudo |
| `windows/Common.ps1` | Общие функции Windows: шаги `Section` / `Invoke-Cmd` / `Write-Summary`, `Send-Event`; `Invoke-Logged` запускает каждую программу отдельным процессом (stdin — заданные строки и конец ввода, строка «идёт N», тайм-аут и снятие дерева `Stop-ProcessTree` по Ctrl+C), запасной путь для не-процессов — `Invoke-LoggedInline`; `Invoke-LoggedTimed` — с ответами на stdin и тайм-аутом; логи шага `Get-StepLog` / `Open-CmdLogs`; winget (`Invoke-WingetInstall`, всегда `--source winget`), `Save-File`, `Assert-Sha256`, Docker, WSL, учётные записи, `-Repo` и автотокен (`Resolve-RepoParams`, `Resolve-RegToken`), одноразовые задачи (`Install-EphemeralTask`, `Remove-EphemeralTask`); новые пакеты winget — в журнал; реестр раннеров (`Set-Marker`, `Get-InstalledRunners`, `Remove-RunnerDir`, `Remove-RunnerServicesUnder`), журнал (`Initialize-Manifest`, `Add-ManifestEntry`, `Start-Snapshot`/`Save-Snapshot`), область установки (`$script:ScopeTarget`, `Set-ScopedEnv`, `Add-ScopedPath`, `Get-ScopeEnvKey` с подгрузкой NTUSER.DAT), место (`Get-SizeOf`, `Add-SpaceNeed`, `Show-SpaceReport`, `Assert-RunnerSpace`) |
| `windows/Licenses.ps1` | То же для Windows: `$script:LicDb`, `Get-LicNeeded`, `Write-LicBanner`, `Test-License`, `Write-LicSummary`, `Assert-WinContainerLicense` (в `Common.ps1`). Подключается из `Common.ps1`; `Section` пропускает шаг без согласия, `Invoke-WingetInstall` передаёт ключи согласия winget только после него. Там же `$script:ActDb` (`Get-ActNeeded`, `Write-ActBanner`, `Write-ActNote` из `Section`, `Write-LogLine`), `Get-ScopeMachineText` |
| `windows/Uninstall.ps1` | Удаление: `-Action List\|Runner\|All`, `-Target`, `-DryRun`, `-Yes`, `-KeepPackages/-KeepRunners/-KeepLogs/-KeepDir`, `-Local`, `-Scope` |
| `windows/Forge.ps1` | То же, что `linux/forge.sh`, для PowerShell 5.1 (`ConvertFrom-RepoRef`, `Test-ForgeAccess`, `Get-ForgeRegToken`, `Remove-ForgeRunner`); `Invoke-NativeText { & программа … } [-NoStderr]` — вывод внешней программы строками без исключения от stderr (используют все скрипты Windows, т.к. Forge.ps1 подключается из Common.ps1); копия кладётся в `%ProgramData%\runner-setup\ЗАДАЧА\` |
| `windows/Tui.ps1` | Полноэкранный интерфейс на .NET Console API (`Show-TuiList`, формы, `Start-PgPhase` — этап отдельным процессом с пустым stdin и `-OutputFormat Text`, `Stop-PgChild`, `ConvertTo-PsArgs`; `Invoke-TuiBusy 'подпись' { … }` — значок ожидания в правом нижнем углу рамки (без TUI — в текущей строке), рисует отдельный runspace, снимается и в `Stop-Tui`; итоговый экран `Show-PgFinish -Foot`, нажатая клавиша — `$script:PgFinishKey`) |
| `windows/menu.ps1` | Меню-мастер Windows: `$script:Stacks`, группы, версии (`$script:VerOpts` / `VerSel` / `VerDef`), дерево инструментов `Select-ToolsTui`, `Get-EnvArgs`; главный цикл в конце файла: после операции или ошибки — снова главное меню (`Complete-Tui` / `Read-BackToMenu`, `$script:Quit`, `$script:BackToMenu`) |
| `windows/Prepare-Env.ps1` | Установка инструментов через winget; несколько версий (`Add-ToolCache`, `Set-MachinePathFirst`, `Get-VerifiedZip`); Android-пакеты через `Invoke-SdkManager` (лицензии после `Test-License 'android'`, тайм-аут) |
| `windows/GitHub-Runner.ps1`, `GitLab-Runner.ps1`, `Gitea-Runner.ps1` | Установка и удаление раннера (служба, задача планировщика или Docker) |
| `docker/*` | Dockerfile и entrypoint образов раннеров (Linux: GitHub; Windows: GitHub, GitLab, Gitea). `RUNNER_EPHEMERAL=1` / `GITEA_RUNNER_EPHEMERAL=1` — одно задание на регистрацию |
| `tests/forge-parse.test.sh` | Проверка разбора ссылок без сети: `bash tests/forge-parse.test.sh` |
| `tests/state.test.sh` | Без сети и root: таблица размеров, оценка места с запасом, журнал установки, реестр и поиск раннеров: `bash tests/state.test.sh` |
| `tests/ps-explicit.test.ps1` | Проверка явных вызовов в `.ps1` без запуска: синтаксис, нет псевдонимов (в вызовах и именах функций), у встроенных командлетов только именованные аргументы, stderr внешних программ — только через `Invoke-NativeText`, `Get-Variable` с вычисляемым именем — только с `-ErrorAction`: `pwsh -NoProfile -File tests/ps-explicit.test.ps1` |
| `docs/hosted-image-comparison.md` | Сравнение стека с образами GitHub-hosted |
| `.gitattributes` | LF для `*.sh` |

## Точки входа

- Меню: `sudo ./menu-linux.sh`, `menu-windows.cmd`. Режим «вопрос — ответ»: `RUNNER_PLAIN=1` или `RUNNER_NONINTERACTIVE=1`. Язык: `MENU_LANG=ru|en`.
- Шаг «Инструменты» в меню: Linux `step_tools` (TUI-дерево `tools_rows` / `_tools_row` / `_tools_key`, без TUI `choose_env` → `group_screen` → `ver_screen`); Windows `Step-Tools` (`Select-ToolsTui` или `Select-Tools` → `Show-GroupScreen` → `Show-VersionScreen`).
- Шаги меню по ссылке и токену: Linux `step_platform` → `step_repo`, `step_register` → `step_register_repo` (проверка `_chk_repo_reg`), сводка `summary_rows` / `token_desc`; Windows `Step-Platform` → `Step-Repo`, `Step-Register` → `Step-RegisterRepo`, `Get-SummaryRows` / `Get-TokenDesc`. Переходы — `run_wizard` / `Invoke-Wizard`, выполнение — `run_tui` / `run_plain`, `Invoke-PlanTui` / `Invoke-Plan`.
- Возврат в главное меню (Linux и Windows): программу закрывают только пункт «Выход» / Esc на первом экране, Ctrl+C (код 130) и запуск без консоли (`RUNNER_NONINTERACTIVE=1`, ввод перенаправлен: после первой операции выход с её кодом). Всё остальное — ошибка (`die`, `throw`), «Отмена» на сводке, итоговый экран (Enter / Esc), вопрос «раннер уже существует → Выход» — ведёт в главное меню. Linux: главный цикл внизу `menu-linux.sh` — каждый проход `menu_pass` (мастер + операция) идёт в подпроцессе, `exit 99` — явный «Выход», после прохода `back_to_menu` (Enter). Windows: главный цикл внизу `windows/menu.ps1` (`Complete-Tui`, `Read-BackToMenu`, `$script:Quit` только от «Выход»).
- Папка логов: пункт главного меню «Открыть папку логов» — Linux `step_logs` (`xdg-open` при графике, иначе путь и последние файлы), Windows `Open-LogFolder` (проводник, `%TEMP%\runner-setup`).
- Символы интерфейса только простые (`+ * o x > < v ^ ->`, рамки ─ │ ┌ ┐ └ ┘ ├ ┤): расширенные значки (✓ ● ▸ ★ ⠋ и т. п.) на части консолей показываются «?».
- Лицензии в меню: строки сводки и галочка «Автоматически принимать условия лицензий» (`l`) — Linux `lic_rows` / `MENU_LIC_AUTO` / `lic_menu_args`, Windows `Get-MenuLicenses` / `$script:LicAutoMenu`; окно вопроса во время этапа — `pg_ask` (вызывает `pg_run` в `linux/tui.sh`) и `Invoke-PgAsk` (вызывает `Start-PgPhase` в `windows/Tui.ps1`).
- Ввод и действия от человека в меню: строки сводки «Нужно от вас» — Linux `act_rows`, Windows блок в `Get-SummaryRows` (`Get-ActNeeded $script:EnvArgs`); при области «только пользователь» — строка `!` о системных пакетах и абзац `scope_machine_text` / `Get-ScopeMachineText` на экране `step_scope` / `Step-Scope`.
- Значок ожидания перед запуском (все долгие проверки меню): Linux `tui_busy` — `_chk_repo_reg` (доступ, gh, API), `gh_logged_in` в `step_register_repo` и `auto_remove_token`, `check_password`, `space_estimate`, `_scan_runners`, `_purge_plan`; Windows `Invoke-TuiBusy` — `Get-ForgeAuthKind` / `Test-ForgeAccess` в `Step-RegisterRepo`, `Test-GhLoggedIn`, `Test-WindowsLogon`, `Get-SpaceDesc`, `Get-InstalledRunners`, план `Uninstall.ps1 -DryRun`. Новую долгую проверку до запуска оборачивать так же.
- Без меню: `linux/prepare-env.sh`, `linux/*-runner.sh install|remove`, `linux/uninstall.sh`, `windows\Prepare-Env.ps1`, `windows\*-Runner.ps1 -Action Install|Remove`, `windows\Uninstall.ps1`.
- Удаление в меню: «Удалить раннер» → `step_pick_runner` / `Step-PickRunner` (список найденных, `m` — вручную как раньше), ACTION `uninst`; «Удалить всё» → `step_purge_all` / `Step-PurgeAll` (Linux — пункт 6, Windows — 7), ACTION `purge`. Область — `step_scope` / `Step-Scope` после дерева инструментов (`SCOPE_ARGS` / `$script:ScopeArgs` → `env_args` / `Get-EnvArgs`). Оценка места в сводке — `space_estimate` / `Get-SpaceDesc` (`prepare-env.sh --estimate --estimate-extra ПУТЬ:МБ`, `Prepare-Env.ps1 -Estimate -EstimateExtra 'ПУТЬ|МБ'`).

## Флаги prepare-env

- Стеки: `--ключ` / `-Ключ` по одному на стек (полный список — `prepare-env.sh --help`, справка в начале `Prepare-Env.ps1`, таблица в README). `--full` / `-Full` — все.
- Версии (Linux): `--python 3.9,3.12` (= `--pythons`), `--node 22,24`, `--java 8,17` (= `--jdks`), `--go 1.25,1.26`, `--dotnet 8.0,10.0` (= `--dotnetall`); версия по умолчанию — `--python-default`, `--node-default`, `--java-default`, `--go-default` (`--python-default system` оставляет системный Python). Без списка `--node`, `--go`, `--java`, `--dotnet` работают как раньше.
- Версии (Windows): `-PythonVersion`, `-NodeVersion`, `-JavaVersion`, `-GoVersion`, `-DotnetVersion` (строка через запятую) и `-PythonDefault`, `-NodeDefault`, `-JavaDefault`, `-GoDefault`.
- Лицензии: `--accept-licenses` / `-AcceptLicenses` — принимать условия сторонних компаний без вопроса (по умолчанию выключено: вопрос на шаге, без терминала — отклонение и пропуск). Список условий и флагов — раздел README «Лицензионные соглашения сторонних компаний».
- Кэш инструментов: `AGENT_TOOLSDIRECTORY` (Linux `/opt/hostedtoolcache`, Windows `C:\hostedtoolcache\windows`); раскладка `<Инструмент>/<версия>/<arch>` + `<arch>.complete`.
- Переменные окружения скриптов: `RUNNER_TOKEN`, `RUNNER_USER_PASSWORD`, `MENU_LANG`, `RS_EVENTS` (файл событий для TUI), `RS_LOG` / `RS_LOG_DIR` (общий лог и его папка), `RS_ASK` (каталог ответов на вопросы о лицензиях от меню), `LIC_AUTO=1` (Linux: то же, что `--accept-licenses`); Linux `run`: `RUN_INPUT`, `RUN_TIMEOUT`, `RUN_STALL`, `RUN_BEAT`.
- Область: `--scope all|user`, `--scope-user ИМЯ` (Windows `-Scope All|User`, `-ScopeUser`). Место: `--estimate`, `--no-space-check` (Windows `-Estimate`, `-NoSpaceCheck`). `RS_RESERVE_PCT` — запас места, % объёма диска (5), `RS_STATE` — каталог реестра и журналов (`/var/lib/runner-setup`).

## Логи

- Папка: Windows `%TEMP%\runner-setup\`, Linux `/var/log/runner-setup/`. `install-ДАТА.log` — все команды, `install-ДАТА/NN-флаг.log` — по шагам, `menu-ДАТА-N.out` — экранный вывод этапа меню. Описание для пользователя — раздел «Логи установки» в README.

## Флаги скриптов раннеров

Linux: `sudo ./linux/<площадка>-runner.sh install|remove [флаги]`; Windows: `.\windows\<Площадка>-Runner.ps1 -Action Install|Remove [параметры]`.

| Linux | Windows | Площадки | Смысл |
|---|---|---|---|
| `--repo ССЫЛКА\|owner/repo` | `-Repo` | все | URL регистрации, имя и папка из ссылки (явные `--url`/`--name`/`--folder`/`--dir` важнее) |
| `--url URL` | `-Url` | все | GitHub: репозиторий или организация; GitLab/Gitea: сервер |
| `--token T` (`RUNNER_TOKEN`) | `-Token` (`RUNNER_TOKEN`) | все | Токен self-hosted раннера (GitHub `remove` — remove-токен). Без него — через `RUNNER_API_TOKEN` или `gh` |
| `RUNNER_API_TOKEN` | `$env:RUNNER_API_TOKEN` | все | Личный токен (PAT): GitHub PAT (Administration: write), GitLab `create_runner`, Gitea `write:repository` |
| `--mode native\|docker` | `-Mode`, `-ContainerOs` | все | Способ установки |
| `--user`, `--password-file` | `-ServiceUser`, `-ServicePasswordFile` | все | Учётная запись раннера (пароль — `RUNNER_USER_PASSWORD` / `RUNNER_SERVICE_PASSWORD`) |
| `--folder NAME` / `--dir PATH` | `-Folder` / `-Dir` | все | `~/git-runner/NAME/<площадка>` / свой путь; по умолчанию `~/runner` |
| `--name`, `--labels`, `--group` | `-Name`, `-Labels`, `-Group` | метки — GitHub, Gitea; группа — GitHub | Имя, свои метки, группа. К меткам всегда добавляются обязательные (см. «Обязательные метки») |
| `--ephemeral` | `-Ephemeral` | GitHub, Gitea | Одно задание на регистрацию + перерегистрация службой/задачей (GitLab: ошибка с подсказкой про executor docker) |
| `--executor`, `--image` | `-Executor`, `-Image` | GitLab | Executor и образ по умолчанию |
| `--docker-socket` | `-DockerSocket` | все | Проброс `docker.sock` |
| `remove --purge` | `-Purge` | все | Удалить и каталог раннера (и запись в реестре) |
| `remove --local` | `-Local` | все | Без remove-токена: остановить и удалить только локально, регистрацию — вручную |
| `--no-space-check` | `-NoSpaceCheck` | все | Не останавливать установку при нехватке места |
| `LIC_AUTO=1` | `-AcceptLicenses` | все | Принимать условия лицензий без вопроса (Windows: Docker Desktop, базовые образы Windows-контейнеров; Linux: zypper) |

Коды выхода Linux-скриптов для меню: `3` — раннер с таким именем и площадкой уже есть, `4` — в WSL включён systemd, нужен `wsl --shutdown`. Код `5` — не хватает места (prepare-env и install раннеров на обеих ОС; меню тогда раннер не ставит).

Состояние: реестр раннеров и журналы установки — Linux `/var/lib/runner-setup/{runners.tsv,manifest-all.tsv,manifest-user-ИМЯ.tsv}`, Windows `%ProgramData%\runner-setup\state\`. В маркере `.runner-setup` есть `PLATFORM` и `USER`.

## Где лежат тексты ru/en

- Меню Linux: `_t 'рус' 'eng'` в `menu-linux.sh`; подписи стеков — `STACK_LABEL` (русские) и блок `if [[ $UI_LANG == en ]]` с английскими.
- Меню Windows: `T 'рус' 'eng'` в `windows/menu.ps1`; подписи стеков — `$script:Stacks` и хэш `$en` ниже.
- Ход установки: `_l 'рус' 'eng'` (`linux/common.sh`, `linux/prepare-env.sh`) и `L 'рус' 'eng'` (`windows/Common.ps1`, `windows/Prepare-Env.ps1`); язык берётся из `MENU_LANG`. Сообщения об ошибках самих скриптов установки раннера в основном на русском.
- Лицензии: поля `|ru|en|` и примечания в `LIC_DB` (`linux/licenses.sh`), `Ru`/`En`/`NoteRu`/`NoteEn` в `$script:LicDb` (`windows/Licenses.ps1`); окна меню — `pg_ask`, `Invoke-PgAsk`.
- Ввод и область: `ACT_DB` и `scope_machine_text` (`linux/licenses.sh`), `$script:ActDb` (`Ru`/`En`) и `Get-ScopeMachineText` (`windows/Licenses.ps1`).
- Ссылки и API: `_fl` (`linux/forge.sh`), `Get-ForgeText` (`windows/Forge.ps1`; не `FL`: это встроенный псевдоним Format-List, а псевдонимы в PowerShell сильнее функций).
- Термины токенов (одинаково в меню, скриптах и README): «токен self-hosted раннера» / “self-hosted runner token” — короткоживущий токен из Settings → Actions → Runners (переменная `RUNNER_TOKEN`, флаг `--token`/`-Token`); «личный токен (PAT)» / “personal access token (PAT)” — токен доступа к API площадки, по которому меню проверяет права и само получает токен раннера (`RUNNER_API_TOKEN`). У GitLab — «Runner-токен (glrt-…)» и «Личный токен (scope create_runner)». Не называйте их «registration-токен» и «токен API»: так их путали.

## Явные вызовы команд

- PowerShell: только полные имена командлетов, у встроенных командлетов все аргументы именованные (`Join-Path -Path … -ChildPath …`, `Write-Host -Object …`, `Where-Object -FilterScript { … }`), так же в генерируемых скриптах (here-string в `Install-EphemeralTask`, `Start-PgPhase`, тела задач раннеров). Позиционные аргументы оставлены только у функций проекта с фиксированной сигнатурой (`T`, `L`, `Cl`, `Install-Pkg`, `Section` …). Проверка — `tests/ps-explicit.test.ps1`.
- Внешние программы: длинные ключи, где они есть (`wsl.exe --distribution … --user root`, `--list --quiet`, `choco install … --yes`, `npm install --global`, `git clone --branch`, `az … --name`, `tar --extract --gzip --file … --directory`, `winget … --exact --source winget`). Оставлены ключи без длинной формы: `python -m`, `wslpath -a`, `curl -fsSL`, `tar -xz` в bash.
- Bash: псевдонимы в неинтерактивных скриптах не раскрываются; проверка — `bash -n` и `shellcheck -S warning` (оставшиеся предупреждения — намеренное разбиение слов в `menu-linux.sh` и ложное срабатывание в `clean_name`).

## Обязательные метки

- Код: Linux — `host_arch_label`, `required_labels`, `merge_labels`, `runner_labels`, `log_labels`, `act_config_clear_labels` в `linux/common.sh`; Windows — `Get-ArchLabel`, `Get-RequiredLabels`, `Merge-Labels`, `Get-RunnerLabels`, `Write-RunnerLabels`, `Clear-ActConfigLabels` в `windows/Common.ps1`. Вызываются из `*-runner.sh` / `*-Runner.ps1` при install; сводка меню — `summary_rows` (`menu-linux.sh`) и `windows/menu.ps1` (строка «Метки»/«Теги»).
- Состав: `self-hosted`, ОС, архитектура хоста, `docker` в контейнере; GitHub — без схемы, Gitea — схема `host`, GitLab — теги (`--tag-list` / `tag_list` в `forge_reg_token`, `RS_GITLAB_TAGS`). Для ephemeral метки вычисляются один раз при install и попадают в `RUNNER_LABELS` / `--labels` перерегистрации.
- Тест: `bash tests/labels.test.sh`.

- Токен в меню: поля подписаны «Автоматически: личный токен (PAT)» (или вход gh) и «Вручную: токен self-hosted раннера»; сводка — `token_desc` (`menu-linux.sh`) / `Get-TokenDesc` (`windows/menu.ps1`): «автоматически, через API/gh» либо «вручную: токен введён».

## Известные ограничения

- GitLab: токен `glrt-…`, выданный вручную, теги не принимает (они задаются в GitLab); теги ставятся автоматически только когда раннер создаётся через API (личный токен). Метки `windows` на Linux-хосте в Docker-режиме Windows-контейнеров берутся по ОС контейнера.

- Значок ожидания на Windows в TUI: Ctrl+C во время проверки обрабатывается сразу после неё (консоль читает Ctrl+C как клавишу); проверен в pwsh 7 на Linux, не на Windows.
- Журнал установки (для «удалить всё») ведётся с этой версии; раньше поставленные инструменты так не удаляются. Пакеты choco и файлы вне отслеживаемых каталогов (`/usr/local`, `/opt`, `/usr/share`, `/etc/profile.d`, apt-источники; Windows — `C:\` верхнего уровня, кэш инструментов, `runner-tools`) в журнал не попадают. Каталоги-корни (`bin`, `share`, `opt` …) удаляются только пустыми.
- Область «один пользователь»: системные пакеты, Docker, репозитории и службы всё равно ставятся для всей машины (предупреждение в меню, выводе, логе `SCOPE user` и README); winget и choco всегда для машины. На Windows у пользователя должен быть профиль (хотя бы один вход).
- Оценка места приблизительная (`data/sizes.tsv`), замерены Node.js, CPython (uv), gh; уже установленное не считается. Запас 5% объёма диска соблюдается всегда.
- `Uninstall.ps1`, область User и оценка места на Windows проверены разбором и частичным запуском функций в pwsh 7 на Linux, не на Windows.
- Лицензии: вопрос задаётся по каталогу проекта (производитель, название, ссылка), а не текстом самой программы; ответы «y» в `sdkmanager --licenses` скрипт даёт после согласия. Отказ от условий шага пропускает шаг целиком, кроме частичных случаев (`-Dotnet`, `-Sqltools`, `-Databases` на Windows: пропускается только лицензируемый пакет). Отказ от соглашений winget убирает ключи согласия: пакет со своим соглашением в манифесте не установится. Без терминала и без флага условия отклоняются.

- Программы установки не читают клавиатуру (stdin — заданные ответы или пусто): программа, которая ждёт ответа, получает конец ввода и завершается с ошибкой; ответы надо передавать явно (`Invoke-LoggedTimed … @('y',…)`, `RUN_INPUT=файл run …`). sdkmanager: тайм-аут 1 ч, без вывода 15 мин — код 124. Незаконченная строка без перевода (вопрос) попадает в лог только после завершения программы.
- Ввод от человека во время шагов не нужен: Linux — `DEBIAN_FRONTEND=noninteractive`, `NEEDRESTART_MODE=l`, apt с `--force-confold`, ghcup/Homebrew/rustup в неинтерактивном режиме; Windows — `Read-Confirm` без консоли (stdin перенаправлен) отвечает «нет» со строкой `[!]` (раньше пустой ответ давал «да»), `Install-WslDistro` ставит с `--no-launch` (имя и пароль Linux вводит человек при первом запуске), `Initialize-PsGallery` заранее ставит NuGet и доверие к PSGallery для `Install-Module` в PowerShell 5.1. То, что нужно после установки (перезагрузка, первый запуск WSL/Docker Desktop, повторный вход), перечислено в `ACT_DB` / `$script:ActDb`, таблица — раздел README «Где нужен ваш ввод».

- PowerShell-скрипты в облачном окружении разработки проверяются в pwsh 7 (ставится из packages.microsoft.com) тестом `tests/ps-explicit.test.ps1` (синтаксис, псевдонимы, позиционные аргументы встроенных командлетов; псевдоним сильнее функции: так `FL` вызывал Format-List) и выборочным запуском чистых функций; запуск под Windows там невозможен, командлеты только для Windows (`*-ScheduledTask*`, `*-LocalUser`, `Get-Service` …) проверены вручную; bash-скрипты — `bash -n`, `shellcheck` и частичным запуском.
- Windows PowerShell 5.1 при `$ErrorActionPreference = 'Stop'` превращает первую строку stderr внешней программы под `2>&1`, `2>$null`, `*>$null` в исключение NativeCommandError: такие вызовы идут через `Invoke-NativeText` (или `Invoke-Logged`). Скрипты с `[CmdletBinding()]` получают общие параметры (`Verbose`, `Debug` …) без переменных: перебор параметров исключает `[PSCmdlet]::CommonParameters`, `Get-Variable` с вычисляемым именем — с `-ErrorAction SilentlyContinue`.
- На хосте владельца winget-источник `msstore` не работает (ошибка сертификата): все вызовы winget идут с `--source winget`.
- Кэш инструментов: раннер, установленный до подготовки окружения, видит его после перезапуска службы. Gitea act_runner и GitLab Runner кэш `setup-*` не используют (у act_runner в host-режиме свой каталог кэша).
- Python 3.8 и 3.9, Node.js 18 и 20 вышли из поддержки; оставлены для старых проектов (в меню по умолчанию отмечен только Python 3.9).
- Windows: Node.js и Go из списка версий распаковываются в кэш; версия по умолчанию ставится первой в `PATH` машины (новые сессии и перезапущенные службы).
- act_runner (Gitea) принимает токен self-hosted раннера только аргументом `--token` (переменной окружения нет): в нативном режиме он виден в списке процессов на время регистрации.
- Одноразовый режим: на Linux нужен systemd; на Windows в нативном режиме личный токен (PAT) доступен учётной записи, от которой выполняются задания (используйте fine-grained PAT на один репозиторий); Gitea — act_runner 0.2.12+.
- GitLab по личному токену: раннер проекта создаётся через API до установки; если установка затем упадёт, его нужно удалить в GitLab вручную.
