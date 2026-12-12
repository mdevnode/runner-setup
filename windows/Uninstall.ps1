<#
.SYNOPSIS  Удаление того, что поставил runner-setup: всё сразу или раннеры по отдельности.
.DESCRIPTION
  -Action List     установленные раннеры и журналы установки инструментов
  -Action Runner   один раннер: -Target НОМЕР (из List) или каталог; служба/задача/контейнер, регистрация, каталог
                   (-KeepDir — каталог оставить; -Local — без remove-токена только на этой машине)
  -Action Items    что найдено, по пунктам для выбора: КЛЮЧ<TAB>ПОДПИСЬ<TAB>ПОДРОБНО (runner:КАТАЛОГ, tool:ШАГ —
                   инструменты шага Prepare-Env, tool:- — без шага, own — служебные файлы, logs — логи)
  -Action All      всё или только выбранные пункты (-Only КЛЮЧ,КЛЮЧ): раннеры, пакеты winget из журналов, каталоги,
                   переменные окружения и записи PATH, служебные файлы runner-setup (%ProgramData%\runner-setup).
                   Пакет или путь, который записан и за невыбранным шагом, остаётся.
                   -Scope All|User [-ScopeUser ИМЯ] — только инструменты этой области; -KeepPackages, -KeepRunners, -KeepLogs.
  Перед удалением показывается список и спрашивается подтверждение (-Yes — без вопроса). -DryRun — только показать список.
  Регистрация раннера GitHub снимается remove-токеном: RUNNER_TOKEN, RUNNER_API_TOKEN или вход gh; без него — только локально.
  Пакеты удаляются только те, которых не было до установки (winget вернул «установлено», а не «уже было»).
.EXAMPLE   .\Uninstall.ps1 -Action List
.EXAMPLE   .\Uninstall.ps1 -Action Runner -Target 2
.EXAMPLE   .\Uninstall.ps1 -Action All -DryRun
.EXAMPLE   .\Uninstall.ps1 -Action All -Only 'tool:Node','tool:Go' -Yes
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('List','Runner','All','Items')][string]$Action,
    [string[]]$Only = @(),
    [string]$Target = '',
    [ValidateSet('','All','User')][string]$Scope = '',
    [string]$ScopeUser = '',
    [switch]$KeepPackages,
    [switch]$KeepRunners,
    [switch]$KeepLogs,
    [switch]$KeepDir,
    [switch]$Local,
    [switch]$DryRun,
    [switch]$Yes
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
if ($ScopeUser) { $Scope = 'User' }

