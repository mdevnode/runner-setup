# Полноэкранный текстовый интерфейс (TUI) для меню: только консольный API .NET ([Console]) — без модулей и сторонних программ,
# работает в Windows PowerShell 5.1 «из коробки» (conhost и Windows Terminal). Подключается через dot-sourcing после Common.ps1.
#
# Виджеты: Show-TuiList (список с курсором — меню, чекбоксы, дерево), Show-TuiMenu, Show-TuiForm (поля: текст, скрытый ввод,
# имя с фильтром, флажок, выбор), Show-TuiConfirm, Show-TuiMessage и экран хода установки (Start-PgPhase / Show-PgFinish).
# Клавиши: ^v PgUp PgDn Home End — перемещение, Enter — выбрать/готово, Esc — назад, Пробел — отметить, Tab — следующее поле.
# Условия работы: консоль (ConsoleHost), ввод и вывод не перенаправлены, RUNNER_NONINTERACTIVE и RUNNER_PLAIN не равны 1.

$script:TuiOn = $false
$script:MinW = 70; $script:MinH = 40   # меньше окна TUI не рассчитан: вместо экрана — просьба увеличить окно, меню продолжится само (клавиши в это время не действуют)
$script:Mk = [char]1          # маркер цвета в строке: [char]1 + код (G Y R C D W F I S 0) — см. Set-TuiColor
$script:TuiApp = 'RUNNER SETUP · Windows'
$script:TuiSteps = @(); $script:TuiStep = 0; $script:TuiTitle = ''; $script:TuiFoot = ''; $script:TuiSub = ''
$script:TuiInfo = New-Object -TypeName System.Collections.Generic.List[string]
$script:Body = New-Object -TypeName System.Collections.Generic.List[string]
$script:CurRow = -1; $script:CurCol = 0
$script:Key = ''; $script:KCh = ''
$script:ColorMap = @{ 'G' = 'Green'; 'Y' = 'Yellow'; 'R' = 'Red'; 'C' = 'Cyan'; 'D' = 'DarkGray'; 'W' = 'White'; 'F' = 'DarkCyan' }

# Тексты интерфейса — T КЛЮЧ (windows\Lang.ps1, подключается из Common.ps1)
# Цветной фрагмент строки: (Cl 'G' 'текст')
function Cl([string]$Code, [string]$Text) { "$($script:Mk)$Code$Text$($script:Mk)0" }
# Видимая длина (без маркеров цвета)
function Get-VLen([string]$s) { ($s -replace '\x01.', '').Length }
# Обрезка строк (Get-Fit) и значки ($script:Sym) — общие, в Common.ps1
# Перенос текста по словам
function Split-Words([string]$Text, [int]$Width) {
    $out = New-Object -TypeName System.Collections.Generic.List[string]; $line = ''
    foreach ($word in ($Text -split '\s+' | Where-Object -FilterScript { $_ })) {
        if (-not $line) { $line = $word }
        elseif ($line.Length + 1 + $word.Length -le $Width) { $line += " $word" }
        else { $out.Add($line); $line = $word }
        while ($line.Length -gt $Width) { $out.Add($line.Substring(0, $Width)); $line = $line.Substring($Width) }
    }
    if ($line) { $out.Add($line) }
    return $out
}
# Абзац (с переносом) в $script:TuiInfo; $Code — цвет
function Add-TuiInfo([string]$Text, [string]$Code = '') {
    foreach ($l in (Split-Words $Text ($script:IW - 2))) { if ($Code) { $script:TuiInfo.Add((Cl $Code $l)) } else { $script:TuiInfo.Add($l) } }
}

function Get-TuiSize {
    try { $w = [Console]::WindowWidth; $h = [Console]::WindowHeight } catch { $w = 0; $h = 0 }
    $script:W0 = $w; $script:H0 = $h
    $script:TW = [Math]::Min($w - 1, 110)   # последний столбец и строку не трогаем: иначе консоль прокрутит окно
    $script:TH = $h - 1
    $script:IW = $script:TW - 4             # ширина содержимого внутри «│ … │»
    $script:BH = $script:TH - 9             # высота области содержимого (внизу две строки подсказок клавиш)
}
# Можно ли включить TUI: иначе меню работает в прежнем режиме «вопрос — ответ»
function Test-TuiAvailable {
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or $env:RUNNER_PLAIN -eq '1') { return $false }
    if (-not [Environment]::UserInteractive) { return $false }
    if ($Host.Name -ne 'ConsoleHost') { return $false }
    try { if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false } } catch { return $false }
    Get-TuiSize
    return ($script:W0 -gt 0)
}
# Буфер консоли по высоте равен окну: колесо мыши и полоса прокрутки не уводят меню (в классической консоли; в Windows Terminal работает отдельный экран)
function Lock-TuiBuffer {
    try {
        if ($null -eq $script:Buf0) { $script:Buf0 = [Console]::BufferHeight }
        $h = [Console]::WindowHeight
        if ([Console]::BufferHeight -ne $h) { [Console]::SetWindowPosition(0, 0); [Console]::BufferHeight = $h }
    } catch { }
}
function Start-Tui {
    if ($script:TuiOn) { return }
    $script:Fg0 = [Console]::ForegroundColor; $script:Bg0 = [Console]::BackgroundColor
    if ([int]$script:Fg0 -lt 0) { $script:Fg0 = 'Gray' }
    if ([int]$script:Bg0 -lt 0) { $script:Bg0 = 'Black' }
    try { [Console]::TreatControlCAsInput = $true } catch { }   # Ctrl+C — обычная клавиша: меню само прерывает этап и восстанавливает экран
    try { [Console]::CursorVisible = $false } catch { }
    if ($env:WT_SESSION) { [Console]::Write(([string][char]27) + '[?1049h'); $script:AltScreen = $true }   # Windows Terminal: отдельный экран без прокрутки
    Lock-TuiBuffer
    Clear-Host
    $script:TuiOn = $true
    Get-TuiSize; $script:LastW = $script:W0; $script:LastH = $script:H0
}
function Stop-Tui {
    Stop-TuiBusy
    if (-not $script:TuiOn) { return }
    $script:TuiOn = $false
    try { [Console]::ForegroundColor = $script:Fg0; [Console]::BackgroundColor = $script:Bg0 } catch { }
    try { [Console]::TreatControlCAsInput = $false } catch { }
    try { [Console]::CursorVisible = $true } catch { }
    if ($script:AltScreen) { [Console]::Write(([string][char]27) + '[?1049l'); $script:AltScreen = $false }
    try { if ($script:Buf0 -gt [Console]::WindowHeight) { [Console]::BufferHeight = $script:Buf0 } } catch { }   # прежняя высота буфера (прокрутка консоли)
    Clear-Host
}

