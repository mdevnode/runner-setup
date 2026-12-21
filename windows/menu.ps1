$WinDir = $PSScriptRoot
. "$WinDir\Common.ps1"
. "$WinDir\Tui.ps1"
Assert-Admin
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$script:Tui = Test-TuiAvailable
$script:TuiApp = 'RUNNER SETUP / Windows'
$script:WinDirQ = $WinDir -replace "'", "''"

$script:Lang = $env:MENU_LANG
function Select-Language {
    $langs = @(Get-LangList)
    $codes = @($langs | ForEach-Object -Process { $_.Code })
    if (-not $script:Lang -or $codes -notcontains $script:Lang) {
        $script:Lang = 'ru'
        if ($langs.Count -gt 1) {
            if ($script:Tui) {
                Start-Tui
                $script:TuiStep = 0; $script:TuiSub = 'Windows'; $script:TuiTitle = T lang.pick_title; $script:TuiFoot = T lang.pick_foot
                $items = @(for ($i = 0; $i -lt $langs.Count; $i++) { "$($i + 1)|$($langs[$i].Name)||" })
                if (-not (Show-TuiMenu '1' $items)) { Stop-Tui; exit 0 }
                $script:Lang = $codes[[int]$script:MenuKey - 1]
            } else {
                Write-Host -Object ''
                for ($i = 0; $i -lt $langs.Count; $i++) { Write-Host -Object "  $($i + 1)) $($langs[$i].Name)" }
                while ($true) {
                    $r = Read-Host -Prompt (T lang.pick_prompt)
                    if (-not $r) { $r = '1' }
                    $n = 0
                    if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $codes.Count) { $script:Lang = $codes[$n - 1]; break }
                    if ($codes -contains $r.ToLowerInvariant()) { $script:Lang = $r.ToLowerInvariant(); break }
                }
            }
        }
    }
    $env:MENU_LANG = $script:Lang
}
Select-Language
if ($script:Tui) { Start-Tui }

function Get-Width { try { $w = $Host.UI.RawUI.WindowSize.Width } catch { $w = 80 }; if ($w -gt 100) { $w = 100 }; if ($w -lt 60) { $w = 60 }; return $w }
$script:StepNames = @((T menu.step_platform), (T menu.step_user), (T menu.step_tools), (T menu.step_token), (T menu.step_run))
function Show-Header([int]$N, [string]$Title) {
    try { Clear-Host } catch { }
    $inner = (Get-Width) - 2
    Write-Host -Object ('+' + ('-' * $inner) + '+') -ForegroundColor Cyan
    Write-Host -Object '| ' -NoNewline -ForegroundColor Cyan; Write-Host -Object (Get-Fit "RUNNER SETUP / Windows / $Title" ($inner - 1)) -NoNewline; Write-Host -Object '|' -ForegroundColor Cyan
    Write-Host -Object ('+' + ('-' * $inner) + '+') -ForegroundColor Cyan
    if ($N -gt 0) {
        Write-Host -Object ' ' -NoNewline
        for ($i = 0; $i -lt $script:StepNames.Count; $i++) {
            $t = "{0} {1}" -f ($i + 1), $script:StepNames[$i]
            if ($i + 1 -eq $N) { Write-Host -Object "* $t" -NoNewline -ForegroundColor Green }
            elseif ($i + 1 -lt $N) { Write-Host -Object "+ $t" -NoNewline -ForegroundColor DarkGray }
            else { Write-Host -Object "o $t" -NoNewline -ForegroundColor DarkGray }
            if ($i -lt $script:StepNames.Count - 1) { Write-Host -Object ' > ' -NoNewline -ForegroundColor DarkGray }
        }
        Write-Host -Object ''
    }
    Write-Host -Object ''
}
function Write-Hint([string]$t) { Write-Host -Object $t -ForegroundColor DarkGray }
function Write-Rule { Write-Host -Object ('-' * (Get-Width)) -ForegroundColor DarkGray }
function Write-Row([string]$k, [string]$v) { Write-Host -Object (Get-Fit $k 14) -NoNewline -ForegroundColor DarkGray; Write-Host -Object " $v" }

function Read-Value([string]$Prompt, [string]$Default = '', [switch]$Required) {
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $v = Read-Host -Prompt "> $Prompt$suffix"
        if (-not $v) { $v = $Default }
        if ($v -or -not $Required) { return $v }
        Write-Warn (T menu.required_field)
    }
}
function Read-RunnerName([string]$Prompt) {
    while ($true) {
        $buf = ''
        try {
            Write-Host -Object "${Prompt}: " -NoNewline
            while ($true) {
                $k = [Console]::ReadKey($true)
                if ($k.Key -eq 'Enter') { break }
                if ($k.Key -eq 'Backspace') {
                    if ($buf.Length) { $buf = $buf.Substring(0, $buf.Length - 1); Write-Host -Object "`b `b" -NoNewline }
                    continue
                }
                $c = ([string]$k.KeyChar).ToLowerInvariant()
                if ($c.Length -eq 1 -and (Test-RunnerName $c)) { $buf += $c; Write-Host -Object $c -NoNewline }
            }
            Write-Host -Object ''
        } catch [InvalidOperationException] {
            $buf = (-join ((Read-Host -Prompt $Prompt).ToLowerInvariant().ToCharArray() | Where-Object -FilterScript { Test-RunnerName ([string]$_) }))
        }
        if ($buf) { return $buf }
        Write-Warn (T menu.name_cannot_empty_lowercase_2)
    }
}
function Assert-Placement([hashtable]$H) { if ($H.ContainsKey('Folder')) { Assert-RunnerName ([string]$H.Folder) } }
function ConvertTo-Plain([Security.SecureString]$s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
function Read-Secret([string]$Prompt) {
    while ($true) {
        $s = Read-Host -Prompt "> $Prompt $(T menu.input_hidden)" -AsSecureString
        $v = ConvertTo-Plain $s
        if ($v) { return $v }
        Write-Warn (T menu.required_field)
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host -Prompt "> $Prompt ($d)"
    if (-not $v) { return $Default }
    return $v -match '^[yYдД]'
}

$script:Stacks = [ordered]@{}; $script:Groups = [ordered]@{}
foreach ($g in 'languages', 'build', 'containers', 'databases', 'android', 'browsers', 'installers', 'security', 'tools') { $script:Groups[$g] = '' }
foreach ($r in (Get-CatalogRows -Name 'stacks.tsv')) {
    if ($r[0] -ne 'windows') { continue }
    $script:Stacks[$r[1]] = $r[3]; $script:Groups[$r[2]] = ("$($script:Groups[$r[2]]) $($r[1])").Trim()
}
foreach ($k in @($script:Stacks.Keys)) { if ($script:Stacks[$k].StartsWith('@')) { $script:Stacks[$k] = T $script:Stacks[$k].Substring(1) } }
$script:VerOpts = [ordered]@{}; $script:VerSel = @{}; $script:VerDef = @{}; $script:VerName = @{}; $script:VerParam = @{}
foreach ($s in Get-VersionStacks) {
    $script:VerOpts[$s.Key] = $s.Opts; $script:VerSel[$s.Key] = @($s.Sel -split ' '); $script:VerDef[$s.Key] = $s.MenuDefault
    $script:VerName[$s.Key] = $s.Name; $script:VerParam[$s.Key] = $s.Param
}
function Test-HasVers([string]$k) { $script:VerOpts.Contains($k) }
function Test-VerPartial([string]$k) {
    if (-not $script:VerOpts.Contains($k)) { return $false }
    @($script:VerSel[$k]).Count -lt @($script:VerOpts[$k] -split ' ').Count
}
function Test-VerOn([string]$k, [string]$v) { @($script:VerSel[$k]) -contains $v }
function Switch-Version([string]$k, [string]$v) {
    $on = -not (Test-VerOn $k $v)
    $script:VerSel[$k] = @(($script:VerOpts[$k] -split ' ') | Where-Object -FilterScript { if ($_ -eq $v) { $on } else { Test-VerOn $k $_ } })
    if ($k -ne 'Dotnetall' -and -not (Test-VerOn $k $script:VerDef[$k])) {
        $script:VerDef[$k] = $(if (@($script:VerSel[$k]).Count) { @($script:VerSel[$k])[-1] } else { '' })
    }
    if (@($script:VerSel[$k]).Count) { $script:Sel[$k] = $true }
}
function Set-DefaultVersion([string]$k, [string]$v) { if ($k -eq 'Dotnetall') { return }; if (-not (Test-VerOn $k $v)) { Switch-Version $k $v }; $script:VerDef[$k] = $v }
function Get-VerSummary([string]$k) {
    $s = @($script:VerSel[$k]); if (-not $s.Count) { return (T menu.default_set) }
    $t = $s -join ' '; if ($k -ne 'Dotnetall' -and $script:VerDef[$k]) { $t += " *$($script:VerDef[$k])" }; return $t
}
function Get-StackLabel([string]$k) { if (Test-HasVers $k) { "$($script:Stacks[$k]) / $(Get-VerSummary $k)" } else { $script:Stacks[$k] } }
function Get-EnvArgs {
    $e = @{}
    if (Test-AllSelected) { $e.Full = $true } else { foreach ($k in $script:Stacks.Keys) { if ($script:Sel[$k]) { $e[$k] = $true } } }
    foreach ($k in $script:VerOpts.Keys) {
        if (-not $script:Sel[$k] -or -not @($script:VerSel[$k]).Count) { continue }
        $p = $script:VerParam[$k]; $e["$($p)Version"] = (@($script:VerSel[$k]) -join ',')
        if ($k -ne 'Dotnetall' -and $script:VerDef[$k]) { $e["$($p)Default"] = $script:VerDef[$k] }
    }
    if ($script:CacheOn) { $e.SavePackages = $true }
    foreach ($k in $script:ScopeArgs.Keys) { $e[$k] = $script:ScopeArgs[$k] }
    return $e
}
function Show-VersionScreen([string]$k) {
    $opts = @($script:VerOpts[$k] -split ' ')
    while ($true) {
        Show-Header 3 "$(T menu.tools) / $($script:VerName[$k]) / $(T menu.versions)"
        for ($i = 0; $i -lt $opts.Count; $i++) {
            $m = if (Test-VerOn $k $opts[$i]) { 'x' } else { ' ' }
            Write-Host -Object ('  {0,2}) [{1}] {2} {3}' -f ($i + 1), $m, $script:VerName[$k], $opts[$i]) -NoNewline
            if ($k -ne 'Dotnetall' -and $opts[$i] -eq $script:VerDef[$k]) { Write-Host -Object "  * $(T menu.default)" -ForegroundColor White } else { Write-Host -Object '' }
        }
        Write-Host -Object ''; Write-Rule
        if ($k -eq 'Dotnetall') { Write-Hint (T menu.number_toggle_several_separated) }
        else { Write-Hint (T menu.number_toggle_several_separated_2) }
        $line = (Read-Host -Prompt ("> " + (T menu.choice))) -replace ',', ' '
        if (-not $line.Trim()) { return }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -match '^[dDвВ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $opts.Count) { Set-DefaultVersion $k $opts[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $opts.Count) { Switch-Version $k $opts[[int]$t - 1] }
        }
    }
}
function Get-GroupLabel([string]$g) { T "menu.group_$g" }

$script:Sel = @{}
$script:SelFile = $(if ($env:RS_SELECTION_FILE) { $env:RS_SELECTION_FILE } else { Join-Path -Path $(if ($env:APPDATA) { $env:APPDATA } else { [System.IO.Path]::GetTempPath() }) -ChildPath 'runner-setup\tools-selection.conf' })
$script:SelLoaded = $false
function Import-ToolsSelection {
    if (-not (Test-Path -LiteralPath $script:SelFile)) { return }
    foreach ($l in [IO.File]::ReadAllLines($script:SelFile)) {
        if (-not $l.Trim() -or $l.StartsWith('#') -or $l.IndexOf('=') -lt 1) { continue }
        $n = $l.Substring(0, $l.IndexOf('=')); $v = $l.Substring($l.IndexOf('=') + 1)
        if ($n -eq 'cache') { $script:CacheOn = ($v -eq '1'); continue }
        $kind = $n.Substring(0, [Math]::Max(0, $n.IndexOf('.'))); $k = $n.Substring($n.IndexOf('.') + 1)
        if ($kind -eq 'sel' -and $script:Stacks.Contains($k)) { $script:Sel[$k] = ($v -eq '1') }
        elseif ($kind -eq 'ver' -and (Test-HasVers $k)) { $o = @($script:VerOpts[$k] -split ' '); $script:VerSel[$k] = @($o | Where-Object -FilterScript { @($v -split ' ') -contains $_ }) }
        elseif ($kind -eq 'def' -and (Test-HasVers $k) -and (@($script:VerOpts[$k] -split ' ') -contains $v)) { $script:VerDef[$k] = $v }
    }
}
function Export-ToolsSelection {
    try {
        $d = Split-Path -Path $script:SelFile -Parent
        if (-not (Test-Path -LiteralPath $d)) { $null = New-Item -Path $d -ItemType Directory -Force }
        $o = New-Object -TypeName System.Collections.Generic.List[string]
        $o.Add("# $(T menu.sel_file_header)"); $o.Add("cache=$(if ($script:CacheOn) { 1 } else { 0 })")
        foreach ($k in $script:Stacks.Keys) {
            $o.Add("sel.$k=$(if ($script:Sel[$k]) { 1 } else { 0 })")
            if (Test-HasVers $k) { $o.Add("ver.$k=$(@($script:VerSel[$k]) -join ' ')"); if ($script:VerDef[$k]) { $o.Add("def.$k=$($script:VerDef[$k])") } }
        }
        [IO.File]::WriteAllLines($script:SelFile, $o, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
    } catch { }
}
function Initialize-Groups {
    foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel.ContainsKey($k)) { $script:Sel[$k] = $true } }
    if (-not $script:SelLoaded) { $script:SelLoaded = $true; Import-ToolsSelection }
}
function Get-GroupKeys([string]$g) { @($script:Groups[$g] -split ' ' | Where-Object -FilterScript { $_ -and $script:Stacks.Contains($_) }) }
function Get-GroupState([string]$g) { $ks = Get-GroupKeys $g; $n = @($ks | Where-Object -FilterScript { $script:Sel[$_] }).Count; return @{ On = $n; Total = $ks.Count } }
function Get-GroupMark([string]$g) { $s = Get-GroupState $g; if ($s.On -eq $s.Total) { 'x' } elseif ($s.On -eq 0) { ' ' } else { '~' } }
function Switch-Group([string]$g) { $v = ((Get-GroupMark $g) -ne 'x'); foreach ($k in (Get-GroupKeys $g)) { $script:Sel[$k] = $v } }
function Test-AllSelected { foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel[$k]) { return $false } }; return $true }
function Get-SelectedCount { @($script:Stacks.Keys | Where-Object -FilterScript { $script:Sel[$_] }).Count }
$script:DtMark = ''; $script:DtMarkTxt = ''; $script:DtMarkSig = ''; $script:DtLast = $null; $script:DtCount = 0
function Get-DtSig { return (@($script:Stacks.Keys | ForEach-Object -Process { "${_}:$([int][bool]$script:Sel[$_]):$(@($script:VerSel[$_]) -join ' '):$($script:VerDef[$_])" }) -join ';') }
function Set-DtMark([string[]]$Urls) {
    $why = Get-DetectWhy $script:DtLast
    if ($why) { $script:DtMark = 'fail'; $script:DtMarkTxt = T detect.mark_fail $why }
    elseif ($Urls.Count -eq 1) { $script:DtMark = 'ok'; $script:DtMarkTxt = T detect.mark_ok (Get-DetectNormUrl $Urls[0]) ([string]$script:DtCount) }
    else { $script:DtMark = 'ok'; $script:DtMarkTxt = T detect.mark_ok_many ([string]$Urls.Count) ([string]$script:DtCount) }
    $script:DtMarkSig = Get-DtSig
}
function Test-DtMark { return ($script:DtMark -and $script:DtMarkSig -eq (Get-DtSig)) }
function Get-ToolsSummary { if (Test-AllSelected) { "Full package ($(T menu.all) $(Get-SelectedCount)) + $(T menu.base_group_2)" } else { "$(T menu.selected) $(Get-SelectedCount) / $($script:Stacks.Count) + $(T menu.base_group_2)" } }

