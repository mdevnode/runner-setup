$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
$script:fail = 0
function Test-Check([string]$Name, $Got, $Want) {
    if ([string]$Got -ceq [string]$Want) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL ${Name}: получено «$Got», ожидалось «$Want»"; $script:fail = 1 }
}
$tk = $null; $er = $null
$tui = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows\Tui.ps1'), [ref]$tk, [ref]$er)
$menu = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows\menu.ps1'), [ref]$tk, [ref]$er)
function Get-Fn($Ast, [string]$Name) { $Ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true) }
foreach ($name in 'Get-MenuNumbers', 'Get-MenuDispIndex', 'Test-MenuDispLonger', 'Resolve-MenuDigit', 'Get-MenuItemKey', 'Show-TuiMenu') { . ([scriptblock]::Create((Get-Fn $tui $name).Extent.Text)) }
foreach ($name in 'Write-PlainMenu', 'Read-PlainMenu') { . ([scriptblock]::Create((Get-Fn $menu $name).Extent.Text)) }
function T([string]$Key) { $Key }
$script:TuiFoot = 'x'

function Show-TuiList([scriptblock]$RowFn, [int]$N, [scriptblock]$KeyFn, [int]$Start = 0) {
    $script:Marks = @(for ($i = 0; $i -lt $N; $i++) { $r = & $RowFn $i; if (-not $r.Head) { $r.Mark.TrimEnd(')') } }) -join ' '
    $script:Cur = -1; $script:LastRc = 0
    foreach ($k in $script:Press) {
        if ($k -eq 'ENTER') { $script:Key = 'ENTER'; $script:KCh = '' } else { $script:Key = 'CHAR'; $script:KCh = $k }
        $script:LastRc = [int](& $KeyFn | Select-Object -Last 1)
        if ($script:LastRc -eq 1) { $script:ListEndCur = $script:Cur; return $true }
        if ($script:LastRc -eq 2) { $script:ListEndCur = $script:Cur; return $false }
    }
    $script:ListEndCur = $script:Cur
    return $false
}
function Invoke-Press([string[]]$Items, [string[]]$Keys) {
    $script:Press = $Keys; $script:MenuKey = $null; $script:TuiFoot = 'x'
    $ok = Show-TuiMenu '' $Items
    if ($ok) { return $script:MenuKey } else { return "-:$($script:Cur)" }
}
function Get-Shown([string[]]$Items) { [void](Invoke-Press $Items @()); return $script:Marks }
function Test-Consecutive([string]$Shown) {
    $n = 0
    foreach ($d in $Shown.Split(' ')) { if ($d -match '^[1-9][0-9]*$') { $n++; if ([int]$d -ne $n) { return $false } } }
    return $true
}

Write-Host -Object '== сводка «Проверка параметров» для каждого действия'
$sumAst = (Get-Fn $menu 'Step-Summary').Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$items' }, $true)
function Get-SummaryItems([string]$Action, [string]$Sys = '1') {
    $w = @{ Action = $Action; Sys = $Sys }; $script:LicAutoMenu = $false
    & ([scriptblock]::Create($sumAst.Extent.Text + '; $items'))
}
foreach ($a in 'install', 'prepare', 'remove:1', 'remove:2', 'uninst', 'purge') {
    $p = $a.Split(':'); $sys = $(if ($p.Count -gt 1) { $p[1] } else { '1' })
    $shown = Get-Shown (Get-SummaryItems $p[0] $sys)
    Test-Check "Windows сводка ($a): номера по порядку — $shown" (Test-Consecutive $shown) $true
}
Test-Check 'Windows сводка prepare: на экране' (Get-Shown (Get-SummaryItems 'prepare')) 'r 1 2 l 0'
Test-Check 'Windows сводка prepare: цифра 2 — «инструменты» (ключ 3)' (Invoke-Press (Get-SummaryItems 'prepare') @('2')) '3'
Test-Check 'Windows сводка remove GitHub: на экране' (Get-Shown (Get-SummaryItems 'remove' '1')) 'r 1 2 3 0'
Test-Check 'Windows сводка remove: цифра 3 — «токен» (ключ 4)' (Invoke-Press (Get-SummaryItems 'remove' '1') @('3')) '4'
Test-Check 'Windows сводка: 0 — отмена' (Invoke-Press (Get-SummaryItems 'install') @('0')) '0'
Test-Check 'Windows сводка: r — запустить' (Invoke-Press (Get-SummaryItems 'install') @('r')) 'r'