function Confirm-Removal([string]$Question) {
    if ($Yes) { return $true }
    if ([Console]::IsInputRedirected) { throw (T uninst.no_console_confirm_add) }
    return (Read-Confirm $Question $false)
}
function Remove-OneRunner($R, [bool]$ForceLocal) {
    if ($R.Platform -eq 'unknown') {
        Write-Warn "$(T uninst.runner_platform_unknown_deleting): $($R.Dir)"
        if (-not $KeepDir) { Remove-RunnerDir $R.Dir $true }
        return $true
    }
    $script_ = Join-Path -Path $PSScriptRoot -ChildPath (@{ github = 'GitHub-Runner.ps1'; gitlab = 'GitLab-Runner.ps1'; gitea = 'Gitea-Runner.ps1' }[$R.Platform])
    $p = @{ Action = 'Remove' }
    if ($R.Folder) { $p.Folder = $R.Folder } elseif ($R.CustomDir) { $p.Dir = $R.CustomDir }
    if ($R.User) { $p.ServiceUser = $R.User }
    if (-not $KeepDir) { $p.Purge = $true }
    if ($Local -or $ForceLocal) { $p.Local = $true }
    Write-Step "$(T uninst.removing_runner) $($R.Platform): $($R.Dir)"
    try { & $script_ @p; return $true } catch { Write-Warn "$(T uninst.runner_not_fully_removed): $($R.Dir): $($_.Exception.Message)"; return $false }
}
function Get-Manifests {
    if (-not (Test-Path -LiteralPath $script:RsState)) { return }
    foreach ($f in @(Get-ChildItem -LiteralPath $script:RsState -Filter 'manifest-*.tsv' -File)) {
        if ($Scope -eq 'All' -and $f.Name -ne 'manifest-all.tsv') { continue }
        if ($Scope -eq 'User' -and ($f.Name -notlike 'manifest-user-*' -or ($ScopeUser -and $f.Name -ne "manifest-user-$($ScopeUser.Split('\')[-1]).tsv"))) { continue }
        $f.FullName
    }
}
# Выбран ли пункт (без -Only — выбрано всё); -Only из меню может прийти одной строкой через запятую
$script:OnlySet = @($Only | ForEach-Object -Process { ([string]$_).Split(',') } | Where-Object -FilterScript { $_ })
function Test-Picked([string]$Key) { return (-not $script:OnlySet.Count -or $script:OnlySet -contains $Key) }
# Журналы -> упорядоченный словарь «тип`tполе`tполе» -> @{ T; A; B; Groups }, подписи групп — $script:MfTitle
$script:MfTitle = @{}
function Get-ManifestItems {
    $items = [ordered]@{}
    foreach ($f in @(Get-Manifests)) {
        foreach ($l in Get-Content -LiteralPath $f) {
            if (-not $l) { continue }
            $p = @($l -split "`t") + @('', '', '', '')
            if ($p[0] -eq 'group') { $script:MfTitle[$p[1]] = $p[2]; continue }
            $g = $(if ($p[3]) { $p[3] } else { '-' })
            $k = "$($p[0])`t$($p[1])`t$($p[2])"
            if (-not $items.Contains($k)) { $items[$k] = [pscustomobject]@{ T = $p[0]; A = $p[1]; B = $p[2]; Groups = New-Object -TypeName System.Collections.Generic.List[string] } }
            if (-not $items[$k].Groups.Contains($g)) { $items[$k].Groups.Add($g) }
        }
    }
    return $items
}
function Get-GroupTitle([string]$G) {
    if ($G -eq '-') { return (T uninst.no_step_shared_settings) }
    if ($G -eq 'runner') { return (T uninst.runner_programs) }
    if ($script:MfTitle.ContainsKey($G)) { return $script:MfTitle[$G] }
    return $G
}
# Удалять запись, только если выбраны все шаги, за которыми она записана (общий пакет нужен невыбранному)
function Test-ItemPicked($It) { foreach ($g in $It.Groups) { if (-not (Test-Picked "tool:$g")) { return $false } }; return $true }

# Удаляем только внутри известных мест и никогда сами системные каталоги
function Test-SafePath([string]$Path) {
    if ($Path -match '^[A-Za-z]:\\?$') { return $false }
    if ($Path -match '^[A-Za-z]:\\(Windows|Users|ProgramData|Program Files|Program Files \(x86\)|Recovery|System Volume Information)\\?$') { return $false }
    if ($Path -match '^[A-Za-z]:\\Users\\[^\\]+\\?$') { return $false }
    return $true
}
# Значение PATH или переменной в области из журнала: Machine, User (текущий) или SID
function Edit-EnvTarget([string]$Target, [string]$Name, [scriptblock]$Change) {
    $script:ScopeTarget = $Target
    $old = Get-ScopedEnv $Name
    $new = & $Change $old
    if ($null -eq $new) {
        switch ($Target) {
            'Machine' { [Environment]::SetEnvironmentVariable($Name, $null, 'Machine') }
            'User'    { [Environment]::SetEnvironmentVariable($Name, $null, 'User') }
            default   { Remove-ItemProperty -LiteralPath (Get-ScopeEnvKey) -Name $Name -ErrorAction SilentlyContinue }
        }
    } elseif ($new -ne $old) { Set-ScopedEnv $Name $new -NoRecord }
    Dismount-ScopeHive
}

