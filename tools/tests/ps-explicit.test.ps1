# Проверка, что PowerShell-скрипты вызывают команды явно (без запуска самих скриптов):
#  - нет псевдонимов (fl, ft, sc, curl, wget, %, ? …) ни в вызовах, ни в именах функций;
#  - у встроенных командлетов (модули Microsoft.PowerShell.*) все аргументы именованные (-Path, -ChildPath, -Object …);
#  - stderr внешней программы не перенаправляется напрямую (2>&1, 2>$null, *>$null): в PowerShell 5.1 при
#    $ErrorActionPreference = 'Stop' это исключение NativeCommandError; нужно Invoke-NativeText { … } (windows/Forge.ps1);
#  - Get-Variable с вычисляемым именем — только с -ErrorAction: [CmdletBinding()] добавляет параметры Verbose, Debug …
#    без переменных (так падала оценка места в Prepare-Env.ps1).
# Позиционные аргументы у собственных функций проекта (T, L, Install-Pkg …) разрешены: у них фиксированная сигнатура.
# Запуск (PowerShell 7 или 5.1): pwsh -NoProfile -File tools/tests/ps-explicit.test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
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
# stderr внешних программ и Get-Variable с вычисляемым именем
$projFuncs = @{}
foreach ($path in $asts.Keys) { foreach ($fd in $asts[$path].FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $projFuncs[$fd.Name] = $true } }
$nativeOk = 'Invoke-NativeText', 'Invoke-Logged', 'Invoke-LoggedInline'   # внутри них $ErrorActionPreference = 'Continue'
foreach ($path in $asts.Keys) {
    $name = Split-Path -Path $path -Leaf
    foreach ($c in $asts[$path].FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $cn = $c.GetCommandName(); $ln = $c.Extent.StartLineNumber
        if ($cn -eq 'Get-Variable') {
            $hasEa = @($c.CommandElements | Where-Object -FilterScript { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -like 'ErrorA*' }).Count
            $nm = $c.CommandElements | Where-Object -FilterScript { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq 'Name' } | Select-Object -First 1
            $nmIdx = [array]::IndexOf(@($c.CommandElements), $nm)
            $val = if ($nm -and $nm.Argument) { $nm.Argument } elseif ($nmIdx -ge 0 -and $nmIdx + 1 -lt $c.CommandElements.Count) { $c.CommandElements[$nmIdx + 1] } else { $null }
            if ($val -and $val -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -and -not $hasEa) { $fails.Add("${name}:$ln Get-Variable с вычисляемым именем без -ErrorAction") }
        }
        $errRedir = @($c.Redirections | Where-Object -FilterScript { "$($_.FromStream)" -in 'Error', 'All' })
        if (-not $errRedir.Count) { continue }
        $isNative = $false
        if ($c.InvocationOperator -ne 'Unknown' -and $c.CommandElements[0] -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { $isNative = $true }   # & $Exe …
        elseif ($cn -and -not $projFuncs.ContainsKey($cn)) {
            $cmd = Get-Command -Name $cn -ErrorAction SilentlyContinue | Select-Object -First 1
            $isNative = $cn -match '\.(exe|cmd|bat)$' -or -not $cmd -or $cmd.CommandType -eq 'Application'
        }
        if (-not $isNative) { continue }
        $p = $c.Parent; $fn = ''
        while ($p) { if ($p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { $fn = $p.Name; break }; $p = $p.Parent }
        if ($fn -notin $nativeOk) { $fails.Add("${name}:$ln stderr внешней программы $cn перенаправлен напрямую — нужно Invoke-NativeText") }
    }
}
if ($fails.Count) { $fails | Sort-Object -Unique | ForEach-Object -Process { Write-Host -Object "FAIL $_" }; exit 1 }
Write-Host -Object "ok   $($files.Count) файлов: псевдонимов, позиционных аргументов встроенных командлетов, прямого stderr внешних программ и Get-Variable без -ErrorAction нет"
