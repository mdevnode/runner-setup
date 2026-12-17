# Проверка определения состояния инструментов Windows (windows/Common.ps1: Get-ToolState, Get-ToolStateNote): установщик, затем команда.
# Winget и сами программы подменены заглушками; функции берутся из Common.ps1 по разбору кода. pwsh -NoProfile -File tools/tests/tool-state.test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
$script:fail = 0
function Test-Check([string]$Name, $Got, $Want) {
    if ([string]$Got -ceq [string]$Want) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL ${Name}: получено «$Got», ожидалось «$Want»"; $script:fail = 1 }
}
$tk = $null; $er = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows\Common.ps1'), [ref]$tk, [ref]$er)
foreach ($name in 'Get-CatalogRows', 'Reset-ToolState', 'Get-ToolState', 'Get-ToolStateNote') {
    $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
$script:CatalogDir = Join-Path -Path $root -ChildPath 'data\catalog'
$script:TsCache = @{}
$ru = @{ 'menu.state_src_installer' = 'установщик'; 'menu.state_src_command' = 'команда'; 'menu.state_have' = 'уже установлено ({0}), {1}'; 'menu.state_have_nov' = 'уже установлено ({0})'; 'menu.state_broken' = 'установлено, но не работает ({0})'; 'menu.state_probe_fail' = 'не отвечает' }
function T([string]$Key) { return ([string]::Format($ru[$Key], [object[]]$args)) }
function Write-ToolStateLog([string]$Text) { $script:LastLog = $Text }
$script:Installer = $false; $script:Cmd = @{ Code = -1; Text = '' }; $script:Probe = 0
function Test-ToolInstaller([string]$Id) { return $script:Installer }
function Invoke-ToolCmd([string]$Exe, [string[]]$ToolArgs) { if ($ToolArgs -contains 'info') { return @{ Code = $script:Probe; Text = '' } }; return $script:Cmd }
function Run([string]$Key) { Reset-ToolState; return (Get-ToolState $Key) }

Write-Host -Object '== ключ не описан в state.tsv'
Test-Check 'base: $null (проверка по столбцу check)' ($null -eq (Run 'base')) $true
Write-Host -Object '== ничего нет'
$s = Run 'docker'; Test-Check 'нет установщика и команды: не установлен' $s.Installed $false
Write-Host -Object '== только команда'
$script:Cmd = @{ Code = 0; Text = 'Docker version 27.3.1, build ce12230' }
$s = Run 'docker'
Test-Check 'команда без установщика: источник command, версия из вывода' "$($s.Installed),$($s.Source),$($s.Version)" 'True,command,27.3.1'
Write-Host -Object '== установщик и команда'
$script:Installer = $true; $script:Probe = 0
$s = Run 'docker'
Test-Check 'установщик и команда: источник installer, версия из команды' "$($s.Installed),$($s.Source),$($s.Version),$($s.Broken),$($s.Probe)" 'True,installer,27.3.1,False,ok'
Test-Check 'подпись' (Get-ToolStateNote $s) 'уже установлено (установщик), 27.3.1'
Write-Host -Object '== служба не отвечает'
$script:Probe = 1
$s = Run 'docker'
Test-Check 'docker info не отвечает: проба fail' $s.Probe 'fail'
Test-Check 'подпись с «не отвечает»' (Get-ToolStateNote $s) 'уже установлено (установщик), 27.3.1 · не отвечает'
Write-Host -Object '== установщик знает, команда не работает'
$script:Cmd = @{ Code = -1; Text = '' }
$s = Run 'docker'
Test-Check 'установлен, но не работает' "$($s.Installed),$($s.Broken),$($s.Source)" 'True,True,installer'
Test-Check 'подпись' (Get-ToolStateNote $s) 'установлено, но не работает (установщик)'
Write-Host -Object '== podman и кеш'
$script:Installer = $false; $script:Cmd = @{ Code = 0; Text = 'podman version 5.2.1' }
$s = Run 'podman'; Test-Check 'podman: версия 5.2.1' $s.Version '5.2.1'
$script:Cmd = @{ Code = -1; Text = '' }
$s2 = Get-ToolState 'podman'; Test-Check 'повторный запрос берётся из кеша' $s2.Version '5.2.1'
exit $script:fail
