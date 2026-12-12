# Локальная папка пакетов Windows (подключается из Common.ps1): установщики winget, choco и scoop с меткой «чем поставлено».
#   -SavePackages  после успешной установки скачать установщик пакета в папку и дописать строку в index.tsv
#   -Offline       не ходить в сеть: ставить только из папки (хеш из index.tsv сверяется); нет файла — следующий способ шага или отказ
#   -Store ПАПКА   своя папка (общая для машины, флешка, сетевой диск); по умолчанию %LOCALAPPDATA%\runner-setup\packages пользователя
# Раскладка: <папка>\<способ>\<id>\<версия>\файлы; index.tsv: способ id версия файл(относительный) sha256 байты дата (UTC).
# Способ (winget | choco | scoop), id пакета и версия записываются у каждого сохранённого пакета.
# Установка из файла без сети НЕ проверена на реальном хосте (в облачной среде нет Windows): первая проверка — на машине владельца.
$script:StoreDir = ''
$script:SavePkgs = $false
$script:OfflineMode = $false

function Get-StoreRoot {
    if ($script:StoreDir) { return $script:StoreDir }
    $base = $(if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'runner-setup-local' })
    return (Join-Path -Path $base -ChildPath 'runner-setup\packages')
}
function Get-StoreIndexRows {
    $ix = Join-Path -Path (Get-StoreRoot) -ChildPath 'index.tsv'
    if (-not (Test-Path -LiteralPath $ix)) { return }
    foreach ($l in [System.IO.File]::ReadAllLines($ix)) { if ($l.Trim() -and -not $l.StartsWith('#')) { , @($l -split "`t") } }
}
# Последняя запись пакета (способ + id): массив полей или $null
function Get-StoreEntry([string]$Installer, [string]$Id) {
    $hit = $null
    foreach ($r in (Get-StoreIndexRows)) { if ($r.Count -ge 7 -and $r[0] -eq $Installer -and $r[1] -ceq $Id) { $hit = $r } }
    return $hit
}
function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
# Добавляет файлы (абсолютные пути внутри папки пакета) в index.tsv
function Add-StoreIndex([string]$Installer, [string]$Id, [string]$Version, [string[]]$Files) {
    $root = Get-StoreRoot
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    $ix = Join-Path -Path $root -ChildPath 'index.tsv'
    foreach ($f in $Files) {
        $rel = $f.Substring($root.TrimEnd('\', '/').Length).TrimStart('\', '/') -replace '\\', '/'
        $line = (@($Installer, $Id, $Version, $rel, (Get-FileSha256 -Path $f), ([string](Get-Item -LiteralPath $f).Length), (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd'))) -join "`t"
        Add-Content -LiteralPath $ix -Value $line -Encoding UTF8
    }
}
# Файлы пакета из папки с проверкой хеша: массив путей; пусто — записи нет, файла нет или хеш не совпал (сообщение выведено)
function Get-StoreFiles([string]$Installer, [string]$Id) {
    $root = Get-StoreRoot
    $last = Get-StoreEntry -Installer $Installer -Id $Id
    if (-not $last) { return @() }
    $ver = $last[2]; $out = @()
    foreach ($r in (Get-StoreIndexRows)) {
        if ($r.Count -lt 7 -or $r[0] -ne $Installer -or $r[1] -cne $Id -or $r[2] -ne $ver) { continue }
        $p = Join-Path -Path $root -ChildPath ($r[3] -replace '/', '\')
        if (-not (Test-Path -LiteralPath $p)) { Write-Warn (T env.offline_missing "$Id ($Installer)" $root); return @() }
        if ((Get-FileSha256 -Path $p) -ne $r[4].ToLowerInvariant()) { Write-Warn (T env.store_bad_hash $p); return @() }
        $out += $p
    }
    return $out
}

# Разбор манифеста winget (.yaml рядом с установщиком): тип, тихие ключи, версия. Простой разбор строк, не полный YAML.
function Read-WingetYaml([string]$Path) {
    $o = @{ Type = ''; Silent = ''; Progress = ''; Version = '' }
    foreach ($l in [System.IO.File]::ReadAllLines($Path)) {
        $t = $l.Trim()
        if ($t -match '^(?:-\s*)?InstallerType:\s*(\S+)' -and -not $o.Type) { $o.Type = $Matches[1].Trim("'", '"') }
        elseif ($t -match '^Silent:\s*(.+)$' -and -not $o.Silent) { $o.Silent = $Matches[1].Trim().Trim("'", '"') }
        elseif ($t -match '^SilentWithProgress:\s*(.+)$' -and -not $o.Progress) { $o.Progress = $Matches[1].Trim().Trim("'", '"') }
        elseif ($t -match '^PackageVersion:\s*(.+)$' -and -not $o.Version) { $o.Version = $Matches[1].Trim().Trim("'", '"') }
    }
    return $o
}
# Команда тихой установки из файла: @{ Exe; Args } или $null (zip, portable и т. п. из папки не ставятся)
function Get-FileInstallCommand([string]$File, [string]$Type, [string]$Silent, [string]$Override = '') {
    $ext = [System.IO.Path]::GetExtension($File).ToLowerInvariant()
    if ($Type -eq 'msi' -or $ext -eq '.msi') {
        $a = $(if ($Override) { $Override } else { $Silent })
        $argv = @('/i', $File) + $(if ($a) { @($a -split ' ') } else { @('/qn', '/norestart') })
        return @{ Exe = 'msiexec.exe'; Args = $argv }
    }
    if ($ext -eq '.msix' -or $ext -eq '.appx' -or $ext -eq '.msixbundle' -or $ext -eq '.appxbundle') {
        return @{ Exe = 'powershell.exe'; Args = @('-NoProfile', '-NonInteractive', '-Command', "Add-AppxPackage -Path '$($File -replace "'", "''")'") }
    }
    if ($ext -ne '.exe') { return $null }
    $a = $(if ($Override) { $Override } elseif ($Silent) { $Silent } else {
        switch ($Type) {
            'nullsoft' { '/S' }
            'inno' { '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' }
            'burn' { '/quiet /norestart' }
            'wix' { '/quiet /norestart' }
            default { '' }
        } })
    if (-not $a) { return $null }
    return @{ Exe = $File; Args = @($a -split ' ') }
}

# Установка winget-пакета из папки (офлайн). $true — поставлено.
function Install-FromStoreWinget([string]$Id, [string]$Override) {
    $files = @(Get-StoreFiles -Installer 'winget' -Id $Id)
    if (-not $files.Count) { Write-Warn (T env.offline_missing "$Id (winget)" (Get-StoreRoot)); return $false }
    $yaml = @($files | Where-Object -FilterScript { $_ -like '*.yaml' } | Select-Object -First 1)
    $inst = @($files | Where-Object -FilterScript { $_ -notlike '*.yaml' } | Sort-Object -Property { (Get-Item -LiteralPath $_).Length } -Descending | Select-Object -First 1)
    if (-not $inst.Count) { Write-Warn (T env.offline_missing "$Id (winget)" (Get-StoreRoot)); return $false }
    $y = $(if ($yaml.Count) { Read-WingetYaml -Path $yaml[0] } else { @{ Type = ''; Silent = ''; Progress = ''; Version = '' } })
    $silent = $(if ($y.Silent) { $y.Silent } else { $y.Progress })
    $cmd = Get-FileInstallCommand -File $inst[0] -Type $y.Type -Silent $silent -Override $Override
    if (-not $cmd) { Write-Warn (T env.offline_unsupported $Id $y.Type); return $false }
    Write-Step (T env.installing "$Id (winget, $(T env.from_store))")
    $res = Invoke-Logged $cmd.Exe $cmd.Args
    $ok = @(0, 1641, 3010) -contains $res.Code
    Write-CmdResult $(if ($ok) { 'ok' } else { 'fail' }) $res
    if ($ok) { Add-ManifestEntry 'pkg' $Id }
    return $ok
}
function Install-FromStoreChoco([string]$Id) {
    $files = @(Get-StoreFiles -Installer 'choco' -Id $Id)
    if (-not $files.Count) { Write-Warn (T env.offline_missing "$Id (choco)" (Get-StoreRoot)); return $false }
    if (-not (Get-Command -Name choco -ErrorAction SilentlyContinue)) { Write-Warn (T env.offline_no_tool 'choco'); return $false }   # офлайн Chocolatey не скачивается
    Write-Step (T env.installing "$Id (choco, $(T env.from_store))")
    # источник — папка с .nupkg; зависимости пакета из папки не берутся (--ignore-dependencies): их надо сохранить отдельно
    $res = Invoke-Logged 'choco' @('install', $Id, '--yes', '--no-progress', '--source', (Split-Path -Path $files[0] -Parent), '--ignore-dependencies')
    $ok = @(0, 1641, 3010) -contains $res.Code
    Write-CmdResult $(if ($ok) { 'ok' } else { 'fail' }) $res
    if ($res.Code -eq 0) { Add-ManifestEntry 'pkg' $Id 'choco' }
    return $ok
}
function Get-ScoopCacheDir {
    $c = $env:SCOOP_CACHE
    if (-not $c) { $h = $(if ($env:SCOOP) { $env:SCOOP } else { Join-Path -Path $env:USERPROFILE -ChildPath 'scoop' }); $c = Join-Path -Path $h -ChildPath 'cache' }
    return $c
}
function Install-FromStoreScoop([string]$Id) {
    $files = @(Get-StoreFiles -Installer 'scoop' -Id $Id)
    if (-not $files.Count -or -not (Get-Command -Name scoop -ErrorAction SilentlyContinue)) { Write-Warn (T env.offline_missing "$Id (scoop)" (Get-StoreRoot)); return $false }
    $cd = Get-ScoopCacheDir
    New-Item -ItemType Directory -Path $cd -Force | Out-Null
    foreach ($f in $files) { Copy-Item -LiteralPath $f -Destination $cd -Force }   # scoop берёт файл из кэша по имени и хешу, без скачивания
    Write-Step (T env.installing "$Id (scoop, $(T env.from_store))")
    $res = Invoke-Logged 'scoop' @('install', $Id)
    $ok = ($res.Code -eq 0); Write-CmdResult $(if ($ok) { 'ok' } else { 'fail' }) $res
    if ($ok) { Add-ManifestEntry 'pkg' $Id 'scoop' }
    return $ok
}

# Сохранение (онлайн, после успешной установки): $true — сохранено. Ошибка не мешает установке.
function Save-PackageToStore([string]$Installer, [string]$Id) {
    if (-not $script:SavePkgs) { return $false }
    $root = Get-StoreRoot
    $tmp = Join-Path -Path $root -ChildPath ('.tmp-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $ver = ''; $files = @()
        switch ($Installer) {
            'winget' {
                $a = @('download', '--id', $Id, '--exact', '--download-directory', $tmp) + (Get-WingetCommonArgs) + @('--accept-package-agreements')
                $r = Invoke-Logged 'winget' $a
                if ($r.Code -ne 0) { Write-Warn (T env.store_save_failed $Id); return $false }
                $y = @(Get-ChildItem -LiteralPath $tmp -Filter '*.yaml' -File | Select-Object -First 1)
                if ($y.Count) { $ver = (Read-WingetYaml -Path $y[0].FullName).Version }
            }
            'choco' {
                # choco download — платная функция Chocolatey for Business: берём .nupkg с репозитория напрямую
                $u = "https://community.chocolatey.org/api/v2/package/$Id"
                $resp = Invoke-WebRequest -Uri $u -OutFile (Join-Path -Path $tmp -ChildPath 'pkg.nupkg') -PassThru -UseBasicParsing
                $nm = [System.IO.Path]::GetFileName($resp.BaseResponse.ResponseUri.AbsolutePath)   # id.версия.nupkg
                if (-not $nm -or $nm -eq 'pkg.nupkg') { $nm = "$Id.nupkg" }
                Move-Item -LiteralPath (Join-Path -Path $tmp -ChildPath 'pkg.nupkg') -Destination (Join-Path -Path $tmp -ChildPath $nm) -Force
                if ($nm -match ('^' + [regex]::Escape($Id) + '\.(\d.*)\.nupkg$')) { $ver = $Matches[1] }
            }
            'scoop' {
                $r = Invoke-Logged 'scoop' @('download', $Id)
                if ($r.Code -ne 0) { Write-Warn (T env.store_save_failed $Id); return $false }
                $cd = Get-ScoopCacheDir
                foreach ($f in @(Get-ChildItem -LiteralPath $cd -File -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.Name -like "$Id#*" })) {   # имя: приложение#версия#хеш-ссылки.расш
                    Copy-Item -LiteralPath $f.FullName -Destination $tmp -Force
                    if (-not $ver) { $ver = ($f.Name -split '#')[1] }
                }
            }
        }
        $got = @(Get-ChildItem -LiteralPath $tmp -File)
        if (-not $got.Count) { Write-Warn (T env.store_save_failed $Id); return $false }
        if (-not $ver) { $ver = 'unknown' }
        $safeId = $Id -replace '[\\/:*?"<>|]', '_'
        $dest = Join-Path -Path $root -ChildPath "$Installer\$safeId\$ver"
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        $moved = @()
        foreach ($f in $got) { Move-Item -LiteralPath $f.FullName -Destination $dest -Force; $moved += (Join-Path -Path $dest -ChildPath $f.Name) }
        Add-StoreIndex -Installer $Installer -Id $Id -Version $ver -Files $moved
        Write-Step (T env.store_saved "$dest")
        return $true
    } catch {
        Write-Warn (T env.store_save_failed "$Id ($($_.Exception.Message))"); return $false
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Самая новая версия пакета из index.tsv: $Prefix или $Prefix.* (офлайн-замена индексов nodejs.org и go.dev); '' — нет
function Resolve-StoreVersion([string]$Installer, [string]$Id, [string]$Prefix) {
    $best = ''; $bestKey = $null
    foreach ($r in (Get-StoreIndexRows)) {
        if ($r.Count -lt 7 -or $r[0] -ne $Installer -or $r[1] -cne $Id) { continue }
        $v = $r[2]
        if ($v -ne $Prefix -and -not $v.StartsWith("$Prefix.")) { continue }
        $k = [version]($v -replace '^(\d+(?:\.\d+){0,3}).*$', '$1' -replace '^(\d+)$', '$1.0')
        if ($null -eq $bestKey -or $k -gt $bestKey) { $best = $v; $bestKey = $k }
    }
    return $best
}
# Архив (zip Node.js, Go) из папки: путь к файлу с проверенным хешем или '' (сообщение выведено)
function Get-ArchiveFromStore([string]$Id, [string]$Version) {
    $root = Get-StoreRoot
    foreach ($r in (Get-StoreIndexRows)) {
        if ($r.Count -lt 7 -or $r[0] -ne 'archive' -or $r[1] -cne $Id -or $r[2] -ne $Version) { continue }
        $p = Join-Path -Path $root -ChildPath ($r[3] -replace '/', '\')
        if (-not (Test-Path -LiteralPath $p)) { Write-Warn (T env.offline_missing "$Id $Version" $root); return '' }
        if ((Get-FileSha256 -Path $p) -ne $r[4].ToLowerInvariant()) { Write-Warn (T env.store_bad_hash $p); return '' }
        return $p
    }
    Write-Warn (T env.offline_missing "$Id $Version" $root)
    return ''
}
# Сохранить скачанный и проверенный архив в папку (только с -SavePackages)
function Save-ArchiveToStore([string]$Id, [string]$Version, [string]$Zip) {
    if (-not $script:SavePkgs) { return }
    $dest = Join-Path -Path (Get-StoreRoot) -ChildPath "archive\$Id\$Version"
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -LiteralPath $Zip -Destination $dest -Force
    Add-StoreIndex -Installer 'archive' -Id $Id -Version $Version -Files @((Join-Path -Path $dest -ChildPath (Split-Path -Path $Zip -Leaf)))
    Write-Step (T env.store_saved "$dest")
}
# Удалить из кэша инструментов старые патчи линии ($Line: 22 → 22.*, 1.26 → 1.26.*), кроме новой версии; зовётся только после успешной установки новой
function Remove-OldPatches([string]$Cache, [string]$Tool, [string]$New, [string]$Line) {
    $td = Join-Path -Path $Cache -ChildPath $Tool
    if (-not (Test-Path -LiteralPath $td)) { return }
    foreach ($d in @(Get-ChildItem -LiteralPath $td -Directory)) {
        $v = $d.Name
        if ($v -eq $New -or ($v -ne $Line -and -not $v.StartsWith("$Line."))) { continue }
        if (-not (@(Get-ChildItem -LiteralPath $d.FullName -Filter '*.complete' -File -ErrorAction SilentlyContinue).Count)) { continue }
        Remove-Item -LiteralPath $d.FullName -Recurse -Force
        Write-Step (T env.patch_removed $Tool $v $New)
    }
}
