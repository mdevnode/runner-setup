# Проверка, что PowerShell-скрипты вызывают команды явно (без запуска самих скриптов):
#  - нет псевдонимов (fl, ft, sc, curl, wget, %, ? …) ни в вызовах, ни в именах функций;
#  - у встроенных командлетов (модули Microsoft.PowerShell.*) все аргументы именованные (-Path, -ChildPath, -Object …).
# Позиционные аргументы у собственных функций проекта (T, L, Install-Pkg …) разрешены: у них фиксированная сигнатура.
# Запуск (PowerShell 7 или 5.1): pwsh -NoProfile -File tests/ps-explicit.test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Path $PSScriptRoot -Parent
$files = Get-ChildItem -Path $root -Recurse -Filter '*.ps1' | Where-Object -FilterScript { $_.FullName -notmatch '[\\/]\.git[\\/]' }
# Псевдонимы Windows PowerShell 5.1, которых нет в pwsh на Linux
$winAliases = 'ac', 'cat', 'clear', 'cp', 'cpp', 'curl', 'diff', 'echo', 'kill', 'ls', 'man', 'mount', 'mv', 'ps', 'rm', 'rmdir',
    'sc', 'sleep', 'sort', 'start', 'tee', 'type', 'wget', 'write'
$Lang = [System.Management.Automation.Language.Parser]
$fails = New-Object -TypeName System.Collections.Generic.List[string]
$asts = @{}
foreach ($f in $files) {
    $tokens = $null; $errors = $null
    $asts[$f.FullName] = $Lang::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    foreach ($e in $errors) { $fails.Add("$($f.Name):$($e.Extent.StartLineNumber) синтаксис: $($e.Message)") }
}
function Test-IsAlias([string]$Name) {
    return [bool](Get-Alias -Name $Name -ErrorAction SilentlyContinue) -or ($winAliases -contains $Name.ToLower())
}
foreach ($path in $asts.Keys) {
    $name = Split-Path -Path $path -Leaf
    foreach ($fd in $asts[$path].FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
        if (Test-IsAlias $fd.Name) { $fails.Add("${name}:$($fd.Extent.StartLineNumber) функция $($fd.Name) совпадает с псевдонимом (псевдоним сильнее функции)") }
    }
    foreach ($c in $asts[$path].FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $cn = $c.GetCommandName(); if (-not $cn) { continue }
        $ln = $c.Extent.StartLineNumber
        if (Test-IsAlias $cn) { $fails.Add("${name}:$ln псевдоним $cn"); continue }
        $cmd = Get-Command -Name $cn -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cmd -or "$($cmd.ModuleName)" -notlike 'Microsoft.PowerShell.*') { continue }
        $bind = [System.Management.Automation.Language.StaticParameterBinder]::BindCommand($c, $true)
        $namedArgs = @($c.CommandElements | Where-Object -FilterScript { $_ -is [System.Management.Automation.Language.CommandParameterAst] })
        foreach ($k in $bind.BoundParameters.Keys) {
            $v = $bind.BoundParameters[$k].Value
            if ($v -is [System.Management.Automation.Language.CommandParameterAst]) { continue }
            $i = [array]::IndexOf(@($c.CommandElements), $v)
            $prev = if ($i -gt 0) { $c.CommandElements[$i - 1] } else { $null }
            $isNamed = ($namedArgs | Where-Object -FilterScript { $_.Argument -eq $v }) -or
                ($prev -is [System.Management.Automation.Language.CommandParameterAst] -and -not $prev.Argument -and
                 ($bind.BoundParameters[$k].Parameter.Name -like "$($prev.ParameterName)*" -or $bind.BoundParameters[$k].Parameter.Aliases -contains $prev.ParameterName))
            if (-not $isNamed) { $fails.Add("${name}:$ln $cn — позиционный аргумент, нужен -$k") }
        }
    }
}
if ($fails.Count) { $fails | ForEach-Object -Process { Write-Host -Object "FAIL $_" }; exit 1 }
Write-Host -Object "ok   $($files.Count) файлов: псевдонимов и позиционных аргументов встроенных командлетов нет"