$script:SpDisk = @{}; $script:SpDest = @{}; $script:HaveCache = @{}
$script:CacheOn = $false
$script:SzMsg = ''
function Get-DiskRoot([string]$Path) {
    $r = [IO.Path]::GetPathRoot($Path); if (-not $r) { $r = $env:SystemDrive + '\' }
    $r = $r.ToUpperInvariant(); if (-not $r.EndsWith('\') -and -not $r.EndsWith('/')) { $r += '\' }
    return $r
}
function Initialize-ToolsSpace {
    Initialize-SizeTable
    $script:HaveCache = @{}; $script:KsMemo = @{}
    Invoke-TuiBusy (T menu.state_checking) { foreach ($sk in @($script:SizeTab.Keys)) { $null = Get-ToolState $sk } }
    $tc = if ($env:AGENT_TOOLSDIRECTORY) { $env:AGENT_TOOLSDIRECTORY } else { 'C:\hostedtoolcache\windows' }
    $script:SpDest = @{ sys = $env:ProgramFiles; own = $env:SystemDrive; tc = $tc; tmp = $env:TEMP; cache = (Get-StoreRoot) }
    foreach ($d in @($script:SpDest.Keys)) {
        $root = Get-DiskRoot $script:SpDest[$d]; $script:SpDest[$d] = $root
        if ($script:SpDisk.ContainsKey($root)) { continue }
        $di = try { New-Object -TypeName IO.DriveInfo -ArgumentList $root } catch { $null }
        $script:SpDisk[$root] = @{ Free = $(if ($di) { [int]($di.AvailableFreeSpace / 1MB) } else { 0 }); Total = $(if ($di) { [int]($di.TotalSize / 1MB) } else { 0 }) }
    }
}
$script:KsMemo = @{}
function Get-KeySize([string]$k) {
    $mk = "$k|$(@($script:VerSel[$k]) -join ' ')"
    if ($script:KsMemo.ContainsKey($mk)) { return $script:KsMemo[$mk] }
    $r = Get-KeySizeRaw $k
    $script:KsMemo[$mk] = $r
    return $r
}
function Get-KeySizeRaw([string]$k) {
    $r = @{ MB = 0; Dl = $null; Est = $false; Have = $false; Note = '' }
    $lk = $k.ToLowerInvariant(); if (-not $script:SizeTab.ContainsKey($lk)) { return $r }
    $t = $script:SizeTab[$lk]; $c = $t.Check
    $ts = $null; $miss = $null
    $all = @($script:VerSel[$k] | Where-Object -FilterScript { $_ })
    if ((Test-VersionStack $k) -and (Test-HasVers $k) -and $all.Count) {
        $miss = @(Get-MissingVersions -Key $k -Versions $all)
        if (-not $miss.Count) { $r.Have = $true; $r.Note = (T menu.state_vers_all ($all -join ' ')) }
        elseif ($miss.Count -lt $all.Count) { $r.Note = (T menu.state_vers_some "$($all.Count - $miss.Count)" "$($all.Count)") }
    } else { $ts = Get-ToolState $k }
    if ($null -eq $miss -and $ts) { $r.Have = $ts.Installed; $r.Note = $(if ($ts.Installed) { Get-ToolStateNote $ts } else { '' }) }
    elseif ($null -eq $miss -and $c -and $c -ne '-') {
        if (-not $script:HaveCache.ContainsKey($c)) { $script:HaveCache[$c] = $(if ($c -eq '@wsl') { Test-WslInstalled } else { [bool](Get-Command -Name $c -ErrorAction SilentlyContinue) }) }
        $r.Have = $script:HaveCache[$c]
    }
    $vs = @(); $n = 0
    if ($null -ne $miss) { $vs = $miss; $n = $vs.Count }
    elseif (Test-HasVers $k) { $vs = @($script:VerSel[$k] | Where-Object -FilterScript { $_ }); $n = $vs.Count; if (-not $n) { $n = 1; $vs = @() } }
    $meas = $script:SizeMeas.ContainsKey($lk)
    $b = if ($meas) { $script:SizeMeas[$lk] } else { $t.Base }
    $r.MB = $b + $n * $t.Perv; $r.Est = ((-not $meas) -and $r.MB -gt 0)
    if ($vs.Count) {
        $isum = 0; $iok = $true
        foreach ($v in $vs) { if ($script:SizeInstV.ContainsKey("$lk|$v")) { $isum += $script:SizeInstV["$lk|$v"] } else { $iok = $false } }
        if ($iok) { $r.MB = $isum; $r.Est = $false }
        $sum = 0; $ok = $true
        foreach ($v in $vs) { if ($script:SizeDl.ContainsKey("$lk|$v")) { $sum += $script:SizeDl["$lk|$v"] } else { $ok = $false } }
        if ($ok) { $r.Dl = $sum }
    } elseif (-not (Test-HasVers $k) -and $script:SizeDl.ContainsKey("$lk|-")) { $r.Dl = $script:SizeDl["$lk|-"] }
    return $r
}
function Format-SizeText($r) {
    $p = $(if (-not $r.Have -and $r.Note) { "$($r.Note) / " } else { '' })
    if ($r.MB -le 0) { return $(if ($p) { $r.Note } else { '' }) }
    if ($null -ne $r.Dl -and $r.Est) { return $p + (T menu.sz_dl (Format-MB $r.Dl)) }
    $o = ''; if ($null -ne $r.Dl) { $o = (T menu.sz_dl (Format-MB $r.Dl)) + ' / ' }
    if ($r.Est) { $o += '~' }
    return $p + $o + (Format-MB $r.MB)
}
function Get-SumText([string[]]$Keys) {
    $mb = 0; $est = $false
    foreach ($k in $Keys) { if (-not $script:Sel[$k]) { continue }; $r = Get-KeySize $k; if ($r.Have) { continue }; $mb += $r.MB; if ($r.Est) { $est = $true } }
    if ($mb -le 0) { return '' }
    return $(if ($est) { '~' } else { '' }) + (Format-MB $mb)
}
function Get-ToolsSpaceLines {
    $lines = New-Object -TypeName System.Collections.Generic.List[object]
    $inst = 0; $dl = 0; $dlbad = $false; $est = $false; $tmpmb = 1024; $need = @{}; $cache = 0
    foreach ($k in (@('Base') + @($script:Stacks.Keys))) {
        if ($k -ne 'Base' -and -not $script:Sel[$k]) { continue }
        $r = Get-KeySize $k; if ($r.Have -or $r.MB -le 0) { continue }
        $inst += $r.MB; if ($r.Est) { $est = $true }
        $have = $(if ($k -eq 'Base') { 0 } else { Get-StoreCachedMB -Key $k -Versions @($script:VerSel[$k]) })
        if ($null -ne $r.Dl) { $have = [Math]::Min($have, $r.Dl); $dl += $r.Dl - $have; $cache += $r.Dl - $have } else { $dlbad = $true; $cache += [Math]::Max(0, [int]($r.MB / 2) - $have) }
        $root = $script:SpDest[(Get-SizeWhere $k)]; if (-not $root) { $root = $script:SpDest['sys'] }
        $need[$root] = [int]$need[$root] + $r.MB
    }
    $tr = $script:SpDest['tmp']; $need[$tr] = [int]$need[$tr] + $tmpmb
    if ($script:CacheOn) { $cr = $script:SpDest['cache']; $need[$cr] = [int]$need[$cr] + $cache }
    $nd = Format-MB $dl; if ($dlbad) { $nd = T menu.sz_atleast $nd }; if ($dl -eq 0) { $nd = T menu.sz_unknown }
    $lines.Add(@{ C = ''; Text = (T menu.sz_total ($(if ($est) { '~' } else { '' }) + (Format-MB $inst)) $nd (Format-MB $tmpmb)) })
    if ($script:SzMsg) { $lines.Add(@{ C = 'D'; Text = $script:SzMsg }) }
    if ($script:DtMsg) { $lines.Add(@{ C = 'D'; Text = $script:DtMsg }) }
    foreach ($root in ($need.Keys | Sort-Object)) {
        $d = $script:SpDisk[$root]; $res = [int]($d.Total * $script:ReservePct / 100); $nn = $need[$root] + $res
        $tail = if ($nn -gt $d.Free) { T menu.sz_short (Format-MB ($nn - $d.Free)) } else { T menu.sz_ok }
        $lines.Add(@{ C = $(if ($nn -gt $d.Free) { 'R' } else { 'G' }); Text = "$(T menu.sz_mount $root (Format-MB $d.Free) (Format-MB $d.Total) (Format-MB $need[$root]) $script:ReservePct (Format-MB $res)) - $tail" })
    }
    if ($script:CacheOn) { $lines.Add(@{ C = ''; Text = "$(T common.beta) $(T menu.sz_cache_on (Format-MB $cache) (Get-StoreRoot))" }) }
    $lines.Add(@{ C = 'D'; Text = (T menu.sz_legend) })
    return $lines
}
function Update-SizeIndex {
    $f = Join-Path -Path $script:WinDir -ChildPath 'tools\Refresh-Sizes.ps1'
    if (-not (Test-Path -LiteralPath $f)) { $script:SzMsg = T menu.sz_refresh_fail (T menu.sz_refresh_noscript); return }
    $o = @(& $f 6>$null | ForEach-Object -Process { [string]$_ }) -join ' '
    if ($o -match 'error=nowrite') { $script:SzMsg = T menu.sz_refresh_fail (T menu.sz_refresh_nowrite); return }
    if ($o -notmatch 'updated=(\d+) kept=(\d+) total=(\d+)( missing=(\d+))?') { $script:SzMsg = T menu.sz_refresh_fail (T menu.sz_refresh_nonet); return }
    $script:SzMsg = T menu.sz_refresh_done $Matches[1] $Matches[3] $Matches[2]
    if ($Matches[5]) { $script:SzMsg += ' ' + (T menu.sz_refresh_missing $Matches[5]) }
    $script:SizeTab = $null; $script:SizeMeas = @{}; $script:SizeDl = @{}; $script:SizeInstV = @{}; $script:KsMemo = @{}; Initialize-SizeTable
}
function Update-ToolsInfo {
    $script:TuiInfo.Clear(); Add-TuiInfo (T menu.select_groups_or_single) 'D'
    foreach ($l in (Get-ToolsSpaceLines)) { Add-TuiInfo $l.Text $l.C }
}
function Write-ToolsSpace {
    foreach ($l in (Get-ToolsSpaceLines)) {
        $col = switch ($l.C) { 'R' { 'Red' } 'G' { 'Green' } 'D' { 'DarkGray' } default { $null } }
        if ($col) { Write-Host -Object "  $($l.Text)" -ForegroundColor $col } else { Write-Host -Object "  $($l.Text)" }
    }
}

function Show-GroupScreen([string]$g) {
    $keys = Get-GroupKeys $g
    while ($true) {
        Show-Header 3 "$(T menu.tools) / $(Get-GroupLabel $g)"
        $st = Get-GroupState $g
        Write-Host -Object ("  [{0}] {3} ({1}/{2})   " -f (Get-GroupMark $g), $st.On, $st.Total, (T menu.all_group)) -NoNewline
        Write-Hint (T menu.select_clear_all)
        Write-Host -Object ''
        $colw = (Get-Width) - 6; $two = ((Get-Width) -ge 96); if ($two) { $colw = [int][Math]::Floor(((Get-Width) - 8) / 2) }
        $step = if ($two) { 2 } else { 1 }
        for ($i = 0; $i -lt $keys.Count; $i += $step) {
            $line = ''
            for ($n = $i; $n -lt $i + $step -and $n -lt $keys.Count; $n++) {
                $m = if ($script:Sel[$keys[$n]]) { 'x' } else { ' ' }
                $lbl = Get-StackLabel $keys[$n]; $ks = Get-KeySize $keys[$n]
                $sz = if ($ks.Have -and $ks.Note) { $ks.Note } elseif ($ks.Have) { T menu.sz_installed } else { Format-SizeText $ks }
                if ($sz) { $lbl = (Get-Fit $lbl ($colw - 13 - $sz.Length)) + " / $sz" }
                $line += ('  {0,2}) [{1}] ' -f ($n + 1), $m) + (Get-Fit $lbl ($colw - 10))
            }
            Write-Host -Object $line
        }
        Write-Host -Object ''; Write-ToolsSpace; Write-Rule
        Write-Hint (T menu.number_toggle_several_separated_3)
        if (@($keys | Where-Object -FilterScript { Test-HasVers $_ }).Count) { Write-Hint (T menu.vn_choose_versions_python) }
        $line = (Read-Host -Prompt ("> " + (T menu.choice))) -replace ',', ' '
        if (-not $line.Trim()) { return }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -in 'a', 'A', 'ф', 'Ф') { Switch-Group $g }
            elseif ($t -match '^[vVмМ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $keys.Count -and (Test-HasVers $keys[[int]$Matches[1] - 1])) { Show-VersionScreen $keys[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $keys.Count) { $k = $keys[[int]$t - 1]; $script:Sel[$k] = -not $script:Sel[$k] }
        }
    }
}
function Select-Tools {
    Initialize-Groups; Initialize-ToolsSpace
    $names = @($script:Groups.Keys); $msg = [string]$script:DtMsg
    while ($true) {
        Show-Header 3 (T menu.tool_set)
        Write-Host -Object "  $(T menu.sz_head_opts)" -ForegroundColor White
        Write-Host -Object ("    c) [{0}] {1} - {2}" -f $(if ($script:CacheOn) { 'x' } else { ' ' }), "$(T common.beta) $(T menu.sz_cache)", (T menu.sz_cache_note)) -ForegroundColor Gray
        Write-Host -Object "    u) $(T menu.sz_refresh) - $(T menu.sz_refresh_note)" -ForegroundColor Gray
        Write-Host -Object "    i) $(T detect.field) - $(T detect.field_note)" -ForegroundColor Gray
        if (Test-DtMark) { Write-Host -Object "       $($script:DtMarkTxt)" -ForegroundColor $(if ($script:DtMark -eq 'fail') { 'Red' } else { 'Green' }) }
        Write-Host -Object ''
        Write-Host -Object "  $(T menu.sz_head_pkgs)" -ForegroundColor White
        Write-Host -Object '  [x] ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object (T menu.base_group) -NoNewline; Write-Host -Object (' - ' + (T menu.git_jq_cmake_python)) -ForegroundColor DarkGray
        $m = if (Test-AllSelected) { 'x' } else { ' ' }
        Write-Host -Object ("   0) [{0}] Full package - {3}  ({4} {1}/{2})" -f $m, (Get-SelectedCount), $script:Stacks.Count, (T menu.all_groups), (T menu.selected))
        Write-Host -Object ''
        for ($i = 0; $i -lt $names.Count; $i++) {
            $s = Get-GroupState $names[$i]
            Write-Host -Object ("  {0,2}) [{1}] {2} ({3}/{4})" -f ($i + 1), (Get-GroupMark $names[$i]), (Get-Fit (Get-GroupLabel $names[$i]) 26), $s.On, $s.Total) -NoNewline
            Write-Host -Object "  $(Get-SumText (Get-GroupKeys $names[$i]))" -ForegroundColor DarkGray
        }
        Write-Host -Object ''; Write-ToolsSpace; Write-Rule
        Write-Hint (T menu.n_open_group_tn)
        if ($msg) { Write-Warn $msg; $msg = '' }
        $line = (Read-Host -Prompt ("> " + (T menu.choice))) -replace ',', ' '
        if (-not $line.Trim()) { break }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -eq '0') { $v = -not (Test-AllSelected); foreach ($k in $script:Stacks.Keys) { $script:Sel[$k] = $v } }
            elseif ($t -match '^[tTтТ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $names.Count) { Switch-Group $names[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $names.Count) { Show-GroupScreen $names[[int]$t - 1] }
            elseif ($t -in 'c', 'C') { $script:CacheOn = -not $script:CacheOn }
            elseif ($t -in 'u', 'U') { Update-SizeIndex; $msg = $script:SzMsg }
            elseif ($t -in 'i', 'I') { Step-Detect; $msg = $script:DtMsg }
            elseif ($t -in 'b', 'B') { $msg = (T menu.base_group_cannot_cleared) }
            else { $msg = "$(T menu.unknown_option): $t" }
        }
    }
    $script:EnvArgs = Get-EnvArgs
}

$script:TuiSteps = $script:StepNames
$script:UiInfo = New-Object -TypeName System.Collections.Generic.List[string]
function Show-PlainHead([string]$Step, [string]$Title) {
    if ($Step.StartsWith('=')) { Write-Host -Object ''; Write-Host -Object $Title -ForegroundColor White } else { Show-Header ([int]$Step) $Title }
    foreach ($l in $script:UiInfo) { Write-Hint $l }
    $script:UiInfo.Clear()
}
function Set-TuiScreen([string]$Step, [string]$Title, [string]$InfoColor = '') {
    $script:TuiStep = [int]($Step.TrimStart('=')); $script:TuiTitle = $Title
    $script:TuiInfo.Clear(); foreach ($l in $script:UiInfo) { Add-TuiInfo $l $InfoColor }; $script:UiInfo.Clear()
}
function Invoke-Menu([string]$Step, [string]$Title, [string]$Default, [string[]]$Items) {
    if ($script:Tui) {
        Set-TuiScreen $Step $Title
        $ok = Show-TuiMenu $Default $Items
        $script:TuiInfo.Clear(); return $ok
    }
    Show-PlainHead $Step $Title
    Write-PlainMenu $Default $Items
    if (-not $Step.StartsWith('=')) { Write-Host -Object ''; Write-Rule }
    Read-PlainMenu
    return $true
}
function Write-PlainMenu([string]$Default, [string[]]$Items) {
    $script:PmItems = @($Items)
    $script:PmDisp = Get-MenuNumbers $script:PmItems
    $script:PmDef = ''
    for ($i = 0; $i -lt $script:PmItems.Count; $i++) {
        $p = $script:PmItems[$i].Split('|')
        if ($p[0] -eq '-') { Write-Host -Object $p[1] -ForegroundColor White; continue }
        $mark = Get-MenuMark $script:PmDisp[$i]
        $why = Get-MenuOff $script:PmItems[$i]
        if ($null -ne $why) { Write-Host -Object "  $mark $($p[1])$(if ($why) { " ($why)" })" -ForegroundColor DarkGray; continue }
        if ($Default -and $p[0] -eq $Default) { $script:PmDef = $script:PmDisp[$i] }
        $note = ''; if ($p.Count -gt 2 -and $p[2]) { $note = " ($($p[2]))" }
        Write-Host -Object "  $mark $($p[1])$note"
    }
}
function Read-PlainMenu {
    while ($true) {
        if ($script:PmDef) { $c = Read-Value (T menu.choice) $script:PmDef } else { $c = Read-Value (T menu.choice) -Required }
        $i = Get-MenuDispIndex $script:PmDisp ([string]$c)
        if ($i -ge 0) {
            $why = Get-MenuOff $script:PmItems[$i]
            if ($null -ne $why) { Write-Warn (T menu.item_unavailable $(if ($why) { $why } else { '-' })); continue }
            $script:MenuKey = $script:PmItems[$i].Split('|')[0]; return
        }
        Write-Warn "$(T menu.unknown_option): $c"
    }
}
function Invoke-Form([string]$Step, [string]$Title) {
    if ($script:Tui) {
        Set-TuiScreen $Step $Title 'D'
        $ok = Show-TuiForm $Title
        $script:TuiInfo.Clear(); return $ok
    }
    Show-PlainHead $Step $Title
    if ($script:FormErr0) { Write-Warn $script:FormErr0; $script:FormErr0 = '' }
    while ($true) {
        for ($i = 0; $i -lt $script:Fields.Count; $i++) {
            if (-not (Test-FieldVisible $i)) { continue }
            $x = $script:Fields[$i]
            if ($x.Hint -and $x.Type -ne 'bool') { Write-Hint $x.Hint }
            switch ($x.Type) {
                'text' { $x.Value = Read-Value $x.Label ([string]$x.Value) -Required:$x.Required }
                'secret' {
                    if ($x.Required) { $x.Value = Read-Secret $x.Label }
                    else { $x.Value = ConvertTo-Plain (Read-Host -Prompt "> $($x.Label) $(T menu.input_hidden_enter_skip)" -AsSecureString) }
                }
                'name' { $x.Value = Read-RunnerName $x.Label }
                'bool' { $x.Value = Read-YesNo $x.Label ([bool]$x.Value) }
                'choice' {
                    while ($true) {
                        $v = Read-Value "$($x.Label) ($($x.Options))" ([string]$x.Value)
                        if ($x.Options.Split('/') -contains $v) { $x.Value = $v; break }
                        Write-Warn "$(T menu.allowed): $($x.Options)"
                    }
                }
            }
        }
        $script:FormErr = ''
        if (-not $script:FormCheck -or [bool](& $script:FormCheck | Select-Object -Last 1)) { return $true }
        Write-Warn $script:FormErr
    }
}
function Get-FieldValue([int]$i) { $script:Fields[$i].Value }
function Invoke-Confirm([string]$Title, [string]$Text, [bool]$Default = $false) {
    if ($script:Tui) { $script:TuiStep = 0; return (Show-TuiConfirm $Title $Text $Default) }
    Write-Warn $Text
    return (Read-YesNo $Title $Default)
}
function Show-Note([string]$Title, [string[]]$Lines) {
    if ($script:Tui) { Show-TuiMessage $Title $Lines } else { foreach ($l in $Lines) { Write-Hint $l } }
}
function Invoke-HelperTask([string]$Title, [string]$Code, [scriptblock]$Plain) {
    if (-not $script:Tui) { return [bool](& $Plain) }
    Initialize-Pg @($Title)
    $ok = Start-PgPhase 0 ". '$($script:WinDirQ)\Common.ps1'`n$Code"
    Show-PgFinish $(if ($ok) { T menu.done } else { T menu.failed })
    return $ok
}

$script:Exp = @{}; $script:ExpK = @{}
function Update-ToolRows {
    $rows = New-Object -TypeName System.Collections.Generic.List[string]
    $rows.Add('hdr:opts'); $rows.Add('cache'); $rows.Add('refresh'); $rows.Add('detect'); $rows.Add('hdr:pkgs'); $rows.Add('base'); $rows.Add('full')
    foreach ($g in $script:Groups.Keys) {
        $rows.Add("g:$g")
        if ($script:Exp[$g]) {
            foreach ($k in (Get-GroupKeys $g)) {
                $rows.Add("k:$g|$k")
                if ($script:ExpK[$k] -and (Test-HasVers $k)) { foreach ($v in ($script:VerOpts[$k] -split ' ')) { $rows.Add("v:$g|$k|$v") } }
            }
        }
    }
    $script:TRows = $rows.ToArray(); $script:ListN = $script:TRows.Count
}
function Find-ToolRow([string]$Row) { for ($i = 0; $i -lt $script:TRows.Count; $i++) { if ($script:TRows[$i] -eq $Row) { $script:Cur = $i; return } } }
function Select-ToolsTui {
    Initialize-Groups
    $script:TuiStep = 3; $script:TuiTitle = T menu.tool_set
    Initialize-ToolsSpace; Update-ToolsInfo
    $script:TuiFoot = T menu.space_toggle_expand_d
    Update-ToolRows
    $row = { param($i)
        $r = $script:TRows[$i]
        if ($r -eq 'base') { return @{ Mark = '[x]'; MC = 'D'; Off = $true; Text = (T menu.base_group_git_jq_2); Note = (T menu.enabled_by_default) } }
        if ($r -eq 'hdr:opts') { return @{ Head = $true; Text = (T menu.sz_head_opts) } }
        if ($r -eq 'hdr:pkgs') { return @{ Head = $true; Text = (T menu.sz_head_pkgs) } }
        if ($r -eq 'cache') { return @{ Mark = $(if ($script:CacheOn) { '[x]' } else { '[ ]' }); Text = "$(T common.beta) $(T menu.sz_cache)"; Note = (T menu.sz_cache_note) } }
        if ($r -eq 'refresh') { return @{ Mark = ''; Text = "> $(T menu.sz_refresh)"; Note = (T menu.sz_refresh_note) } }
        if ($r -eq 'detect') {
            if (Test-DtMark) { return @{ Mark = $(if ($script:DtMark -eq 'fail') { '[!]' } else { '[+]' }); MC = $(if ($script:DtMark -eq 'fail') { 'R' } else { 'G' }); Text = "> $(T detect.field) / $($script:DtMarkTxt)" } }
            return @{ Mark = ''; Text = "> $(T detect.field)"; Note = (T detect.field_note) }
        }
        if ($r -eq 'full') { return @{ Mark = $(if (Test-AllSelected) { '[x]' } else { '[ ]' }); Text = "Full package - $(T menu.all_groups)"; Note = ("$(T menu.selected) $(Get-SelectedCount)/$($script:Stacks.Count)" + $(if (Get-SumText @($script:Stacks.Keys)) { " / $(Get-SumText @($script:Stacks.Keys))" } else { '' })) } }
        if ($r.StartsWith('g:')) {
            $g = $r.Substring(2); $s = Get-GroupState $g
            $arrow = $(if ($script:Exp[$g]) { 'v' } else { '>' })
            $gs = Get-SumText (Get-GroupKeys $g)
            return @{ Mark = "[$(Get-GroupMark $g)]"; Text = "$arrow $(Get-GroupLabel $g)"; Note = "$($s.On)/$($s.Total)$(if ($gs) { " / $gs" })" }
        }
        if ($r.StartsWith('v:')) {
            $p = $r.Split('|'); $k = $p[1]; $v = $p[2]
            $h = @{ Mark = $(if (Test-VerOn $k $v) { '        [x]' } else { '        [ ]' }); Text = "$($script:VerName[$k]) $v" }
            if ($k -ne 'Dotnetall' -and $v -eq $script:VerDef[$k]) { $h.Note = "* $(T menu.default)" }
            $lk = $k.ToLowerInvariant(); $one = @{ MB = $(if ($script:SizeInstV.ContainsKey("$lk|$v")) { $script:SizeInstV["$lk|$v"] } elseif ($script:SizeTab.ContainsKey($lk)) { $script:SizeTab[$lk].Perv } else { 0 }); Est = (-not $script:SizeInstV.ContainsKey("$lk|$v")); Dl = $(if ($script:SizeDl.ContainsKey("$lk|$v")) { $script:SizeDl["$lk|$v"] } else { $null }) }
            $sz = Format-SizeText $one; if ($sz) { $h.Note = $(if ($h.Note) { "$($h.Note) / $sz" } else { $sz }) }
            return $h
        }
        $k = $r.Split('|')[1]
        $h = @{ Mark = $(if (-not $script:Sel[$k]) { '    [ ]' } elseif (Test-VerPartial $k) { '    [+]' } else { '    [x]' }); Text = $script:Stacks[$k] }
        if (Test-HasVers $k) { $h.Text = $(if ($script:ExpK[$k]) { 'v ' } else { '> ' }) + $h.Text + " / $(Get-VerSummary $k)" }
        $ks = Get-KeySize $k; $h.Note = $(if ($ks.Have -and $k -eq 'Wsl' -and (Get-WslState).Version) { T menu.wsl_installed_ver (Get-WslState).Version } elseif ($ks.Have -and $ks.Note) { $ks.Note } elseif ($ks.Have) { T menu.sz_installed } else { Format-SizeText $ks })
        return $h
    }
    $keys = {
        $r = $script:TRows[$script:Cur]
        switch ($script:Key) {
            'ENTER' { if ($r -eq 'refresh') { Invoke-TuiBusy (T menu.sz_refresh_busy) { Update-SizeIndex }; Update-ToolsInfo; return 0 }; if ($r -eq 'detect') { Step-Detect; $script:TuiStep = 3; $script:TuiTitle = T menu.tool_set; $script:TuiFoot = T menu.space_toggle_expand_d; Update-ToolsInfo; return 0 }; return 1 }
            'ESC' { return 2 }
            'SPACE' {
                if ($r -eq 'cache') { $script:CacheOn = -not $script:CacheOn }
                elseif ($r -eq 'refresh') { Invoke-TuiBusy (T menu.sz_refresh_busy) { Update-SizeIndex } }
                elseif ($r -eq 'detect') { Step-Detect; $script:TuiStep = 3; $script:TuiTitle = T menu.tool_set; $script:TuiFoot = T menu.space_toggle_expand_d }
                elseif ($r -eq 'full') { $v = -not (Test-AllSelected); foreach ($k in @($script:Stacks.Keys)) { $script:Sel[$k] = $v } }
                elseif ($r.StartsWith('g:')) { Switch-Group $r.Substring(2) }
                elseif ($r.StartsWith('k:')) { $k = $r.Split('|')[1]; $script:Sel[$k] = -not $script:Sel[$k] }
                elseif ($r.StartsWith('v:')) { $p = $r.Split('|'); Switch-Version $p[1] $p[2] }
            }
            'RIGHT' {
                if ($r.StartsWith('g:')) { $script:Exp[$r.Substring(2)] = $true; Update-ToolRows }
                elseif ($r.StartsWith('k:') -and (Test-HasVers $r.Split('|')[1])) { $script:ExpK[$r.Split('|')[1]] = $true; Update-ToolRows }
            }
            'LEFT' {
                if ($r.StartsWith('g:')) { $script:Exp[$r.Substring(2)] = $false; Update-ToolRows }
                elseif ($r.StartsWith('v:')) { $p = $r.Split('|'); $script:ExpK[$p[1]] = $false; Update-ToolRows; Find-ToolRow ('k:' + $p[0].Substring(2) + '|' + $p[1]) }
                elseif ($r.StartsWith('k:') -and $script:ExpK[$r.Split('|')[1]]) { $script:ExpK[$r.Split('|')[1]] = $false; Update-ToolRows }
                elseif ($r.StartsWith('k:')) { $g = $r.Substring(2).Split('|')[0]; $script:Exp[$g] = $false; Update-ToolRows; Find-ToolRow "g:$g" }
            }
            'CHAR' {
                if ($script:KCh -in 'd', 'D', 'в', 'В', '*') { if ($r.StartsWith('v:')) { $p = $r.Split('|'); Set-DefaultVersion $p[1] $p[2] } }
                elseif ($script:KCh -in 'c', 'C', 'с', 'С') { $script:CacheOn = -not $script:CacheOn }
                elseif ($script:KCh -in 'u', 'U', 'г', 'Г') { Invoke-TuiBusy (T menu.sz_refresh_busy) { Update-SizeIndex } }
                elseif ($script:KCh -in 'i', 'I', 'ш', 'Ш') { Step-Detect; $script:TuiStep = 3; $script:TuiTitle = T menu.tool_set; $script:TuiFoot = T menu.space_toggle_expand_d }
                elseif ($script:KCh -in 'a', 'A', 'ф', 'Ф') { $v = -not (Test-AllSelected); foreach ($k in @($script:Stacks.Keys)) { $script:Sel[$k] = $v } }
                elseif ($script:KCh -in '+', '=') { foreach ($g in $script:Groups.Keys) { $script:Exp[$g] = $true }; Update-ToolRows }
                elseif ($script:KCh -in '-', '_') {
                    if ($r.StartsWith('k:') -or $r.StartsWith('v:')) { $r = 'g:' + $r.Substring(2).Split('|')[0] }
                    foreach ($g in @($script:Groups.Keys)) { $script:Exp[$g] = $false }; $script:ExpK = @{}; Update-ToolRows; Find-ToolRow $r
                }
            }
        }
        Update-ToolsInfo
        return 0
    }
    $ok = Show-TuiList $row $script:TRows.Count $keys 1
    $script:TuiFoot = ''; $script:TuiInfo.Clear()
    if (-not $ok) { return $false }
    $script:EnvArgs = Get-EnvArgs
    return $true
}
$script:DrList = @(); $script:DrSel = @{}; $script:DrExp = @{}; $script:DrRows = @()
function Get-DrGroupLabel([string]$G) { switch ($G) { 'priv' { T detect.grp_private } default { T detect.grp_public } } }
function Get-DrMembers([string]$G) {
    $v = switch ($G) { 'cur' { 'current' } 'priv' { 'private' } default { 'public' } }
    return @(0..($script:DrList.Count - 1) | Where-Object -FilterScript { $_ -ge 0 -and $script:DrList[$_].Vis -eq $v })
}
function Update-DrRows {
    $rows = @()
    foreach ($i in @(Get-DrMembers 'cur')) { $rows += "c:$i" }
    foreach ($g in 'priv', 'pub') {
        $m = @(Get-DrMembers $g); if (-not $m.Count) { continue }
        $rows += "g:$g"
        if ($script:DrExp[$g] -ne $false) { foreach ($i in $m) { $rows += "r:$i" } }
    }
    $rows += 'go'
    $script:DrRows = $rows
}
function Get-DrSelCount { return @($script:DrSel.Keys | Where-Object -FilterScript { $script:DrSel[$_] }).Count }
function Step-Detect {
    $w = $script:W; $rp = $w.Repo
    while ($true) {
        Reset-Form
        $script:UiInfo.Add((T detect.menu_info (Get-RepoTargetDesc $rp)))
        Add-FormField secret (T detect.token) ([string]$w.DtToken) -Hint (T detect.token_hint)
        $script:FormBtn = T detect.check
        $script:FormCheck = {
            $tk = [string]$script:Fields[0].Value
            if (-not $tk) { return $true }
            $t = Invoke-TuiBusy (T menu.checking_access) { Test-DetectToken $rp.Plat $rp.Server $tk }
            if ($t.Ok) { return $true }
            $script:FormErr = T detect.token_bad; $script:FormFocus = 0; return $false
        }
        if (-not (Invoke-Form '=3' (T detect.title))) { return }
        $w.DtToken = [string](Get-FieldValue 0)
        $script:DrList = @(Invoke-TuiBusy (T detect.checking) { Get-DetectList -Plat $rp.Plat -Server $rp.Server -Path $rp.Path -Kind $rp.Kind -Url $rp.Url -Token $w.DtToken })
        $msg = switch ($script:DtListErr) { 'token' { T detect.token_bad } 'auth' { T detect.no_access } 'net' { T detect.no_network } default { T detect.nothing_found } }
        $script:DrSel = @{}; $script:DrExp = @{}
        $urls = @()
        if (-not $script:DrList.Count) { $script:FormErr0 = $msg; continue }
        if ($script:Tui -and $script:DrList.Count) {
            $script:TuiStep = 3; $script:TuiTitle = T detect.repos
            $script:TuiInfo.Clear(); foreach ($l in $script:DtSummary) { Add-TuiInfo $l }
            $script:TuiFoot = T detect.pick_hint
            Update-DrRows
            $row = { param($i)
                $r = $script:DrRows[$i]
                if ($r.StartsWith('g:')) {
                    $g = $r.Substring(2); $m = @(Get-DrMembers $g); $n = @($m | Where-Object -FilterScript { $script:DrSel[$_] }).Count
                    $mk = $(if ($n -eq $m.Count) { 'x' } elseif ($n) { '~' } else { ' ' })
                    return @{ Mark = "[$mk]"; Text = "$(if ($script:DrExp[$g] -ne $false) { 'v' } else { '>' }) $(Get-DrGroupLabel $g)"; Note = [string]$m.Count }
                }
                if ($r -eq 'go') { return @{ Mark = ''; Text = (T detect.go ([string](Get-DrSelCount))) } }
                if ($r.StartsWith('c:')) { $i1 = [int]$r.Substring(2); return @{ Mark = $(if ($script:DrSel[$i1]) { '[x]' } else { '[ ]' }); Text = (T detect.current_item $script:DrList[$i1].Name.Substring($script:DrList[$i1].Name.IndexOf(':') + 1)) } }
                $i2 = [int]$r.Substring(2); $e = $script:DrList[$i2]
                $kd = $(if ($e.Kind -eq 'org') { T detect.kind_org } else { T detect.kind_user })
                $vs = switch ($e.Vis) { 'private' { T detect.vis_private } 'public' { T detect.vis_public } default { T detect.vis_current } }
                return @{ Mark = $(if ($script:DrSel[$i2]) { '    [x]' } else { '    [ ]' }); Text = ('{0,-4}  {1}' -f $kd, $e.Name.Substring($e.Name.IndexOf(':') + 1)); Note = $vs }
            }
            $keys = {
                $r = $script:DrRows[$script:Cur]
                switch ($script:Key) {
                    'ENTER' {
                        if (($r.StartsWith('r:') -or $r.StartsWith('c:')) -and (Get-DrSelCount) -eq 0) { $script:DrSel[[int]$r.Substring(2)] = $true; return 1 }
                        if ($r -eq 'go' -and (Get-DrSelCount) -eq 0) { return 0 }
                        if ($r.StartsWith('g:')) { return 0 }
                        return 1
                    }
                    'ESC' { return 2 }
                    'SPACE' {
                        if ($r.StartsWith('r:') -or $r.StartsWith('c:')) { $i3 = [int]$r.Substring(2); $script:DrSel[$i3] = -not $script:DrSel[$i3] }
                        elseif ($r.StartsWith('g:')) {
                            $m = @(Get-DrMembers $r.Substring(2)); $all = (@($m | Where-Object -FilterScript { -not $script:DrSel[$_] }).Count -eq 0)
                            foreach ($i4 in $m) { $script:DrSel[$i4] = -not $all }
                        }
                        elseif ($r -eq 'go') { return 1 }
                    }
                    'RIGHT' { if ($r.StartsWith('g:')) { $script:DrExp[$r.Substring(2)] = $true; Update-DrRows; $script:ListN = $script:DrRows.Count } }
                    'LEFT' {
                        $g = ''
                        if ($r.StartsWith('g:')) { $g = $r.Substring(2) }
                        elseif ($r.StartsWith('r:')) { $g = switch ($script:DrList[[int]$r.Substring(2)].Vis) { 'current' { 'cur' } 'private' { 'priv' } default { 'pub' } } }
                        if ($g) { $script:DrExp[$g] = $false; Update-DrRows; $script:ListN = $script:DrRows.Count; $ix = [array]::IndexOf($script:DrRows, "g:$g"); if ($ix -ge 0) { $script:Cur = $ix } }
                    }
                    'CHAR' {
                        if ($script:KCh -in 'a', 'A', 'ф', 'Ф') {
                            $all = (@(0..($script:DrList.Count - 1) | Where-Object -FilterScript { -not $script:DrSel[$_] }).Count -eq 0)
                            foreach ($i5 in 0..($script:DrList.Count - 1)) { $script:DrSel[$i5] = -not $all }
                        }
                    }
                }
                return 0
            }
            $ok = Show-TuiList $row $script:DrRows.Count $keys 0
            $script:TuiFoot = ''; $script:TuiInfo.Clear()
            if (-not $ok) { continue }
            $urls = @(0..($script:DrList.Count - 1) | Where-Object -FilterScript { $script:DrSel[$_] } | ForEach-Object -Process { $script:DrList[$_].Url })
            if (-not $urls.Count) { continue }
        } else {
            $items = @(); for ($i = 0; $i -lt $script:DrList.Count; $i++) {
                $e = $script:DrList[$i]
                $kd = $(if ($e.Kind -eq 'org') { T detect.kind_org } else { T detect.kind_user })
                $vs = switch ($e.Vis) { 'private' { T detect.vis_private } 'public' { T detect.vis_public } default { T detect.vis_current } }
                $items += ('{0}|{1,-4}  {2}  [{3}]||' -f ($i + 1), $kd, $e.Name.Substring($e.Name.IndexOf(':') + 1), $vs)
            }
            $items += "0|$(T detect.back)||"
            foreach ($d in $script:DtSummary) { $script:UiInfo.Add($d) }
            if (-not (Invoke-Menu '=3' (T detect.repos) '1' $items)) { continue }
            if ($script:MenuKey -in 'b', '0') { continue }
            $urls = @($script:DrList[[int]$script:MenuKey - 1].Url)
        }
        Initialize-Groups
        Invoke-TuiBusy (T detect.busy) { Invoke-DetectApplyMany -Urls $urls -Token $w.DtToken }
        Set-DtMark $urls
        $why = Get-DetectWhy $script:DtLast
        if ($why) { $script:FormErr0 = T detect.index_failed $why; continue }
        return
    }
}
function Step-Tools {
    $w = $script:W
    while ($true) {
        if ($script:Tui) { if (-not (Select-ToolsTui)) { return $false } } else { Select-Tools }
        if (Step-Scope) { $script:DtMsg = ''; Export-ToolsSelection; $script:EnvArgs = Get-EnvArgs; return $true }
    }
}

$script:W = @{}
function Step-Repo {
    $w = $script:W
    while ($true) {
        Reset-Form
        Add-FormField text (T menu.repository_or_organization_link) ([string]$w.RepoRef) -Required -Hint 'https://github.com/owner/repo / https://github.com/ORG / https://gitlab.com/groups/GROUP / https://gitea.example.com/owner/repo / owner/repo / ORG'
        Add-FormField choice (T menu.service) $(if ($w.RepoHint) { $w.RepoHint } else { 'auto' }) -Options 'auto/github/gitlab/gitea' -Hint (T menu.auto_from_link_short)
        Add-FormField bool (T menu.organization) ([bool]$w.RepoOrg) -Hint (T menu.organization_gitlab_group_runner)
        $script:AmbigFor = $(if ($w.RepoOrg) { [string]$w.RepoRef } else { '' })
        $script:FormShow = { param($i) ($i -ne 2) -or ($script:AmbigFor -and ([string]$script:Fields[0].Value -eq $script:AmbigFor)) }
        $script:FormCheck = {
            $r = ConvertFrom-RepoRef ([string]$script:Fields[0].Value) ([string]$script:Fields[1].Value) $(if ($script:Fields[2].Value) { 'org' } else { '' })
            if (-not $r.Ok) { $script:FormErr = $r.Err; $script:FormFocus = $(if ($r.Err -like '*GitHub, GitLab*') { 1 } else { 0 }); return $false }
            if ($r.Plat -eq 'gitlab' -and $r.Kind -eq 'repo' -and ([string]$script:Fields[0].Value) -notlike '*/groups/*' -and [string]$script:Fields[0].Value -ne $script:AmbigFor) {
                $script:AmbigFor = [string]$script:Fields[0].Value; $script:FormErr = T menu.org_ambiguous; $script:FormFocus = 2; return $false
            }
            return $true
        }
        if (-not (Invoke-Form '1' (T menu.repository_or_organization))) { return $false }
        $w.RepoRef = [string](Get-FieldValue 0); $w.RepoHint = [string](Get-FieldValue 1); $w.RepoOrg = [bool](Get-FieldValue 2)
        $r = ConvertFrom-RepoRef $w.RepoRef $w.RepoHint $(if ($w.RepoOrg) { 'org' } else { '' })
        if (-not $r.Ok) { continue }
        $w.Repo = $r; $w.RepoGroup = ''
        $w.Sys = @{ github = '1'; gitlab = '2'; gitea = '3' }[$r.Plat]
        Set-MenuRunnerNumber
        return $true
    }
}
function Set-MenuRunnerNumber([string]$Group = '', [string]$Home_ = '') {
    $w = $script:W
    if ($Home_) { $w.RunHome = $Home_ } elseif (-not $w.RunHome) { $w.RunHome = $env:USERPROFILE }
    $script:RunnerUsed = $null
    $base = Get-RunnerBaseName $w.Repo.Plat $w.Repo '' '' $Group
    $script:RunnerBase = $base; Set-RunnerTarget $w.Repo.Plat $w.Repo '' '' $Group
    $n = Select-RunnerNumber $w.RunHome 0 $false; if (-not $n) { $n = 1 }
    $w.RunNum = $n; $w.RunTag = "$base-$n"; $w.RunUsed = Get-RunnerUsedNumbers $base; $w.RunName = "$(Get-HostRunnerName)-$n"
}
function Get-MenuSlotDesc([string]$Profile_, [string]$Shown) {
    if ($script:W.Repo) { Set-MenuRunnerNumber ([string]$script:W.RepoGroup) $Profile_ } else { $script:RunnerKind = 'runner'; $script:W.RunNum = 1 }
    return "$Shown\git-runner\$(Get-SlotGroup)\$($script:W.RunNum)"
}
function Get-DockerSubText($Place) { if ($Place.Mode -ne 'Docker') { return '' }; if ($Place.ContainerOs -eq 'Windows') { return '\docker-win' }; return '\docker' }
function Show-RepoConfirm($Place) {
    $w = $script:W; $r = $w.Repo
    $grp = ($r.Plat -eq 'github' -and $r.Kind -eq 'org')
    $svc = @{ github = 'GitHub'; gitlab = 'GitLab'; gitea = 'Gitea / Forgejo' }[$r.Plat]
    $mode = $(if ($Place.Mode -ne 'Docker') { T menu.native_service_scheduled_task } elseif ($Place.ContainerOs -eq 'Windows') { T menu.docker_windows_container } else { T menu.docker_linux_container })
    while ($true) {
        Set-MenuRunnerNumber ([string]$w.RepoGroup)
        foreach ($l in @("$(T menu.service): $svc", "$(T menu.server): $($r.Server)", "$(T menu.registration): $(Get-RepoTargetDesc $r)", "$(T menu.mode): $mode")) { $script:UiInfo.Add($l) }
        if ($grp) { $script:UiInfo.Add("$(T menu.runner_group): $(if ($w.RepoGroup) { $w.RepoGroup } else { 'Default' })") }
        foreach ($l in @("$(T menu.runner_name): $($w.RunName)", "$(T menu.runner_service_name): $($w.RunTag)", "$(T menu.directory): $(Get-MenuSlotDesc $env:USERPROFILE '~')$(Get-DockerSubText $Place)")) { $script:UiInfo.Add($l) }
        if ($w.RunUsed) { $script:UiInfo.Add((T menu.runner_numbers_used "$($w.RunUsed)" "$($w.RunNum)")) }
        if (-not (Invoke-Menu '=2' (T menu.what_link_gives) '1' @("1|$(T menu.continue)||", "2|$(T menu.change_link)||",
                    "3|$(T menu.change_runner_group)||$(if (-not $grp) { "off:$(T menu.off_not_org)" })"))) { return $false }
        if ($script:MenuKey -ne '3') { return ($script:MenuKey -eq '1') }
        Reset-Form
        Add-FormField text (T menu.runner_group) ([string]$w.RepoGroup) -Hint (T menu.optional_organization_only_group)
        if (Invoke-Form '=2' (T menu.runner_group)) { $w.RepoGroup = [string](Get-FieldValue 0) }
    }
}
function Get-RepoTargetDesc($R) {
    if ($R.Kind -eq 'org') { if ($R.Plat -eq 'gitlab') { return "$(T menu.group) $($R.Path)" } else { return "$(T menu.organization_2) $($R.Path)" } }
    if ($R.Plat -eq 'gitlab') { return "$(T menu.project) $($R.Path)" }
    return "$(T menu.repository) $($R.Path)"
}
function Step-PickRunner {
    $w = $script:W
    $rs = @(Invoke-TuiBusy (T menu.looking_installed_runners) { Get-InstalledRunners }); $items = @(); $i = 0
    foreach ($r in $rs) { $i++; $items += "$i|$($r.Platform) / $($r.Mode) / $(if ($r.User) { $r.User } else { 'LocalSystem' })|$($r.Dir)|" }
    if (-not $rs.Count) { $script:UiInfo.Add((T menu.no_installed_runners_found_2)) }
    $items += "m|$(T menu.enter_manually_platform_account)||"
    if (-not (Invoke-Menu '1' (T menu.which_runner_remove) $(if ($rs.Count) { '1' } else { 'm' }) $items)) { return $false }
    if ($script:MenuKey -eq 'm') { return $true }
    $sel = $rs[[int]$script:MenuKey - 1]
    $w.Action = 'uninst'; $w.RemSel = $sel; $w.RemArgs = @{ Action = 'Runner'; Target = $sel.Dir; Yes = $true }
    Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    if (-not (Invoke-Confirm (T menu.delete_directory) "$(T menu.delete_runner_directory_too): $($sel.Dir)" $true)) { $w.RemArgs.KeepDir = $true }
    if ($sel.Platform -eq 'github') {
        Reset-Form
        $script:UiInfo.Add((T menu.without_token_runner_removed))
        Add-FormField secret (T menu.github_remove_token_may) '' -Hint (T menu.input_hidden_3)
        if (-not (Invoke-Form '=1' (T menu.removal_token))) { return $false }
        $t = [string](Get-FieldValue 0)
        if ($t) { $env:RUNNER_TOKEN = $t } else { $w.RemArgs.Local = $true }
    }
    return $true
}
function Step-PurgeAll {
    $w = $script:W
    $w.Action = 'purge'
    $lines = @(Invoke-TuiBusy (T menu.looking_what_runner_setup) { Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WinDir\Uninstall.ps1" -Action Items } -NoStderr })
    $script:PItems = @($lines | Where-Object -FilterScript { $_ -match "^(runner:|tool:|own|logs|images|cache)[^`t]*`t" } | ForEach-Object -Process { $f = $_ -split "`t"; [pscustomobject]@{ Key = $f[0]; Label = $f[1]; Note = $(if ($f.Count -gt 2) { $f[2] } else { '' }); On = $true } })
    if (-not $script:PItems.Count) {
        $script:UiInfo.Add((T menu.runner_setup_has_recorded))
        [void](Invoke-Menu '1' (T menu.remove_runner_environment) '0' @("0|$(T menu.back)||"))
        return $false
    }
    while ($true) {
        if (-not (Select-PurgeItems)) { return $false }
        $on = @($script:PItems | Where-Object -FilterScript { $_.On })
        if ($on.Count) { break }
        Write-Warn (T menu.nothing_marked)
    }
    $w.PurgeArgs = @{ Action = 'All'; Yes = $true; Local = $true }
    if ($on.Count -lt $script:PItems.Count) { $w.PurgeArgs.Only = (@($on | ForEach-Object -Process { $_.Key }) -join ',') }
    if (-not (Invoke-Confirm (T menu.remove_packages_too) (T menu.remove_winget_packages_installed) $true)) { $w.PurgeArgs.KeepPackages = $true }
    $pa = @('-Action', 'All', '-DryRun', '-Local')
    if ($w.PurgeArgs.Only) { $pa += @('-Only', $w.PurgeArgs.Only) }
    if ($w.PurgeArgs.KeepPackages) { $pa += '-KeepPackages' }
    $w.PurgePlan = @(Invoke-TuiBusy (T menu.collecting_what_will_removed) { Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WinDir\Uninstall.ps1" @pa } })
    return $true
}
function Select-PurgeItems {
    $title = T menu.remove_runner_environment
    if ($script:Tui) {
        $script:TuiStep = 1; $script:TuiTitle = $title
        $script:TuiInfo.Clear(); Add-TuiInfo (T menu.what_runner_setup_installed) 'D'
        $script:TuiFoot = T menu.space_toggle_all_enter
        $row = { param($i)
            $all = -not @($script:PItems | Where-Object -FilterScript { -not $_.On }).Count
            if ($i -eq 0) { return @{ Mark = $(if ($all) { '[x]' } else { '[ ]' }); Text = (T menu.everything_found); Note = "$($script:PItems.Count)" } }
            $it = $script:PItems[$i - 1]
            return @{ Mark = $(if ($it.On) { '    [x]' } else { '    [ ]' }); Text = $it.Label; Note = $it.Note }
        }
        $keys = {
            $all = -not @($script:PItems | Where-Object -FilterScript { -not $_.On }).Count
            switch ($script:Key) {
                'ENTER' { return 1 }
                'ESC' { return 2 }
                'SPACE' { if ($script:Cur -eq 0) { foreach ($it in $script:PItems) { $it.On = -not $all } } else { $it = $script:PItems[$script:Cur - 1]; $it.On = -not $it.On } }
                'CHAR' { if ($script:KCh -in 'a', 'A', 'ф', 'Ф') { foreach ($it in $script:PItems) { $it.On = -not $all } } }
            }
            return 0
        }
        $ok = Show-TuiList $row ($script:PItems.Count + 1) $keys 0
        $script:TuiFoot = ''; $script:TuiInfo.Clear()
        return $ok
    }
    Write-Host -Object ''; Write-Host -Object $title -ForegroundColor White
    for ($i = 0; $i -lt $script:PItems.Count; $i++) { Write-Host -Object ('  {0}) {1} ({2})' -f ($i + 1), $script:PItems[$i].Label, $script:PItems[$i].Note) }
    while ($true) {
        $a = Read-Host -Prompt "> $(T menu.numbers_separated_by_spaces)"
        if ($a -eq '0') { return $false }
        if (-not $a) { foreach ($it in $script:PItems) { $it.On = $true }; return $true }
        $nums = @($a -split '[ ,]+' | Where-Object -FilterScript { $_ })
        $bad = @($nums | Where-Object -FilterScript { $_ -notmatch '^\d+$' -or [int]$_ -lt 1 -or [int]$_ -gt $script:PItems.Count })
        if ($bad.Count) { Write-Warn "$(T menu.unknown_number): $($bad -join ' ')"; continue }
        foreach ($it in $script:PItems) { $it.On = $false }
        foreach ($n in $nums) { $script:PItems[[int]$n - 1].On = $true }
        return $true
    }
}
$script:ScopeArgs = @{}
function Get-ScopeUser {
    $w = $script:W
    if ($w.Action -eq 'prepare') { return "$env:USERDOMAIN\$env:USERNAME" }
    if ($w.Place -and $w.Place.RunAs -eq 'User' -and $w.Place.ServiceUser) { return [string]$w.Place.ServiceUser }
    return ''
}
function Sync-ScopeArgs {
    if ($script:ScopeArgs.Scope -ne 'User') { return }
    $u = Get-ScopeUser
    $script:ScopeArgs = if ($u) { @{ Scope = 'User'; ScopeUser = $u } } else { @{ Scope = 'All' } }
    $script:EnvArgs = Get-EnvArgs
}
function Step-Scope {
    $u = Get-ScopeUser
    $script:UiInfo.Add((T menu.one_user_tools_go_2))
    $script:UiInfo.Add((Get-ScopeMachineText))
    if ($u -and $script:W.Action -eq 'install') {
        $script:UiInfo.Add((T menu.user_account_runner_will "$u"))
    } elseif (-not $u) {
        $script:UiInfo.Add((T menu.runner_runs_as_service))
    }
    $def = $(if ($u -and $script:ScopeArgs.Scope -eq 'User') { '2' } else { '1' })
    $shown = $(if ($u) { $u } else { T menu.none_service_account })
    if (-not (Invoke-Menu '=3' (T menu.install_tools_whom) $def @(
            "1|$(T menu.all_users)|C:\, C:\hostedtoolcache|",
            "2|$(T menu.only_user) $shown|$(T menu.user_profile)|$(if (-not $u) { "off:$(T menu.off_no_user)" })"))) { return $false }
    $script:ScopeArgs = if ($script:MenuKey -eq '2' -and $u) { @{ Scope = 'User'; ScopeUser = $u } } else { @{ Scope = 'All' } }
    return $true
}
function Get-SpaceDesc {
    $w = $script:W
    $ea = @{}; foreach ($k in $script:EnvArgs.Keys) { $ea[$k] = $script:EnvArgs[$k] }
    $ea.Estimate = $true
    if ($w.Action -eq 'install' -and $w.DirDesc) {
        $mb = (Get-SizeOf "runner-$($w.Plat)") + (Get-SizeOf 'runner-work'); if ($w.Place.Mode -eq 'Docker') { $mb += Get-SizeOf 'runner-docker' }
        $ea.EstimateExtra = "$($w.DirDesc)|$mb"
    }
    $out = @(Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $ea)" } | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { $_ })
    $code = $LASTEXITCODE
    $script:SpaceBad = ($code -eq 5)
    if ($code -notin 0, 5) { return (T menu.estimate_unavailable) + $(if ($out) { $out[0] } else { "exit $code" }) }
    $d = (@($out | Select-Object -Skip 1) -replace '\s+', ' ') -join '; '
    if ($code -eq 5) { $d = (T menu.not_enough_install_will) + $d }
    return $d
}

function Test-SpaceShort {
    if ($null -eq $script:SpaceBad) { $null = Get-SpaceDesc }
    return [bool]$script:SpaceBad
}

function Open-LogFolder {
    $dir = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
    if (-not (Test-Path -Path $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
    $opened = $false
    try { Start-Process -FilePath 'explorer.exe' -ArgumentList $dir; $opened = $true } catch { $opened = $false }
    $files = @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 12 | ForEach-Object -Process { "  $($_.Name)" })
    $text = @("$(T menu.log_folder) $dir")
    if ($opened) { $text += (T menu.opened_explorer) }
    if ($script:Tui) { Show-TuiMessage (T menu.install_logs) ($text + $files) }
    else { Write-Host -Object ''; foreach ($l in ($text + $files)) { Write-Host -Object $l } }
}
function Step-Platform {
    $w = $script:W
    while ($true) {
        $w.Repo = $null
        $ok = Invoke-Menu '1' (T menu.what_are_we_doing) 'r' @(
            "r|$(T menu.start_runner_setup)|$(T menu.github_gitlab_gitea_repository)|",
            "1|$(T menu.prepare_environment_runner)|$(T menu.tools_without_registering_runner)|",
            "2|$(T menu.remove_runners)||",
            "3|$(T menu.remove_runner_environment)|$(T menu.find_what_installed_pick)|",
            "4|$(T menu.open_log_folder)|$(Join-Path -Path $env:TEMP -ChildPath 'runner-setup')|",
            "0|$(T menu.exit)||")
        if (-not $ok -or $script:MenuKey -eq '0') { return $false }
        $c = @{ '1' = '4'; '2' = '5'; '3' = '7'; '4' = '8' }[$script:MenuKey]; if (-not $c) { $c = $script:MenuKey }
        if ($c -eq '8') { Open-LogFolder; continue }
        $w.Sys = $c; $w.Action = 'install'
        if ($c -eq 'r') { if (-not (Step-Repo)) { continue } }
        if ($c -eq '6') { $w.Action = 'wsl'; return $true }
        if ($c -eq '4') { $w.Action = 'prepare'; return $true }
        if ($c -eq '7') { if (-not (Step-PurgeAll)) { continue }; return $true }
        if ($c -eq '5') {
            $w.Action = 'remove'
            if (-not (Step-PickRunner)) { continue }
            if ($w.Action -eq 'uninst') { return $true }
            if (-not (Invoke-Menu '=1' (T menu.which_runner_remove) '' @('1|GitHub||', '2|GitLab||', '3|Gitea||'))) { continue }
            $w.Sys = $script:MenuKey
        }
        $w.Plat = @{ '1' = 'github'; '2' = 'gitlab'; '3' = 'gitea' }[$w.Sys]
        $w.Script = @{ '1' = 'GitHub-Runner.ps1'; '2' = 'GitLab-Runner.ps1'; '3' = 'Gitea-Runner.ps1' }[$w.Sys]
        return $true
    }
}

function Read-AccountPassword([string]$User) {
    $script:PwTries = 0
    Reset-Form
    Add-FormField secret "$(T menu.account_password) $User" '' -Required -Hint (T menu.needed_by_runner_service)
    $script:PwUser = $User
    $script:FormCheck = {
        $pw = [string]$script:Fields[0].Value
        if (Invoke-TuiBusy (T menu.checking_password) { Test-WindowsLogon $script:PwUser $pw }) { return $true }
        $script:PwTries++; $script:Fields[0].Value = ''; $script:Fields[0].Pos = 0
        if ($script:PwTries -ge 3) { Stop-Tui; throw (T menu.could_not_log_as "$($script:PwUser)") }
        $script:FormErr = T menu.could_not_log_as_2 "$($script:PwUser)" "$($script:PwTries)"
        $script:FormFocus = 0
        return $false
    }
    if (-not (Invoke-Form '=2' (T menu.account_password))) { return $false }
    $env:RUNNER_SERVICE_PASSWORD = [string](Get-FieldValue 0); $script:W.PwState = 'verified'
    if (-not $script:Tui) { Write-Step (T menu.login_as_verified "$User") }
    return $true
}
function Read-NewUser {
    $w = $script:W
    Reset-Form
    Add-FormField text (T menu.new_user_name) $(if ($w.NewName) { $w.NewName } else { 'runner' }) -Required -Hint (T menu.latin_letters_digits_up)
    Add-FormField secret (T menu.password) '' -Required
    Add-FormField secret (T menu.repeat_password) '' -Required
    Add-FormField bool (T menu.administrator_administrators) ([bool]$w.NewAdmin)
    Add-FormField bool (T menu.docker_users_group) $(if ($null -eq $w.NewDocker) { $true } else { [bool]$w.NewDocker }) -Hint (T menu.work_with_docker_desktop)
    $script:FormCheck = {
        $n = [string]$script:Fields[0].Value
        if ($n -notmatch '^[A-Za-z0-9_.-]{1,20}$') { $script:FormErr = T menu.allowed_latin_letters_digits; $script:FormFocus = 0; return $false }
        if (Get-LocalUser -Name $n -ErrorAction SilentlyContinue) { $script:FormErr = T menu.user_already_exists_choose "$n"; $script:FormFocus = 0; return $false }
        if ([string]$script:Fields[1].Value -cne [string]$script:Fields[2].Value) { $script:FormErr = T menu.passwords_do_not_match; $script:Fields[2].Value = ''; $script:Fields[2].Pos = 0; $script:FormFocus = 2; return $false }
        return $true
    }
    if (-not (Invoke-Form '=2' (T menu.new_user_rights))) { return $false }
    $w.NewName = [string](Get-FieldValue 0); $w.NewPassword = [string](Get-FieldValue 1)
    $w.NewAdmin = [bool](Get-FieldValue 3); $w.NewDocker = [bool](Get-FieldValue 4)
    return $true
}
function Select-ExistingUser {
    $names = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.Enabled } | ForEach-Object -Process { $_.Name })
    if ($script:Tui) {
        $items = @(for ($i = 0; $i -lt $names.Count; $i++) { "$($i + 1)|$($names[$i])||" }) + @("m|$(T menu.enter_name_manually_domain)$($script:Sym.Ell)||")
        if (-not (Invoke-Menu '2' (T menu.existing_users) '1' $items)) { return $null }
        if ($script:MenuKey -ne 'm') { return $names[[int]$script:MenuKey - 1] }
        Reset-Form; Add-FormField text (T menu.user) '' -Required
        if (-not (Invoke-Form '2' (T menu.user_name))) { return $null }
        return [string](Get-FieldValue 0)
    }
    if ($names.Count) {
        Write-Host -Object ''; Write-Host -Object (T menu.existing_users_2) -ForegroundColor White
        for ($i = 0; $i -lt $names.Count; $i++) { Write-Host -Object ("  {0,2}) {1}" -f ($i + 1), $names[$i]) }
        Write-Hint (T menu.number_from_list_or_2)
    }
    $u = Read-Value (T menu.user) $(if ($names.Count) { $names[0] } else { '' }) -Required
    if ($u -match '^\d+$' -and [int]$u -ge 1 -and [int]$u -le $names.Count) { $u = $names[[int]$u - 1] }
    return $u
}
function Step-User([hashtable]$p) {
    $w = $script:W
    $cur = "$env:USERDOMAIN\$env:USERNAME"
    $svcName = $(if ($w.Sys -eq '3') { T menu.network_service_with_task } else { "NT SERVICE\<$(T menu.runner_service)>" })
    :userLoop while ($true) {
        $w.UserKind = 'virtual'; $p.RunAs = 'Virtual'; $p.Remove('ServiceUser')
        Remove-Item -Path Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue
        $script:UiInfo.Add((T menu.service_account_has_no))
        $ok = Invoke-Menu '=2' (T menu.user_service_account_runner) '1' @(
            "1|$(T menu.service_account): $svcName|$(T menu.default_no_password_no)|",
            "2|$(T menu.current_user): $cur|$(T menu.not_recommended_jobs_see)|",
            "3|$(T menu.choose_existing_local_user)||",
            "4|$(T menu.create_new_user_with)||$(if ($w.Action -ne 'install') { "off:$(T menu.off_install_only)" })",
            "5|$(T menu.system_account): NT AUTHORITY\SYSTEM|$(T menu.full_access_host_not)|")
        if (-not $ok) { return $false }
        switch ($script:MenuKey) {
            '1' { return $true }
            '2' { $w.UserKind = 'current'; $p.RunAs = 'User'; $p.ServiceUser = $cur }
            '3' {
                $u = Select-ExistingUser
                if (-not $u) { continue userLoop }
                if ($u -notmatch '\\') { $u = "$env:COMPUTERNAME\$u" }
                $w.UserKind = 'existing'; $p.RunAs = 'User'; $p.ServiceUser = $u
            }
            '4' {
                if (-not (Read-NewUser)) { continue userLoop }
                $w.UserKind = 'new'; $p.RunAs = 'User'; $p.ServiceUser = "$env:COMPUTERNAME\$($w.NewName)"
                return $true
            }
            '5' {
                if ($w.Action -eq 'install' -and -not (Invoke-Confirm (T menu.runner_as_system) (T menu.nt_authority_system_has) $false)) { continue userLoop }
                $w.UserKind = 'system'; $p.RunAs = 'System'; return $true
            }
        }
        if ($w.Action -eq 'install' -and $w.UserKind -in 'current', 'existing') { if (-not (Read-AccountPassword $p.ServiceUser)) { continue userLoop } }
        return $true
    }
}
function Get-RunAsText([hashtable]$p) {
    if (-not $p) { return '' }
    switch ([string]$p.RunAs) {
        'System' { return 'NT AUTHORITY\SYSTEM' }
        'User' { return [string]$p.ServiceUser }
        default { return $(if ($p.Mode -eq 'Docker') { 'NT AUTHORITY\SYSTEM' } else { T menu.service_account_nt_service }) }
    }
}

function Confirm-DockerReady([hashtable]$r) {
    $want = $r.ContainerOs.ToLower()
    $ds = Get-DockerState
    if ($ds -eq 'missing') {
        if (Invoke-Confirm (T menu.docker_not_installed) (T menu.docker_not_installed_install) $true) {
            $code = 'if (-not (Install-DockerDesktop)) { throw (T menu.helper_docker_not_installed) }'
            if (-not (Test-WslInstalled) -and (Invoke-Confirm 'WSL' (T menu.wsl_not_installed_docker) $true)) { $code = "[void](Install-Wsl)`n$code" }
            if (Invoke-HelperTask (T menu.installing_docker_desktop) $code { Install-DockerDesktop }) {
                Show-Note 'Docker Desktop' @((T menu.after_installing_reboot_start))
            } else { Show-Note 'Docker Desktop' @($(T common.docker_install_hint)) }
        } else { Show-Note 'Docker Desktop' @($(T common.docker_install_hint)) }
    } elseif ($ds -eq 'stopped') {
        if (Invoke-Confirm (T menu.docker_not_running) (T menu.docker_installed_but_not) $true) {
            if (Invoke-HelperTask (T menu.starting_docker_desktop) 'if (-not (Start-DockerDesktop)) { throw (T menu.helper_docker_not_started) }' { Start-DockerDesktop }) { $ds = 'ok' }
            else { Show-Note 'Docker Desktop' @((T menu.daemon_did_not_come)) }
        }
    }
    if ($ds -eq 'ok' -and (Get-DockerOs) -ne $want) {
        $os = Get-DockerOs
        if (Invoke-Confirm (T menu.container_mode) (T menu.docker_containers_mode_but "$os" "$want") $true) {
            if (-not (Invoke-HelperTask (T menu.switching_docker_mode) "if (-not (Switch-DockerOs '$want')) { throw (T menu.helper_docker_not_switched) }" { Switch-DockerOs $want })) {
                $ds = 'wrongos'; Show-Note 'Docker Desktop' @((T menu.failed_docker_desktop_tray "$($r.ContainerOs)"))
            }
        } else { $ds = 'wrongos'; Show-Note 'Docker Desktop' @((T menu.docker_desktop_tray_choose "$($r.ContainerOs)")) }
    }
    if ($ds -ne 'ok') {
        if (Invoke-Confirm (T menu.docker_unavailable) (T menu.docker_not_available_yet) $true) { $r.Mode = 'Native'; $r.Remove('ContainerOs') }
        else { Show-Note 'Docker' @((T menu.continuing_docker_mode_runner)) }
    }
}

function Step-Place {
    $w = $script:W; $r = @{}
    $s = 0; if ($w.Action -ne 'install') { $s = 1; if (-not $script:Tui) { Show-Header 2 (T menu.user_directory) } }
    while ($true) {
        switch ($s) {
            0 {
                $def = '1'; if ($w.Place -and $w.Place.Mode -eq 'Docker') { $def = $(if ($w.Place.ContainerOs -eq 'Windows') { '3' } else { '2' }) }
                if (-not (Invoke-Menu '2' (T menu.install_mode) $def @(
                        "1|$(T menu.native_service_scheduled_task_2)||",
                        "2|$(T menu.docker_container_linux_runner)|$(T menu.linux_container)|",
                        "3|$(T menu.docker_container_windows_runner)|$(T menu.windows_container)|"))) { return $false }
                $r = @{}
                if ($script:MenuKey -in '2', '3') { $r.Mode = 'Docker'; $r.ContainerOs = $(if ($script:MenuKey -eq '3') { 'Windows' } else { 'Linux' }); Confirm-DockerReady $r } else { $r.Mode = 'Native' }
                if ($w.Repo -and $w.Action -eq 'install' -and -not (Show-RepoConfirm $r)) {
                    if (-not (Step-Repo)) { return $false }
                    continue
                }
                $s = 1
            }
            1 {
                if ($r.Mode -ne 'Docker') {
                    if (-not (Step-User $r)) { if ($w.Action -eq 'install') { $s = 0; continue } else { return $false } }
                } else {
                    $w.UserKind = 'docker'; $r.Remove('RunAs'); $r.Remove('ServiceUser')
                    if (-not $script:Tui) { Write-Hint (T menu.docker_mode_no_separate) }
                }
                $s = 2
            }
            2 {
                $profile_ = if ($r.ServiceUser -and $r.RunAs -eq 'User') { Get-AccountHome $r.ServiceUser } else { $env:USERPROFILE }
                $sub = Get-DockerSubText $r
                if ($w.Action -eq 'install' -and -not $w.DirChosen) {
                    $w.DirChosen = $true; $r.Remove('Dir'); $r.Remove('Folder'); $w.DirDesc = "$(Get-MenuSlotDesc $profile_ $profile_)$sub"
                    $w.Place = $r; return $true
                }
                $script:UiInfo.Add((T menu.docker_mode_files_are_2))
                if (-not (Invoke-Menu '=2' (T menu.runner_directory) $(if ($r.Dir) { '2' } else { '1' }) @(
                        "1|$(Get-MenuSlotDesc $profile_ $profile_)$sub|$(T menu.first_free_folder)|",
                        "2|$(T menu.custom_path)||"))) {
                    if ($r.Mode -eq 'Docker') { $s = 0 } else { $s = 1 }; continue
                }
                $r.Remove('Folder'); $r.Remove('Dir'); $w.DirDesc = "$(Get-MenuSlotDesc $profile_ $profile_)$sub"
                if ($script:MenuKey -eq '2') {
                    Reset-Form; Add-FormField text (T menu.full_path) '' -Required
                    if (-not (Invoke-Form '=2' (T menu.runner_directory))) { continue }
                    $r.Dir = [string](Get-FieldValue 0); $w.DirDesc = $r.Dir
                }
                $w.Place = $r
                return $true
            }
        }
    }
}

function Get-EphHint { T menu.one_job_per_registration_2 }
function Test-RegRepoRow([int]$i) {
    $tok = Get-RunnerTypeToken -Type (Get-RunnerTypeKey -Label ([string]$script:Fields[0].Value))
    switch ($i) {
        2 { return $false }
        3 { return ($tok -eq 'runner') }
        4 { return ($tok -eq 'pat') }
        5 { return $script:RegLin }
        default { return $true }
    }
}
function Step-RegisterRepo {
    $w = $script:W; $rp = $w.Repo; $old = $w.Reg; if (-not $old) { $old = @{} }
    $docker = ($w.Place.Mode -eq 'Docker')
    $lin = $docker -and ($w.Place.ContainerOs -ne 'Windows')
    $script:RegLin = $lin
    $tokHint = T menu.input_hidden_token_goes_2
    $sockHint = T menu.needed_docker_jobs_workflows
    $org = ($rp.Kind -eq 'org'); $script:RegOrg = $org
    if ($org) {
        $patGh = T menu.classic_admin_org_fine
        $patGl = T menu.create_runner_scope_owner
        $patGt = T menu.write_organization_scope_you
    } else {
        $patGh = T menu.fine_grained_this_repository
        $patGl = T menu.create_runner_scope_maintainer
        $patGt = T menu.write_repository_scope_you
    }
    Reset-Form
    switch ($w.Sys) {
        '1' {
            $ghn = ''; if (Invoke-TuiBusy (T menu.checking_gh_login) { Test-GhLoggedIn $rp.Server }) { $ghn = ' ' + (T menu.gh_logged_now_you) }
            Add-FormField choice (T menu.runner_type) (Get-RunnerTypeLabel -Type ([string]$w.RegType)) -Options (Get-RunnerTypeOptions) -Hint (T menu.runner_type_hint "$(Get-TokenName -Kind Runner)" "$(Get-TokenName -Kind Pat)")
            Add-FormField text (T menu.labels_comma_separated) ([string]$old.Labels) -Hint (T menu.optional_self_hosted_os)
            Add-FormField text (T menu.runner_group) ([string]$old.Group) -Hint (T menu.optional_organization_only_group)
            Add-FormField secret (Get-TokenName -Kind Runner) ([string]$env:RUNNER_TOKEN) -Required -Hint ((T menu.runner_token_where_github) + ' ' + $tokHint)
            Add-FormField secret (Get-TokenName -Kind Pat) ([string]$env:RUNNER_API_TOKEN) -Hint ($patGh + ' ' + $(if ($org) { T menu.pat_or_gh_login_org } else { T menu.pat_or_gh_login }) + $ghn + ' ' + $tokHint)
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) Test-RegRepoRow $i }
        }
        '2' {
            $script:UiInfo.Add($(if ($org) { T menu.group_needs_pat } else { T menu.two_ways_fill_one }))
            $opts = if ($docker -and -not $lin) { 'shell' } elseif ($docker) { 'shell/docker' } else { 'shell/docker-windows' }
            $ex = $(if ($old.Executor -and ($opts.Split('/') -contains $old.Executor)) { $old.Executor } else { 'shell' })
            Add-FormField secret (Get-TokenField -Kind Auto) ([string]$env:RUNNER_API_TOKEN) -Hint ($patGl + ' ' + $tokHint)
            Add-FormField secret ((Get-TokenField -Kind Manual) + ' (glrt-...)') ([string]$env:RUNNER_TOKEN) -Hint (T menu.only_without_personal_access_2)
            Add-FormField choice 'Executor' $ex -Options $opts -Hint (T menu.shell_jobs_run_directly)
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint (T menu.docker_executor_container_needs)
            $script:FormShow = { param($i) if ($i -eq 2) { return ($script:Fields[2].Options.Contains('/')) }; if ($i -eq 3) { return ($script:RegLin -and $script:Fields[2].Value -eq 'docker') }; return $true }
        }
        '3' {
            $lab = $(if ($null -ne $old.Labels) { $old.Labels } else { '' })
            Add-FormField choice (T menu.runner_type) (Get-RunnerTypeLabel -Type ([string]$w.RegType)) -Options (Get-RunnerTypeOptions) -Hint (T menu.runner_type_hint "$(Get-TokenName -Kind Runner)" "$(Get-TokenName -Kind Pat)")
            Add-FormField text (T menu.labels) $lab -Hint (T menu.required_labels_are_added)
            Add-FormField text (T menu.runner_group) ''
            Add-FormField secret (Get-TokenName -Kind Runner) ([string]$env:RUNNER_TOKEN) -Required -Hint ((T menu.runner_token_where_gitea) + ' ' + $tokHint)
            Add-FormField secret (Get-TokenName -Kind Pat) ([string]$env:RUNNER_API_TOKEN) -Required -Hint ($patGt + ' ' + $tokHint)
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) Test-RegRepoRow $i }
        }
    }
    $script:RegRepo = $rp; $script:RegSys = $w.Sys
    $script:FormCheck = {
        $rp = $script:RegRepo
        $tok = 'runner'; $focus = 0
        if ($script:RegSys -eq '2') {
            $env:RUNNER_API_TOKEN = [string]$script:Fields[0].Value
            $env:RUNNER_TOKEN = [string]$script:Fields[1].Value
        }
        else {
            $tok = Get-RunnerTypeToken -Type (Get-RunnerTypeKey -Label ([string]$script:Fields[0].Value))
            if ($tok -eq 'pat') { $env:RUNNER_API_TOKEN = [string]$script:Fields[4].Value; $focus = 4 } else { $env:RUNNER_TOKEN = [string]$script:Fields[3].Value; $focus = 3 }
        }
        $busy = $(if ($rp.Kind -eq 'org') { T menu.checking_organization_access } else { T menu.checking_repository_access })
        $script:ForgeKind = $rp.Kind
        try {
            if ($script:RegSys -ne '2' -and $tok -eq 'runner' -and -not $env:RUNNER_TOKEN) {
                $script:FormErr = T menu.type_needs_token "$(Get-TokenName -Kind Runner)"; $script:FormFocus = $focus; return $false
            }
            $kind = Invoke-TuiBusy $busy { Get-ForgeAuthKind $rp.Plat $rp.Server }
            if ($tok -eq 'pat' -and $kind -eq 'reg') { $kind = '' }
            if (-not $kind) {
                $script:FormErr = $(if ($tok -eq 'pat' -and $rp.Kind -eq 'org' -and $script:RegSys -eq '1') { T menu.org_needs_pat_gh "$(Get-TokenName -Kind Pat)" }
                    elseif ($tok -eq 'pat' -and $rp.Kind -eq 'org') { T menu.org_needs_pat "$(Get-TokenName -Kind Pat)" }
                    elseif ($tok -eq 'pat' -and $script:RegSys -eq '1') { T menu.auto_type_needs_pat_gh "$(Get-TokenName -Kind Pat)" }
                    elseif ($tok -eq 'pat') { T menu.type_needs_token "$(Get-TokenName -Kind Pat)" }
                    elseif ($script:RegSys -eq '1') { T menu.gh_login_gh_auth "$(Get-TokenName -Kind Pat)" "$(Get-TokenName -Kind Runner)" }
                    else { T menu.or_needed "$(Get-TokenName -Kind Pat)" "$(Get-TokenName -Kind Runner)" })
                $script:FormFocus = $focus; return $false
            }
            if ($kind -ne 'reg') { $e = Invoke-TuiBusy $busy { Test-ForgeAccess $rp.Plat $rp.Server $rp.Path }; if ($e) { $script:FormErr = $e; $script:FormFocus = $focus; return $false } }
            return $true
        } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN, Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue }
    }
    if (-not (Invoke-Form '4' "$(if ($org) { T menu.organization_access } else { T menu.repository_access }) / $($rp.Path)")) { return $false }
    Remove-Item -Path Env:\RUNNER_API_TOKEN, Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    $p = @{ Repo = $rp.Url }
    switch ($w.Sys) {
        '2' {
            if (Get-FieldValue 0) { $env:RUNNER_API_TOKEN = [string](Get-FieldValue 0) }
            if (Get-FieldValue 1) { $env:RUNNER_TOKEN = [string](Get-FieldValue 1) }
            $p.Executor = [string](Get-FieldValue 2)
            if ($lin -and $p.Executor -eq 'docker' -and (Get-FieldValue 3)) { $p.DockerSocket = $true }
        }
        default {
            $type = Get-RunnerTypeKey -Label ([string](Get-FieldValue 0))
            if ((Get-RunnerTypeToken -Type $type) -eq 'pat') { if (Get-FieldValue 4) { $env:RUNNER_API_TOKEN = [string](Get-FieldValue 4) } }
            else { $env:RUNNER_TOKEN = [string](Get-FieldValue 3) }
            $w.RegType = $type
            if (Get-FieldValue 1) { $p.Labels = [string](Get-FieldValue 1) }
            if ($type -eq 'auto') { $p.Ephemeral = $true }
            if ($type -eq 'once') { $p.Once = $true }
            if ($lin -and (Get-FieldValue 5)) { $p.DockerSocket = $true }
            if ($w.Sys -eq '1' -and $org -and $w.RepoGroup) { $p.Group = [string]$w.RepoGroup }
        }
    }
    Set-MenuRunnerNumber $(if ($p.ContainsKey('Group')) { $p.Group } else { '' })
    $p.Name = $w.RunName; $p.Number = $w.RunNum
    $w.Reg = $p; $w.RegUrl = $rp.Url
    return $true
}
function Step-Register {
    if ($script:W.Repo) { return (Step-RegisterRepo) }
    Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue
    $w = $script:W; $old = $w.Reg; if (-not $old) { $old = @{} }
    $docker = ($w.Place.Mode -eq 'Docker')
    $lin = $docker -and ($w.Place.ContainerOs -ne 'Windows')
    $script:RegLin = $lin
    $tokHint = T menu.input_hidden_token_passed_3
    $sockHint = T menu.needed_docker_jobs_workflows
    $name = $(if ($old.Name) { $old.Name } else { $env:COMPUTERNAME })
    Reset-Form
    switch ($w.Sys) {
        '1' {
            $script:UiInfo.Add((T menu.token_settings_actions_runners))
            Add-FormField text (T menu.repository_or_organization_url) ([string]$old.Url) -Required -Hint 'https://github.com/OWNER[/REPO]'
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T menu.runner_name) $name
            Add-FormField text (T menu.labels_comma_separated) ([string]$old.Labels) -Hint (T menu.optional_self_hosted_os)
            Add-FormField bool (T menu.ephemeral_one_off) ([bool]$old.Ephemeral) -Hint ((Get-EphHint) + ' ' + (T menu.re_registration_needs_gh))
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) ($i -ne 5) -or $script:RegLin }
        }
        '2' {
            $script:UiInfo.Add((T menu.token_settings_ci_cd))
            $opts = if ($docker -and -not $lin) { 'shell' } elseif ($docker) { 'shell/docker' } else { 'shell/docker-windows' }
            $ex = $(if ($old.Executor -and ($opts.Split('/') -contains $old.Executor)) { $old.Executor } else { 'shell' })
            Add-FormField text 'URL GitLab' $(if ($old.Url) { $old.Url } else { 'https://gitlab.com' })
            Add-FormField secret ((Get-TokenField -Kind Manual) + ' (glrt-...)') ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T menu.runner_name) $name
            Add-FormField choice 'Executor' $ex -Options $opts -Hint (T menu.shell_jobs_run_directly_2)
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint (T menu.docker_executor_container_needs)
            $script:FormShow = { param($i) if ($i -eq 3) { return ($script:Fields[3].Options.Contains('/')) }; if ($i -eq 4) { return ($script:RegLin -and $script:Fields[3].Value -eq 'docker') }; return $true }
        }
        '3' {
            $script:UiInfo.Add((T menu.token_settings_actions_runners_2))
            Add-FormField text 'URL Gitea/Forgejo' ([string]$old.Url) -Required
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T menu.runner_name) $name
            $lab = $(if ($null -ne $old.Labels) { $old.Labels } else { '' })
            Add-FormField text (T menu.labels) $lab -Hint (T menu.required_labels_are_added)
            Add-FormField bool (T menu.ephemeral_one_off) ([bool]$old.Ephemeral) -Hint (Get-EphHint)
            Add-FormField bool (T menu.pass_docker_sock) ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) ($i -ne 5) -or $script:RegLin }
        }
    }
    if (-not (Invoke-Form '4' (T menu.runner_registration_token))) { return $false }
    $p = @{}
    $p.Url = [string](Get-FieldValue 0); $env:RUNNER_TOKEN = [string](Get-FieldValue 1); $p.Name = [string](Get-FieldValue 2)
    switch ($w.Sys) {
        '1' {
            if (Get-FieldValue 3) { $p.Labels = [string](Get-FieldValue 3) }
            if (Get-FieldValue 4) { $p.Ephemeral = $true }
            if ($lin -and (Get-FieldValue 5)) { $p.DockerSocket = $true }
        }
        '2' {
            $p.Executor = [string](Get-FieldValue 3)
            if ($lin -and $p.Executor -eq 'docker' -and (Get-FieldValue 4)) { $p.DockerSocket = $true }
            if ($p.Executor -like 'docker*' -and -not (Invoke-TuiBusy (T menu.checking_docker) { Test-DockerReady })) {
                Show-Note 'Executor docker' @((T menu.docker_unavailable_not_installed))
            }
        }
        '3' {
            $p.Labels = [string](Get-FieldValue 3)
            if (Get-FieldValue 4) { $p.Ephemeral = $true }
            if ($lin -and (Get-FieldValue 5)) { $p.DockerSocket = $true }
        }
    }
    $w.Reg = $p
    return $true
}
function Read-RemoveToken([string]$Title) {
    Reset-Form
    $script:UiInfo.Add((T menu.remove_token_settings_actions))
    Add-FormField secret (T menu.github_remove_token) '' -Required -Hint (T menu.input_hidden_3)
    if (-not (Invoke-Form '3' $Title)) { return $null }
    return [string](Get-FieldValue 0)
}
function Step-RemoveToken {
    if ($script:W.Sys -ne '1') { return $true }
    $t = Read-RemoveToken (T menu.removal_token)
    if (-not $t) { return $false }
    $env:RUNNER_TOKEN = $t
    return $true
}

