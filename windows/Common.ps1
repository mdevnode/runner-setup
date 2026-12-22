$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

. (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1')
$script:Indent = ''
$script:Sym = @{
    Ell  = '...'
    Lic  = '!'
    Spin = '|/-\'
}
function Get-Fit([string]$s, [int]$w) {
    if ($w -lt 1) { return '' }
    $e = $script:Sym.Ell
    if ($s.Length -gt $w) { $s = $(if ($w -gt $e.Length) { $s.Substring(0, $w - $e.Length) + $e } else { $s.Substring(0, $w) }) }
    return $s + (' ' * ($w - $s.Length))
}
function Get-Fit2([string]$s, [int]$w) {
    $parts = @($s -split ' / ')
    if ($s.Length -le $w -or $parts.Count -lt 2) { return @((Get-Fit $s $w), (Get-Fit '' $w)) }
    $best = 1; $bd = [int]::MaxValue
    for ($k = 1; $k -lt $parts.Count; $k++) {
        $l = [Math]::Max(($parts[0..($k - 1)] -join ' / ').Length, ($parts[$k..($parts.Count - 1)] -join ' / ').Length)
        if ($l -lt $bd) { $best = $k; $bd = $l }
    }
    return @((Get-Fit ($parts[0..($best - 1)] -join ' / ') $w), (Get-Fit ($parts[$best..($parts.Count - 1)] -join ' / ') $w))
}
function Get-TokenName([ValidateSet('Pat', 'Runner')][string]$Kind) {
    if ($Kind -eq 'Pat') { return (T common.personal_access_token_pat) }
    return (T common.self_hosted_runner_token)
}
function Get-TokenField([ValidateSet('Auto', 'Manual')][string]$Kind) {
    if ($Kind -eq 'Auto') { return ((T common.automatic) + ': ' + (Get-TokenName -Kind Pat)) }
    return ((T common.manual) + ': ' + (Get-TokenName -Kind Runner))
}
function Get-RunnerTypeLabel([string]$Type) {
    switch ($Type) { 'once' { return (T common.rtype_once) } 'auto' { return (T common.rtype_auto) } default { return (T common.rtype_persistent) } }
}
function Get-RunnerTypeOptions { return ((@('persistent', 'once', 'auto') | ForEach-Object -Process { Get-RunnerTypeLabel -Type $_ }) -join '/') }
function Get-RunnerTypeKey([string]$Label) {
    foreach ($k in @('persistent', 'once', 'auto')) { if ($Label -ceq (Get-RunnerTypeLabel -Type $k) -or $Label -ceq $k) { return $k } }
    return 'persistent'
}
function Get-RunnerTypeToken([string]$Type) { if ($Type -eq 'auto') { return 'pat' }; return 'runner' }
$script:Sec = $null
$script:SecN = 0; $script:PlanTotal = 0
$script:SumRows = New-Object -TypeName System.Collections.Generic.List[object]
$script:CatalogDir = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data\catalog'
function Get-CatalogRows([string]$Name) {
    $f = Join-Path -Path $script:CatalogDir -ChildPath $Name
    if (-not (Test-Path -LiteralPath $f)) { return }
    foreach ($l in [System.IO.File]::ReadAllLines($f)) { if ($l.Trim() -and -not $l.TrimStart().StartsWith('#')) { , @($l -split "`t") } }
}
. (Join-Path -Path $PSScriptRoot -ChildPath 'Licenses.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath 'Store.ps1')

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

function Get-InstallLog {
    if (-not $env:RS_LOG) {
        $dir = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $env:RS_LOG = Join-Path -Path $dir -ChildPath ('install-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    }
    if (-not $script:EvLog) { $script:EvLog = $true; Send-Event logfile $env:RS_LOG }
    return $env:RS_LOG
}
function Open-CmdLogs {
    $enc = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false
    $ws = @(New-Object -TypeName IO.StreamWriter -ArgumentList ((Get-InstallLog), $true, $enc))
    foreach ($w in $ws) { $w.AutoFlush = $true }
    return ,$ws
}
function Format-Duration([double]$Seconds) {
    $s = [int][Math]::Round($Seconds)
    if ($s -lt 60) { return "$s $(T common.s)" }
    return '{0} {1} {2:00} {3}' -f [int][Math]::Floor($s / 60), (T common.m), ($s % 60), (T common.s)
}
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
$script:AnsiRx = [string][char]27 + '\[[0-9;?]*[A-Za-z]'
function Test-ProgressLine([string]$Line) {
    $t = $Line.Trim()
    if ($t -eq '') { return $true }
    if ($t -match '^[-\\|/]+$') { return $true }
    if ($t -match '[\u2580-\u259F]') { return $true }
    if ($t -match '[\d.,]+\s*[KMGT]?i?B\s*/\s*[\d.,]+\s*[KMGT]?i?B\s*$') { return $true }
    if ($t -match '^\S{0,40}\s*\d{1,3}(\.\d+)?\s*%$') { return $true }
    return $false
}
function Stop-ProcessTree([int]$Id) {
    if (Get-Command -Name taskkill.exe -CommandType Application -ErrorAction SilentlyContinue) { [void](Invoke-NativeText { & taskkill.exe /PID $Id /T /F }) }
    else { Stop-Process -Id $Id -Force -ErrorAction SilentlyContinue }
}
$script:ConfigTimeoutSec = 600
$script:ConfigStallSec = 300
function Invoke-Logged([string]$Exe, [string[]]$Arguments = @(), [string]$Show = '', [string[]]$InputLines = @(), [int]$TimeoutSec = 0, [int]$StallSec = 0, [int]$BeatSec = 60) {
    if (-not $Show) { $Show = Format-CommandLine $Exe $Arguments }
    Write-Host -Object "$($script:Indent)" -NoNewline; Write-Host -Object '$ ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object $Show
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
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
    $psi.EnvironmentVariables['WSL_UTF8'] = '1'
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
                $msg = '{0} {1} / {2}: {3}' -f (T common.running), (Format-Duration $el), (T common.last_line), (Get-Fit $last 100).TrimEnd()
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
        if ($p -and -not $p.HasExited) { Stop-ProcessTree $p.Id }
        foreach ($w in $ws) { $w.Dispose() }
        if ($oldEnc) { try { [Console]::OutputEncoding = $oldEnc } catch { } }
    }
    $sw.Stop()
    return [pscustomobject]@{ Code = [int]$code; Seconds = $sw.Elapsed.TotalSeconds; Tail = @($tail.ToArray()) }
}
function Invoke-LoggedInline([string]$Exe, [string[]]$Arguments, [string]$Show) {
    $ErrorActionPreference = 'Continue'
    $tail = New-Object -TypeName System.Collections.Generic.Queue[string]
    $ws = Open-CmdLogs
    $oldEnc = $null; $oldWsl = $env:WSL_UTF8
    $env:WSL_UTF8 = '1'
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
function Write-CmdResult([string]$Kind, $R) {
    $t = Format-Duration $R.Seconds
    switch ($Kind) {
        'ok'      { $tag = '[OK]'; $c = 'Green';    $m = T common.done_2 }
        'present' { $tag = '[=]';  $c = 'DarkGray'; $m = T common.already_installed_2 }
        'reboot'  { $tag = '[OK]'; $c = 'Yellow';   $m = T common.installed_reboot_required }
        default   { $tag = '[!!]'; $c = 'Red';      $m = '{0} {1} (0x{1:X8})' -f (T common.failed_code), $R.Code }
    }
    Write-Host -Object "$($script:Indent)  " -NoNewline; Write-Host -Object $tag -ForegroundColor $c -NoNewline; Write-Host -Object " $m / $t"
    Send-Event res $(if ($Kind -eq 'fail') { $R.Code } else { 0 }) ([int]$R.Seconds)
    if ($Kind -eq 'fail') {
        foreach ($l in $R.Tail) { Write-Host -Object "$($script:Indent)     | $l" -ForegroundColor DarkGray }
        Write-Host -Object "$($script:Indent)     $(T common.full_log) $(Get-InstallLog)" -ForegroundColor DarkGray
    }
    if ($script:Sec) {
        switch ($Kind) { 'present' { $script:Sec.Present++ } 'fail' { $script:Sec.Fail++ } default { $script:Sec.Ok++ } }
    }
}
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
function Invoke-Cmd {
    $exe = [string]$args[0]
    [string[]]$rest = @(); if ($args.Count -gt 1) { $rest = @($args[1..($args.Count - 1)] | ForEach-Object -Process { [string]$_ }) }
    $r = Invoke-Logged $exe $rest
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    $global:LASTEXITCODE = $r.Code
}

function Invoke-LoggedTimed([string]$Exe, [string[]]$Arguments = @(), [string[]]$InputLines = @(), [int]$TimeoutSec = 3600, [int]$StallSec = 900) {
    $r = Invoke-Logged $Exe $Arguments '' $InputLines $TimeoutSec $StallSec 30
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    $global:LASTEXITCODE = $r.Code
}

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
    Save-Snapshot
    $st = if ($s.Skipped) { 'skipped' } elseif ($s.Fail -and -not $s.Ok) { 'fail' } elseif ($s.Fail -or $s.Warn) { 'warn' } elseif ($s.Ok) { 'ok' } elseif ($s.Present) { 'present' } else { 'done' }
    $script:SumRows.Add([pscustomobject]@{ N = $s.N; Title = $s.Title; Status = $st; Seconds = $s.Watch.Elapsed.TotalSeconds })
    Send-Event done $s.N $st ([int]$s.Watch.Elapsed.TotalSeconds)
    $script:Sec = $null; $script:Indent = ''
}
function Section([string]$Flag, [string]$Title = '', [bool]$Present = $false, [bool]$Skip = $false) {
    if (-not [bool](Get-Variable -Name $Flag -ValueOnly -ErrorAction SilentlyContinue)) { return $false }
    Close-Section
    $script:SecN++
    if (-not $Title) { $Title = $Flag }
    $script:Sec = [pscustomobject]@{ N = $script:SecN; Flag = $Flag; Title = $Title; Ok = 0; Present = 0; Fail = 0; Warn = $false; Skipped = $false; LicOk = $false; Watch = [Diagnostics.Stopwatch]::StartNew() }
    Add-ManifestEntry 'group' $Flag $Title
    Write-Host -Object ''
    Write-Host -Object ('[{0}/{1}] ' -f $script:SecN, $script:PlanTotal) -ForegroundColor Cyan -NoNewline; Write-Host -Object $Title -ForegroundColor White
    Send-Event step $script:SecN $Title
    Write-LogLine ('##### [{0}/{1}] {2} ({3})' -f $script:SecN, $script:PlanTotal, $Title, $Flag)
    $script:Indent = '  '
    if ($Present) { Write-Host -Object '  [=] ' -ForegroundColor DarkGray -NoNewline; Write-Host -Object (T common.already_installed_2); $script:Sec.Present++; return $false }
    if ($Skip) { Write-Host -Object '  [-] ' -ForegroundColor Yellow -NoNewline; Write-Host -Object (T common.skipped_prerequisite_missing); $script:Sec.Skipped = $true; return $false }
    $lic = @(Get-LicForFlag $Flag)
    foreach ($id in $lic) {
        if (Test-License $id) { continue }
        Write-Host -Object '  [-] ' -ForegroundColor Yellow -NoNewline; Write-Host -Object (T common.skipped_license_terms_not); $script:Sec.Skipped = $true; return $false
    }
    if ($lic.Count) { $script:Sec.LicOk = $true }
    Write-ActNote $Flag
    return $true
}
function Format-SummaryCounts([hashtable]$Counts, [int]$FailedPackages = 0) {
    $line = '  {0}: {1}: {2} / {3}: {4} / {5}: {6} / {7}: {8} / {9}: {10}' -f (T common.summary_steps), (T common.installed), $Counts.ok, (T common.present), $Counts.present, (T common.warnings), $Counts.warn, (T common.failed_2), $Counts.fail, (T common.skipped), $Counts.skipped
    if ($FailedPackages -gt 0) { $line += ' / ' + (T common.summary_packages_failed "$FailedPackages") }
    return $line
}
function Get-EnvVerdict([hashtable]$Counts, [int]$FailedPackages = 0) {
    if ($Counts.fail -gt 0) { return 'fail' }
    if ($FailedPackages -gt 0 -or $Counts.warn -gt 0) { return 'warn' }
    return 'ok'
}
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
    Write-Host -Object (Format-SummaryCounts -Counts $cnt -FailedPackages $script:WingetFailed.Count)
    Write-LicSummary
    Write-Host -Object "  $(T common.full_log) $(Get-InstallLog)" -ForegroundColor DarkGray
    $script:SumRows.Clear()
    $script:SumVerdict = Get-EnvVerdict -Counts $cnt -FailedPackages $script:WingetFailed.Count
}

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw (T common.need_admin)
    }
}

