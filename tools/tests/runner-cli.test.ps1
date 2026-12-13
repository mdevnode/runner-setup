# Проверка без сети и без прав администратора: общий каркас скриптов раннеров в windows\Common.ps1 —
# Initialize-RunnerScript (параметры, -Repo, каталог), Get-DockerSockArgs, Install-EphemeralContainer (текст цикла задачи),
# Start-RunnerContainer, Remove-RunnerContainer, Remove-EphemeralRunner. Системные действия подменены заглушками.
# Запуск: pwsh -NoProfile -File tools/tests/runner-cli.test.ps1
$ErrorActionPreference = 'Stop'
$tmp = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "rs-test-$PID"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
foreach ($v in 'ProgramData', 'TEMP', 'USERPROFILE', 'SystemDrive') { if (-not [Environment]::GetEnvironmentVariable($v)) { [Environment]::SetEnvironmentVariable($v, $tmp) } }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\windows\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
# заглушки: права, учётки, docker, планировщик, реестр раннеров
function Assert-Admin { }
function Assert-RunnerNotExists { }
function Get-ServicePassword([string]$File) { '' }
function Test-BuiltinAccount([string]$User) { $true }
$script:Calls = New-Object -TypeName System.Collections.Generic.List[string]
function Write-EnvFile([string]$Path, [string[]]$Lines) { $script:Calls.Add("env $($Lines -join ';')") }
function Invoke-Docker { $script:Calls.Add("docker $($args -join ' ')") }
function Invoke-NativeText([scriptblock]$Block) { $script:Calls.Add('native') }
function Add-RunnerRegistry { }
function Install-EphemeralTask([string]$Task, [string]$RunAs, [string]$Account, [string]$Password, [string]$WorkDir, [string]$Body, [hashtable]$Secrets) {
    $script:EphTask = $Task; $script:EphRunAs = $RunAs; $script:EphBody = $Body
}

# --- Initialize-RunnerScript: как в начале скрипта раннера ---
$Action = 'Install'; $Mode = 'Docker'; $ContainerOs = 'Linux'; $Repo = 'https://github.com/Octo/Hello'; $Url = ''; $Name = 'pc'
$Dir = ''; $Folder = ''; $RunAs = ''; $ServiceUser = ''; $ServicePasswordFile = ''; $AcceptLicenses = $true
$bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'URL из ссылки'           $Url 'https://github.com/Octo/Hello'
Test-Eq 'имя и папка из ссылки'   "$Name/$Folder/$id" 'octo-hello/octo-hello/octo-hello'
Test-Eq 'папка в $PSBoundParameters' $bound['Folder'] 'octo-hello'
Test-Eq 'каталог Docker-режима'   $Dir (Join-Path -Path $env:USERPROFILE -ChildPath 'git-runner\octo-hello\github\docker')
Test-Eq 'контейнер'               $container 'github-runner-octo-hello'
Test-Eq 'учётка по умолчанию'     "$RunAs/$ServiceUser" 'Virtual/'
Test-Eq 'площадка и лицензии'     "$script:RunnerForge/$script:LicAuto" 'github/True'

# --- Get-DockerSockArgs ---
Test-Eq 'сокет: Linux + GroupAdd' ((Get-DockerSockArgs $true $false -GroupAdd) -join ' ') '-v /var/run/docker.sock:/var/run/docker.sock --group-add 0'
Test-Eq 'сокет: Windows-контейнер' ((Get-DockerSockArgs $true $true 3>$null) -join ' ') ''
Test-Eq 'сокет: выключен'         ((Get-DockerSockArgs $false $false) -join ' ') ''

# --- Install-EphemeralContainer: текст цикла задачи разбирается и содержит env и docker run ---
function Set-Marker([string]$Dir, [string]$Mode, [string]$Container = '', [string]$Ephemeral = '') { $script:Marker = "$Mode $Container $Ephemeral" }
Install-EphemeralContainer 'gh-eph-x' $tmp "it's-c" 'img:1' @('RUNNER_NAME=r 1', 'RUNNER_EPHEMERAL=1') 'RUNNER_TOKEN' @('-v', '/s:/s') @{} | Out-Null
$errs = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($script:EphBody, [ref]$null, [ref]$errs)
Test-Eq 'цикл: корректный PowerShell' $errs.Count 0
Test-Eq 'цикл: от SYSTEM'          "$script:EphTask/$script:EphRunAs" 'gh-eph-x/System'
Test-Eq 'цикл: свежий токен в env' ([bool]($script:EphBody -match [regex]::Escape("@('RUNNER_NAME=r 1', 'RUNNER_EPHEMERAL=1') + `"RUNNER_TOKEN=`$t`""))) 'True'
Test-Eq 'цикл: docker run'         ([bool]($script:EphBody -match [regex]::Escape("--name 'it''s-c'") -and $script:EphBody -match [regex]::Escape("@(@('-v', '/s:/s')) 'img:1'"))) 'True'
Test-Eq 'цикл: маркер'             $script:Marker "docker it's-c gh-eph-x"

# --- Start-RunnerContainer ---
$script:Calls.Clear()
Start-RunnerContainer $tmp 'c1' 'img:2' @('A=1', 'TOKEN=t') @('-v', 'x:y') $true 6>$null
Test-Eq 'контейнер: env-файл'      $script:Calls[0] 'env A=1;TOKEN=t'
Test-Eq 'контейнер: docker run'    $script:Calls[2] "docker run -d --name c1 --restart unless-stopped --env-file $tmp\.env -v $tmp\data:C:\data -v x:y img:2"
Test-Eq 'контейнер: маркер'        $script:Marker 'docker c1 '

# --- Remove-EphemeralRunner: не одноразовый — $null ---
function Get-Marker([string]$Dir, [string]$Key) { '' }
Test-Eq 'не одноразовый'           ([string](Remove-EphemeralRunner $tmp)) ''

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
exit $script:Fail
