<#
.SYNOPSIS  Gitea / Forgejo Actions runner (act_runner) на Windows: нативно (задача планировщика) или в Docker-контейнере.
.EXAMPLE
  .\Gitea-Runner.ps1 -Action Install -Url https://gitea.example.com -Token TOKEN [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Folder NAME] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Labels "windows:host"] [-DockerSocket] [-ContainerOs Linux|Windows]
  .\Gitea-Runner.ps1 -Action Remove [-Dir PATH | -Folder NAME]
.NOTES
  Каталог: по умолчанию ~\runner; -Folder NAME => ~\git-runner\NAME\gitea; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  Токен: -Token или RUNNER_TOKEN; пароль: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки). Без -ServiceUser — SYSTEM.
  -DockerSocket: в Docker-режиме пробросить /var/run/docker.sock в контейнер (права root на хосте; по умолчанию выключено).
  Нативные метки по умолчанию windows:host; в Docker-режиме (Linux-контейнер) метки по умолчанию задаёт образ.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url,
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [string]$ServiceUser = '',
    [string]$ServicePasswordFile = '',
    [switch]$DockerSocket
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
$ServicePassword = Get-ServicePassword $ServicePasswordFile
if ($PSBoundParameters.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # повторная проверка перед использованием (install и remove)   # заглавные -> строчные
if ($Action -eq 'Install') { Assert-RunnerNotExists 'gitea' $Dir $Folder $ServiceUser }
$id = Get-RunnerId $Dir $Folder
$Dir = Resolve-RunnerDir 'gitea' $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove')
$exe = 'C:\act_runner\act_runner.exe'
$task = "act_runner-$id"
$container = "gitea-runner-$(Get-SafeName $Name)"

switch ($Action) {
    'Install' {
        if ($Mode -ne 'Docker') { Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url -or -not $Token) { throw 'Нужны -Url и -Token' }
        New-Item -ItemType Directory -Force $Dir | Out-Null
        Write-Step "Каталог раннера: $Dir (режим $Mode)"
        if ($Mode -eq 'Native') {
            if (-not $Labels) { $Labels = 'windows:host' }
            if (-not (Test-Path $exe)) {
                New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
                $ver  = (Invoke-RestMethod 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v')
                $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Save-File "https://dl.gitea.com/act_runner/$ver/act_runner-$ver-windows-$arch.exe" $exe
            }
            Grant-DirAccess $Dir $ServiceUser
            Push-Location $Dir
            try {
                & $exe generate-config | Out-File -Encoding utf8 config.yaml
                & $exe register --no-interactive --instance $Url --token $Token --name $Name --labels $Labels --config config.yaml
                if ($LASTEXITCODE) { throw 'register не удался' }
            } finally { Pop-Location }
            $act = New-ScheduledTaskAction -Execute $exe -Argument 'daemon --config config.yaml' -WorkingDirectory $Dir
            $trg = New-ScheduledTaskTrigger -AtStartup
            $set = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable
            if ($ServiceUser -and -not (Test-BuiltinAccount $ServiceUser)) {
                if (-not $ServicePassword) { throw 'Для -ServiceUser нужен пароль (RUNNER_SERVICE_PASSWORD или -ServicePasswordFile)' }
                Register-ScheduledTask -TaskName $task -Action $act -Trigger $trg -Settings $set -User $ServiceUser -Password $ServicePassword -RunLevel Highest -Force | Out-Null
            } else {
                $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
                Register-ScheduledTask -TaskName $task -Action $act -Trigger $trg -Principal $prn -Settings $set -Force | Out-Null
            }
            Start-ScheduledTask -TaskName $task
            Set-Marker $Dir 'native'; Write-Step "Готово: задача планировщика $task запущена"
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            New-Item -ItemType Directory -Force "$Dir\data" | Out-Null
            if ($win) {
                Write-Step 'Собираю образ gitea-runner-win (Windows-контейнер)'
                New-Item -ItemType Directory -Force "$Dir\build" | Out-Null
                Copy-Item (Join-Path $PSScriptRoot '..\docker\gitea-runner-windows\*') "$Dir\build" -Force
                $ver = (Invoke-RestMethod 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v')
                $aarch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Invoke-Docker build -t gitea-runner-win --build-arg "ACT_VERSION=$ver" --build-arg "ARCH=$aarch" "$Dir\build"
            }
            Write-EnvFile "$Dir\.env" @("GITEA_INSTANCE_URL=$Url","GITEA_RUNNER_REGISTRATION_TOKEN=$Token","GITEA_RUNNER_NAME=$Name","GITEA_RUNNER_LABELS=$Labels")
            docker rm -f $container *> $null
            $run = @('run','-d','--name',$container,'--restart','unless-stopped','--env-file',"$Dir\.env",'-v',"$Dir\data:$(if ($win) { 'C:\data' } else { '/data' })")
            if ($win) { if ($DockerSocket) { Write-Warn '-DockerSocket не применяется к Windows-контейнерам' } }
            elseif ($DockerSocket) { $run += @('-v','/var/run/docker.sock:/var/run/docker.sock') }
            else { Write-Warn 'docker.sock не проброшен (нужен -DockerSocket): задания в контейнерах работать не будут' }
            Invoke-Docker @run $(if ($win) { 'gitea-runner-win' } else { 'gitea/act_runner:latest' })
            Set-Marker $Dir 'docker' $container; Write-Step "Готово: docker logs -f $container"
        }
    }
    'Remove' {
        if (-not (Test-Path $Dir)) { throw "Каталог $Dir не найден" }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            if (Test-DockerReady) { docker rm -f (Get-Marker $Dir 'CONTAINER') | Out-Null }
            else { Write-Warn "Docker не установлен или не запущен: контейнер $(Get-Marker $Dir 'CONTAINER') не остановлен" }
        }
        else {
            Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        }
        Write-Step "Раннер остановлен. Удалите его в веб-интерфейсе Gitea; данные: $Dir"
    }
}
