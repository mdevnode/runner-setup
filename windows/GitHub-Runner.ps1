<#
.SYNOPSIS  GitHub Actions self-hosted runner на Windows: нативно (служба) или в Docker-контейнере (Linux-контейнер).
.EXAMPLE
  .\GitHub-Runner.ps1 -Action Install -Url https://github.com/OWNER/REPO -Token TOKEN [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Folder NAME] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Labels a,b] [-Ephemeral] [-DockerSocket] [-ContainerOs Linux|Windows]
  .\GitHub-Runner.ps1 -Action Remove -Token REMOVE_TOKEN [-Dir PATH | -Folder NAME]
.NOTES
  Каталог: по умолчанию ~\runner; -Folder NAME => ~\git-runner\NAME\github; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  Токен: -Token или RUNNER_TOKEN; пароль учётной записи: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки).
  Docker-режим запускает Linux-контейнер (Docker Desktop, режим Linux containers).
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
    [string]$Group = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [string]$ServiceUser = '',
    [string]$ServicePasswordFile = '',
    [switch]$Ephemeral,
    [switch]$DockerSocket
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
$ServicePassword = Get-ServicePassword $ServicePasswordFile
if (-not $Token) { throw 'Нужен -Token (или RUNNER_TOKEN)' }
if ($PSBoundParameters.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # повторная проверка перед использованием (install и remove)   # заглавные -> строчные
if ($Action -eq 'Install') { Assert-RunnerNotExists 'github' $Dir $Folder $ServiceUser }
$id = Get-RunnerId $Dir $Folder
$Dir = Resolve-RunnerDir 'github' $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove')
$container = "github-runner-$(Get-SafeName $Name)"

switch ($Action) {
    'Install' {
        if ($Mode -ne 'Docker') { Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw 'Нужен -Url' }
        New-Item -ItemType Directory -Force $Dir | Out-Null
        Write-Step "Каталог раннера: $Dir (режим $Mode)"
        $ver = Get-LatestGitHubTag 'actions/runner'
        if ($Mode -eq 'Native') {
            if (-not (Test-Path "$Dir\config.cmd")) {
                $zip = Join-Path $env:TEMP "actions-runner-$ver.zip"
                Save-File "https://github.com/actions/runner/releases/download/v$ver/actions-runner-win-$(Get-RunnerArch)-$ver.zip" $zip
                Expand-Archive $zip -DestinationPath $Dir -Force; Remove-Item $zip
            }
            Grant-DirAccess $Dir $ServiceUser
            $cfg = @('--unattended','--replace','--url',$Url,'--name',$Name,'--runasservice')
            if ($ServiceUser) { $cfg += @('--windowslogonaccount',$ServiceUser); }
            if ($Labels)    { $cfg += @('--labels',$Labels) }
            if ($Group)     { $cfg += @('--runnergroup',$Group) }
            if ($Ephemeral) { $cfg += '--ephemeral' }
            Write-Step 'Регистрирую раннер и устанавливаю службу'
            Push-Location $Dir
            # Токен и пароль — через окружение (ACTIONS_RUNNER_INPUT_*), а не аргументами: так они не видны в списке процессов
            $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
            if ($ServiceUser -and $ServicePassword) { $env:ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD = $ServicePassword }
            try { & .\config.cmd @cfg; if ($LASTEXITCODE) { throw "config.cmd завершился с кодом $LASTEXITCODE" } }
            finally { Pop-Location; Remove-Item Env:\ACTIONS_RUNNER_INPUT_TOKEN, Env:\ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD -ErrorAction SilentlyContinue }
            Set-Marker $Dir 'native'
            Get-Service 'actions.runner.*' | Format-Table Name, Status
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            $arch = Get-RunnerArch
            $img = if ($win) { "gh-runner-win:$ver" } else { "gh-runner:$ver" }
            $src = if ($win) { 'github-runner-windows' } else { 'github-runner' }
            $mnt = if ($win) { 'C:\data' } else { '/data' }
            Write-Step "Собираю образ $img ($ContainerOs-контейнер)"
            New-Item -ItemType Directory -Force "$Dir\build" | Out-Null
            Copy-Item (Join-Path $PSScriptRoot "..\docker\$src\*") "$Dir\build" -Force
            Invoke-Docker build -t $img --build-arg "RUNNER_VERSION=$ver" --build-arg "ARCH=$arch" "$Dir\build"
            New-Item -ItemType Directory -Force "$Dir\data" | Out-Null
            Write-EnvFile "$Dir\.env" @("RUNNER_URL=$Url","RUNNER_TOKEN=$Token","RUNNER_NAME=$Name","RUNNER_LABELS=$Labels","RUNNER_GROUP=$Group","RUNNER_EPHEMERAL=$([int][bool]$Ephemeral)")
            $run = @('run','-d','--name',$container,'--restart','unless-stopped','--env-file',"$Dir\.env",'-v',"$Dir\data:$mnt")
            if ($DockerSocket -and -not $win) { $run += @('-v','/var/run/docker.sock:/var/run/docker.sock','--group-add','0') }
            elseif ($DockerSocket) { Write-Warn '-DockerSocket не применяется к Windows-контейнерам' }
            docker rm -f $container *> $null
            Invoke-Docker @run $img
            Set-Marker $Dir 'docker' $container
            Write-Step "Готово: docker logs -f $container"
        }
    }
    'Remove' {
        if (-not (Test-Path $Dir)) { throw "Каталог $Dir не найден" }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            $c = Get-Marker $Dir 'CONTAINER'
            if (Test-DockerReady) {
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                try { docker exec -e ACTIONS_RUNNER_INPUT_TOKEN -w /actions-runner $c ./config.sh remove } finally { Remove-Item Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
                docker rm -f $c | Out-Null
            } else { Write-Warn "Docker не установлен или не запущен: контейнер $c не остановлен, регистрацию удалите вручную в веб-интерфейсе" }
        } else {
            Push-Location $Dir
            $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
            try { & .\config.cmd remove } finally { Pop-Location; Remove-Item Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
        }
        Write-Step "Раннер удалён (каталог $Dir оставлен)"
    }
}
