# Общие функции для скриптов раннеров. Подключается через dot-sourcing: . "$PSScriptRoot\Common.ps1"
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
# Без полос прогресса Invoke-WebRequest / Install-Module: в PowerShell 5.1 они замедляют загрузку и засоряют вывод
$ProgressPreference = 'SilentlyContinue'

# ---------- вывод установки: шаги [n/N], команды, результат со временем, итог ----------
# Язык сообщений: $env:MENU_LANG (задаёт меню), по умолчанию русский. Тексты — data\lang\*.lang, функция T — windows\Lang.ps1
. (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1')
$script:Indent = ''      # отступ сообщений внутри шага
# ---------- общее для скриптов и меню: символы интерфейса, обрезка строк, имена токенов ----------
# Только ASCII: в части консолей (cp866, старые шрифты) символы вроде «…», «§», «✓» и кадров braille выводятся как «?».
# Новые значки добавлять сюда, а не в строки; tools/tests/ascii-ui.test.sh проверяет, что других нет.
$script:Sym = @{
    Ell  = '...'        # многоточие: обрезанный текст, «идёт…»
    Lic  = '!'          # пометка лицензионного соглашения
    Spin = '|/-\'       # кадры значка ожидания (Invoke-TuiBusy, экран хода установки)
}
# Обрезать (с многоточием) или дополнить пробелами до ширины
function Get-Fit([string]$s, [int]$w) {
    if ($w -lt 1) { return '' }
    $e = $script:Sym.Ell
    if ($s.Length -gt $w) { $s = $(if ($w -gt $e.Length) { $s.Substring(0, $w - $e.Length) + $e } else { $s.Substring(0, $w) }) }
    return $s + (' ' * ($w - $s.Length))
}
# Две строки по ширине (подсказки клавиш внизу экрана): текст делится по ' · '; если он не влезает в одну строку —
# на две части примерно поровну (по границе подсказок); что не влезло и так, обрезается (Get-Fit). Массив из двух строк.
function Get-Fit2([string]$s, [int]$w) {
    $parts = @($s -split ' · ')
    if ($s.Length -le $w -or $parts.Count -lt 2) { return @((Get-Fit $s $w), (Get-Fit '' $w)) }
    $best = 1; $bd = [int]::MaxValue
    for ($k = 1; $k -lt $parts.Count; $k++) {   # граница после k-й подсказки: самая длинная из двух строк — как можно короче
        $l = [Math]::Max(($parts[0..($k - 1)] -join ' · ').Length, ($parts[$k..($parts.Count - 1)] -join ' · ').Length)
        if ($l -lt $bd) { $best = $k; $bd = $l }
    }
    return @((Get-Fit ($parts[0..($best - 1)] -join ' · ') $w), (Get-Fit ($parts[$best..($parts.Count - 1)] -join ' · ') $w))
}
# Имена токенов — единые во всех текстах (решение владельца, PR #27): Pat — RUNNER_API_TOKEN, Runner — RUNNER_TOKEN
function Get-TokenName([ValidateSet('Pat', 'Runner')][string]$Kind) {
    if ($Kind -eq 'Pat') { return (T common.personal_access_token_pat) }
    return (T common.self_hosted_runner_token)
}
# Подпись поля формы: «Автоматически: личный токен (PAT)» / «Вручную: токен self-hosted раннера»
function Get-TokenField([ValidateSet('Auto', 'Manual')][string]$Kind) {
    if ($Kind -eq 'Auto') { return ((T common.automatic) + ': ' + (Get-TokenName -Kind Pat)) }
    return ((T common.manual) + ': ' + (Get-TokenName -Kind Runner))
}
$script:Sec = $null      # текущий шаг
$script:SecN = 0; $script:PlanTotal = 0
$script:SumRows = New-Object -TypeName System.Collections.Generic.List[object]
# Лицензионные соглашения сторонних компаний (каталог, вопрос на шаге, итог)
$script:CatalogDir = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data\catalog'
# Каталог пакетов (data\catalog\*.tsv): строки таблицы без комментариев и пустых. Формат тот же, что читает linux/catalog.sh
function Get-CatalogRows([string]$Name) {   # выдаёт строки по одной (каждая — массив полей): @(Get-CatalogRows -Name …) даёт массив массивов
    $f = Join-Path -Path $script:CatalogDir -ChildPath $Name
    if (-not (Test-Path -LiteralPath $f)) { return }
    foreach ($l in [System.IO.File]::ReadAllLines($f)) { if ($l.Trim() -and -not $l.TrimStart().StartsWith('#')) { , @($l -split "`t") } }
}
. (Join-Path -Path $PSScriptRoot -ChildPath 'Licenses.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath 'Store.ps1')   # локальная папка пакетов (-SavePackages, -Offline, -Store)

# События для экрана хода установки в меню (TUI): если задан $env:RS_EVENTS, туда дописываются строки «тип<TAB>поля».
# plan N ЛОГ · logfile ЛОГ · step n Заголовок · done n состояние секунды · cmd команда · res код секунды · msg/warn/err текст
# ask ID (ждём ответ о лицензии в RS_ASK/ID.ans) · lic ID y|n текст
function Send-Event {
    if (-not $env:RS_EVENTS) { return }
    $line = (@($args | ForEach-Object -Process { ([string]$_) -replace '[\t\r\n]', ' ' }) -join "`t") + "`n"
    try { [IO.File]::AppendAllText($env:RS_EVENTS, $line, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false)) } catch { }
}
function Write-Step([string]$Message) { Write-Host -Object "$($script:Indent)[+] $Message" -ForegroundColor Cyan; Send-Event msg $Message }
function Write-Warn([string]$Message) {
    Write-Host -Object "$($script:Indent)[!] $Message" -ForegroundColor Yellow
    Send-Event warn $Message
    if ($script:Sec) { $script:Sec.Warn = $true }
}

# Полный вывод внешних команд (без кадров прогресс-баров) пишется сюда, на экран — команда и одна строка результата.
function Get-InstallLog {
    if (-not $env:RS_LOG) {
        $dir = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $env:RS_LOG = Join-Path -Path $dir -ChildPath ('install-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    }
    if (-not $script:EvLog) { $script:EvLog = $true; Send-Event logfile $env:RS_LOG }
    return $env:RS_LOG
}
# Отдельный лог шага: рядом с общим логом, в папке install-ДАТА\NN-Флаг.log (тот же вывод, только этого шага)
function Get-StepLog {
    if (-not $script:Sec) { return $null }
    if (-not $script:Sec.Log) {
        $base = Get-InstallLog
        $dir = Join-Path -Path (Split-Path -Path $base -Parent) -ChildPath ([IO.Path]::GetFileNameWithoutExtension($base))
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            Send-Event logfile $dir
        }
        $script:Sec.Log = Join-Path -Path $dir -ChildPath ('{0:00}-{1}.log' -f $script:Sec.N, $script:Sec.Flag)
    }
    return $script:Sec.Log
}
# Писатели логов команды: общий лог и лог шага (если команда идёт внутри шага)
function Open-CmdLogs {
    $enc = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false
    $ws = @(New-Object -TypeName IO.StreamWriter -ArgumentList ((Get-InstallLog), $true, $enc))
    $sl = Get-StepLog
    if ($sl) { try { $ws += New-Object -TypeName IO.StreamWriter -ArgumentList ($sl, $true, $enc) } catch { } }
    foreach ($w in $ws) { $w.AutoFlush = $true }
    return ,$ws
}
function Format-Duration([double]$Seconds) {
    $s = [int][Math]::Round($Seconds)
    if ($s -lt 60) { return "$s $(T common.s)" }
    return '{0} {1} {2:00} {3}' -f [int][Math]::Floor($s / 60), (T common.m), ($s % 60), (T common.s)
}
# Командная строка для показа: значения после -Token/--password/... и user:pass@ в URL скрыты
function Format-CommandLine([string]$Exe, [string[]]$Arguments) {
    $out = @((Split-Path -Path $Exe -Leaf)); $hide = $false
    foreach ($a in $Arguments) {
        if ($hide) { $out += '***'; $hide = $false; continue }
        if ($a -match '^--?[\w-]*(token|password|secret)$|^--pat$') { $out += $a; $hide = $true; continue }
        $a = $a -replace '^(--?[\w-]*(token|password|secret))[=:].*$', '$1=***' -replace '(://[^:/@\s]+):[^@\s]*@', '$1:***@'
        if ($a -match '\s') { $a = "'$a'" }
        $out += $a
    }
    return ($out -join ' ')
}
# Строки, которые winget/choco печатают для обновления экрана: спиннер (- \ | /), полосы из блоков,
# «1024 KB / 4.26 MB», проценты. В перехваченном выводе каждая превращается в отдельную строку — их пропускаем.
$script:AnsiRx = [string][char]27 + '\[[0-9;?]*[A-Za-z]'
function Test-ProgressLine([string]$Line) {
    $t = $Line.Trim()
    if ($t -eq '') { return $true }
    if ($t -match '^[-\\|/]+$') { return $true }
    if ($t -match '[▀-▟]') { return $true }
    if ($t -match '[\d.,]+\s*[KMGT]?i?B\s*/\s*[\d.,]+\s*[KMGT]?i?B\s*$') { return $true }
    if ($t -match '^\S{0,40}\s*\d{1,3}(\.\d+)?\s*%$') { return $true }
    return $false
}
# Снять процесс со всеми потомками (sdkmanager.bat → java, установщик → msiexec …)
function Stop-ProcessTree([int]$Id) {
    if (Get-Command -Name taskkill.exe -CommandType Application -ErrorAction SilentlyContinue) { [void](Invoke-NativeText { & taskkill.exe /PID $Id /T /F }) }
    else { Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue }
}
# Запуск внешней программы: показать команду, весь вывод — в лог, на экран ничего.
# Каждая программа — отдельный дочерний процесс без доступа к клавиатуре консоли: stdin получает строки $InputLines
# (по умолчанию ничего) и закрывается, поэтому неожиданный вопрос получает конец ввода, а не ждёт вечно, а Ctrl+C
# остаётся у меню. Ctrl+C, исключение или тайм-аут снимают всё дерево процессов (taskkill /T).
# $TimeoutSec / $StallSec: 0 — без ограничения; иначе по истечении (или без вывода столько секунд) — код 124.
# Каждые $BeatSec секунд без завершения — строка «идёт N мин · последняя строка: …» на экран и в TUI.
# Возвращает объект { Code; Seconds; Tail } (Tail — последние значимые строки для сообщения об ошибке).
function Invoke-Logged([string]$Exe, [string[]]$Arguments = @(), [string]$Show = '', [string[]]$InputLines = @(), [int]$TimeoutSec = 0, [int]$StallSec = 0, [int]$BeatSec = 60) {
    if (-not $Show) { $Show = Format-CommandLine $Exe $Arguments }
    Write-Host -Object "$($script:Indent)" -NoNewline; Write-Host -Object '$ ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object $Show
    # .exe/.cmd/.bat по PATH; для того, что не запускается как процесс (скрипт .ps1, функция), — прежний вызов через &
    $app = Get-Command -Name $Exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $app) { return Invoke-LoggedInline $Exe $Arguments $Show }
    $tail = New-Object -TypeName System.Collections.Generic.Queue[string]
    $ws = Open-CmdLogs
    foreach ($w in $ws) { $w.WriteLine(''); $w.WriteLine("===== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') `$ $Show") }
    Send-Event cmd $Show
    $utf8 = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false
    $psi = New-Object -TypeName Diagnostics.ProcessStartInfo
    $psi.FileName = $app.Source
    $psi.Arguments = (@($Arguments | ForEach-Object -Process { if ($_ -eq '' -or $_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' ')
    # та же консоль (без нового окна): кодовая страница UTF-8 ниже наследуется, и программы пишут в UTF-8
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
    $psi.EnvironmentVariables['WSL_UTF8'] = '1'   # wsl.exe при перехвате вывода иначе пишет UTF-16
    $oldEnc = $null
    try { $oldEnc = [Console]::OutputEncoding; [Console]::OutputEncoding = $utf8 } catch { $oldEnc = $null }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $code = -1; $reason = ''; $p = $null
    $last = ''; $lastBar = ''; $lastOut = 0.0; $nextBeat = [double]$BeatSec
    try {
        $p = [Diagnostics.Process]::Start($psi)
        foreach ($l in $InputLines) { $p.StandardInput.WriteLine($l) }
        $p.StandardInput.Close()
        $readers = @{ out = $p.StandardOutput.ReadLineAsync(); err = $p.StandardError.ReadLineAsync() }
        while ($readers.out -or $readers.err) {
            $got = $false
            foreach ($k in @('out', 'err')) {
                $t = $readers[$k]
                if (-not $t -or -not $t.IsCompleted) { continue }
                $got = $true
                $line = $t.Result
                if ($null -eq $line) { $readers[$k] = $null; continue }
                $readers[$k] = $(if ($k -eq 'out') { $p.StandardOutput.ReadLineAsync() } else { $p.StandardError.ReadLineAsync() })
                $lastOut = $sw.Elapsed.TotalSeconds
                $line = ($line -replace $script:AnsiRx, '').TrimEnd()
                if (Test-ProgressLine $line) { continue }
                # полоса вида «[==   ] 10% Текст» (sdkmanager): в лог — только когда меняется текст
                if ($line -match '^\s*\[[=\s]*\]\s*\d{1,3}%\s*(.*)$') { if ($Matches[1] -eq $lastBar) { continue }; $lastBar = $Matches[1] }
                foreach ($w in $ws) { $w.WriteLine($line) }
                $last = $line.Trim()
                $tail.Enqueue($last); if ($tail.Count -gt 8) { [void]$tail.Dequeue() }
            }
            if ($got) { continue }
            Start-Sleep -Milliseconds 200
            $el = $sw.Elapsed.TotalSeconds
            if ($BeatSec -gt 0 -and $el -ge $nextBeat) {
                $nextBeat += $BeatSec
                $msg = '{0} {1} · {2}: {3}' -f (T common.running), (Format-Duration $el), (T common.last_line), (Get-Fit $last 100).TrimEnd()
                Write-Host -Object "$($script:Indent)  $($script:Sym.Ell) $msg" -ForegroundColor DarkGray
                Send-Event msg $msg
            }
            if ($TimeoutSec -gt 0 -and $el -ge $TimeoutSec) { $reason = '{0} {1}' -f (T common.timed_out_after), (Format-Duration $TimeoutSec) }
            elseif ($StallSec -gt 0 -and $el - $lastOut -ge $StallSec) { $reason = '{0} {1}' -f (T common.no_output), (Format-Duration $StallSec) }
            if ($reason) { break }
        }
        if ($reason) {
            Stop-ProcessTree $p.Id
            $code = 124
            $m = '{0}: {1}; {2}' -f (T common.stopped), $reason, (T common.program_probably_waiting_input)
            foreach ($w in $ws) { $w.WriteLine("[runner-setup] $m") }
            $tail.Enqueue($m)
        } else {
            $p.WaitForExit()
            $code = $p.ExitCode
        }
    } catch {
        foreach ($w in $ws) { $w.WriteLine("$_") }; $tail.Enqueue("$_")
    } finally {
        # Ctrl+C или исключение посреди работы: не оставлять дочерние процессы (sdkmanager/java, msiexec …)
        if ($p -and -not $p.HasExited) { Stop-ProcessTree $p.Id }
        foreach ($w in $ws) { $w.Dispose() }
        if ($oldEnc) { try { [Console]::OutputEncoding = $oldEnc } catch { } }
    }
    $sw.Stop()
    return [pscustomobject]@{ Code = [int]$code; Seconds = $sw.Elapsed.TotalSeconds; Tail = @($tail.ToArray()) }
}
# Запасной путь Invoke-Logged для команд, которые нельзя запустить отдельным процессом (скрипт .ps1, функция).
function Invoke-LoggedInline([string]$Exe, [string[]]$Arguments, [string]$Show) {
    $ErrorActionPreference = 'Continue'   # иначе в PowerShell 5.1 первая строка stderr при 2>&1 становится исключением
    $tail = New-Object -TypeName System.Collections.Generic.Queue[string]
    $ws = Open-CmdLogs
    $oldEnc = $null; $oldWsl = $env:WSL_UTF8
    $env:WSL_UTF8 = '1'   # wsl.exe при перехвате вывода иначе пишет UTF-16
    try { $oldEnc = [Console]::OutputEncoding; [Console]::OutputEncoding = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false } catch { $oldEnc = $null }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $code = -1
    try {
        foreach ($w in $ws) { $w.WriteLine(''); $w.WriteLine("===== $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') `$ $Show") }
        Send-Event cmd $Show
        & $Exe @Arguments 2>&1 | ForEach-Object -Process {
            foreach ($seg in (("$_" -replace $script:AnsiRx, '') -split "`r")) {
                if (Test-ProgressLine $seg) { continue }
                $t = $seg.TrimEnd(); foreach ($w in $ws) { $w.WriteLine($t) }
                $tail.Enqueue($t.Trim()); if ($tail.Count -gt 8) { [void]$tail.Dequeue() }
            }
        }
        $code = $LASTEXITCODE
        if ($null -eq $code) { $code = 0 }
    } catch {
        foreach ($w in $ws) { $w.WriteLine("$_") }; $tail.Enqueue("$_")
    } finally {
        foreach ($w in $ws) { $w.Dispose() }; $env:WSL_UTF8 = $oldWsl
        if ($oldEnc) { try { [Console]::OutputEncoding = $oldEnc } catch { } }
    }
    $sw.Stop()
    return [pscustomobject]@{ Code = [int]$code; Seconds = $sw.Elapsed.TotalSeconds; Tail = @($tail.ToArray()) }
}
# Строка результата команды. $Kind: ok | present | reboot | fail
function Write-CmdResult([string]$Kind, $R) {
    $t = Format-Duration $R.Seconds
    switch ($Kind) {
        'ok'      { $tag = '[OK]'; $c = 'Green';    $m = T common.done_2 }
        'present' { $tag = '[=]';  $c = 'DarkGray'; $m = T common.already_installed_2 }
        'reboot'  { $tag = '[OK]'; $c = 'Yellow';   $m = T common.installed_reboot_required }
        default   { $tag = '[!!]'; $c = 'Red';      $m = '{0} {1} (0x{1:X8})' -f (T common.failed_code), $R.Code }
    }
    Write-Host -Object "$($script:Indent)  " -NoNewline; Write-Host -Object $tag -ForegroundColor $c -NoNewline; Write-Host -Object " $m · $t"
    Send-Event res $(if ($Kind -eq 'fail') { $R.Code } else { 0 }) ([int]$R.Seconds)
    if ($Kind -eq 'fail') {
        foreach ($l in $R.Tail) { Write-Host -Object "$($script:Indent)     | $l" -ForegroundColor DarkGray }
        $sl = Get-StepLog
        if ($sl) { Write-Host -Object "$($script:Indent)     $(T common.step_log) $sl" -ForegroundColor DarkGray }
        Write-Host -Object "$($script:Indent)     $(T common.full_log) $(Get-InstallLog)" -ForegroundColor DarkGray
    }
    if ($script:Sec) {
        switch ($Kind) { 'present' { $script:Sec.Present++ } 'fail' { $script:Sec.Fail++ } default { $script:Sec.Ok++ } }
    }
}
# Запуск GUI-установщика (msi/exe) с ожиданием: показать команду и результат. 3010/1641 — успех, нужна перезагрузка.
function Invoke-Installer([string]$Exe, [string]$ArgLine) {
    Write-Host -Object "$($script:Indent)" -NoNewline; Write-Host -Object '$ ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object "$(Split-Path -Path $Exe -Leaf) $ArgLine"
    Send-Event cmd "$(Split-Path -Path $Exe -Leaf) $ArgLine"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $Exe -ArgumentList $ArgLine -Wait -PassThru
    $r = [pscustomobject]@{ Code = [int]$p.ExitCode; Seconds = $sw.Elapsed.TotalSeconds; Tail = @() }
    $kind = if ($r.Code -eq 0) { 'ok' } elseif ($r.Code -in 3010, 1641) { 'reboot' } else { 'fail' }
    Write-CmdResult $kind $r
    $global:LASTEXITCODE = $r.Code
}
# Выполнить внешнюю команду с показом и строкой результата; код возврата — в $LASTEXITCODE, как у обычного вызова.
# Пример: Invoke-Cmd choco install nginx --yes --no-progress
function Invoke-Cmd {
    $exe = [string]$args[0]
    [string[]]$rest = @(); if ($args.Count -gt 1) { $rest = @($args[1..($args.Count - 1)] | ForEach-Object -Process { [string]$_ }) }
    $r = Invoke-Logged $exe $rest
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    $global:LASTEXITCODE = $r.Code
}

# Invoke-Cmd с ответами на stdin и тайм-аутом (sdkmanager): Invoke-LoggedTimed exe @(арг) @('y',…) 3600 900
function Invoke-LoggedTimed([string]$Exe, [string[]]$Arguments = @(), [string[]]$InputLines = @(), [int]$TimeoutSec = 3600, [int]$StallSec = 900) {
    $r = Invoke-Logged $Exe $Arguments '' $InputLines $TimeoutSec $StallSec 30
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    $global:LASTEXITCODE = $r.Code
}

# План шагов: N — сколько вызовов «Section 'Флаг'» в скрипте относится к включённым флагам.
function Start-Plan([string]$ScriptPath) {
    $names = [regex]::Matches((Get-Content -LiteralPath $ScriptPath -Raw), "Section '(\w+)'") | ForEach-Object -Process { $_.Groups[1].Value }
    $script:PlanTotal = @($names | Where-Object -FilterScript { [bool](Get-Variable -Name $_ -ValueOnly -ErrorAction SilentlyContinue) }).Count
    Write-Host -Object ''
    Write-Host -Object (T common.environment_setup) -ForegroundColor White -NoNewline
    Write-Host -Object (" ({0}: {1}, {2}: {3})" -f (T common.steps), $script:PlanTotal, (T common.log), (Get-InstallLog)) -ForegroundColor DarkGray
    Send-Event plan $script:PlanTotal (Get-InstallLog)
}
function Close-Section {
    $s = $script:Sec
    if (-not $s) { return }
    Save-Snapshot   # что поставил шаг — в журнал с его группой
    $st = if ($s.Skipped) { 'skipped' } elseif ($s.Fail -and -not $s.Ok) { 'fail' } elseif ($s.Fail -or $s.Warn) { 'warn' } elseif ($s.Ok) { 'ok' } elseif ($s.Present) { 'present' } else { 'done' }
    $script:SumRows.Add([pscustomobject]@{ N = $s.N; Title = $s.Title; Status = $st; Seconds = $s.Watch.Elapsed.TotalSeconds })
    Send-Event done $s.N $st ([int]$s.Watch.Elapsed.TotalSeconds)
    $script:Sec = $null; $script:Indent = ''
}
# if (Section 'Node' 'Node.js') { ... } — печатает «[n/N] Node.js», если флаг $Node включён.
# -Present: уже установлено (шаг отмечается и пропускается); -Skip: выполнить нельзя (например, нет sdkmanager).
function Section([string]$Flag, [string]$Title = '', [bool]$Present = $false, [bool]$Skip = $false) {
    if (-not [bool](Get-Variable -Name $Flag -ValueOnly -ErrorAction SilentlyContinue)) { return $false }
    Close-Section
    $script:SecN++
    if (-not $Title) { $Title = $Flag }
    $script:Sec = [pscustomobject]@{ N = $script:SecN; Flag = $Flag; Log = $null; Title = $Title; Ok = 0; Present = 0; Fail = 0; Warn = $false; Skipped = $false; LicOk = $false; Watch = [Diagnostics.Stopwatch]::StartNew() }
    Add-ManifestEntry 'group' $Flag $Title   # подпись группы для «Удаления окружения раннера»
    Write-Host -Object ''
    Write-Host -Object ('[{0}/{1}] ' -f $script:SecN, $script:PlanTotal) -ForegroundColor Cyan -NoNewline; Write-Host -Object $Title -ForegroundColor White
    Send-Event step $script:SecN $Title
    $script:Indent = '  '
    if ($Present) { Write-Host -Object '  [=] ' -ForegroundColor DarkGray -NoNewline; Write-Host -Object (T common.already_installed_2); $script:Sec.Present++; return $false }
    if ($Skip) { Write-Host -Object '  [-] ' -ForegroundColor Yellow -NoNewline; Write-Host -Object (T common.skipped_prerequisite_missing); $script:Sec.Skipped = $true; return $false }
    # условия сторонних компаний, без которых шаг не выполняется (каталог — windows\Licenses.ps1)
    $lic = @(Get-LicForFlag $Flag)
    foreach ($id in $lic) {
        if (Test-License $id) { continue }
        Write-Host -Object '  [-] ' -ForegroundColor Yellow -NoNewline; Write-Host -Object (T common.skipped_license_terms_not); $script:Sec.Skipped = $true; return $false
    }
    if ($lic.Count) { $script:Sec.LicOk = $true }   # winget получит --accept-package-agreements для пакетов этого шага
    Write-ActNote $Flag   # шаг, после которого нужно ваше действие (каталог ActDb — windows\Licenses.ps1)
    return $true
}
# Итоговая таблица по шагам
function Write-Summary {
    Close-Section
    if ($script:SumRows.Count -eq 0) { return }
    Write-Host -Object ''
    Write-Host -Object (T common.summary) -ForegroundColor White
    $cnt = @{ ok = 0; present = 0; warn = 0; fail = 0; skipped = 0 }
    foreach ($r in $script:SumRows) {
        switch ($r.Status) {
            'ok'      { $lbl = T common.installed;            $c = 'Green';    $cnt.ok++ }
            'done'    { $lbl = T common.done;                    $c = 'Green';    $cnt.ok++ }
            'present' { $lbl = T common.already_present;          $c = 'DarkGray'; $cnt.present++ }
            'warn'    { $lbl = T common.with_warnings;  $c = 'Yellow';   $cnt.warn++ }
            'skipped' { $lbl = T common.skipped;                 $c = 'Yellow';   $cnt.skipped++ }
            default   { $lbl = T common.failed;                     $c = 'Red';      $cnt.fail++ }
        }
        $title = (Get-Fit $r.Title 44).TrimEnd()
        Write-Host -Object ('  {0,3}  {1,-44} ' -f $r.N, $title) -NoNewline
        Write-Host -Object ('{0,-18}' -f $lbl) -ForegroundColor $c -NoNewline
        Write-Host -Object (' ' + (Format-Duration $r.Seconds))
    }
    $cnt.skipped += [Math]::Max(0, $script:PlanTotal - $script:SumRows.Count)
    Write-Host -Object ('  {0}: {1} · {2}: {3} · {4}: {5} · {6}: {7} · {8}: {9}' -f (T common.installed), $cnt.ok, (T common.present), $cnt.present, (T common.warnings), $cnt.warn, (T common.failed_2), $cnt.fail, (T common.skipped), $cnt.skipped)
    Write-LicSummary
    Write-Host -Object "  $(T common.full_log) $(Get-InstallLog)" -ForegroundColor DarkGray
    $sd = Join-Path -Path (Split-Path -Path (Get-InstallLog) -Parent) -ChildPath ([IO.Path]::GetFileNameWithoutExtension((Get-InstallLog)))
    if (Test-Path -LiteralPath $sd) { Write-Host -Object "  $(T common.per_step_logs) $sd" -ForegroundColor DarkGray }
    $script:SumRows.Clear()
}

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Запустите PowerShell от имени администратора.'
    }
}

# Архитектура: x64 | arm64
function Get-RunnerArch {
    switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw "Неподдерживаемая архитектура: $env:PROCESSOR_ARCHITECTURE" }
    }
}

