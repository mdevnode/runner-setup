$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Forge.ps1')
function Get-RepoPlatByProbe([string]$Server) { return '' }
$fail = 0
$lines = Get-Content -Path (Join-Path -Path $PSScriptRoot -ChildPath '..\..\..\linux\tools\tests\forge-parse.test.sh') -Encoding UTF8
foreach ($line in $lines) {
    if ($line -notmatch '^(ok|bad) ') { continue }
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
$gen = [System.Security.Cryptography.RSA]::Create(2048)
if ($gen.PSObject.Methods.Name -contains 'ExportRSAPrivateKey') {
    $enc = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false
    foreach ($fmt in 'pkcs1', 'pkcs8') {
        $der = $(if ($fmt -eq 'pkcs1') { $gen.ExportRSAPrivateKey() } else { $gen.ExportPkcs8PrivateKey() })
        $env:RUNNER_APP_ID = '12345'; $env:RUNNER_APP_KEY = "-----BEGIN KEY-----`n$([Convert]::ToBase64String($der))`n-----END KEY-----"
        $p = (Get-GhAppJwt).Split('.')
        $sg = $p[2].Replace('-', '+').Replace('_', '/'); while ($sg.Length % 4) { $sg += '=' }
        $ok = $gen.VerifyData($enc.GetBytes("$($p[0]).$($p[1])"), [Convert]::FromBase64String($sg), [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        if ($ok) { Write-Host -Object "ok   GitHub App: подпись JWT ($fmt)" } else { Write-Host -Object "FAIL GitHub App: подпись JWT ($fmt)"; $fail = 1 }
    }
    if ((Get-ForgeAuthKind 'github' 'https://github.com') -eq 'api') { Write-Host -Object 'ok   GitHub App: auth kind api' } else { Write-Host -Object 'FAIL GitHub App: auth kind'; $fail = 1 }
    Remove-Item -Path Env:\RUNNER_APP_ID, Env:\RUNNER_APP_KEY -ErrorAction SilentlyContinue
}
exit $fail
