# Детектор стека репозитория (Windows): по ссылке находит, какие инструменты нужны проекту (манифесты и файлы CI). Подключается из Common.ps1.
# Те же шаги, правила и кеш, что в linux/detect.sh; подробности и решения владельца — data\docs\installer-flow.md, правила — data\catalog\detect.tsv.
# Отдельного запуска без меню нет (для тестов — tools\tests\detect.test.ps1).
#
#   Invoke-RepoDetect -Url ССЫЛКА            → объект: Repo, Visibility, Stacks (Key, Versions, Default, Source), Unknown, Error, Cached, Offline (то же, что JSON в Linux)
#   Get-DetectReport -Result ОБЪЕКТ [-Count] → одна строка для пользователя («проиндексировано, выбрано X …» или причина неудачи)
#   Set-DetectedSelection -Result ОБЪЕКТ     → заменяет выбор меню ($script:Sel, VerSel, VerDef) найденным; возвращает число отмеченных пунктов
#   Invoke-DetectApply -Url ССЫЛКА [-Token Т] → всё вместе для меню: $script:DtMsg; выбор меняется только при успехе
#
# Токен читается только из $env:RUNNER_API_TOKEN (Invoke-DetectApply кладёт его туда на время вызова): в ссылку и командную строку он не попадает,
# уходит в git через GIT_CONFIG_* процесса git (заголовок Authorization только для сервера репозитория), в логи, результат и кеш не пишется.
# Публичный репозиторий читается без токена: токен отправляется, только если без него доступа нет.
# Для тестов: $env:RS_DETECT_CACHE (каталог кеша), $env:DETECT_TIMEOUT (секунды, 60), $env:DETECT_MAX_FILES (50), $env:DETECT_MAX_BYTES (1 МБ).

if (-not (Get-Command -Name T -CommandType Function -ErrorAction SilentlyContinue)) { . (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1') }

$script:DetectVer = 1                                             # растёт при изменении логики (входит в версию правил)
$script:DetectRoot = Split-Path -Path $PSScriptRoot -Parent
$script:DetectTtlOffline = 30 * 86400                             # без сети кеш годен 30 дней
$script:DetectPurgeDays = 90                                      # записи старше 90 дней удаляются
$script:DtMsg = ''
$script:DetDeadline = [DateTime]::UtcNow

function Get-DetectCacheDir {
    if ($env:RS_DETECT_CACHE) { return $env:RS_DETECT_CACHE }
    return (Join-Path -Path $env:ProgramData -ChildPath 'runner-setup\cache\detect')
}
function Get-DetectHash([string]$Text, [int]$Length) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $h = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))) -replace '-', '').ToLowerInvariant() } finally { $sha.Dispose() }
    return $h.Substring(0, $Length)
}
function Read-DetectTsv([string]$Name) {   # строки таблицы без комментариев и пустых: каждая — массив полей
    $f = Join-Path -Path (Join-Path -Path $script:DetectRoot -ChildPath 'data\catalog') -ChildPath $Name
    foreach ($l in (Get-Content -LiteralPath $f -Encoding UTF8)) { if ($l -and -not $l.StartsWith('#')) { , @($l -split "`t") } }
}
# Нормализованная ссылка: сервер (строчными) + путь без «.git» и «/» в конце, без схемы и логина: github.com/owner/name
function Get-DetectNormUrl([string]$Url) {
    $m = [regex]::Match($Url, '^[A-Za-z][A-Za-z0-9+.-]*://([^/@]+@)?([^/]+)(/.*)?$')
    if (-not $m.Success) { return $Url }
    $p = $m.Groups[3].Value.TrimEnd('/'); if ($p.EndsWith('.git')) { $p = $p.Substring(0, $p.Length - 4) }
    return ($m.Groups[2].Value.ToLowerInvariant() + $p)
}
# Версия правил: хеш detect.tsv, stacks.tsv, versions.tsv и номера логики — правила изменились, запись кеша недействительна
function Get-DetectRulesVer {
    $t = ''
    foreach ($n in 'detect.tsv', 'stacks.tsv', 'versions.tsv') { $t += [System.IO.File]::ReadAllText((Join-Path -Path (Join-Path -Path $script:DetectRoot -ChildPath 'data\catalog') -ChildPath $n)) -replace "`r`n", "`n" }
    return (Get-DetectHash ($t + "v$($script:DetectVer)`n") 16)
}

