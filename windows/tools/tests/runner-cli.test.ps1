$ErrorActionPreference = 'Stop'
$tmp = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "rs-test-$PID"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
foreach ($v in 'ProgramData', 'TEMP', 'USERPROFILE', 'SystemDrive') { if (-not [Environment]::GetEnvironmentVariable($v)) { [Environment]::SetEnvironmentVariable($v, $tmp) } }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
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

$Action = 'Install'; $Mode = 'Docker'; $ContainerOs = 'Linux'; $Repo = 'https://github.com/Octo/Hello'; $Url = ''; $Name = 'pc'
$Dir = ''; $Folder = ''; $RunAs = ''; $ServiceUser = ''; $ServicePasswordFile = ''; $AcceptLicenses = $true; $Number = 0
$env:COMPUTERNAME = 'PC1'
function Get-MachineIdShort { 'ab12cd34' }
$script:RunnerUsed = New-Object -TypeName 'System.Collections.Generic.HashSet[string]'
foreach ($t in 'github.repo.octo.hello-2', 'github.repo.other.hello-1') { [void]$script:RunnerUsed.Add($t) }
$bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'URL из ссылки'           $Url 'https://github.com/Octo/Hello'
Test-Eq 'имя на площадке <машина>-N, папка repos.<владелец>\N' "$Name/$Folder/$id/$script:RunnerSlot" 'pc1-ab12cd34-3//repos-octo-3/repos.octo/3'
Test-Eq 'ссылка не задаёт -Folder' ([string]$bound['Folder']) ''
Test-Eq 'каталог Docker-режима'   $Dir (Join-Path -Path $env:USERPROFILE -ChildPath 'git-runner\repos.octo\3\docker')
Test-Eq 'поля цели' "$script:RunnerKind|$script:RunnerServer|$script:RunnerArg1|$script:RunnerArg2" 'repo|https://github.com|Octo|Hello'
Test-Eq 'контейнер = имя службы' "$container/$script:RunnerTag/$script:RunnerNum" 'github.repo.octo.hello-3/github.repo.octo.hello-3/3'
[void]$script:RunnerUsed.Add('github.repo.octo.hello-1')
$Name = 'pc'; $Folder = ''; $Dir = ''; $bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'номер общий: 1 и 2 заняты (2 — другой целью), пустая папка 3 свободна' "$script:RunnerTag/$Name" 'github.repo.octo.hello-3/pc1-ab12cd34-3'
Test-Eq 'номер: занятые для цели' (Get-RunnerUsedNumbers 'github.repo.octo.hello') '1, 2'
$Name = 'pc'; $Folder = ''; $Dir = ''; $Number = 7; $bound = @{ Repo = $Repo; Number = 7 }
. Initialize-RunnerScript 'github' $bound
Test-Eq '-Number: свой номер' "$script:RunnerTag/$Name" 'github.repo.octo.hello-7/pc1-ab12cd34-7'
$Name = 'pc'; $Folder = ''; $Dir = ''; $Number = 2; $bound = @{ Repo = $Repo; Number = 2 }
$err = ''; try { . Initialize-RunnerScript 'github' $bound } catch { $err = 'taken' }
Test-Eq '-Number: занятый — ошибка' $err 'taken'
$Number = 0
Test-Eq 'организация с группой' (Get-RunnerBaseName 'github' (ConvertFrom-RepoRef 'https://github.com/MyOrg' 'github') '' '' 'Build') 'github.org.myorg.build'
Test-Eq 'организация без группы' (Get-RunnerBaseName 'github' (ConvertFrom-RepoRef 'https://github.com/MyOrg' 'github') '' '' '') 'github.org.myorg.default'
Test-Eq 'GitLab: вложенные группы' (Get-RunnerBaseName 'gitlab' (ConvertFrom-RepoRef 'https://gitlab.com/a/b/proj' 'gitlab') '' '' '') 'gitlab.repo.a.b.proj'
Test-Eq 'GitHub по -Url без -Repo' (Get-RunnerBaseName 'github' $null 'https://github.com/octo/hello' 'pc' '') 'github.repo.octo.hello'
Test-Eq 'без ссылки' (Get-RunnerBaseName 'gitea' $null 'https://g.example' 'My PC' '') 'gitea.runner.my-pc'
$Name = 'pc'; $Folder = ''; $Dir = ''; $Repo = 'https://github.com/Octo/Hello'; $bound = @{ Repo = $Repo }
Test-Eq 'учётка по умолчанию'     "$RunAs/$ServiceUser" 'Virtual/'
Test-Eq 'площадка и лицензии'     "$script:RunnerForge/$script:LicAuto" 'github/True'