. (Join-Path -Path $PSScriptRoot -ChildPath 'Labels.ps1')   # метки и теги раннера (правила — data\labels.tsv)

function Get-LatestGitHubTag([string]$Repo) {
    (Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest").tag_name.TrimStart('v')
}

function Save-File([string]$Url, [string]$Path) {
    Write-Host -Object "$($script:Indent)" -NoNewline; Write-Host -Object '$ ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object "Invoke-WebRequest $Url -OutFile $Path"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try { Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing }
    catch { Write-CmdResult 'fail' ([pscustomobject]@{ Code = -1; Seconds = $sw.Elapsed.TotalSeconds; Tail = @("$($_.Exception.Message)") }); throw }
    Write-CmdResult 'ok' ([pscustomobject]@{ Code = 0; Seconds = $sw.Elapsed.TotalSeconds; Tail = @() })
}

# Проверка SHA-256 скачанного файла; при несовпадении или пустом хэше — ошибка
function Assert-Sha256([string]$Path, [string]$Expected) {
    $got = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if (-not $Expected -or $got -ne $Expected.Trim().ToUpperInvariant()) { throw "Контрольная сумма не совпала: $Path (ожидалось '$Expected', получено $got)" }
}

# ---------- каталог, учётная запись, Docker ----------

# Имя раннера (-Folder): только строчная латиница, цифры и тире
$script:NameRegex = '^[a-z0-9-]+$'
function Test-RunnerName([string]$Name) { $Name -cmatch $script:NameRegex }
function Assert-RunnerName([string]$Name) {
    if (-not (Test-RunnerName $Name)) {
        throw "Недопустимое имя раннера «$Name»: разрешены только строчные латинские буквы, цифры и тире (без кириллицы, заглавных букв, пробелов и других символов)."
    }
}

function Get-SafeName([string]$s) { ($s -replace '[^A-Za-z0-9_.-]', '-').Trim('-') }

# Каталог раннера (нативный — BASE, файлы Docker-режима — BASE\docker):
#   -Folder NAME   — ~\git-runner\NAME\<платформа>
#   -Dir PATH      — явный путь (~ = профиль пользователя)
#   по умолчанию   — ~\runner
# «~» — профиль учётной записи службы (если задана), иначе текущего пользователя.
function Get-RunnerId([string]$Dir, [string]$Folder) {
    if ($Dir) { return Get-SafeName $Dir }
    if ($Folder) { return $Folder }   # уже проверено Assert-RunnerName
    return 'default'
}
# Подпапка Docker-режима: Linux-контейнер — docker, Windows-контейнер — docker-win (решение владельца; старые установки
# Windows-контейнеров лежат в docker — их находят удаление и поиск раннеров)
$script:DockerSubdirs = @('docker', 'docker-win')
function Get-DockerSubdir([string]$ContainerOs) { if ($ContainerOs -eq 'Windows') { 'docker-win' } else { 'docker' } }
function Get-RunnerBase([string]$Dir) { if ((Split-Path -Path $Dir -Leaf) -in $script:DockerSubdirs) { Split-Path -Path $Dir -Parent } else { $Dir } }
function Resolve-RunnerDir([string]$Platform, [string]$Dir, [string]$Folder, [string]$User, [bool]$Docker, [bool]$Remove, [string]$ContainerOs = 'Linux') {
    $home_ = $env:USERPROFILE
    if ($User -and -not (Test-BuiltinAccount $User)) { $home_ = Join-Path -Path "$env:SystemDrive\Users" -ChildPath ($User.Split('\')[-1]) }
    if ($Dir) { $base = if ($Dir.StartsWith('~')) { $home_ + $Dir.Substring(1) } else { $Dir } }
    elseif ($Folder) { $base = Join-Path -Path $home_ -ChildPath "git-runner\$(Get-RunnerId '' $Folder)\$Platform" }
    else      { $base = Join-Path -Path $home_ -ChildPath 'runner' }
    if ($Remove) {
        foreach ($sd in $script:DockerSubdirs) { $d = Join-Path -Path $base -ChildPath $sd; if (Test-Path -Path (Join-Path -Path $d -ChildPath '.runner-setup')) { return $d } }
        return $base
    }
    if ($Docker) { return (Join-Path -Path $base -ChildPath (Get-DockerSubdir $ContainerOs)) }
    return $base
}

# Права учётной записи раннера на каталог: F — полный доступ (каталог раннера), RX — чтение и запуск (общие бинарники)
function Grant-DirAccess([string]$Path, [string]$User, [string]$Rights = 'F') {
    if (-not $User -or $User -match '^(NT AUTHORITY\\)?(SYSTEM|LocalSystem)$') { return }
    $ic = @(Invoke-NativeText { & icacls.exe $Path /grant "${User}:(OI)(CI)$Rights" /T /C })
    if ($LASTEXITCODE) { Write-Warn "icacls ${User}: $($ic -join ' ')" }
}

# Состояние Docker: missing (не установлен) | stopped (установлен, демон не отвечает) | ok
function Get-DockerState {
    if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) { return 'missing' }
    try { [void](Invoke-NativeText { & docker info }); if ($LASTEXITCODE -eq 0) { return 'ok' } } catch { }
    return 'stopped'
}
function Test-DockerReady { (Get-DockerState) -eq 'ok' }

# ── состояние инструментов: установщик, затем команда (data\catalog\state.tsv, data\docs\INDEX.md «Определение состояния инструментов») ──
# Get-ToolState КЛЮЧ → $null, если ключ не описан в state.tsv (проверка — по столбцу check), иначе объект Installed, Version, Source (installer|command),
# Broken (установщик знает, команда не отвечает), Probe (ok|fail|'' — отвечает ли служба: docker info). Источник 1 — id winget из state.tsv
# (winget list, а без winget — запись pkg в manifest-*.tsv); источник 2 — запуск команды (10 с) и разбор версии. Кеш на запуск; Reset-ToolState сбрасывает.
$script:TsCache = @{}
$script:WingetList = $null   # вывод одного «winget list» на весь выбор: по вызову на пакет это секунды на каждый пункт
function Reset-ToolState { $script:TsCache = @{}; $script:WingetList = $null; $script:KsMemo = @{} }
function Invoke-ToolCmd([string]$Exe, [string[]]$ToolArgs, [int]$TimeoutMs = 10000) {   # @{ Code; Text } — запуск не дольше 10 с, вывод целиком; Code -1 — не запустилась или зависла
    $cmd = Get-Command -Name $Exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { return @{ Code = -1; Text = '' } }
    try {
        $psi = New-Object -TypeName System.Diagnostics.ProcessStartInfo -ArgumentList $cmd.Source
        $psi.Arguments = (@($ToolArgs | ForEach-Object -Process { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' ')
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $so = $p.StandardOutput.ReadToEndAsync(); $se = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutMs)) { try { $p.Kill() } catch { $null = $_ }; return @{ Code = -1; Text = '' } }
        return @{ Code = $p.ExitCode; Text = ($so.Result + "`n" + $se.Result) }
    } catch { return @{ Code = -1; Text = '' } }
}
function Test-ToolInstaller([string]$Id) {   # id winget установлен: winget list, а без winget — запись pkg в журнале установок
    if (Get-Command -Name winget -CommandType Application -ErrorAction SilentlyContinue) {
        if ($null -eq $script:WingetList) {
            $r = Invoke-ToolCmd 'winget' @('list', '--source', 'winget', '--accept-source-agreements') 40000
            $script:WingetList = $(if ($r.Code -eq 0) { [string]$r.Text } else { '' })
        }
        return ($script:WingetList -match ('(?m)(^|\s)' + [regex]::Escape($Id) + '(\s|$)'))
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $script:RsState -Filter 'manifest-*.tsv' -File -ErrorAction SilentlyContinue)) {
        if (@(Get-Content -LiteralPath $f.FullName | Where-Object -FilterScript { $_ -like "pkg`t$Id`t*" -or $_ -eq "pkg`t$Id" }).Count) { return $true }
    }
    return $false
}
function Write-ToolStateLog([string]$Text) {
    try { Add-Content -Path (Get-InstallLog) -Value ('{0:yyyy-MM-dd HH:mm:ss} state: {1}' -f (Get-Date), $Text) -Encoding UTF8 } catch { $null = $_ }
}
function Get-ToolState([string]$Key) {
    $k = $Key.ToLowerInvariant()
    if ($script:TsCache.ContainsKey($k)) { return $script:TsCache[$k] }
    $row = @(Get-CatalogRows -Name 'state.tsv' | Where-Object -FilterScript { $_[0] -eq $k -and $_[1] -eq 'windows' } | Select-Object -First 1)
    if (-not $row.Count) { $script:TsCache[$k] = $null; return $null }
    $f = @($row[0]); $ids = @(([string]$f[2]).Split(' ') | Where-Object -FilterScript { $_ -and $_ -ne '-' }); $cmd = [string]$f[3]
    $va = @(([string]$f[4]).Split(' ') | Where-Object -FilterScript { $_ -and $_ -ne '-' }); $re = [string]$f[5]; $pa = @(([string]$f[6]).Split(' ') | Where-Object -FilterScript { $_ -and $_ -ne '-' })
    $inst = $false; foreach ($id in $ids) { if (Test-ToolInstaller $id) { $inst = $true; break } }
    $ver = ''; $probe = ''; $cmdok = $false
    $r = Invoke-ToolCmd $cmd $va
    if ($r.Code -eq 0) {
        $cmdok = $true
        if ($re -and $re -ne '-' -and $r.Text -match $re) { $ver = $Matches[0] }
        if ($pa.Count) { $pr = Invoke-ToolCmd $cmd $pa; $probe = $(if ($pr.Code -eq 0) { 'ok' } else { 'fail' }) }
    }
    $s = [pscustomobject]@{ Installed = $false; Version = ''; Source = ''; Broken = $false; Probe = $probe }
    if ($inst -and $cmdok) { $s.Installed = $true; $s.Source = 'installer'; $s.Version = $ver }
    elseif ($inst) { $s.Installed = $true; $s.Source = 'installer'; $s.Broken = $true }
    elseif ($cmdok) { $s.Installed = $true; $s.Source = 'command'; $s.Version = $ver }
    $script:TsCache[$k] = $s
    Write-ToolStateLog ("$k = $(if ($s.Installed) { 'стоит' } else { 'нет' }), версия $(if ($s.Version) { $s.Version } else { '?' }), источник $(if ($s.Source) { $s.Source } else { '-' })$(if ($s.Broken) { ', команда не отвечает' }), проба $(if ($s.Probe) { $s.Probe } else { '-' }), команда $cmd $($va -join ' ')")
    return $s
}
function Get-ToolStateNote($State) {   # подпись для меню: «уже установлено (установщик), 27.3.1» / «установлено, но не работает (установщик)» (+ «не отвечает»)
    $src = $(if ($State.Source -eq 'installer') { T menu.state_src_installer } else { T menu.state_src_command })
    $t = $(if ($State.Broken) { T menu.state_broken $src } elseif ($State.Version) { T menu.state_have $src $State.Version } else { T menu.state_have_nov $src })
    if ($State.Probe -eq 'fail') { $t += ' · ' + (T menu.state_probe_fail) }
    return $t
}

# ── WSL ──
# wsl.exe печатает в UTF-16 (в том числе по-русски), поэтому вывод читается в кодировке Unicode, а нули вычищаются. Признаки не зависят от языка:
#   wsl --status → строка вида «Версия по умолчанию: 2» / «Default Version: 2» (последнее число после двоеточия);
#   wsl -l -v    → строки «* Ubuntu   Running   2»: имя, состояние и версия 1 или 2 (заголовок без цифры в конце пропускается).
# WSL считается установленным, если есть дистрибутивы или `wsl --status` вернул 0 и назвал версию по умолчанию (наличие самой команды wsl.exe ничего не значит:
# заглушка есть и без компонента).
function Get-WslDefaultVersion([string]$Text) {   # «2» / «1» / '' — по тексту wsl --status
    foreach ($l in ($Text -split "`r?`n")) { if ($l -match ':\s*([12])\s*$') { return $Matches[1] } }
    return ''
}
function Get-WslDistros([string]$Text) {   # объекты Name, State, Version, Default — по тексту wsl -l -v
    $out = @()
    foreach ($l in ($Text -split "`r?`n")) {
        if ($l -match '^\s*(\*?)\s*(\S.*?)\s{2,}(\S+)\s+([12])\s*$') { $out += [pscustomobject]@{ Name = $Matches[2]; State = $Matches[3]; Version = $Matches[4]; Default = ($Matches[1] -eq '*') } }
    }
    return $out
}
function Invoke-WslText([string[]]$WslArgs) {   # @{ Code; Text } — вывод wsl.exe в виде обычного текста
    $old = $null
    try { $old = [Console]::OutputEncoding; [Console]::OutputEncoding = [Text.Encoding]::Unicode } catch { $old = $null }
    try {
        $lines = @(Invoke-NativeText { & wsl.exe @WslArgs })
        $code = $LASTEXITCODE
    } catch { return @{ Code = 1; Text = '' } }
    finally { if ($old) { try { [Console]::OutputEncoding = $old } catch { $null = $_ } } }
    return @{ Code = $code; Text = ((($lines -join "`n") -replace "`0", '')) }
}
$script:WslState = $null
function Get-WslState([switch]$Refresh) {   # @{ Installed; Version; Distros } — Version: версия по умолчанию или старшая у дистрибутивов
    if ($script:WslState -and -not $Refresh) { return $script:WslState }
    $s = @{ Installed = $false; Version = ''; Distros = @() }
    if (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) {
        $st = Invoke-WslText @('--status')
        $lv = Invoke-WslText @('--list', '--verbose')
        $s.Distros = @(Get-WslDistros $lv.Text)
        $dv = $(if ($st.Code -eq 0) { Get-WslDefaultVersion $st.Text } else { '' })
        if ($s.Distros.Count -or $dv) {
            $s.Installed = $true
            $s.Version = $(if ($dv) { $dv } else { [string](@($s.Distros | ForEach-Object -Process { [int]$_.Version } | Measure-Object -Maximum).Maximum) })
        }
    }
    $script:WslState = $s
    return $s
}
function Test-WslInstalled { return [bool](Get-WslState).Installed }

# ОС контейнеров, с которыми сейчас работает Docker: linux | windows
function Get-DockerOs { try { ((& docker info --format '{{.OSType}}') | Select-Object -First 1).Trim() } catch { '' } }

$script:DockerInstallHint = 'Установите Docker Desktop: .\Prepare-Env.ps1 -Docker (или winget install --exact --id Docker.DockerDesktop --source winget; либо скачайте установщик с https://www.docker.com/products/docker-desktop/), затем перезагрузите хост, запустите Docker Desktop и выберите нужный режим контейнеров. Docker Desktop использует WSL 2: при необходимости сначала .\Prepare-Env.ps1 -Wsl. Без Docker используйте нативный режим (-Mode Native).'
$script:WslInstallHint = 'Установите WSL: wsl --install --no-distribution (затем wsl --install --distribution Ubuntu) или .\Prepare-Env.ps1 -Wsl; потребуется перезагрузка. Нужна Windows 10 2004+ / Windows 11 / Server 2022+ и включённая виртуализация в BIOS/UEFI.'

# Вопрос да/нет; без консоли для ответа (RUNNER_NONINTERACTIVE=1, служба, этап меню с пустым stdin) — всегда «нет» и строка об этом.
# Раньше Read-Host на пустом stdin возвращал пустую строку, и срабатывал ответ по умолчанию «да» без участия человека.
function Read-Confirm([string]$Question, [bool]$Default = $true) {
    $redirected = try { [Console]::IsInputRedirected } catch { $true }
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive -or $redirected) {
        Write-Warn "$Question — $(T common.no_console_answer_no)"
        return $false
    }
    try { $a = Read-Host -Prompt "$Question [$(if ($Default) { 'Y/n' } else { 'y/N' })]" } catch { return $false }
    if (-not $a) { return $Default }
    return ($a -match '^(y|yes|д|да)$')
}

# Windows PowerShell 5.1: Install-Module сначала спрашивает про провайдер NuGet и «недоверенный репозиторий».
# Без консоли такой вопрос падает или ждёт; ставим провайдер и доверие к PSGallery заранее, без вопросов.
function Initialize-PsGallery {
    if ($script:PsGalleryReady) { return }; $script:PsGalleryReady = $true
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) { Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope AllUsers -Force -Confirm:$false | Out-Null }
        Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    } catch { Write-Warn "PSGallery: $($_.Exception.Message)" }
}