function Get-SummaryRows {
    $w = $script:W; $names = @{ '1' = 'GitHub Actions'; '2' = 'GitLab Runner'; '3' = 'Gitea / Forgejo' }
    if ($w.Action -in 'install', 'prepare') { Sync-ScopeArgs }
    $rows = New-Object -TypeName System.Collections.Generic.List[object]
    switch ($w.Action) {
        'prepare' { $rows.Add(@((T menu.action), (T menu.environment_preparation))); $rows.Add(@((T menu.tools), (Get-ToolsSummary))) }
        'uninst' {
            $r = $w.RemSel
            $rows.Add(@((T menu.action), "$(T menu.remove_runner) $($r.Platform) ($($r.Mode))"))
            $rows.Add(@((T menu.user), $(if ($r.User) { $r.User } else { 'LocalSystem' })))
            $rows.Add(@((T menu.directory), "$($r.Dir) $(if ($w.RemArgs.KeepDir) { T menu.keep } else { T menu.delete })"))
            if ($r.Platform -eq 'github') { $rows.Add(@((T menu.token), $(if ($w.RemArgs.Local) { T menu.none_remove_this_machine } else { T menu.entered_hidden }))) }
        }
        'purge' {
            $rows.Add(@((T menu.action), (T menu.remove_runner_environment)))
            $rows.Add(@((T menu.packages), $(if ($w.PurgeArgs.KeepPackages) { T menu.keep_2 } else { T menu.remove_only_those_runner })))
            foreach ($l in $w.PurgePlan) { $rows.Add(@('', $l)) }
        }
        'remove' {
            $rows.Add(@((T menu.action), "$(T menu.remove_runner) $($names[$w.Sys])"))
            $rows.Add(@((T menu.user), (Get-RunAsText $w.Place)))
            $rows.Add(@((T menu.directory), $w.DirDesc))
            if ($w.Sys -eq '1') { $rows.Add(@((T menu.token), (T menu.entered_chars_hidden "$($env:RUNNER_TOKEN.Length)"))) }
        }
        'install' {
            $kind = switch ($w.UserKind) { 'virtual' { T menu.service_no_password_no } 'docker' { T menu.docker_mode_task_as } 'system' { T menu.system_full_access_host } 'current' { T menu.current_login_verified_not } 'existing' { T menu.existing_login_verified }
                'new' { "$(T menu.will_created); Administrators: $(if ($w.NewAdmin) { T menu.yes } else { T menu.no }); docker-users: $(if ($w.NewDocker) { T menu.yes } else { T menu.no })" } }
            $rows.Add(@((T menu.platform), $names[$w.Sys]))
            $rows.Add(@((T menu.mode), $(if ($w.Place.Mode -eq 'Docker') { "Docker ($(if ($w.Place.ContainerOs -eq 'Windows') { 'windows-runner' } else { 'linux-runner' }))" } else { T menu.native_service })))
            $rows.Add(@((T menu.user), "$(Get-RunAsText $w.Place)  ($kind)"))
            $rows.Add(@((T menu.directory), $w.DirDesc)); $rows.Add(@((T menu.tools), (Get-ToolsSummary)))
            $rows.Add(@('URL', $w.Repo.Url)); $rows.Add(@((T menu.token), (T menu.after_environment_prepared_token)))
            $rows.Add(@((T menu.runner_name), $w.RunName))
            $rows.Add(@((T menu.registration), "$(Get-RepoTargetDesc $w.Repo) ($($w.Repo.Server))"))
            $os = Get-LabelOs -Mode $w.Place.Mode -ContainerOs ([string]$w.Place.ContainerOs)
            $rows.Add(@((Get-LabelsTitle -Forge $w.Plat), "$(Get-RunnerLabels -Forge $w.Plat -Os $os -Mode $w.Place.Mode -User '') $(T menu.your_own_after_environment)"))
        }
    }
    $ids = @(Get-MenuLicenses)
    for ($i = 0; $i -lt $ids.Count; $i++) {
        $li = Get-LicInfo $ids[$i]
        $rows.Add(@($(if ($i -eq 0) { "$($script:Sym.Lic) $(T menu.licenses)" } else { '' }), "$($li.Vendor) - $(Get-LicTerms $li)"))
    }
    if ($ids.Count) { $rows.Add(@('', $(if ($script:LicAutoMenu) { T menu.accepted_automatically_enabled_below } else { T menu.consent_asked_at_each }))) }
    if ($w.Action -in 'install', 'prepare') {
        $rows.Add(@((T menu.scope), $(if ($script:ScopeArgs.Scope -eq 'User') { "$(T menu.user_only) $($script:ScopeArgs.ScopeUser)" } else { T menu.all_users_2 })))
        if ($script:ScopeArgs.Scope -eq 'User') { $rows.Add(@('', "! $(T menu.winget_choco_packages_windows)")) }
        $act = @(Get-ActNeeded $script:EnvArgs)
        for ($i = 0; $i -lt $act.Count; $i++) {
            $t = Get-ActText ($script:ActDb | Where-Object -FilterScript { $_.Id -eq $act[$i] } | Select-Object -First 1)
            $rows.Add(@($(if ($i -eq 0) { "! $(T menu.needed_from_you)" } else { '' }), $t))
        }
        $rows.Add(@((T menu.disk_space), (Invoke-TuiBusy (T menu.estimating_disk_space) { Get-SpaceDesc })))
    }
    return $rows
}
$script:LicAutoMenu = $false
function Get-MenuLicenses {
    $w = $script:W
    if ($w.Action -notin 'install', 'prepare') { return @() }
    $extra = @('@winget')
    if ($w.Action -eq 'install' -and (($w.Place.Mode -eq 'Docker' -and $w.Place.ContainerOs -eq 'Windows') -or $w.Reg.Executor -eq 'docker-windows')) { $extra += '@wincontainer' }
    return @(Get-LicNeeded $script:EnvArgs $extra)
}
function Invoke-PgAsk([string]$Id) {
    $li = Get-LicInfo $Id
    $script:TuiTitle = "$($script:Sym.Lic) $(T menu.license_agreement)"; $script:TuiInfo.Clear()
    Add-TuiInfo (T menu.this_step_needs_your) 'D'
    $script:TuiInfo.Add('')
    Add-TuiInfo "$($li.Vendor) - $(Get-LicTerms $li)" 'W'
    if ($li.Url) { Add-TuiInfo $li.Url 'C' }
    $n = Get-LicNote $li; if ($n) { Add-TuiInfo $n 'D' }
    $script:TuiFoot = T menu.v_move_enter_answer
    $ok = Show-TuiMenu 'n' @("y|$(T menu.accept_terms)||", "n|$(T menu.decline_component_skipped)||")
    $script:TuiInfo.Clear()
    if ($ok -and $script:MenuKey -eq 'y') { return 'y' }
    return 'n'
}
function Step-Summary {
    $w = $script:W
    $rows = Get-SummaryRows
    $items = @(
        "r|> $(T menu.run)||",
        "1|$(T menu.start_over)||",
        "2|$(T menu.change_user_directory)||$(if ($w.Action -in 'prepare', 'uninst', 'purge') { "off:$(T menu.off_not_this_mode)" })",
        "3|$(T menu.change_tools)||$(if ($w.Action -in 'remove', 'uninst', 'purge') { "off:$(T menu.off_not_this_mode)" })",
        "4|$(T menu.change_token_registration)||$(if ($w.Action -eq 'remove' -and $w.Sys -ne '1') { "off:$(T menu.off_github_only)" } elseif ($w.Action -ne 'remove') { "off:$(T menu.off_not_this_mode)" })",
        "l|$(if ($script:LicAutoMenu) { '[x]' } else { '[ ]' }) $(T menu.automatically_accept_license_terms)||$(if ($w.Action -in 'remove', 'uninst', 'purge') { "off:$(T menu.off_not_this_mode)" })",
        "0|$(T menu.cancel)||")
    if ($script:Tui) {
        $script:TuiInfo.Clear()
        foreach ($r in $rows) { $script:TuiInfo.Add((Cl 'D' (Get-Fit $r[0] 14)) + ' ' + (Get-Fit ([string]$r[1]) ($script:IW - 15)).TrimEnd()) }
        $script:TuiStep = 5; $script:TuiTitle = T menu.review_settings
        $script:TuiFoot = T menu.v_move_enter_select
        $ok = Show-TuiMenu 'r' $items
        $script:TuiInfo.Clear()
        if (-not $ok) { $script:SumChoice = 'back'; return }
        $c = $script:MenuKey
    } else {
        Show-Header 5 (T menu.review_settings)
        foreach ($r in $rows) { Write-Row $r[0] ([string]$r[1]) }
        Write-Host -Object ''; Write-Rule
        Write-PlainMenu 'r' $items
        Read-PlainMenu
        $c = $script:MenuKey
    }
    $script:SumChoice = switch ($c) {
        'r' { 'run' } '0' { 'cancel' } '1' { 'restart' }
        { $_ -in 'l', 'L', 'д', 'Д' } { if ($w.Action -notin 'remove', 'uninst', 'purge') { $script:LicAutoMenu = -not $script:LicAutoMenu }; 'stay' }
        '2' { if ($w.Action -notin 'prepare', 'uninst', 'purge') { 'place' } else { 'stay' } }
        '3' { if ($w.Action -notin 'remove', 'uninst', 'purge') { 'tools' } else { 'stay' } }
        '4' { if ($w.Action -eq 'remove' -and $w.Sys -eq '1') { 'remtoken' } else { 'stay' } }
        default { 'stay' }
    }
}

