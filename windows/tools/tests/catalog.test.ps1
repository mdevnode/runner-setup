$ErrorActionPreference = 'Stop'
$env:MENU_LANG = 'ru'
if (-not $env:ProgramData) { $env:ProgramData = [System.IO.Path]::GetTempPath() }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Lang.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
$pk = @(Get-CatalogRows -Name 'packages.tsv')
Test-Eq -Name 'packages.tsv: 3 столбца' -Got (@($pk | Where-Object -FilterScript { $_.Count -ne 3 }).Count) -Want '0'
Test-Eq -Name 'packages.tsv: ключи без повторов' -Got (@($pk | Group-Object -Property { $_[0] } | Where-Object -FilterScript { $_.Count -gt 1 }).Count) -Want '0'
$sz = @(Get-CatalogRows -Name 'sizes.tsv')
Test-Eq -Name 'sizes.tsv: 7 столбцов' -Got (@($sz | Where-Object -FilterScript { $_.Count -ne 7 }).Count) -Want '0'
Test-Eq -Name 'sizes.tsv: числа, ОС и дата' -Got (@($sz | Where-Object -FilterScript { $_[4] -notmatch '^(\d+|-)$' -or $_[5] -notmatch '^(\d+|-)$' -or $_[2] -notmatch '^(linux|windows)$' -or $_[6] -notmatch '^\d{4}-\d{2}-\d{2}$' }).Count) -Want '0'
Test-Eq -Name 'sizes.tsv: строки без повторов' -Got (@($sz | Group-Object -Property { "$($_[0])|$($_[1])|$($_[2])|$($_[3] -eq '-')" } | Where-Object -FilterScript { $_.Count -gt 1 }).Count) -Want '0'
$pkKeys = @($pk | ForEach-Object -Process { $_[0] })
Test-Eq -Name 'sizes.tsv: ключи есть в packages.tsv' -Got (@($sz | Where-Object -FilterScript { $pkKeys -notcontains $_[0] }).Count) -Want '0'
$ss = @(Get-CatalogRows -Name 'size-sources.tsv')
Test-Eq -Name 'size-sources.tsv: 5 столбцов, известные источники' -Got (@($ss | Where-Object -FilterScript { $_.Count -ne 5 -or $_[3] -notmatch '^(http|node|go|hashi|k8s|gradle|npm|pypi|apt)$' }).Count) -Want '0'
Initialize-SizeTable
$nodeDl = @($sz | Where-Object -FilterScript { $_[0] -eq 'node' -and $_[1] -eq '22' -and $_[2] -eq 'windows' -and $_[3] -ne '-' })
Test-Eq -Name 'SizeDl: загрузка node 22 (Windows) из индекса' -Got ([string]$script:SizeDl['node|22']) -Want ([string][Math]::Ceiling([long]$nodeDl[0][4] / 1024))
Test-Eq -Name 'SizeMeas: у node нет установленного размера в индексе' -Got ([string]$script:SizeMeas.ContainsKey('node')) -Want 'False'
Test-Eq -Name 'нет таблицы' -Got (@(Get-CatalogRows -Name 'nope.tsv').Count) -Want '0'
Test-Eq -Name 'размер node' -Got (Get-SizeOf -Key 'node') -Want '200'
Test-Eq -Name 'размер node, 2 версии' -Got (Get-SizeOf -Key 'node' -Versions 2) -Want '620'
Test-Eq -Name 'где jdks' -Got (Get-SizeWhere -Key 'jdks') -Want 'tc'
$vs = @(Get-VersionStacks)
Test-Eq -Name 'порядок стеков' -Got (($vs | ForEach-Object -Process { $_.Key }) -join ' ') -Want 'Pythons Node Jdks Go Dotnetall'
Test-Eq -Name 'параметры' -Got (($vs | ForEach-Object -Process { $_.Param }) -join ' ') -Want 'Python Node Java Go Dotnet'
Test-Eq -Name 'названия' -Got (($vs | ForEach-Object -Process { $_.Name }) -join '|') -Want 'Python|Node.js|JDK|Go|.NET'
$by = @{}; foreach ($s in $vs) { $by[$s.Key] = $s }
Test-Eq -Name 'python: варианты' -Got $by['Pythons'].Opts -Want '3.8 3.9 3.10 3.11 3.12 3.13 3.14'
Test-Eq -Name 'python: отмечено' -Got $by['Pythons'].Sel -Want '3.9 3.10 3.11 3.12 3.13 3.14'
Test-Eq -Name 'node: варианты' -Got $by['Node'].Opts -Want '18 20 22 24 26'
Test-Eq -Name 'go: варианты' -Got $by['Go'].Opts -Want '1.23 1.24 1.25 1.26 1.27'
Test-Eq -Name 'go: отмечено' -Got $by['Go'].Sel -Want '1.25 1.26'
Test-Eq -Name '.NET: варианты (Windows)' -Got $by['Dotnetall'].Opts -Want '6 8 9 10 11'
Test-Eq -Name '.NET: отмечено (Windows)' -Got $by['Dotnetall'].Sel -Want '8 9 10'
Test-Eq -Name 'по умолчанию в меню' -Got (($vs | ForEach-Object -Process { $_.MenuDefault }) -join '|') -Want '3.12|24|17|1.26|'
Test-Eq -Name 'предпочтительная версия' -Got (($vs | ForEach-Object -Process { $_.Pref }) -join '|') -Want '3.12|24|17||'
Test-Eq -Name 'набор без списка' -Got (($vs | ForEach-Object -Process { $_.List }) -join '|') -Want '3.9,3.10,3.11,3.12,3.13,3.14||8,11,17,21,25||8,9,10'
foreach ($s in $vs) {
    foreach ($v in (@($s.Sel -split ' ') + @($s.MenuDefault) | Where-Object -FilterScript { $_ })) {
        if (@($s.Opts -split ' ') -notcontains $v) { Write-Output -InputObject "FAIL $($s.Key): $v нет среди вариантов"; $script:Fail = 1 }
    }
}