function Get-RunnerArch {
    switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw (T common.arch_unsupported $env:PROCESSOR_ARCHITECTURE) }
    }
}

. (Join-Path -Path $PSScriptRoot -ChildPath 'Labels.ps1')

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

function Assert-Sha256([string]$Path, [string]$Expected) {
    $got = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if (-not $Expected -or $got -ne $Expected.Trim().ToUpperInvariant()) { throw (T common.checksum_mismatch $Path $Expected $got) }
}

$script:NameRegex = '^[a-z0-9-]+$'
function Test-RunnerName([string]$Name) { $Name -cmatch $script:NameRegex }
function Assert-RunnerName([string]$Name) {
    if (-not (Test-RunnerName $Name)) {
        throw (T common.bad_runner_name $Name)
    }
}

function Get-SafeName([string]$s) { ($s -replace '[^A-Za-z0-9_.-]', '-').Trim('-') }

function Get-RunnerId([string]$Dir, [string]$Folder) {
    if ($Dir) { return Get-SafeName $Dir }
    if ($Folder) { return $Folder }
    return 'default'
}
$script:DockerSubdirs = @('docker', 'docker-win')
function Get-DockerSubdir([string]$ContainerOs) { if ($ContainerOs -eq 'Windows') { 'docker-win' } else { 'docker' } }
function Get-RunnerBase([string]$Dir) { if ((Split-Path -Path $Dir -Leaf) -in $script:DockerSubdirs) { Split-Path -Path $Dir -Parent } else { $Dir } }
function Resolve-RunnerDir([string]$Platform, [string]$Dir, [string]$Folder, [string]$User, [bool]$Docker, [bool]$Remove, [string]$ContainerOs = 'Linux', [int]$Num = 0, [string]$SlotPath = '') {
    $home_ = Get-AccountHome $User
    $script:RunnerSlot = ''
    if ($Dir) { $base = if ($Dir.StartsWith('~')) { $home_ + $Dir.Substring(1) } else { $Dir } }
    elseif ($Folder) { $base = Join-Path -Path $home_ -ChildPath "git-runner\$(Get-RunnerId '' $Folder)\$Platform" }
    elseif ($Remove) {
        $base = $(if ($Num) { Find-RunnerByNumber $home_ $Num } else { '' })
        if (-not $base) { $base = Find-RunnerByTag $home_ }
        if (-not $base) { $base = Join-Path -Path $home_ -ChildPath 'runner' }
        $script:RunnerSlot = Get-RunnerSlotOf $base $home_
    }
    elseif ($SlotPath) { $base = $SlotPath; $script:RunnerSlot = Get-RunnerSlotOf $base $home_ }
    else { return '' }
    if ($Remove) {
        foreach ($sd in $script:DockerSubdirs) { $d = Join-Path -Path $base -ChildPath $sd; if (Test-Path -Path (Join-Path -Path $d -ChildPath '.runner-setup')) { return $d } }
        return $base
    }
    if ($Docker) { return (Join-Path -Path $base -ChildPath (Get-DockerSubdir $ContainerOs)) }
    return $base
}
function Get-SlotGroup {
    switch ([string]$script:RunnerKind) {
        'org' { return "orgs.$(ConvertTo-RunnerPart ([string]$script:RunnerArg1))" }
        'repo' { return "repos.$(ConvertTo-RunnerPart ([string]$script:RunnerArg1))" }
        default { return 'runners' }
    }
}
function Get-RunnerSlotOf([string]$Base, [string]$Home_) {
    $root = Join-Path -Path $Home_ -ChildPath 'git-runner'
    if ($Base -match ('^' + [regex]::Escape($root) + '[\\/]((repos|orgs)(\.[^\\/]+)?|runners)[\\/]([1-9][0-9]*)$')) { return "$($Matches[1])/$($Matches[4])" }
    return ''
}
function Test-SlotFree([string]$Path) { return (-not (Test-Path -LiteralPath $Path)) -or ((Test-Path -LiteralPath $Path -PathType Container) -and -not @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue).Count) }
function Request-RunnerSlot([string]$Root, [int]$N) {
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    $d = Join-Path -Path $Root -ChildPath "$N"
    if (Test-Path -LiteralPath $d) { if (Test-SlotFree $d) { return $d }; return '' }
    try { [void][IO.Directory]::CreateDirectory($d); return $d } catch { return '' }
}
function Test-RunnerNumberTaken([int]$N, [string]$Home_) {
    $used = Get-RunnerUsedNames
    if ($script:RunnerNums -and $script:RunnerNums.Contains($N)) { return $true }
    if ($used.Contains("$($script:RunnerBase)-$N")) { return $true }
    foreach ($t in $used) { if ($t -match "^[a-z]+\.(repo|org|runner)\..*-$N$") { return $true } }
    if ($Home_) { foreach ($d in @(Get-ChildItem -Path (Join-Path -Path $Home_ -ChildPath "git-runner\*\$N") -Directory -ErrorAction SilentlyContinue)) { if (-not (Test-SlotFree $d.FullName)) { return $true } } }
    return $false
}
function Select-RunnerNumber([string]$Home_, [int]$Wanted, [bool]$Claim) {
    $root = Join-Path -Path $Home_ -ChildPath "git-runner\$(Get-SlotGroup)"
    $script:SlotPath = ''
    if ($Wanted) {
        if (Test-RunnerNumberTaken $Wanted $Home_) { throw (T common.runner_number_taken "$($script:RunnerBase)-$Wanted") }
        if ($Claim) { $script:SlotPath = Request-RunnerSlot $root $Wanted; if (-not $script:SlotPath) { throw (T common.runner_number_taken "$($script:RunnerBase)-$Wanted") } }
        return $Wanted
    }
    for ($n = 1; $n -le 999; $n++) {
        if (Test-RunnerNumberTaken $n $Home_) { continue }
        if ($Claim) { $script:SlotPath = Request-RunnerSlot $root $n; if (-not $script:SlotPath) { continue } }
        return $n
    }
    return 0
}
function Find-RunnerByNumber([string]$Home_, [int]$N) {
    $hits = @(Get-ChildItem -Path (Join-Path -Path $Home_ -ChildPath "git-runner\*\$N") -Directory -ErrorAction SilentlyContinue | Where-Object -FilterScript { $b = $_.FullName; @(@($b) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $b -ChildPath $_ }) | Where-Object -FilterScript { Test-Path -LiteralPath (Join-Path -Path $_ -ChildPath '.runner-setup') }).Count })
    if ($hits.Count -eq 1) { return $hits[0].FullName }
    return ''
}
function Find-RunnerByTag([string]$Home_) {
    $want = [string]$script:RunnerBase; if (-not $want) { return '' }
    $num = [int](Get-Variable -Name Number -ValueOnly -ErrorAction SilentlyContinue)
    $hits = New-Object -TypeName System.Collections.Generic.List[string]
    $cand = @(Get-ChildItem -Path (Join-Path -Path $Home_ -ChildPath 'git-runner\*\*') -Directory -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName })
    foreach ($r in @(Get-InstalledRunners)) { $cand += $r.Dir }
    foreach ($b in ($cand | Select-Object -Unique)) {
        foreach ($d in @($b) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $b -ChildPath $_ })) {
            $t = Get-Marker $d 'RUNNER'; if (-not $t) { continue }
            $ok = $(if ($num) { $t -eq "$want-$num" } else { $t -match ('^' + [regex]::Escape($want) + '-[0-9]+$') })
            if ($ok -and -not $hits.Contains($b)) { $hits.Add($b) }
        }
    }
    if ($hits.Count -eq 1) { return $hits[0] }
    if ($script:RepoInfo) {
        $legacy = Join-Path -Path $Home_ -ChildPath "git-runner\$($script:RepoInfo.Name)\$($script:RunnerForge)"
        foreach ($d in @($legacy) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $legacy -ChildPath $_ })) { if (Test-Path -LiteralPath (Join-Path -Path $d -ChildPath '.runner-setup')) { return $legacy } }
    }
    return ''
}
function Update-RunnerMap([string]$Home_) {
    $root = Join-Path -Path $Home_ -ChildPath 'git-runner'
    if (-not (Test-Path -LiteralPath $root)) { return }
    $rows = New-Object -TypeName System.Collections.Generic.List[string]
    $seen = @{}
    $dirs = @()
    foreach ($k in 'repos\*', 'orgs\*', '*\*') { $dirs += @(Get-ChildItem -Path (Join-Path -Path $root -ChildPath $k) -Directory -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName }) }
    foreach ($b in $dirs) {
        if ($seen.ContainsKey($b)) { continue }
        $m = $null
        foreach ($d in @($b) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $b -ChildPath $_ })) { if (-not $m -and (Test-Path -LiteralPath (Join-Path -Path $d -ChildPath '.runner-setup'))) { $m = $d } }
        if (-not $m) { continue }
        $seen[$b] = $true
        $slot = Get-RunnerSlotOf $b $Home_; if (-not $slot) { $slot = '-' }
        $rows.Add((@($slot) + @('PLATFORM', 'KIND', 'SERVER', 'ARG1', 'ARG2', 'NUMBER', 'RUNNER', 'MODE', 'USER' | ForEach-Object -Process { Get-Marker $m $_ }) + @($b)) -join "`t")
    }
    $map = Join-Path -Path $root -ChildPath 'runners.tsv'
    if ($rows.Count) { Set-Content -LiteralPath $map -Encoding UTF8 -Value (@("#slot`tplatform`tkind`tserver`targ1`targ2`tnumber`trunner`tmode`tuser`tdir") + $rows) }
    elseif (Test-Path -LiteralPath $map) { Remove-Item -LiteralPath $map -Force }
}