# --- winget ---------------------------------------------------------------
# Всегда указываем --source winget: иначе winget ищет и в msstore, и если тот недоступен
# (ошибка сертификата 0x8A15005E из-за прокси/антивируса с TLS-инспекцией), установка падает целиком.
$script:WingetFailed = New-Object -TypeName System.Collections.Generic.List[string]
$script:WingetRebootNeeded = $false
# Коды возврата winget — data\catalog\winget-codes.tsv: ok (успех, в т.ч. «нет обновления» и «уже установлено»), reboot (нужна перезагрузка),
# cert (ошибка сертификата источника). Hex из таблицы приводится к Int32, как приходит код процесса.
function ConvertTo-ExitCode([string]$Hex) { [int][BitConverter]::ToInt32([BitConverter]::GetBytes([Convert]::ToUInt32($Hex.Substring(2), 16)), 0) }
function Get-WingetCodes([string]$Kind) { @(Get-CatalogRows -Name 'winget-codes.tsv' | Where-Object -FilterScript { $_[0] -eq $Kind } | ForEach-Object -Process { ConvertTo-ExitCode $_[1] }) }
$script:WingetOkCodes = Get-WingetCodes 'ok'
$script:WingetRebootCodes = Get-WingetCodes 'reboot'
$script:WingetCertCode = (Get-WingetCodes 'cert')[0]
$script:WingetExtraArgs = $null

