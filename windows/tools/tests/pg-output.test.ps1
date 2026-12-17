$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows/Tui.ps1'), [ref]$null, [ref]$null)
$want = 'ConvertFrom-PgCliXml', 'ConvertTo-PgPlainLines', 'Test-PgCliXmlLine'
foreach ($f in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in $want }, $true)) { . ([scriptblock]::Create($f.Extent.Text)) }
$bad = 0
function Assert-Eq([string]$Name, $Got, $Exp) {
    $g = @($Got) -join "`n"; $e = @($Exp) -join "`n"
    if ($g -ceq $e) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL $Name`n  got:  $($g -replace "`n", ' | ')`n  want: $($e -replace "`n", ' | ')"; $script:bad++ }
}
$esc = [char]27
$out = [char]0xFEFF + "[5/6] Python`r`n  $esc[32m[OK]$esc[0m done`r`n50%`r100%`r`n[x] Cannot convert value`r`n"
$xml = '#< CLIXML' + "`r`n" + '<Objs Version="1.1.0.1" xmlns="http://schemas.microsoft.com/powershell/2004/04"><Obj S="information" RefId="0"><ToString>[+] info line</ToString></Obj><S S="Error">boom &amp; fail_x000D__x000A_</S><S S="Error">second line_x000D__x000A_</S></Objs>'
Assert-Eq 'stdout: BOM, ANSI, CR-progress removed' (ConvertTo-PgPlainLines $out) @('[5/6] Python', '  [OK] done', '100%', '[x] Cannot convert value', '')
Assert-Eq 'CLIXML: only error records, decoded, info dropped' (ConvertTo-PgPlainLines $xml) @('boom & fail', 'second line')
Assert-Eq 'stdout followed by CLIXML in one stream' (@(ConvertTo-PgPlainLines ("a`r`n" + $xml)) | Where-Object -FilterScript { $_ }) @('a', 'boom & fail', 'second line')
Assert-Eq 'live view skips CLIXML lines' (@('#< CLIXML', '<Objs Version="1">', '[x] err') | Where-Object -FilterScript { -not (Test-PgCliXmlLine $_) }) @('[x] err')
$real = Join-Path -Path $root -ChildPath 'windows/Tui.ps1'
$txt = [IO.File]::ReadAllText($real)
Assert-Eq 'one .out per run, no per-phase files' ([bool]($txt -match 'menu-\$\(\$script:PgStamp\)\.out' -and $txt -notmatch 'PgOutFiles')) $true
if ($bad) { exit 1 }
