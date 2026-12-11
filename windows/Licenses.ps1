# Лицензионные соглашения сторонних компаний: каталог, вопрос на шаге установки, строка «принята/отклонена», итог.
# Подключается из Common.ps1. -AcceptLicenses ($script:LicAuto) принимает условия без вопроса; без него установка спрашивает
# на каждом шаге, где нужно согласие: в консоли — вопрос y/N, под меню (TUI) — окно меню (через $env:RS_ASK, см. Test-License),
# без консоли — условия отклоняются и компонент пропускается. Строка итога печатается всегда.
#
# Flags — шаги Prepare-Env.ps1: «Флаг» — шаг целиком пропускается без согласия (проверяет Section), «~Флаг» — шаг есть в списке,
# а вопрос задаёт сам код шага (Test-License), «@winget» — любой запуск Prepare-Env.ps1, «@wincontainer» — Windows-контейнеры раннера.
$script:LicDb = @(
    @{ Id = 'winget'; Flags = '@winget'; Vendor = 'Microsoft (winget)'
       Ru = 'Соглашения пакетов и источника winget (--accept-package-agreements, --accept-source-agreements)'; En = 'winget package and source agreements (--accept-package-agreements, --accept-source-agreements)'
       Url = 'https://learn.microsoft.com/windows/package-manager/winget/install'
       NoteRu = 'Условия каждого пакета: winget show --id ID (License, Agreements). Если отклонить, winget запускается без этих ключей: пакет с собственным соглашением не установится, кроме тех, чьи условия вы приняли отдельно.'
       NoteEn = 'Terms of each package: winget show --id ID (License, Agreements). If declined, winget runs without these options: a package with its own agreement will not install, except those whose terms you accepted separately.' }
    @{ Id = 'buildtools'; Flags = 'BuildTools'; Vendor = 'Microsoft'
       Ru = 'Условия лицензии Visual Studio 2022 Build Tools'; En = 'Visual Studio 2022 Build Tools license terms'; Url = 'https://visualstudio.microsoft.com/license-terms/'
       NoteRu = 'Сборка закрытого кода разрешена владельцам действующей лицензии Visual Studio; открытый код — без ограничений.'; NoteEn = 'Building non-open-source code requires a valid Visual Studio license; open source is unrestricted.' }
    @{ Id = 'vs'; Flags = 'Vs'; Vendor = 'Microsoft'
       Ru = 'Условия лицензии Visual Studio 2022 Community'; En = 'Visual Studio 2022 Community license terms'; Url = 'https://visualstudio.microsoft.com/license-terms/'
       NoteRu = 'Бесплатно для частных разработчиков, открытого кода, обучения и небольших команд; крупным организациям нужна Professional или Enterprise.'; NoteEn = 'Free for individuals, open source, education and small teams; larger organizations need Professional or Enterprise.' }
    @{ Id = 'docker'; Flags = 'Docker'; Vendor = 'Docker Inc.'
       Ru = 'Docker Subscription Service Agreement (Docker Desktop)'; En = 'Docker Subscription Service Agreement (Docker Desktop)'; Url = 'https://www.docker.com/legal/docker-subscription-service-agreement'
       NoteRu = 'Компаниям больше 250 сотрудников или с выручкой больше 10 млн долларов нужна платная подписка. Docker Desktop ещё раз покажет соглашение при первом запуске.'; NoteEn = 'Companies with more than 250 employees or more than $10M in revenue need a paid subscription. Docker Desktop shows the agreement again on first start.' }
    @{ Id = 'android'; Flags = 'Android Ndk Androidextra'; Vendor = 'Google'
       Ru = 'Лицензионное соглашение Android SDK (и остальные лицензии, которые показывает sdkmanager --licenses)'; En = 'Android SDK License Agreement (and the other licenses shown by sdkmanager --licenses)'; Url = 'https://developer.android.com/studio/terms'
       NoteRu = 'После согласия ответы «y» в sdkmanager --licenses даёт скрипт.'; NoteEn = 'Once you agree, the script answers "y" in sdkmanager --licenses.' }
    @{ Id = 'chrome'; Flags = 'Chrome'; Vendor = 'Google'; Ru = 'Условия использования Google Chrome'; En = 'Google Chrome Terms of Service'; Url = 'https://www.google.com/chrome/terms/'; NoteRu = ''; NoteEn = '' }
    @{ Id = 'edge'; Flags = 'Edge'; Vendor = 'Microsoft'; Ru = 'Условия лицензии Microsoft Edge'; En = 'Microsoft Edge license terms'; Url = 'https://explore.microsoft.com/edge/terms'; NoteRu = ''; NoteEn = '' }
    @{ Id = 'miniconda'; Flags = 'Miniconda'; Vendor = 'Anaconda Inc.'
       Ru = 'Условия использования Anaconda (Miniconda)'; En = 'Anaconda Terms of Service (Miniconda)'; Url = 'https://www.anaconda.com/legal/terms/terms-of-service'
       NoteRu = 'Организациям от 200 сотрудников для каналов Anaconda (defaults) нужна платная лицензия; conda-forge бесплатен.'; NoteEn = 'Organizations with 200+ employees need a paid license for Anaconda channels (defaults); conda-forge is free.' }
    @{ Id = 'codeql'; Flags = 'Codeql'; Vendor = 'GitHub'
       Ru = 'Условия CodeQL (GitHub CodeQL Terms and Conditions)'; En = 'GitHub CodeQL Terms and Conditions'; Url = 'https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md'
       NoteRu = 'Бесплатно для открытого кода и исследований; для закрытого кода нужна лицензия GitHub Code Security / Advanced Security.'; NoteEn = 'Free for open source and research; private code needs a GitHub Code Security / Advanced Security license.' }
    @{ Id = 'mongodb'; Flags = '~Databases'; Vendor = 'MongoDB Inc.'
       Ru = 'Server Side Public License (SSPL) v1 — MongoDB Server'; En = 'Server Side Public License (SSPL) v1 — MongoDB Server'; Url = 'https://www.mongodb.com/legal/licensing/server-side-public-license'
       NoteRu = 'Если отклонить, PostgreSQL и MySQL ставятся, MongoDB Server — нет.'; NoteEn = 'If declined, PostgreSQL and MySQL are installed, MongoDB Server is not.' }
    @{ Id = 'mssdk'; Flags = 'Windowssdk Winappdriver Cosmosdb Servicefabric ~Dotnet ~Sqltools'; Vendor = 'Microsoft'
       Ru = 'Условия лицензий программ Microsoft: Windows SDK, WinAppDriver, Cosmos DB Emulator, Service Fabric, .NET Framework Developer Pack, SqlPackage, OLE DB Driver'
       En = 'Microsoft software license terms: Windows SDK, WinAppDriver, Cosmos DB Emulator, Service Fabric, .NET Framework Developer Pack, SqlPackage, OLE DB Driver'; Url = ''
       NoteRu = 'Текст — в установщике или winget show --id ID. Если отклонить, .NET SDK и sqlcmd ставятся, остальное из списка — нет.'; NoteEn = 'The text is in the installer or winget show --id ID. If declined, the .NET SDK and sqlcmd are installed, the rest of the list is not.' }
    @{ Id = 'wincontainer'; Flags = '@wincontainer'; Vendor = 'Microsoft'
       Ru = 'Лицензия базовых образов Windows-контейнеров (mcr.microsoft.com/windows/servercore)'; En = 'Windows container base image license (mcr.microsoft.com/windows/servercore)'; Url = 'https://learn.microsoft.com/virtualization/windowscontainers/images-eula'
       NoteRu = 'Нужна для раннера в Windows-контейнере и для executor docker-windows.'; NoteEn = 'Needed for a runner in a Windows container and for the docker-windows executor.' }
)
if ($null -eq $script:LicAuto) { $script:LicAuto = $false }
$script:LicAns = @{}
$script:LicRows = New-Object -TypeName System.Collections.Generic.List[object]