$G = Join-Path -Path $env:USERPROFILE -ChildPath 'git-runner'
Remove-Item -LiteralPath $G -Recurse -Force -ErrorAction SilentlyContinue
function New-TestMarker([string]$D, [string]$Tag, [string]$Kind, [string]$A1, [string]$A2) {
    New-Item -ItemType Directory -Force -Path $D | Out-Null
    Set-Content -LiteralPath (Join-Path -Path $D -ChildPath '.runner-setup') -Value @('MODE=native', 'PLATFORM=github', "RUNNER=$Tag", "NUMBER=$($Tag.Split('-')[-1])", "KIND=$Kind", 'SERVER=https://github.com', "ARG1=$A1", "ARG2=$A2")
}
$script:RunnerUsed = $null
function Get-InstalledRunners { foreach ($d in @(Get-ChildItem -Path (Join-Path -Path $G -ChildPath '*\*') -Directory -ErrorAction SilentlyContinue)) { if (Test-Path -LiteralPath (Join-Path -Path $d.FullName -ChildPath '.runner-setup')) { [pscustomobject]@{ Dir = $d.FullName } } } }
New-TestMarker (Join-Path -Path $G -ChildPath 'repos.octo\1') 'github.repo.octo.hello-1' repo octo hello
$Name = 'pc'; $Folder = ''; $Dir = ''; $Mode = 'Native'; $Number = 0; $bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'папка: repos.<владелец>\N, N общий' "$script:RunnerSlot|$Dir|$script:RunnerTag" "repos.octo/2|$(Join-Path -Path $G -ChildPath 'repos.octo\2')|github.repo.octo.hello-2"
Test-Eq 'папка: занята сразу при выборе' (Test-Path -LiteralPath (Join-Path -Path $G -ChildPath 'repos.octo\2')) 'True'
New-TestMarker (Join-Path -Path $G -ChildPath 'repos.octo\2') 'github.repo.octo.hello-2' repo octo hello
$script:RunnerUsed = $null; $Name = 'pc'; $Dir = ''; $Repo = 'https://github.com/MyOrg'; $Group = 'Build'; $bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'организация: orgs.<орг>\N, тот же общий счёт' "$script:RunnerSlot|$script:RunnerArg2|$script:RunnerTag" 'orgs.myorg/3|Build|github.org.myorg.build-3'
New-TestMarker (Join-Path -Path $G -ChildPath 'orgs.myorg\3') 'github.org.myorg.build-3' org myorg Build
$Group = ''
New-Item -ItemType Directory -Force -Path (Join-Path -Path $G -ChildPath 'repos.zed\4') | Out-Null; Set-Content -LiteralPath (Join-Path -Path $G -ChildPath 'repos.zed\4\junk') -Value 'x'
$script:RunnerUsed = $null; $Name = 'pc'; $Dir = ''; $Repo = 'https://github.com/other/app'; $bound = @{ Repo = $Repo }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'номер занят папкой с файлами в другой цели' $script:RunnerSlot 'repos.other/5'
$script:RunnerUsed = $null; $Name = 'pc'; $Dir = ''; $Repo = 'https://github.com/Octo/Hello'; $Number = 7; $bound = @{ Repo = $Repo; Number = 7 }
. Initialize-RunnerScript 'github' $bound
Test-Eq '-Number: и папка, и имя' "$Dir|$script:RunnerTag" "$(Join-Path -Path $G -ChildPath 'repos.octo\7')|github.repo.octo.hello-7"
$script:RunnerUsed = $null; $Name = 'pc'; $Dir = ''; $Repo = 'https://github.com/other/x'; $Number = 2; $err = ''
try { . Initialize-RunnerScript 'github' @{ Repo = $Repo; Number = 2 } } catch { $err = 'taken' }
Test-Eq '-Number занят другой целью — ошибка' $err 'taken'
$Action = 'Remove'; $Name = 'pc'; $Dir = ''; $Repo = ''; $Number = 2; $bound = @{ Number = 2 }
. Initialize-RunnerScript 'github' $bound
Test-Eq 'удаление по -Number: папка по общему номеру' "$Dir|$script:RunnerSlot|$script:RunnerTag" "$(Join-Path -Path $G -ChildPath 'repos.octo\2')|repos.octo/2|github.repo.octo.hello-2"
$Number = 0; $Action = 'Install'; $Repo = 'https://github.com/Octo/Hello'
Update-RunnerMap $env:USERPROFILE
$map = @(Get-Content -LiteralPath (Join-Path -Path $G -ChildPath 'runners.tsv') | Where-Object -FilterScript { $_ -notlike '#*' })
Test-Eq 'карта: строки из маркеров' $map.Count 3
Test-Eq 'карта: поля' ((($map | Where-Object -FilterScript { $_ -like 'repos.octo/2*' }) -split "`t")[0..7] -join '|') 'repos.octo/2|github|repo|https://github.com|octo|hello|2|github.repo.octo.hello-2'
Get-ChildItem -LiteralPath $G -Directory | Remove-Item -Recurse -Force
Update-RunnerMap $env:USERPROFILE
Test-Eq 'карта: без раннеров удаляется' (Test-Path -LiteralPath (Join-Path -Path $G -ChildPath 'runners.tsv')) 'False'