function Invoke-WslSetup {
    if (-not $script:Tui) { Show-Header 0 (T menu.runner_inside_wsl) }
    $after = T menu.after_rebooting_first_ubuntu
    if (-not (Test-WslInstalled)) {
        if (Invoke-Confirm (T menu.wsl_not_installed) (T menu.wsl_not_installed_install) $true) {
            [void](Invoke-HelperTask (T menu.installing_wsl) "if (-not (Install-Wsl)) { throw (T menu.helper_wsl_not_installed) }`nif (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) { [void](Install-WslDistro -Name 'Ubuntu') }" { if ((Install-Wsl) -and (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue)) { [void](Install-WslDistro 'Ubuntu') }; $true })
            Show-Note 'WSL' @($after)
        } else { Show-Note 'WSL' @($(T common.wsl_install_hint)) }
        return
    }
    $distros = @(Invoke-TuiBusy (T menu.looking_wsl_distributions) { Find-WslDistros })
    if (-not $distros.Count) {
        if (Invoke-Confirm (T menu.no_distributions) (T menu.no_wsl_distributions_are) $false) {
            [void](Invoke-HelperTask (T menu.installing_ubuntu) "if (-not (Install-WslDistro 'Ubuntu')) { throw (T menu.helper_ubuntu_not_installed) }" { Install-WslDistro 'Ubuntu' })
            Show-Note 'WSL' @($after)
        } else { Show-Note 'WSL' @((T menu.manually_wsl_install_distribution)) }
        return
    }
    $script:UiInfo.Add((T menu.if_systemd_disabled_distribution))
    $items = @(for ($i = 0; $i -lt $distros.Count; $i++) { "$($i + 1)|$($distros[$i])||" })
    if (-not (Invoke-Menu '1' (T menu.wsl_distributions) '1' $items)) { return }
    $d = $distros[[int]$script:MenuKey - 1]
    $probe = Invoke-TuiBusy (T menu.preparing_linux_menu_wsl) { Test-WslDistro $d }
    if (-not $probe.Ok) { Stop-Tui; throw (Format-WslDistroError $d $distros $probe.Text) }
    $linuxMenu = ([string](Invoke-TuiBusy (T menu.preparing_linux_menu_wsl) { $wp = @(& wsl.exe --distribution $d --user root -- wslpath -a ("$PSScriptRoot\..\menu-linux.sh" -replace '\\', '/')); if ($LASTEXITCODE -eq 0) { $wp -join '' } })).Trim()
    if (-not $linuxMenu) { Stop-Tui; throw (T menu.could_not_get_path) }
    Stop-Tui
    Write-Step (T menu.starting_linux_menu "$d")
    $wslArgs = @(Get-WslMenuArgs $d $script:Lang $linuxMenu)
    & wsl.exe @wslArgs
    $code = $LASTEXITCODE
    if ($code -eq 4) {
        if (Read-YesNo (T menu.restart_wsl_now_wsl) $true) { wsl.exe --shutdown; Write-Step (T menu.wsl_has_been_stopped) }
        return
    }
    if (Read-YesNo (T menu.wsl_stops_when_has "$d")) {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-WindowStyle Hidden -NoProfile -Command `"wsl.exe --distribution '$d' --user root -- sleep infinity`""
        $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName "WSL-keepalive-$d" -Action $act -Trigger $trg -Settings $set -Force | Out-Null
        Write-Step (T menu.task_wsl_keepalive_created "$d")
    }
}