function Format-ServiceDiag($Service, [object[]]$Events = @(), [string]$LogName = '', [string[]]$LogLines = @()) {
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    $out.Add((T runner.service_diag))
    if ($Service) { $out.Add('  ' + (T runner.service_diag_state "$($Service.Name)" "$($Service.State)" "$($Service.StartName)" "$($Service.ExitCode)")) }
    else { $out.Add('  ' + (T runner.service_diag_missing)) }
    if ($Events.Count) {
        $out.Add('  ' + (T runner.service_diag_events))
        foreach ($e in $Events) { $out.Add(('    {0} {1}: {2}' -f ([datetime]$e.TimeCreated).ToString('HH:mm:ss'), $e.Id, ([string]$e.Message -split "`r?`n")[0]).TrimEnd()) }
    }
    if ($LogLines.Count) {
        $out.Add('  ' + (T runner.service_diag_runner_log $LogName))
        foreach ($l in $LogLines) { $out.Add("    $($l.Trim())") }
    }
    return ,$out.ToArray()
}
function Get-RunnerServiceDiag([string]$Dir, [datetime]$Since) {
    $sf = Join-Path -Path $Dir -ChildPath '.service'
    $name = $(if (Test-Path -LiteralPath $sf) { (Get-Content -LiteralPath $sf -TotalCount 1).Trim() } else { '' })
    $all = @(Get-CimInstance -ClassName Win32_Service -ErrorAction SilentlyContinue)
    $svc = $(if ($name) { $all | Where-Object -FilterScript { $_.Name -eq $name } } else { $all | Where-Object -FilterScript { $_.PathName -like "*$Dir\*" } }) | Select-Object -First 1
    $ev = New-Object -TypeName System.Collections.Generic.List[object]
    if ($svc) {
        $keys = @($svc.Name, $svc.DisplayName) | Where-Object -FilterScript { $_ }
        foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Service Control Manager'; StartTime = $Since } -ErrorAction SilentlyContinue)) {
            $m = [string]$e.Message
            if (@($keys | Where-Object -FilterScript { $m.Contains($_) }).Count) { $ev.Add($e) }
        }
    }
    foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'ActionsRunnerService'; StartTime = $Since } -ErrorAction SilentlyContinue)) { $ev.Add($e) }
    $evs = @($ev | Sort-Object -Property TimeCreated | Select-Object -Last 8)
    $log = Get-ChildItem -Path (Join-Path -Path $Dir -ChildPath '_diag\*.log') -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime | Select-Object -Last 1
    $lines = @()
    if ($log) { $lines = @(Get-Content -LiteralPath $log.FullName -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_ -match '\bERR\b|Exception' } | Select-Object -Last 10) }
    $ln = $(if ($log) { $log.FullName } else { '' })
    return (Format-ServiceDiag -Service $svc -Events $evs -LogName $ln -LogLines $lines)
}
function Write-RunnerServiceDiag([string]$Dir, [datetime]$Since) {
    foreach ($l in (Get-RunnerServiceDiag -Dir $Dir -Since $Since)) {
        Write-Host -Object "$($script:Indent)$l" -ForegroundColor Yellow
        Write-LogLine $l
    }
}
function Grant-DirAccess([string]$Path, [string]$User, [string]$Rights = 'F') {
    if (-not $User -or $User -match '^(NT AUTHORITY\\)?(SYSTEM|LocalSystem)$') { return }
    $ic = @(Invoke-NativeText { & icacls.exe $Path /grant "${User}:(OI)(CI)$Rights" /T /C })
    if ($LASTEXITCODE) { Write-Warn "icacls ${User}: $($ic -join ' ')" }
}

function Get-DockerState {
    if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) { return 'missing' }
    try { [void](Invoke-NativeText { & docker info }); if ($LASTEXITCODE -eq 0) { return 'ok' } } catch { }
    return 'stopped'
}
function Test-DockerReady { (Get-DockerState) -eq 'ok' }