# ── git: токен только через окружение дочернего процесса, не в аргументах ──
function ConvertTo-DetectArg([string]$a) { if ($a -match '[\s"]' -or $a -eq '') { return ('"' + $a.Replace('"', '\"') + '"') }; return $a }
# Код ошибки по тексту git: access | network | nofilter | fetch
# Последняя непустая строка вывода git без токенов (для сообщения об ошибке: что именно ответил сервер)
$script:DetectDetail = ''
function Get-DetectDetail([string]$Text) {
    $l = @(($Text -split "`n") | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { $_ })
    if (-not $l.Count) { return '' }
    $s = [regex]::Replace([string]$l[-1], '(x-access-token:|Bearer |Basic )[^ @"]+', '$1***')
    return $s.Substring(0, [Math]::Min(160, $s.Length))
}
function Get-DetectErrorClass([string]$Text) {
    if ($Text -match 'could not read Username|Authentication failed|Invalid username or password|Access denied|not found|error: 40[134]|Permission denied|denied to|Repository not found|does not exist') { return 'access' }
    if ($Text -match 'Could not resolve|Failed to connect|Connection timed out|Connection refused|Connection reset|Network is unreachable|SSL|unable to access|Operation timed out') { return 'network' }
    if ($Text -match 'filtering not recognized|does not support filter') { return 'nofilter' }
    if ($Text -match 'mismatched algorithms') { return 'hash' }
    return 'fetch'
}
function Get-DetectLeftMs { return [int][Math]::Max(0, ($script:DetDeadline - [DateTime]::UtcNow).TotalMilliseconds) }
# git с запретом вопросов и помощников учётных данных, не дольше оставшегося времени. -Header — заголовок авторизации (только при приватном доступе).
# -WatchFilter: сразу прервать, если сервер сообщил «filtering not recognized» (иначе git скачал бы весь репозиторий глубины 1).
# Возвращает Code, Out, Err; Timeout/NoFilter — причины прерывания.
function Invoke-DetectGit([string[]]$GitArgs, [string]$WorkDir = '', [string]$InputText = '', [string]$Header = '', [string]$Base = '', [switch]$WatchFilter) {
    $r = @{ Code = 124; Out = ''; Err = ''; Timeout = $false; NoFilter = $false }
    if ((Get-DetectLeftMs) -le 0) { $r.Timeout = $true; return $r }
    $psi = New-Object -TypeName System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = ((@('-c', 'credential.helper=') + $GitArgs) | ForEach-Object -Process { ConvertTo-DetectArg $_ }) -join ' '
    if ($WorkDir) { $psi.WorkingDirectory = $WorkDir }
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $n = 0; if ($env:GIT_CONFIG_COUNT) { $n = [int]$env:GIT_CONFIG_COUNT }
    if ($Header) { $psi.EnvironmentVariables["GIT_CONFIG_KEY_$n"] = "http.$Base.extraHeader"; $psi.EnvironmentVariables["GIT_CONFIG_VALUE_$n"] = $Header; $n++ }
    $psi.EnvironmentVariables['GIT_CONFIG_COUNT'] = [string]$n
    $psi.EnvironmentVariables['GIT_TERMINAL_PROMPT'] = '0'; $psi.EnvironmentVariables['GCM_INTERACTIVE'] = 'never'; $psi.EnvironmentVariables['LC_ALL'] = 'C'
    try { $p = [System.Diagnostics.Process]::Start($psi) } catch { $r.Err = [string]$_.Exception.Message; $r.Code = 127; return $r }
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadLineAsync(); $errSb = New-Object -TypeName System.Text.StringBuilder
    if ($InputText) { $p.StandardInput.Write($InputText) }
    $p.StandardInput.Close()
    while (-not $p.HasExited) {
        if ($errTask -and $errTask.IsCompleted) {
            $line = $errTask.Result
            if ($null -eq $line) { $errTask = $null } else { [void]$errSb.AppendLine($line); $errTask = $p.StandardError.ReadLineAsync() }
        }
        if ($WatchFilter -and $errSb.ToString() -match 'filtering not recognized|does not support filter') { $r.NoFilter = $true; break }
        if ((Get-DetectLeftMs) -le 0) { $r.Timeout = $true; break }
        Start-Sleep -Milliseconds 50
    }
    if ($r.Timeout -or $r.NoFilter) { try { $p.Kill() } catch { $null = $_ }; [void]$p.WaitForExit(2000) }
    else {
        $p.WaitForExit()
        if ($errTask) { [void]$errTask.Wait(2000); if ($errTask.IsCompleted -and $null -ne $errTask.Result) { [void]$errSb.AppendLine($errTask.Result) }; [void]$errSb.Append($p.StandardError.ReadToEnd()) }
        if ($WatchFilter -and $errSb.ToString() -match 'filtering not recognized|does not support filter') { $r.NoFilter = $true }
    }
    $r.Err = $errSb.ToString()
    if ($outTask.Wait(2000)) { $r.Out = $outTask.Result }
    $r.Code = $(if ($p.HasExited) { $p.ExitCode } else { 124 })
    $p.Dispose()
    return $r
}

# ── правила ──
function Import-DetectRules {
    $stacks = [ordered]@{}; foreach ($r in (Read-DetectTsv -Name 'stacks.tsv')) { if ($r[0] -eq 'windows') { $stacks[$r[1].ToLowerInvariant()] = $r[1] } }
    $opts = @{}; foreach ($r in (Read-DetectTsv -Name 'versions.tsv')) { $opts[$r[0].ToLowerInvariant()] = $r[5] }
    $rules = New-Object -TypeName System.Collections.Generic.List[object]
    foreach ($r in (Read-DetectTsv -Name 'detect.tsv')) {
        $k = $r[1].ToLowerInvariant(); if (-not $stacks.Contains($k)) { continue }
        $rules.Add([pscustomobject]@{ Match = $r[0]; Key = $k; Re = $r[2]; Mode = $r[3] })
    }
    return @{ Stacks = $stacks; Opts = $opts; Rules = $rules }
}
# Версия из текста в каталоге: «3.12.4» → «3.12», «20.11» → «20», «1.8» (JDK) → «8»; пусто — не из каталога
function ConvertTo-DetectVersion([string]$Key, [string]$Text, $Opts) {
    $t = $Text.Replace('_', '.')
    if ($Key -eq 'jdks' -and $t.StartsWith('1.')) { $t = $t.Substring(2) }
    $list = @(([string]$Opts[$Key]) -split ' ' | Where-Object -FilterScript { $_ })
    $c = $t
    while ($true) {
        if ($list -contains $c) { return $c }
        if (-not $c.Contains('.') -and $list -contains "$c.0") { return "$c.0" }
        if (-not $c.Contains('.')) { break }
        $c = $c.Substring(0, $c.LastIndexOf('.'))
    }
    return ''
}
function Test-DetectGlob([string]$Globs, [string]$Path) {
    foreach ($g in ($Globs -split '\|')) {
        if ($g.Contains('/')) { if ($Path -like $g) { return $true } }
        elseif ($Path.Substring($Path.LastIndexOf('/') + 1) -like $g) { return $true }
    }
    return $false
}
function Add-DetectVersion($St, [string]$Key, [string]$Text, $Opts) {
    $v = ConvertTo-DetectVersion $Key $Text $Opts
    if ($v) { if (-not $St.Vers.ContainsKey($Key)) { $St.Vers[$Key] = New-Object -TypeName System.Collections.Generic.List[string] }; if (-not $St.Vers[$Key].Contains($v)) { $St.Vers[$Key].Add($v) } }
    else { $u = "$Key $($Text.Replace('_', '.'))"; if (-not $St.Unknown.Contains($u)) { $St.Unknown.Add($u) } }
}
function Sort-DetectVersions([string[]]$Versions) {   # по возрастанию, как sort -V
    return @($Versions | Sort-Object -Property @{ Expression = { (@($_ -split '\.') | ForEach-Object -Process { '{0:D8}' -f [int]$_ }) -join '.' } })
}

