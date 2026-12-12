# Проверка без сети и без прав администратора: локальная папка пакетов в Prepare-Env.ps1 (Get-StoredFile, Get-StoreVersion).
# Запуск: pwsh -NoProfile -File tests/store.test.ps1
$ErrorActionPreference = 'Stop'
$env:MENU_LANG = 'ru'
if (-not $env:ProgramData) { $env:ProgramData = [System.IO.Path]::GetTempPath() }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\windows\Lang.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath '..\windows\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
$pe = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath '..\windows\Prepare-Env.ps1'))
$a0 = $pe.IndexOf('function ConvertTo-VersionKey'); $a1 = $pe.IndexOf("`n", $a0)
Invoke-Expression -Command $pe.Substring($a0, $a1 - $a0)
$b0 = $pe.IndexOf('function Get-StoreRoot'); $b1 = $pe.IndexOf('function Get-VerifiedZip')
Invoke-Expression -Command $pe.Substring($b0, $b1 - $b0)
function Write-Step([string]$Message) { }
function Write-Warn([string]$Message) { }
function Save-File([string]$Url, [string]$Path) { Copy-Item -LiteralPath ([System.Uri]::new($Url).LocalPath) -Destination $Path -Force }   # file:///
$tmp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("rs-store-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$src = Join-Path -Path $tmp -ChildPath 'node-v22.1.0-win-x64.zip'; Set-Content -LiteralPath $src -Value 'payload' -NoNewline
$h = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
$url = ([System.Uri]::new($src)).AbsoluteUri
$Store = Join-Path -Path $tmp -ChildPath 'store'; $SavePackages = $false; $Offline = $false
Get-StoredFile 'node' 'v22.1.0' $url $h (Join-Path -Path $tmp -ChildPath 'o1')
Test-Eq -Name 'сеть без -SavePackages: файл получен' -Got ([System.IO.File]::ReadAllText((Join-Path -Path $tmp -ChildPath 'o1'))) -Want 'payload'
Test-Eq -Name 'без -SavePackages папка не создана' -Got (Test-Path -LiteralPath $Store).ToString() -Want 'False'
$SavePackages = $true
Get-StoredFile 'node' 'v22.1.0' $url $h (Join-Path -Path $tmp -ChildPath 'o2')
Test-Eq -Name 'сохранён в папку' -Got (Test-Path -LiteralPath (Join-Path -Path $Store -ChildPath 'node\node-v22.1.0-win-x64.zip')).ToString() -Want 'True'
$row = @(Get-StoreRows 'node')
Test-Eq -Name 'index.tsv: 7 столбцов' -Got $row[0].Count -Want '7'
Test-Eq -Name 'index.tsv: хеш' -Got $row[0][3] -Want $h
Test-Eq -Name 'Get-StoreSha по индексу' -Got (Get-StoreSha 'node' 'node-v22.1.0-win-x64.zip') -Want $h
Test-Eq -Name 'Get-StoreVersion: 22 → v22.1.0' -Got (Get-StoreVersion 'node' '22') -Want 'v22.1.0'
Test-Eq -Name 'Get-StoreVersion: нет такой' -Got (Get-StoreVersion 'node' '20') -Want ''
$SavePackages = $false; $Offline = $true
Get-StoredFile 'node' 'v22.1.0' 'file:///nope/node-v22.1.0-win-x64.zip' '' (Join-Path -Path $tmp -ChildPath 'o3')
Test-Eq -Name 'офлайн: из папки, хеш из индекса' -Got ([System.IO.File]::ReadAllText((Join-Path -Path $tmp -ChildPath 'o3'))) -Want 'payload'
Set-Content -LiteralPath (Join-Path -Path $Store -ChildPath 'node\node-v22.1.0-win-x64.zip') -Value 'broken' -NoNewline
$err = ''; try { Get-StoredFile 'node' 'v22.1.0' 'file:///nope/node-v22.1.0-win-x64.zip' '' (Join-Path -Path $tmp -ChildPath 'o4') } catch { $err = $_.Exception.Message }
Test-Eq -Name 'офлайн, плохой хеш: ошибка' -Got ($err -ne '').ToString() -Want 'True'
$err = ''; try { Get-StoredFile 'other' '1' 'file:///nope/x.zip' '' (Join-Path -Path $tmp -ChildPath 'o5') } catch { $err = $_.Exception.Message }
Test-Eq -Name 'офлайн, нет хеша: ошибка' -Got ($err -ne '').ToString() -Want 'True'
Remove-Item -LiteralPath $tmp -Recurse -Force
exit $script:Fail
