<#
.SYNOPSIS  Gitea / Forgejo Actions runner (act_runner) на Windows: нативно (задача планировщика) или в Docker-контейнере.
.EXAMPLE
  .\Gitea-Runner.ps1 -Action Install (-Repo ССЫЛКА|owner/repo | -Url https://gitea.example.com) [-Token TOKEN] [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Slot repo.N|org.N | -Folder NAME] [-Number N] [-RunAs Virtual|System|User] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Labels "a,b"] [-Ephemeral | -Once] [-DockerSocket]
  .\Gitea-Runner.ps1 -Action Remove [-Purge] [-Local] [-Dir PATH | -Slot repo.N|org.N | -Folder NAME]
.NOTES
  -Purge (Remove): удалить и каталог раннера. -Local (Remove): без remove-токена удалить только на этой машине. -NoSpaceCheck (Install): не останавливаться при нехватке места.
  Имя контейнера, службы и задач: <площадка>.repo.<владелец>.<репозиторий>-N (организация: .org.<орг>.<группа>-N); N — первый свободный номер для цели, -Number N — свой. По ссылке имя раннера на площадке — <имя машины>-N.
  Каталог: по умолчанию ~\git-runner\repos\N (организация — orgs\N), N — первая свободная папка; -Slot repo.N|org.N — своя; -Folder NAME => старое ~\git-runner\NAME\gitea; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  -Repo: ссылка или owner/repo; из неё — сервер, имя и папка ~\git-runner\repos\N (организация — orgs\N) (регистрация — на репозиторий).
  Токен: -Token или RUNNER_TOKEN; без него — через API (RUNNER_API_TOKEN: write:repository, администратор репозитория).
  act_runner принимает токен ТОЛЬКО аргументом --token (переменной окружения у register нет): он виден в списке процессов
  на время регистрации; на экране и в логах маскируется. Пароль: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile.
  От чьего имени (-RunAs): Virtual (по умолчанию) — служебная учётная запись без пароля и прав администратора (служба — NT SERVICE\<служба>,
  задача планировщика — NETWORK SERVICE с SID задачи NT TASK\<задача>); System — NT AUTHORITY\SYSTEM (полный доступ к хосту,
  с предупреждением); User — -ServiceUser с паролем (текущий пользователь не рекомендуется). Docker-режим: задача от SYSTEM.
  -Ephemeral: одно задание на регистрацию (act_runner 0.2.12+); задача регистрирует раннер заново перед каждым заданием,
  в Docker-режиме — каждый раз новый контейнер. Кэша между заданиями нет.
  -Once: одно задание, затем снятие с регистрации (без повторной регистрации).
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
    [string]$Slot = '',
    [int]$Number = 0,
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',
    [string]$ServicePasswordFile = '',
    [switch]$Ephemeral,
    [switch]$Once,
    [switch]$DockerSocket,
    [switch]$AcceptLicenses,
    [switch]$Purge,
    [switch]$Local,
    [switch]$NoSpaceCheck
)
. "$PSScriptRoot\Common.ps1"
. Initialize-RunnerScript 'gitea' $PSBoundParameters
$exe = 'C:\act_runner\act_runner.exe'
$task = $(if ($script:RunnerTag) { $script:RunnerTag } else { "act_runner-$id" })
$etask = $(if ($script:RunnerTag) { $script:RunnerTag } else { "act_runner-eph-$id" })
if ($Once) { $Ephemeral = [switch]$false }

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'gitea' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw 'Нужен -Url или -Repo' }
        $tg = Get-RegTarget 'gitea' $ri $Url
        $Token = Resolve-RegToken $Token 'gitea' $tg $Name
        $sec = @{ RUNNER_TOKEN = $Token; T_PLAT = 'gitea'; T_SERVER = $tg.Server; T_PATH = $tg.Path; R_NAME = $Name }
        $Labels = Get-RunnerLabels -Forge 'gitea' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode -User $Labels; Write-RunnerLabels $Labels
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
            if ($Once) { $reg += '--ephemeral' }
            if ($Ephemeral) {
                Write-Step (T runner.ephemeral_runner_task_registers "$etask")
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
            $sock = Get-DockerSockArgs ([bool]$DockerSocket) $win -Missing 'docker.sock не проброшен (нужен -DockerSocket): задания в контейнерах работать не будут'
            $img = $(if ($win) { 'gitea-runner-win' } else { 'gitea/act_runner:latest' })
            $kv = @("GITEA_INSTANCE_URL=$Url", "GITEA_RUNNER_NAME=$Name", "GITEA_RUNNER_LABELS=$Labels")
            if ($Ephemeral) { Install-EphemeralContainer $etask $Dir $container $img ($kv + 'GITEA_RUNNER_EPHEMERAL=1') 'GITEA_RUNNER_REGISTRATION_TOKEN' $sock $sec }
            elseif ($Once) { Start-RunnerContainer $Dir $container $img ($kv + @("GITEA_RUNNER_REGISTRATION_TOKEN=$Token", 'GITEA_RUNNER_EPHEMERAL=1')) $sock $win 'no' }
            else { Start-RunnerContainer $Dir $container $img ($kv + "GITEA_RUNNER_REGISTRATION_TOKEN=$Token") $sock $win }
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw "Каталог $Dir не найден" }
        $eph = Remove-EphemeralRunner $Dir
        if (-not $eph -and (Get-Marker $Dir 'MODE') -eq 'docker') { Remove-RunnerContainer $Dir }
        elseif (-not $eph) {
            Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        }
        Stop-ProcessUnder $Dir
        Write-Step (T runner.runner_stopped_delete_gitea)
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