function Read-DetectFile([string]$Path, $Ids, [string]$Text, $Rules, $St, $Opts) {
    $first = @{}
    foreach ($line in ($Text -split "`n")) {
        $line = $line.TrimEnd("`r")
        foreach ($j in $Ids) {
            $rule = $Rules[$j]
            if ($rule.Mode -eq 'first' -and $first.ContainsKey($j)) { continue }
            $m = [regex]::Match($line, $rule.Re, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if (-not $m.Success) { continue }
            if (-not $St.Src.ContainsKey($rule.Key)) { $St.Src[$rule.Key] = $Path }
            $s = $m.Groups[1].Value
            foreach ($t in [regex]::Matches($s, '[0-9]+([._][0-9]+)*')) {
                Add-DetectVersion $St $rule.Key $t.Value $Opts
                if ($rule.Mode -eq 'first') { break }
            }
            $first[$j] = $true
        }
    }
}

# ── результат ──
function New-DetectResult([string]$Repo, [string]$Vis, [string]$Err, $St, $StackMap) {
    $stacks = @()
    if ($St) {
        foreach ($k in $StackMap.Keys) {
            if (-not $St.Src.ContainsKey($k)) { continue }
            $v = @(); if ($St.Vers.ContainsKey($k)) { $v = @(Sort-DetectVersions $St.Vers[$k].ToArray()) }
            $o = [ordered]@{ key = $StackMap[$k]; versions = $v; source = $St.Src[$k] }
            if ($v.Count) { $o['default'] = $v[-1] }
            $stacks += [pscustomobject]$o
        }
    }
    $unknown = @(); if ($St) { $unknown = @($St.Unknown) }
    $res = [pscustomobject][ordered]@{ repo = $Repo; visibility = $Vis; stacks = @($stacks); unknown = $unknown; error = $(if ($Err) { $Err } else { $null }); cached = $false; offline = $false }
    if ($Err -and $script:DetectDetail) { $res | Add-Member -NotePropertyName detail -NotePropertyValue $script:DetectDetail }
    return $res
}
function New-DetectState { return @{ Src = @{}; Vers = @{}; Unknown = (New-Object -TypeName System.Collections.Generic.List[string]) } }

# ── кеш ──
function Get-DetectCacheFile([string]$Norm) { return (Join-Path -Path (Get-DetectCacheDir) -ChildPath ((Get-DetectHash $Norm 40) + '.json')) }
function Write-DetectFile([string]$Path, [string]$Text) { [System.IO.File]::WriteAllText($Path, $Text, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false)) }
function Read-DetectCache([string]$Norm) {
    $f = Get-DetectCacheFile $Norm
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($f))) } catch { return $null }
}
function Write-DetectCache([string]$Norm, [string]$Sha, [string]$Rules, [string]$Vis, $Result) {
    $d = Get-DetectCacheDir
    try {
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        if ($env:OS -eq 'Windows_NT') {   # доступ только администраторам и системе (Linux-тесты: права каталога по умолчанию)
            $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
            $acl.SetAccessRuleProtection($true, $false)
            foreach ($id in 'BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM') {
                $acl.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList $id, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
            }
            Set-Acl -Path $d -AclObject $acl
        }
        $o = [ordered]@{ repo = $Norm; sha = $Sha; rules = $Rules; visibility = $Vis; checked = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); result = $Result }
        Write-DetectFile (Get-DetectCacheFile $Norm) (ConvertTo-Json -InputObject $o -Depth 8 -Compress)
    } catch { $null = $_ }
}
function Clear-DetectCache {
    $d = Get-DetectCacheDir
    if (-not (Test-Path -LiteralPath $d)) { return }
    $limit = [DateTime]::UtcNow.AddDays(-$script:DetectPurgeDays)
    foreach ($f in (Get-ChildItem -LiteralPath $d -Filter '*.json')) { if ($f.LastWriteTimeUtc -lt $limit) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue } }
}
function ConvertTo-DetectCached($Result, [bool]$Offline) {
    $Result.cached = $true; $Result.offline = $Offline; return $Result
}

