# Лицензионные соглашения сторонних компаний: каталог, вопрос на шаге установки, строка «принята/отклонена», итог.
# Подключается из Common.ps1. -AcceptLicenses ($script:LicAuto) принимает условия без вопроса; без него установка спрашивает
# на каждом шаге, где нужно согласие: в консоли — вопрос y/N, под меню (TUI) — окно меню (через $env:RS_ASK, см. Test-License),
# без консоли — условия отклоняются и компонент пропускается. Строка итога печатается всегда.
#
# Flags — шаги Prepare-Env.ps1: «Флаг» — шаг целиком пропускается без согласия (проверяет Section), «~Флаг» — шаг есть в списке,
# а вопрос задаёт сам код шага (Test-License), «@winget» — любой запуск Prepare-Env.ps1, «@wincontainer» — Windows-контейнеры раннера.
# Название условий и примечание — тексты lic.win.ID.terms и lic.win.ID.note в lang/*.lang.
$script:LicDb = @(
    @{ Id = 'winget'; Flags = '@winget'; Vendor = 'Microsoft (winget)'; Url = 'https://learn.microsoft.com/windows/package-manager/winget/install' }
    @{ Id = 'buildtools'; Flags = 'BuildTools'; Vendor = 'Microsoft'; Url = 'https://visualstudio.microsoft.com/license-terms/' }
    @{ Id = 'vs'; Flags = 'Vs'; Vendor = 'Microsoft'; Url = 'https://visualstudio.microsoft.com/license-terms/' }
    @{ Id = 'docker'; Flags = 'Docker'; Vendor = 'Docker Inc.'; Url = 'https://www.docker.com/legal/docker-subscription-service-agreement' }
    @{ Id = 'android'; Flags = 'Android Ndk Androidextra'; Vendor = 'Google'; Url = 'https://developer.android.com/studio/terms' }
    @{ Id = 'chrome'; Flags = 'Chrome'; Vendor = 'Google'; Url = 'https://www.google.com/chrome/terms/' }
    @{ Id = 'edge'; Flags = 'Edge'; Vendor = 'Microsoft'; Url = 'https://explore.microsoft.com/edge/terms' }
    @{ Id = 'miniconda'; Flags = 'Miniconda'; Vendor = 'Anaconda Inc.'; Url = 'https://www.anaconda.com/legal/terms/terms-of-service' }
    @{ Id = 'codeql'; Flags = 'Codeql'; Vendor = 'GitHub'; Url = 'https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md' }
    @{ Id = 'mongodb'; Flags = '~Databases'; Vendor = 'MongoDB Inc.'; Url = 'https://www.mongodb.com/legal/licensing/server-side-public-license' }
    @{ Id = 'mssdk'; Flags = 'Windowssdk Winappdriver Cosmosdb Servicefabric ~Dotnet ~Sqltools'; Vendor = 'Microsoft'; Url = '' }
    @{ Id = 'wincontainer'; Flags = '@wincontainer'; Vendor = 'Microsoft'; Url = 'https://learn.microsoft.com/virtualization/windowscontainers/images-eula' }
)
if ($null -eq $script:LicAuto) { $script:LicAuto = $false }
$script:LicAns = @{}
$script:LicRows = New-Object -TypeName System.Collections.Generic.List[object]

function Get-LicInfo([string]$Id) { $script:LicDb | Where-Object -FilterScript { $_.Id -eq $Id } | Select-Object -First 1 }
function Get-LicTerms($Info) { T "lic.win.$($Info.Id).terms" }   # тексты — lang/*.lang
function Get-LicNote($Info) { T "lic.win.$($Info.Id).note" }

# Какие соглашения встретятся. $EnvArgs — аргументы Prepare-Env.ps1 (меню); без них — переменные-флаги вызывающего скрипта.
# $Extra — «@winget», «@wincontainer»: добавить соответствующие записи.
function Get-LicNeeded([hashtable]$EnvArgs = $null, [string[]]$Extra = @()) {
    $on = {
        param([string]$f)
        if ($null -ne $EnvArgs) {
            if ($EnvArgs.Full) { return $true }
            if ($f -eq 'Android' -and ($EnvArgs.Ndk -or $EnvArgs.Androidextra)) { return $true }
            return [bool]$EnvArgs[$f]
        }
        return [bool](Get-Variable -Name $f -ValueOnly -ErrorAction SilentlyContinue)
    }
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($e in $script:LicDb) {
        foreach ($f in ($e.Flags -split ' ')) {
            $hit = if ($f.StartsWith('@')) { $Extra -contains $f } else { & $on $f.TrimStart('~') }
            if ($hit) { $out.Add($e.Id); break }
        }
    }
    return ,$out
}
# Соглашения, без которых шаг $Flag пропускается целиком (флаг без «~»)
function Get-LicForFlag([string]$Flag) {
    return @($script:LicDb | Where-Object -FilterScript { @($_.Flags -split ' ') -contains $Flag } | ForEach-Object -Process { $_.Id })
}
function Test-LicCanAsk {
    if ($env:RS_ASK -and (Test-Path -LiteralPath $env:RS_ASK)) { return $true }
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive) { return $false }
    try { return (-not [Console]::IsInputRedirected) } catch { return $false }
}