$st = @(Get-CatalogRows -Name 'stacks.tsv')
Test-Eq -Name 'stacks.tsv: 4 столбца' -Got (@($st | Where-Object -FilterScript { $_.Count -ne 4 }).Count) -Want '0'
Test-Eq -Name 'stacks.tsv: ОС linux|windows' -Got (@($st | Where-Object -FilterScript { $_[0] -notmatch '^(linux|windows)$' }).Count) -Want '0'
Test-Eq -Name 'stacks.tsv: группы известны' -Got (@($st | Where-Object -FilterScript { $_[2] -notmatch '^(languages|build|containers|databases|android|browsers|installers|security|tools)$' }).Count) -Want '0'
$win = @($st | Where-Object -FilterScript { $_[0] -eq 'windows' })
Test-Eq -Name 'Windows: число пунктов' -Got $win.Count -Want '85'
Test-Eq -Name 'Windows: пункты без повторов' -Got (@($win | Group-Object -Property { $_[1].ToLowerInvariant() } | Where-Object -FilterScript { $_.Count -gt 1 }).Count) -Want '0'
Test-Eq -Name 'Windows: первый и последний пункт' -Got "$($win[0][1]) $($win[-1][1])" -Want 'Node Wsl'
Test-Eq -Name 'Windows: подпись и группа BuildTools' -Got (($win | Where-Object -FilterScript { $_[1] -eq 'BuildTools' } | ForEach-Object -Process { "$($_[3]) / $($_[2])" })) -Want 'Visual Studio Build Tools (MSVC) / build'
foreach ($s in $vs) { if (-not ($win | Where-Object -FilterScript { $_[1] -eq $s.Key })) { Write-Output -InputObject "FAIL Windows: у стека версий $($s.Key) нет пункта в меню"; $script:Fail = 1 } }
$ru = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\data\lang\ru.lang'))
foreach ($r in $win) { if ($r[3].StartsWith('@') -and $ru -notmatch "(?m)^$([regex]::Escape($r[3].Substring(1)))=") { Write-Output -InputObject "FAIL Windows: нет ключа $($r[3]) в data/lang/ru.lang"; $script:Fail = 1 } }

