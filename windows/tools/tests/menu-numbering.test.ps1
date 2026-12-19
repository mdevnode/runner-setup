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
foreach ($name in 'Get-MenuNumbers', 'Get-MenuDispIndex', 'Get-MenuItemKey', 'Get-MenuOff', 'Get-MenuOffText', 'Show-TuiMenu') { . ([scriptblock]::Create((Get-Fn $tui $name).Extent.Text)) }
foreach ($name in 'Write-PlainMenu', 'Read-PlainMenu') { . ([scriptblock]::Create((Get-Fn $menu $name).Extent.Text)) }
function T([string]$Key) { $Key }
$script:TuiFoot = 'x'

function Show-TuiList([scriptblock]$RowFn, [int]$N, [scriptblock]$KeyFn, [int]$Start = 0) {
    $script:Rows = @(for ($i = 0; $i -lt $N; $i++) { & $RowFn $i })
    $script:Marks = @($script:Rows | Where-Object -FilterScript { -not $_.Head } | ForEach-Object -Process { $_.Mark.TrimEnd(')') }) -join ' '
    $script:Cur = -1; $script:LastRc = 0
    foreach ($k in $script:Press) {
        if ($k -eq 'ENTER') { $script:Key = 'ENTER'; $script:KCh = '' } else { $script:Key = 'CHAR'; $script:KCh = $k }
        $script:LastRc = [int](& $KeyFn | Select-Object -Last 1)
        if ($script:LastRc -eq 1) { $script:ListEndCur = $script:Cur; return $true }
        if ($script:LastRc -eq 2) { $script:ListEndCur = $script:Cur; return $false }
    }
    $script:ListEndCur = $script:Cur; $script:LastFoot = $script:TuiFoot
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
$naAst = (Get-Fn $menu 'Step-Summary').Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$na' }, $true)
function Get-SummaryItems([string]$Action, [string]$Sys = '1') {
    $w = @{ Action = $Action; Sys = $Sys }; $script:LicAutoMenu = $false
    & ([scriptblock]::Create($naAst.Extent.Text + '; ' + $sumAst.Extent.Text + '; $items'))
}
foreach ($a in 'install', 'prepare', 'remove:1', 'remove:2', 'uninst', 'purge') {
    $p = $a.Split(':'); $sys = $(if ($p.Count -gt 1) { $p[1] } else { '1' })
    $shown = Get-Shown (Get-SummaryItems $p[0] $sys)
    Test-Check "Windows сводка ($a): номера по порядку — $shown" (Test-Consecutive $shown) $true
}
Test-Check 'Windows сводка prepare: недоступные пункты остаются, номера подряд' (Get-Shown (Get-SummaryItems 'prepare')) 'r 1 2 3 4 l 0'
Test-Check 'Windows сводка prepare: недоступный пункт серый' $script:Rows[2].Off $true
Test-Check 'Windows сводка prepare: причина в скобках после названия' $script:Rows[2].Text 'menu.change_user_directory (menu.off_not_in_prepare)'
Test-Check 'Windows сводка prepare: цифра 3 — «инструменты»' (Invoke-Press (Get-SummaryItems 'prepare') @('3')) '3'
Test-Check 'Windows сводка prepare: цифра 2 (недоступный пункт) ничего не выбирает' (Invoke-Press (Get-SummaryItems 'prepare') @('2')) '-:-1'
Test-Check 'Windows сводка prepare: причина в подвале' $script:LastFoot 'menu.item_unavailable_why'
Test-Check 'Windows сводка prepare: после причины можно выбрать другой пункт' (Invoke-Press (Get-SummaryItems 'prepare') @('2', '3')) '3'
Test-Check 'Windows сводка remove GitHub: на экране' (Get-Shown (Get-SummaryItems 'remove' '1')) 'r 1 2 3 4 l 0'
Test-Check 'Windows сводка remove GitHub: цифра 4 — «токен»' (Invoke-Press (Get-SummaryItems 'remove' '1') @('4')) '4'
Test-Check 'Windows сводка remove GitLab: «токен» недоступен' (Invoke-Press (Get-SummaryItems 'remove' '2') @('4')) '-:-1'
Test-Check 'Windows сводка remove GitLab: причина — только GitHub' $script:Rows[4].Text 'menu.change_token_registration (menu.off_github_only)'
Test-Check 'Windows сводка: 0 — отмена' (Invoke-Press (Get-SummaryItems 'install') @('0')) '0'
Test-Check 'Windows сводка: r — запустить' (Invoke-Press (Get-SummaryItems 'install') @('r')) 'r'

Write-Host -Object '== выбор учётной записи и главное меню'
$userArr = (Get-Fn $menu 'Step-User').Find({ param($n) $n -is [System.Management.Automation.Language.ArrayExpressionAst] -and $n.Extent.Text -like '*menu.service_account*' }, $true)
function Get-UserItems([string]$Action) { $w = @{ Action = $Action; Sys = '1' }; $svcName = 'svc'; $cur = 'PC\me'; & ([scriptblock]::Create($userArr.Extent.Text)) }
Test-Check 'Windows учётка (удаление): на экране' (Get-Shown (Get-UserItems 'remove')) '1 2 3 4 5'
Test-Check 'Windows учётка (удаление): «создать нового» недоступно' (Invoke-Press (Get-UserItems 'remove') @('5')) '-:-1'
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
Test-Check 'длинный список: 1 выбирает сразу, без ожидания второй цифры' (Invoke-Press $long @('1')) '1'
Test-Check 'длинный список: 9 выбирает пункт 9' (Invoke-Press $long @('9')) '9'
Test-Check 'длинный список: 0 не выбирает пункт 10' (Invoke-Press $long @('0')) '-:-1'
Test-Check 'длинный список: буква b' (Invoke-Press $long @('b')) 'b'
$short = @('1|a||', '2|b||off', '3|c||', '0|back||')
Test-Check 'недоступный пункт виден, номера подряд' (Get-Shown $short) '1 2 3 0'
Test-Check 'цифра 2 (недоступный пункт) ничего не выбирает' (Invoke-Press $short @('2')) '-:-1'
Test-Check 'причина без текста — общий подвал' $script:LastFoot 'menu.item_unavailable'
Test-Check 'цифра 3 выбирает пункт 3' (Invoke-Press $short @('3')) '3'
Test-Check '0 — свой пункт' (Invoke-Press $short @('0')) '0'
Test-Check 'цифра без пункта ничего не выбирает' (Invoke-Press $short @('9')) '-:-1'

Write-Host -Object '== без TUI'
function Write-Host { param([Parameter(Position = 0)][string]$Object, $ForegroundColor) $script:Printed += @($Object) }
function Write-Warn([string]$m) { $script:Warned += @($m) }
$script:Warned = @(); $script:Answers = @('2', '3')
function Read-Value([string]$Label, [string]$Default = '', [switch]$Required) { $a = $script:Answers[0]; $script:Answers = @($script:Answers | Select-Object -Skip 1); if (-not $a) { $a = $Default }; return $a }
$script:Printed = @(); Write-PlainMenu '' @('1|a||', '2|b||off:why', '3|c||'); Read-PlainMenu
$shownPlain = ($script:Printed | ForEach-Object -Process { $_.Trim().Split(')')[0] }) -join ' '; $keyPlain = $script:MenuKey; $offLine = $script:Printed[1]
$script:Answers = @(''); $script:Printed = @(); Write-PlainMenu '3' @('1|a||', '2|b||off', '3|c||'); Read-PlainMenu
Remove-Item -Path Function:\Write-Host
Test-Check 'без TUI: недоступный пункт виден, номера по порядку' $shownPlain '1 2 3'
Test-Check 'без TUI: причина в скобках' $offLine '  2) b (why)'
Test-Check 'без TUI: ввод 2 — причина, пункт не выбран' ($script:Warned -join ',') 'menu.item_unavailable_why'
Test-Check 'без TUI: затем ввод 3 — пункт 3' $keyPlain '3'
Test-Check 'без TUI: Enter — пункт по умолчанию' $script:MenuKey '3'
exit $script:fail