# ── отрисовка ──
function Set-TuiColor([string]$c) {
    switch -CaseSensitive ($c) {
        '0' { [Console]::ForegroundColor = $script:Fg0; [Console]::BackgroundColor = $script:Bg0 }
        'I' { [Console]::ForegroundColor = 'Black'; [Console]::BackgroundColor = 'Gray' }       # строка под курсором
        'S' { [Console]::ForegroundColor = 'White'; [Console]::BackgroundColor = 'DarkCyan' }   # поле ввода в фокусе
        default { if ($script:ColorMap.ContainsKey($c)) { [Console]::ForegroundColor = $script:ColorMap[$c] } }
    }
}
function Write-TuiLine([int]$Row, [string]$Line) {
    [Console]::SetCursorPosition(0, $Row)
    Set-TuiColor '0'
    $parts = $Line.Split($script:Mk)
    $len = 0
    for ($i = 0; $i -lt $parts.Count; $i++) {
        $p = $parts[$i]
        if ($i -gt 0) {
            if ($p.Length -eq 0) { continue }
            Set-TuiColor ([string]$p[0]); $p = $p.Substring(1)
        }
        if ($p.Length) { [Console]::Write($p); $len += $p.Length }
    }
    Set-TuiColor '0'
    $rest = $script:W0 - 1 - $len
    if ($rest -gt 0) { [Console]::Write(' ' * $rest) }
}
function Format-TuiRow([string]$s) {
    $pad = $script:IW - (Get-VLen $s); if ($pad -lt 0) { $pad = 0 }
    return (Cl 'F' '│') + ' ' + $s + (' ' * $pad) + ' ' + (Cl 'F' '│')
}
# Строка шагов мастера: + пройденные, * текущий, o следующие; если не помещается — у остальных шагов только номера
function Get-StepBar {
    $n = $script:TuiSteps.Count
    if ($script:TuiStep -le 0 -or $n -eq 0) { return (Cl 'D' $script:TuiSub) }
    $plain = (@(for ($i = 0; $i -lt $n; $i++) { "+ $($i + 1) $($script:TuiSteps[$i])" }) -join ' > ')
    $compact = $plain.Length -gt $script:IW
    $parts = for ($i = 0; $i -lt $n; $i++) {
        $num = $i + 1
        if ($num -eq $script:TuiStep) { Cl 'G' "* $num $($script:TuiSteps[$i])" }
        elseif ($compact) { if ($num -lt $script:TuiStep) { Cl 'D' "+ $num" } else { Cl 'D' "o $num" } }
        elseif ($num -lt $script:TuiStep) { Cl 'D' "+ $num $($script:TuiSteps[$i])" }
        else { Cl 'D' "o $num $($script:TuiSteps[$i])" }
    }
    return ($parts -join (Cl 'D' ' > '))
}
# Нарисовать экран: $script:TuiTitle, $script:Body (строки не шире IW), $script:TuiFoot
function Show-TuiFrame {
    Get-TuiSize
    try { [Console]::CursorVisible = $false } catch { }
    if ($script:W0 -lt $script:MinW -or $script:H0 -lt $script:MinH) {
        Clear-Host
        [Console]::Write((T tui.window_too_small_at "$($script:MinW)" "$($script:MinH)" "$($script:W0)" "$($script:H0)"))
        return
    }
    $top = 0; try { $top = [Console]::WindowTop } catch { }
    $app = " $($script:TuiApp) "; $tag = " $($(if ($env:MENU_LANG) { $env:MENU_LANG } else { 'ru' }).ToUpper()) "
    $hr = '─' * ($script:TW - 2)
    $lines = New-Object -TypeName System.Collections.Generic.List[string]
    $lines.Add((Cl 'F' '┌─') + (Cl 'W' $app) + (Cl 'F' ('─' * [Math]::Max(0, $script:TW - 4 - $app.Length - $tag.Length))) + (Cl 'D' $tag) + (Cl 'F' '─┐'))
    $lines.Add((Format-TuiRow (Get-StepBar)))
    $lines.Add((Cl 'F' "├$hr┤"))
    $lines.Add((Format-TuiRow (Cl 'W' (Get-Fit $script:TuiTitle $script:IW))))
    $lines.Add((Format-TuiRow ''))
    for ($i = 0; $i -lt $script:BH; $i++) { $l = ''; if ($i -lt $script:Body.Count) { $l = $script:Body[$i] }; $lines.Add((Format-TuiRow $l)) }
    $lines.Add((Cl 'F' "├$hr┤"))
    foreach ($f in (Get-Fit2 $script:TuiFoot $script:IW)) { $lines.Add((Format-TuiRow (Cl 'D' $f))) }
    $lines.Add((Cl 'F' "└$hr┘"))
    for ($r = 0; $r -lt $lines.Count; $r++) { Write-TuiLine ($top + $r) $lines[$r] }
    if ($script:CurRow -ge 0) {
        [Console]::SetCursorPosition($script:CurCol, $top + $script:CurRow)
        try { [Console]::CursorVisible = $true } catch { }
    }
}

# ── индикатор «идёт проверка» ──
# Invoke-TuiBusy 'Что делается' { команды } — выполнить блок, а пока он идёт, крутить значок с подписью: в TUI — сразу
# в правом верхнем углу экрана, без TUI — в начале текущей строки консоли; значок появляется, только если блок идёт дольше 0,5 с. Значок рисует отдельный поток
# (свой runspace, создаётся один раз) через [Console]; клавиатуру он не читает, поэтому ввод и Ctrl+C работают как раньше.
# Вывод блока возвращается вызывающему; переменные вызывающего блок читает, а присваивать должен через $script:.
$script:BusyRs = $null; $script:BusyPs = $null; $script:BusyAr = $null; $script:BusySt = $null
function Start-TuiBusy([string]$Text) {
    Stop-TuiBusy
    try { if ([Console]::IsOutputRedirected) { return } } catch { return }
    $txt = $Text + $script:Sym.Ell
    $st = [hashtable]::Synchronized(@{ Run = $true })
    try {
        if ($script:TuiOn) {
            Get-TuiSize
            $w = [int][Math]::Floor($script:IW / 2); if ($txt.Length + 2 -gt $w) { $txt = (Get-Fit $txt ($w - 2)).TrimEnd() }
            $top = 0; try { $top = [Console]::WindowTop } catch { }
            # строка заголовка (4-я: рамка, шаги, разделитель, заголовок); значок — у правого края рамки
            $st.Len = $txt.Length + 4; $st.Row = $top + 3; $st.Fg = $script:Fg0
            $st.Col = $script:TW - 1 - $st.Len
        } else {
            $st.Len = $txt.Length + 4; $st.Row = [Console]::CursorTop; $st.Col = 0; $st.Fg = [Console]::ForegroundColor
        }
    } catch { return }
    $st.Text = $txt
    if (-not $script:BusyRs) { $script:BusyRs = [runspacefactory]::CreateRunspace(); $script:BusyRs.Open() }
    $ps = [PowerShell]::Create(); $ps.Runspace = $script:BusyRs
    $st.Spin = $script:Sym.Spin
    [void]$ps.AddScript({
        param($st)
        $f = $st.Spin; $i = 0
        $t0 = [DateTime]::UtcNow
        while ($st.Run -and ([DateTime]::UtcNow - $t0).TotalMilliseconds -lt 500) { Start-Sleep -Milliseconds 40 }   # короткие действия (до 0,5 с) идут без значка
        while ($st.Run) {
            try {
                $l = [Console]::CursorLeft; $t = [Console]::CursorTop
                [Console]::SetCursorPosition($st.Col, $st.Row)
                [Console]::Write(' '); [Console]::ForegroundColor = 'Cyan'; [Console]::Write([string]$f[$i % $f.Length])
                [Console]::ForegroundColor = 'DarkGray'; [Console]::Write(' ' + $st.Text + ' '); [Console]::ForegroundColor = $st.Fg
                [Console]::SetCursorPosition($l, $t)
            } catch { }
            $i++
            Start-Sleep -Milliseconds 120
        }
    }).AddArgument($st)
    $script:BusyAr = $ps.BeginInvoke(); $script:BusyPs = $ps; $script:BusySt = $st
}
function Stop-TuiBusy {
    if (-not $script:BusyPs) { return }
    $st = $script:BusySt; $st.Run = $false
    try { [void]$script:BusyPs.EndInvoke($script:BusyAr) } catch { }
    try { $script:BusyPs.Dispose() } catch { }
    $script:BusyPs = $null; $script:BusyAr = $null
    try {
        $l = [Console]::CursorLeft; $t = [Console]::CursorTop
        [Console]::ForegroundColor = $st.Fg
        [Console]::SetCursorPosition($st.Col, $st.Row); [Console]::Write(' ' * $st.Len)
        [Console]::SetCursorPosition($l, $t)
    } catch { }
}
function Invoke-TuiBusy([string]$Text, [scriptblock]$Script) {
    Start-TuiBusy $Text
    try { & $Script } finally { Stop-TuiBusy }
}

