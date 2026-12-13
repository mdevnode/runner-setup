# Проверка разбора ссылок (windows/Forge.ps1) на тех же случаях, что tools/tests/forge-parse.test.sh: pwsh -NoProfile -File tools/tests/forge-parse.test.ps1
# Сеть не нужна: для «безликих» адресов площадка задаётся явно. Случаи читаются из tools/tests/forge-parse.test.sh (строки ok/bad).
$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\windows\Forge.ps1')
function Get-RepoPlatByProbe([string]$Server) { return '' }   # без сети
$fail = 0
$lines = Get-Content -Path (Join-Path -Path $PSScriptRoot -ChildPath 'forge-parse.test.sh') -Encoding UTF8
foreach ($line in $lines) {
    if ($line -notmatch '^(ok|bad) ') { continue }
    # разбор строки как в bash: слова через пробелы, '' — пустое значение, 'a b' — в кавычках
    $words = @([regex]::Matches($line, "'[^']*'|\S+") | ForEach-Object -Process { $v = $_.Value; if ($v.StartsWith("'")) { $v.Trim("'") } else { $v } })
    $kind = $words[0]; $a = @($words | Select-Object -Skip 1) + @('', '', '', '', '', '', '', '', '')
    if ($kind -eq 'bad') {
        $r = ConvertFrom-RepoRef $a[0] $a[1]
        if ($r.Ok) { Write-Host -Object "FAIL $($a[0]) (ожидалась ошибка)"; $fail = 1 } else { Write-Host -Object "ok   $($a[0]) -> $($r.Err)" }
        continue
    }
    $r = ConvertFrom-RepoRef $a[0] $a[1] $a[8]
    $wantKind = $(if ($a[6]) { $a[6] } else { 'repo' })
    $got = "$($r.Plat)|$($r.Server)|$($r.Path)|$($r.Name)|$($r.Kind)"
    if ($r.Ok -and $got -ceq "$($a[2])|$($a[3])|$($a[4])|$($a[5])|$wantKind" -and (-not $a[7] -or $r.Url -ceq $a[7])) { Write-Host -Object "ok   $($a[0])" }
    else { Write-Host -Object "FAIL $($a[0]) -> $got|$($r.Url) $($r.Err)"; $fail = 1 }
}
exit $fail
