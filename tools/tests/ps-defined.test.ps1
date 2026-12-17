# Проверка, что каждая вызываемая в windows\*.ps1 функция проекта определена: разбор кода (AST), без запуска.
# Команды вида Глагол-Существительное, которых нет ни среди функций проекта, ни среди командлетов PowerShell, считаются потерянными
# (так пропала New-UserProfile при переносе текстов). Командлеты и функции Windows, которых нет в pwsh на Linux, перечислены в $winOnly (новое имя вне списка — признак потерянной функции).
#   pwsh -NoProfile -File tools/tests/ps-defined.test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
$files = @(Get-ChildItem -LiteralPath (Join-Path -Path $root -ChildPath 'windows') -Filter '*.ps1' -File)
$defined = @{}; $calls = @{}
foreach ($f in $files) {
    $tk = $null; $er = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tk, [ref]$er)
    foreach ($e in $er) { Write-Host -Object "FAIL разбор $($f.Name): $($e.Message)"; $script:bad = $true }
    foreach ($n in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $defined[$n.Name] = $f.Name }
    foreach ($c in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $nm = $c.GetCommandName()
        if ($nm -and $nm -match '^[A-Z][A-Za-z]+-[A-Za-z][A-Za-z0-9]*$' -and -not $calls.ContainsKey($nm)) { $calls[$nm] = "$($f.Name):$($c.Extent.StartLineNumber)" }
    }
}
# Командлеты и функции Windows (модули NetSecurity, ScheduledTasks, LocalAccounts, Appx, DISM, BitsTransfer… недоступны в pwsh на Linux)
$winOnly = @('Add-LocalGroupMember', 'Get-Acl', 'Get-CimInstance', 'Get-LocalGroup', 'Get-LocalGroupMember', 'Get-LocalUser', 'Get-Service', 'New-LocalUser', 'New-ScheduledTaskAction',
    'New-ScheduledTaskPrincipal', 'New-ScheduledTaskSettingsSet', 'New-ScheduledTaskTrigger', 'Register-ScheduledTask', 'Set-Acl', 'Set-Service', 'Start-ScheduledTask',
    'Start-Service', 'Stop-ScheduledTask', 'Stop-Service', 'Unregister-ScheduledTask')
$missing = @()
foreach ($nm in ($calls.Keys | Sort-Object)) {
    if ($defined.ContainsKey($nm)) { continue }
    if ($nm -in $winOnly -or (Get-Command -Name $nm -ErrorAction SilentlyContinue)) { continue }
    $missing += "$nm ($($calls[$nm]))"
}
if ($missing.Count -or $script:bad) { foreach ($m in $missing) { Write-Host -Object "FAIL не определена: $m" }; exit 1 }
Write-Host -Object "ok   $($defined.Count) функций определено, вызываемые функции проекта не потеряны ($($files.Count) файлов)"