switch ($Action) {
    'List' {
        $rs = @(Get-InstalledRunners)
        Write-Host -Object (T uninst.runners) -ForegroundColor White
        if (-not $rs.Count) { Write-Host -Object "  $(T uninst.none_found)" }
        $i = 0; foreach ($r in $rs) { $i++; Write-Host -Object ('  {0,2}) {1,-7} {2,-7} {3,-16} {4}' -f $i, $r.Platform, $r.Mode, $r.User, $r.Dir) }
        Write-Host -Object ''
        Write-Host -Object (T uninst.tool_install_logs) -ForegroundColor White
        $ms = @(Get-Manifests)
        if (-not $ms.Count) { Write-Host -Object "  $(T uninst.none)" }
        foreach ($f in $ms) {
            $c = @(Get-Content -LiteralPath $f)
            Write-Host -Object ('  {0}: {1} {2}, {3} {4}' -f ([IO.Path]::GetFileNameWithoutExtension($f) -replace '^manifest-', ''), @($c | Where-Object -FilterScript { $_ -like "pkg`t*" }).Count, (T uninst.packages), @($c | Where-Object -FilterScript { $_ -like "path`t*" }).Count, (T uninst.paths))
        }
    }
    'Items' {
        foreach ($r in @(Get-InstalledRunners)) { Write-Output -InputObject "runner:$($r.Dir)`t$(T uninst.runner) $($r.Platform) ($($r.Mode), $($r.User))`t$($r.Dir)" }
        $items = Get-ManifestItems
        $order = New-Object -TypeName System.Collections.Generic.List[string]; $cnt = @{}
        foreach ($it in $items.Values) {
            foreach ($g in $it.Groups) {
                if (-not $cnt.ContainsKey($g)) { $order.Add($g); $cnt[$g] = @{ pkg = 0; path = 0; other = 0 } }
                $c = $(if ($it.T -in 'pkg', 'path') { $it.T } else { 'other' }); $cnt[$g][$c]++
            }
        }
        foreach ($g in $order) { Write-Output -InputObject "tool:$g`t$(Get-GroupTitle $g)`t$(T uninst.packages) $($cnt[$g].pkg), $(T uninst.paths) $($cnt[$g].path), $(T uninst.settings) $($cnt[$g].other)" }
        if (-not $Scope) {
            $ownDir = Join-Path -Path $env:ProgramData -ChildPath 'runner-setup'
            if (Test-Path -LiteralPath $ownDir) { Write-Output -InputObject "own`t$(T uninst.runner_setup_own_files_3)`t$ownDir" }
            $logs = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
            if (Test-Path -LiteralPath $logs) { Write-Output -InputObject "logs`t$(T uninst.install_logs)`t$logs" }
        }
    }
    'Runner' {
        $rs = @(Get-InstalledRunners)
        if (-not $Target) { throw (T uninst.give_target_runner_number) }
        $sel = if ($Target -match '^\d+$') { if ([int]$Target -ge 1 -and [int]$Target -le $rs.Count) { $rs[[int]$Target - 1] } } else { $rs | Where-Object -FilterScript { $_.Dir -eq $Target.TrimEnd('\') } | Select-Object -First 1 }
        if (-not $sel) { throw "$(T uninst.runner_not_found): $Target" }
        Write-Host -Object "$(T uninst.will_removed):"
        Write-Host -Object "  $(T uninst.runner_2) $($sel.Platform) ($($sel.Mode), $($sel.User)): $(T uninst.service_task_or_container)"
        if (-not $KeepDir) { Write-Host -Object "  $(T uninst.directory) $($sel.Dir)" }
        if ($DryRun) { return }
        if (-not (Confirm-Removal (T uninst.remove))) { Write-Host -Object (T uninst.cancelled); return }
        if (-not (Remove-OneRunner $sel $false)) { exit 1 }
    }
    'All' {
        $rs = @(if (-not $KeepRunners -and -not $Scope) { Get-InstalledRunners | Where-Object -FilterScript { Test-Picked "runner:$($_.Dir)" } })
        $pkgs = New-Object -TypeName System.Collections.Generic.List[string]; $pkgMethod = @{}   # id -> способ из журнала (пусто — winget)
        $paths = New-Object -TypeName System.Collections.Generic.List[string]
        $envs = New-Object -TypeName System.Collections.Generic.List[object]
        $pes = New-Object -TypeName System.Collections.Generic.List[object]
        $items = Get-ManifestItems; $skipped = 0
        foreach ($it in $items.Values) {
            if (-not (Test-ItemPicked $it)) { $skipped++; continue }
            switch ($it.T) {
                'pkg'       { if (-not $pkgs.Contains($it.A)) { $pkgs.Add($it.A); $pkgMethod[$it.A] = [string]$it.B } }
                'path'      { if (-not $paths.Contains($it.A)) { $paths.Add($it.A) } }
                'env'       { $envs.Add([pscustomobject]@{ Name = $it.A; Target = $it.B }) }
                'pathentry' { $pes.Add([pscustomobject]@{ Dir = $it.A; Target = $it.B }) }
            }
        }
        if ($KeepPackages) { $pkgs.Clear() }
        $paths = @($paths | Sort-Object -Property Length -Descending)   # глубже — раньше
        $own = @()
        if (-not $Scope) {
            if (Test-Picked 'own') { $own = @(Get-ChildItem -LiteralPath (Join-Path -Path $env:ProgramData -ChildPath 'runner-setup') -Force -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName }) }
            $logs = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
            if (-not $KeepLogs -and (Test-Picked 'logs') -and (Test-Path -LiteralPath $logs)) { $own += $logs }
        }
        Write-Host -Object "$(T uninst.will_removed):"
        if ($rs.Count) { Write-Host -Object "  $(T uninst.runners) ($($rs.Count)):"; foreach ($r in $rs) { Write-Host -Object "    $($r.Platform) $($r.Mode) $($r.User) $($r.Dir)" } }
        if ($pkgs.Count) { Write-Host -Object "  $(T uninst.winget_packages) ($($pkgs.Count)): $($pkgs -join ', ')" }
        if ($paths.Count) { Write-Host -Object "  $(T uninst.files_directories) ($($paths.Count)):"; foreach ($p in $paths) { Write-Host -Object "    $p" } }
        if ($envs.Count) { Write-Host -Object "  $(T uninst.environment_variables): $(@($envs | ForEach-Object -Process { "$($_.Name) ($($_.Target))" }) -join ', ')" }
        if ($pes.Count) { Write-Host -Object "  $(T uninst.path_entries): $(@($pes | ForEach-Object -Process { $_.Dir }) -join '; ')" }
        if ($own.Count) { Write-Host -Object "  $(T uninst.runner_setup_own_files_2): $($own -join ', ')" }
        if ($skipped) { Write-Host -Object "  $(T uninst.kept_not_selected_or): $skipped" }
        if (-not ($rs.Count + $pkgs.Count + $paths.Count + $envs.Count + $pes.Count + $own.Count)) {
            Write-Host -Object "  $(T uninst.nothing_runner_setup_has_2)"; return
        }
        if ($DryRun) { return }
        if (-not (Confirm-Removal (T uninst.remove_everything_listed))) { Write-Host -Object (T uninst.cancelled); return }
        $fails = 0
        foreach ($r in $rs) { if (-not (Remove-OneRunner $r $true)) { $fails++ } }
        foreach ($id in $pkgs) {
            $r = switch ($pkgMethod[$id]) {   # тем способом, которым поставлено (журнал установки)
                'choco' { Invoke-Logged 'choco' @('uninstall', $id, '--yes', '--no-progress') }
                'scoop' { Invoke-Logged 'scoop' @('uninstall', $id) }
                default { Invoke-Logged 'winget' (@('uninstall', '--id', $id, '--exact', '--silent') + (Get-WingetCommonArgs)) }
            }
            if ($r.Code -eq 0) { Write-CmdResult 'ok' $r } else { Write-CmdResult 'fail' $r; $fails++ }
        }
        foreach ($p in $paths) {
            if (-not (Test-Path -LiteralPath $p)) { continue }
            if (-not (Test-SafePath $p)) { Write-Warn "$(T uninst.skipped_system_directory): $p"; continue }
            Stop-ProcessUnder $p
            $it = Get-Item -LiteralPath $p -Force
            if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($p) } else { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $p) { Write-Warn "$(T uninst.could_not_delete_use): $p"; $fails++ }
        }
        foreach ($e in $envs) { Edit-EnvTarget $e.Target $e.Name { param($v) $null } }
        foreach ($pe in $pes) { $d = $pe.Dir; Edit-EnvTarget $pe.Target 'Path' { param($v) (@($v -split ';' | Where-Object -FilterScript { $_ -and $_ -ne $d }) -join ';') } }
        Dismount-ScopeHive
        foreach ($p in $own) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
        if ($Scope -and -not $script:OnlySet.Count) { foreach ($f in @(Get-Manifests)) { Remove-Item -LiteralPath $f -Force } }
        elseif ($script:OnlySet.Count) {
            # удалённое — из журналов; то, что удалить не вышло (путь остался), остаётся в журнале
            foreach ($f in @(Get-Manifests)) {
                if (-not (Test-Path -LiteralPath $f)) { continue }
                $keep = foreach ($l in Get-Content -LiteralPath $f) {
                    $p = @($l -split "`t") + @('', '', '')
                    $k = "$($p[0])`t$($p[1])`t$($p[2])"
                    if ($p[0] -ne 'group' -and $items.Contains($k) -and (Test-ItemPicked $items[$k])) {
                        if (-not ($p[0] -eq 'path' -and (Test-Path -LiteralPath $p[1])) -and -not ($p[0] -eq 'pkg' -and $KeepPackages)) { continue }
                    }
                    $l
                }
                Set-Content -LiteralPath $f -Value @($keep) -Encoding UTF8
            }
        }
        if ($fails) { Write-Warn "$(T uninst.done_with_errors): $fails"; exit 1 }
        Write-Step (T uninst.done_everything_listed_was)
    }
}