# ── основной проход ──
# Способ: git init → remote add → fetch --depth 1 --filter=blob:none HEAD → ls-tree -r (без -l: размеры в частичном клоне подтянули бы все файлы) →
# выбор манифестов и CI по правилам → один fetch этих файлов по SHA → cat-file. Полный клон не делается.
function Invoke-RepoDetect([string]$Url) {
    $norm = Get-DetectNormUrl $Url
    $secs = 60; if ($env:DETECT_TIMEOUT) { $secs = [int]$env:DETECT_TIMEOUT }
    $script:DetDeadline = [DateTime]::UtcNow.AddSeconds($secs); $script:DetectDetail = ''
    if (-not (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue)) { return (New-DetectResult $norm '' 'tools' $null $null) }
    $rl = Import-DetectRules; $rules = Get-DetectRulesVer
    $cf = Get-DetectCacheFile $norm
    Clear-DetectCache
    $base = ($Url -replace '^([A-Za-z][A-Za-z0-9+.-]*://).*$', '$1') + ($norm -split '/')[0] + '/'

    # 1. Доступ и SHA вершины без скачивания: сначала без токена (публичный), токен — только если иначе нет доступа
    $hdr = ''; $vis = ''; $err = ''
    $o = Invoke-DetectGit -GitArgs @('ls-remote', $Url, 'HEAD')
    if ($o.Code -eq 0) { $vis = 'public' }
    else {
        $err = $(if ($o.Timeout) { 'timeout' } else { Get-DetectErrorClass ($o.Err + $o.Out) }); $script:DetectDetail = Get-DetectDetail ($o.Err + $o.Out)
        $tok = [string]$env:RUNNER_API_TOKEN
        if ($err -eq 'access' -and $tok) {
            $hdr = 'Authorization: Basic ' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("x-access-token:$tok"))
            $o = Invoke-DetectGit -GitArgs @('ls-remote', $Url, 'HEAD') -Header $hdr -Base $base
            if ($o.Code -eq 0) { $vis = 'private' } else { $err = $(if ($o.Timeout) { 'timeout' } else { Get-DetectErrorClass ($o.Err + $o.Out) }); $script:DetectDetail = Get-DetectDetail ($o.Err + $o.Out); $hdr = '' }
        }
    }
    if (-not $vis) {
        # Сети нет: запись кеша не старше 30 дней (доступ не подтверждён, но запись хранится только у администратора этого хоста)
        if ($err -eq 'network') {
            $c = Read-DetectCache $norm
            if ($c -and $c.rules -eq $rules -and ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$c.checked) -le $script:DetectTtlOffline) { return (ConvertTo-DetectCached $c.result $true) }
        }
        return (New-DetectResult $norm '' $err $null $null)
    }
    $sha = ''
    foreach ($l in ($o.Out -split "`n")) { $f = $l.Trim() -split "\s+"; if ($f.Count -ge 2 -and $f[1] -eq 'HEAD') { $sha = $f[0]; break } }
    if (-not $sha) { return (New-DetectResult $norm $vis '' (New-DetectState) $rl.Stacks) }   # пустой репозиторий

    # 2. Кеш: тот же SHA и те же правила — клон не нужен
    $c = Read-DetectCache $norm
    if ($c -and $c.sha -eq $sha -and $c.rules -eq $rules) {
        try { $c.checked = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); Write-DetectFile $cf (ConvertTo-Json -InputObject $c -Depth 8 -Compress) } catch { $null = $_ }
        return (ConvertTo-DetectCached $c.result $false)
    }

    # 3. Лёгкий частичный fetch во временный каталог
    $tmp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rs-detect-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try { $res = Invoke-DetectScan -Url $Url -Tmp $tmp -Header $hdr -Base $base -Rl $rl -Sha $sha }
    finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    if ($res.Err) { return (New-DetectResult $norm '' $res.Err $null $null) }
    $result = New-DetectResult $norm $vis '' $res.St $rl.Stacks
    Write-DetectCache $norm $sha $rules $vis $result
    return $result
}

# Формат объектов временного репозитория — по длине SHA вершины (40 — sha1, 64 — sha256); при «mismatched algorithms» каталог очищается и fetch повторяется с другим форматом (один раз; -Format — формат повтора).
function Invoke-DetectScan([string]$Url, [string]$Tmp, [string]$Header, [string]$Base, $Rl, [string]$Sha = '', [string]$Format = '') {
    $st = New-DetectState; $res = @{ Err = ''; St = $st }
    $max = 50; if ($env:DETECT_MAX_FILES) { $max = [int]$env:DETECT_MAX_FILES }
    $cap = 1048576; if ($env:DETECT_MAX_BYTES) { $cap = [int]$env:DETECT_MAX_BYTES }
    $g = @{ WorkDir = $Tmp; Header = $Header; Base = $Base }
    $retry = [bool]$Format
    if (-not $Format) { $Format = 'sha1'; if ($Sha.Length -eq 64) { $Format = 'sha256'; Write-DetectLog 'репозиторий использует SHA-256, временный репозиторий создан с SHA-256' } }
    $o = Invoke-DetectGit -GitArgs @('init', '-q', "--object-format=$Format") @g
    if ($o.Code -ne 0) { $res.Err = 'fetch'; $script:DetectDetail = Get-DetectDetail $o.Err; return $res }
    $o = Invoke-DetectGit -GitArgs @('remote', 'add', 'origin', $Url) @g
    if ($o.Code -ne 0) { $res.Err = 'fetch'; $script:DetectDetail = Get-DetectDetail $o.Err; return $res }
    $o = Invoke-DetectGit -GitArgs @('fetch', '--quiet', '--depth', '1', '--filter=blob:none', '--no-tags', 'origin', 'HEAD') @g -WatchFilter
    if ($o.NoFilter) { $res.Err = 'nofilter'; return $res }
    if ($o.Timeout) { $res.Err = 'timeout'; return $res }
    if ($o.Code -ne 0) {
        $res.Err = Get-DetectErrorClass $o.Err; $script:DetectDetail = Get-DetectDetail $o.Err
        if ($res.Err -eq 'hash' -and -not $retry) {   # формат угадан неверно: повтор с другим
            $other = $(if ($Format -eq 'sha256') { 'sha1' } else { 'sha256' })
            Write-DetectLog "формат объектов $Format не подошёл ($($script:DetectDetail)), повторяем с $other"
            Get-ChildItem -LiteralPath $Tmp -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            return (Invoke-DetectScan -Url $Url -Tmp $Tmp -Header $Header -Base $Base -Rl $Rl -Sha $Sha -Format $other)
        }
        return $res
    }

    # Список путей (без размеров: ls-tree -l в частичном клоне скачал бы все файлы), сначала мелкие каталоги
    $o = Invoke-DetectGit -GitArgs @('ls-tree', '-r', '-z', 'FETCH_HEAD') @g
    if ($o.Timeout) { $res.Err = 'timeout'; return $res }
    $files = New-Object -TypeName System.Collections.Generic.List[object]; $idx = 0
    foreach ($rec in ($o.Out -split "`0")) {
        $tab = $rec.IndexOf("`t"); if ($tab -lt 0) { continue }
        $meta = $rec.Substring(0, $tab) -split ' '; $path = $rec.Substring($tab + 1)
        if ($meta[1] -ne 'blob' -or $path.Contains("`n")) { continue }
        $files.Add([pscustomobject]@{ Path = $path; Oid = $meta[2]; Depth = ($path.Split('/').Count - 1); Idx = $idx }); $idx++
    }
    $sorted = @($files | Sort-Object -Property Depth, Idx)
    $rules = $Rl.Rules; $sel = New-Object -TypeName System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        if ($i % 2000 -eq 1999 -and (Get-DetectLeftMs) -le 0) { $res.Err = 'timeout'; return $res }
        $f = $sorted[$i]; $ids = New-Object -TypeName System.Collections.Generic.List[int]
        for ($j = 0; $j -lt $rules.Count; $j++) {
            if (-not (Test-DetectGlob $rules[$j].Match $f.Path)) { continue }
            if ($rules[$j].Re -eq '-') { if (-not $st.Src.ContainsKey($rules[$j].Key)) { $st.Src[$rules[$j].Key] = $f.Path } } else { $ids.Add($j) }
        }
        if ($ids.Count -and $sel.Count -lt $max) { $sel.Add([pscustomobject]@{ F = $f; Ids = $ids.ToArray() }) }
    }
    if (-not $sel.Count) { return $res }

    # Только выбранные файлы: один запрос по SHA, затем чтение с ограничением размера
    $null = Invoke-DetectGit -GitArgs @('fetch', '--quiet', '--no-tags', '--no-write-fetch-head', '--recurse-submodules=no', '--filter=blob:none', '--stdin', '--refmap=', 'origin') @g -InputText ((($sel | ForEach-Object -Process { $_.F.Oid }) -join "`n") + "`n")
    foreach ($s in $sel) {
        if ((Get-DetectLeftMs) -le 0) { $res.Err = 'timeout'; return $res }
        $z = Invoke-DetectGit -GitArgs @('cat-file', '-s', $s.F.Oid) @g
        if ($z.Code -ne 0 -or [long]($z.Out.Trim()) -gt $cap) { continue }
        $b = Invoke-DetectGit -GitArgs @('cat-file', 'blob', $s.F.Oid) @g
        if ($b.Code -ne 0) { continue }
        Read-DetectFile $s.F.Path $s.Ids $b.Out $rules $st $Rl.Opts
    }
    return $res
}