# ── клавиатура ──
# $script:Key: UP DOWN LEFT RIGHT HOME END PGUP PGDN DEL ENTER ESC TAB BTAB BS SPACE CTRLU CTRLC CHAR (символ — $script:KCh) RESIZE TIMEOUT
function Read-TuiKey([int]$TimeoutMs = 0) {
    $script:Key = ''; $script:KCh = ''
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not [Console]::KeyAvailable) {
        Get-TuiSize
        if ($script:W0 -ne $script:LastW -or $script:H0 -ne $script:LastH) { $script:LastW = $script:W0; $script:LastH = $script:H0; Lock-TuiBuffer; Clear-Host; $script:Key = 'RESIZE'; return }
        if ($TimeoutMs -gt 0 -and $sw.ElapsedMilliseconds -ge $TimeoutMs) { $script:Key = 'TIMEOUT'; return }
        Start-Sleep -Milliseconds 40
    }
    $k = [Console]::ReadKey($true)
    $ctrl = ($k.Modifiers -band [ConsoleModifiers]::Control) -ne 0
    switch ($k.Key) {
        'UpArrow' { $script:Key = 'UP' } 'DownArrow' { $script:Key = 'DOWN' } 'LeftArrow' { $script:Key = 'LEFT' } 'RightArrow' { $script:Key = 'RIGHT' }
        'Home' { $script:Key = 'HOME' } 'End' { $script:Key = 'END' } 'PageUp' { $script:Key = 'PGUP' } 'PageDown' { $script:Key = 'PGDN' }
        'Delete' { $script:Key = 'DEL' } 'Enter' { $script:Key = 'ENTER' } 'Escape' { $script:Key = 'ESC' } 'Backspace' { $script:Key = 'BS' }
        'Tab' { if (($k.Modifiers -band [ConsoleModifiers]::Shift) -ne 0) { $script:Key = 'BTAB' } else { $script:Key = 'TAB' } }
        'Spacebar' { $script:Key = 'SPACE' }
        default {
            if ($ctrl -and $k.Key -eq 'C') { $script:Key = 'CTRLC' }
            elseif ($ctrl -and $k.Key -eq 'U') { $script:Key = 'CTRLU' }
            elseif ([int]$k.KeyChar -ge 32) { $script:Key = 'CHAR'; $script:KCh = [string]$k.KeyChar }
            else { $script:Key = 'NONE' }
        }
    }
    if ($script:Key -eq 'CTRLC') { Invoke-TuiInterrupt }
    if ($script:W0 -lt $script:MinW -or $script:H0 -lt $script:MinH) { $script:Key = 'NONE'; $script:KCh = '' }   # окно мало: на экране только просьба увеличить его
}
# Ctrl+C: прервать текущий этап и выйти, вернув обычный экран
function Invoke-TuiInterrupt {
    Stop-PgChild
    Stop-Tui
    Write-Host -Object (T tui.interrupted) -ForegroundColor Yellow
    Remove-Item -Path Env:\RUNNER_TOKEN, Env:\RUNNER_SERVICE_PASSWORD, Env:\RS_NEW_PW -ErrorAction SilentlyContinue
    exit 130
}

