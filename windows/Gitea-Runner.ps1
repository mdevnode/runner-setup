<#
.SYNOPSIS  Gitea / Forgejo Actions runner (act_runner) на Windows: нативно (задача планировщика) или в Docker-контейнере.
.EXAMPLE
  .\Gitea-Runner.ps1 -Action Install (-Repo ССЫЛКА|owner/repo | -Url https://gitea.example.com) [-Token TOKEN] [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Folder NAME] [-RunAs Virtual|System|User] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Labels "a,b"] [-Ephemeral] [-DockerSocket]
  .\Gitea-Runner.ps1 -Action Remove [-Purge] [-Local] [-Dir PATH | -Folder NAME]
.NOTES
  -Purge (Remove): удалить и каталог раннера. -Local (Remove): без remove-токена удалить только на этой машине. -NoSpaceCheck (Install): не останавливаться при нехватке места.
  Каталог: по умолчанию ~\runner; -Folder NAME => ~\git-runner\NAME\gitea; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  -Repo: ссылка или owner/repo; из неё — сервер, имя и папка ~\git-runner\<owner-repo>\gitea (регистрация — на репозиторий).
  Токен: -Token или RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: write:repository, администратор репозитория).
  act_runner принимает токен ТОЛЬКО аргументом --token (переменной окружения у register нет): он виден в списке процессов
  на время регистрации; на экране и в логах маскируется. Пароль: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile.
  От чьего имени (-RunAs): Virtual (по умолчанию) — служебная учётная запись без пароля и прав администратора (служба — NT SERVICE\<служба>,
  задача планировщика — NETWORK SERVICE с SID задачи NT TASK\<задача>); System — NT AUTHORITY\SYSTEM (полный доступ к хосту,
  с предупреждением); User — -ServiceUser с паролем (текущий пользователь не рекомендуется). Docker-режим: задача от SYSTEM.
  -Ephemeral: одно задание на регистрацию (act_runner 0.2.12+); задача регистрирует раннер заново перед каждым заданием,
  в Docker-режиме — каждый раз новый контейнер. Кэша между заданиями нет.
  -DockerSocket: в Docker-режиме пробросить /var/run/docker.sock в контейнер (права root на хосте; по умолчанию выключено).
  Метки: обязательные (self-hosted, ОС, архитектура, docker в контейнере) + -Labels; без -Labels — метки по умолчанию из data\labels.tsv
  (Windows: windows:host, Linux-контейнер: образы ubuntu-*).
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
$ri = Resolve-RepoParams $Repo 'gitea' $PSBoundParameters ([ref]$Url) ([ref]$Name) ([ref]$Folder)
if ($ri -and -not $PSBoundParameters.ContainsKey('Folder') -and -not $Dir) { $PSBoundParameters['Folder'] = $Folder }
if ($PSBoundParameters.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # повторная проверка перед использованием (install и remove)   # заглавные -> строчные
if ($Action -eq 'Install') { Assert-RunnerNotExists 'gitea' $Dir $Folder $ServiceUser }
$id = Get-RunnerId $Dir $Folder
$Dir = Resolve-RunnerDir 'gitea' $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove') $ContainerOs
$exe = 'C:\act_runner\act_runner.exe'
$task = "act_runner-$id"
$container = "gitea-runner-$(Get-SafeName $Name)"
$etask = "act_runner-eph-$id"

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'gitea' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw 'Нужен -Url или -Repo' }
        $tg = Get-RegTarget 'gitea' $ri $Url
        $Token = Resolve-RegToken $Token 'gitea' $tg $Name   # токен self-hosted раннера Gitea многоразовый: одноразовая задача хранит его
        $sec = @{ RUNNER_TOKEN = $Token; T_PLAT = 'gitea'; T_SERVER = $tg.Server; T_PATH = $tg.Path; R_NAME = $Name }
        $Labels = Get-RunnerLabels -Forge 'gitea' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode -User $Labels; Write-RunnerLabels $Labels   # обязательные метки + свои
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        Write-Step "Каталог раннера: $Dir (режим $Mode)"
        if ($Mode -eq 'Native') {
            if (-not (Test-Path -Path $exe)) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Path $exe) | Out-Null
                $ver  = (Invoke-RestMethod -Uri 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v')
                $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Save-File "https://dl.gitea.com/act_runner/$ver/act_runner-$ver-windows-$arch.exe" $exe
            }
            Grant-DirAccess $Dir $ServiceUser
            Push-Location -Path $Dir
            try { & $exe generate-config | Out-File -Encoding utf8 -FilePath config.yaml; Clear-ActConfigLabels -Path (Join-Path -Path $Dir -ChildPath 'config.yaml') } finally { Pop-Location }
            $reg = @('register','--no-interactive','--instance',$Url,'--name',$Name,'--labels',$Labels,'--config',"$Dir\config.yaml")
            if ($Ephemeral) {
                Write-Step (L "Одноразовый раннер: задача $etask регистрирует его перед каждым заданием" "Ephemeral runner: task $etask registers it before each job")
                $body = @"
        Remove-Item -Path .runner -Force -ErrorAction SilentlyContinue
        `$t = Get-RegTokenNow
        & $(ConvertTo-PsLiteral $exe) $(ConvertTo-PsArray ($reg + '--ephemeral')) --token `$t
        Remove-Variable -Name t
        if (`$LASTEXITCODE) { throw "register: `$LASTEXITCODE" }
        & $(ConvertTo-PsLiteral $exe) daemon --config $(ConvertTo-PsLiteral "$Dir\config.yaml")
"@
                Install-EphemeralTask $etask $RunAs $ServiceUser $ServicePassword $Dir $body $sec
                Grant-DirAccess (Split-Path -Path $exe) $script:RunAsAccount 'RX'
                Set-Marker $Dir 'native' '' $etask
                return
            }
            Push-Location -Path $Dir
            try {
                Write-Host -Object "  `$ $(Format-CommandLine $exe ($reg + @('--token', $Token)))" -ForegroundColor DarkGray
                & $exe @reg --token $Token
                if ($LASTEXITCODE) { throw 'register не удался' }
            } finally { Pop-Location }
            $act = New-ScheduledTaskAction -Execute $exe -Argument 'daemon --config config.yaml' -WorkingDirectory $Dir
            $id = Register-RunnerTask $task $act $RunAs $ServiceUser $ServicePassword
            Grant-DirAccess $Dir $id; Grant-DirAccess (Split-Path -Path $exe) $id 'RX'
            Start-ScheduledTask -TaskName $task
            Set-Marker $Dir 'native'; Write-Step "Готово: задача планировщика $task запущена"
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            New-Item -ItemType Directory -Force -Path "$Dir\data" | Out-Null
            if ($win) {
                Write-Step 'Собираю образ gitea-runner-win (Windows-контейнер)'
                New-Item -ItemType Directory -Force -Path "$Dir\build" | Out-Null
                Copy-Item -Path (Join-Path -Path $PSScriptRoot -ChildPath '..\docker\gitea-runner-windows\*') -Destination "$Dir\build" -Force
                $ver = (Invoke-RestMethod -Uri 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v')
                $aarch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Invoke-Docker build -t gitea-runner-win --build-arg "ACT_VERSION=$ver" --build-arg "ARCH=$aarch" "$Dir\build"
            }
            [void](Invoke-NativeText { & docker rm -f $container })
            $sock = @()
            if ($win) { if ($DockerSocket) { Write-Warn '-DockerSocket не применяется к Windows-контейнерам' } }
            elseif ($DockerSocket) { $sock = @('-v','/var/run/docker.sock:/var/run/docker.sock') }
            else { Write-Warn 'docker.sock не проброшен (нужен -DockerSocket): задания в контейнерах работать не будут' }
            $img = $(if ($win) { 'gitea-runner-win' } else { 'gitea/act_runner:latest' })
            if ($Ephemeral) {
                # Каждое задание — новый контейнер без тома данных: регистрация каждый раз новая, кэша между заданиями нет
                Write-Step (L "Одноразовый раннер: задача $etask запускает новый контейнер на каждое задание" "Ephemeral runner: task $etask starts a new container for each job")
                $envf = Join-Path -Path (Get-EphemeralDir $etask) -ChildPath 'run.env'
                $static = @("GITEA_INSTANCE_URL=$Url", "GITEA_RUNNER_NAME=$Name", "GITEA_RUNNER_LABELS=$Labels", 'GITEA_RUNNER_EPHEMERAL=1')
                $body = @"
        docker rm -f $(ConvertTo-PsLiteral $container) *> `$null
        `$t = Get-RegTokenNow
        [IO.File]::WriteAllLines($(ConvertTo-PsLiteral $envf), [string[]]($(ConvertTo-PsArray $static) + "GITEA_RUNNER_REGISTRATION_TOKEN=`$t"))
        try { & docker run --rm --name $(ConvertTo-PsLiteral $container) --env-file $(ConvertTo-PsLiteral $envf) @($(ConvertTo-PsArray $sock)) $(ConvertTo-PsLiteral $img) }
        finally { Remove-Item -LiteralPath $(ConvertTo-PsLiteral $envf) -Force -ErrorAction SilentlyContinue }
"@
                Install-EphemeralTask $etask 'System' '' '' $Dir $body $sec
                Set-Marker $Dir 'docker' $container $etask
                return
            }
            Write-EnvFile "$Dir\.env" @("GITEA_INSTANCE_URL=$Url","GITEA_RUNNER_REGISTRATION_TOKEN=$Token","GITEA_RUNNER_NAME=$Name","GITEA_RUNNER_LABELS=$Labels")
            $run = @('run','-d','--name',$container,'--restart','unless-stopped','--env-file',"$Dir\.env",'-v',"$Dir\data:$(if ($win) { 'C:\data' } else { '/data' })") + $sock
            Invoke-Docker @run $img
            Set-Marker $Dir 'docker' $container; Write-Step "Готово: docker logs -f $container"
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw "Каталог $Dir не найден" }
        $eu = Get-Marker $Dir 'EPHEMERAL'
        if ($eu) {
            $null = Remove-EphemeralTask $eu
            $c = Get-Marker $Dir 'CONTAINER'; if ($c -and (Test-DockerReady)) { [void](Invoke-NativeText { & docker rm -f $c }) }
            Stop-ProcessUnder $Dir
        }
        elseif ((Get-Marker $Dir 'MODE') -eq 'docker') {
            if (Test-DockerReady) { docker rm -f (Get-Marker $Dir 'CONTAINER') | Out-Null }
            else { Write-Warn "Docker не установлен или не запущен: контейнер $(Get-Marker $Dir 'CONTAINER') не остановлен" }
        }
        else {
            Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        }
        Stop-ProcessUnder $Dir
        Write-Step (L 'Раннер остановлен. Удалите его в веб-интерфейсе Gitea' 'Runner stopped. Delete it in the Gitea web UI')
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
