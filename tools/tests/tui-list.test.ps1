# Проверка списков консольного меню (windows/Tui.ps1) без консоли: ключ пункта меню по номеру строки (пустой и короткий список),
# состояние вложенных списков (после закрытия вложенного внешний список получает свои N, Cur и строки обратно).
#   pwsh -NoProfile -File tools/tests/tui-list.test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
$script:fail = 0
function Test-Check([string]$Name, $Got, $Want) {
    if ([string]$Got -ceq [string]$Want) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL ${Name}: получено «$Got», ожидалось «$Want»"; $script:fail = 1 }
}
# Нужные функции берутся из Tui.ps1 по разбору кода (сам файл рисует в консоль и целиком не подключается)
$tk = $null; $er = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows\Tui.ps1'), [ref]$tk, [ref]$er)
foreach ($name in 'Get-MenuItemKey', 'Show-TuiList') {
    $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
}

Write-Host -Object '== ключ пункта меню по номеру строки'
$items = @('1|Первый||', '2|Второй||', 'b|Назад||')
Test-Check 'первая строка' (Get-MenuItemKey $items 0) '1'
Test-Check 'последняя строка' (Get-MenuItemKey $items 2) 'b'
Test-Check 'номер за концом списка — $null, не ошибка' ($null -eq (Get-MenuItemKey $items 3)) $true
Test-Check 'отрицательный номер — $null' ($null -eq (Get-MenuItemKey $items -1)) $true
Test-Check 'курсор не задан ($null) — $null' ($null -eq (Get-MenuItemKey $items $null)) $true
Test-Check 'пустой список — $null' ($null -eq (Get-MenuItemKey @() 0)) $true
Test-Check 'список из одной строки' (Get-MenuItemKey @('x|Один||') 0) 'x'

Write-Host -Object '== вложенный список возвращает состояние внешнего'
# вместо ядра списка — заглушка: меняет N, Cur и строки, как вложенное меню, и «закрывается» на строке 4
function Show-TuiListCore([scriptblock]$RowFn, [int]$N, [scriptblock]$KeyFn, [int]$Start = 0) {
    $script:ListN = $N; $script:Cur = 4; $script:RowFn = $RowFn; $script:RowCache = @{ 9 = 'вложенный' }
    return $true
}
$script:ListN = 7; $script:Cur = 2; $script:RowFn = { 'внешний' }; $script:RowCache = @{ 1 = 'внешний' }
$ok = Show-TuiList { 'вложенный' } 5 { 0 } 0
Test-Check 'вложенный список вернул результат' $ok $true
Test-Check 'вызывающий видит строку закрытия вложенного списка' $script:ListEndCur 4
Test-Check 'внешний: число строк и курсор на месте' "$($script:ListN),$($script:Cur)" '7,2'
Test-Check 'внешний: функция строк на месте' (& $script:RowFn) 'внешний'
Test-Check 'внешний: кэш строк сброшен' $script:RowCache.Count 0
exit $script:fail