function Get-WingetCommonArgs {
    if ($null -eq $script:WingetExtraArgs) {
        # Ключи есть не во всех версиях winget (неизвестный ключ ломает команду), поэтому проверяем по справке:
        # --disable-interactivity — winget 1.4+, --no-progress — в новых версиях (прогресс-бары и спиннер не печатаются).
        $help = try { & winget install --help | Out-String } catch { '' }
        $script:WingetExtraArgs = @(@('--disable-interactivity', '--no-progress') | Where-Object -FilterScript { $help -match [regex]::Escape($_) })
    }
    $a = @('--source','winget') + $script:WingetExtraArgs
    return ,$a
}

# Установка пакета из источника winget. $true — установлен (или уже был); при ошибке пакет попадает в $script:WingetFailed.
# На экране: команда и одна строка результата; полный вывод winget — в логе (Get-InstallLog).
# Ключи согласия (--accept-package-agreements, --accept-source-agreements) — только с согласия пользователя: общего
# (Test-License 'winget'), условий текущего шага ($script:Sec.LicOk) или переданного $Agree (условия уже приняты вызывающим).
function Invoke-WingetInstall([string]$Id, [string]$Override = '', [bool]$Agree = $false) {
    $a = @('install','--id',$Id,'--exact','--silent') + (Get-WingetCommonArgs)
    if ($Agree -or ($script:Sec -and $script:Sec.LicOk) -or (Test-License 'winget')) { $a += @('--accept-package-agreements','--accept-source-agreements') }
    if ($Override) { $a += @('--override',$Override) }
    $r = Invoke-Logged 'winget' $a
    $code = $r.Code
    if ($code -eq 0) { Write-CmdResult 'ok' $r; Add-ManifestEntry 'pkg' $Id; return $true }   # новый пакет — в журнал для удаления
    if ($script:WingetOkCodes -contains $code) { Write-CmdResult 'present' $r; return $true }
    if ($script:WingetRebootCodes -contains $code) { $script:WingetRebootNeeded = $true; Write-CmdResult 'reboot' $r; return $true }
    Write-CmdResult 'fail' $r
    if ($code -eq $script:WingetCertCode) {
        Write-Warn "$Id`: сертификат сервера не прошёл проверку. Обычно это прокси или антивирус, подменяющий HTTPS. Добавьте исключение для winget / *.cdn.winget.microsoft.com или установите пакет вручную."
    }
    if (-not $script:WingetFailed.Contains($Id)) { $script:WingetFailed.Add($Id) }
    return $false
}

# Установка Docker Desktop через winget. $true — команда выполнена; перезагрузка и первый запуск всё равно нужны.
function Install-DockerDesktop {
    if (-not (Get-Command -Name winget -ErrorAction SilentlyContinue)) { Write-Warn "winget не найден, автоматическая установка невозможна. $script:DockerInstallHint"; return $false }
    if (-not (Test-WslInstalled)) { Write-Warn 'WSL не установлен: Docker Desktop (бэкенд WSL 2) может не запуститься. Рекомендуется сначала установить WSL.'; if (Read-Confirm 'Установить WSL сейчас?') { [void](Install-Wsl) } }
    if (-not (Test-License 'docker')) { Write-Warn (T common.docker_desktop_not_installed); return $false }
    Write-Step (T common.installing_docker_desktop_winget)
    if (-not (Invoke-WingetInstall 'Docker.DockerDesktop' '' $true)) { Write-Warn $script:DockerInstallHint; return $false }
    Write-Warn 'Docker Desktop установлен. Дальше: перезагрузите хост, запустите Docker Desktop, примите лицензию и дождитесь «Engine running». Группа docker-users создана установщиком: добавьте в неё нужных пользователей (Add-LocalGroupMember -Group docker-users -Member NAME) и попросите их перелогиниться.'
    return $true
}

# Установка дистрибутива WSL. Сначала --web-download (загрузка с GitHub, а не из Microsoft Store:
# работает, когда источник msstore недоступен), на старых wsl.exe без этого ключа — обычная установка.
function Install-WslDistro([string]$Name = 'Ubuntu') {
    # --no-launch: не запускать дистрибутив сразу — его первый запуск спрашивает имя и пароль пользователя Linux,
    # а у этапа меню нет консоли (вопрос завис бы). Этот ввод делает человек при первом запуске Ubuntu.
    & wsl.exe --install --distribution $Name --web-download --no-launch
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install --distribution $Name --no-launch }
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install --distribution $Name }
    if ($LASTEXITCODE -ne 0) { Write-Warn "wsl --install --distribution $Name вернул код $LASTEXITCODE"; return $false }
    Write-Warn (T common.your_input_needed_start "$Name")
    return $true
}

# Включение WSL. $true — выполнено; нужна перезагрузка.
function Install-Wsl {
    Write-Step 'Включаю WSL'
    try {
        if (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) { Invoke-Cmd wsl.exe --install --no-distribution; if ($LASTEXITCODE -ne 0) { throw "wsl --install вернул код $LASTEXITCODE" } }
        else {
            Invoke-Cmd dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
            Invoke-Cmd dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
        }
    } catch { Write-Warn "Автоматическая установка WSL не удалась ($($_.Exception.Message)). $script:WslInstallHint"; return $false }
    $script:WslState = $null
    Write-Warn 'WSL включён. Перезагрузите хост, затем при необходимости установите дистрибутив: wsl --install --distribution Ubuntu.'
    return $true
}

# Запустить Docker Desktop и подождать демон (до 3 минут)
function Start-DockerDesktop {
    $exe = Join-Path -Path $env:ProgramFiles -ChildPath 'Docker\Docker\Docker Desktop.exe'
    if (-not (Test-Path -Path $exe)) { return $false }
    Write-Step 'Запускаю Docker Desktop и жду готовности демона (до 3 минут)'
    Start-Process -FilePath $exe
    for ($i = 0; $i -lt 36; $i++) { Start-Sleep -Seconds 5; if (Test-DockerReady) { return $true } }
    return $false
}

# Переключить Docker Desktop между Linux и Windows контейнерами ($Os: linux|windows)
function Switch-DockerOs([string]$Os) {
    $cli = Join-Path -Path $env:ProgramFiles -ChildPath 'Docker\Docker\DockerCli.exe'
    if (-not (Test-Path -Path $cli)) { return $false }
    Write-Step "Переключаю Docker Desktop на $Os-контейнеры"
    & $cli -SwitchDaemon
    for ($i = 0; $i -lt 24; $i++) { Start-Sleep -Seconds 5; if ((Test-DockerReady) -and (Get-DockerOs) -eq $Os) { return $true } }
    return $false
}