# ── список с курсором ──
# Show-TuiList { param($i) ... } N { ... } [Start]
#   RowFn $i — возвращает хэш-таблицу: Mark (метка слева, напр. «[x]»), MC (её цвет), Text, Note (серым у правого края),
#              Off ($true — строка недоступна, курсор её пропускает), Head ($true — заголовок раздела).
#   KeyFn    — читает $script:Key/$script:KCh/$script:Cur; возвращает 0 — продолжить, 1 — готово, 2 — назад.
#   Над списком — строки $script:TuiInfo. Результат: $true (готово) или $false (назад); позиция — $script:Cur.
# Вложенный список (например, репозитории из «Инструментов») не должен ломать внешний: состояние списка сохраняется и возвращается.
function Show-TuiList([scriptblock]$RowFn, [int]$N, [scriptblock]$KeyFn, [int]$Start = 0) {
    $sv = @{ N = $script:ListN; Cur = $script:Cur; Fn = $script:RowFn }
    try { return (Show-TuiListCore $RowFn $N $KeyFn $Start) }
    finally {
        $script:ListEndCur = $script:Cur   # строка, на которой список закрыт: вызывающий читает её, а не $script:Cur (он уже возвращён внешнему списку)
        $script:ListN = $sv.N; $script:Cur = $sv.Cur; $script:RowFn = $sv.Fn; $script:RowCache = @{}
    }
}
function Show-TuiListCore([scriptblock]$RowFn, [int]$N, [scriptblock]$KeyFn, [int]$Start = 0) {
    if ($Start -lt 0 -or $Start -ge $N) { $Start = 0 }
    $script:ListN = $N; $script:Cur = $Start; $script:RowFn = $RowFn; $script:RowCache = @{}   # строки зависят только от состояния, которое меняют клавиши KeyFn: кэш сбрасывается после каждого их вызова
    Set-ListCursor 1
    $top = 0
    while ($true) {
        $ninfo = $script:TuiInfo.Count
        $bh = $script:BH - $ninfo - [int]($ninfo -gt 0); if ($bh -lt 3) { $bh = 3 }
        if ($script:Cur -lt $top) { $top = $script:Cur }
        if ($script:Cur -ge $top + $bh) { $top = $script:Cur - $bh + 1 }
        if ($top -gt 0 -and $script:ListN - $top -lt $bh) { $top = [Math]::Max(0, $script:ListN - $bh) }
        $script:Body.Clear(); foreach ($l in $script:TuiInfo) { $script:Body.Add($l) }; if ($ninfo) { $script:Body.Add('') }
        for ($i = $top; $i -lt $script:ListN -and $i -lt $top + $bh; $i++) {
            $r = Get-ListRow $i
            if ($r.Head) { $script:Body.Add('  ' + (Cl 'C' (Get-Fit $r.Text ($script:IW - 2)))); continue }
            $mark = ''; if ($r.Mark) { $mc = 'G'; if ($r.MC) { $mc = $r.MC }; $mark = (Cl $mc $r.Mark) + ' ' }
            $tw = $script:IW - 2 - $r.Mark.Length - [int]([bool]$r.Mark)
            $note = [string]$r.Note; if ($note.Length + 12 -gt $tw) { $note = '' }   # пояснение у правого края; если не помещается — текст важнее
            if ($note) { $text = (Get-Fit $r.Text ($tw - $note.Length - 2)) + '  ' } else { $text = Get-Fit $r.Text $tw }
            if ($i -eq $script:Cur) { $line = (Cl 'C' '>') + ' ' + $mark + (Cl 'I' $text) }
            elseif ($r.Off) { $line = '  ' + $mark + (Cl 'D' $text) }
            else { $line = '  ' + $mark + $text }
            if ($note) { $line += (Cl 'D' $note) }
            $script:Body.Add($line)
        }
        $foot = $script:TuiFoot
        if ($script:ListN -gt $bh) { $script:TuiFoot = "$foot · $($script:Cur + 1)/$($script:ListN)" }
        $script:CurRow = -1; Show-TuiFrame; $script:TuiFoot = $foot
        Read-TuiKey
        # зажатая стрелка: накопившиеся в очереди нажатия обрабатываем без перерисовки, иначе консоль не успевает за повтором клавиши
        while ($script:Key -in 'UP', 'DOWN', 'PGUP', 'PGDN') {
            switch ($script:Key) { 'UP' { Move-ListCursor -1 } 'DOWN' { Move-ListCursor 1 } 'PGUP' { Move-ListCursor (1 - $bh) } 'PGDN' { Move-ListCursor ($bh - 1) } }
            if (-not [Console]::KeyAvailable) { $script:Key = 'NONE'; break }
            Read-TuiKey
        }
        switch ($script:Key) {
            'HOME' { $script:Cur = 0; Set-ListCursor 1 }
            'END' { $script:Cur = $script:ListN - 1; Set-ListCursor -1 }
            { $_ -in 'RESIZE', 'NONE', 'TIMEOUT' } { }
            default {
                $rc = [int](& $KeyFn | Select-Object -Last 1); $script:RowCache = @{}
                if ($rc -eq 1) { return $true }
                if ($rc -eq 2) { return $false }
            }
        }
    }
}
function Get-ListRow([int]$i) {   # строка списка: из кэша Show-TuiList, иначе вызов RowFn
    if (-not $script:RowCache.ContainsKey($i)) { $script:RowCache[$i] = & $script:RowFn $i }
    return $script:RowCache[$i]
}
function Test-ListRow([int]$i) { $r = Get-ListRow $i; return (-not $r.Off -and -not $r.Head) }
function Set-ListCursor([int]$Dir) {
    if ($script:ListN -le 0) { $script:Cur = 0; return }
    $i = [Math]::Min([Math]::Max($script:Cur, 0), $script:ListN - 1)
    foreach ($d in $Dir, (-$Dir)) {
        for ($j = $i; $j -ge 0 -and $j -lt $script:ListN; $j += $d) { if (Test-ListRow $j) { $script:Cur = $j; return } }
    }
}
function Move-ListCursor([int]$Step) {
    $d = 1; if ($Step -lt 0) { $d = -1 }
    $i = [Math]::Min([Math]::Max($script:Cur + $Step, 0), $script:ListN - 1)
    for ($j = $i; $j -ge 0 -and $j -lt $script:ListN; $j += $d) { if (Test-ListRow $j) { $script:Cur = $j; return } }
}

# ── меню ──
# Ключ пункта меню по номеру строки; $null — номер вне списка (пустой список, курсор не задан)
function Get-MenuItemKey([string[]]$Items, $Index) {
    if ($null -eq $Index) { return $null }
    $n = @($Items).Count
    if ($n -eq 0 -or [int]$Index -lt 0 -or [int]$Index -ge $n) { return $null }
    return ([string]@($Items)[[int]$Index]).Split('|')[0]
}
# Show-TuiMenu ПО_УМОЛЧАНИЮ @("ключ|текст|пояснение|off", ...) -> $script:MenuKey; $false — Esc (назад).
# Пункты с «off» не показываются; цифра/буква на клавиатуре сразу выбирает пункт с этим ключом.
function Show-TuiMenu([string]$Default, [string[]]$Items) {
    $script:MenuItems = @($Items | Where-Object -FilterScript { $_ -notlike '*|off' })
    $start = 0
    for ($i = 0; $i -lt $script:MenuItems.Count; $i++) { if ($script:MenuItems[$i].Split('|')[0] -eq $Default) { $start = $i } }
    if (-not $script:TuiFoot) { $script:TuiFoot = T tui.v_move_enter_next }
    $row = { param($i) $p = $script:MenuItems[$i].Split('|'); $k = $p[0]
        @{ Mark = $(if ($k -ne '-') { "$k)" } else { '' }); MC = 'D'; Text = $p[1]; Note = $(if ($p.Count -gt 2) { $p[2] } else { '' }); Head = ($k -eq '-') } }
    $keys = {
        switch ($script:Key) {
            'ENTER' { return 1 }
            'ESC' { return 2 }
            'CHAR' { for ($i = 0; $i -lt $script:MenuItems.Count; $i++) { if ($script:MenuItems[$i].Split('|')[0] -eq $script:KCh) { $script:Cur = $i; return 1 } } }
        }
        return 0
    }
    $ok = Show-TuiList $row $script:MenuItems.Count $keys $start
    $script:TuiFoot = ''
    if ($ok) {
        $script:MenuKey = Get-MenuItemKey $script:MenuItems $script:ListEndCur
        if ($null -eq $script:MenuKey) { return $false }   # список пуст или курсор вне списка: выбирать нечего
    }
    return $ok
}
# Да/нет. $true — да
function Show-TuiConfirm([string]$Title, [string]$Text, [bool]$Default = $false) {
    $script:TuiTitle = $Title; $script:TuiInfo.Clear(); Add-TuiInfo $Text
    $d = '2'; if ($Default) { $d = '1' }
    $ok = Show-TuiMenu $d @("1|$(T tui.yes)||", "2|$(T tui.no)||")
    $script:TuiInfo.Clear()
    return ($ok -and $script:MenuKey -eq '1')
}
# Сообщение; Enter/Esc — закрыть
function Show-TuiMessage([string]$Title, [string[]]$Paragraphs) {
    $script:TuiTitle = $Title; $script:TuiInfo.Clear()
    foreach ($p in $Paragraphs) { Add-TuiInfo $p; $script:TuiInfo.Add('') }
    $script:Body.Clear(); foreach ($l in $script:TuiInfo) { $script:Body.Add($l) }
    $script:TuiFoot = T tui.enter_continue; $script:CurRow = -1
    while ($true) { Show-TuiFrame; Read-TuiKey; if ($script:Key -in 'ENTER', 'ESC', 'SPACE') { break } }
    $script:TuiInfo.Clear(); $script:TuiFoot = ''
}