$mt = @(Get-CatalogRows -Name 'methods.tsv')
Test-Eq -Name 'methods.tsv: 7 столбцов' -Got (@($mt | Where-Object -FilterScript { $_.Count -ne 7 }).Count) -Want '0'
Test-Eq -Name 'methods.tsv: пакеты без повторов' -Got (@($mt | Group-Object -CaseSensitive -Property { $_[0..3] -join '|' } | Where-Object -FilterScript { $_.Count -gt 1 }).Count) -Want '0'
Test-Eq -Name 'methods.tsv: id winget и choco' -Got (@($mt | Where-Object -FilterScript { $_[0] -eq 'windows' -and $_[3] -notmatch '^[A-Za-z0-9][A-Za-z0-9.+_-]*$' }).Count) -Want '0'
$mw = @($mt | Where-Object -FilterScript { $_[0] -eq 'windows' -and $_[2] -eq 'winget' })
Test-Eq -Name 'methods.tsv: число строк winget' -Got $mw.Count -Want '102'
Test-Eq -Name 'methods.tsv: строк choco' -Got (@($mt | Where-Object -FilterScript { $_[2] -eq 'choco' }).Count) -Want '44'
Test-Eq -Name 'methods.tsv: choco без winget только как основной способ (item = id)' -Got (@($mt | Where-Object -FilterScript { $r = $_; $r[2] -eq 'choco' -and -not ($mw | Where-Object -FilterScript { $_[1] -eq $r[1] -and $_[6] -eq $r[6] }) -and $r[3] -ne $r[6] }).Count) -Want '0'
Test-Eq -Name 'methods.tsv: флаги Windows' -Got (@($mt | Where-Object -FilterScript { $_[0] -eq 'windows' -and $_[5] -notmatch '^(-|(agree|lic:[a-z]+)(,(agree|lic:[a-z]+))*)$' }).Count) -Want '0'
$pe0 = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath '..\..\Prepare-Env.ps1'))
Test-Eq -Name 'Prepare-Env.ps1: нет вызовов choco install и Install-Pkg с постоянным id' -Got ([regex]::Matches($pe0, "choco install|Install-Pkg '").Count) -Want '0'
$used = @([regex]::Matches([System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath '..\..\Prepare-Env.ps1')), "Install-Catalog '([A-Za-z0-9]+)'") | ForEach-Object -Process { $_.Groups[1].Value } | Sort-Object -Unique)
$have = @($mt | Where-Object -FilterScript { $_[0] -eq 'windows' } | ForEach-Object -Process { $_[1] } | Sort-Object -Unique)
Test-Eq -Name 'Prepare-Env.ps1: вызовы Install-Catalog = ключи каталога' -Got (($used -join ',') -ceq ($have -join ',')).ToString() -Want 'True'
Test-Eq -Name 'шагов из каталога' -Got $have.Count -Want '64'
Test-Eq -Name 'Kind: id и порядок' -Got (($mw | Where-Object -FilterScript { $_[1] -eq 'Kind' } | ForEach-Object -Process { $_[3] }) -join ' ') -Want 'Kubernetes.kind Kubernetes.minikube Kubernetes.kustomize'

$lt = @(Get-CatalogRows -Name 'licenses.tsv')
Test-Eq -Name 'licenses.tsv: 6 столбцов' -Got (@($lt | Where-Object -FilterScript { $_.Count -ne 6 }).Count) -Want '0'
Test-Eq -Name 'licenses.tsv: число строк' -Got $lt.Count -Want '25'
Test-Eq -Name 'LicDb: число условий Windows' -Got @($script:LicDb).Count -Want '12'
Test-Eq -Name 'LicDb: mssdk без ссылки' -Got (($script:LicDb | Where-Object -FilterScript { $_.Id -eq 'mssdk' }).Url) -Want ''
Test-Eq -Name 'LicDb: флаги android' -Got (($script:LicDb | Where-Object -FilterScript { $_.Id -eq 'android' }).Flags) -Want 'Android Ndk Androidextra'
Test-Eq -Name 'ActDb: действия Windows' -Got ((@($script:ActDb) | ForEach-Object -Process { $_.Id }) -join ' ') -Want 'wsl docker vs scopeuser'