# ── вывод для меню ──
# Одна строка: «Проиндексировано, выбрано N инструментов (из кеша). Не распознано: node 12».
function Get-DetectWhy($Result) {   # причина ошибки человеческим языком (пусто, если ошибки нет)
    if (-not $Result.error) { return '' }
    $why = switch ([string]$Result.error) {
        'access' { T detect.err_access } 'network' { T detect.err_network } 'nofilter' { T detect.err_nofilter }
        'timeout' { T detect.err_timeout } 'hash' { T detect.err_hash } 'tools' { T detect.err_tools } default { T detect.err_fetch }
    }
    if ($Result.detail) { $why = "$why (git: $($Result.detail))" }
    return $why
}
function Get-DetectReport($Result, [int]$Count = -1) {
    if ($Result.error) { return (T detect.fail (Get-DetectWhy $Result)) }
    if ($Count -lt 0) { $Count = @($Result.stacks).Count }
    $t = T detect.done ([string]$Count)
    if ($Result.cached) { $t += ' ' + $(if ($Result.offline) { T detect.cached_offline } else { T detect.cached }) }
    $items = $(if ($script:DtUnkTxt.Count) { @($script:DtUnkTxt) } else { @($Result.unknown) })
    $u = $items -join ', '
    if ($u) { $t += ' ' + (T detect.unknown $u) }
    return $t
}
# Заменяет выбор найденным: все пункты снимаются, найденные отмечаются; у стеков с версиями — найденные версии, по умолчанию старшая.
# Нужны $script:Sel, $script:Stacks и (для версий) $script:VerOpts, VerSel, VerDef меню. Базовая группа вне Sel и остаётся включённой.
# Версия вне каталога: ближайшая из каталога (для стека с мажорными версиями — в пределах двух мажорных, для «мажор.минор» — в пределах двух
# минорных при том же мажорном; при равенстве — старшая), иначе рекомендуемая (версия по умолчанию меню, а без неё — старшая из каталога).
# Возвращает @{ Kind = 'nearest'|'recommended'; Version = ... } или $null, если у стека нет каталога.
function Get-DetectSuggestion([string]$Key, [string]$Text, [string]$Opts, [string]$Default = '') {
    $list = @($Opts -split ' ' | Where-Object -FilterScript { $_ -and $_ -ne '-' })
    if (-not $list.Count) { return $null }
    $t = $Text.Replace('_', '.')
    if ($Key -eq 'jdks' -and $t.StartsWith('1.')) { $t = $t.Substring(2) }
    $sorted = @($list | Sort-Object -Property @{ Expression = { [version]($(if ($_ -match '^\d+$') { "$_.0" } else { $_ })) } })
    $two = $false; foreach ($o in $list) { if ($o.Contains('.') -and -not $o.Substring($o.IndexOf('.') + 1).StartsWith('0')) { $two = $true } }
    $parts = $t.Split('.')
    if ($parts[0] -match '^\d+$' -and ($parts.Count -lt 2 -or $parts[1] -match '^\d+$')) {
        $maj = [int]$parts[0]; $min = $(if ($parts.Count -gt 1) { [int]$parts[1] } else { 0 })
        $best = ''; $bestd = [int]::MaxValue
        foreach ($o in $sorted) {
            $op = ([string]$o).Split('.'); $om = [int]$op[0]; $on = $(if ($op.Count -gt 1) { [int]$op[1] } else { 0 })
            if ($two) { if ($om -ne $maj) { continue }; $d = [Math]::Abs($on - $min) } else { $d = [Math]::Abs($om - $maj) }
            if ($d -le 2 -and $d -le $bestd) { $bestd = $d; $best = [string]$o }
        }
        if ($best) { return @{ Kind = 'nearest'; Version = $best } }
    }
    $def = $(if ($Default -and $Default -ne '-') { $Default } else { [string]$sorted[$sorted.Count - 1] })
    return @{ Kind = 'recommended'; Version = $def }
}
$script:DtUnkTxt = New-Object -TypeName System.Collections.Generic.List[string]   # «не распознано» с пояснением, что выбрано вместо
function Set-DetectedSelection($Result) {
    $found = @{}; foreach ($s in @($Result.stacks)) { $found[([string]$s.key).ToLowerInvariant()] = $s }
    $n = 0
    $script:DtUnkTxt.Clear()
    # версии вне каталога: вместо потерянных — ближайшие из каталога или рекомендуемая
    $extra = @{}
    foreach ($u in @($Result.unknown)) {
        $key = ([string]$u).Split(' ')[0]; $txt = ([string]$u).Substring($key.Length + 1)
        $mk = @($script:Stacks.Keys | Where-Object -FilterScript { $_.ToLowerInvariant() -eq $key.ToLowerInvariant() }) | Select-Object -First 1
        $line = [string]$u
        if ($mk -and $found[$key.ToLowerInvariant()] -and $script:VerOpts.Contains($mk)) {
            $sg = Get-DetectSuggestion $key $txt ([string]$script:VerOpts[$mk]) ([string]$script:VerDef[$mk])
            if ($sg) {
                if (-not $extra[$mk]) { $extra[$mk] = @() }
                $extra[$mk] += $sg.Version
                $line = $(if ($sg.Kind -eq 'nearest') { T detect.sugg_nearest $u $sg.Version } else { T detect.sugg_recommended $u $sg.Version })
            }
        }
        $script:DtUnkTxt.Add($line)
    }
    foreach ($k in @($script:Stacks.Keys)) {
        $s = $found[$k.ToLowerInvariant()]
        if (-not $s) { $script:Sel[$k] = $false; continue }
        $script:Sel[$k] = $true; $n++
        if (-not $script:VerOpts.Contains($k)) { continue }
        $v = @($s.versions)
        if ($extra[$k]) {
            $v = @(@($v) + @($extra[$k]) | Select-Object -Unique | Sort-Object -Property @{ Expression = { [version]($(if ($_ -match '^\d+$') { "$_.0" } else { $_ })) } })
            $dflt = $(if ($s.default) { [string]$s.default } else { [string]$v[$v.Count - 1] })
        } else { $dflt = [string]$s.default }
        if ($v.Count) { $script:VerSel[$k] = $v; if ($k -ne 'Dotnetall') { $script:VerDef[$k] = $dflt } }
        elseif ($k -ne 'Dotnetall' -and $script:VerDef[$k]) { $script:VerSel[$k] = @($script:VerDef[$k]) }
    }
    return $n
}
# Для меню: выбор меняется только при успехе; $script:DtMsg — итоговая строка
function Invoke-DetectApply([string]$Url, [string]$Token = '') {
    $old = $env:RUNNER_API_TOKEN
    if ($Token) { $env:RUNNER_API_TOKEN = $Token }
    try { $r = Invoke-RepoDetect -Url $Url } finally { if ($null -eq $old) { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue } else { $env:RUNNER_API_TOKEN = $old } }
    $script:DtUnkTxt.Clear()
    $n = -1; if (-not $r.error) { $n = Set-DetectedSelection $r }
    $script:DtMsg = Get-DetectReport $r $n
}

