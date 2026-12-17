# Linux и Windows: запуск без меню

[← README](../../README.md) · [Индекс](INDEX.md)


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

Проверка разбора ссылок без сети: `bash linux/tools/tests/forge-parse.test.sh`. Таблица размеров, оценка места, журнал установки и поиск раннеров: `bash linux/tools/tests/state.test.sh`. Тексты интерфейса (ключи во всех `data/lang/*.lang` и в коде): `bash linux/tools/tests/lang.test.sh`. Проверка явных вызовов в PowerShell-скриптах: `pwsh -NoProfile -File windows/tools/tests/ps-explicit.test.ps1`. Общий каркас скриптов раннеров (флаги, Docker, одноразовый режим): `bash linux/tools/tests/runner-cli.test.sh`, `pwsh -NoProfile -File windows/tools/tests/runner-cli.test.ps1`. Карта файлов, флагов и точек входа — [data/docs/INDEX.md](INDEX.md).