$pe = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath '..\..\Prepare-Env.ps1')) -replace "`r`n", "`n"
$a0 = $pe.IndexOf('function Install-Item'); $b0 = $pe.IndexOf("`n}`n", $pe.IndexOf('function Install-Catalog')) + 3
$script:Calls = New-Object -TypeName System.Collections.Generic.List[string]
$script:WingetFailed = New-Object -TypeName System.Collections.Generic.List[string]
$script:FailWinget = @(); $script:FailChoco = @()
function Write-Warn([string]$Message) { $script:Calls.Add("warn:$Message") }
function Write-Step([string]$Message) { $script:Calls.Add("step:$Message") }
function Write-LogLine([string]$Text) { $script:Calls.Add("log:$Text") }
function Write-CmdResult($Kind, $Res) { }
function Ensure-Choco { }
function Add-ManifestEntry { $script:Calls.Add('manifest:' + (@($args) -join ',')) }
function Invoke-WingetInstall([string]$Id, [string]$Override = '', [bool]$Agree = $false) {
    $script:Calls.Add("winget:$Id"); if ($script:FailWinget -contains $Id) { $script:WingetFailed.Add($Id); return $false }; return $true
}
function Invoke-Logged([string]$Exe, [string[]]$Arguments = @(), [string]$Show = '') {
    $script:Calls.Add("${Exe}:$($Arguments -join ' ')"); [pscustomobject]@{ Code = $(if (($Exe -eq 'choco') -and ($script:FailChoco -contains $Arguments[1])) { 1 } else { 0 }) }
}
Invoke-Expression -Command $pe.Substring($a0, $b0 - $a0)
function Get-Calls { ($script:Calls | Where-Object -FilterScript { $_ -notmatch '^(step|log):' }) -join ' | ' }
$script:Calls.Clear(); Install-Catalog -Key 'Gh'
Test-Eq -Name 'способ: основной сработал, запасной не нужен' -Got (Get-Calls) -Want 'winget:GitHub.cli'
$script:Calls.Clear(); $script:FailWinget = @('GitHub.cli'); Install-Catalog -Key 'Gh'
Test-Eq -Name 'способ: winget не сработал, choco, способ в журнал установки' -Got (Get-Calls) -Want 'winget:GitHub.cli | warn:GitHub.cli: способ winget не сработал, пробую запасной способ choco | choco:install gh --yes --no-progress | manifest:pkg,gh,choco'
Test-Eq -Name 'способ: пакет не остаётся в списке ошибок winget' -Got $script:WingetFailed.Count -Want '0'
$script:Calls.Clear(); $script:FailChoco = @('gh'); Install-Catalog -Key 'Gh'
Test-Eq -Name 'способ: оба не сработали, пакет остаётся в ошибках' -Got ((Get-Calls) + ' / ' + ($script:WingetFailed -join ',')) -Want 'winget:GitHub.cli | warn:GitHub.cli: способ winget не сработал, пробую запасной способ choco | choco:install gh --yes --no-progress / GitHub.cli'
$script:FailWinget = @(); $script:FailChoco = @(); $script:WingetFailed.Clear(); $script:Calls.Clear(); Install-Catalog -Key 'Kind'
Test-Eq -Name 'способ: разные item шага ставятся все по порядку' -Got (Get-Calls) -Want 'winget:Kubernetes.kind | winget:Kubernetes.minikube | winget:Kubernetes.kustomize'
$script:Calls.Clear(); $script:FailWinget = @('Kubernetes.minikube'); Install-Catalog -Key 'Kind'
Test-Eq -Name 'способ: запасной только у упавшего item' -Got (Get-Calls) -Want 'winget:Kubernetes.kind | winget:Kubernetes.minikube | warn:Kubernetes.minikube: способ winget не сработал, пробую запасной способ choco | choco:install minikube --yes --no-progress | manifest:pkg,minikube,choco | winget:Kubernetes.kustomize'
$script:FailWinget = @(); $script:Lic = @{ mssdk = $false }
function Test-License([string]$Id) { $script:Calls.Add("lic:$Id"); return [bool]$script:Lic[$Id] }
$script:Calls.Clear(); Install-Catalog -Key 'Dotnet'
Test-Eq -Name 'lic: условия не приняты, пакет пропущен' -Got (Get-Calls) -Want 'winget:Microsoft.DotNet.SDK.8 | lic:mssdk'
$script:Lic.mssdk = $true; $script:Calls.Clear(); Install-Catalog -Key 'Dotnet'
Test-Eq -Name 'lic: условия приняты, пакет ставится' -Got (Get-Calls) -Want 'winget:Microsoft.DotNet.SDK.8 | lic:mssdk | winget:Microsoft.DotNet.Framework.DeveloperPack_4'
$script:Calls.Clear(); Install-Catalog -Key 'Erlang'
Test-Eq -Name 'choco как основной способ' -Got (Get-Calls) -Want 'winget:Erlang.ErlangOTP | choco:install elixir --yes --no-progress | manifest:pkg,elixir,choco'
$script:Calls.Clear(); Install-Catalog -Key 'Java' -Item 'EclipseAdoptium.Temurin.17.JDK'
Test-Eq -Name 'Install-Catalog: один item шага' -Got (Get-Calls) -Want 'winget:EclipseAdoptium.Temurin.17.JDK'
Test-Eq -Name 'winget: коды успеха' -Got ($script:WingetOkCodes -join ',') -Want '0,-1978335189,-1978335135,-1978334963'
Test-Eq -Name 'winget: код перезагрузки' -Got ($script:WingetRebootCodes -join ',') -Want '-1978334967'
Test-Eq -Name 'winget: код сертификата' -Got "$($script:WingetCertCode)" -Want '-1978335138'
exit $script:Fail