# Блок перед установкой: какие условия каких компаний встретятся и как будет получено согласие
function Write-LicBanner([string[]]$Ids) {
    if (-not @($Ids).Count) { return }
    Write-Host -Object ''
    Write-Host -Object "== $(T lic.third_party_license_agreements) ==" -ForegroundColor Magenta
    foreach ($id in $Ids) {
        $i = Get-LicInfo $id
        Write-Host -Object "  $($script:Sym.Lic) " -ForegroundColor Magenta -NoNewline; Write-Host -Object $i.Vendor -ForegroundColor White -NoNewline; Write-Host -Object " — $(Get-LicTerms $i)"
        if ($i.Url) { Write-Host -Object "      $($i.Url)" -ForegroundColor DarkGray }
        $n = Get-LicNote $i; if ($n) { Write-Host -Object "      $n" -ForegroundColor DarkGray }
    }
    if ($script:LicAuto) { Write-Host -Object "  $(T lic.auto_accept_license_terms_2)" -ForegroundColor Yellow }
    elseif (Test-LicCanAsk) { Write-Host -Object "  $(T lic.each_step_with_such)" }
    else { Write-Host -Object "  $(T lic.no_console_ask_these)" -ForegroundColor Yellow }
}

# $true — условия приняты. Спрашивает один раз за запуск и всегда печатает строку «Лицензия …: принята/отклонена».
function Test-License([string]$Id) {
    if ($script:LicAns.ContainsKey($Id)) { return $script:LicAns[$Id] }
    $i = Get-LicInfo $Id; $t = Get-LicTerms $i
    $ind = $script:Indent
    $a = ''; $by = 'noterm'
    if ($script:LicAuto) { $a = 'y'; $by = 'auto' }
    elseif ($env:RS_ASK -and (Test-Path -LiteralPath $env:RS_ASK)) {
        # Под меню (TUI): окно меню, ответ — файл ID.ans в каталоге RS_ASK
        $ans = Join-Path -Path $env:RS_ASK -ChildPath "$Id.ans"
        Remove-Item -LiteralPath $ans -ErrorAction SilentlyContinue
        Send-Event ask $Id
        while (-not ((Test-Path -LiteralPath $ans) -and (Get-Item -LiteralPath $ans).Length -gt 0)) { Start-Sleep -Milliseconds 300 }
        $a = ([IO.File]::ReadAllText($ans)).Trim(); $by = 'user'
    } elseif (Test-LicCanAsk) {
        Write-Host -Object ''
        Write-Host -Object "$ind$($script:Sym.Lic) $(T lic.your_consent_these_terms)" -ForegroundColor Magenta
        Write-Host -Object "$ind  " -NoNewline; Write-Host -Object $i.Vendor -ForegroundColor White -NoNewline; Write-Host -Object " — $t"
        if ($i.Url) { Write-Host -Object "$ind  $($i.Url)" }
        $n = Get-LicNote $i; if ($n) { Write-Host -Object "$ind  $n" -ForegroundColor DarkGray }
        try { $a = Read-Host -Prompt "$ind  $(T lic.accept_terms_y_accept_2)" } catch { $a = '' }
        $by = 'user'
    }
    $ok = ($a -match '^(y|yes|д|да)')
    $script:LicAns[$Id] = $ok
    $script:LicRows.Add([pscustomobject]@{ Id = $Id; Ok = $ok; By = $by })
    $how = switch ($by) { 'auto' { T lic.automatically_acceptlicenses } 'user' { T lic.by_you } default { T lic.no_console_ask } }
    $st = if ($ok) { T lic.accepted } else { T lic.declined }
    Write-Host -Object "$ind$($script:Sym.Lic) " -ForegroundColor Magenta -NoNewline
    Write-Host -Object "$(T lic.license): $t ($($i.Vendor)) — " -NoNewline
    Write-Host -Object $st -ForegroundColor $(if ($ok) { 'Green' } else { 'Yellow' }) -NoNewline
    Write-Host -Object ", $how"
    Send-Event lic $Id $(if ($ok) { 'y' } else { 'n' }) "$($i.Vendor) — ${t}: $st"
    try {
        $line = '{0:yyyy-MM-dd HH:mm:ss} LICENSE {1}: {2} — {3}{4} ({5})' -f (Get-Date), $(if ($ok) { 'ACCEPTED' } else { 'DECLINED' }), $i.Vendor, $t, $(if ($i.Url) { " <$($i.Url)>" } else { '' }), $by
        [IO.File]::AppendAllText((Get-InstallLog), $line + [Environment]::NewLine, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false))
    } catch { }
    return $ok
}
# Итог: какие условия приняты и отклонены за этот запуск
function Write-LicSummary {
    if (-not $script:LicRows.Count) { return }
    Write-Host -Object (T lic.license_agreements) -ForegroundColor Magenta
    foreach ($r in $script:LicRows) {
        $i = Get-LicInfo $r.Id
        $st = if ($r.Ok) { T lic.accepted } else { T lic.declined }
        Write-Host -Object ('  {0,-10} ' -f $st) -ForegroundColor $(if ($r.Ok) { 'Green' } else { 'Yellow' }) -NoNewline
        Write-Host -Object "$($i.Vendor) — $(Get-LicTerms $i)"
    }
}