function Invoke-Wizard {
    $script:Go = $false
    $w = $script:W; $st = 'platform'; $edit = $false
    while ($true) {
        switch ($st) {
            'platform' {
                $script:W = @{}; $w = $script:W; $script:EnvArgs = @{}; $edit = $false; $script:Renamed =
                if (-not (Step-Platform)) { $script:Quit = $true; return }
                $script:ScopeArgs = @{}
                switch ($w.Action) { 'wsl' { Invoke-WslSetup; return } 'prepare' { $st = 'tools' } { $_ -in 'uninst', 'purge' } { $st = 'summary' } default { $st = 'place' } }
            }
            'place' {
                if (Step-Place) { $st = $(if ($edit) { 'summary' } elseif ($w.Action -eq 'install') { 'tools' } else { 'remtoken' }) }
                else { $st = $(if ($edit) { 'summary' } else { 'platform' }) }
            }
            'tools' {
                if (Step-Tools) { $st = $(if ($edit -or $w.Action -in 'prepare', 'install') { 'summary' } else { 'register' }) }
                else { $st = $(if ($edit) { 'summary' } elseif ($w.Action -eq 'prepare') { 'platform' } else { 'place' }) }
            }
            'register' { if ((Step-Register) -or $edit) { $st = 'summary' } else { $st = 'tools' } }
            'remtoken' { if ((Step-RemoveToken) -or $edit) { $st = 'summary' } else { $st = 'place' } }
            'summary' {
                Step-Summary
                switch ($script:SumChoice) {
                    'run' { $script:Go = $true; return }
                    { $_ -in 'cancel', 'restart' } { Remove-Item -Path Env:\RUNNER_TOKEN, Env:\RUNNER_API_TOKEN, Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue; $st = 'platform' }
                    'back' { $edit = $true; $st = switch ($w.Action) { 'install' { 'tools' } 'remove' { if ($w.Sys -eq '1') { 'remtoken' } else { 'place' } } { $_ -in 'uninst', 'purge' } { 'platform' } default { 'tools' } } }
                    { $_ -in 'place', 'tools', 'register', 'remtoken' } { $edit = $true; $st = $script:SumChoice }
                }
            }
        }
    }
}