# Список доступных репозиториев для меню: объекты Name («сервис:автор/репозиторий») и Url.
# Репозиторий: сама ссылка, если она читается (публичная — без токена, приватная — с токеном; git ls-remote). Организация или группа:
# её репозитории через API площадки (токен только в заголовке запроса; для публичной организации токен не нужен).
# С токеном GitHub и Gitea дополнительно читают /user/repos (репозитории аккаунта, в том числе закрытые) и оставляют принадлежащие этому владельцу.
# Страницы читаются, пока они не пусты (до 5). Диагностика без токена: $script:DtDiag (по строке на запрос), $script:DtListErr — auth (401/403), net или none.
$script:DtDiag = New-Object -TypeName System.Collections.Generic.List[string]; $script:DtListErr = 'none'; $script:DtTokCode = 0; $script:DtSummary = New-Object -TypeName System.Collections.Generic.List[string]; $script:DtTokUser = ''; $script:DtFirst = 0
function Get-DetectPages([string]$Url, [string]$Token, [string]$OwnerHint = '') {   # строки «имя<TAB>видимость<TAB>тип владельца» со всех страниц; $script:DtFirst — код первой страницы
    $h = @{ Accept = 'application/json'; 'User-Agent' = 'runner-setup' }
    if ($Token) { $h['Authorization'] = "Bearer $Token" }
    $sep = $(if ($Url.Contains('?')) { '&' } else { '?' })
    $script:DtFirst = 0
    for ($pg = 1; $pg -le 5; $pg++) {
        $code = 0; $names = @()
        try {
            $r = Invoke-WebRequest -UseBasicParsing -Uri "$Url${sep}page=$pg" -Headers $h -TimeoutSec 20 -Method Get
            $code = [int]$r.StatusCode
            $parsed = ConvertFrom-Json -InputObject ([string]$r.Content)
            $items = @($parsed | ForEach-Object -Process { $_ })   # Windows PowerShell отдаёт массив одним объектом: разворачиваем, иначе репозитории склеятся в одну строку
            foreach ($i in $items) {
                $nm = $(if ($i.full_name) { [string]$i.full_name } elseif ($i.path_with_namespace) { [string]$i.path_with_namespace } else { '' })
                if (-not $nm) { continue }
                $vis = $(if (($i.private -eq $true) -or (@('private', 'internal') -contains [string]$i.visibility)) { 'private' } else { 'public' })
                $ok = ([string]$(if ($i.owner.type) { $i.owner.type } elseif ($i.namespace.kind) { $i.namespace.kind } else { '' })).ToLowerInvariant()
                $kd = $(if ($ok -eq 'user') { 'user' } elseif ($ok) { 'org' } elseif ($OwnerHint) { $OwnerHint } else { '-' })
                $names += "$nm`t$vis`t$kd"
            }
        } catch {
            if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        }
        if ($pg -eq 1) { $script:DtFirst = $code }
        $script:DtDiag.Add("GET $($Url -replace '\?.*$', '') page=${pg}: HTTP $code, $($names.Count)")
        if ($code -in 401, 403) { $script:DtListErr = 'auth' }
        if ($code -eq 0 -and $script:DtListErr -eq 'none') { $script:DtListErr = 'net' }
        if ($code -ne 200 -or -not $names.Count) { break }
        $names
    }
}
# Проверка токена («Проверить»): запрос текущего пользователя. Возвращает Ok, Code (HTTP; 0 — нет ответа), User.
function Test-DetectToken([string]$Plat, [string]$Server, [string]$Token) {
    $u = switch ($Plat) {
        'github' { $(if ($Server -match '^https?://github\.com$') { 'https://api.github.com/user' } else { "$Server/api/v3/user" }) }
        'gitlab' { "$Server/api/v4/user" }
        default { "$Server/api/v1/user" }
    }
    $r = @{ Ok = $false; Code = 0; User = '' }
    try {
        $w = Invoke-WebRequest -UseBasicParsing -Uri $u -Headers @{ Accept = 'application/json'; 'User-Agent' = 'runner-setup'; Authorization = "Bearer $Token" } -TimeoutSec 20 -Method Get
        $r.Code = [int]$w.StatusCode; $j = ConvertFrom-Json -InputObject ([string]$w.Content)
        $r.Ok = ($r.Code -eq 200); $r.User = [string]$(if ($j.login) { $j.login } else { $j.username })
    } catch { if ($_.Exception.Response) { $r.Code = [int]$_.Exception.Response.StatusCode } }
    return $r
}
# Поле токена пустое — ищется только публичное; токен введён — он сначала проверяется, не прошёл — ничего не ищется ($script:DtListErr = 'token').
function Get-DetectList([string]$Plat, [string]$Server, [string]$Path, [string]$Kind, [string]$Url, [string]$Token = '') {
    $script:DetDeadline = [DateTime]::UtcNow.AddSeconds(30)
    $script:DtDiag.Clear(); $script:DtListErr = 'none'; $script:DtSummary.Clear(); $script:DtTokUser = ''; $orgCode = 0
    if ($Token) {
        $t = Test-DetectToken $Plat $Server $Token
        if (-not $t.Ok) { $script:DtDiag.Add("token: yes, проверка: HTTP $($t.Code)"); $script:DtListErr = 'token'; $script:DtTokCode = $t.Code; return }
        $script:DtDiag.Add("token: yes, проверка: HTTP 200 ($($t.User))"); $script:DtTokUser = [string]$t.User
    } else { $script:DtDiag.Add('token: no (поиск только публичных)') }
    $names = @()
    if ($Kind -ne 'org') {
        $o = Invoke-DetectGit -GitArgs @('ls-remote', $Url, 'HEAD')
        if ($o.Code -eq 0) { $script:DtDiag.Add('git ls-remote без токена: ok'); $names += "$Path`tcurrent`t-`tpublic" }
        else {
            $script:DtDiag.Add('git ls-remote без токена: нет доступа')
            if (-not $Token) { $script:DtListErr = 'auth'; return }
            $hdr = 'Authorization: Basic ' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("x-access-token:$Token"))
            $o = Invoke-DetectGit -GitArgs @('ls-remote', $Url, 'HEAD') -Header $hdr -Base (($Server -replace '^([A-Za-z]+://[^/]+).*$', '$1') + '/')
            # ссылка закрыта и с токеном недоступна — остальные репозитории токена всё равно показываются
            if ($o.Code -eq 0) { $script:DtDiag.Add('git ls-remote с токеном: ok'); $names += "$Path`tcurrent`t-`tprivate" }
            else { $script:DtDiag.Add('git ls-remote с токеном: нет доступа') }
        }
    }
    if ($Kind -eq 'org' -or $Token) {
        switch ($Plat) {
            'github' {
                $b = $(if ($Server -match '^https?://github\.com$') { 'https://api.github.com' } else { "$Server/api/v3" })
                if ($Kind -eq 'org') {
                    $org = @(Get-DetectPages "$b/orgs/$Path/repos?per_page=100" $Token); $orgCode = $script:DtFirst
                    if (-not $org.Count) { $org = @(Get-DetectPages "$b/users/$Path/repos?per_page=100" $Token) }
                    $names += $org
                }
                if ($Token) { $names += @(Get-DetectPages "$b/user/repos?visibility=all&affiliation=owner,collaborator,organization_member&per_page=100" $Token) }
            }
            'gitlab' {
                if ($Kind -eq 'org') { $names += @(Get-DetectPages "$Server/api/v4/groups/$([uri]::EscapeDataString($Path))/projects?include_subgroups=true&per_page=100" $Token 'org'); $orgCode = $script:DtFirst }
                if ($Token) { $names += @(Get-DetectPages "$Server/api/v4/projects?membership=true&per_page=100" $Token) }
            }
            default {
                if ($Kind -eq 'org') { $names += @(Get-DetectPages "$Server/api/v1/orgs/$Path/repos?limit=50" $Token 'org'); $orgCode = $script:DtFirst }
                if ($Token) { $names += @(Get-DetectPages "$Server/api/v1/user/repos?limit=50" $Token) }
            }
        }
    }
    # тип владельца (user / org) берётся из ответов платформы; у «текущего репозитория» — по другим строкам того же владельца
    $okind = @{}
    foreach ($e in @($names | Where-Object -FilterScript { $_ })) {
        $p = ([string]$e).Split("`t")
        if ($p.Count -gt 2 -and $p[2] -ne '-') { $okind[$p[0].Split('/')[0].ToLowerInvariant()] = $p[2] }
    }
    # одно имя — одна строка (без учёта регистра, первая выигрывает), приватные первыми
    $seen = @{}; $rows = @()
    foreach ($e in @($names | Where-Object -FilterScript { $_ })) {
        $p = ([string]$e).Split("`t"); $k = $p[0].ToLowerInvariant()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $own = $p[0].Split('/')[0].ToLowerInvariant()
        $kd = $(if ($p.Count -gt 2 -and $p[2] -ne '-') { $p[2] } elseif ($Kind -eq 'org' -and $own -eq $Path.Split('/')[-1].ToLowerInvariant()) { 'org' } elseif ($okind.ContainsKey($own)) { $okind[$own] } else { 'user' })
        $rows += [pscustomobject]@{ N = $p[0]; V = $p[1]; K = $kd; R = $(if ($p.Count -gt 3 -and $p[3]) { $p[3] } else { $p[1] }) }
    }
    $rows = @($rows | Sort-Object -Property @{ Expression = { $_.V } }, @{ Expression = { $_.N } })
    if ($rows.Count) { $script:DtListErr = 'none' }
    $list = @($rows | ForEach-Object -Process { [pscustomobject]@{ Name = "${Plat}:$($_.N)"; Url = "$Server/$($_.N)"; Vis = $_.V; Kind = $_.K; Real = $_.R } })
    # человеческий разбор ответа для меню; сырые коды HTTP остаются в $script:DtDiag (для журнала)
    if ($script:DtTokUser) { $script:DtSummary.Add((T detect.sum_token $script:DtTokUser)) }
    if ($list.Count) {
        $np = @($list | Where-Object -FilterScript { $_.Real -eq 'private' }).Count
        $script:DtSummary.Add((T detect.sum_found ([string]$list.Count) ([string]$np) ([string]($list.Count - $np))))
    }
    if ($Kind -eq 'org' -and $Token) {
        $po = $Path.Split('/')[-1]
        $norg = @($list | Where-Object -FilterScript { $_.Name.Substring($_.Name.IndexOf(':') + 1).Split('/')[0] -eq $po }).Count
        if ($norg) { $script:DtSummary.Add((T detect.sum_org $po ([string]$norg))) }
        elseif ($orgCode -in 401, 403) { $script:DtSummary.Add((T detect.sum_org_denied $po)) }
        else { $script:DtSummary.Add((T detect.sum_org_empty $po)) }
    }
    return $list
}
# Несколько репозиториев сразу (выбор галочками): стеки и версии объединяются, «не распознано» тоже; не прочитавшиеся считаются в $script:DtFailed
function Merge-DetectResults($Results) {
    $by = [ordered]@{}; $unk = @()
    foreach ($r in @($Results)) {
        foreach ($s in @($r.stacks)) {
            $k = [string]$s.key
            if (-not $by.Contains($k)) { $by[$k] = @{ Source = [string]$s.source; Vers = @() } }
            $by[$k].Vers += @($s.versions)
        }
        $unk += @($r.unknown)
    }
    $stacks = @()
    foreach ($k in $by.Keys) {
        $v = @($by[$k].Vers | Where-Object -FilterScript { $_ } | Select-Object -Unique | Sort-Object -Property @{ Expression = { [version]($(if ($_ -match '^\d+$') { "$_.0" } else { $_ })) } })
        $stacks += [pscustomobject][ordered]@{ key = $k; versions = $v; default = $(if ($v.Count) { [string]$v[$v.Count - 1] } else { '' }); source = $by[$k].Source }
    }
    return [pscustomobject][ordered]@{ repo = (@($Results | ForEach-Object -Process { $_.repo }) -join ', '); visibility = ''; stacks = $stacks; unknown = @($unk | Select-Object -Unique); error = $null; cached = (@($Results | Where-Object -FilterScript { -not $_.cached }).Count -eq 0); offline = $false }
}
$script:DtFailed = 0
# Запись об индексации в общий лог установки (без токена): что искали, ответ площадки, итог.
function Write-DetectLog([string]$Text) {
    try { Add-Content -Path (Get-InstallLog) -Value ('{0:yyyy-MM-dd HH:mm:ss} detect: {1}' -f (Get-Date), $Text) -Encoding UTF8 } catch { $null = $_ }
}
function Invoke-DetectApplyMany([string[]]$Urls, [string]$Token = '') {
    $old = $env:RUNNER_API_TOKEN
    if ($Token) { $env:RUNNER_API_TOKEN = $Token } else { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue }
    $ok = @(); $first = $null; $script:DtFailed = 0; $script:DtUnkTxt.Clear()
    try {
        foreach ($u in $Urls) {
            $r = Invoke-RepoDetect -Url $u
            Write-DetectLog ("repo=$u token=$(if ($Token) { 'yes' } else { 'no' }) error=$($r.error) detail=$($r.detail) stacks=$(@($r.stacks | ForEach-Object -Process { $_.key }) -join ',') unknown=$(@($r.unknown) -join ',')")
            if ($r.error) { $script:DtFailed++; if (-not $first) { $first = $r } } else { $ok += $r }
        }
    } finally { if ($null -eq $old) { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue } else { $env:RUNNER_API_TOKEN = $old } }
    foreach ($d in $script:DtDiag) { Write-DetectLog "list: $d" }
    $script:DtLast = $first; $script:DtCount = 0
    if (-not $ok.Count) { $script:DtMsg = Get-DetectReport $first; Write-DetectLog "итог: $($script:DtMsg)"; return }
    $res = $(if ($ok.Count -eq 1) { $ok[0] } else { Merge-DetectResults $ok })
    $n = Set-DetectedSelection $res
    $script:DtCount = $n; $script:DtLast = $null
    $script:DtMsg = Get-DetectReport $res $n
    if ($script:DtFailed) { $script:DtMsg += ' ' + (T detect.partial ([string]$script:DtFailed)) }
    Write-DetectLog "итог: $($script:DtMsg)"
}