$script:TsCache = @{}
$script:WingetList = $null
function Reset-ToolState { $script:TsCache = @{}; $script:WingetList = $null; $script:KsMemo = @{} }
function Invoke-ToolCmd([string]$Exe, [string[]]$ToolArgs, [int]$TimeoutMs = 10000) {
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
function Test-ToolInstaller([string]$Id) {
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
function Test-VersionStack([string]$Key) { $Key.ToLowerInvariant() -in @('node', 'go', 'pythons', 'jdks', 'dotnetall') }
function Test-VersionPresent([string]$Key, [string]$Ver, [string]$ToolCache = '', [string]$Arch = '', [string]$JdkRoot = '', [string]$DotnetRoot = '') {
    if (-not $ToolCache) { $ToolCache = $(if ($env:AGENT_TOOLSDIRECTORY) { $env:AGENT_TOOLSDIRECTORY } else { 'C:\hostedtoolcache\windows' }) }
    if (-not $Arch) { $Arch = try { Get-RunnerArch } catch { 'x64' } }
    $tc = { param($t, $pat) [bool](@(Get-ChildItem -Path (Join-Path -Path $ToolCache -ChildPath "$t\$pat\$Arch.complete") -ErrorAction SilentlyContinue).Count) }
    switch ($Key.ToLowerInvariant()) {
        'node' { return (& $tc 'node' "$Ver.*") }
        'go' { return ((& $tc 'go' "$Ver.*") -or (& $tc 'go' $Ver)) }
        'pythons' { return (& $tc 'Python' "$Ver.*") }
        'jdks' {
            if (-not $JdkRoot -and $env:ProgramFiles) { $JdkRoot = Join-Path -Path $env:ProgramFiles -ChildPath 'Eclipse Adoptium' }
            if ($JdkRoot -and @(Get-ChildItem -LiteralPath $JdkRoot -Directory -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.Name -match "^jdk-$([regex]::Escape($Ver))[.+_-]" }).Count) { return $true }
            return (& $tc 'Java_Temurin-Hotspot_jdk' "$Ver.*")
        }
        'dotnetall' {
            if (-not $DotnetRoot -and $env:ProgramFiles) { $DotnetRoot = Join-Path -Path $env:ProgramFiles -ChildPath 'dotnet' }
            if (-not $DotnetRoot) { return $false }
            return [bool](@(Get-ChildItem -Path (Join-Path -Path $DotnetRoot -ChildPath "sdk\$Ver.*") -Directory -ErrorAction SilentlyContinue).Count)
        }
    }
    return $false
}
function Get-MissingVersions([string]$Key, [string[]]$Versions, [string]$ToolCache = '', [string]$Arch = '') {
    @($Versions | Where-Object -FilterScript { $_ -and -not (Test-VersionPresent -Key $Key -Ver $_ -ToolCache $ToolCache -Arch $Arch) })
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
    Write-ToolStateLog (T common.tool_state_log $k $(if ($s.Installed) { T common.ts_installed } else { T common.ts_missing }) $(if ($s.Version) { $s.Version } else { '?' }) $(if ($s.Source) { $s.Source } else { '-' }) $(if ($s.Broken) { T common.ts_broken } else { '' }) $(if ($s.Probe) { $s.Probe } else { '-' }) "$cmd $($va -join ' ')")
    return $s
}
function Get-ToolStateNote($State) {
    $src = $(if ($State.Source -eq 'installer') { T menu.state_src_installer } else { T menu.state_src_command })
    $t = $(if ($State.Broken) { T menu.state_broken $src } elseif ($State.Version) { T menu.state_have $src $State.Version } else { T menu.state_have_nov $src })
    if ($State.Probe -eq 'fail') { $t += ' / ' + (T menu.state_probe_fail) }
    return $t
}

function Get-WslDefaultVersion([string]$Text) {
    foreach ($l in ($Text -split "`r?`n")) { if ($l -match ':\s*([12])\s*$') { return $Matches[1] } }
    return ''
}
function Get-WslDistros([string]$Text) {
    $out = @()
    foreach ($l in ($Text -split "`r?`n")) {
        if ($l -match '^\s*(\*?)\s*(\S.*?)\s{2,}(\S+)\s+([12])\s*$') { $out += [pscustomobject]@{ Name = $Matches[2]; State = $Matches[3]; Version = $Matches[4]; Default = ($Matches[1] -eq '*') } }
    }
    return $out
}
function Invoke-WslText([string[]]$WslArgs) {
    $old = $null
    try { $old = [Console]::OutputEncoding; [Console]::OutputEncoding = [Text.Encoding]::Unicode } catch { $old = $null }
    try {
        $lines = @(Invoke-NativeText { & wsl.exe @WslArgs })
        $code = $LASTEXITCODE
    } catch { return @{ Code = 1; Text = '' } }
    finally { if ($old) { try { [Console]::OutputEncoding = $old } catch { $null = $_ } } }
    return @{ Code = $code; Text = ((($lines -join "`n") -replace "[`0\uFEFF]", '')) }
}
function ConvertTo-WslName([string]$Text) {
    return (($Text -replace '[\p{Cc}\p{Cf}\uFEFF]', '').Trim())
}
function Get-WslDistroNames([string]$ListText, [string]$QuietText) {
    $names = @(Get-WslDistros $ListText | ForEach-Object -Process { ConvertTo-WslName $_.Name })
    if (-not $names.Count) { $names = @(($QuietText -split "`r?`n") | ForEach-Object -Process { ConvertTo-WslName $_ } | Where-Object -FilterScript { $_ -match '^[\w.-]+$' }) }
    return @($names | Where-Object -FilterScript { $_ -and $_ -notmatch '^docker-desktop' } | Select-Object -Unique)
}
function Find-WslDistros {
    $lv = Invoke-WslText @('--list', '--verbose')
    $q = $(if (@(Get-WslDistros $lv.Text).Count) { @{ Text = '' } } else { Invoke-WslText @('--list', '--quiet') })
    $script:WslState = $null
    return @(Get-WslDistroNames $lv.Text $q.Text)
}
function Test-WslDistro([string]$Name) {
    $r = Invoke-WslText @('--distribution', $Name, '--user', 'root', '--', 'true')
    return @{ Ok = ($r.Code -eq 0); Text = ((($r.Text -split "`r?`n") | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { $_ }) -join ' ') }
}
function Format-WslDistroError([string]$Name, [string[]]$Found, [string]$WslText) {
    $list = $(if ($Found.Count) { ($Found | ForEach-Object -Process { "'$_'" }) -join ', ' } else { T menu.wsl_distro_none_found })
    $lines = @((T menu.wsl_distro_not_found $Name), (T menu.wsl_distros_found $list))
    if ($WslText) { $lines += (T menu.wsl_said $WslText) }
    $lines += (T menu.wsl_distro_per_user "$env:USERDOMAIN\$env:USERNAME")
    return ($lines -join "`n")
}
function Get-WslMenuArgs([string]$Distro, [string]$Lang, [string]$MenuPath) {
    return @('--distribution', $Distro, '--user', 'root', '--', 'env', "MENU_LANG=$Lang", 'bash', $MenuPath)
}
$script:WslState = $null
function Get-WslState([switch]$Refresh) {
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

function Get-DockerOs { try { ((& docker info --format '{{.OSType}}') | Select-Object -First 1).Trim() } catch { '' } }

function Read-Confirm([string]$Question, [bool]$Default = $true) {
    $redirected = try { [Console]::IsInputRedirected } catch { $true }
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive -or $redirected) {
        Write-Warn "$Question - $(T common.no_console_answer_no)"
        return $false
    }
    try { $a = Read-Host -Prompt "$Question [$(if ($Default) { 'Y/n' } else { 'y/N' })]" } catch { return $false }
    if (-not $a) { return $Default }
    return ($a -match '^(y|yes|д|да)$')
}

function Initialize-PsGallery {
    if ($script:PsGalleryReady) { return }; $script:PsGalleryReady = $true
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) { Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope AllUsers -Force -Confirm:$false | Out-Null }
        Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    } catch { Write-Warn "PSGallery: $($_.Exception.Message)" }
}

$script:WingetFailed = New-Object -TypeName System.Collections.Generic.List[string]
$script:WingetRebootNeeded = $false
function ConvertTo-ExitCode([string]$Hex) { [int][BitConverter]::ToInt32([BitConverter]::GetBytes([Convert]::ToUInt32($Hex.Substring(2), 16)), 0) }
function Get-WingetCodes([string]$Kind) { @(Get-CatalogRows -Name 'winget-codes.tsv' | Where-Object -FilterScript { $_[0] -eq $Kind } | ForEach-Object -Process { ConvertTo-ExitCode $_[1] }) }
$script:WingetOkCodes = Get-WingetCodes 'ok'
$script:WingetRebootCodes = Get-WingetCodes 'reboot'
$script:WingetCertCode = (Get-WingetCodes 'cert')[0]
$script:WingetExtraArgs = $null

function Get-WingetCommonArgs {
    if ($null -eq $script:WingetExtraArgs) {
        $help = try { & winget install --help | Out-String } catch { '' }
        $script:WingetExtraArgs = @(@('--disable-interactivity', '--no-progress') | Where-Object -FilterScript { $help -match [regex]::Escape($_) })
    }
    $a = @('--source','winget') + $script:WingetExtraArgs
    return ,$a
}

function Invoke-WingetInstall([string]$Id, [string]$Override = '', [bool]$Agree = $false) {
    $a = @('install','--id',$Id,'--exact','--silent') + (Get-WingetCommonArgs)
    if ($Agree -or ($script:Sec -and $script:Sec.LicOk) -or (Test-License 'winget')) { $a += @('--accept-package-agreements','--accept-source-agreements') }
    if ($Override) { $a += @('--override',$Override) }
    $r = Invoke-Logged 'winget' $a
    $code = $r.Code
    if ($code -eq 0) { Write-CmdResult 'ok' $r; Add-ManifestEntry 'pkg' $Id; return $true }
    if ($script:WingetOkCodes -contains $code) { Write-CmdResult 'present' $r; return $true }
    if ($script:WingetRebootCodes -contains $code) { $script:WingetRebootNeeded = $true; Write-CmdResult 'reboot' $r; return $true }
    Write-CmdResult 'fail' $r
    if ($code -eq $script:WingetCertCode) {
        Write-Warn (T common.winget_cert_failed $Id)
    }
    if (-not $script:WingetFailed.Contains($Id)) { $script:WingetFailed.Add($Id) }
    return $false
}

function Install-DockerDesktop {
    if (-not (Get-Command -Name winget -ErrorAction SilentlyContinue)) { Write-Warn (T common.winget_missing_auto $(T common.docker_install_hint)); return $false }
    if (-not (Test-WslInstalled)) { Write-Warn (T common.wsl_missing_docker_warn); if (Read-Confirm (T common.install_wsl_now)) { [void](Install-Wsl) } }
    if (-not (Test-License 'docker')) { Write-Warn (T common.docker_desktop_not_installed); return $false }
    Write-Step (T common.installing_docker_desktop_winget)
    $id = @(Get-CatalogRows -Name 'methods.tsv' | Where-Object -FilterScript { $_[0] -eq 'windows' -and $_[1] -eq 'Docker' -and $_[2] -eq 'winget' })[0][3]
    if (-not (Invoke-WingetInstall $id '' $true)) { Write-Warn $(T common.docker_install_hint); return $false }
    Write-Warn (T common.docker_desktop_installed)
    return $true
}

function Install-WslDistro([string]$Name = 'Ubuntu') {
    & wsl.exe --install --distribution $Name --web-download --no-launch
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install --distribution $Name --no-launch }
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install --distribution $Name }
    if ($LASTEXITCODE -ne 0) { Write-Warn (T common.wsl_distro_code $Name $LASTEXITCODE); return $false }
    Write-Warn (T common.your_input_needed_start "$Name")
    return $true
}

function Install-Wsl {
    Write-Step (T common.enabling_wsl)
    try {
        if (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) { Invoke-Cmd wsl.exe --install --no-distribution; if ($LASTEXITCODE -ne 0) { throw (T common.wsl_install_code $LASTEXITCODE) } }
        else {
            Invoke-Cmd dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
            Invoke-Cmd dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
        }
    } catch { Write-Warn (T common.wsl_auto_failed $($_.Exception.Message) $(T common.wsl_install_hint)); return $false }
    $script:WslState = $null
    Write-Warn (T common.wsl_enabled_reboot)
    return $true
}

function Start-DockerDesktop {
    $exe = Join-Path -Path $env:ProgramFiles -ChildPath 'Docker\Docker\Docker Desktop.exe'
    if (-not (Test-Path -Path $exe)) { return $false }
    Write-Step (T common.starting_docker_desktop)
    Start-Process -FilePath $exe
    for ($i = 0; $i -lt 36; $i++) { Start-Sleep -Seconds 5; if (Test-DockerReady) { return $true } }
    return $false
}

function Switch-DockerOs([string]$Os) {
    $cli = Join-Path -Path $env:ProgramFiles -ChildPath 'Docker\Docker\DockerCli.exe'
    if (-not (Test-Path -Path $cli)) { return $false }
    Write-Step (T common.switching_docker_os $Os)
    & $cli -SwitchDaemon
    for ($i = 0; $i -lt 24; $i++) { Start-Sleep -Seconds 5; if ((Test-DockerReady) -and (Get-DockerOs) -eq $Os) { return $true } }
    return $false
}