# ── форма ──
# Поля: New-FormField ТИП 'Подпись' ЗНАЧЕНИЕ -Required -Hint '...' -Options 'a/b'
#   ТИП: text | secret | name (имя раннера: строчная латиница, цифры, тире) | bool | choice
# $script:FormCheck — scriptblock проверки ($true — всё верно; иначе задайте $script:FormErr и $script:FormFocus),
# $script:FormShow — scriptblock param($i) -> $true, если поле i сейчас показывать.
$script:Fields = New-Object -TypeName System.Collections.Generic.List[object]
$script:FormCheck = $null; $script:FormShow = $null; $script:FormErr = ''; $script:FormErr0 = ''; $script:FormFocus = -1   # FormErr0 — ошибка, с которой форма открывается заново (например, индексация не удалась)
function Reset-Form { $script:FormBtn = ''; $script:Fields.Clear(); $script:FormCheck = $null; $script:FormShow = $null; $script:FormErr = ''; $script:FormFocus = -1; $script:TuiInfo.Clear() }
function Add-FormField([string]$Type, [string]$Label, $Value = '', [switch]$Required, [string]$Hint = '', [string]$Options = '') {
    if ($Type -eq 'bool') { $Value = [bool]$Value } else { $Value = [string]$Value }
    $script:Fields.Add([pscustomobject]@{ Type = $Type; Label = $Label; Value = $Value; Required = [bool]$Required; Hint = $Hint; Options = $Options; Pos = ([string]$Value).Length })
}
function Test-FieldVisible([int]$i) { if (-not $script:FormShow) { return $true }; return [bool](& $script:FormShow $i) }
function Show-TuiForm([string]$Title) {
    $script:TuiTitle = $Title
    $n = $script:Fields.Count; $f = 0; $lw = 0
    foreach ($x in $script:Fields) { if ($x.Label.Length + 2 -gt $lw) { $lw = $x.Label.Length + 2 } }
    $lw = [Math]::Min($lw, [int]($script:IW / 2))
    $btn = $(if ($script:FormBtn) { $script:FormBtn } else { T tui.continue })
    $script:FormErr = $script:FormErr0; $script:FormErr0 = ''
    while ($true) {
        $vw = $script:IW - $lw - 3
        $vis = @(for ($i = 0; $i -lt $n; $i++) { if (Test-FieldVisible $i) { $i } }) + @(-1)
        if ($f -ge $vis.Count) { $f = $vis.Count - 1 }
        $script:Body.Clear(); foreach ($l in $script:TuiInfo) { $script:Body.Add($l) }; if ($script:TuiInfo.Count) { $script:Body.Add('') }
        $script:CurRow = -1
        for ($j = 0; $j -lt $vis.Count; $j++) {
            $i = $vis[$j]
            if ($i -lt 0) {
                $script:Body.Add('')
                if ($j -eq $f) { $script:Body.Add('  ' + (Cl 'I' "[ $btn ]")) } else { $script:Body.Add('  ' + (Cl 'W' "[ $btn ]")) }
                continue
            }
            $x = $script:Fields[$i]
            $lab = $x.Label; if ($x.Required) { $lab += '*' }
            $lab = Get-Fit $lab $lw
            if ($j -eq $f) { $row = (Cl 'C' $lab) + ' ' } else { $row = $lab + ' ' }
            switch ($x.Type) {
                'bool' { $shown = Get-Fit $(if ($x.Value) { "[x] $(T tui.yes_2)" } else { "[ ] $(T tui.no_2)" }) $vw }
                'choice' {
                    $opts = ($x.Options.Split('/') | ForEach-Object -Process { if ($_ -eq $x.Value) { "($_)" } else { " $_ " } }) -join ' '
                    $shown = Get-Fit "< $opts >" $vw
                }
                default {
                    $v = [string]$x.Value; if ($x.Type -eq 'secret') { $v = '*' * $v.Length }
                    $off = 0; if ($x.Pos -gt $vw - 1) { $off = $x.Pos - $vw + 1 }
                    $v = $v.Substring([Math]::Min($off, $v.Length)); if ($v.Length -gt $vw) { $v = $v.Substring(0, $vw) }
                    $shown = $v + (' ' * ($vw - $v.Length))
                    if ($j -eq $f) { $script:CurRow = 5 + $script:Body.Count; $script:CurCol = 2 + $lw + 1 + $x.Pos - $off }
                }
            }
            if ($j -eq $f) { $row += (Cl 'S' $shown) }
            elseif ($x.Type -in 'text', 'name', 'secret' -and -not $x.Value) { $row += (Cl 'D' ($shown -replace ' ', '·')) }   # пустое поле — точками
            else { $row += $shown }
            $script:Body.Add($row)
        }
        $script:Body.Add('')
        $cf = $vis[$f]
        if ($script:FormErr) { foreach ($l in (Split-Words $script:FormErr ($script:IW - 2))) { $script:Body.Add((Cl 'Y' $l)) } }
        if ($cf -ge 0 -and $script:Fields[$cf].Hint) { foreach ($l in (Split-Words $script:Fields[$cf].Hint ($script:IW - 2))) { $script:Body.Add((Cl 'D' $l)) } }
        if ($cf -lt 0) { $script:TuiFoot = T tui.enter_continue_back_fields }
        else {
            switch ($script:Fields[$cf].Type) {
                'bool' { $script:TuiFoot = T tui.space_toggle_v_tab }
                'choice' { $script:TuiFoot = T tui.space_option_v_tab }
                default { $script:TuiFoot = T tui.type_text_enter_v }
            }
        }
        Show-TuiFrame
        Read-TuiKey
        $k = $script:Key
        if ($k -eq 'ESC') { $script:CurRow = -1; $script:TuiFoot = ''; return $false }
        if ($k -in 'UP', 'BTAB') { if ($f -gt 0) { $f-- }; continue }
        if ($k -in 'DOWN', 'TAB') { if ($f -lt $vis.Count - 1) { $f++ }; continue }
        if ($k -in 'RESIZE', 'NONE', 'TIMEOUT') { continue }
        # Enter в последнем поле сразу отправляет форму
        if ($cf -ge 0 -and $k -eq 'ENTER' -and $vis[$f + 1] -lt 0) { $f++; $cf = -1 }
        if ($cf -lt 0) {
            if ($k -notin 'ENTER', 'SPACE') { continue }
            $script:FormErr = ''; $script:FormFocus = -1
            for ($j = 0; $j -lt $vis.Count; $j++) {
                $i = $vis[$j]; if ($i -lt 0) { continue }
                if ($script:Fields[$i].Required -and -not [string]$script:Fields[$i].Value) { $script:FormErr = "$(T tui.fill_field): $($script:Fields[$i].Label)"; $f = $j; break }
            }
            if (-not $script:FormErr -and $script:FormCheck -and -not [bool](& $script:FormCheck | Select-Object -Last 1)) {
                if (-not $script:FormErr) { $script:FormErr = T tui.check_values }
                if ($script:FormFocus -ge 0) { for ($j = 0; $j -lt $vis.Count; $j++) { if ($vis[$j] -eq $script:FormFocus) { $f = $j } } }
            }
            if (-not $script:FormErr) { $script:CurRow = -1; $script:TuiFoot = ''; return $true }
            continue
        }
        $script:FormErr = ''
        $x = $script:Fields[$cf]
        switch ($x.Type) {
            'bool' { if ($k -in 'SPACE', 'LEFT', 'RIGHT') { $x.Value = -not $x.Value } elseif ($k -eq 'ENTER') { $f++ } }
            'choice' {
                $o = $x.Options.Split('/'); $idx = [Math]::Max(0, [Array]::IndexOf($o, [string]$x.Value))
                if ($k -in 'RIGHT', 'SPACE') { $idx = ($idx + 1) % $o.Count } elseif ($k -eq 'LEFT') { $idx = ($idx + $o.Count - 1) % $o.Count } elseif ($k -eq 'ENTER') { $f++ }
                $x.Value = $o[$idx]
            }
            default {
                $v = [string]$x.Value; $p = $x.Pos
                switch ($k) {
                    'ENTER' { $f++ }
                    'LEFT' { if ($p -gt 0) { $p-- } }
                    'RIGHT' { if ($p -lt $v.Length) { $p++ } }
                    'HOME' { $p = 0 }
                    'END' { $p = $v.Length }
                    'BS' { if ($p -gt 0) { $v = $v.Remove($p - 1, 1); $p-- } }
                    'DEL' { if ($p -lt $v.Length) { $v = $v.Remove($p, 1) } }
                    'CTRLU' { $v = ''; $p = 0 }
                    { $_ -in 'CHAR', 'SPACE' } {
                        $c = $script:KCh; if ($k -eq 'SPACE') { $c = ' ' }
                        if ($x.Type -eq 'name') { $c = $c.ToLowerInvariant(); if (-not (Test-RunnerName $c)) { $c = '' } }   # имя раннера: остальное не вводится
                        if ($c) { $v = $v.Insert($p, $c); $p++ }
                    }
                }
                $x.Value = $v; $x.Pos = $p
            }
        }
    }
}