function Get-LicInfo([string]$Id) { $script:LicDb | Where-Object -FilterScript { $_.Id -eq $Id } | Select-Object -First 1 }
function Get-LicTerms($Info) { if ($env:MENU_LANG -eq 'en') { $Info.En } else { $Info.Ru } }
function Get-LicNote($Info) { if ($env:MENU_LANG -eq 'en') { $Info.NoteEn } else { $Info.NoteRu } }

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
    Write-Host -Object "━━ $(L 'Лицензионные соглашения сторонних компаний' 'Third-party license agreements') ━━" -ForegroundColor Magenta
    foreach ($id in $Ids) {
        $i = Get-LicInfo $id
        Write-Host -Object '  § ' -ForegroundColor Magenta -NoNewline; Write-Host -Object $i.Vendor -ForegroundColor White -NoNewline; Write-Host -Object " — $(Get-LicTerms $i)"
        if ($i.Url) { Write-Host -Object "      $($i.Url)" -ForegroundColor DarkGray }
        $n = Get-LicNote $i; if ($n) { Write-Host -Object "      $n" -ForegroundColor DarkGray }
    }
    if ($script:LicAuto) { Write-Host -Object "  $(L 'Включено «автоматически принимать условия» (-AcceptLicenses): согласие даётся без вопроса.' 'Auto-accept license terms is on (-AcceptLicenses): consent is given without asking.')" -ForegroundColor Yellow }
    elseif (Test-LicCanAsk) { Write-Host -Object "  $(L 'На каждом шаге с такими условиями установка спросит ваше согласие.' 'Each step with such terms will ask for your consent.')" }
    else { Write-Host -Object "  $(L 'Нет консоли для вопроса: эти условия будут отклонены, компоненты пропущены. Чтобы принять, запустите с -AcceptLicenses.' 'No console to ask: these terms will be declined and the components skipped. To accept, run with -AcceptLicenses.')" -ForegroundColor Yellow }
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
        Write-Host -Object "$ind§ $(L 'Нужно ваше согласие с условиями' 'Your consent to these terms is needed')" -ForegroundColor Magenta
        Write-Host -Object "$ind  " -NoNewline; Write-Host -Object $i.Vendor -ForegroundColor White -NoNewline; Write-Host -Object " — $t"
        if ($i.Url) { Write-Host -Object "$ind  $($i.Url)" }
        $n = Get-LicNote $i; if ($n) { Write-Host -Object "$ind  $n" -ForegroundColor DarkGray }
        try { $a = Read-Host -Prompt "$ind  $(L 'Принять условия? (y — принять, Enter — отклонить) [y/N]' 'Accept the terms? (y — accept, Enter — decline) [y/N]')" } catch { $a = '' }
        $by = 'user'
    }
    $ok = ($a -match '^(y|yes|д|да)')
    $script:LicAns[$Id] = $ok
    $script:LicRows.Add([pscustomobject]@{ Id = $Id; Ok = $ok; By = $by })
    $how = switch ($by) { 'auto' { L 'автоматически (-AcceptLicenses)' 'automatically (-AcceptLicenses)' } 'user' { L 'вами' 'by you' } default { L 'нет консоли для вопроса' 'no console to ask' } }
    $st = if ($ok) { L 'принята' 'accepted' } else { L 'отклонена' 'declined' }
    Write-Host -Object "$ind§ " -ForegroundColor Magenta -NoNewline
    Write-Host -Object "$(L 'Лицензия' 'License'): $t ($($i.Vendor)) — " -NoNewline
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
    Write-Host -Object (L '─── Лицензионные соглашения ───' '─── License agreements ───') -ForegroundColor Magenta
    foreach ($r in $script:LicRows) {
        $i = Get-LicInfo $r.Id
        $st = if ($r.Ok) { L 'принята' 'accepted' } else { L 'отклонена' 'declined' }
        Write-Host -Object ('  {0,-10} ' -f $st) -ForegroundColor $(if ($r.Ok) { 'Green' } else { 'Yellow' }) -NoNewline
        Write-Host -Object "$($i.Vendor) — $(Get-LicTerms $i)"
    }
}