function Assert-WinContainerLicense {
    if (-not (Test-License 'wincontainer')) { throw (T common.windows_container_base_image) }
}
function Assert-Docker([string]$Os = '') {
    if ($Os -eq 'windows') { Assert-WinContainerLicense }
    switch (Get-DockerState) {
        'missing' {
            if (Read-Confirm (T common.install_docker_now)) {
                if (Install-DockerDesktop) { throw (T common.docker_desktop_needs_reboot) }
            }
            throw (T common.docker_not_installed_hint $(T common.docker_install_hint))
        }
        'stopped' {
            if (-not ((Read-Confirm (T common.start_docker_now)) -and (Start-DockerDesktop))) {
                throw (T common.docker_not_running)
            }
        }
    }
    if ($Os) {
        $cur = Get-DockerOs
        if ($cur -and $cur -ne $Os) {
            $sw = if ($Os -eq 'windows') { 'Switch to Windows containers' } else { 'Switch to Linux containers' }
            if ((Read-Confirm (T common.switch_docker_now $cur $Os)) -and (Switch-DockerOs $Os)) { return }
            throw (T common.docker_wrong_os $cur $Os $sw)
        }
    }
}

function Invoke-Docker {
    [string[]]$a = @($args | ForEach-Object -Process { [string]$_ })
    $r = Invoke-Logged 'docker' $a
    Write-CmdResult $(if ($r.Code -eq 0) { 'ok' } else { 'fail' }) $r
    if ($r.Code) { throw (T common.docker_cmd_code $($a[0]) $($r.Code)) }
}

function Write-EnvFile([string]$Path, [string[]]$Lines) {
    [IO.File]::WriteAllText($Path, '')
    $ic = @(Invoke-NativeText { & icacls.exe $Path /inheritance:r /grant:r "$($env:USERNAME):F" "SYSTEM:F" "Administrators:F" })
    if ($LASTEXITCODE) { Remove-Item -Path $Path -Force -ErrorAction SilentlyContinue; throw (T common.icacls_restrict_failed $Path $LASTEXITCODE $($ic -join ' ')) }
    [IO.File]::WriteAllLines($Path, $Lines, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false))
}