function New-InstallParams {
    $w = $script:W
    $p = @{ Action = 'Install' }
    foreach ($k in $w.Place.Keys) { $p[$k] = $w.Place[$k] }
    if ($w.Repo) { $p.Repo = $w.Repo.Url; $p.Name = $w.RunName; $p.Number = $w.RunNum }
    return $p
}
function Resolve-RunnerConflict([hashtable]$P) {
    $w = $script:W
    while ($true) {
        Assert-Placement $P
        $existing = Find-ExistingRunner $w.Plat $P.Dir $P.Folder $P.ServiceUser
        if (-not $existing) { return @{ Remove = $null; Token = $null } }
        $script:UiInfo.Add((T menu.runner_with_this_name "$existing"))
        if (-not (Invoke-Menu '5' (T menu.this_runner_already_exists) '1' @(
                "1|$(T menu.use_free_folder)||", "2|$(T menu.remove_current_runner_reinstall)||", "0|$(T menu.exit)||"))) { return $null }
        switch ($script:MenuKey) {
            '1' {
                foreach ($k in 'Dir', 'Folder', 'Number') { $P.Remove($k) }
                $script:Renamed = 'auto'
            }
            '2' {
                $rm = @{ Action = 'Remove' }
                foreach ($k in 'Dir', 'Folder', 'ServiceUser', 'RunAs') { if ($P.ContainsKey($k)) { $rm[$k] = $P[$k] } }
                $tok = $null
                if (Test-AutoRemoveToken) { $tok = ''; $rm.Repo = $w.Repo.Url }
                elseif ($w.Sys -eq '1') {
                    $tok = Read-RemoveToken (T menu.remove_token_delete_current)
                    if (-not $tok) { return $null }
                }
                return @{ Remove = $rm; Token = $tok }
            }
            default { return $null }
        }
    }
}
function Complete-RegAfterEnv([hashtable]$P) {
    $w = $script:W
    while (-not (Step-Register)) {
        if (Invoke-Confirm (T menu.stop_runner_setup) (T menu.environment_already_installed_stays) $false) { return $false }
    }
    foreach ($k in $w.Reg.Keys) { $P[$k] = $w.Reg[$k] }
    if ($script:LicAutoMenu) { $P.AcceptLicenses = $true }
    return $true
}
function Get-EnvFailedText([int]$Code) { T menu.environment_preparation_failed_code "$Code" }
function Get-RegCancelText { T menu.runner_setup_stopped_environment }
function Invoke-Plan {
    $w = $script:W
    function Stage([string]$t) { Write-Host -Object ''; Write-Host -Object "-- $t --" -ForegroundColor Green }
    $script:PlanRc = 0; $global:LASTEXITCODE = 0
    if ($w.Action -eq 'prepare') { Stage (T menu.environment_preparation); $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea; $script:PlanRc = [int]$LASTEXITCODE; return }
    if ($w.Action -eq 'uninst') { Stage (T menu.removing_runner); $ua = $w.RemArgs; & "$WinDir\Uninstall.ps1" @ua; $script:PlanRc = [int]$LASTEXITCODE; return }
    if ($w.Action -eq 'purge') { Stage (T menu.removing_runner_environment); $ua = $w.PurgeArgs; & "$WinDir\Uninstall.ps1" @ua; $script:PlanRc = [int]$LASTEXITCODE; return }
    if ($w.Action -eq 'remove') {
        Assert-Placement $w.Place; Stage (T menu.removing_runner)
        $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
        & "$WinDir\$($w.Script)" @rm; $script:PlanRc = [int]$LASTEXITCODE; return
    }
    $p = New-InstallParams
    $pre = Resolve-RunnerConflict $p
    if (-not $pre) { return }
    if (Test-SpaceShort) { Write-Host -Object "[x] $(T menu.not_enough_disk_space)" -ForegroundColor Red; $script:PlanRc = 5; return }
    if ($w.UserKind -eq 'new') {
        Stage (T menu.creating_user_2 "$($w.NewName)")
        $sec = ConvertTo-SecureString -String $w.NewPassword -AsPlainText -Force
        New-RunnerUser $w.NewName $sec $w.NewAdmin $w.NewDocker
        if (-not (Test-WindowsLogon $p.ServiceUser $w.NewPassword)) { throw (T menu.created_user_cannot_log "$($p.ServiceUser)") }
        Write-Step (T menu.login_as_verified "$($p.ServiceUser)")
        $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
    }
    if ($pre.Remove) {
        Stage (T menu.removing_current_runner)
        $saved = $env:RUNNER_TOKEN; $rm = $pre.Remove
        if ($null -ne $pre.Token) { if ($pre.Token) { $env:RUNNER_TOKEN = $pre.Token } else { Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue } }
        try { & "$WinDir\$($w.Script)" @rm } finally { $env:RUNNER_TOKEN = $saved }
    }
    Stage (T menu.step_1_2_environment)
    $global:LASTEXITCODE = 0; $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea
    if ($LASTEXITCODE -eq 5) { Write-Host -Object "[x] $(T menu.not_enough_disk_space)" -ForegroundColor Red; $script:PlanRc = 5; return }
    if ($LASTEXITCODE) { throw (Get-EnvFailedText $LASTEXITCODE) }
    if (-not (Complete-RegAfterEnv $p)) { Write-Warn (Get-RegCancelText); return }
    Stage (T menu.step_2_2_setting)
    $global:LASTEXITCODE = 0; & "$WinDir\$($w.Script)" @p
    $script:PlanRc = [int]$LASTEXITCODE
    if ($script:PlanRc -eq 0) { Stage (T menu.done) }
}