# Базовые образы Windows-контейнеров (servercore) — только с согласия пользователя
function Assert-WinContainerLicense {
    if (-not (Test-License 'wincontainer')) { throw (T common.windows_container_base_image) }
}
# Docker готов к работе (демон отвечает, режим контейнеров совпадает с $Os). Если нет — предлагает установить/запустить/переключить.
function Assert-Docker([string]$Os = '') {
    if ($Os -eq 'windows') { Assert-WinContainerLicense }
    switch (Get-DockerState) {
        'missing' {
            if (Read-Confirm 'Docker не установлен. Установить Docker Desktop сейчас?') {
                if (Install-DockerDesktop) { throw 'Docker Desktop установлен, но для работы нужна перезагрузка и первый запуск. Выполните их и повторите команду.' }
            }
            throw "Docker не установлен. $script:DockerInstallHint"
        }
        'stopped' {
            if (-not ((Read-Confirm 'Docker установлен, но не запущен. Запустить Docker Desktop сейчас?') -and (Start-DockerDesktop))) {
                throw 'Docker установлен, но не запущен. Запустите Docker Desktop, дождитесь статуса «Engine running» и повторите.'
            }
        }
    }
    if ($Os) {
        $cur = Get-DockerOs
        if ($cur -and $cur -ne $Os) {
            $sw = if ($Os -eq 'windows') { 'Switch to Windows containers' } else { 'Switch to Linux containers' }
            if ((Read-Confirm "Docker сейчас в режиме $cur-контейнеров, а нужен $Os. Переключить автоматически?") -and (Switch-DockerOs $Os)) { return }
            throw "Docker сейчас работает в режиме $cur-контейнеров, а нужен $Os. В трее Docker Desktop выберите «$sw» (или: & `"`$env:ProgramFiles\Docker\Docker\DockerCli.exe`" -SwitchDaemon)."
        }
    }
}

# docker с показом команды и строкой результата; вывод (в т.ч. длинный лог docker build) — в журнал установки
function Invoke-Docker {
    [string[]]$a = @($args | ForEach-Object -Process { [string]$_ })
    $r = Invoke-Logged 'docker' $a
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    if ($r.Code) { throw "docker $($a[0]) завершился с кодом $($r.Code)" }
}

function Write-EnvFile([string]$Path, [string[]]$Lines) {
    # Сначала создаём пустой файл и закрываем доступ, и только потом пишем секреты
    [IO.File]::WriteAllText($Path, '')
    $ic = @(Invoke-NativeText { & icacls.exe $Path /inheritance:r /grant:r "$($env:USERNAME):F" "SYSTEM:F" "Administrators:F" })
    if ($LASTEXITCODE) { Remove-Item -Path $Path -Force -ErrorAction SilentlyContinue; throw "Не удалось ограничить доступ к $Path (icacls код $LASTEXITCODE): $($ic -join ' ')" }
    [IO.File]::WriteAllLines($Path, $Lines, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false))
}

