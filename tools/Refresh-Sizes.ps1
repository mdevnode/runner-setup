<#
Обновление индекса размеров data\catalog\sizes.tsv БЕЗ скачивания пакетов (версия для Windows; то же делает tools/refresh-sizes.sh на Linux).
Читает data\catalog\size-sources.tsv: источники http, node, go, hashi, k8s, gradle, npm, pypi (источник apt на Windows пропускается — строка остаётся прежней).
Не получилось — остаётся прежняя строка. В конце печатает «updated=N kept=K total=M»; «error=nowrite» и код 3 — нет прав записи.
Запуск: powershell -NoProfile -File tools\Refresh-Sizes.ps1 [-Only КЛЮЧ]
#>
[CmdletBinding()]
param([string]$Only = '')
$ErrorActionPreference = 'Stop'
$cat = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data/catalog'
$src = Join-Path -Path $cat -ChildPath 'size-sources.tsv'; $out = Join-Path -Path $cat -ChildPath 'sizes.tsv'
$today = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd')
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { $null = $_ }
function Get-HeadSize([string]$Url) {   # байты (Content-Length после переадресаций) или $null
    try {
        $r = Invoke-WebRequest -Uri $Url -Method Head -UseBasicParsing -TimeoutSec 40
        $v = @($r.Headers['Content-Length'])[0]; if ($v) { return [long]$v }
    } catch { $null = $_ }
    return $null
}
function Get-Json([string]$Url) { Invoke-RestMethod -Uri $Url -UseBasicParsing -TimeoutSec 40 }
# Каждый источник выдаёт @{ Dl = байты; Inst = байты; Ver = версия } или $null
function Get-SizeFor([string]$Source, [string]$Os, [string]$Ref) {
    switch ($Source) {
        'http' { $t = [long]0; foreach ($u in ($Ref -split ' ')) { $b = Get-HeadSize $u; if ($null -eq $b) { return $null }; $t += $b }; return @{ Dl = $t } }
        'node' {
            $v = $null   # index.json — массив; Windows PowerShell 5.1 отдаёт его одним объектом, поэтому обходим оба уровня
            foreach ($e in @(Get-Json 'https://nodejs.org/dist/index.json')) { foreach ($x in @($e)) { if (-not $v -and ([string]$x.version).StartsWith("v$Ref.")) { $v = [string]$x.version } } }
            if (-not $v) { return $null }
            $f = if ($Os -eq 'windows') { "node-$v-win-x64.zip" } else { "node-$v-linux-x64.tar.xz" }
            $b = Get-HeadSize "https://nodejs.org/dist/$v/$f"; if ($null -eq $b) { return $null }; return @{ Dl = $b; Ver = $v.TrimStart('v') }
        }
        'go' {
            $t = if ($Os -eq 'windows') { 'windows-amd64' } else { 'linux-amd64' }
            $l = (Invoke-WebRequest -Uri 'https://proxy.golang.org/golang.org/toolchain/@v/list' -UseBasicParsing -TimeoutSec 40).Content -split "`n"
            $v = @($l | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { $_ -match "^v0\.0\.1-go$([regex]::Escape($Ref))(\.\d+)?\.$t$" } |
                ForEach-Object -Process { $_ -replace '^v0\.0\.1-go', '' -replace "\.$t$", '' } | Sort-Object -Property { [version]($_ + $(if ($_ -match '^\d+\.\d+$') { '.0' } else { '' })) })[-1]
            if (-not $v) { return $null }
            $b = Get-HeadSize "https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go$v.$t.zip"; if ($null -eq $b) { return $null }; return @{ Dl = $b; Ver = $v }
        }
        'hashi' {
            $j = Get-Json "https://releases.hashicorp.com/$Ref/index.json"
            $v = @($j.versions.PSObject.Properties.Name | Where-Object -FilterScript { $_ -match '^[0-9.]+$' } | Sort-Object -Property { [version]$_ })[-1]
            $b = Get-HeadSize "https://releases.hashicorp.com/$Ref/$v/${Ref}_${v}_${Os}_amd64.zip"; if ($null -eq $b) { return $null }; return @{ Dl = $b; Ver = $v }
        }
        'k8s' {
            $v = (Invoke-WebRequest -Uri 'https://dl.k8s.io/release/stable.txt' -UseBasicParsing -TimeoutSec 40).Content.Trim()
            $o = if ($Os -eq 'windows') { "windows/amd64/$Ref.exe" } else { "linux/amd64/$Ref" }
            $b = Get-HeadSize "https://dl.k8s.io/release/$v/bin/$o"; if ($null -eq $b) { return $null }; return @{ Dl = $b; Ver = $v.TrimStart('v') }
        }
        'gradle' {
            $v = (Get-Json 'https://services.gradle.org/versions/current').version
            $b = Get-HeadSize "https://services.gradle.org/distributions/gradle-$v-bin.zip"; if ($null -eq $b) { return $null }; return @{ Dl = $b; Ver = $v }
        }
        'npm' { $j = Get-Json "https://registry.npmjs.org/$Ref/latest"; return @{ Dl = (Get-HeadSize $j.dist.tarball); Inst = $j.dist.unpackedSize; Ver = $j.version } }
        'pypi' {
            $j = Get-Json "https://pypi.org/pypi/$Ref/json"
            $f = @($j.urls | Where-Object -FilterScript { $_.packagetype -eq 'bdist_wheel' }) + @($j.urls) | Select-Object -First 1
            return @{ Dl = $f.size; Ver = $j.info.version }
        }
        default { return $null }   # apt и неизвестные — не заполняются
    }
}
function ConvertTo-Mb($Bytes) { if (-not $Bytes -or $Bytes -le 0) { return '-' }; return [string][long][Math]::Ceiling($Bytes / 1KB) }
if (-not (Test-Path -LiteralPath $src)) { Write-Output -InputObject 'error=nosources'; exit 2 }
$old = @{}; $est = New-Object -TypeName System.Collections.Generic.List[string]
if (Test-Path -LiteralPath $out) {
    foreach ($l in [IO.File]::ReadAllLines($out)) { if ($l.Trim() -and -not $l.TrimStart().StartsWith('#')) { $p = $l -split "`t"; if ($p[3] -eq '-') { $est.Add($l); continue }; $old["$($p[0])|$($p[2])"] = @($old["$($p[0])|$($p[2])"]) + , $l } }
}
try { $t = [IO.File]::OpenWrite($out); $t.Close() } catch { Write-Output -InputObject 'error=nowrite'; exit 3 }
$head = @(([IO.File]::ReadAllLines($out)) | Where-Object -FilterScript { $_.StartsWith('#') })
$rows = New-Object -TypeName System.Collections.Generic.List[string]
$upd = 0; $kept = 0; $all = 0
foreach ($l in [IO.File]::ReadAllLines($src)) {
    if (-not $l.Trim() -or $l.TrimStart().StartsWith('#')) { continue }
    $p = $l -split "`t"; $key, $ver, $os, $source, $ref = $p[0], $p[1], $p[2], $p[3], $p[4]; $all++
    $oldRow = @($old["$key|$os"] | Where-Object -FilterScript { $_ -and ($ver -eq '-' -or ($_ -split "`t")[1] -eq $ver) }) | Select-Object -First 1
    $r = $null
    if (-not $Only -or $key -eq $Only) { try { $r = Get-SizeFor $source $os $ref } catch { $r = $null } }
    if ($r -and ($r.Dl -or $r.Inst)) {
        $v = $ver
        $ins = ConvertTo-Mb $r.Inst
        if ($ins -eq '-' -and $oldRow) { $oc = $oldRow -split "`t"; if ($oc.Count -ge 6 -and $oc[5] -match '^\d+$') { $ins = $oc[5] } }   # распакованный размер считает refresh-sizes.sh (нужен python3) — здесь прежний не затираем
        $rows.Add("$key`t$v`t$os`t$source`t$(ConvertTo-Mb $r.Dl)`t$ins`t$today"); $upd++
    } else {
        $kept++
        if ($oldRow) { $rows.Add($oldRow) } else { $rows.Add("$key`t$ver`t$os`t$source`t-`t-`t$today") }
    }
}
$all_lines = @($head) + @($rows) + @($est)
[IO.File]::WriteAllText($out, (($all_lines -join "`n") + "`n"), (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
$have = @{}; foreach ($r in $rows) { $c = $r -split "`t"; if ($c.Count -ge 6 -and ($c[4] -ne '-' -or $c[5] -ne '-')) { $have[$c[0]] = $true } }
$pk = Join-Path -Path (Split-Path -Path $src -Parent) -ChildPath 'packages.tsv'
$miss = 0
if (Test-Path -LiteralPath $pk) { foreach ($l in [IO.File]::ReadAllLines($pk)) { if (-not $l.Trim() -or $l.StartsWith('#') -or $l.StartsWith('runner-')) { continue }; if (-not $have[($l -split "`t")[0]]) { $miss++ } } }
Write-Output -InputObject "updated=$upd kept=$kept total=$all missing=$miss"