function Test-AutoRemoveToken { $w = $script:W; return ([bool]$w.Repo -and $w.Sys -eq '1' -and ([bool]$env:RUNNER_API_TOKEN -or (Invoke-TuiBusy (T menu.checking_gh_login) { Test-GhLoggedIn $w.Repo.Server }))) }
function Complete-Tui([bool]$Ok, [string]$Message = '') {
    Show-PgFinish $(if ($Ok) { T menu.done } else { T menu.finished_with_error }) $Message (T menu.enter_esc_main_menu)
    $script:SummaryShown = $true
    Stop-Tui
    Write-PgSummary; if ($Message) { Write-Warn $Message }
    if ($Ok) { return 0 } else { return 1 }
}
function Invoke-PlanTui {
    $w = $script:W
    $script:TuiStep = 5
    $ea = $script:EnvArgs
    if ($w.Action -notin 'remove', 'uninst', 'purge' -and $ea.Docker -and -not $ea.Wsl -and -not (Test-WslInstalled)) {
        if (Invoke-Confirm 'WSL' (T menu.wsl_not_installed_docker_2) $true) { $ea.Wsl = $true }
    }
    $runner = "& '$($script:WinDirQ)\$($w.Script)'"
    if ($w.Action -eq 'prepare') {
        Initialize-Pg @((T menu.environment_preparation))
        $ok = Start-PgPhase 0 "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $script:EnvArgs)"
        return (Complete-Tui $ok)
    }
    if ($w.Action -in 'uninst', 'purge') {
        Initialize-Pg @($(if ($w.Action -eq 'uninst') { T menu.removing_runner } else { T menu.removing_runner_environment }))
        $ua = if ($w.Action -eq 'uninst') { $w.RemArgs } else { $w.PurgeArgs }
        $ok = Start-PgPhase 0 "& '$($script:WinDirQ)\Uninstall.ps1' $(ConvertTo-PsArgs $ua)"
        return (Complete-Tui $ok)
    }
    if ($w.Action -eq 'remove') {
        Assert-Placement $w.Place
        Initialize-Pg @((T menu.removing_runner))
        $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
        $ok = Start-PgPhase 0 "$runner $(ConvertTo-PsArgs $rm)"
        return (Complete-Tui $ok)
    }
    $p = New-InstallParams
    $pre = Resolve-RunnerConflict $p
    if (-not $pre) { Stop-Tui; return 0 }
    $titles = @()
    if ($w.UserKind -eq 'new') { $titles += "$(T menu.user) $($w.NewName)" }
    if ($pre.Remove) { $titles += (T menu.removing_current) }
    $titles += (T menu.environment_preparation), (T menu.runner_setup)
    Initialize-Pg $titles
    $ph = 0
    if (Test-SpaceShort) { $null = Complete-Tui $false (T menu.not_enough_disk_space); return 5 }
    if ($w.UserKind -eq 'new') {
        $env:RS_NEW_PW = $w.NewPassword
        $nameQ = $w.NewName -replace "'", "''"; $userQ = $p.ServiceUser -replace "'", "''"
        $code = @"
. '$($script:WinDirQ)\Common.ps1'
`$sec = ConvertTo-SecureString -String `$env:RS_NEW_PW -AsPlainText -Force
New-RunnerUser '$nameQ' `$sec `$$($w.NewAdmin.ToString().ToLower()) `$$($w.NewDocker.ToString().ToLower())
if (-not (Test-WindowsLogon '$userQ' `$env:RS_NEW_PW)) { throw '$(T menu.created_user_cannot_log_2)' }
Write-Step '$(T menu.login_verified)'
"@
        if (-not (Start-PgPhase 0 $code)) { return (Complete-Tui $false (T menu.could_not_create_user_2 "$($w.NewName)")) }
        $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
        $ph++
    }
    if ($pre.Remove) {
        $saved = $env:RUNNER_TOKEN; $ok = $false
        if ($null -ne $pre.Token) { if ($pre.Token) { $env:RUNNER_TOKEN = $pre.Token } else { Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue } }
        try { $ok = Start-PgPhase $ph "$runner $(ConvertTo-PsArgs $pre.Remove)" } finally { $env:RUNNER_TOKEN = $saved }
        if (-not $ok) { return (Complete-Tui $false (T menu.could_not_remove_current)) }
        $ph++
    }
    if (-not (Start-PgPhase $ph "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $script:EnvArgs)")) {
        return (Complete-Tui $false (T menu.environment_preparation_failed_runner))
    }
    $ph++
    if (-not (Complete-RegAfterEnv $p)) { return (Complete-Tui $true (Get-RegCancelText)) }
    $ok = Start-PgPhase $ph "$runner $(ConvertTo-PsArgs $p)"
    return (Complete-Tui $ok)
}

