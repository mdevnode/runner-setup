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
. Initialize-RunnerScript 'github' $PSBoundParameters   # права, учётка, -Repo, каталог: $Dir, $id, $container, $ri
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
            if (-not $api) { Write-Warn (T runner.re_registration_after_each) }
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
                Write-Step (T runner.ephemeral_runner_task_registers "$task")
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
                    if (-not $svc) { throw (T runner.runner_service_not_found) }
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
            Write-Step "Собираю образ $img ($ContainerOs-контейнер)"
            New-Item -ItemType Directory -Force -Path "$Dir\build" | Out-Null
            Copy-Item -Path (Join-Path -Path $PSScriptRoot -ChildPath "..\docker\$src\*") -Destination "$Dir\build" -Force
            Invoke-Docker build -t $img --build-arg "RUNNER_VERSION=$ver" --build-arg "ARCH=$arch" "$Dir\build"
            $sock = Get-DockerSockArgs ([bool]$DockerSocket) $win -GroupAdd
            $kv = @("RUNNER_URL=$Url", "RUNNER_NAME=$Name", "RUNNER_LABELS=$Labels", "RUNNER_GROUP=$Group")
            if ($api) { Install-EphemeralContainer $task $Dir $container $img ($kv + 'RUNNER_EPHEMERAL=1') 'RUNNER_TOKEN' $sock $sec }
            else { Start-RunnerContainer $Dir $container $img ($kv + @("RUNNER_TOKEN=$Token", "RUNNER_EPHEMERAL=$([int][bool]$Ephemeral)")) $sock $win }
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw "Каталог $Dir не найден" }
        $eph = Remove-EphemeralRunner $Dir
        if ($eph) {
            # Одноразовый: задача и контейнер остановлены; снять текущую (ожидающую задание) регистрацию через API
            $s = $eph.Secrets; $ok = $false
            if ($s -and $s.RUNNER_API_TOKEN) {
                $env:RUNNER_API_TOKEN = $s.RUNNER_API_TOKEN
                try { $ok = Remove-ForgeRunner 'github' $s.T_SERVER $s.T_PATH $s.R_NAME } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue }
            }
            if ($ok) { Write-Step (T runner.registration_removed) }
            else { Write-Warn (T runner.could_not_remove_registration) }
            Write-Step (T runner.runner_removed)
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
                if (-not $Local) { throw (T runner.need_token_remove_token_2) }
                Write-Warn (T runner.no_remove_token_runner)
            }
        }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            if ($Token) {
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                try { Remove-RunnerContainer $Dir @('-e', 'ACTIONS_RUNNER_INPUT_TOKEN', '-w', '/actions-runner') @('./config.sh', 'remove') }
                finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
            } else { Remove-RunnerContainer $Dir }
        } elseif ($Token) {
            Push-Location -Path $Dir
            $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
            try { & .\config.cmd remove } finally { Pop-Location; Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
            Remove-RunnerServicesUnder $Dir
        } else { Remove-RunnerServicesUnder $Dir }
        Write-Step (T runner.runner_removed)
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