function Set-Marker([string]$Dir, [string]$Mode, [string]$Container = '', [string]$Ephemeral = '', [string]$User = '') {
    $plat = [string](Get-Variable -Name RunnerForge -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    if (-not $plat) { $plat = ((Split-Path -Path $MyInvocation.ScriptName -Leaf) -replace '-Runner\.ps1$', '').ToLowerInvariant() }
    if (-not $User) { $User = [string](Get-Variable -Name RunAsAccount -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    if (-not $User) { $User = [string](Get-Variable -Name ServiceUser -Scope Script -ValueOnly -ErrorAction SilentlyContinue) }
    $tag = [string](Get-Variable -Name RunnerTag -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $num = [string](Get-Variable -Name RunnerNum -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    $extra = @('KIND', 'SERVER', 'ARG1', 'ARG2', 'SLOT' | ForEach-Object -Process { "$_=$([string](Get-Variable -Name "Runner$(@{ KIND = 'Kind'; SERVER = 'Server'; ARG1 = 'Arg1'; ARG2 = 'Arg2'; SLOT = 'Slot' }[$_])" -Scope Script -ValueOnly -ErrorAction SilentlyContinue))" })
    Set-Content -Path (Join-Path -Path $Dir -ChildPath '.runner-setup') -Value (@("MODE=$Mode", "CONTAINER=$Container", "EPHEMERAL=$Ephemeral", "PLATFORM=$plat", "USER=$User", "RUNNER=$tag", "NUMBER=$num") + $extra)
    $base = Get-RunnerBase $Dir
    Add-RunnerRegistry $plat $User $base
    $mh = $(if ($base -match '^(.+?)[\\/]git-runner[\\/]') { $Matches[1] } else { '' }); if ($mh) { Update-RunnerMap $mh }
}

. "$PSScriptRoot\Forge.ps1"
. "$PSScriptRoot\Detect.ps1"
function Resolve-RepoParams([string]$Repo, [string]$Plat, [Collections.IDictionary]$Bound, [ref]$Url, [ref]$Name, [ref]$Folder) {
    if (-not $Repo) { return $null }
    $r = ConvertFrom-RepoRef $Repo $Plat
    if (-not $r.Ok) { throw "-Repo: $($r.Err)" }
    if ($r.Plat -ne $Plat) { throw (T common.link_points_but_this "$($r.Plat)" "$Plat") }
    if (-not $Bound.ContainsKey('Url')) { $Url.Value = $(if ($Plat -eq 'github') { $r.Url } else { $r.Server }) }
    if (-not $Bound.ContainsKey('Name')) { $Name.Value = $r.Name }
    return $r
}
function Get-RegTarget([string]$Plat, $RepoInfo, [string]$Url) {
    if ($RepoInfo) { return @{ Server = $RepoInfo.Server; Path = $RepoInfo.Path } }
    if ($Plat -eq 'github') { return (Split-RegUrl $Url) }
    return @{ Server = $Url.TrimEnd('/'); Path = '' }
}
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

function ConvertTo-PsLiteral([string]$s) { "'" + ($s -replace "'", "''") + "'" }
function ConvertTo-PsArray([string[]]$a) { '@(' + ((@($a) | ForEach-Object -Process { ConvertTo-PsLiteral $_ }) -join ', ') + ')' }
function Get-EphemeralDir([string]$Task) { Join-Path -Path $env:ProgramData -ChildPath "runner-setup\$Task" }
function Install-EphemeralTask([string]$Task, [string]$RunAs, [string]$Account, [string]$Password, [string]$WorkDir, [string]$Body, [hashtable]$Secrets) {
    $d = Get-EphemeralDir $Task
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $ic = @(Invoke-NativeText { & icacls.exe $d /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' 'Administrators:(OI)(CI)F' })
    if ($LASTEXITCODE) { throw (T common.icacls_restrict_failed $d $LASTEXITCODE $($ic -join ' ')) }
    Copy-Item -Path "$PSScriptRoot\Forge.ps1", "$PSScriptRoot\Lang.ps1" -Destination $d -Force
    New-Item -ItemType Directory -Force -Path (Join-Path -Path $d -ChildPath 'lang') | Out-Null
    Copy-Item -Path (Join-Path -Path $script:LangDir -ChildPath '*.lang') -Destination (Join-Path -Path $d -ChildPath 'lang') -Force
    [IO.File]::WriteAllText((Join-Path -Path $d -ChildPath 'secrets.json'), ($Secrets | ConvertTo-Json), (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false))
    $loop = @"
`$ErrorActionPreference = 'Stop'
`$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
`$env:MENU_LANG = '$((Get-ContainerLang) -replace "'", "''")'
. '$($d -replace "'", "''")\Forge.ps1'
`$S = Get-Content -Raw -LiteralPath '$($d -replace "'", "''")\secrets.json' | ConvertFrom-Json
function Get-RegTokenNow {
    foreach (`$p in `$S.PSObject.Properties) { if (`$p.Value) { Set-Item -Path "Env:\`$(`$p.Name)" -Value ([string]`$p.Value) } }
    try { return (Get-ForgeRegToken `$S.T_PLAT `$S.T_SERVER `$S.T_PATH `$S.R_NAME) }
    finally { foreach (`$p in @(`$S.PSObject.Properties | ForEach-Object -Process { `$_.Name }) + 'RUNNER_API_TOKEN') { Remove-Item -Path "Env:\`$p" -ErrorAction SilentlyContinue } }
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
        $log = Join-Path -Path $d -ChildPath 'ephemeral.log'; if (-not (Test-Path -LiteralPath $log)) { [IO.File]::WriteAllText($log, '') }
        $ic = @(Invoke-NativeText { & icacls.exe $d /grant "$($id):(OI)(CI)RX" })
        if ($LASTEXITCODE) { throw (T common.icacls_grant_failed $id $d $LASTEXITCODE $($ic -join ' ')) }
        [void](Invoke-NativeText { & icacls.exe $log /grant "$($id):M" })
        Grant-DirAccess $WorkDir $id
    }
    Start-ScheduledTask -TaskName $Task
    Write-Step (T common.task_started_log_ephemeral "$Task" "$d")
}
function Stop-ProcessUnder([string]$Dir) {
    if (-not $Dir) { return }
    Get-CimInstance -ClassName Win32_Process -ErrorAction SilentlyContinue | Where-Object -FilterScript { ($_.ExecutablePath -and $_.ExecutablePath -like "$Dir\*") -or ($_.CommandLine -and $_.CommandLine -like "*$Dir\*") } |
        Where-Object -FilterScript { $_.ProcessId -ne $PID } | ForEach-Object -Process { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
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

function Find-ExistingRunner([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $base = Resolve-RunnerDir $Platform $Dir $Folder $User $false $false
    if (-not $base) { return $null }
    foreach ($d in @($base) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $base -ChildPath $_ })) {
        if (Test-Path -Path (Join-Path -Path $d -ChildPath '.runner-setup')) { return $base }
    }
    return $null
}
function Assert-RunnerNotExists([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $e = Find-ExistingRunner $Platform $Dir $Folder $User
    if ($e) {
        throw (T common.runner_exists_win $e)
    }
}

function Get-ServicePassword([string]$File) {
    if ($File) {
        if (-not (Test-Path -Path $File)) { throw (T common.password_file_missing $File) }
        $allowed = @('NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators', [Security.Principal.WindowsIdentity]::GetCurrent().Name)
        $extra = (Get-Acl -LiteralPath $File).Access | Where-Object -FilterScript { $_.AccessControlType -eq 'Allow' -and $allowed -notcontains $_.IdentityReference.Value }
        if ($extra) { throw (T common.password_file_acl $($extra[0].IdentityReference)) }
        return (Get-Content -Path $File -TotalCount 1)
    }
    return $env:RUNNER_SERVICE_PASSWORD
}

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

function Test-BuiltinAccount([string]$User) { $User -match '^(NT AUTHORITY\\|NT SERVICE\\|NT TASK\\)|^(LocalSystem|SYSTEM|LocalService|NetworkService|NETWORK SERVICE|LOCAL SERVICE)$' }

function Resolve-RunAs([string]$RunAs, [string]$ServiceUser) {
    if ($RunAs) {
        if ($RunAs -eq 'User' -and -not $ServiceUser) { throw (T common.runas_user_needs_serviceuser) }
        return $RunAs
    }
    if (-not $ServiceUser -or $ServiceUser -match '^(NT SERVICE|NT TASK)\\|^(NT AUTHORITY\\)?(NETWORK SERVICE|NetworkService)$') { return 'Virtual' }
    if ($ServiceUser -match '^(NT AUTHORITY\\)?(SYSTEM|LocalSystem)$') { return 'System' }
    return 'User'
}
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
function Register-RunnerTask([string]$Task, $Action, [string]$RunAs, [string]$User, [string]$Password) {
    $trg = New-ScheduledTaskTrigger -AtStartup
    $set = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable
    switch ($RunAs) {
        'User' {
            if (-not $Password) { throw (T common.task_needs_password) }
            Register-ScheduledTask -TaskName $Task -Action $Action -Trigger $trg -Settings $set -User $User -Password $Password -RunLevel Highest -Force | Out-Null
            $script:RunAsAccount = $User
            return $User
        }
        'Virtual' {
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
function Set-ServiceLogon([string]$Service, [string]$User, [string]$Password) {
    $svc = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($Service -replace "'", "''")'"
    if (-not $svc) { throw (T runner.service_logon_failed $Service 'not found') }
    $r = Invoke-CimMethod -InputObject $svc -MethodName Change -Arguments @{ StartName = $User; StartPassword = $Password }
    if ($r.ReturnValue -ne 0) { throw (T runner.service_logon_failed $Service "$($r.ReturnValue)") }
}
function Set-ServiceAccount([string]$Service, [string]$Account, [string[]]$Full = @(), [string[]]$Read = @()) {
    if (-not $Account) { $Account = "NT SERVICE\$Service" }
    Stop-Service -Name $Service -Force -ErrorAction SilentlyContinue
    Invoke-Cmd sc.exe config $Service obj= $Account
    if ($LASTEXITCODE) { throw (T runner.service_logon_failed $Service "$LASTEXITCODE") }
    foreach ($p in $Full) { Grant-DirAccess $p $Account 'F' }
    foreach ($p in $Read) { Grant-DirAccess $p $Account 'RX' }
    Start-Service -Name $Service
    $script:RunAsAccount = $Account
    Write-Step "$(T common.service) ${Service}: $Account"
}

function Copy-ServiceExtras([string]$Name, $Reg) {
    if (-not $Reg) { return }
    if ($Reg.DelayedAutostart -eq 1) { Invoke-Cmd sc.exe config $Name start= delayed-auto }
    $sid = @{ 1 = 'unrestricted'; 3 = 'restricted' }[[int]$Reg.ServiceSidType]
    if ($sid) { Invoke-Cmd sc.exe sidtype $Name $sid }
    if ($Reg.Description) { Invoke-Cmd sc.exe description $Name $Reg.Description }
    $b = [byte[]]$Reg.FailureActions
    if ($b -and $b.Length -ge 20) {
        $n = [BitConverter]::ToUInt32($b, 12); $acts = @()
        for ($i = 0; $i -lt $n -and (20 + 8 * $i + 8) -le $b.Length; $i++) {
            $t = @{ 0 = 'none'; 1 = 'restart'; 2 = 'reboot'; 3 = 'run' }[[int][BitConverter]::ToUInt32($b, 20 + 8 * $i)]
            $acts += "$t/$([BitConverter]::ToUInt32($b, 24 + 8 * $i))"
        }
        if ($acts) { Invoke-Cmd sc.exe failure $Name reset= ([BitConverter]::ToUInt32($b, 0)) actions= ($acts -join '/') }
    }
}
function Rename-RunnerService([string]$Old, [string]$New, [string]$Dir, [string]$Password) {
    if (-not $New -or $Old -eq $New) { return $Old }
    $s = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($Old -replace "'", "''")'"
    if (-not $s) { throw (T runner.runner_service_not_found) }
    $reg = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$Old" -ErrorAction SilentlyContinue
    Stop-Service -Name $Old -Force -ErrorAction SilentlyContinue
    Invoke-Cmd sc.exe delete $Old
    if ($LASTEXITCODE) { throw (T runner.service_rename_failed $Old $New "sc.exe delete $LASTEXITCODE") }
    $p = @{ Name = $New; BinaryPathName = $s.PathName; DisplayName = "$($s.DisplayName) ($New)"; StartupType = 'Automatic' }
    if ($s.StartName -and -not (Test-BuiltinAccount $s.StartName)) {
        if (-not $Password) { throw (T common.account_needs_password $s.StartName) }
        $p.Credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList $s.StartName, (ConvertTo-SecureString -String $Password -AsPlainText -Force)
    }
    try { New-Service @p -ErrorAction Stop | Out-Null }
    catch {
        $err = $_.Exception.Message
        $p.Name = $Old; $p.DisplayName = $s.DisplayName
        New-Service @p -ErrorAction SilentlyContinue | Out-Null
        if ($s.StartName -and (Test-BuiltinAccount $s.StartName)) { Invoke-Cmd sc.exe config $Old obj= $s.StartName }
        Copy-ServiceExtras $Old $reg
        throw (T runner.service_rename_failed $Old $New $err)
    }
    if ($s.StartName -and (Test-BuiltinAccount $s.StartName)) { Invoke-Cmd sc.exe config $New obj= $s.StartName }
    Copy-ServiceExtras $New $reg
    [IO.File]::WriteAllText((Join-Path -Path $Dir -ChildPath '.service'), $New)
    Write-Step (T runner.service_renamed $Old $New)
    return $New
}
function Assert-ServiceAccount([string]$User, [string]$Password) {
    if (-not $User) { return }
    if (Test-BuiltinAccount $User) { Write-Step (T common.builtin_account $User); return }
    if (-not $Password) { throw (T common.account_needs_password $User) }
    if (-not (Test-WindowsLogon $User $Password)) { throw (T common.logon_failed $User) }
    Write-Step (T common.logon_ok $User)
}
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
    Write-Step (T common.service_logon_granted $Account)
}
function New-RunnerUser([string]$Name, [Security.SecureString]$Password, [bool]$Admin, [bool]$DockerUsers) {
    if (Get-LocalUser -Name $Name -ErrorAction SilentlyContinue) { throw (T user.exists $Name) }
    Write-Step (T common.creating_local_user $Name)
    New-LocalUser -Name $Name -Password $Password -PasswordNeverExpires -UserMayNotChangePassword -Description 'CI runner' | Out-Null
    if ($Admin) {
        $adm = ([Security.Principal.SecurityIdentifier]'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        Add-LocalGroupMember -Group $adm -Member $Name; Write-Step (T common.added_to $adm)
    }
    if ($DockerUsers) {
        if (Get-LocalGroup -Name 'docker-users' -ErrorAction SilentlyContinue) { Add-LocalGroupMember -Group 'docker-users' -Member $Name; Write-Step (T common.added_to_docker_users) }
        else { Write-Warn (T common.no_docker_users_group) }
    }
    try { Grant-LogonAsService "$env:COMPUTERNAME\$Name" }
    catch { Write-Warn (T common.service_logon_failed $($_.Exception.Message)) }
}

$script:RsState = Join-Path -Path $env:ProgramData -ChildPath 'runner-setup\state'
$script:SizesFile = Join-Path -Path $script:CatalogDir -ChildPath 'packages.tsv'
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
function Get-RunnerRegistryRoot([string]$Dir) {
    if ($Dir -match '^(.+?[\\/]git-runner)[\\/]') { return $Matches[1] }
    return $Dir
}
function Add-RunnerRegistry([string]$Plat, [string]$User, [string]$Dir) {
    New-Item -ItemType Directory -Force -Path $script:RsState | Out-Null
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'; $l = "root`t$User`t$(Get-RunnerRegistryRoot $Dir)"
    if (-not ((Test-Path -LiteralPath $f) -and (@(Get-Content -LiteralPath $f) -contains $l))) { Add-Content -LiteralPath $f -Value $l -Encoding UTF8 }
}
function Remove-RunnerRegistry([string]$Dir) {
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'
    if (Test-Path -LiteralPath $f) {
        Set-Content -LiteralPath $f -Encoding UTF8 -Value @(Get-Content -LiteralPath $f | Where-Object -FilterScript { $d = ($_ -split "`t")[2]; $d -and $d -ne $Dir -and (Test-Path -LiteralPath $d -PathType Container) })
    }
}
function Add-RunnerRegistryDirs([System.Collections.Generic.List[object]]$List) {
    $f = Join-Path -Path $script:RsState -ChildPath 'runners.tsv'
    if (-not (Test-Path -LiteralPath $f)) { return }
    foreach ($l in Get-Content -LiteralPath $f) {
        $p = $l -split "`t"
        if ($p.Count -lt 3 -or -not (Test-Path -LiteralPath $p[2] -PathType Container)) { continue }
        $List.Add(@($p[1], $p[2]))
        foreach ($d in @(Get-ChildItem -Path (Join-Path -Path $p[2] -ChildPath '*\*') -Directory -ErrorAction SilentlyContinue)) { $List.Add(@($p[1], $d.FullName)) }
    }
}
function Get-RunnerPlatform([string]$Base) {
    foreach ($d in @($Base) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $Base -ChildPath $_ })) {
        $p = Get-Marker $d 'PLATFORM'; if ($p) { return $p }
        $c = Get-Marker $d 'CONTAINER'; if ($c -match '^(github|gitlab|gitea)(-runner-|\.)') { return $Matches[1] }
    }
    if ($Base -match '\\git-runner\\[^\\]+\\(github|gitlab|gitea)$') { return $Matches[1] }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config.cmd')) { return 'github' }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config\config.toml')) { return 'gitlab' }
    if (Test-Path -LiteralPath (Join-Path -Path $Base -ChildPath 'config.yaml')) { return 'gitea' }
    return 'unknown'
}
function Get-InstalledRunners {
    $cand = New-Object -TypeName System.Collections.Generic.List[object]
    Add-RunnerRegistryDirs $cand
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
    if ($base -match '^(.+?)[\\/]git-runner[\\/]') { Update-RunnerMap $Matches[1] }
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
$script:MfGroup = ''
function Add-ManifestEntry {
    if (-not $script:Manifest) { return }
    $g = $(if ($script:MfGroup) { $script:MfGroup } elseif ($script:Sec) { [string]$script:Sec.Flag } else { '' })
    $f = @($args | ForEach-Object -Process { [string]$_ })
    if ($f.Count -lt 3) { $f += @('') * (3 - $f.Count) }
    $l = (@($f[0], $f[1], $f[2], $g)) -join "`t"
    if (@(Get-Content -LiteralPath $script:Manifest) -notcontains $l) { Add-Content -LiteralPath $script:Manifest -Value $l -Encoding UTF8 }
}
$script:SnapDirs = @(); $script:Snap = @{}
function Get-SnapList([string[]]$Dirs) {
    foreach ($d in $Dirs) { if ($d -and (Test-Path -LiteralPath $d)) { Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName } } }
}
function Start-Snapshot([string[]]$Dirs) {
    $script:SnapDirs = $Dirs; $script:Snap = @{}
    foreach ($p in @(Get-SnapList $Dirs)) { $script:Snap[$p] = $true }
}
function Save-Snapshot {
    if (-not $script:SnapDirs.Count) { return }
    foreach ($p in @(Get-SnapList $script:SnapDirs)) { if (-not $script:Snap.ContainsKey($p)) { Add-ManifestEntry 'path' $p; $script:Snap[$p] = $true } }
}

$script:ScopeTarget = 'Machine'
$script:LoadedHive = $null
function Get-UserSid([string]$User) {
    $n = if ($User.Contains('\')) { $User } else { "$env:COMPUTERNAME\$User" }
    try { (New-Object -TypeName Security.Principal.NTAccount -ArgumentList $n).Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { (New-Object -TypeName Security.Principal.NTAccount -ArgumentList $User).Translate([Security.Principal.SecurityIdentifier]).Value }
}
function New-UserProfile([string]$Sid, [string]$User) {
    if (-not ('RunnerSetup.NativeProfile' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeProfile -MemberDefinition @'
[DllImport("userenv.dll", CharSet = CharSet.Unicode)]
public static extern int CreateProfile(string pszUserSid, string pszUserName, System.Text.StringBuilder pszProfilePath, uint cchProfilePath);
'@
    }
    $buf = New-Object -TypeName System.Text.StringBuilder -ArgumentList 260
    $hr = [RunnerSetup.NativeProfile]::CreateProfile($Sid, $User.Split('\')[-1], $buf, [uint32]$buf.Capacity)
    if ($hr -ne 0 -and $hr -ne -2147024713) { throw "$(T env.user_profile_failed) ${User}: 0x$('{0:X8}' -f $hr)" }
    $p = Get-UserProfileDir $Sid
    if (-not $p) { $p = $buf.ToString() }
    return $p
}
function Get-UserProfileDir([string]$Sid) {
    (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Sid" -ErrorAction SilentlyContinue).ProfileImagePath
}
function Get-AccountHome([string]$User) {
    if (-not $User -or (Test-BuiltinAccount $User)) { return $env:USERPROFILE }
    $p = ''
    try { $p = Get-UserProfileDir (Get-UserSid $User) } catch { $p = '' }
    if ($p) { return [Environment]::ExpandEnvironmentVariables($p) }
    return (Join-Path -Path "$env:SystemDrive\Users" -ChildPath ($User.Split('\')[-1]))
}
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
function Update-SessionPath { $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User') }
function Add-ScopedPath([string[]]$Dirs, [switch]$First, [string]$DropPattern = '') {
    $cur = @((Get-ScopedEnv 'Path') -split ';' | Where-Object -FilterScript { $_ -and $Dirs -notcontains $_ -and (-not $DropPattern -or $_ -notmatch $DropPattern) })
    $new = if ($First) { @($Dirs) + $cur } else { $cur + @($Dirs) }
    Set-ScopedEnv 'Path' ($new -join ';') -NoRecord
    foreach ($d in $Dirs) { Add-ManifestEntry 'pathentry' $d $script:ScopeTarget }
    Update-SessionPath
    if ($script:ScopeTarget -notin 'Machine', 'User') { $env:Path = (@($Dirs) -join ';') + ';' + $env:Path }
}

$script:SpaceNeed = [ordered]@{}
$script:ReservePct = if ($env:RS_RESERVE_PCT) { [int]$env:RS_RESERVE_PCT } else { 5 }
$script:SizeTab = $null; $script:SizeMeas = @{}; $script:SizeDl = @{}; $script:SizeInstV = @{}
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
        if ($p[3] -eq '-') {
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
function Show-SpaceReport {
    $ok = $true
    Write-Host -Object (T common.disk_space_estimate) -ForegroundColor White
    foreach ($root in $script:SpaceNeed.Keys) {
        $di = try { New-Object -TypeName IO.DriveInfo -ArgumentList $root } catch { $null }
        $free = if ($di) { [int]($di.AvailableFreeSpace / 1MB) } else { 0 }
        $res = if ($di) { [int]($di.TotalSize / 1MB * $script:ReservePct / 100) } else { 0 }
        $need = $script:SpaceNeed[$root] + $res
        Write-Host -Object ('  {0,-6} {1} {2} (+{3}% {4} {5}) / {6} {7} / ' -f $root, (T common.need), (Format-MB $script:SpaceNeed[$root]), $script:ReservePct, (T common.reserve), (Format-MB $res), (T common.free), (Format-MB $free)) -NoNewline
        if ($need -gt $free) { $ok = $false; Write-Host -Object "$(T common.not_enough) $(Format-MB ($need - $free))" -ForegroundColor Red }
        else { Write-Host -Object 'OK' -ForegroundColor Green }
        Send-Event msg "$(T common.space) $root`: $(T common.need) $(Format-MB $need), $(T common.free) $(Format-MB $free)"
    }
    return $ok
}
function Assert-RunnerSpace([string]$Plat, [string]$Dir, [bool]$Docker, [bool]$NoCheck) {
    Add-SpaceNeed $Dir ((Get-SizeOf "runner-$Plat") + (Get-SizeOf 'runner-work'))
    if ($Docker) { Add-SpaceNeed $env:ProgramData (Get-SizeOf 'runner-docker') }
    if (Show-SpaceReport) { return }
    if ($NoCheck) { Write-Warn (T common.there_may_not_enough_2); return }
    Write-Host -Object "[x] $(T common.not_enough_disk_space_3)" -ForegroundColor Red
    Send-Event err (T common.not_enough_disk_space_2)
    exit 5
}

function Initialize-RunnerScript([string]$InitForge, [Collections.IDictionary]$InitBound) {
    $script:RunnerForge = $InitForge
    $script:LicAuto = [bool]$AcceptLicenses
    Assert-Admin
    $ServicePassword = Get-ServicePassword $ServicePasswordFile
    $RunAs = Resolve-RunAs $RunAs $ServiceUser
    if ($RunAs -ne 'User') { $ServiceUser = '' }
    $ri = Resolve-RepoParams $Repo $InitForge $InitBound ([ref]$Url) ([ref]$Name) ([ref]$Folder)
    $script:RepoInfo = $ri
    if ($InitBound.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }
    if ($Action -eq 'Install') { Assert-RunnerNotExists $InitForge $Dir $Folder $ServiceUser }
    $initGroup = [string](Get-Variable -Name Group -ValueOnly -ErrorAction SilentlyContinue)
    $script:RunnerBase = Get-RunnerBaseName $InitForge $ri $Url $Name $initGroup
    Set-RunnerTarget $InitForge $ri $Url $Name $initGroup
    $initNum = [int]$Number
    if ($initNum -lt 0 -or $initNum -gt 999) { throw (T common.bad_number_win) }
    if ($Action -eq 'Install') {
        $initNum = Select-RunnerNumber (Get-AccountHome $ServiceUser) $initNum (-not $Dir -and -not $Folder)
        if (-not $initNum) { throw (T common.runner_numbers_exhausted $script:RunnerBase) }
    }
    $Dir = Resolve-RunnerDir $InitForge $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove') $ContainerOs $initNum ([string]$script:SlotPath)
    $id = $(if ($script:RunnerSlot) { $script:RunnerSlot -replace '[./\\]', '-' } else { Get-RunnerId $Dir $Folder })
    if ($Action -eq 'Install') {
        $script:RunnerNum = $initNum; $script:RunnerTag = "$($script:RunnerBase)-$initNum"
        if ($ri -and -not $InitBound.ContainsKey('Name')) { $Name = "$(Get-HostRunnerName)-$initNum" }
    } else { $script:RunnerTag = Get-Marker $Dir 'RUNNER'; $script:RunnerNum = Get-Marker $Dir 'NUMBER' }
    $container = $(if ($script:RunnerTag) { $script:RunnerTag } else { "$InitForge-runner-$(Get-SafeName $Name)" })
}

function ConvertTo-RunnerPart([string]$s) { return (($s.ToLowerInvariant().Replace('/', '.') -replace '[^a-z0-9_.-]', '-').Trim('.', '-')) }
function Get-MachineIdShort {
    $v = ''
    try { $v = [string](Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name 'MachineGuid' -ErrorAction Stop) } catch { $v = '' }
    $v = ($v.ToLowerInvariant() -replace '[^0-9a-f]', '')
    if ($v.Length -ge 8 -and -not $v.StartsWith('00000000')) { return $v.Substring(0, 8) }
    return ''
}
function Get-HostRunnerName {
    $h = (([string]$env:COMPUTERNAME).ToLowerInvariant() -replace '[^a-z0-9-]', '')
    $id = Get-MachineIdShort
    return $(if ($id) { "$h-$id" } else { $h })
}
function Get-RunnerBaseName([string]$Plat, $RepoInfo, [string]$Url, [string]$Name, [string]$Group) {
    $kind = 'repo'; $path = ''
    if ($RepoInfo) { $kind = $RepoInfo.Kind; $path = $RepoInfo.Path }
    elseif ($Plat -eq 'github' -and $Url) { $r = ConvertFrom-RepoRef $Url 'github'; if ($r.Ok) { $kind = $r.Kind; $path = $r.Path } }
    if (-not $path) { $b = "$Plat.runner.$(ConvertTo-RunnerPart $(if ($Name) { $Name } else { $env:COMPUTERNAME }))" }
    elseif ($kind -eq 'org') { $b = "$Plat.org.$(ConvertTo-RunnerPart $path).$(ConvertTo-RunnerPart $(if ($Group) { $Group } else { 'default' }))" }
    else { $i = $path.LastIndexOf('/'); $b = "$Plat.repo.$(ConvertTo-RunnerPart $path.Substring(0, [Math]::Max($i, 0))).$(ConvertTo-RunnerPart $path.Substring($i + 1))" }
    if ($b.Length -gt 60) { $b = $b.Substring(0, 60) }
    return $b.TrimEnd('.', '-')
}
function Set-RunnerTarget([string]$Plat, $RepoInfo, [string]$Url, [string]$Name, [string]$Group) {
    $kind = 'repo'; $path = ''; $server = ''
    if ($RepoInfo) { $kind = $RepoInfo.Kind; $path = $RepoInfo.Path; $server = $RepoInfo.Server }
    elseif ($Plat -eq 'github' -and $Url) { $r = ConvertFrom-RepoRef $Url 'github'; if ($r.Ok) { $kind = $r.Kind; $path = $r.Path } }
    if (-not $server -and $Url -match '^([A-Za-z]+://[^/]+)') { $server = $Matches[1] }
    $script:RunnerServer = $server
    if (-not $path) { $script:RunnerKind = 'runner'; $script:RunnerArg1 = $Name; $script:RunnerArg2 = '' }
    elseif ($kind -eq 'org') { $script:RunnerKind = 'org'; $script:RunnerArg1 = $path; $script:RunnerArg2 = $(if ($Group) { $Group } else { 'default' }) }
    else { $i = $path.LastIndexOf('/'); $script:RunnerKind = 'repo'; $script:RunnerArg1 = $path.Substring(0, [Math]::Max($i, 0)); $script:RunnerArg2 = $path.Substring($i + 1) }
}
function Get-RunnerUsedNames {
    if ($null -ne $script:RunnerUsed) { return ,$script:RunnerUsed }
    $script:RunnerNums = New-Object -TypeName 'System.Collections.Generic.HashSet[int]'
    $u = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in @(Get-InstalledRunners)) {
        foreach ($d in @($r.Dir) + @($script:DockerSubdirs | ForEach-Object -Process { Join-Path -Path $r.Dir -ChildPath $_ })) {
            $t = Get-Marker $d 'RUNNER'; if ($t) { [void]$u.Add($t) }
            $k = Get-Marker $d 'NUMBER'; if ($k -match '^[0-9]+$') { [void]$script:RunnerNums.Add([int]$k) }
        }
    }
    if (Get-Command -Name docker -ErrorAction SilentlyContinue) { foreach ($n in @(Invoke-NativeText { & docker ps -a --format '{{.Names}}' })) { if ("$n".Trim()) { [void]$u.Add("$n".Trim()) } } }
    if (Get-Command -Name Get-Service -ErrorAction SilentlyContinue) { foreach ($sv in @(Get-Service -ErrorAction SilentlyContinue)) { [void]$u.Add($sv.Name) } }
    if (Get-Command -Name Get-ScheduledTask -ErrorAction SilentlyContinue) { foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) { [void]$u.Add($t.TaskName) } }
    $script:RunnerUsed = $u
    return ,$u
}
function Test-RunnerNameTaken([string]$Tag) { return (Get-RunnerUsedNames).Contains($Tag) }
function Get-RunnerUsedNumbers([string]$Base) { return (@(1..999 | Where-Object -FilterScript { Test-RunnerNameTaken "$Base-$_" }) -join ', ') }

function Get-DockerSockArgs([bool]$Enabled, [bool]$Win, [switch]$GroupAdd, [string]$Missing = '') {
    if ($Win) { if ($Enabled) { Write-Warn (T common.sock_not_for_windows) }; return @() }
    if ($Enabled) {
        if ($GroupAdd) { Write-Warn (T common.sock_group_root) }
        return @('-v', '/var/run/docker.sock:/var/run/docker.sock') + $(if ($GroupAdd) { @('--group-add', '0') } else { @() })
    }
    if ($Missing) { Write-Warn $Missing }
    return @()
}

function Install-EphemeralContainer([string]$Task, [string]$Dir, [string]$Container, [string]$Image, [string[]]$Static, [string]$TokenKey, [string[]]$Sock, [hashtable]$Secrets) {
    Write-Step (T common.ephemeral_runner_task_starts "$Task")
    $Static = @($Static) + "MENU_LANG=$(Get-ContainerLang)"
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

function Get-ContainerLang { if ($env:MENU_LANG) { return $env:MENU_LANG }; return 'ru' }
function Build-RunnerImage([string]$Dir, [string]$Source, [string]$Tag, [string[]]$BuildArgs = @()) {
    $src = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath "docker\$Source"
    if (-not (Test-Path -LiteralPath (Join-Path -Path $src -ChildPath 'Dockerfile') -PathType Leaf)) { throw (T common.image_dir_missing "docker\$Source") }
    $b = Join-Path -Path $Dir -ChildPath 'build'
    if (Test-Path -LiteralPath $b) { Remove-Item -LiteralPath $b -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path -Path $b -ChildPath 'lang') | Out-Null
    Copy-Item -Path (Join-Path -Path $src -ChildPath '*') -Destination $b -Recurse -Force
    Copy-Item -Path (Join-Path -Path $script:LangDir -ChildPath '*.lang') -Destination (Join-Path -Path $b -ChildPath 'lang') -Force
    Invoke-Docker build -t $Tag @BuildArgs $b
}

$script:LinuxImageTags = @{ github = 'gh-runner:latest'; gitlab = 'gl-runner:latest'; gitea = 'gitea-runner:latest' }
function Get-ActRunnerVersion { (Invoke-RestMethod -Uri 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v') }
function Get-WinImageSpec([string]$Platform, [string]$Version = '') {
    $arch = Get-RunnerArch
    $garch = $(if ($arch -eq 'arm64') { 'arm64' } else { 'amd64' })
    switch ($Platform) {
        'github' {
            $v = $(if ($Version) { $Version } else { Get-LatestGitHubTag 'actions/runner' })
            return [pscustomobject]@{ Tag = "gh-runner-win:$v"; Source = 'windows\github'; BuildArgs = @('--build-arg', "RUNNER_VERSION=$v", '--build-arg', "ARCH=$arch") }
        }
        'gitlab' { return [pscustomobject]@{ Tag = 'gl-runner-win'; Source = 'windows\gitlab'; BuildArgs = @('--build-arg', "ARCH=$garch") } }
        'gitea' {
            $v = $(if ($Version) { $Version } else { Get-ActRunnerVersion })
            return [pscustomobject]@{ Tag = 'gitea-runner-win'; Source = 'windows\gitea'; BuildArgs = @('--build-arg', "ACT_VERSION=$v", '--build-arg', "ARCH=$garch") }
        }
        default { throw (T images.unknown_forge $Platform) }
    }
}

function Start-RunnerContainer([string]$Dir, [string]$Container, [string]$Image, [string[]]$EnvLines, [string[]]$Sock = @(), [bool]$Win = $false, [string]$Restart = 'unless-stopped') {
    New-Item -ItemType Directory -Force -Path "$Dir\data" | Out-Null
    Write-EnvFile "$Dir\.env" ($EnvLines + "MENU_LANG=$(Get-ContainerLang)")
    [void](Invoke-NativeText { & docker rm -f $Container })
    $run = @('run', '-d', '--name', $Container, '--restart', $Restart, '--env-file', "$Dir\.env", '-v', "$Dir\data:$(if ($Win) { 'C:\data' } else { '/data' })") + @($Sock)
    Invoke-Docker @run $Image
    Set-Marker $Dir 'docker' $Container
    Write-Step (T common.done_docker_logs $Container)
}

function Remove-RunnerContainer([string]$Dir, [string[]]$ExecArgs = @(), [string[]]$Command = @()) {
    $c = Get-Marker $Dir 'CONTAINER'
    if (-not (Test-DockerReady)) { Write-Warn (T common.docker_down_container_left $c); return }
    if ($Command) { & docker exec @ExecArgs $c @Command; if ($LASTEXITCODE) { Write-Warn (T common.unregister_failed) } }
    [void](Invoke-NativeText { & docker rm -f $c })
}

function Remove-EphemeralRunner([string]$Dir) {
    $eu = Get-Marker $Dir 'EPHEMERAL'
    if (-not $eu) { return $null }
    $s = Remove-EphemeralTask $eu
    $c = Get-Marker $Dir 'CONTAINER'; if ($c -and (Test-DockerReady)) { [void](Invoke-NativeText { & docker rm -f $c }) }
    Stop-ProcessUnder $Dir
    return [pscustomobject]@{ Secrets = $s }
}