# ── Шаги, где нужен ваш ввод или действие (кроме согласия с лицензией) ──
# Сами установщики ничего не спрашивают (без ввода с консоли, тихие ключи); здесь — то, что нужно сделать после них.
# Flags — как в LicDb; «@scopeuser» — область «только пользователь». Текст — act.win.ID в lang/*.lang.
$script:ActDb = @(
    @{ Id = 'wsl'; Flags = 'Wsl' }
    @{ Id = 'docker'; Flags = 'Docker' }
    @{ Id = 'vs'; Flags = 'Vs BuildTools' }
    @{ Id = 'scopeuser'; Flags = '@scopeuser' }
)
# Строка в общий журнал установки с датой
function Write-LogLine([string]$Text) {
    try { [IO.File]::AppendAllText((Get-InstallLog), ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Text) + [Environment]::NewLine, (New-Object -TypeName Text.UTF8Encoding -ArgumentList $false)) } catch { }
}
function Get-ActText($Info) { T "act.win.$($Info.Id)" }   # тексты — lang/*.lang
# Какие шаги потребуют вашего действия. $EnvArgs — аргументы Prepare-Env.ps1 (меню); без них — переменные вызывающего скрипта.
function Get-ActNeeded([hashtable]$EnvArgs = $null) {
    $scope = if ($null -ne $EnvArgs) { [string]$EnvArgs.Scope } else { [string](Get-Variable -Name Scope -ValueOnly -ErrorAction SilentlyContinue) }
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($e in $script:ActDb) {
        foreach ($f in ($e.Flags -split ' ')) {
            $hit = if ($f -eq '@scopeuser') { $scope -eq 'User' }
                   elseif ($null -ne $EnvArgs) { [bool]($EnvArgs.Full -or $EnvArgs[$f]) }
                   else { [bool](Get-Variable -Name $f -ValueOnly -ErrorAction SilentlyContinue) }
            if ($hit) { $out.Add($e.Id); break }
        }
    }
    return ,$out
}
# Блок перед установкой + строка в журнале
function Write-ActBanner([string[]]$Ids) {
    if (-not @($Ids).Count) { return }
    Write-Host -Object ''
    Write-Host -Object "== $(T lic.your_input_or_action) ==" -ForegroundColor Yellow
    foreach ($id in $Ids) {
        $t = Get-ActText ($script:ActDb | Where-Object -FilterScript { $_.Id -eq $id } | Select-Object -First 1)
        Write-Host -Object '  ! ' -ForegroundColor Yellow -NoNewline; Write-Host -Object $t
        Write-LogLine "INPUT NEEDED: $t"
    }
}
# Перед шагом $Flag: напомнить, что после него нужно ваше действие
function Write-ActNote([string]$Flag) {
    foreach ($e in $script:ActDb) {
        if (@($e.Flags -split ' ') -notcontains $Flag) { continue }
        $t = Get-ActText $e
        Write-Host -Object "$($script:Indent)[!] " -ForegroundColor Yellow -NoNewline; Write-Host -Object $t
        Send-Event msg "! $t"
        Write-LogLine "INPUT NEEDED ($Flag): $t"
    }
}
# Что при области «только пользователь» всё равно ставится на всю машину
function Get-ScopeMachineText {
    T lic.note_user_only_covers_2
}
