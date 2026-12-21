$ErrorActionPreference = 'Stop'
$env:MENU_LANG = 'ru'
if (-not $env:ProgramData) { $env:ProgramData = [System.IO.Path]::GetTempPath() }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Lang.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
function Write-Warn([string]$Message) { }
$T = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rs-store-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $T | Out-Null
try {
    $script:StoreDir = Join-Path -Path $T -ChildPath 'store'
    Test-Eq -Name 'папка: свой путь' -Got (Get-StoreRoot) -Want $script:StoreDir
    $script:StoreDir = ''
    Test-Eq -Name 'папка по умолчанию в профиле' -Got ((Get-StoreRoot) -like '*runner-setup*packages') -Want 'True'
    $script:StoreDir = Join-Path -Path $T -ChildPath 'store'
    $d = Join-Path -Path $script:StoreDir -ChildPath 'winget\Demo.App\1.2.3'
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    $exe = Join-Path -Path $d -ChildPath 'Demo_1.2.3_x64.exe'; $yaml = Join-Path -Path $d -ChildPath 'Demo.App_1.2.3.yaml'
    [System.IO.File]::WriteAllText($exe, 'payload')
    [System.IO.File]::WriteAllLines($yaml, @('PackageIdentifier: Demo.App', 'PackageVersion: 1.2.3', 'Installers:', '- Architecture: x64', '  InstallerType: inno', '  InstallerSwitches:', '    Silent: /VERYSILENT /NORESTART'))
    Add-StoreIndex -Installer 'winget' -Id 'Demo.App' -Version '1.2.3' -Files @($exe, $yaml)
    $rows = @(Get-StoreIndexRows)
    Test-Eq -Name 'index.tsv: 2 строки, 7 столбцов' -Got ("$($rows.Count) $($rows[0].Count)") -Want '2 7'
    Test-Eq -Name 'index.tsv: способ, id, версия' -Got ($rows[0][0..2] -join '|') -Want 'winget|Demo.App|1.2.3'
    Test-Eq -Name 'index.tsv: относительный путь' -Got $rows[0][3] -Want 'winget/Demo.App/1.2.3/Demo_1.2.3_x64.exe'
    Test-Eq -Name 'index.tsv: хеш' -Got $rows[0][4] -Want ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant())
    Test-Eq -Name 'запись по способу и id' -Got ((Get-StoreEntry -Installer 'winget' -Id 'Demo.App')[2]) -Want '1.2.3'
    Test-Eq -Name 'другой способ — записи нет' -Got ([string]($null -eq (Get-StoreEntry -Installer 'choco' -Id 'Demo.App'))) -Want 'True'
    Test-Eq -Name 'файлы из папки с проверкой хеша' -Got (@(Get-StoreFiles -Installer 'winget' -Id 'Demo.App').Count) -Want '2'
    $y = Read-WingetYaml -Path $yaml
    Test-Eq -Name 'yaml: тип, ключ, версия' -Got "$($y.Type)|$($y.Silent)|$($y.Version)" -Want 'inno|/VERYSILENT /NORESTART|1.2.3'
    $c = Get-FileInstallCommand -File $exe -Type 'inno' -Silent $y.Silent
    Test-Eq -Name 'exe: ключ из манифеста' -Got ($c.Args -join ' ') -Want '/VERYSILENT /NORESTART'
    Test-Eq -Name 'exe: ключ из --override' -Got ((Get-FileInstallCommand -File $exe -Type 'inno' -Silent $y.Silent -Override '/X').Args -join ' ') -Want '/X'
    Test-Eq -Name 'exe nullsoft без ключа в манифесте' -Got ((Get-FileInstallCommand -File 'a.exe' -Type 'nullsoft' -Silent '').Args -join ' ') -Want '/S'
    Test-Eq -Name 'exe неизвестного типа без ключа: отказ' -Got ([string]($null -eq (Get-FileInstallCommand -File 'a.exe' -Type 'exe' -Silent ''))) -Want 'True'
    $m = Get-FileInstallCommand -File 'C:\x\a.msi' -Type 'msi' -Silent ''
    Test-Eq -Name 'msi: msiexec /i /qn' -Got "$($m.Exe) $($m.Args -join ' ')" -Want 'msiexec.exe /i C:\x\a.msi /qn /norestart'
    Test-Eq -Name 'zip: из файла не ставится' -Got ([string]($null -eq (Get-FileInstallCommand -File 'a.zip' -Type 'zip' -Silent ''))) -Want 'True'
    [System.IO.File]::WriteAllText($exe, 'broken')
    Test-Eq -Name 'плохой хеш: файлов нет' -Got (@(Get-StoreFiles -Installer 'winget' -Id 'Demo.App').Count) -Want '0'
    $z = Join-Path -Path $T -ChildPath 'node-v22.10.2.zip'; [System.IO.File]::WriteAllText($z, 'zipdata')
    $script:SavePkgs = $true
    Save-ArchiveToStore -Id 'node' -Version '22.10.2' -Zip $z
    Save-ArchiveToStore -Id 'node' -Version '22.9.0' -Zip $z
    Save-ArchiveToStore -Id 'node' -Version '24.0.0' -Zip $z
    Test-Eq -Name 'resolve: новейший патч major (сравнение чисел, не строк)' -Got (Resolve-StoreVersion -Installer 'archive' -Id 'node' -Prefix '22') -Want '22.10.2'
    Test-Eq -Name 'resolve: нет такой major' -Got (Resolve-StoreVersion -Installer 'archive' -Id 'node' -Prefix '20') -Want ''
    Test-Eq -Name 'resolve: 2 не совпадает с 22' -Got (Resolve-StoreVersion -Installer 'archive' -Id 'node' -Prefix '2') -Want ''
    Test-Eq -Name 'архив из папки' -Got ([string]((Get-ArchiveFromStore -Id 'node' -Version '22.10.2') -like '*archive*node*22.10.2*node-v22.10.2.zip')) -Want 'True'
    Test-Eq -Name 'архива нет: пусто' -Got (Get-ArchiveFromStore -Id 'node' -Version '9.9.9') -Want ''
    $tc = Join-Path -Path $T -ChildPath 'tc'
    foreach ($v in '22.1.0', '22.10.2', '220.1.0', '24.0.0') { $d = Join-Path -Path (Join-Path -Path $tc -ChildPath 'node') -ChildPath $v; New-Item -ItemType Directory -Path $d -Force | Out-Null; [System.IO.File]::WriteAllText((Join-Path -Path $d -ChildPath 'x64.complete'), '') }
    Remove-OldPatches -Cache $tc -Tool 'node' -New '22.10.2' -Line '22'
    Test-Eq -Name 'старые патчи линии удалены' -Got ((Get-ChildItem -LiteralPath (Join-Path -Path $tc -ChildPath 'node') -Directory | ForEach-Object -Process { $_.Name } | Sort-Object) -join ' ') -Want '22.10.2 220.1.0 24.0.0'
    $script:StoreDir = Join-Path -Path $T -ChildPath 'store-mb'
    New-Item -ItemType Directory -Path $script:StoreDir -Force | Out-Null
    [IO.File]::WriteAllLines((Join-Path -Path $script:StoreDir -ChildPath 'index.tsv'), @("archive`tnode`t22.10.2`tarchive/node/a.zip`th`t20971520`td", "archive`tnode`t220.1.0`tarchive/node/b.zip`th`t10485760`td", "winget`tKubernetes.kubectl`t1.31.0`twinget/k/x.exe`th`t5242880`td"))
    Test-Eq -Name 'кэш пакетов: версия 22 (не 220)' -Got (Get-StoreCachedMB -Key 'Node' -Versions @('22')) -Want '20'
    Test-Eq -Name 'кэш пакетов: id winget по methods.tsv' -Got (Get-StoreCachedMB -Key 'Cloud') -Want '5'
    Test-Eq -Name 'кэш пакетов: нет в папке' -Got (Get-StoreCachedMB -Key 'Rust') -Want '0'
} finally { Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue }
exit $script:Fail
