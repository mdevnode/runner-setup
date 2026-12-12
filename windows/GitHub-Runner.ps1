<#
.SYNOPSIS  GitHub Actions self-hosted runner на Windows: нативно (служба) или в Docker-контейнере (Linux-контейнер).
.EXAMPLE
  .\GitHub-Runner.ps1 -Action Install (-Repo OWNER/REPO|ССЫЛКА | -Url https://github.com/OWNER/REPO) [-Token TOKEN] [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Folder NAME] [-RunAs Virtual|System|User] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Labels a,b] [-Ephemeral] [-DockerSocket] [-ContainerOs Linux|Windows]
  .\GitHub-Runner.ps1 -Action Remove [-Purge] [-Local] [-Token REMOVE_TOKEN | -Repo ...] [-Dir PATH | -Folder NAME]
.NOTES
  -Purge (Remove): удалить и каталог раннера. -Local (Remove): без remove-токена удалить только на этой машине. -NoSpaceCheck (Install): не останавливаться при нехватке места.
  Каталог: по умолчанию ~\runner; -Folder NAME => ~\git-runner\NAME\github; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  -Repo: ссылка или owner/repo; из неё — URL регистрации, имя раннера и папка ~\git-runner\<owner-repo>\github.
  Токен: -Token или RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: PAT с правом Administration: write) или gh (gh auth login).
  Пароль учётной записи: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки).
  От чьего имени (-RunAs): Virtual (по умолчанию) — служебная учётная запись без пароля и прав администратора (служба — NT SERVICE\<служба>,
  задача планировщика — NETWORK SERVICE с SID задачи NT TASK\<задача>); System — NT AUTHORITY\SYSTEM (полный доступ к хосту,
  с предупреждением); User — -ServiceUser с паролем (текущий пользователь не рекомендуется). Docker-режим: задача от SYSTEM.
  -Ephemeral: одно задание на регистрацию; задача планировщика регистрирует раннер заново перед каждым заданием (нужен
  личный токен (PAT) или вход gh), в Docker-режиме — каждый раз новый контейнер. Без личного токена (PAT) — одно задание и снятие с регистрации.
  Docker-режим запускает Linux-контейнер (Docker Desktop, режим Linux containers).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url,
    [string]$Repo = '',
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = '',
    [string]$Group = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',   # от чьего имени раннер: служебная учётка (по умолчанию) | SYSTEM | -ServiceUser
    [string]$ServicePasswordFile = '',
    [switch]$Ephemeral,
    [switch]$DockerSocket,
    [switch]$AcceptLicenses,   # принимать условия лицензий (Docker Desktop, базовые образы Windows-контейнеров) без вопроса
    [switch]$Purge,
    [switch]$Local,
    [switch]$NoSpaceCheck
)
. "$PSScriptRoot\Common.ps1"
$script:LicAuto = [bool]$AcceptLicenses
Assert-Admin
$ServicePassword = Get-ServicePassword $ServicePasswordFile
$RunAs = Resolve-RunAs $RunAs $ServiceUser
if ($RunAs -ne 'User') { $ServiceUser = '' }   # служебная и системная учётки: без пароля, каталог — в профиле текущего администратора
$ri = Resolve-RepoParams $Repo 'github' $PSBoundParameters ([ref]$Url) ([ref]$Name) ([ref]$Folder)
if ($ri -and -not $PSBoundParameters.ContainsKey('Folder') -and -not $Dir) { $PSBoundParameters['Folder'] = $Folder }
if ($PSBoundParameters.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # повторная проверка перед использованием (install и remove)   # заглавные -> строчные
if ($Action -eq 'Install') { Assert-RunnerNotExists 'github' $Dir $Folder $ServiceUser }
$id = Get-RunnerId $Dir $Folder
$Dir = Resolve-RunnerDir 'github' $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove') $ContainerOs
$container = "github-runner-$(Get-SafeName $Name)"
$task = "github-runner-eph-$id"

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'github' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw 'Нужен -Url или -Repo' }
        $tg = Get-RegTarget 'github' $ri $Url
        $api = ''
        if ($Ephemeral) {
            $api = Get-ForgeApiToken 'github' $tg.Server
            if (-not $api) { Write-Warn (L 'Для перерегистрации после каждого задания нужен личный токен (PAT; RUNNER_API_TOKEN) или вход gh. Без него раннер выполнит одно задание и снимется с регистрации.' 'Re-registration after each job needs a personal access token (PAT; RUNNER_API_TOKEN) or a gh login. Without it the runner takes one job and unregisters.') }
        }
        if (-not $api) { $Token = Resolve-RegToken $Token 'github' $tg $Name }
        $sec = @{ RUNNER_API_TOKEN = $api; T_PLAT = 'github'; T_SERVER = $tg.Server; T_PATH = $tg.Path; R_NAME = $Name }
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        Write-Step "Каталог раннера: $Dir (режим $Mode$(if ($api) { ', ephemeral' }))"
        $Labels = Get-RunnerLabels -Forge 'github' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode -User $Labels; Write-RunnerLabels $Labels   # обязательные метки + свои
        $ver = Get-LatestGitHubTag 'actions/runner'
        if ($Mode -eq 'Native') {
            if (-not (Test-Path -Path "$Dir\config.cmd")) {
                $zip = Join-Path -Path $env:TEMP -ChildPath "actions-runner-$ver.zip"
                Save-File "https://github.com/actions/runner/releases/download/v$ver/actions-runner-win-$(Get-RunnerArch)-$ver.zip" $zip
                Expand-Archive -Path $zip -DestinationPath $Dir -Force; Remove-Item -Path $zip
            }
            Grant-DirAccess $Dir $ServiceUser
            $base = @('--unattended','--replace','--url',$Url,'--name',$Name)
            $base += @('--labels',$Labels)
            if ($Group)     { $base += @('--runnergroup',$Group) }
            if ($api) {
                # Одноразовый: задача планировщика от учётной записи раннера (-RunAs) — регистрация перед каждым заданием
                Write-Step (L "Одноразовый раннер: задача $task регистрирует его перед каждым заданием" "Ephemeral runner: task $task registers it before each job")
                $body = @"
        Remove-Item -Path _work, .runner, .credentials, .credentials_rsaparams -Recurse -Force -ErrorAction SilentlyContinue
        `$env:ACTIONS_RUNNER_INPUT_TOKEN = Get-RegTokenNow
        try { & .\config.cmd $(ConvertTo-PsArray ($base + '--ephemeral')) } finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
        if (`$LASTEXITCODE) { throw "config.cmd: `$LASTEXITCODE" }
        & .\run.cmd
"@
                Install-EphemeralTask $task $RunAs $ServiceUser $ServicePassword $Dir $body $sec
                Set-Marker $Dir 'native' '' $task
            } else {
                $cfg = $base + @('--runasservice')
                if ($RunAs -eq 'User') { $cfg += @('--windowslogonaccount',$ServiceUser) }   # иначе config.cmd ставит службу от NETWORK SERVICE, затем — своя учётка
                if ($Ephemeral) { $cfg += '--ephemeral' }
                Write-Step 'Регистрирую раннер и устанавливаю службу'
                Push-Location -Path $Dir
                # Токен и пароль — через окружение (ACTIONS_RUNNER_INPUT_*), а не аргументами: так они не видны в списке процессов
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                if ($ServiceUser -and $ServicePassword) { $env:ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD = $ServicePassword }
                try { & .\config.cmd @cfg; if ($LASTEXITCODE) { throw "config.cmd завершился с кодом $LASTEXITCODE" } }
                finally { Pop-Location; Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN, Env:\ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD -ErrorAction SilentlyContinue }
                if ($RunAs -ne 'User') {
                    # имя службы config.cmd пишет в .service; служба переходит на NT SERVICE\<служба> или LocalSystem
                    $sf = Join-Path -Path $Dir -ChildPath '.service'
                    $svc = $(if (Test-Path -LiteralPath $sf) { (Get-Content -LiteralPath $sf -TotalCount 1).Trim() } else { @(Get-CimInstance -ClassName Win32_Service | Where-Object -FilterScript { $_.PathName -like "*$Dir\*" })[0].Name })
                    if (-not $svc) { throw (L 'Служба раннера не найдена' 'Runner service not found') }
                    $acct = $(if ($RunAs -eq 'System') { 'LocalSystem' } else { "NT SERVICE\$svc" })
                    Set-ServiceAccount -Service $svc -Account $acct -Full @($Dir)
                    if ($RunAs -eq 'Virtual') { [void](Invoke-NativeText { & icacls.exe $Dir /remove 'NT AUTHORITY\NETWORK SERVICE' /T /C }) }   # права, выданные config.cmd, больше не нужны
                }
                Set-Marker $Dir 'native'
                Get-Service -Name 'actions.runner.*' | Format-Table -Property Name, Status
            }
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            $arch = Get-RunnerArch
            $img = if ($win) { "gh-runner-win:$ver" } else { "gh-runner:$ver" }
            $src = if ($win) { 'github-runner-windows' } else { 'github-runner' }
            $mnt = if ($win) { 'C:\data' } else { '/data' }
            Write-Step "Собираю образ $img ($ContainerOs-контейнер)"
            New-Item -ItemType Directory -Force -Path "$Dir\build" | Out-Null
            Copy-Item -Path (Join-Path -Path $PSScriptRoot -ChildPath "..\docker\$src\*") -Destination "$Dir\build" -Force
            Invoke-Docker build -t $img --build-arg "RUNNER_VERSION=$ver" --build-arg "ARCH=$arch" "$Dir\build"
            $sock = @()
            if ($DockerSocket -and -not $win) { $sock = @('-v','/var/run/docker.sock:/var/run/docker.sock','--group-add','0') }
            elseif ($DockerSocket) { Write-Warn '-DockerSocket не применяется к Windows-контейнерам' }
            [void](Invoke-NativeText { & docker rm -f $container })
            if ($api) {
                # Каждое задание — новый контейнер (docker run --rm) с новой регистрацией; кэша между заданиями нет
                Write-Step (L "Одноразовый раннер: задача $task запускает новый контейнер на каждое задание" "Ephemeral runner: task $task starts a new container for each job")
                $envf = Join-Path -Path (Get-EphemeralDir $task) -ChildPath 'run.env'
                $static = @("RUNNER_URL=$Url", "RUNNER_NAME=$Name", "RUNNER_LABELS=$Labels", "RUNNER_GROUP=$Group", 'RUNNER_EPHEMERAL=1')
                $body = @"
        docker rm -f $(ConvertTo-PsLiteral $container) *> `$null
        `$t = Get-RegTokenNow
        [IO.File]::WriteAllLines($(ConvertTo-PsLiteral $envf), [string[]]($(ConvertTo-PsArray $static) + "RUNNER_TOKEN=`$t"))
        try { & docker run --rm --name $(ConvertTo-PsLiteral $container) --env-file $(ConvertTo-PsLiteral $envf) @($(ConvertTo-PsArray $sock)) $(ConvertTo-PsLiteral $img) }
        finally { Remove-Item -LiteralPath $(ConvertTo-PsLiteral $envf) -Force -ErrorAction SilentlyContinue }
"@
                Install-EphemeralTask $task 'System' '' '' $Dir $body $sec
                Set-Marker $Dir 'docker' $container $task
            } else {
                New-Item -ItemType Directory -Force -Path "$Dir\data" | Out-Null
                Write-EnvFile "$Dir\.env" @("RUNNER_URL=$Url","RUNNER_TOKEN=$Token","RUNNER_NAME=$Name","RUNNER_LABELS=$Labels","RUNNER_GROUP=$Group","RUNNER_EPHEMERAL=$([int][bool]$Ephemeral)")
                $run = @('run','-d','--name',$container,'--restart','unless-stopped','--env-file',"$Dir\.env",'-v',"$Dir\data:$mnt") + $sock
                Invoke-Docker @run $img
                Set-Marker $Dir 'docker' $container
                Write-Step "Готово: docker logs -f $container"
            }
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw "Каталог $Dir не найден" }
        $eu = Get-Marker $Dir 'EPHEMERAL'
        if ($eu) {
            # Одноразовый: остановить задачу и снять текущую (ожидающую задание) регистрацию через API
            $s = Remove-EphemeralTask $eu
            $c = Get-Marker $Dir 'CONTAINER'; if ($c -and (Test-DockerReady)) { [void](Invoke-NativeText { & docker rm -f $c }) }
            Stop-ProcessUnder $Dir
            $ok = $false
            if ($s -and $s.RUNNER_API_TOKEN) {
                $env:RUNNER_API_TOKEN = $s.RUNNER_API_TOKEN
                try { $ok = Remove-ForgeRunner 'github' $s.T_SERVER $s.T_PATH $s.R_NAME } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue }
            }
            if ($ok) { Write-Step (L 'Регистрация снята' 'Registration removed') }
            else { Write-Warn (L 'Регистрацию не удалось снять через API: удалите раннер в Settings -> Actions -> Runners (одноразовые офлайн-раннеры GitHub удаляет сам через сутки)' 'Could not remove the registration via the API: delete the runner in Settings -> Actions -> Runners (GitHub removes offline ephemeral runners itself after a day)') }
            Write-Step (L 'Раннер удалён' 'Runner removed')
            Remove-RunnerDir $Dir ([bool]$Purge)
            return
        }
        if (-not $Token) {   # remove-токен: задан или через API / gh
            $rf = Join-Path -Path $Dir -ChildPath '.runner'
            if (-not $Url -and (Test-Path -LiteralPath $rf)) {   # адрес и имя — из регистрации раннера
                try { $rj = Get-Content -LiteralPath $rf -Raw -Encoding UTF8 | ConvertFrom-Json; $Url = $rj.gitHubUrl; if (-not $PSBoundParameters.ContainsKey('Name') -and $rj.agentName) { $Name = $rj.agentName } } catch { }
            }
            $tg = Get-RegTarget 'github' $ri $Url
            if ($tg.Path -and (Get-ForgeAuthKind 'github' $tg.Server)) { $Token = Get-ForgeRegToken 'github' $tg.Server $tg.Path $Name 'remove-token' }
            if (-not $Token) {
                if (-not $Local) { throw (L 'Нужен -Token (remove-токен) или -Url/-Repo с личным токеном (PAT) / входом gh (или -Local: удалить только на этой машине)' 'Need -Token (remove token) or -Url/-Repo with a personal access token (PAT) / gh login (or -Local: remove on this machine only)') }
                Write-Warn (L 'Remove-токена нет: раннер удаляется только на этой машине, регистрацию удалите в Settings -> Actions -> Runners' 'No remove token: the runner is removed on this machine only; delete the registration in Settings -> Actions -> Runners')
            }
        }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            $c = Get-Marker $Dir 'CONTAINER'
            if (Test-DockerReady) {
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                if ($Token) { try { docker exec -e ACTIONS_RUNNER_INPUT_TOKEN -w /actions-runner $c ./config.sh remove } finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue } }
                docker rm -f $c | Out-Null
            } else { Write-Warn "Docker не установлен или не запущен: контейнер $c не остановлен, регистрацию удалите вручную в веб-интерфейсе" }
        } elseif ($Token) {
            Push-Location -Path $Dir
            $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
            try { & .\config.cmd remove } finally { Pop-Location; Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
            Remove-RunnerServicesUnder $Dir
        } else { Remove-RunnerServicesUnder $Dir }
        Write-Step (L 'Раннер удалён' 'Runner removed')
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