Test-Eq 'имя машины с ID' (Get-HostRunnerName) 'pc1-ab12cd34'
function Get-MachineIdShort { '' }
Test-Eq 'ID машины нет — имя без него' (Get-HostRunnerName) 'pc1'
Test-Eq 'сокет: Linux + GroupAdd' ((Get-DockerSockArgs $true $false -GroupAdd) -join ' ') '-v /var/run/docker.sock:/var/run/docker.sock --group-add 0'
Test-Eq 'сокет: Windows-контейнер' ((Get-DockerSockArgs $true $true 3>$null) -join ' ') ''
Test-Eq 'сокет: выключен'         ((Get-DockerSockArgs $false $false) -join ' ') ''

function Set-Marker([string]$Dir, [string]$Mode, [string]$Container = '', [string]$Ephemeral = '') { $script:Marker = "$Mode $Container $Ephemeral" }
Install-EphemeralContainer 'gh-eph-x' $tmp "it's-c" 'img:1' @('RUNNER_NAME=r 1', 'RUNNER_EPHEMERAL=1') 'RUNNER_TOKEN' @('-v', '/s:/s') @{} | Out-Null
$errs = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($script:EphBody, [ref]$null, [ref]$errs)
Test-Eq 'цикл: корректный PowerShell' $errs.Count 0
Test-Eq 'цикл: от SYSTEM'          "$script:EphTask/$script:EphRunAs" 'gh-eph-x/System'
Test-Eq 'цикл: свежий токен в env' ([bool]($script:EphBody -match [regex]::Escape("@('RUNNER_NAME=r 1', 'RUNNER_EPHEMERAL=1', 'MENU_LANG=ru') + `"RUNNER_TOKEN=`$t`""))) 'True'
Test-Eq 'цикл: docker run'         ([bool]($script:EphBody -match [regex]::Escape("--name 'it''s-c'") -and $script:EphBody -match [regex]::Escape("@(@('-v', '/s:/s')) 'img:1'"))) 'True'
Test-Eq 'цикл: маркер'             $script:Marker "docker it's-c gh-eph-x"

$script:Calls.Clear()
Start-RunnerContainer $tmp 'c1' 'img:2' @('A=1', 'TOKEN=t') @('-v', 'x:y') $true 6>$null
Test-Eq 'контейнер: env-файл'      $script:Calls[0] 'env A=1;TOKEN=t;MENU_LANG=ru'
Test-Eq 'контейнер: docker run'    $script:Calls[2] "docker run -d --name c1 --restart unless-stopped --env-file $tmp\.env -v $tmp\data:C:\data -v x:y img:2"
Test-Eq 'контейнер: маркер'        $script:Marker 'docker c1 '

function Get-Marker([string]$Dir, [string]$Key) { '' }
Test-Eq 'не одноразовый'           ([string](Remove-EphemeralRunner $tmp)) ''

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
exit $script:Fail