# Маркер установки (режим, контейнер, задача, площадка, учётная запись) и запись в реестре раннеров
function Set-Marker([string]$Dir, [string]$Mode, [string]$Container = '', [string]$Ephemeral = '', [string]$User = '') {
    $plat = [string](Get-Variable -Name RunnerForge -Scope Script -ValueOnly -ErrorAction SilentlyContinue)   # задаёт Initialize-RunnerScript
    if (-not $plat) { $plat = ((Split-Path -Path $MyInvocation.ScriptName -Leaf) -replace '-Runner\.ps1$', '').ToLowerInvariant() }
    if (-not $User) { $User = [string](Get-Variable -Name RunAsAccount -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    if (-not $User) { $User = [string](Get-Variable -Name ServiceUser -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    Set-Content -Path (Join-Path -Path $Dir -ChildPath '.runner-setup') -Value @("MODE=$Mode", "CONTAINER=$Container", "EPHEMERAL=$Ephemeral", "PLATFORM=$plat", "USER=$User")
    $base = Get-RunnerBase $Dir
    Add-RunnerRegistry $plat $User $base
}

# ---------- ссылка на репозиторий и токен self-hosted раннера ----------
. "$PSScriptRoot\Forge.ps1"
. "$PSScriptRoot\Detect.ps1"   # определение стека по репозиторию (детектор), data\docs\installer-flow.md
# -Repo: из ссылки или owner/repo — URL регистрации, имя и папка (если не заданы явно). Возвращает разобранную ссылку или $null.
function Resolve-RepoParams([string]$Repo, [string]$Plat, [Collections.IDictionary]$Bound, [ref]$Url, [ref]$Name, [ref]$Folder) {
    if (-not $Repo) { return $null }
    $r = ConvertFrom-RepoRef $Repo $Plat
    if (-not $r.Ok) { throw "-Repo: $($r.Err)" }
    if ($r.Plat -ne $Plat) { throw (T common.link_points_but_this "$($r.Plat)" "$Plat") }
    if (-not $Bound.ContainsKey('Url')) { $Url.Value = $(if ($Plat -eq 'github') { $r.Url } else { $r.Server }) }
    if (-not $Bound.ContainsKey('Name')) { $Name.Value = $r.Name }
    if (-not $Bound.ContainsKey('Folder') -and -not $Bound.ContainsKey('Dir')) { $Folder.Value = $r.Name }
    return $r
}
# Сервер и путь для API: из -Repo или из -Url (GitHub: https://host/owner[/repo])
function Get-RegTarget([string]$Plat, $RepoInfo, [string]$Url) {
    if ($RepoInfo) { return @{ Server = $RepoInfo.Server; Path = $RepoInfo.Path } }
    if ($Plat -eq 'github') { return (Split-RegUrl $Url) }
    return @{ Server = $Url.TrimEnd('/'); Path = '' }
}
# Токен self-hosted раннера: заданный (-Token / RUNNER_TOKEN) или полученный через API (RUNNER_API_TOKEN, вход gh)
function Resolve-RegToken([string]$Token, [string]$Plat, $Target, [string]$Name) {
    if ($Token) { return $Token }
    if (-not $Target.Path) { throw (T common.need_token_or_runner_2) }
    switch (Get-ForgeAuthKind $Plat $Target.Server) {
        'api' { Write-Step "$(T common.getting_self_hosted_runner) ($($Target.Path))" }
        'gh' { Write-Step "$(T common.getting_self_hosted_runner_2) ($($Target.Path))" }
        default { throw (T common.need_token_runner_token_2) }
    }
    return (Get-ForgeRegToken $Plat $Target.Server $Target.Path $Name)
}

# ---------- одноразовые (ephemeral) раннеры ----------
# Задача планировщика с циклом «свежая регистрация → одно задание → снова». Секреты (личный токен (PAT) или токен self-hosted раннера) лежат
# в %ProgramData%\runner-setup\ЗАДАЧА\secrets.json; доступ — Administrators, SYSTEM и учётная запись задачи.
# Перед вызовом раннера секреты убираются из окружения, чтобы задания их не унаследовали.
function ConvertTo-PsLiteral([string]$s) { "'" + ($s -replace "'", "''") + "'" }
function ConvertTo-PsArray([string[]]$a) { '@(' + ((@($a) | ForEach-Object -Process { ConvertTo-PsLiteral $_ }) -join ', ') + ')' }
function Get-EphemeralDir([string]$Task) { Join-Path -Path $env:ProgramData -ChildPath "runner-setup\$Task" }
# Install-EphemeralTask ЗАДАЧА RUNAS УЧЁТКА ПАРОЛЬ КАТАЛОГ ТЕЛО @{секреты}. RUNAS: Virtual | System | User (см. Resolve-RunAs).
# В теле доступна функция Get-RegTokenNow (свежий токен self-hosted раннера).
function Install-EphemeralTask([string]$Task, [string]$RunAs, [string]$Account, [string]$Password, [string]$WorkDir, [string]$Body, [hashtable]$Secrets) {
    $d = Get-EphemeralDir $Task
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    # сначала только SYSTEM и Administrators; учётной записи задачи права выдаются после регистрации задачи (её SID появляется тогда)
    $ic = @(Invoke-NativeText { & icacls.exe $d /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' })
    if ($LASTEXITCODE) { throw "Не удалось ограничить доступ к $d (icacls код $LASTEXITCODE): $($ic -join ' ')" }
    Copy-Item -Path "$PSScriptRoot\Forge.ps1", "$PSScriptRoot\Lang.ps1" -Destination $d -Force
    New-Item -ItemType Directory -Force -Path (Join-Path -Path $d -ChildPath 'lang') | Out-Null
    Copy-Item -Path (Join-Path -Path $script:LangDir -ChildPath '*.lang') -Destination (Join-Path -Path $d -ChildPath 'lang') -Force
    [IO.File]::WriteAllText((Join-Path -Path $d -ChildPath 'secrets.json'), ($Secrets | ConvertTo-Json), (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false))
    $loop = @"
# Цикл одноразового раннера (задача $Task): свежая регистрация → одно задание → снова. Создан runner-setup.
`$ErrorActionPreference = 'Stop'
`$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
. '$($d -replace "'", "''")\Forge.ps1'
`$S = Get-Content -Raw -LiteralPath '$($d -replace "'", "''")\secrets.json' | ConvertFrom-Json
function Get-RegTokenNow {
    foreach (`$p in `$S.PSObject.Properties) { if (`$p.Value) { Set-Item -Path "Env:\`$(`$p.Name)" -Value ([string]`$p.Value) } }
    try { return (Get-ForgeRegToken `$S.T_PLAT `$S.T_SERVER `$S.T_PATH `$S.R_NAME) }
    finally { foreach (`$p in `$S.PSObject.Properties) { Remove-Item -Path "Env:\`$(`$p.Name)" -ErrorAction SilentlyContinue } }
}
Start-Transcript -Path '$($d -replace "'", "''")\ephemeral.log' -Append | Out-Null
Set-Location -LiteralPath '$($WorkDir -replace "'", "''")'
while (`$true) {
    try {
$Body
    } catch { Write-Host -Object "[!] `$(`$_.Exception.Message)"; Start-Sleep -Seconds 30 }
    Start-Sleep -Seconds 3
}
"@
    [IO.File]::WriteAllText((Join-Path -Path $d -ChildPath 'loop.ps1'), $loop, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $true))
    $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$d\loop.ps1`"" -WorkingDirectory $WorkDir
    $id = Register-RunnerTask $Task $act $RunAs $Account $Password
    if ($RunAs -ne 'System') {
        # учётке задачи: чтение секретов и цикла, запись только в свой журнал, полный доступ к каталогу раннера
        $log = Join-Path -Path $d -ChildPath 'ephemeral.log'; if (-not (Test-Path -LiteralPath $log)) { [IO.File]::WriteAllText($log, '') }
        $ic = @(Invoke-NativeText { & icacls.exe $d /grant "$($id):(OI)(CI)RX" })
        if ($LASTEXITCODE) { throw "Не удалось выдать $id доступ к $d (icacls код $LASTEXITCODE): $($ic -join ' ')" }
        [void](Invoke-NativeText { & icacls.exe $log /grant "$($id):M" })
        Grant-DirAccess $WorkDir $id
    }
    Start-ScheduledTask -TaskName $Task
    Write-Step (T common.task_started_log_ephemeral "$Task" "$d")
}
# Процессы, запущенные из каталога раннера (или с ним в командной строке): после остановки задачи их надо добить
function Stop-ProcessUnder([string]$Dir) {
    if (-not $Dir) { return }
    Get-CimInstance -ClassName Win32_Process -ErrorAction SilentlyContinue | Where-Object -FilterScript { ($_.ExecutablePath -and $_.ExecutablePath -like "$Dir\*") -or ($_.CommandLine -and $_.CommandLine -like "*$Dir\*") } |
        Where-Object -FilterScript { $_.ProcessId -ne $PID } | ForEach-Object -Process { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
# Остановить и удалить задачу; возвращает её секреты (для снятия регистрации) или $null
function Remove-EphemeralTask([string]$Task) {
    Stop-ScheduledTask -TaskName $Task -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue
    $d = Get-EphemeralDir $Task; $s = $null
    if (Test-Path -Path "$d\secrets.json") { $s = Get-Content -Raw -Path "$d\secrets.json" | ConvertFrom-Json }
    Remove-Item -Recurse -Force -Path $d -ErrorAction SilentlyContinue
    return $s
}
function Get-Marker([string]$Dir, [string]$Key) {
    $f = Join-Path -Path $Dir -ChildPath '.runner-setup'
    if (-not (Test-Path -Path $f)) { return '' }
    $l = Get-Content -Path $f | Where-Object -FilterScript { $_ -like "$Key=*" } | Select-Object -First 1
    if ($l) { $l.Substring($Key.Length + 1) } else { '' }
}

# Путь уже установленного раннера с тем же именем и площадкой (нативного или Docker), иначе $null.
function Find-ExistingRunner([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $base = Resolve-RunnerDir $Platform $Dir $Folder $User $false $false
    foreach ($d in @($base) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $base -ChildPath $_ })) {
        if (Test-Path -Path (Join-Path -Path $d -ChildPath '.runner-setup')) { return $base }
    }
    return $null
}
function Assert-RunnerNotExists([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $e = Find-ExistingRunner $Platform $Dir $Folder $User
    if ($e) {
        throw "Раннер с таким именем и площадкой уже существует: $e. Выберите другое имя (-Folder NAME) или сначала удалите текущий раннер (-Action Remove)."
    }
}

# ---------- учётная запись службы: пароль и проверка входа ----------
# Пароль никогда не передаётся параметром: только переменная окружения RUNNER_SERVICE_PASSWORD
# или файл -ServicePasswordFile (доступ только у владельца, Administrators и SYSTEM).
function Get-ServicePassword([string]$File) {
    if ($File) {
        if (-not (Test-Path -Path $File)) { throw "Файл с паролем не найден: $File" }
        $allowed = @('NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators', [Security.Principal.WindowsIdentity]::GetCurrent().Name)
        $extra = (Get-Acl -LiteralPath $File).Access | Where-Object -FilterScript { $_.AccessControlType -eq 'Allow' -and $allowed -notcontains $_.IdentityReference.Value }
        if ($extra) { throw "Файл с паролем доступен другим пользователям ($($extra[0].IdentityReference)). Оставьте доступ только владельцу, Administrators и SYSTEM (аналог chmod 600)." }
        return (Get-Content -Path $File -TotalCount 1)
    }
    return $env:RUNNER_SERVICE_PASSWORD
}

# Проверка пары логин/пароль через LogonUser (advapi32); тип 3 — сетевой вход, права «вход как служба» не нужны.
function Test-WindowsLogon([string]$User, [string]$Password) {
    if (-not ('RunnerSetup.NativeLogon' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeLogon -MemberDefinition @'
[DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool LogonUser(string user, string domain, string password, int logonType, int provider, out IntPtr token);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool CloseHandle(IntPtr handle);
'@
    }
    $domain = '.'; $name = $User
    if ($User -match '^(?<d>[^\\]+)\\(?<n>.+)$') { $domain = $Matches.d; $name = $Matches.n; if ($domain -eq $env:COMPUTERNAME) { $domain = '.' } }
    elseif ($User -match '@') { $domain = $null }
    $token = [IntPtr]::Zero
    $ok = [RunnerSetup.NativeLogon]::LogonUser($name, $domain, $Password, 3, 0, [ref]$token)
    if ($ok) { [void][RunnerSetup.NativeLogon]::CloseHandle($token) }
    return $ok
}

# Встроенные учётные записи не требуют пароля.
function Test-BuiltinAccount([string]$User) { $User -match '^(NT AUTHORITY\\|NT SERVICE\\|NT TASK\\)|^(LocalSystem|SYSTEM|LocalService|NetworkService|NETWORK SERVICE|LOCAL SERVICE)$' }

# ---------- от чьего имени работает раннер (-RunAs) ----------
# Virtual (по умолчанию) — служебная учётная запись без пароля и без прав администратора: у службы — виртуальная
#   NT SERVICE\<служба> (права на каталоги выдаются ей явно); у задачи планировщика (Gitea, одноразовые раннеры) —
#   NETWORK SERVICE с собственным SID задачи NT TASK\<задача>: виртуальные учётки служб планировщик не поддерживает.
# System — NT AUTHORITY\SYSTEM: полный доступ к хосту, только с предупреждением.
# User — -ServiceUser (локальный или доменный пользователь, gMSA) с паролем; текущий пользователь не рекомендуется.
# Без -RunAs: по -ServiceUser (пусто — Virtual; NT SERVICE\…, NETWORK SERVICE — Virtual; SYSTEM — System; иначе User).
function Resolve-RunAs([string]$RunAs, [string]$ServiceUser) {
    if ($RunAs) {
        if ($RunAs -eq 'User' -and -not $ServiceUser) { throw (T common.runas_user_needs_serviceuser) }
        return $RunAs
    }
    if (-not $ServiceUser -or $ServiceUser -match '^(NT SERVICE|NT TASK)\\|^(NT AUTHORITY\\)?(NETWORK SERVICE|NetworkService)$') { return 'Virtual' }
    if ($ServiceUser -match '^(NT AUTHORITY\\)?(SYSTEM|LocalSystem)$') { return 'System' }
    return 'User'
}
# Описание учётной записи для вывода; System и текущий пользователь — с предупреждением
function Write-RunAs([string]$RunAs, [string]$User) {
    switch ($RunAs) {
        'System' { Write-Warn (T common.account_nt_authority_system) }
        'Virtual' { Write-Step (T common.account_service_account_nt) }
        default {
            Write-Step "$(T common.account): $User"
            if ($User -ieq "$env:USERDOMAIN\$env:USERNAME" -or $User -ieq $env:USERNAME) { Write-Warn (T common.current_user_not_recommended) }
            try {
                $sid = (New-Object -TypeName Security.Principal.NTAccount -ArgumentList ($User)).Translate([Security.Principal.SecurityIdentifier]).Value
                $adm = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | Where-Object -FilterScript { $_.SID.Value -eq $sid })
                if ($adm.Count) { Write-Warn (T common.administrators_jobs_get_admin "$User") }
            } catch { }
        }
    }
}
# Задача планировщика раннера (запуск при старте, перезапуск при сбое) от учётной записи RUNAS.
# Возвращает учётку, которой выдавать права на каталоги.
function Register-RunnerTask([string]$Task, $Action, [string]$RunAs, [string]$User, [string]$Password) {
    $trg = New-ScheduledTaskTrigger -AtStartup
    $set = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable
    switch ($RunAs) {
        'User' {
            if (-not $Password) { throw 'Для учётной записи задачи нужен пароль (RUNNER_SERVICE_PASSWORD или -ServicePasswordFile)' }
            Register-ScheduledTask -TaskName $Task -Action $Action -Trigger $trg -Settings $set -User $User -Password $Password -RunLevel Highest -Force | Out-Null
            $script:RunAsAccount = $User
            return $User
        }
        'Virtual' {
            # NETWORK SERVICE без повышения; Unrestricted добавляет в токен SID задачи NT TASK\<задача> — права выдаются ему
            $prn = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\NETWORK SERVICE' -LogonType ServiceAccount -RunLevel Limited -ProcessTokenSidType Unrestricted
            Register-ScheduledTask -TaskName $Task -Action $Action -Trigger $trg -Principal $prn -Settings $set -Force | Out-Null
            $id = "NT TASK\$Task"
            try { [void](New-Object -TypeName Security.Principal.NTAccount -ArgumentList ($id)).Translate([Security.Principal.SecurityIdentifier]) }
            catch {
                Write-Warn (T common.task_sid_unavailable_rights "$id")
                $id = 'NT AUTHORITY\NETWORK SERVICE'
            }
            $script:RunAsAccount = $id
            return $id
        }
        default {
            $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
            Register-ScheduledTask -TaskName $Task -Action $Action -Trigger $trg -Principal $prn -Settings $set -Force | Out-Null
            $script:RunAsAccount = 'NT AUTHORITY\SYSTEM'
            return 'NT AUTHORITY\SYSTEM'
        }
    }
}
# Перевести установленную службу на учётку без пароля: виртуальную NT SERVICE\<служба> или LocalSystem.
# Права на каталоги ($Full — полный доступ, $Read — чтение и запуск) выдаются ей явно; служба перезапускается.
function Set-ServiceAccount([string]$Service, [string]$Account, [string[]]$Full = @(), [string[]]$Read = @()) {
    if (-not $Account) { $Account = "NT SERVICE\$Service" }
    Stop-Service -Name $Service -Force -ErrorAction SilentlyContinue
    Invoke-Cmd sc.exe config $Service obj= $Account
    if ($LASTEXITCODE) { throw "sc.exe config $Service obj= ${Account}: $LASTEXITCODE" }
    foreach ($p in $Full) { Grant-DirAccess $p $Account 'F' }
    foreach ($p in $Read) { Grant-DirAccess $p $Account 'RX' }
    Start-Service -Name $Service
    $script:RunAsAccount = $Account
    Write-Step "$(T common.service) ${Service}: $Account"
}

# Проверка учётной записи службы перед установкой: пароль обязателен, вход должен проходить.
function Assert-ServiceAccount([string]$User, [string]$Password) {
    if (-not $User) { return }
    if (Test-BuiltinAccount $User) { Write-Step "Учётная запись $User встроенная: пароль и проверка входа не нужны"; return }
    if (-not $Password) { throw "Для учётной записи $User нужен пароль: переменная RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки)." }
    if (-not (Test-WindowsLogon $User $Password)) { throw "Не удалось войти от имени ${User}: неверный пароль, учётная запись не существует, отключена или заблокирована." }
    Write-Step "Вход от имени $User проверен"
}
# Выдать учётной записи право «Вход в качестве службы» (SeServiceLogonRight) через LSA API (LsaAddAccountRights).
# secedit /configure не используется: он падает с кодом 1 на экспортированном шаблоне (локализованные/неразрешимые SID, права на %TEMP\%) и скрывает причину.
function Grant-LogonAsService([string]$Account) {
    $sid = (New-Object -TypeName Security.Principal.NTAccount -ArgumentList ($Account)).Translate([Security.Principal.SecurityIdentifier])
    if (-not ('RunnerSetup.NativeLsa' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeLsa -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public int Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public string Buffer; }
[DllImport("advapi32.dll")] public static extern uint LsaOpenPolicy(IntPtr systemName, ref LSA_OBJECT_ATTRIBUTES attrs, int access, out IntPtr policy);
[DllImport("advapi32.dll")] public static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid, LSA_UNICODE_STRING[] rights, int count);
[DllImport("advapi32.dll")] public static extern uint LsaClose(IntPtr policy);
[DllImport("advapi32.dll")] public static extern int LsaNtStatusToWinError(uint status);
public static void AddRight(byte[] sid, string right) {
    var attrs = new LSA_OBJECT_ATTRIBUTES(); attrs.Length = Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
    IntPtr policy;
    uint st = LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x810, out policy); // POLICY_CREATE_ACCOUNT | POLICY_LOOKUP_NAMES
    if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
    try {
        var r = new LSA_UNICODE_STRING { Buffer = right, Length = (ushort)(right.Length * 2), MaximumLength = (ushort)(right.Length * 2 + 2) };
        st = LsaAddAccountRights(policy, sid, new[] { r }, 1);
        if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
    } finally { LsaClose(policy); }
}
'@ -UsingNamespace 'System.Runtime.InteropServices'
    }
    $bytes = New-Object -TypeName byte[] -ArgumentList $sid.BinaryLength
    $sid.GetBinaryForm($bytes, 0)
    [RunnerSetup.NativeLsa]::AddRight($bytes, 'SeServiceLogonRight')
    Write-Step "Право «Вход в качестве службы» выдано: $Account"
}
# Создать локального пользователя для раннера. Пароль — SecureString. Группы: Administrators / docker-users по флагам.
function New-RunnerUser([string]$Name, [Security.SecureString]$Password, [bool]$Admin, [bool]$DockerUsers) {
    if (Get-LocalUser -Name $Name -ErrorAction SilentlyContinue) { throw "Пользователь $Name уже существует" }
    Write-Step "Создаю локального пользователя $Name"
    New-LocalUser -Name $Name -Password $Password -PasswordNeverExpires -UserMayNotChangePassword -Description 'CI runner' | Out-Null
    if ($Admin) {
        $adm = ([Security.Principal.SecurityIdentifier]'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        Add-LocalGroupMember -Group $adm -Member $Name; Write-Step "Добавлен в $adm"
    }
    if ($DockerUsers) {
        if (Get-LocalGroup -Name 'docker-users' -ErrorAction SilentlyContinue) { Add-LocalGroupMember -Group 'docker-users' -Member $Name; Write-Step 'Добавлен в docker-users' }
        else { Write-Warn 'Группа docker-users не найдена: Docker Desktop ещё не установлен (это нормально). Она появится после установки (.\Prepare-Env.ps1 -Docker); затем добавьте пользователя: Add-LocalGroupMember -Group docker-users -Member NAME' }
    }
    try { Grant-LogonAsService "$env:COMPUTERNAME\$Name" }
    catch { Write-Warn "Не удалось выдать право «Вход в качестве службы» ($($_.Exception.Message)): выдайте его вручную (secpol.msc -> Локальные политики -> Назначение прав пользователя)" }
}


# ---------- состояние runner-setup: реестр раннеров, журнал установленного (manifest), место на диске ----------
# %ProgramData%\runner-setup\state\runners.tsv — площадка, учётная запись, каталог раннера.
# manifest-all.tsv (для всех пользователей) или manifest-user-ИМЯ.tsv:
#   pkg<TAB>id winget · path<TAB>путь · env<TAB>имя<TAB>Machine|SID · pathentry<TAB>каталог<TAB>Machine|SID
$script:RsState = Join-Path -Path $env:ProgramData -ChildPath 'runner-setup\state'
$script:SizesFile = Join-Path -Path $script:CatalogDir -ChildPath 'packages.tsv'
# Стеки с несколькими версиями из data\catalog\versions.tsv (порядок — как в файле): Key (с заглавной: Pythons, Node …), Param, Name,
# Opts и Sel (через пробел, список Windows), MenuDefault, Pref, List (набор без списка, через запятую); «-» в таблице — пустая строка
function Get-VersionStacks {
    foreach ($r in (Get-CatalogRows -Name 'versions.tsv')) {
        $v = @($r | ForEach-Object -Process { if ($_ -eq '-') { '' } else { $_ } })
        [pscustomobject]@{
            Key = $v[0].Substring(0, 1).ToUpperInvariant() + $v[0].Substring(1); Param = $v[2]; Name = $v[3]
            Opts = $v[5]; Sel = $v[7]; MenuDefault = $v[8]; Pref = $v[9]; List = $v[11]
        }
    }
}
$script:Manifest = $null
function Add-RunnerRegistry([string]$Plat, [string]$User, [string]$Dir) {
    New-Item -ItemType Directory -Force -Path $script:RsState | Out-Null
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'; $l = "$Plat`t$User`t$Dir"
    if (-not ((Test-Path -LiteralPath $f) -and (@(Get-Content -LiteralPath $f) -contains $l))) { Add-Content -LiteralPath $f -Value $l -Encoding UTF8 }
}
function Remove-RunnerRegistry([string]$Dir) {
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'
    if (Test-Path -LiteralPath $f) { Set-Content -LiteralPath $f -Encoding UTF8 -Value @(Get-Content -LiteralPath $f | Where-Object -FilterScript { ($_ -split "`t")[2] -ne $Dir }) }
}
# Площадка раннера по каталогу: из маркера, у старых маркеров — по имени контейнера и файлам
function Get-RunnerPlatform([string]$Base) {
    foreach ($d in @($Base) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $Base -ChildPath $_ })) {
        $p = Get-Marker $d 'PLATFORM'; if ($p) { return $p }
        $c = Get-Marker $d 'CONTAINER'; if ($c -match '^(github|gitlab|gitea)-runner-') { return $Matches[1] }
    }
    if ($Base -match '\\git-runner\\[^\\]+\\(github|gitlab|gitea)$') { return $Matches[1] }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config.cmd')) { return 'github' }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config\config.toml')) { return 'gitlab' }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config.yaml')) { return 'gitea' }
    return 'unknown'
}
# Установленные раннеры: реестр + поиск маркеров в ~\runner и ~\git-runner\*\* всех профилей.
# Объекты: Platform, User, Dir, Folder, CustomDir, Mode (Folder/CustomDir — параметры для -Action Remove).
function Get-InstalledRunners {
    $cand = New-Object -TypeName System.Collections.Generic.List[object]
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'
    if (Test-Path -LiteralPath $f) { foreach ($l in Get-Content -LiteralPath $f) { $p = $l -split "`t"; if ($p.Count -ge 3) { $cand.Add(@($p[1], $p[2])) } } }
    foreach ($h in @(Get-ChildItem -LiteralPath "$env:SystemDrive\Users" -Directory -ErrorAction SilentlyContinue)) {
        $cand.Add(@('', (Join-Path -Path $h.FullName -ChildPath 'runner')))
        foreach ($d in @(Get-ChildItem -Path (Join-Path -Path $h.FullName -ChildPath 'git-runner\*\*') -Directory -ErrorAction SilentlyContinue)) { $cand.Add(@('', $d.FullName)) }
    }
    $seen = @{}
    foreach ($c in $cand) {
        $b = $c[1]; if ($seen.ContainsKey($b)) { continue }
        $m = $null
        foreach ($d in @($b) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $b -ChildPath $_ })) { if (-not $m -and (Test-Path -LiteralPath (Join-Path -Path $d -ChildPath '.runner-setup'))) { $m = $d } }
        if (-not $m) { continue }
        $seen[$b] = $true
        $plat = Get-RunnerPlatform $b
        $user = Get-Marker $m 'USER'; if (-not $user) { $user = $c[0] }
        $prof = if ($b -match '^(.+?\\Users\\[^\\]+)\\') { $Matches[1] } else { '' }
        $folder = ''; $custom = ''
        if ($prof -and $b -eq (Join-Path -Path $prof -ChildPath 'runner')) { }
        elseif ($prof -and $b -match '\\git-runner\\([^\\]+)\\[^\\]+$' -and $b -eq (Join-Path -Path $prof -ChildPath "git-runner\$($Matches[1])\$plat")) { $folder = $Matches[1] }
        else { $custom = $b }
        if (-not $user -and $prof -and $prof -ne $env:USERPROFILE) { $user = Split-Path -Path $prof -Leaf }
        $mode = Get-Marker $m 'MODE'; if (-not $mode) { $mode = 'native' }
        [pscustomobject]@{ Platform = $plat; User = $user; Dir = $b; Folder = $folder; CustomDir = $custom; Mode = $mode }
    }
}
# После -Action Remove -Purge: удалить каталог раннера, пустые родительские и запись в реестре
# Локальное удаление без снятия регистрации: остановить и удалить службы и процессы из каталога раннера
function Remove-RunnerServicesUnder([string]$Dir) {
    foreach ($svc in @(Get-CimInstance -ClassName Win32_Service -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.PathName -and $_.PathName -like "*$Dir\*" })) {
        Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
        Invoke-Cmd sc.exe delete $svc.Name
    }
    Stop-ProcessUnder $Dir
}
function Remove-RunnerDir([string]$Dir, [bool]$Purge) {
    $base = Get-RunnerBase $Dir
    if (-not $Purge) { Write-Step (T common.directory_kept_delete_too_2 "$base"); return }
    $root = [IO.Path]::GetPathRoot($base)
    if ($base.TrimEnd('\') -eq $root.TrimEnd('\') -or $base -match '^[A-Za-z]:\\(Users|Windows|Program Files[^\\]*|ProgramData)(\\[^\\]+)?\\?$') { throw (T common.refusing_delete "$base") }
    Stop-ProcessUnder $base
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $base) { Write-Warn (T common.directory_not_fully_deleted "$base") }
    $parent = Split-Path -Path $base -Parent
    foreach ($d in @($parent, (Split-Path -Path $parent -Parent))) {
        if ((Split-Path -Path $d -Leaf) -ne 'git-runner' -and (Split-Path -Path (Split-Path -Path $d -Parent) -Leaf) -ne 'git-runner') { continue }
        if ((Test-Path -LiteralPath $d) -and -not @(Get-ChildItem -LiteralPath $d -Force).Count) { Remove-Item -LiteralPath $d -Force }
    }
    Remove-RunnerRegistry $base
    Write-Step "$(T common.directory_deleted): $base"
}

function Initialize-Manifest([string]$Tag) {
    New-Item -ItemType Directory -Force -Path $script:RsState | Out-Null
    $script:Manifest = Join-Path -Path $script:RsState -ChildPath "manifest-$Tag.tsv"
    if (-not (Test-Path -LiteralPath $script:Manifest)) { New-Item -ItemType File -Path $script:Manifest | Out-Null }
}
# Строка журнала: тип, поле, [поле], группа. Группа — шаг Prepare-Env ($script:Sec.Flag) или $script:MfGroup; по ней
# «Удаление окружения раннера» показывает, что поставлено, и удаляет выбранное. «group ФЛАГ Заголовок» — подпись группы.
# Старые журналы (до групп): 2–3 поля без группы.
$script:MfGroup = ''
function Add-ManifestEntry {
    if (-not $script:Manifest) { return }
    $g = $(if ($script:MfGroup) { $script:MfGroup } elseif ($script:Sec) { [string]$script:Sec.Flag } else { '' })
    $f = @($args | ForEach-Object -Process { [string]$_ })
    if ($f.Count -lt 3) { $f += @('') * (3 - $f.Count) }
    $l = (@($f[0], $f[1], $f[2], $g)) -join "`t"
    if (@(Get-Content -LiteralPath $script:Manifest) -notcontains $l) { Add-Content -LiteralPath $script:Manifest -Value $l -Encoding UTF8 }
}
# Снимок каталогов до установки и новые пути после — в журнал
$script:SnapDirs = @(); $script:Snap = @{}
function Get-SnapList([string[]]$Dirs) {
    foreach ($d in $Dirs) { if ($d -and (Test-Path -LiteralPath $d)) { Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName } } }
}
function Start-Snapshot([string[]]$Dirs) {
    $script:SnapDirs = $Dirs; $script:Snap = @{}
    foreach ($p in @(Get-SnapList $Dirs)) { $script:Snap[$p] = $true }
}
# Новые пути — в журнал с группой текущего шага; вызывается при закрытии каждого шага (Close-Section) и в конце
function Save-Snapshot {
    if (-not $script:SnapDirs.Count) { return }
    foreach ($p in @(Get-SnapList $script:SnapDirs)) { if (-not $script:Snap.ContainsKey($p)) { Add-ManifestEntry 'path' $p; $script:Snap[$p] = $true } }
}

# ---------- область установки: все пользователи (Machine) или один пользователь (его профиль и переменные) ----------
# $script:ScopeTarget: 'Machine', 'User' (текущий пользователь) или SID другого пользователя (раздел HKU\SID\Environment).
$script:ScopeTarget = 'Machine'
$script:LoadedHive = $null
function Get-UserSid([string]$User) {
    $n = if ($User.Contains('\')) { $User } else { "$env:COMPUTERNAME\$User" }
    try { (New-Object -TypeName Security.Principal.NTAccount -ArgumentList $n).Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { (New-Object -TypeName Security.Principal.NTAccount -ArgumentList $User).Translate([Security.Principal.SecurityIdentifier]).Value }
}
# Создать профиль пользователя, который ещё ни разу не входил (userenv CreateProfile: папка профиля и NTUSER.DAT),
# чтобы область «только пользователь» могла поставить инструменты в его профиль. Возвращает путь профиля.
function New-UserProfile([string]$Sid, [string]$User) {
    if (-not ('RunnerSetup.NativeProfile' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeProfile -MemberDefinition @'
[DllImport("userenv.dll", CharSet = CharSet.Unicode)]
public static extern int CreateProfile(string pszUserSid, string pszUserName, System.Text.StringBuilder pszProfilePath, uint cchProfilePath);
'@
    }
    $buf = New-Object -TypeName System.Text.StringBuilder -ArgumentList 260
    $hr = [RunnerSetup.NativeProfile]::CreateProfile($Sid, $User.Split('\')[-1], $buf, [uint32]$buf.Capacity)
    if ($hr -ne 0 -and $hr -ne -2147024713) { throw "$(T env.user_profile_failed) ${User}: 0x$('{0:X8}' -f $hr)" }   # 0x800700B7 — профиль уже есть
    $p = Get-UserProfileDir $Sid
    if (-not $p) { $p = $buf.ToString() }
    return $p
}
function Get-UserProfileDir([string]$Sid) {
    (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Sid" -ErrorAction SilentlyContinue).ProfileImagePath
}
# Ключ реестра Environment пользователя (если он не вошёл — его NTUSER.DAT подгружается до конца скрипта)
function Get-ScopeEnvKey {
    $sid = $script:ScopeTarget
    if (-not (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid")) {
        $dat = Join-Path -Path (Get-UserProfileDir $sid) -ChildPath 'NTUSER.DAT'
        Invoke-Logged 'reg.exe' @('load', "HKU\$sid", $dat) | Out-Null
        $script:LoadedHive = $sid
    }
    "Registry::HKEY_USERS\$sid\Environment"
}
function Dismount-ScopeHive {
    if (-not $script:LoadedHive) { return }
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    [void](Invoke-NativeText { & reg.exe unload "HKU\$($script:LoadedHive)" })
    $script:LoadedHive = $null
}
function Get-ScopedEnv([string]$Name) {
    switch ($script:ScopeTarget) {
        'Machine' { return [Environment]::GetEnvironmentVariable($Name, 'Machine') }
        'User'    { return [Environment]::GetEnvironmentVariable($Name, 'User') }
        default   { return (Get-ItemProperty -LiteralPath (Get-ScopeEnvKey) -Name $Name -ErrorAction SilentlyContinue).$Name }
    }
}
# Переменная окружения в выбранной области (и в текущем процессе); попадает в журнал для удаления
function Set-ScopedEnv([string]$Name, [string]$Value, [switch]$NoRecord) {
    switch ($script:ScopeTarget) {
        'Machine' { [Environment]::SetEnvironmentVariable($Name, $Value, 'Machine') }
        'User'    { [Environment]::SetEnvironmentVariable($Name, $Value, 'User') }
        default   {
            $k = Get-ScopeEnvKey
            if (-not (Test-Path -LiteralPath $k)) { New-Item -Path $k -Force | Out-Null }
            $kind = if ($Value -match '%') { 'ExpandString' } else { 'String' }
            New-ItemProperty -LiteralPath $k -Name $Name -Value $Value -PropertyType $kind -Force | Out-Null
        }
    }
    if ($Name -ne 'Path') { Set-Item -LiteralPath "Env:\$Name" -Value $Value }
    if (-not $NoRecord -and $Name -ne 'Path') { Add-ManifestEntry 'env' $Name $script:ScopeTarget }
}
# Добавить каталоги в PATH выбранной области: в начало (-First, убрав совпавшие с $DropPattern) или в конец
function Add-ScopedPath([string[]]$Dirs, [switch]$First, [string]$DropPattern = '') {
    $cur = @((Get-ScopedEnv 'Path') -split ';' | Where-Object -FilterScript { $_ -and $Dirs -notcontains $_ -and (-not $DropPattern -or $_ -notmatch $DropPattern) })
    $new = if ($First) { @($Dirs) + $cur } else { $cur + @($Dirs) }
    Set-ScopedEnv 'Path' ($new -join ';') -NoRecord
    foreach ($d in $Dirs) { Add-ManifestEntry 'pathentry' $d $script:ScopeTarget }
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($script:ScopeTarget -notin 'Machine', 'User') { $env:Path = (@($Dirs) -join ';') + ';' + $env:Path }
}

# ---------- место на диске ----------
$script:SpaceNeed = [ordered]@{}
$script:ReservePct = if ($env:RS_RESERVE_PCT) { [int]$env:RS_RESERVE_PCT } else { 5 }   # на каждом диске всегда остаётся 5% объёма
# Размеры: оценки и замеры из data\catalog\sizes.tsv (источник «-» — оценка), packages.tsv — куда ставится и проверка (его заполняет tools/refresh-sizes.sh без скачивания пакетов).
# Таблицы читаются один раз: SizeTab — ключ → Base/Perv/Where/Check (оценка, МБ), SizeMeas — ключ → установка по индексу (МБ), SizeDl — «ключ|версия» → загрузка (МБ).
$script:SizeTab = $null; $script:SizeMeas = @{}; $script:SizeDl = @{}; $script:SizeInstV = @{}   # SizeInstV: «ключ|версия» → установка версии по индексу (МБ)
function Initialize-SizeTable {
    if ($null -ne $script:SizeTab) { return }
    $script:SizeTab = @{}
    foreach ($p in (Get-CatalogRows -Name 'packages.tsv')) {
        if ($p.Count -lt 2) { continue }
        $script:SizeTab[$p[0].ToLowerInvariant()] = @{ Base = 0; Perv = 0; Where = $p[1]; Check = $(if ($p.Count -ge 3) { $p[2] } else { '-' }) }
    }
    foreach ($p in (Get-CatalogRows -Name 'sizes.tsv')) {
        if ($p.Count -lt 7 -or $p[2] -ne 'windows') { continue }
        $k = $p[0].ToLowerInvariant()
        if ($p[3] -eq '-') {   # источник «-» — оценка: версия «-» — база, «*» — за каждую версию
            if ($p[5] -match '^\d+$' -and $script:SizeTab.ContainsKey($k)) {
                $mb = [int][Math]::Ceiling([long]$p[5] / 1024)
                if ($p[1] -eq '-') { $script:SizeTab[$k].Base = $mb } elseif ($p[1] -eq '*') { $script:SizeTab[$k].Perv = $mb }
            }
            continue
        }
        if ($p[4] -match '^\d+$') { $script:SizeDl["$k|$($p[1])"] = [int][Math]::Ceiling([long]$p[4] / 1024) }
        if ($p[5] -match '^\d+$' -and $p[1] -ne '-') { $script:SizeInstV["$k|$($p[1])"] = [int][Math]::Ceiling([long]$p[5] / 1024) }
        if ($p[5] -match '^\d+$' -and $p[1] -eq '-') { $script:SizeMeas[$k] = [int][Math]::Ceiling([long]$p[5] / 1024) }
    }
}
# Размер компонента (МБ): Get-SizeOf Ключ [ЧислоВерсий] = база + ЧислоВерсий × размер версии; база — из индекса, иначе оценка из packages.tsv
function Get-SizeOf([string]$Key, [int]$Versions = 0) {
    Initialize-SizeTable; $k = $Key.ToLowerInvariant()
    if (-not $script:SizeTab.ContainsKey($k)) { return 0 }
    $t = $script:SizeTab[$k]; $b = $t.Base; if ($script:SizeMeas.ContainsKey($k)) { $b = $script:SizeMeas[$k] }
    return $b + $Versions * $t.Perv
}
function Get-SizeWhere([string]$Key) {
    Initialize-SizeTable; $k = $Key.ToLowerInvariant()
    if ($script:SizeTab.ContainsKey($k)) { return $script:SizeTab[$k].Where }
    return 'sys'
}
function Add-SpaceNeed([string]$Path, [int]$MB) {
    if ($MB -le 0) { return }
    $root = [IO.Path]::GetPathRoot($Path); if (-not $root) { $root = $env:SystemDrive + '\' }
    $root = $root.ToUpperInvariant()
    if ($script:SpaceNeed.Contains($root)) { $script:SpaceNeed[$root] += $MB } else { $script:SpaceNeed[$root] = $MB }
}
function Format-MB([int]$MB) { if ($MB -ge 1024) { '{0:0.0} {1}' -f ($MB / 1024), (T common.gb) } else { "$MB $(T common.mb)" } }
# Таблица «диск — нужно — свободно»; $false — где-то не хватает
function Show-SpaceReport {
    $ok = $true
    Write-Host -Object (T common.disk_space_estimate) -ForegroundColor White
    foreach ($root in $script:SpaceNeed.Keys) {
        $di = try { New-Object -TypeName IO.DriveInfo -ArgumentList $root } catch { $null }
        $free = if ($di) { [int]($di.AvailableFreeSpace / 1MB) } else { 0 }
        $res = if ($di) { [int]($di.TotalSize / 1MB * $script:ReservePct / 100) } else { 0 }   # запас: всегда остаётся 5% диска
        $need = $script:SpaceNeed[$root] + $res
        Write-Host -Object ('  {0,-6} {1} {2} (+{3}% {4} {5}) · {6} {7} · ' -f $root, (T common.need), (Format-MB $script:SpaceNeed[$root]), $script:ReservePct, (T common.reserve), (Format-MB $res), (T common.free), (Format-MB $free)) -NoNewline
        if ($need -gt $free) { $ok = $false; Write-Host -Object "$(T common.not_enough) $(Format-MB ($need - $free))" -ForegroundColor Red }
        else { Write-Host -Object 'OK' -ForegroundColor Green }
        Send-Event msg "$(T common.space) $root`: $(T common.need) $(Format-MB $need), $(T common.free) $(Format-MB $free)"
    }
    return $ok
}
# Перед установкой раннера: место под раннер и _work, в Docker-режиме — под образ. Выход с кодом 5 при нехватке.
function Assert-RunnerSpace([string]$Plat, [string]$Dir, [bool]$Docker, [bool]$NoCheck) {
    Add-SpaceNeed $Dir ((Get-SizeOf "runner-$Plat") + (Get-SizeOf 'runner-work'))
    if ($Docker) { Add-SpaceNeed $env:ProgramData (Get-SizeOf 'runner-docker') }
    if (Show-SpaceReport) { return }
    if ($NoCheck) { Write-Warn (T common.there_may_not_enough_2); return }
    Write-Host -Object "[x] $(T common.not_enough_disk_space_3)" -ForegroundColor Red
    Send-Event err (T common.not_enough_disk_space_2)
    exit 5
}

# ---------- общий каркас скриптов раннеров (GitHub / Gitea / GitLab-Runner.ps1) ----------
# Начало каждого скрипта раннера. Вызывать с точкой, чтобы переменные легли в область скрипта:
#   . Initialize-RunnerScript 'github' $PSBoundParameters
# Читает параметры скрипта ($Action $Mode $ContainerOs $Repo $Url $Name $Dir $Folder $RunAs $ServiceUser
# $ServicePasswordFile $AcceptLicenses) и задаёт: $ServicePassword, $RunAs, $ServiceUser (пусто, если не User), $ri (ссылка
# -Repo или $null), $Url/$Name/$Folder из ссылки, $id (имя раннера для служб и задач), $Dir (каталог раннера),
# $container (<площадка>-runner-<имя>), $script:RunnerForge. Проверяет права администратора и (Install) что раннера ещё нет.
# Имена параметров функции необычные: при вызове с точкой они тоже попадают в область скрипта.
function Initialize-RunnerScript([string]$InitForge, [Collections.IDictionary]$InitBound) {
    $script:RunnerForge = $InitForge
    $script:LicAuto = [bool]$AcceptLicenses
    Assert-Admin
    $ServicePassword = Get-ServicePassword $ServicePasswordFile
    $RunAs = Resolve-RunAs $RunAs $ServiceUser
    if ($RunAs -ne 'User') { $ServiceUser = '' }   # служебная и системная учётки: без пароля, каталог — в профиле текущего администратора
    $ri = Resolve-RepoParams $Repo $InitForge $InitBound ([ref]$Url) ([ref]$Name) ([ref]$Folder)
    if ($ri -and -not $InitBound.ContainsKey('Folder') -and -not $Dir) { $InitBound['Folder'] = $Folder }
    if ($InitBound.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # заглавные -> строчные; повторная проверка перед использованием (install и remove)
    if ($Action -eq 'Install') { Assert-RunnerNotExists $InitForge $Dir $Folder $ServiceUser }
    $id = Get-RunnerId $Dir $Folder
    $Dir = Resolve-RunnerDir $InitForge $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove') $ContainerOs
    $container = "$InitForge-runner-$(Get-SafeName $Name)"
}

# Аргументы docker run для проброса docker.sock (только Linux-контейнеры). -GroupAdd: добавить группу root (GitHub).
# -Missing: предупреждение, если сокет не проброшен.
function Get-DockerSockArgs([bool]$Enabled, [bool]$Win, [switch]$GroupAdd, [string]$Missing = '') {
    if ($Win) { if ($Enabled) { Write-Warn '-DockerSocket не применяется к Windows-контейнерам' }; return @() }
    if ($Enabled) { return @('-v', '/var/run/docker.sock:/var/run/docker.sock') + $(if ($GroupAdd) { @('--group-add', '0') } else { @() }) }
    if ($Missing) { Write-Warn $Missing }
    return @()
}

# Одноразовый раннер в Docker: задача $Task (от SYSTEM) на каждое задание запускает новый контейнер (docker run --rm) с новой
# регистрацией и без тома данных (кэша между заданиями нет). Env контейнера: $Static + "$TokenKey=<свежий токен>".
function Install-EphemeralContainer([string]$Task, [string]$Dir, [string]$Container, [string]$Image, [string[]]$Static, [string]$TokenKey, [string[]]$Sock, [hashtable]$Secrets) {
    Write-Step (T common.ephemeral_runner_task_starts "$Task")
    $envf = Join-Path -Path (Get-EphemeralDir $Task) -ChildPath 'run.env'
    [void](Invoke-NativeText { & docker rm -f $Container })
    $body = @"
        docker rm -f $(ConvertTo-PsLiteral $Container) *> `$null
        `$t = Get-RegTokenNow
        [IO.File]::WriteAllLines($(ConvertTo-PsLiteral $envf), [string[]]($(ConvertTo-PsArray $Static) + "$TokenKey=`$t"))
        try { & docker run --rm --name $(ConvertTo-PsLiteral $Container) --env-file $(ConvertTo-PsLiteral $envf) @($(ConvertTo-PsArray $Sock)) $(ConvertTo-PsLiteral $Image) }
        finally { Remove-Item -LiteralPath $(ConvertTo-PsLiteral $envf) -Force -ErrorAction SilentlyContinue }
"@
    Install-EphemeralTask $Task 'System' '' '' $Dir $body $Secrets
    Set-Marker $Dir 'docker' $Container $Task
}

# Постоянный контейнер раннера: env-файл (с токеном, доступ только администраторам) + том data + перезапуск unless-stopped
function Start-RunnerContainer([string]$Dir, [string]$Container, [string]$Image, [string[]]$EnvLines, [string[]]$Sock = @(), [bool]$Win = $false) {
    New-Item -ItemType Directory -Force -Path "$Dir\data" | Out-Null
    Write-EnvFile "$Dir\.env" $EnvLines
    [void](Invoke-NativeText { & docker rm -f $Container })
    $run = @('run', '-d', '--name', $Container, '--restart', 'unless-stopped', '--env-file', "$Dir\.env", '-v', "$Dir\data:$(if ($Win) { 'C:\data' } else { '/data' })") + @($Sock)
    Invoke-Docker @run $Image
    Set-Marker $Dir 'docker' $Container
    Write-Step "Готово: docker logs -f $Container"
}

# Remove: остановить контейнер из маркера; перед этим (если задано) выполнить в нём -Command с опциями docker exec -ExecArgs
function Remove-RunnerContainer([string]$Dir, [string[]]$ExecArgs = @(), [string[]]$Command = @()) {
    $c = Get-Marker $Dir 'CONTAINER'
    if (-not (Test-DockerReady)) { Write-Warn "Docker не установлен или не запущен: контейнер $c не остановлен, регистрацию удалите вручную в веб-интерфейсе"; return }
    if ($Command) { & docker exec @ExecArgs $c @Command; if ($LASTEXITCODE) { Write-Warn 'Не удалось снять регистрацию' } }
    [void](Invoke-NativeText { & docker rm -f $c })
}

# Remove одноразового раннера: задача, её контейнер и процессы из каталога. Не одноразовый — $null,
# иначе объект с секретами задачи (Secrets; для снятия регистрации через API, может быть $null).
function Remove-EphemeralRunner([string]$Dir) {
    $eu = Get-Marker $Dir 'EPHEMERAL'
    if (-not $eu) { return $null }
    $s = Remove-EphemeralTask $eu
    $c = Get-Marker $Dir 'CONTAINER'; if ($c -and (Test-DockerReady)) { [void](Invoke-NativeText { & docker rm -f $c }) }
    Stop-ProcessUnder $Dir
    return [pscustomobject]@{ Secrets = $s }
}