# ── ход установки ──
# Каждый этап запускается отдельным процессом powershell.exe в той же консоли; его вывод перенаправлен в файл,
# а скрипты через $env:RS_EVENTS сообщают о шагах (см. Send-Event в Common.ps1). Экран показывает этапы, шаги с состоянием
# и временем, текущую команду и последние строки вывода. L — развернуть/свернуть вывод.
$script:PgPhases = New-Object -TypeName System.Collections.Generic.List[object]
$script:PgLogs = New-Object -TypeName System.Collections.Generic.List[string]
$script:PgOutFiles = New-Object -TypeName System.Collections.Generic.List[string]
$script:PgProc = $null; $script:PgFull = $false; $script:Tick = 0
function Initialize-Pg([string[]]$Titles) {
    $script:PgPhases.Clear(); $script:PgLogs.Clear(); $script:PgOutFiles.Clear(); $script:PgFull = $false
    foreach ($t in $Titles) { Add-PgPhase $t }
    $script:PgDir = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'; New-Item -ItemType Directory -Force -Path $script:PgDir | Out-Null
    $script:PgStamp = '{0:yyyyMMdd-HHmmss}' -f (Get-Date)
}
function Add-PgPhase([string]$Title) { $script:PgPhases.Add([pscustomobject]@{ Title = $Title; State = 'wait'; Seconds = 0 }) }
function Get-PgMark([string]$State) {
    switch ($State) {
        'ok' { Cl 'G' '+' } 'done' { Cl 'G' '+' } 'present' { Cl 'D' '=' } 'warn' { Cl 'Y' '!' } 'fail' { Cl 'R' 'x' } 'skipped' { Cl 'Y' '-' }
        'run' { Cl 'C' ([string]$script:Sym.Spin[$script:Tick % $script:Sym.Spin.Length]) }
        default { Cl 'D' 'o' }
    }
}
function Format-PgDur([double]$s) { $s = [int][Math]::Floor($s); if ($s -lt 60) { "$s$(T tui.s)" } else { '{0}:{1:00}' -f [int][Math]::Floor($s / 60), ($s % 60) } }
function Read-PgEvents {
    if (-not (Test-Path -LiteralPath $script:PgEv)) { return }
    try { $all = [IO.File]::ReadAllText($script:PgEv, [Text.Encoding]::UTF8).Split("`n") } catch { return }
    # последняя часть без перевода строки — ещё не дописанное событие
    for (; $script:PgEvN -lt $all.Count - 1; $script:PgEvN++) {
        $p = $all[$script:PgEvN].Split("`t")
        $a = ''; $b = ''; $c = ''; if ($p.Count -gt 1) { $a = $p[1] }; if ($p.Count -gt 2) { $b = $p[2] }; if ($p.Count -gt 3) { $c = $p[3] }
        switch ($p[0]) {
            'plan' { $script:PgTotal = $a; if ($b -and -not $script:PgLogs.Contains($b)) { $script:PgLogs.Add($b) } }
            'logfile' { if ($a -and -not $script:PgLogs.Contains($a)) { $script:PgLogs.Add($a) } }
            'step' { $script:PgSec = $true; $script:PgRows.Add([pscustomobject]@{ Title = "[$a/$($script:PgTotal)] $b"; State = 'run'; Watch = [Diagnostics.Stopwatch]::StartNew(); Seconds = -1 }); $script:PgCmd = '' }
            'done' { if ($script:PgRows.Count) { $r = $script:PgRows[$script:PgRows.Count - 1]; $r.State = $b; $r.Seconds = [double]$c }; $script:PgCmd = '' }
            'cmd' {
                if ($script:PgSec) { $script:PgCmd = $a }
                else { $script:PgRows.Add([pscustomobject]@{ Title = "`$ $a"; State = 'run'; Watch = [Diagnostics.Stopwatch]::StartNew(); Seconds = -1 }) }
            }
            'res' {
                if (-not $script:PgSec -and $script:PgRows.Count) { $r = $script:PgRows[$script:PgRows.Count - 1]; $r.State = $(if ($a -eq '0') { 'ok' } else { 'fail' }); $r.Seconds = [double]$b }
                $script:PgCmd = ''
            }
            'msg' { $script:PgMsg = $a }
            'warn' { $script:PgMsg = "! $a"; $script:PgWarn++ }
            'err' { $script:PgMsg = "x $a"; $script:PgErr = $a }
            'ask' { $script:PgAskQ.Add($a) }   # этап ждёт ответа на вопрос о лицензии (windows\Licenses.ps1, Test-License)
            'lic' { $script:PgMsg = "$($script:Sym.Lic) $c" }
        }
    }
}
# Дочитать новые строки вывода этапа (файл открыт дочерним процессом — читаем с FileShare.ReadWrite)
function Read-PgOutput {
    foreach ($src in $script:PgReaders) {
        if (-not $src.Stream) {
            if (-not (Test-Path -LiteralPath $src.Path)) { continue }
            try { $src.Stream = [IO.File]::Open($src.Path, 'Open', 'Read', 'ReadWrite') } catch { continue }
        }
        $buf = New-Object -TypeName byte[] -ArgumentList 65536
        while (($n = $src.Stream.Read($buf, 0, $buf.Length)) -gt 0) {
            $chars = New-Object -TypeName char[] -ArgumentList ($src.Decoder.GetCharCount($buf, 0, $n))
            [void]$src.Decoder.GetChars($buf, 0, $n, $chars, 0)
            $text = $src.Rest + [string]::new($chars)
            $parts = $text -split "`n"
            for ($i = 0; $i -lt $parts.Count - 1; $i++) {
                foreach ($seg in ($parts[$i].TrimStart([char]0xFEFF) -replace '\x1b\[[0-9;?]*[A-Za-z]', '').Split("`r")) { if ($seg.Trim()) { $script:PgLines.Add($seg.TrimEnd()) } }
            }
            $src.Rest = $parts[$parts.Count - 1]
        }
    }
}
function Show-PgScreen {
    $script:Tick++
    $script:Body.Clear()
    # этапы — одной строкой; если не помещаются, первые сворачиваются в многоточие
    $line = ''; $len = 0
    for ($i = $script:PgPhases.Count - 1; $i -ge 0; $i--) {
        $ph = $script:PgPhases[$i]
        if ($len -and $len + $ph.Title.Length + 7 -gt $script:IW) { $line = (Cl 'D' ($script:Sym.Ell + '  >  ')) + $line; break }
        $part = (Get-PgMark $ph.State) + ' ' + $ph.Title
        if ($len) { $line = $part + (Cl 'D' '  >  ') + $line; $len += $ph.Title.Length + 7 } else { $line = $part; $len = $ph.Title.Length + 2 }
    }
    $script:Body.Add($line); $script:Body.Add('')
    $nrows = $script:PgRows.Count
    if ($script:PgFull) { $stepsh = 0 } else { $stepsh = [Math]::Max(1, [Math]::Min($nrows, [int][Math]::Floor(($script:BH - 4) / 2))) }
    $logh = $script:BH - 4 - $stepsh
    if (-not $script:PgFull) {
        for ($i = [Math]::Max(0, $nrows - $stepsh); $i -lt $nrows; $i++) {
            $r = $script:PgRows[$i]
            $secs = $r.Seconds; if ($secs -lt 0) { $secs = $r.Watch.Elapsed.TotalSeconds }
            $d = Format-PgDur $secs
            $t = Get-Fit $r.Title ($script:IW - 4 - $d.Length)
            if ($r.State -eq 'run') { $t = Cl 'W' $t }
            $script:Body.Add((Get-PgMark $r.State) + ' ' + $t + ' ' + (Cl 'D' $d))
        }
        if ($nrows -eq 0) { $m = $script:PgMsg; if (-not $m) { $m = (T tui.waiting_output) + $script:Sym.Ell }; $script:Body.Add((Cl 'D' (Get-Fit $m $script:IW))) }
        if ($script:PgCmd) { $script:Body.Add((Cl 'D' (Get-Fit "  `$ $($script:PgCmd)" $script:IW))) } else { $script:Body.Add('') }
    }
    $script:Body.Add((Cl 'D' ('─' * $script:IW)))
    $from = [Math]::Max(0, $script:PgLines.Count - $logh)
    for ($i = $from; $i -lt $script:PgLines.Count; $i++) { $script:Body.Add((Format-PgLogLine $script:PgLines[$i])) }
    $script:CurRow = -1; Show-TuiFrame
}
function Format-PgLogLine([string]$l) {
    $t = Get-Fit $l $script:IW
    if ($l -match '\[OK\]|\[\+\]') { return (Cl 'G' $t) }
    if ($l -match '\[!!\]|\[x\]') { return (Cl 'R' $t) }
    if ($l -match '\[!\]') { return (Cl 'Y' $t) }
    if ($l -match '\[=\]|^\s*\$ |^\s*\| ') { return (Cl 'D' $t) }
    if ($l -match '^\[\d+/\d+\]') { return (Cl 'W' $t) }
    return $t
}
# Текст параметров для командной строки PowerShell: -Key 'value' / -Switch:$true (секреты сюда не попадают — они в окружении)
function ConvertTo-PsArgs([hashtable]$H) {
    $parts = foreach ($k in $H.Keys) {
        $v = $H[$k]
        if ($v -is [bool] -or $v -is [switch]) { if ([bool]$v) { "-$($k):`$true" } else { "-$($k):`$false" } }
        else { "-$k '$(([string]$v) -replace "'", "''")'" }
    }
    return ($parts -join ' ')
}
# Выполнить этап: $Index — номер этапа, $Body — текст PowerShell-кода для дочернего процесса. Возвращает $true при успехе.
function Start-PgPhase([int]$Index, [string]$Body) {
    $ph = $script:PgPhases[$Index]
    $n = $script:PgOutFiles.Count + 1
    $out = Join-Path -Path $script:PgDir -ChildPath ("menu-$($script:PgStamp)-$n.out"); $err = "$out.err"
    $script:PgOutFiles.Add($out)
    # пустой stdin: ни этап, ни его программы не читают клавиатуру консоли (иначе вопрос вроде лицензии sdkmanager
    # ждёт ввода, а Ctrl+C достаётся не меню)
    $in = Join-Path -Path $script:PgDir -ChildPath ("menu-$($script:PgStamp)-$n.in"); [IO.File]::WriteAllText($in, '')
    $script:PgEv = Join-Path -Path $script:PgDir -ChildPath ("events-$($script:PgStamp)-$n.tsv"); [IO.File]::WriteAllText($script:PgEv, '')
    $script:PgEvN = 0; $script:PgRows = New-Object -TypeName System.Collections.Generic.List[object]; $script:PgLines = New-Object -TypeName System.Collections.Generic.List[string]
    $script:PgSec = $false; $script:PgTotal = '?'; $script:PgCmd = ''; $script:PgMsg = ''; $script:PgWarn = 0; $script:PgErr = ''
    $script:PgReaders = @(
        [pscustomobject]@{ Path = $out; Stream = $null; Decoder = [Text.Encoding]::UTF8.GetDecoder(); Rest = '' },
        [pscustomobject]@{ Path = $err; Stream = $null; Decoder = [Text.Encoding]::UTF8.GetDecoder(); Rest = '' })
    $wrapper = @"
`$ErrorActionPreference = 'Stop'; `$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object -TypeName Text.UTF8Encoding -ArgumentList `$false } catch { }
`$code = 0
try {
$Body
} catch {
    Write-Host -Object ('[x] ' + `$_.Exception.Message)
    try { [IO.File]::AppendAllText(`$env:RS_EVENTS, ('err' + [char]9 + (`$_.Exception.Message -replace '[\t\r\n]', ' ') + [char]10), (New-Object -TypeName Text.UTF8Encoding -ArgumentList `$false)) } catch { }
    `$code = 1
}
exit `$code
"@
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($wrapper))
    $exe = (Get-Process -Id $PID).Path
    $oldNI = $env:RUNNER_NONINTERACTIVE
    # Вопросы о лицензиях во время этапа: этап пишет событие ask ID и ждёт файл ID.ans в каталоге RS_ASK;
    # меню показывает окно (функция Invoke-PgAsk, если есть; без неё — «нет») и пишет ответ y|n.
    $askDir = Join-Path -Path $script:PgDir -ChildPath ("ask-$($script:PgStamp)-$n"); New-Item -ItemType Directory -Force -Path $askDir | Out-Null
    $script:PgAskQ = New-Object -TypeName System.Collections.Generic.List[string]
    $env:RS_ASK = $askDir
    $env:RS_EVENTS = $script:PgEv; $env:RUNNER_NONINTERACTIVE = '1'   # остальные вопросы задаёт меню до запуска; дочерний процесс отвечает «нет»
    $ph.State = 'run'; $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $script:PgProc = Start-Process -FilePath $exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-OutputFormat', 'Text', '-EncodedCommand', $enc `
            -NoNewWindow -PassThru -RedirectStandardInput $in -RedirectStandardOutput $out -RedirectStandardError $err
        $null = $script:PgProc.Handle   # без этого у Start-Process -PassThru бывает пустой ExitCode
    } finally {
        Remove-Item -Path Env:\RS_EVENTS, Env:\RS_NEW_PW, Env:\RS_ASK -ErrorAction SilentlyContinue
        if ($null -eq $oldNI) { Remove-Item -Path Env:\RUNNER_NONINTERACTIVE -ErrorAction SilentlyContinue } else { $env:RUNNER_NONINTERACTIVE = $oldNI }
    }
    $foot = T tui.l_full_output_steps
    while (-not $script:PgProc.HasExited) {
        Read-PgEvents; Read-PgOutput
        while ($script:PgAskQ.Count) {
            $q = $script:PgAskQ[0]; $script:PgAskQ.RemoveAt(0)
            $ans = 'n'; if (Get-Command -Name Invoke-PgAsk -CommandType Function -ErrorAction SilentlyContinue) { $ans = Invoke-PgAsk $q }
            $tmp = Join-Path -Path $askDir -ChildPath "$q.tmp"; [IO.File]::WriteAllText($tmp, $ans)
            Move-Item -LiteralPath $tmp -Destination (Join-Path -Path $askDir -ChildPath "$q.ans") -Force
        }
        $script:TuiTitle = "$($ph.Title) · $(Format-PgDur $sw.Elapsed.TotalSeconds)"; $script:TuiFoot = $foot
        Show-PgScreen
        Read-TuiKey 300
        if ($script:Key -eq 'CHAR' -and $script:KCh -in 'l', 'L', 'д', 'Д') { $script:PgFull = -not $script:PgFull }
    }
    $script:PgProc.WaitForExit()
    $code = $script:PgProc.ExitCode; $script:PgProc = $null
    Start-Sleep -Milliseconds 100
    Read-PgEvents; Read-PgOutput
    foreach ($src in $script:PgReaders) { if ($src.Stream) { $src.Stream.Dispose() } }
    # экранный вывод этапа (stdout + stderr) — в один файл
    try { $e = [IO.File]::ReadAllText($err); if ($e.Trim()) { [IO.File]::AppendAllText($out, $e) }; Remove-Item -LiteralPath $err -ErrorAction SilentlyContinue } catch { }
    Remove-Item -LiteralPath $script:PgEv, $in -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $askDir -Recurse -Force -ErrorAction SilentlyContinue
    $ph.Seconds = $sw.Elapsed.TotalSeconds
    $fails = @($script:PgRows | Where-Object -FilterScript { $_.State -eq 'fail' }).Count
    if ($code -ne 0) { $ph.State = 'fail' } elseif ($fails -or $script:PgWarn) { $ph.State = 'warn' } else { $ph.State = 'ok' }
    $script:TuiFoot = ''
    return ($code -eq 0)
}
# Остановить дочерний процесс этапа со всеми его потомками (winget, msiexec, …)
function Stop-PgChild {
    if ($script:PgProc -and -not $script:PgProc.HasExited) { [void](Invoke-NativeText { & taskkill.exe /PID $script:PgProc.Id /T /F }) }
}
# Итоговый экран: этапы, время, логи; Enter — выйти
# $Foot — подсказка внизу (по умолчанию: Enter — продолжить); нажатая клавиша (ENTER/ESC) — в $script:PgFinishKey
function Show-PgFinish([string]$Title, [string]$Message = '', [string]$Foot = '') {
    while ($true) {
        $script:TuiTitle = $Title; $script:Body.Clear()
        foreach ($ph in $script:PgPhases) {
            $s = switch ($ph.State) { 'fail' { T tui.failed } 'warn' { T tui.with_warnings } 'ok' { T tui.done } default { T tui.not_run } }
            $script:Body.Add((Get-PgMark $ph.State) + ' ' + (Get-Fit $ph.Title ($script:IW - 30)) + ' ' + (Cl 'D' "$s · $(Format-PgDur $ph.Seconds)"))
        }
        $script:Body.Add('')
        if ($script:PgLogs.Count) { $script:Body.Add((T tui.detailed_command_log)); foreach ($l in $script:PgLogs) { $script:Body.Add('  ' + (Cl 'D' $l)) } }
        $script:Body.Add((T tui.screen_output)); foreach ($l in $script:PgOutFiles) { $script:Body.Add('  ' + (Cl 'D' $l)) }
        if ($Message) { $script:Body.Add(''); foreach ($l in (Split-Words $Message ($script:IW - 2))) { $script:Body.Add((Cl 'Y' $l)) } }
        $script:TuiFoot = if ($Foot) { $Foot } else { T tui.enter_continue_l_show }
        $script:CurRow = -1; Show-TuiFrame; Read-TuiKey
        if ($script:Key -in 'ENTER', 'ESC') { $script:PgFinishKey = $script:Key; break }
        if ($script:Key -eq 'CHAR' -and $script:KCh -in 'l', 'L', 'д', 'Д') { Show-PgOutput }
    }
}
# Просмотр всего экранного вывода с прокруткой
function Show-PgOutput {
    $all = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($f in $script:PgOutFiles) { try { foreach ($l in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) { $all.Add($l) } } catch { } }
    $top = [Math]::Max(0, $all.Count - $script:BH)
    $script:TuiTitle = T tui.install_output
    $script:TuiFoot = T tui.v_pgup_pgdn_home
    while ($true) {
        $script:Body.Clear()
        for ($i = $top; $i -lt $top + $script:BH -and $i -lt $all.Count; $i++) { $script:Body.Add((Get-Fit $all[$i] $script:IW)) }
        Show-TuiFrame; Read-TuiKey
        $max = [Math]::Max(0, $all.Count - $script:BH)
        switch ($script:Key) {
            'UP' { if ($top -gt 0) { $top-- } } 'DOWN' { if ($top -lt $max) { $top++ } }
            'PGUP' { $top = [Math]::Max(0, $top - $script:BH) } 'PGDN' { $top = [Math]::Min($max, $top + $script:BH) }
            'HOME' { $top = 0 } 'END' { $top = $max }
        }
        if ($script:Key -in 'ESC', 'ENTER' -or ($script:Key -eq 'CHAR' -and $script:KCh -in 'q', 'Q', 'l', 'L')) { break }
    }
}
# После выхода из TUI: итог этапов в обычной консоли (остаётся в истории)
function Write-PgSummary {
    Write-Host -Object ''
    Write-Host -Object (T tui.menu_summary) -ForegroundColor White
    foreach ($ph in $script:PgPhases) {
        switch ($ph.State) { 'ok' { $t = '[OK]'; $c = 'Green' } 'warn' { $t = '[!] '; $c = 'Yellow' } 'fail' { $t = '[!!]'; $c = 'Red' } default { $t = '[ ] '; $c = 'DarkGray' } }
        Write-Host -Object '  ' -NoNewline; Write-Host -Object $t -ForegroundColor $c -NoNewline; Write-Host -Object " $($ph.Title) " -NoNewline; Write-Host -Object "($(Format-PgDur $ph.Seconds))" -ForegroundColor DarkGray
    }
    # итоговые таблицы самих скриптов (из экранного вывода)
    foreach ($f in $script:PgOutFiles) {
        $on = $false
        $head = T common.summary
        try { foreach ($l in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) { if ($l.Contains($head)) { $on = $true }; if ($on) { Write-Host -Object "  $l" } } } catch { }
    }
    foreach ($l in $script:PgLogs) { Write-Host -Object "  $(T tui.command_log) $l" -ForegroundColor DarkGray }
    foreach ($l in $script:PgOutFiles) { Write-Host -Object "  $(T tui.screen_output) $l" -ForegroundColor DarkGray }
}