function Read-BackToMenu {
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive) { return $false }
    try { if ([Console]::IsInputRedirected) { return $false } } catch { return $false }
    Write-Host -Object ''
    Write-Host -Object (T menu.enter_or_esc_back) -ForegroundColor Cyan
    while ($true) {
        $k = [Console]::ReadKey($true)
        if ($k.Key -in 'Enter', 'Escape') { return $true }
    }
}

$rc = 0
while ($true) {
    $script:Quit = $false; $script:SummaryShown = $false; $script:SpaceBad = $null; $script:PlanRc = 0
    try {
        Invoke-Wizard
        if ($script:Go) {
            if ($script:LicAutoMenu) { $script:EnvArgs.AcceptLicenses = $true; if ($script:W.Reg) { $script:W.Reg.AcceptLicenses = $true } }
            if ($script:Tui) { $rc = Invoke-PlanTui } else { Invoke-Plan; $rc = $script:PlanRc }
        }
    } catch {
        Stop-PgChild; Stop-Tui
        $rc = 1; $script:SummaryShown = $false
        Write-Host -Object ''
        Write-Host -Object "$(T menu.error): $($_.Exception.Message)" -ForegroundColor Red
        if ($_.InvocationInfo -and $_.InvocationInfo.PositionMessage) { Write-Host -Object $_.InvocationInfo.PositionMessage -ForegroundColor DarkGray }
        if ($_.ScriptStackTrace) { Write-Host -Object $_.ScriptStackTrace -ForegroundColor DarkGray }
    } finally {
        Stop-Tui
        Remove-Item -Path Env:\RUNNER_TOKEN, Env:\RUNNER_API_TOKEN, Env:\RUNNER_SERVICE_PASSWORD, Env:\CI_SERVER_TOKEN, Env:\RS_NEW_PW -ErrorAction SilentlyContinue
    }
    if ($script:Quit) { break }
    if (-not $script:SummaryShown -and -not (Read-BackToMenu)) { break }
    if ($script:Tui) { Start-Tui }
}
exit $rc
