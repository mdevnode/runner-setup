<#
.SYNOPSIS  Удаление того, что поставил runner-setup: всё сразу или раннеры по отдельности.
.DESCRIPTION
  -Action List     установленные раннеры и журналы установки инструментов
  -Action Runner   один раннер: -Target НОМЕР (из List) или каталог; служба/задача/контейнер, регистрация, каталог
                   (-KeepDir — каталог оставить; -Local — без remove-токена только на этой машине)
  -Action All      всё: раннеры, пакеты winget из журналов, каталоги, переменные окружения и записи PATH, служебные
                   файлы runner-setup (%ProgramData%\runner-setup). -Scope All|User [-ScopeUser ИМЯ] — только инструменты
                   этой области; -KeepPackages, -KeepRunners, -KeepLogs.
  Перед удалением показывается список и спрашивается подтверждение (-Yes — без вопроса). -DryRun — только показать список.
  Регистрация раннера GitHub снимается remove-токеном: RUNNER_TOKEN, RUNNER_API_TOKEN или вход gh; без него — только локально.
  Пакеты удаляются только те, которых не было до установки (winget вернул «установлено», а не «уже было»).
.EXAMPLE   .\Uninstall.ps1 -Action List
.EXAMPLE   .\Uninstall.ps1 -Action Runner -Target 2
.EXAMPLE   .\Uninstall.ps1 -Action All -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('List','Runner','All')][string]$Action,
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
    if ([Console]::IsInputRedirected) { throw (L 'Нет консоли для подтверждения: добавьте -Yes' 'No console to confirm: add -Yes') }
    return (Read-Confirm $Question $false)
}
function Remove-OneRunner($R, [bool]$ForceLocal) {
    if ($R.Platform -eq 'unknown') {
        Write-Warn "$(L 'Площадка раннера не определена, удаляю только каталог' 'Runner platform unknown, deleting the directory only'): $($R.Dir)"
        if (-not $KeepDir) { Remove-RunnerDir $R.Dir $true }
        return $true
    }
    $script_ = Join-Path -Path $PSScriptRoot -ChildPath (@{ github = 'GitHub-Runner.ps1'; gitlab = 'GitLab-Runner.ps1'; gitea = 'Gitea-Runner.ps1' }[$R.Platform])
    $p = @{ Action = 'Remove' }
    if ($R.Folder) { $p.Folder = $R.Folder } elseif ($R.CustomDir) { $p.Dir = $R.CustomDir }
    if ($R.User) { $p.ServiceUser = $R.User }
    if (-not $KeepDir) { $p.Purge = $true }
    if ($Local -or $ForceLocal) { $p.Local = $true }
    Write-Step "$(L 'Удаляю раннер' 'Removing runner') $($R.Platform): $($R.Dir)"
    try { & $script_ @p; return $true } catch { Write-Warn "$(L 'Раннер удалён не полностью' 'Runner not fully removed'): $($R.Dir): $($_.Exception.Message)"; return $false }
}
function Get-Manifests {
    if (-not (Test-Path -LiteralPath $script:RsState)) { return }
    foreach ($f in @(Get-ChildItem -LiteralPath $script:RsState -Filter 'manifest-*.tsv' -File)) {
        if ($Scope -eq 'All' -and $f.Name -ne 'manifest-all.tsv') { continue }
        if ($Scope -eq 'User' -and ($f.Name -notlike 'manifest-user-*' -or ($ScopeUser -and $f.Name -ne "manifest-user-$($ScopeUser.Split('\')[-1]).tsv"))) { continue }
        $f.FullName
    }
}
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
        Write-Host -Object (L 'Раннеры' 'Runners') -ForegroundColor White
        if (-not $rs.Count) { Write-Host -Object "  $(L 'не найдены' 'none found')" }
        $i = 0; foreach ($r in $rs) { $i++; Write-Host -Object ('  {0,2}) {1,-7} {2,-7} {3,-16} {4}' -f $i, $r.Platform, $r.Mode, $r.User, $r.Dir) }
        Write-Host -Object ''
        Write-Host -Object (L 'Журналы установки инструментов' 'Tool install logs') -ForegroundColor White
        $ms = @(Get-Manifests)
        if (-not $ms.Count) { Write-Host -Object "  $(L 'нет' 'none')" }
        foreach ($f in $ms) {
            $c = @(Get-Content -LiteralPath $f)
            Write-Host -Object ('  {0}: {1} {2}, {3} {4}' -f ([IO.Path]::GetFileNameWithoutExtension($f) -replace '^manifest-', ''), @($c | Where-Object -FilterScript { $_ -like "pkg`t*" }).Count, (L 'пакетов' 'packages'), @($c | Where-Object -FilterScript { $_ -like "path`t*" }).Count, (L 'путей' 'paths'))
        }
    }
    'Runner' {
        $rs = @(Get-InstalledRunners)
        if (-not $Target) { throw (L 'Укажите -Target: номер раннера из -Action List или его каталог' 'Give -Target: the runner number from -Action List or its directory') }
        $sel = if ($Target -match '^\d+$') { if ([int]$Target -ge 1 -and [int]$Target -le $rs.Count) { $rs[[int]$Target - 1] } } else { $rs | Where-Object -FilterScript { $_.Dir -eq $Target.TrimEnd('\') } | Select-Object -First 1 }
        if (-not $sel) { throw "$(L 'Раннер не найден' 'Runner not found'): $Target" }
        Write-Host -Object "$(L 'Будет удалено' 'Will be removed'):"
        Write-Host -Object "  $(L 'раннер' 'runner') $($sel.Platform) ($($sel.Mode), $($sel.User)): $(L 'служба, задача или контейнер, регистрация' 'service, task or container, registration')"
        if (-not $KeepDir) { Write-Host -Object "  $(L 'каталог' 'directory') $($sel.Dir)" }
        if ($DryRun) { return }
        if (-not (Confirm-Removal (L 'Удалить?' 'Remove?'))) { Write-Host -Object (L 'Отменено' 'Cancelled'); return }
        if (-not (Remove-OneRunner $sel $false)) { exit 1 }
    }
    'All' {
        $rs = @(if (-not $KeepRunners -and -not $Scope) { Get-InstalledRunners })
        $pkgs = New-Object -TypeName System.Collections.Generic.List[string]
        $paths = New-Object -TypeName System.Collections.Generic.List[string]
        $envs = New-Object -TypeName System.Collections.Generic.List[object]
        $pes = New-Object -TypeName System.Collections.Generic.List[object]
        foreach ($f in @(Get-Manifests)) {
            foreach ($l in Get-Content -LiteralPath $f) {
                $p = $l -split "`t"
                switch ($p[0]) {
                    'pkg'       { if (-not $pkgs.Contains($p[1])) { $pkgs.Add($p[1]) } }
                    'path'      { if (-not $paths.Contains($p[1])) { $paths.Add($p[1]) } }
                    'env'       { $envs.Add([pscustomobject]@{ Name = $p[1]; Target = $p[2] }) }
                    'pathentry' { $pes.Add([pscustomobject]@{ Dir = $p[1]; Target = $p[2] }) }
                }
            }
        }
        if ($KeepPackages) { $pkgs.Clear() }
        $paths = @($paths | Sort-Object -Property Length -Descending)   # глубже — раньше
        $own = @()
        if (-not $Scope) {
            $own = @(Get-ChildItem -LiteralPath (Join-Path -Path $env:ProgramData -ChildPath 'runner-setup') -Force -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.FullName })
            $logs = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
            if (-not $KeepLogs -and (Test-Path -LiteralPath $logs)) { $own += $logs }
        }
        Write-Host -Object "$(L 'Будет удалено' 'Will be removed'):"
        if ($rs.Count) { Write-Host -Object "  $(L 'Раннеры' 'Runners') ($($rs.Count)):"; foreach ($r in $rs) { Write-Host -Object "    $($r.Platform) $($r.Mode) $($r.User) $($r.Dir)" } }
        if ($pkgs.Count) { Write-Host -Object "  $(L 'Пакеты winget' 'winget packages') ($($pkgs.Count)): $($pkgs -join ', ')" }
        if ($paths.Count) { Write-Host -Object "  $(L 'Файлы и каталоги' 'Files and directories') ($($paths.Count)):"; foreach ($p in $paths) { Write-Host -Object "    $p" } }
        if ($envs.Count) { Write-Host -Object "  $(L 'Переменные окружения' 'Environment variables'): $(@($envs | ForEach-Object -Process { "$($_.Name) ($($_.Target))" }) -join ', ')" }
        if ($pes.Count) { Write-Host -Object "  $(L 'Записи PATH' 'PATH entries'): $(@($pes | ForEach-Object -Process { $_.Dir }) -join '; ')" }
        if ($own.Count) { Write-Host -Object "  $(L 'Служебные файлы runner-setup' 'runner-setup own files'): $($own -join ', ')" }
        if (-not ($rs.Count + $pkgs.Count + $paths.Count + $envs.Count + $pes.Count + $own.Count)) {
            Write-Host -Object "  $(L 'ничего: runner-setup на этой машине ничего не записал (или установка была до появления журналов)' 'nothing: runner-setup has recorded nothing on this machine (or the install predates install logs)')"; return
        }
        if ($DryRun) { return }
        if (-not (Confirm-Removal (L 'Удалить всё перечисленное?' 'Remove everything listed?'))) { Write-Host -Object (L 'Отменено' 'Cancelled'); return }
        $fails = 0
        foreach ($r in $rs) { if (-not (Remove-OneRunner $r $true)) { $fails++ } }
        foreach ($id in $pkgs) {
            $r = Invoke-Logged 'winget' (@('uninstall', '--id', $id, '--exact', '--silent') + (Get-WingetCommonArgs))
            if ($r.Code -eq 0) { Write-CmdResult 'ok' $r } else { Write-CmdResult 'fail' $r; $fails++ }
        }
        foreach ($p in $paths) {
            if (-not (Test-Path -LiteralPath $p)) { continue }
            if (-not (Test-SafePath $p)) { Write-Warn "$(L 'Пропущено (системный каталог)' 'Skipped (system directory)'): $p"; continue }
            Stop-ProcessUnder $p
            $it = Get-Item -LiteralPath $p -Force
            if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($p) } else { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $p) { Write-Warn "$(L 'Не удалось удалить (занято?)' 'Could not delete (in use?)'): $p"; $fails++ }
        }
        foreach ($e in $envs) { Edit-EnvTarget $e.Target $e.Name { param($v) $null } }
        foreach ($pe in $pes) { $d = $pe.Dir; Edit-EnvTarget $pe.Target 'Path' { param($v) (@($v -split ';' | Where-Object -FilterScript { $_ -and $_ -ne $d }) -join ';') } }
        Dismount-ScopeHive
        foreach ($p in $own) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
        if ($Scope) { foreach ($f in @(Get-Manifests)) { Remove-Item -LiteralPath $f -Force } }
        if ($fails) { Write-Warn "$(L 'Готово с ошибками' 'Done with errors'): $fails"; exit 1 }
        Write-Step (L 'Готово: всё перечисленное удалено' 'Done: everything listed was removed')
    }
}
