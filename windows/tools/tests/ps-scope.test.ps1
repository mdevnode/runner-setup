$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
$winDir = Join-Path -Path $root -ChildPath 'windows'
$asts = @{}
function Get-FileAst([string]$Name) {
    if (-not $asts.ContainsKey($Name)) {
        $tk = $null; $er = $null
        $asts[$Name] = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $winDir -ChildPath $Name), [ref]$tk, [ref]$er)
    }
    return $asts[$Name]
}
function Test-InFunction($Node) {
    for ($p = $Node.Parent; $p; $p = $p.Parent) { if ($p -is [System.Management.Automation.Language.FunctionDefinitionAst]) { return $true } }
    return $false
}
function Get-DotSourced([string]$Name, [hashtable]$Seen) {
    if ($Seen.ContainsKey($Name)) { return }
    $Seen[$Name] = $true
    $ast = Get-FileAst $Name
    foreach ($c in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] -and $x.InvocationOperator -eq 'Dot' }, $true)) {
        if (Test-InFunction $c) { continue }
        $m = [regex]::Match($c.CommandElements[0].Extent.Text, '[\\'']([\w-]+\.ps1)')
        if ($m.Success -and (Test-Path -LiteralPath (Join-Path -Path $winDir -ChildPath $m.Groups[1].Value))) { Get-DotSourced $m.Groups[1].Value $Seen }
    }
}
function Get-VarName($Node) {
    if ($Node -is [System.Management.Automation.Language.VariableExpressionAst]) {
        $vp = $Node.VariablePath
        if (-not ($vp.IsUnqualified -or $vp.IsScript -or $vp.IsLocal)) { return '' }
        return ($vp.UserPath -replace '^\w+:', '')
    }
    return ''
}
$okRhs = '^(\$\w+\s*=\s*)*(\$(true|false)|\[(bool|switch)\].*)$'
$fails = New-Object -TypeName System.Collections.Generic.List[string]
$checked = 0
foreach ($f in (Get-ChildItem -LiteralPath $winDir -Filter '*.ps1' -File)) {
    $ast = Get-FileAst $f.Name
    if (-not $ast.ParamBlock) { continue }
    $sw = @{}
    foreach ($p in $ast.ParamBlock.Parameters) {
        if ($p.StaticType -in [switch], [bool]) { $sw[$p.Name.VariablePath.UserPath.ToLowerInvariant()] = $p.Name.VariablePath.UserPath }
    }
    if (-not $sw.Count) { continue }
    $checked++
    $seen = @{}; Get-DotSourced $f.Name $seen
    foreach ($src in $seen.Keys) {
        $sa = Get-FileAst $src
        foreach ($a in $sa.FindAll({ param($x) $x -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
            if (Test-InFunction $a) { continue }
            $n = Get-VarName $a.Left
            if (-not $n -or -not $sw.ContainsKey($n.ToLowerInvariant())) { continue }
            if ($a.Right.Extent.Text.Trim() -match $okRhs) { continue }
            $fails.Add("$($f.Name): `$$n — [switch]-параметр, а $($src):$($a.Extent.StartLineNumber) присваивает ему «$($a.Right.Extent.Text.Trim())» (Cannot convert value ""System.String"" to type ""System.Management.Automation.SwitchParameter"")")
        }
        foreach ($e in $sa.FindAll({ param($x) $x -is [System.Management.Automation.Language.ForEachStatementAst] }, $true)) {
            if (Test-InFunction $e) { continue }
            $n = Get-VarName $e.Variable
            if ($n -and $sw.ContainsKey($n.ToLowerInvariant())) { $fails.Add("$($f.Name): `$$n — [switch]-параметр, а $($src):$($e.Extent.StartLineNumber) использует его как переменную цикла foreach") }
        }
    }
}
if ($fails.Count) { foreach ($m in $fails) { Write-Host -Object "FAIL $m" }; exit 1 }
Write-Host -Object "ok   $checked скриптов с [switch]-параметрами: на уровне скрипта (и в подключённых через точку файлах) им не присваиваются строки"