Write-Host -Object '== выбор учётной записи и главное меню'
$userArr = (Get-Fn $menu 'Step-User').Find({ param($n) $n -is [System.Management.Automation.Language.ArrayExpressionAst] -and $n.Extent.Text -like '*menu.service_account*' }, $true)
function Get-UserItems([string]$Action) { $w = @{ Action = $Action; Sys = '1' }; $svcName = 'svc'; $cur = 'PC\me'; & ([scriptblock]::Create($userArr.Extent.Text)) }
Test-Check 'Windows учётка (удаление): на экране' (Get-Shown (Get-UserItems 'remove')) '1 2 3 4'
Test-Check 'Windows учётка (установка): на экране' (Get-Shown (Get-UserItems 'install')) '1 2 3 4 5'
$mainArr = (Get-Fn $menu 'Step-Platform').Find({ param($n) $n -is [System.Management.Automation.Language.ArrayExpressionAst] -and $n.Extent.Text -like '*menu.start_runner_setup*' }, $true)
$env:TEMP = [IO.Path]::GetTempPath()
Test-Check 'Windows главное меню: на экране' (Get-Shown (& ([scriptblock]::Create($mainArr.Extent.Text)))) 'r 1 2 3 4 5 0'
$finAst = (Get-Fn $tui 'Show-PgFinish').Find({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Show-TuiMenu' }, $true)
Test-Check 'Windows экран ошибки: пункты 1, 2, l' ([bool]($finAst.Extent.Text -match '"1\|.*"2\|.*"l\|')) $true

Write-Host -Object '== выбор цифрой'
$long = @(1..12 | ForEach-Object -Process { "$_|item $_||" }) + @('b|back||')
Test-Check 'длинный список: номера 1–12' (Get-Shown $long) '1 2 3 4 5 6 7 8 9 10 11 12 b'
Test-Check 'длинный список: 5 выбирает сразу' (Invoke-Press $long @('5')) '5'
Test-Check 'длинный список: 1 только ставит курсор' (Invoke-Press $long @('1')) '-:0'
Test-Check 'длинный список: 1 и 2 — пункт 12' (Invoke-Press $long @('1', '2')) '12'
Test-Check 'длинный список: 1 и 0 — пункт 10' (Invoke-Press $long @('1', '0')) '10'
Test-Check 'длинный список: 1 и Enter — пункт 1' (Invoke-Press $long @('1', 'ENTER')) '1'
Test-Check 'длинный список: 1 и 7 — нет «17», выбран 7' (Invoke-Press $long @('1', '7')) '7'
Test-Check 'длинный список: буква b' (Invoke-Press $long @('b')) 'b'
$short = @('1|a||', '2|b||off', '3|c||', '0|back||')
Test-Check 'скрытый пункт не оставляет пропуска' (Get-Shown $short) '1 2 0'
Test-Check 'цифра 2 выбирает пункт с ключом 3' (Invoke-Press $short @('2')) '3'
Test-Check '0 — свой пункт' (Invoke-Press $short @('0')) '0'
Test-Check 'цифра без пункта ничего не выбирает' (Invoke-Press $short @('9')) '-:-1'

Write-Host -Object '== без TUI'
function Write-Host { param([Parameter(Position = 0)][string]$Object, $ForegroundColor) $script:Printed += @($Object) }
function Write-Warn([string]$m) { }
$script:Answers = @('2')
function Read-Value([string]$Label, [string]$Default = '', [switch]$Required) { $a = $script:Answers[0]; $script:Answers = @($script:Answers | Select-Object -Skip 1); if (-not $a) { $a = $Default }; return $a }
$script:Printed = @(); Write-PlainMenu '' @('1|a||', '2|b||off', '3|c||'); Read-PlainMenu
$shownPlain = ($script:Printed | ForEach-Object -Process { $_.Trim().Split(')')[0] }) -join ' '; $keyPlain = $script:MenuKey
$script:Answers = @(''); $script:Printed = @(); Write-PlainMenu '3' @('1|a||', '2|b||off', '3|c||'); Read-PlainMenu
Remove-Item -Path Function:\Write-Host
Test-Check 'без TUI: номера по порядку' $shownPlain '1 2'
Test-Check 'без TUI: ввод 2 — пункт с ключом 3' $keyPlain '3'
Test-Check 'без TUI: Enter — пункт по умолчанию' $script:MenuKey '3'
exit $script:fail
