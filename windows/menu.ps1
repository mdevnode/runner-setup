<#
.SYNOPSIS  Меню-мастер: площадка -> пользователь -> инструменты -> токен -> запуск.
           Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются после подтверждения.
           В консоли не меньше 60x20 меню работает как полноэкранный TUI (windows\Tui.ps1): стрелки, чекбоксы, формы,
           скрытый ввод, живой экран хода установки. Иначе — прежний режим «вопрос — ответ» (его же включают
           $env:RUNNER_PLAIN = 1 и $env:RUNNER_NONINTERACTIVE = 1).
.EXAMPLE   .\menu-windows.cmd   (двойной клик или cmd; сам запросит права администратора)
#>
$WinDir = $PSScriptRoot   # скрипты лежат рядом с этим файлом (windows\)
. "$WinDir\Common.ps1"
. "$WinDir\Tui.ps1"
Assert-Admin
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$script:Tui = Test-TuiAvailable
$script:TuiApp = 'RUNNER SETUP · Windows'
# путь для вставки в код дочернего процесса: '...'
$script:WinDirQ = $WinDir -replace "'", "''"

# ───────────────────────── язык интерфейса / UI language ─────────────────────────
# $env:MENU_LANG = ru|en пропускает вопрос о языке. Тексты самих скриптов установки остаются на русском; ход установки (шаги, результаты, итог) — на выбранном языке.
$script:Lang = $env:MENU_LANG
function T([string]$ru, [string]$en) { if ($script:Lang -eq 'en') { $en } else { $ru } }   # T 'по-русски' 'English'
function Select-Language {
    if ($script:Lang -notin 'ru', 'en') {
        if ($script:Tui) {
            Start-Tui
            $script:TuiStep = 0; $script:TuiSub = 'Windows'; $script:TuiTitle = 'Язык / Language'; $script:TuiFoot = '^v · Enter · Esc — выход / exit'
            if (-not (Show-TuiMenu '1' @('1|Русский||', '2|English||'))) { Stop-Tui; exit 0 }
            $script:Lang = $(if ($script:MenuKey -eq '2') { 'en' } else { 'ru' })
        } else {
            Write-Host -Object ''; Write-Host -Object '  1) Русский'; Write-Host -Object '  2) English'
            while ($true) {
                $r = Read-Host -Prompt '> Язык / Language [1]'
                if (-not $r -or $r -in '1', 'ru', 'RU') { $script:Lang = 'ru'; break }
                if ($r -in '2', 'en', 'EN') { $script:Lang = 'en'; break }
            }
        }
    }
    $env:MENU_LANG = $script:Lang
    $script:TuiLang = $script:Lang
}
Select-Language
if ($script:Tui) { Start-Tui }

# ───────────────────────── оформление ─────────────────────────
function Get-Width { try { $w = $Host.UI.RawUI.WindowSize.Width } catch { $w = 80 }; if ($w -gt 100) { $w = 100 }; if ($w -lt 60) { $w = 60 }; return $w }
$script:StepNames = if ($script:Lang -eq 'en') { @('Platform', 'User', 'Tools', 'Token', 'Run') } else { @('Площадка', 'Пользователь', 'Инструменты', 'Токен', 'Запуск') }
function Show-Header([int]$N, [string]$Title) {
    try { Clear-Host } catch { }
    $inner = (Get-Width) - 2
    Write-Host -Object ('┌' + ('─' * $inner) + '┐') -ForegroundColor Cyan
    Write-Host -Object '│ ' -NoNewline -ForegroundColor Cyan; Write-Host -Object (Get-Fit "RUNNER SETUP · Windows · $Title" ($inner - 1)) -NoNewline; Write-Host -Object '│' -ForegroundColor Cyan
    Write-Host -Object ('└' + ('─' * $inner) + '┘') -ForegroundColor Cyan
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
function Write-Rule { Write-Host -Object ('─' * (Get-Width)) -ForegroundColor DarkGray }
function Write-Row([string]$k, [string]$v) { Write-Host -Object (Get-Fit $k 14) -NoNewline -ForegroundColor DarkGray; Write-Host -Object " $v" }

function Read-Value([string]$Prompt, [string]$Default = '', [switch]$Required) {
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $v = Read-Host -Prompt "> $Prompt$suffix"
        if (-not $v) { $v = $Default }
        if ($v -or -not $Required) { return $v }
        Write-Warn (T 'Поле обязательно' 'Required field')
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
            # ввод перенаправлен (не консоль): читаем строку и чистим целиком
            $buf = (-join ((Read-Host -Prompt $Prompt).ToLowerInvariant().ToCharArray() | Where-Object -FilterScript { Test-RunnerName ([string]$_) }))
        }
        if ($buf) { return $buf }
        Write-Warn (T 'Имя не может быть пустым: допустимы строчные латинские буквы, цифры и тире.' 'The name cannot be empty: lowercase Latin letters, digits and dashes only.')
    }
}
# Повторная проверка перед запуском: имя не пустое и соответствует правилу
function Assert-Placement([hashtable]$H) { if ($H.ContainsKey('Folder')) { Assert-RunnerName ([string]$H.Folder) } }
function ConvertTo-Plain([Security.SecureString]$s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
function Read-Secret([string]$Prompt) {
    while ($true) {
        $s = Read-Host -Prompt "> $Prompt $(T '(ввод скрыт)' '(input hidden)')" -AsSecureString
        $v = ConvertTo-Plain $s
        if ($v) { return $v }
        Write-Warn (T 'Поле обязательно' 'Required field')
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host -Prompt "> $Prompt ($d)"
    if (-not $v) { return $Default }
    return $v -match '^[yYдД]'
}

# Чекбоксы стеков. Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты: ввод 0 отмечает/снимает все; сам он отмечен, только когда отмечены все.
$script:Stacks = [ordered]@{
    BuildTools='Visual Studio Build Tools (MSVC)'; Docker='Docker Desktop'; Node='Node.js'; Go='Go'
    Java='Temurin JDK 17 + Maven'; Dotnet='.NET SDK 8'; Rust='Rust (rustup)'; Cloud='kubectl + Helm'
    Installers='Установщики: WiX v4+, NSIS, Inno Setup'; Wix3='WiX Toolset 3.14'; Ruby='Ruby + DevKit'; Php='PHP + Composer'
    Terraform='Terraform'; Aws='AWS CLI v2'; Azure='Azure CLI'; Android='Android SDK'; Ndk='Android NDK (включает Android SDK)'
    Chrome='Google Chrome'; Firefox='Firefox'; Webdrivers='ChromeDriver + Geckodriver'; Gh='GitHub CLI'
    Utils='yq, shellcheck, zstd'; Llvm='Clang / LLVM'; Mingw='MSYS2 (gcc, gdb)'; Gradle='Gradle (включает JDK)'
    Pwsh='PowerShell 7 + Pester + PSScriptAnalyzer'; Podman='Podman'; Packer='Packer'; Gcloud='Google Cloud CLI'
    Chocolatey='Chocolatey'
    Jdks='Temurin JDK (несколько версий)'; Dotnetall='.NET SDK (несколько версий)'; Kotlin='Kotlin'; Swift='Swift'; Bazel='Bazel (Bazelisk)'
    Haskell='Haskell: GHC, Cabal, Stack (через Chocolatey)'; Julia='Julia'; R='R'; Perl='Strawberry Perl'; Miniconda='Miniconda'
    Pipx='pipx'; Vcpkg='vcpkg'; Ant='Apache Ant'; Sbt='sbt'; Databases='PostgreSQL, MySQL, MongoDB (службы выключены)'
    Webservers='nginx, Apache (через Chocolatey; службы выключены)'; Bicep='Bicep'; Azcopy='AzCopy'; Sam='AWS SAM CLI + Session Manager plugin'
    Kind='Kind, Minikube, Kustomize'; Azdevops='Azure CLI: расширение azure-devops'; Selenium='Selenium server'; Edge='Microsoft Edge'
    Imagemagick='ImageMagick'; Winappdriver='WinAppDriver'; Androidextra='Android: эмулятор, платформы 35/36, build-tools 35/36, CMake'
    Npmtools='Node-инструменты: newman, lerna, parcel, yarn'; Fastlane='Fastlane'; Pulumi='Pulumi'
    Nvm='nvm-windows'; Pythons='Python (py launcher), PyPy, Poetry'; Phpextras='PHPUnit'; Codeql='CodeQL bundle (~1 ГБ)'
    Pwshmodules='PowerShell: модули Az, Microsoft.Graph, AWSPowerShell'; Security='trivy, grype, syft, cosign, hadolint, gitleaks'
    K8stools='k9s, argocd, flux, skaffold'; Iactools='tflint, terragrunt, terraform-docs, checkov'; Golangci='golangci-lint'
    Buildcache='sccache, ccache'; Webtools='pnpm, Deno, Bun'; Zig='Zig'; Erlang='Erlang + Elixir'; Flutter='Flutter / Dart'
    Playwright='Playwright + браузеры'; Docs='pandoc, graphviz, doxygen'; Latex='LaTeX (MiKTeX)'; Windowssdk='Windows SDK'
    Vs='Visual Studio 2022 Community (проверьте лицензию)'; Sqltools='sqlcmd, SqlPackage, OLE DB, mongosh'; Cosmosdb='Azure Cosmos DB Emulator'
    Servicefabric='Service Fabric Runtime + SDK'; Iedriver='IE Driver'; Wsl='WSL (нужна перезагрузка)'
}
if ($script:Lang -eq 'en') {
    $en = @{
        Installers='Installers: WiX v4+, NSIS, Inno Setup'; Ndk='Android NDK (includes Android SDK)'; Gradle='Gradle (includes JDK)'
        Haskell='Haskell: GHC, Cabal, Stack (via Chocolatey)'; Databases='PostgreSQL, MySQL, MongoDB (services disabled)'
        Webservers='nginx, Apache (via Chocolatey; services disabled)'; Azdevops='Azure CLI: azure-devops extension'
        Androidextra='Android: emulator, platforms 35/36, build-tools 35/36, CMake'; Npmtools='Node tools: newman, lerna, parcel, yarn'
        Codeql='CodeQL bundle (~1 GB)'; Pwshmodules='PowerShell: Az, Microsoft.Graph, AWSPowerShell modules'; Playwright='Playwright + browsers'
        Vs='Visual Studio 2022 Community (check the license)'; Wsl='WSL (reboot required)'
        Jdks='Temurin JDK (several versions)'; Dotnetall='.NET SDK (several versions)'
    }
    foreach ($k in $en.Keys) { $script:Stacks[$k] = $en[$k] }
}
$script:GroupEn = @{
    'Языки и рантаймы' = 'Languages and runtimes'; 'Сборка и компиляторы' = 'Build and compilers'; 'Контейнеры и облако' = 'Containers and cloud'
    'Базы и сервисы' = 'Databases and services'; 'Android и мобильные' = 'Android and mobile'; 'Браузеры и тесты' = 'Browsers and testing'
    'Установщики' = 'Installers'; 'Безопасность' = 'Security'; 'Инструменты' = 'Tools'
}
# ───────────────────────── версии: несколько рядом ─────────────────────────
# Стеки с выбором версий: VerOpts — что можно выбрать, VerSel — отмечено, VerDef — версия по умолчанию (PATH, py.ini, JAVA_HOME).
# В Prepare-Env.ps1 уходят как -PythonVersion '3.9,3.12' -PythonDefault 3.12. Пустой VerSel — прежнее поведение стека.
$script:VerOpts = [ordered]@{ Pythons = '3.8 3.9 3.10 3.11 3.12 3.13 3.14'; Node = '18 20 22 24 26'; Jdks = '8 11 17 21 25'; Go = '1.23 1.24 1.25 1.26 1.27'; Dotnetall = '6 8 9 10 11' }
$script:VerSel = @{ Pythons = @('3.9', '3.10', '3.11', '3.12', '3.13', '3.14'); Node = @('22', '24', '26'); Jdks = @('8', '11', '17', '21', '25'); Go = @('1.25', '1.26'); Dotnetall = @('8', '9', '10') }
$script:VerDef = @{ Pythons = '3.12'; Node = '24'; Jdks = '17'; Go = '1.26'; Dotnetall = '' }
$script:VerName = @{ Pythons = 'Python'; Node = 'Node.js'; Jdks = 'JDK'; Go = 'Go'; Dotnetall = '.NET' }
$script:VerParam = @{ Pythons = 'Python'; Node = 'Node'; Jdks = 'Java'; Go = 'Go'; Dotnetall = 'Dotnet' }
function Test-HasVers([string]$k) { $script:VerOpts.Contains($k) }
function Test-VerPartial([string]$k) {   # [+]: выбраны не все версии
    if (-not $script:VerOpts.Contains($k)) { return $false }
    @($script:VerSel[$k]).Count -lt @($script:VerOpts[$k] -split ' ').Count
}
function Test-VerOn([string]$k, [string]$v) { @($script:VerSel[$k]) -contains $v }
function Switch-Version([string]$k, [string]$v) {   # отметить/снять версию (порядок — как в VerOpts)
    $on = -not (Test-VerOn $k $v)
    $script:VerSel[$k] = @(($script:VerOpts[$k] -split ' ') | Where-Object -FilterScript { if ($_ -eq $v) { $on } else { Test-VerOn $k $_ } })
    if ($k -ne 'Dotnetall' -and -not (Test-VerOn $k $script:VerDef[$k])) {   # по умолчанию — новейшая из оставшихся
        $script:VerDef[$k] = $(if (@($script:VerSel[$k]).Count) { @($script:VerSel[$k])[-1] } else { '' })
    }
    if (@($script:VerSel[$k]).Count) { $script:Sel[$k] = $true }
}
function Set-DefaultVersion([string]$k, [string]$v) { if ($k -eq 'Dotnetall') { return }; if (-not (Test-VerOn $k $v)) { Switch-Version $k $v }; $script:VerDef[$k] = $v }
function Get-VerSummary([string]$k) {
    $s = @($script:VerSel[$k]); if (-not $s.Count) { return (T 'набор по умолчанию' 'default set') }
    $t = $s -join ' '; if ($k -ne 'Dotnetall' -and $script:VerDef[$k]) { $t += " *$($script:VerDef[$k])" }; return $t
}
function Get-StackLabel([string]$k) { if (Test-HasVers $k) { "$($script:Stacks[$k]) · $(Get-VerSummary $k)" } else { $script:Stacks[$k] } }
function Get-EnvArgs {   # аргументы Prepare-Env.ps1 по отметкам и версиям
    $e = @{}
    if (Test-AllSelected) { $e.Full = $true } else { foreach ($k in $script:Stacks.Keys) { if ($script:Sel[$k]) { $e[$k] = $true } } }
    foreach ($k in $script:VerOpts.Keys) {
        if (-not $script:Sel[$k] -or -not @($script:VerSel[$k]).Count) { continue }
        $p = $script:VerParam[$k]; $e["$($p)Version"] = (@($script:VerSel[$k]) -join ',')
        if ($k -ne 'Dotnetall' -and $script:VerDef[$k]) { $e["$($p)Default"] = $script:VerDef[$k] }
    }
    foreach ($k in $script:ScopeArgs.Keys) { $e[$k] = $script:ScopeArgs[$k] }
    return $e
}
# Экран версий в режиме «вопрос — ответ»: номер — переключить, dN — версия по умолчанию
function Show-VersionScreen([string]$k) {
    $opts = @($script:VerOpts[$k] -split ' ')
    while ($true) {
        Show-Header 3 "$(T 'Инструменты' 'Tools') · $($script:VerName[$k]) · $(T 'версии' 'versions')"
        for ($i = 0; $i -lt $opts.Count; $i++) {
            $m = if (Test-VerOn $k $opts[$i]) { 'x' } else { ' ' }
            Write-Host -Object ('  {0,2}) [{1}] {2} {3}' -f ($i + 1), $m, $script:VerName[$k], $opts[$i]) -NoNewline
            if ($k -ne 'Dotnetall' -and $opts[$i] -eq $script:VerDef[$k]) { Write-Host -Object "  * $(T 'по умолчанию' 'default')" -ForegroundColor White } else { Write-Host -Object '' }
        }
        Write-Host -Object ''; Write-Rule
        if ($k -eq 'Dotnetall') { Write-Hint (T 'Номер — отметить/снять (несколько через пробел) · Enter — назад' 'Number — toggle (several separated by spaces) · Enter — back') }
        else { Write-Hint (T 'Номер — отметить/снять (несколько через пробел) · dN — версия по умолчанию · Enter — назад' 'Number — toggle (several separated by spaces) · dN — default version · Enter — back') }
        $line = (Read-Host -Prompt ("> " + (T 'Выбор' 'Choice'))) -replace ',', ' '
        if (-not $line.Trim()) { return }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -match '^[dDвВ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $opts.Count) { Set-DefaultVersion $k $opts[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $opts.Count) { Switch-Version $k $opts[[int]$t - 1] }
        }
    }
}
function Get-GroupLabel([string]$g) { if ($script:Lang -eq 'en' -and $script:GroupEn.ContainsKey($g)) { $script:GroupEn[$g] } else { $g } }

# ───────────────────────── инструменты: группы ─────────────────────────
# Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» отмечен, только когда отмечены все пункты.
$script:Groups = [ordered]@{
    'Языки и рантаймы'     = 'Node Go Java Dotnet Rust Ruby Php Jdks Dotnetall Kotlin Swift Haskell Julia R Perl Miniconda Pythons Phpextras Zig Erlang'
    'Сборка и компиляторы' = 'BuildTools Vs Windowssdk Llvm Mingw Gradle Bazel Vcpkg Ant Sbt Buildcache Nvm Pipx Npmtools Webtools Chocolatey'
    'Контейнеры и облако'  = 'Docker Podman Cloud Terraform Packer Aws Azure Gcloud Bicep Azcopy Sam Kind Azdevops Pulumi K8stools Iactools Servicefabric'
    'Базы и сервисы'       = 'Databases Webservers Sqltools Cosmosdb'
    'Android и мобильные'  = 'Android Ndk Androidextra Fastlane Flutter'
    'Браузеры и тесты'     = 'Chrome Firefox Edge Webdrivers Selenium Playwright Iedriver Winappdriver'
    'Установщики'          = 'Installers Wix3'
    'Безопасность'         = 'Security Codeql'
    'Инструменты'          = ''
}
$script:Sel = @{}
function Initialize-Groups {
    $listed = ($script:Groups.Values | ForEach-Object -Process { $_ -split ' ' }) | Where-Object -FilterScript { $_ }
    $script:Groups['Инструменты'] = ((@($script:Stacks.Keys) | Where-Object -FilterScript { $listed -notcontains $_ }) -join ' ')
    foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel.ContainsKey($k)) { $script:Sel[$k] = $true } }   # по умолчанию отмечено всё
}
function Get-GroupKeys([string]$g) { @($script:Groups[$g] -split ' ' | Where-Object -FilterScript { $_ -and $script:Stacks.Contains($_) }) }
function Get-GroupState([string]$g) { $ks = Get-GroupKeys $g; $n = @($ks | Where-Object -FilterScript { $script:Sel[$_] }).Count; return @{ On = $n; Total = $ks.Count } }
function Get-GroupMark([string]$g) { $s = Get-GroupState $g; if ($s.On -eq $s.Total) { 'x' } elseif ($s.On -eq 0) { ' ' } else { '~' } }
function Switch-Group([string]$g) { $v = ((Get-GroupMark $g) -ne 'x'); foreach ($k in (Get-GroupKeys $g)) { $script:Sel[$k] = $v } }
function Test-AllSelected { foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel[$k]) { return $false } }; return $true }
function Get-SelectedCount { @($script:Stacks.Keys | Where-Object -FilterScript { $script:Sel[$_] }).Count }
function Get-ToolsSummary { if (Test-AllSelected) { "Full package ($(T 'все' 'all') $(Get-SelectedCount)) + $(T 'базовая группа' 'base group')" } else { "$(T 'выбрано' 'selected') $(Get-SelectedCount) / $($script:Stacks.Count) + $(T 'базовая группа' 'base group')" } }

function Show-GroupScreen([string]$g) {
    $keys = Get-GroupKeys $g
    while ($true) {
        Show-Header 3 "$(T "Инструменты" "Tools") · $(Get-GroupLabel $g)"
        $st = Get-GroupState $g
        Write-Host -Object ("  [{0}] {3} ({1}/{2})   " -f (Get-GroupMark $g), $st.On, $st.Total, (T 'Все в группе' 'All in group')) -NoNewline
        Write-Hint (T '«a» — отметить/снять все' '«a» — select/clear all')
        Write-Host -Object ''
        $colw = (Get-Width) - 6; $two = ((Get-Width) -ge 96); if ($two) { $colw = [int][Math]::Floor(((Get-Width) - 8) / 2) }
        $step = if ($two) { 2 } else { 1 }
        for ($i = 0; $i -lt $keys.Count; $i += $step) {
            $line = ''
            for ($n = $i; $n -lt $i + $step -and $n -lt $keys.Count; $n++) {
                $m = if ($script:Sel[$keys[$n]]) { 'x' } else { ' ' }
                $line += ('  {0,2}) [{1}] ' -f ($n + 1), $m) + (Get-Fit (Get-StackLabel $keys[$n]) ($colw - 10))
            }
            Write-Host -Object $line
        }
        Write-Host -Object ''; Write-Rule
        Write-Hint (T 'Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам' 'Number — toggle (several separated by spaces) · a — whole group · Enter — back to groups')
        if (@($keys | Where-Object -FilterScript { Test-HasVers $_ }).Count) { Write-Hint (T 'vN — выбрать версии (Python, Node.js, JDK, Go, .NET)' 'vN — choose versions (Python, Node.js, JDK, Go, .NET)') }
        $line = (Read-Host -Prompt ("> " + (T 'Выбор' 'Choice'))) -replace ',', ' '
        if (-not $line.Trim()) { return }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -in 'a', 'A', 'ф', 'Ф') { Switch-Group $g }
            elseif ($t -match '^[vVмМ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $keys.Count -and (Test-HasVers $keys[[int]$Matches[1] - 1])) { Show-VersionScreen $keys[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $keys.Count) { $k = $keys[[int]$t - 1]; $script:Sel[$k] = -not $script:Sel[$k] }
        }
    }
}
function Select-Tools {
    Initialize-Groups
    $names = @($script:Groups.Keys); $msg = ''
    while ($true) {
        Show-Header 3 (T 'Набор инструментов' 'Tool set')
        Write-Host -Object '  [x] ' -NoNewline -ForegroundColor DarkGray; Write-Host -Object (T 'Базовая группа' 'Base group') -NoNewline; Write-Host -Object (' — ' + (T 'Git, jq, CMake, Python, установка раннера (включено по умолчанию)' 'Git, jq, CMake, Python, runner install (enabled by default)')) -ForegroundColor DarkGray
        $m = if (Test-AllSelected) { 'x' } else { ' ' }
        Write-Host -Object ("   0) [{0}] Full package — {3}  ({4} {1}/{2})" -f $m, (Get-SelectedCount), $script:Stacks.Count, (T 'все группы целиком' 'all groups'), (T 'выбрано' 'selected'))
        Write-Host -Object ''
        for ($i = 0; $i -lt $names.Count; $i++) {
            $s = Get-GroupState $names[$i]
            Write-Host -Object ("  {0,2}) [{1}] {2} ({3}/{4})" -f ($i + 1), (Get-GroupMark $names[$i]), (Get-Fit (Get-GroupLabel $names[$i]) 26), $s.On, $s.Total)
        }
        Write-Host -Object ''; Write-Rule
        Write-Hint (T 'N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить' 'N — open group · tN — toggle whole group · 0 — Full package · Enter — continue')
        if ($msg) { Write-Warn $msg; $msg = '' }
        $line = (Read-Host -Prompt ("> " + (T 'Выбор' 'Choice'))) -replace ',', ' '
        if (-not $line.Trim()) { break }
        foreach ($t in ($line -split '\s+' | Where-Object -FilterScript { $_ })) {
            if ($t -eq '0') { $v = -not (Test-AllSelected); foreach ($k in $script:Stacks.Keys) { $script:Sel[$k] = $v } }
            elseif ($t -match '^[tTтТ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $names.Count) { Switch-Group $names[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $names.Count) { Show-GroupScreen $names[[int]$t - 1] }
            elseif ($t -in 'b', 'B') { $msg = (T 'Базовую группу снять нельзя' 'The base group cannot be cleared') }
            else { $msg = "$(T 'Неизвестный пункт' 'Unknown option'): $t" }
        }
    }
    $script:EnvArgs = Get-EnvArgs
}

# ───────────────────────── общий интерфейс шагов: TUI или «вопрос — ответ» ─────────────────────────
$script:TuiSteps = $script:StepNames
$script:UiInfo = New-Object -TypeName System.Collections.Generic.List[string]   # абзацы над списком/формой следующего экрана
# Шаг: '2' — новый экран с полосой шагов; '=2' — в обычном режиме продолжение того же экрана (подзаголовок)
function Show-PlainHead([string]$Step, [string]$Title) {
    if ($Step.StartsWith('=')) { Write-Host -Object ''; Write-Host -Object $Title -ForegroundColor White } else { Show-Header ([int]$Step) $Title }
    foreach ($l in $script:UiInfo) { Write-Hint $l }
    $script:UiInfo.Clear()
}
function Set-TuiScreen([string]$Step, [string]$Title, [string]$InfoColor = '') {
    $script:TuiStep = [int]($Step.TrimStart('=')); $script:TuiTitle = $Title
    $script:TuiInfo.Clear(); foreach ($l in $script:UiInfo) { Add-TuiInfo $l $InfoColor }; $script:UiInfo.Clear()
}
# Invoke-Menu ШАГ 'Заголовок' ПО_УМОЛЧАНИЮ @('ключ|текст|пояснение|off', ...) -> $script:MenuKey; $false — назад (Esc в TUI)
function Invoke-Menu([string]$Step, [string]$Title, [string]$Default, [string[]]$Items) {
    if ($script:Tui) {
        Set-TuiScreen $Step $Title
        $ok = Show-TuiMenu $Default $Items
        $script:TuiInfo.Clear(); return $ok
    }
    Show-PlainHead $Step $Title
    $valid = @()
    foreach ($it in $Items) {
        $p = $it.Split('|')
        if ($p.Count -gt 3 -and $p[3] -eq 'off') { continue }
        if ($p[0] -eq '-') { Write-Host -Object $p[1] -ForegroundColor White; continue }
        $valid += $p[0]
        $note = ''; if ($p.Count -gt 2 -and $p[2]) { $note = " ($($p[2]))" }
        Write-Host -Object "  $($p[0])) $($p[1])$note"
    }
    if (-not $Step.StartsWith('=')) { Write-Host -Object ''; Write-Rule }
    while ($true) {
        if ($Default) { $c = Read-Value (T 'Выбор' 'Choice') $Default } else { $c = Read-Value (T 'Выбор' 'Choice') -Required }
        if ($valid -contains $c) { $script:MenuKey = $c; return $true }
        Write-Warn "$(T 'Неизвестный пункт' 'Unknown option'): $c"
    }
}
# Invoke-Form ШАГ 'Заголовок' — поля из Add-FormField (см. Tui.ps1); $false — назад (Esc в TUI)
function Invoke-Form([string]$Step, [string]$Title) {
    if ($script:Tui) {
        Set-TuiScreen $Step $Title 'D'
        $ok = Show-TuiForm $Title
        $script:TuiInfo.Clear(); return $ok
    }
    Show-PlainHead $Step $Title
    while ($true) {
        for ($i = 0; $i -lt $script:Fields.Count; $i++) {
            if (-not (Test-FieldVisible $i)) { continue }
            $x = $script:Fields[$i]
            if ($x.Hint -and $x.Type -ne 'bool') { Write-Hint $x.Hint }
            switch ($x.Type) {
                'text' { $x.Value = Read-Value $x.Label ([string]$x.Value) -Required:$x.Required }
                'secret' {
                    if ($x.Required) { $x.Value = Read-Secret $x.Label }
                    else { $x.Value = ConvertTo-Plain (Read-Host -Prompt "> $($x.Label) $(T '(ввод скрыт, Enter — пропустить)' '(input hidden, Enter to skip)')" -AsSecureString) }
                }
                'name' { $x.Value = Read-RunnerName $x.Label }
                'bool' { $x.Value = Read-YesNo $x.Label ([bool]$x.Value) }
                'choice' {
                    while ($true) {
                        $v = Read-Value "$($x.Label) ($($x.Options))" ([string]$x.Value)
                        if ($x.Options.Split('/') -contains $v) { $x.Value = $v; break }
                        Write-Warn "$(T 'Допустимо' 'Allowed'): $($x.Options)"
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
# Да/нет: в TUI — экран с выбором, иначе вопрос (y/N)
function Invoke-Confirm([string]$Title, [string]$Text, [bool]$Default = $false) {
    if ($script:Tui) { $script:TuiStep = 0; return (Show-TuiConfirm $Title $Text $Default) }
    Write-Warn $Text
    return (Read-YesNo $Title $Default)
}
# Сообщение: в TUI — экран с Enter, иначе серые строки
function Show-Note([string]$Title, [string[]]$Lines) {
    if ($script:Tui) { Show-TuiMessage $Title $Lines } else { foreach ($l in $Lines) { Write-Hint $l } }
}
# Вспомогательное действие во время мастера (установить/запустить Docker Desktop, WSL): в TUI — отдельным процессом
# с экраном хода, иначе — прямо здесь. $Code — текст PowerShell для дочернего процесса (Common.ps1 уже подключён).
function Invoke-HelperTask([string]$Title, [string]$Code, [scriptblock]$Plain) {
    if (-not $script:Tui) { return [bool](& $Plain) }
    Initialize-Pg @($Title)
    $ok = Start-PgPhase 0 ". '$($script:WinDirQ)\Common.ps1'`n$Code"
    Show-PgFinish $(if ($ok) { T 'Готово' 'Done' } else { T 'Не получилось' 'Failed' })
    return $ok
}

# ───────────────────────── инструменты: дерево групп (TUI) ─────────────────────────
$script:Exp = @{}; $script:ExpK = @{}   # ExpK — раскрытые списки версий у стеков
function Update-ToolRows {
    $rows = New-Object -TypeName System.Collections.Generic.List[string]
    $rows.Add('base'); $rows.Add('full')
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
    $script:TuiStep = 3; $script:TuiTitle = T 'Набор инструментов' 'Tool set'
    $script:TuiInfo.Clear(); Add-TuiInfo (T 'Отметьте группы или отдельные инструменты. Базовая группа ставится всегда. У стека с > стрелкой -> раскрываются версии, d — версия по умолчанию.' 'Select groups or single tools. The base group is always installed. For a stack marked > the -> key opens its versions, d sets the default version.') 'D'
    $script:TuiFoot = T 'Пробел — отметить · <- -> — раскрыть · d — по умолчанию · a — всё · +/- — все группы · Enter — далее · Esc — назад' 'Space — toggle · <- -> — expand · d — default version · a — all · +/- — all groups · Enter — next · Esc — back'
    Update-ToolRows
    $row = { param($i)
        $r = $script:TRows[$i]
        if ($r -eq 'base') { return @{ Mark = '[x]'; MC = 'D'; Off = $true; Text = (T 'Базовая группа — Git, jq, CMake, Python, установка раннера' 'Base group — Git, jq, CMake, Python, runner install'); Note = (T 'включено по умолчанию' 'enabled by default') } }
        if ($r -eq 'full') { return @{ Mark = $(if (Test-AllSelected) { '[x]' } else { '[ ]' }); Text = "Full package — $(T 'все группы целиком' 'all groups')"; Note = "$(T 'выбрано' 'selected') $(Get-SelectedCount)/$($script:Stacks.Count)" } }
        if ($r.StartsWith('g:')) {
            $g = $r.Substring(2); $s = Get-GroupState $g
            $arrow = $(if ($script:Exp[$g]) { 'v' } else { '>' })
            return @{ Mark = "[$(Get-GroupMark $g)]"; Text = "$arrow $(Get-GroupLabel $g)"; Note = "$($s.On)/$($s.Total)" }
        }
        if ($r.StartsWith('v:')) {
            $p = $r.Split('|'); $k = $p[1]; $v = $p[2]
            $h = @{ Mark = $(if (Test-VerOn $k $v) { '        [x]' } else { '        [ ]' }); Text = "$($script:VerName[$k]) $v" }
            if ($k -ne 'Dotnetall' -and $v -eq $script:VerDef[$k]) { $h.Note = "* $(T 'по умолчанию' 'default')" }
            return $h
        }
        $k = $r.Split('|')[1]
        $h = @{ Mark = $(if (-not $script:Sel[$k]) { '    [ ]' } elseif (Test-VerPartial $k) { '    [+]' } else { '    [x]' }); Text = $script:Stacks[$k] }
        if (Test-HasVers $k) { $h.Text = $(if ($script:ExpK[$k]) { 'v ' } else { '> ' }) + $h.Text; $h.Note = Get-VerSummary $k }
        return $h
    }
    $keys = {
        $r = $script:TRows[$script:Cur]
        switch ($script:Key) {
            'ENTER' { return 1 }
            'ESC' { return 2 }
            'SPACE' {
                if ($r -eq 'full') { $v = -not (Test-AllSelected); foreach ($k in @($script:Stacks.Keys)) { $script:Sel[$k] = $v } }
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
                elseif ($script:KCh -in 'a', 'A', 'ф', 'Ф') { $v = -not (Test-AllSelected); foreach ($k in @($script:Stacks.Keys)) { $script:Sel[$k] = $v } }
                elseif ($script:KCh -in '+', '=') { foreach ($g in $script:Groups.Keys) { $script:Exp[$g] = $true }; Update-ToolRows }
                elseif ($script:KCh -in '-', '_') {
                    if ($r.StartsWith('k:') -or $r.StartsWith('v:')) { $r = 'g:' + $r.Substring(2).Split('|')[0] }
                    foreach ($g in @($script:Groups.Keys)) { $script:Exp[$g] = $false }; $script:ExpK = @{}; Update-ToolRows; Find-ToolRow $r
                }
            }
        }
        return 0
    }
    $ok = Show-TuiList $row $script:TRows.Count $keys 1
    $script:TuiFoot = ''; $script:TuiInfo.Clear()
    if (-not $ok) { return $false }
    $script:EnvArgs = Get-EnvArgs
    return $true
}
# Шаг «Инструменты»: в TUI — дерево с чекбоксами, иначе прежний экран с номерами групп. $false — назад.
function Step-Tools {
    while ($true) {
        if ($script:Tui) { if (-not (Select-ToolsTui)) { return $false } } else { Select-Tools }
        if (Step-Scope) { $script:EnvArgs = Get-EnvArgs; return $true }
    }
}

# ───────────────────────── шаги мастера ─────────────────────────
$script:W = @{}    # состояние мастера
# Путь «по ссылке»: ссылка или owner/repo -> площадка, сервер, имя раннера, папка ($w.Repo, $w.Sys). $false — назад.
function Step-Repo {
    $w = $script:W
    while ($true) {
        Reset-Form
        Add-FormField text (T 'Ссылка на репозиторий или организацию' 'Repository or organization link') ([string]$w.RepoRef) -Required -Hint 'https://github.com/owner/repo · https://github.com/ORG · https://gitlab.com/groups/GROUP · https://gitea.example.com/owner/repo · owner/repo · ORG'
        Add-FormField choice (T 'Сервис' 'Service') $(if ($w.RepoHint) { $w.RepoHint } else { 'auto' }) -Options 'auto/github/gitlab/gitea' -Hint (T 'auto — по ссылке; короткая форма owner/repo или ORG — GitHub. Для своего сервера с «безликим» адресом выберите явно.' 'auto — from the link; the short forms owner/repo and ORG mean GitHub. For a self-hosted server with a neutral host name choose explicitly.')
        Add-FormField bool (T 'Организация' 'Organization') ([bool]$w.RepoOrg) -Hint (T 'Раннер организации (группы GitLab): его видят все её репозитории; нужен владелец организации. Без галочки ссылка на организацию (ORG, /orgs/ORG, /groups/ГРУППА) тоже распознаётся; для группы GitLab с подгруппами отметьте.' 'An organization (GitLab group) runner: all its repositories see it; the organization owner is needed. Unchecked, an organization link (ORG, /orgs/ORG, /groups/GROUP) is still recognized; for a GitLab group with subgroups, check it.')
        $script:FormCheck = {
            $r = ConvertFrom-RepoRef ([string]$script:Fields[0].Value) ([string]$script:Fields[1].Value) $(if ($script:Fields[2].Value) { 'org' } else { '' })
            if ($r.Ok) { return $true }
            $script:FormErr = $r.Err; $script:FormFocus = $(if ($r.Err -like '*GitHub, GitLab*') { 1 } else { 0 }); return $false
        }
        if (-not (Invoke-Form '1' (T 'Репозиторий или организация' 'Repository or organization'))) { return $false }
        $w.RepoRef = [string](Get-FieldValue 0); $w.RepoHint = [string](Get-FieldValue 1); $w.RepoOrg = [bool](Get-FieldValue 2)
        $r = ConvertFrom-RepoRef $w.RepoRef $w.RepoHint $(if ($w.RepoOrg) { 'org' } else { '' })
        if (-not $r.Ok) { continue }
        $w.Repo = $r
        $w.Sys = @{ github = '1'; gitlab = '2'; gitea = '3' }[$r.Plat]
        return $true
    }
}
# Подпапка Docker-режима (решение владельца): Windows-контейнер — docker-win, Linux-контейнер — docker; нативно — нет
function Get-DockerSubText($Place) { if ($Place.Mode -ne 'Docker') { return '' }; if ($Place.ContainerOs -eq 'Windows') { return '\docker-win' }; return '\docker' }
# «Что получилось из ссылки» — после выбора способа установки: каталог уже с подпапкой режима. $false — «Изменить ссылку».
function Show-RepoConfirm($Place) {
    $r = $script:W.Repo
    $svc = @{ github = 'GitHub'; gitlab = 'GitLab'; gitea = 'Gitea / Forgejo' }[$r.Plat]
    $mode = $(if ($Place.Mode -ne 'Docker') { T 'нативно (служба / задача планировщика)' 'native (service / scheduled task)' } elseif ($Place.ContainerOs -eq 'Windows') { T 'Docker: Windows-контейнер' 'Docker: Windows container' } else { T 'Docker: Linux-контейнер' 'Docker: Linux container' })
    foreach ($l in @("$(T 'Сервис' 'Service'): $svc", "$(T 'Сервер' 'Server'): $($r.Server)", "$(T 'Регистрация' 'Registration'): $(Get-RepoTargetDesc $r)", "$(T 'Способ' 'Mode'): $mode",
            "$(T 'Имя раннера' 'Runner name'): $($r.Name)", "$(T 'Каталог' 'Directory'): ~\git-runner\$($r.Name)\$($r.Plat)$(Get-DockerSubText $Place)")) { $script:UiInfo.Add($l) }
    if (-not (Invoke-Menu '=2' (T 'Что получилось из ссылки' 'What the link gives') '1' @("1|$(T 'Продолжить' 'Continue')||", "2|$(T 'Изменить ссылку' 'Change the link')||"))) { return $false }
    return ($script:MenuKey -eq '1')
}
# «репозиторий o/r», «проект g/p», «организация ORG», «группа G» — для экранов и сводки
function Get-RepoTargetDesc($R) {
    if ($R.Kind -eq 'org') { if ($R.Plat -eq 'gitlab') { return "$(T 'группа' 'group') $($R.Path)" } else { return "$(T 'организация' 'organization') $($R.Path)" } }
    if ($R.Plat -eq 'gitlab') { return "$(T 'проект' 'project') $($R.Path)" }
    return "$(T 'репозиторий' 'repository') $($R.Path)"
}
# Шаг 1: площадка и действие. $false — выход.
# Удаление найденного раннера (Uninstall.ps1 -Action List): $w.Action = 'uninst', $w.RemSel, $w.RemArgs
function Step-PickRunner {
    $w = $script:W
    $rs = @(Invoke-TuiBusy (T 'Поиск установленных раннеров' 'Looking for installed runners') { Get-InstalledRunners }); $items = @(); $i = 0
    foreach ($r in $rs) { $i++; $items += "$i|$($r.Platform) · $($r.Mode) · $(if ($r.User) { $r.User } else { 'LocalSystem' })|$($r.Dir)|" }
    if (-not $rs.Count) { $script:UiInfo.Add((T 'Установленные раннеры не найдены (ищутся в ~\runner и ~\git-runner всех профилей и в реестре runner-setup).' 'No installed runners found (searched in ~\runner and ~\git-runner of all profiles and in the runner-setup registry).')) }
    $items += "m|$(T 'Указать вручную (площадка, учётная запись, каталог)' 'Enter manually (platform, account, directory)')||"
    if (-not (Invoke-Menu '1' (T 'Какой раннер удалить?' 'Which runner to remove?') $(if ($rs.Count) { '1' } else { 'm' }) $items)) { return $false }
    if ($script:MenuKey -eq 'm') { return $true }
    $sel = $rs[[int]$script:MenuKey - 1]
    $w.Action = 'uninst'; $w.RemSel = $sel; $w.RemArgs = @{ Action = 'Runner'; Target = $sel.Dir; Yes = $true }
    Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    if (-not (Invoke-Confirm (T 'Удалить каталог?' 'Delete the directory?') "$(T 'Удалить вместе с раннером и его каталог' 'Delete the runner directory too'): $($sel.Dir)" $true)) { $w.RemArgs.KeepDir = $true }
    if ($sel.Platform -eq 'github') {
        Reset-Form
        $script:UiInfo.Add((T 'Без токена раннер удаляется только на этой машине; регистрацию тогда удалите в Settings -> Actions -> Runners.' 'Without a token the runner is removed on this machine only; then delete the registration in Settings -> Actions -> Runners.'))
        Add-FormField secret (T 'Remove-токен GitHub (можно пусто)' 'GitHub remove token (may be empty)') '' -Hint (T 'Ввод скрыт.' 'Input is hidden.')
        if (-not (Invoke-Form '=1' (T 'Токен удаления' 'Removal token'))) { return $false }
        $t = [string](Get-FieldValue 0)
        if ($t) { $env:RUNNER_TOKEN = $t } else { $w.RemArgs.Local = $true }
    }
    return $true
}
# Удаление окружения раннера: найти, что поставил runner-setup (Uninstall.ps1 -Action Items: раннеры, инструменты по шагам,
# служебные файлы, логи), отметить пункты (по умолчанию — всё), затем план (-Action All -Only … -DryRun).
# Выход: $w.Action = 'purge', $w.PurgeArgs, $w.PurgePlan. $false — назад.
function Step-PurgeAll {
    $w = $script:W
    $w.Action = 'purge'
    $lines = @(Invoke-TuiBusy (T 'Поиск того, что поставил runner-setup' 'Looking for what runner-setup installed') { Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WinDir\Uninstall.ps1" -Action Items } -NoStderr })
    $script:PItems = @($lines | Where-Object -FilterScript { $_ -match "^(runner:|tool:|own|logs)[^`t]*`t" } | ForEach-Object -Process { $f = $_ -split "`t"; [pscustomobject]@{ Key = $f[0]; Label = $f[1]; Note = $(if ($f.Count -gt 2) { $f[2] } else { '' }); On = $true } })
    if (-not $script:PItems.Count) {
        $script:UiInfo.Add((T 'runner-setup ничего не записал на этой машине (или установка была до появления журналов).' 'runner-setup has recorded nothing on this machine (or the install predates install logs).'))
        [void](Invoke-Menu '1' (T 'Удаление окружения раннера' 'Remove the runner environment') '0' @("0|$(T 'Назад' 'Back')||"))
        return $false
    }
    while ($true) {
        if (-not (Select-PurgeItems)) { return $false }
        $on = @($script:PItems | Where-Object -FilterScript { $_.On })
        if ($on.Count) { break }
        Write-Warn (T 'Ничего не отмечено' 'Nothing is marked')
    }
    $w.PurgeArgs = @{ Action = 'All'; Yes = $true; Local = $true }
    if ($on.Count -lt $script:PItems.Count) { $w.PurgeArgs.Only = (@($on | ForEach-Object -Process { $_.Key }) -join ',') }   # всё отмечено — как прежнее «удалить всё»
    if (-not (Invoke-Confirm (T 'Удалить и пакеты?' 'Remove packages too?') (T 'Удалять пакеты winget, которые поставил runner-setup (только те, которых не было до установки)?' 'Remove winget packages installed by runner-setup (only those that were not there before)?') $true)) { $w.PurgeArgs.KeepPackages = $true }
    $pa = @('-Action', 'All', '-DryRun', '-Local')   # план: те же пункты, без удаления
    if ($w.PurgeArgs.Only) { $pa += @('-Only', $w.PurgeArgs.Only) }
    if ($w.PurgeArgs.KeepPackages) { $pa += '-KeepPackages' }
    $w.PurgePlan = @(Invoke-TuiBusy (T 'Сбор списка того, что будет удалено' 'Collecting what will be removed') { Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WinDir\Uninstall.ps1" @pa } })
    return $true
}
# Отметить пункты: TUI — список с чекбоксами (строка 0 — «всё»), иначе номера через пробел. $false — назад.
function Select-PurgeItems {
    $title = T 'Удаление окружения раннера' 'Remove the runner environment'
    if ($script:Tui) {
        $script:TuiStep = 1; $script:TuiTitle = $title
        $script:TuiInfo.Clear(); Add-TuiInfo (T 'Найдено, что поставил runner-setup. Отметьте, что удалить. Пакет или путь, нужный и неотмеченному шагу, останется.' 'What runner-setup installed. Mark what to remove. A package or path that an unmarked step also needs is kept.') 'D'
        $script:TuiFoot = T 'Пробел — отметить · a — всё · Enter — далее · Esc — назад' 'Space — toggle · a — all · Enter — next · Esc — back'
        $row = { param($i)
            $all = -not @($script:PItems | Where-Object -FilterScript { -not $_.On }).Count
            if ($i -eq 0) { return @{ Mark = $(if ($all) { '[x]' } else { '[ ]' }); Text = (T 'Всё найденное' 'Everything found'); Note = "$($script:PItems.Count)" } }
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
        $a = Read-Host -Prompt "> $(T 'Номера через пробел (Enter — всё, 0 — назад)' 'Numbers separated by spaces (Enter — all, 0 — back)')"
        if ($a -eq '0') { return $false }
        if (-not $a) { foreach ($it in $script:PItems) { $it.On = $true }; return $true }
        $nums = @($a -split '[ ,]+' | Where-Object -FilterScript { $_ })
        $bad = @($nums | Where-Object -FilterScript { $_ -notmatch '^\d+$' -or [int]$_ -lt 1 -or [int]$_ -gt $script:PItems.Count })
        if ($bad.Count) { Write-Warn "$(T 'Неизвестный номер' 'Unknown number'): $($bad -join ' ')"; continue }
        foreach ($it in $script:PItems) { $it.On = $false }
        foreach ($n in $nums) { $script:PItems[[int]$n - 1].On = $true }
        return $true
    }
}
# Область установки инструментов: все пользователи или один -> $script:ScopeArgs. «Только для пользователя» — это
# учётная запись, выбранная для раннера (шаг «Пользователь»), а не тот, кто запустил меню; в «Подготовке окружения»
# без раннера — текущий пользователь. У служебной учётной записи (NT SERVICE / NETWORK SERVICE), SYSTEM и в Docker-режиме
# своего профиля пользователя нет: там только «для всех пользователей».
$script:ScopeArgs = @{}
function Get-ScopeUser {
    $w = $script:W
    if ($w.Action -eq 'prepare') { return "$env:USERDOMAIN\$env:USERNAME" }
    if ($w.Place -and $w.Place.RunAs -eq 'User' -and $w.Place.ServiceUser) { return [string]$w.Place.ServiceUser }
    return ''
}
# Привести $script:ScopeArgs к выбранной учётной записи (после смены пользователя из сводки и т. п.)
function Sync-ScopeArgs {
    if ($script:ScopeArgs.Scope -ne 'User') { return }
    $u = Get-ScopeUser
    $script:ScopeArgs = if ($u) { @{ Scope = 'User'; ScopeUser = $u } } else { @{ Scope = 'All' } }
    $script:EnvArgs = Get-EnvArgs
}
function Step-Scope {
    $u = Get-ScopeUser
    $script:UiInfo.Add((T 'Для одного пользователя инструменты ставятся в его профиль (runner-tools, hostedtoolcache), переменные и PATH — его.' 'For one user, tools go to the profile (runner-tools, hostedtoolcache), with the user''s own variables and PATH.'))
    $script:UiInfo.Add((Get-ScopeMachineText))
    if ($u -and $script:W.Action -eq 'install') {
        $script:UiInfo.Add((T "Пользователь — учётная запись, от которой будет работать раннер: $u. Если у неё ещё нет профиля, он будет создан." "The user is the account the runner will run as: $u. If it has no profile yet, one is created."))
    } elseif (-not $u) {
        $script:UiInfo.Add((T 'Раннер работает от служебной или системной учётной записи (или в Docker): своего профиля у неё нет, поэтому инструменты ставятся для всех пользователей.' 'The runner runs as a service or system account (or in Docker): it has no user profile, so the tools are installed for all users.'))
    }
    $def = $(if ($u -and $script:ScopeArgs.Scope -eq 'User') { '2' } else { '1' })
    $shown = $(if ($u) { $u } else { T '(нет: служебная учётная запись)' '(none: service account)' })
    if (-not (Invoke-Menu '=3' (T 'Для кого ставить инструменты?' 'Install tools for whom?') $def @(
            "1|$(T 'Для всех пользователей' 'For all users')|C:\, C:\hostedtoolcache|",
            "2|$(T 'Только для пользователя' 'Only for user') $shown|$(T 'профиль пользователя' 'user profile')|$(if (-not $u) { 'off' })"))) { return $false }
    $script:ScopeArgs = if ($script:MenuKey -eq '2' -and $u) { @{ Scope = 'User'; ScopeUser = $u } } else { @{ Scope = 'All' } }
    return $true
}
# Оценка места: Prepare-Env.ps1 -Estimate (+ раннер) -> строка для сводки
function Get-SpaceDesc {
    $w = $script:W
    $ea = @{}; foreach ($k in $script:EnvArgs.Keys) { $ea[$k] = $script:EnvArgs[$k] }
    $ea.Estimate = $true
    if ($w.Action -eq 'install' -and $w.DirDesc) {
        $mb = (Get-SizeOf "runner-$($w.Plat)") + (Get-SizeOf 'runner-work'); if ($w.Place.Mode -eq 'Docker') { $mb += Get-SizeOf 'runner-docker' }
        $ea.EstimateExtra = "$($w.DirDesc)|$mb"
    }
    # дочерний процесс: stderr — строки, а не исключение (иначе любая ошибка оценки роняла всё меню)
    $out = @(Invoke-NativeText { & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $ea)" } | ForEach-Object -Process { $_.Trim() } | Where-Object -FilterScript { $_ })
    $code = $LASTEXITCODE
    if ($code -notin 0, 5) { return (T 'оценка не получена: ' 'estimate unavailable: ') + $(if ($out) { $out[0] } else { "exit $code" }) }
    $d = (@($out | Select-Object -Skip 1) -replace '\s+', ' ') -join '; '
    if ($code -eq 5) { $d = (T 'НЕ ХВАТАЕТ — установка остановится: ' 'NOT ENOUGH — the install will stop: ') + $d }
    return $d
}

# Папка логов: открыть в проводнике (создать, если ещё нет), показать последние файлы
function Open-LogFolder {
    $dir = Join-Path -Path $env:TEMP -ChildPath 'runner-setup'
    if (-not (Test-Path -Path $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
    $opened = $false
    try { Start-Process -FilePath 'explorer.exe' -ArgumentList $dir; $opened = $true } catch { $opened = $false }
    $files = @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue | Sort-Object -Property LastWriteTime -Descending | Select-Object -First 12 | ForEach-Object -Process { "  $($_.Name)" })
    $text = @("$(T 'Папка логов:' 'Log folder:') $dir")
    if ($opened) { $text += (T 'Открыта в проводнике.' 'Opened in Explorer.') }
    if ($script:Tui) { Show-TuiMessage (T 'Логи установки' 'Install logs') ($text + $files) }
    else { Write-Host -Object ''; foreach ($l in ($text + $files)) { Write-Host -Object $l } }
}
function Step-Platform {
    $w = $script:W
    while ($true) {
        $w.Repo = $null
        # Главное меню (решение владельца): пункты GitHub/GitLab/Gitea «вручную» убраны — площадку, сервер и токен
        # (в т.ч. токен self-hosted раннера, введённый вручную) задаёт путь «r». Номера на экране -> внутренние:
        # 1 -> 4 (окружение), 2 -> 6 (WSL), 3 -> 5 (удаление раннеров), 4 -> 7 (удаление окружения), 5 -> 8 (логи).
        $ok = Invoke-Menu '1' (T 'Что делаем?' 'What are we doing?') 'r' @(
            "r|$(T 'Начать подготовку раннера' 'Start runner setup')|$(T 'GitHub, GitLab, Gitea: ссылка на репозиторий или организацию' 'GitHub, GitLab, Gitea: repository or organization link')|",
            "1|$(T 'Подготовка окружения для раннера' 'Prepare the environment for a runner')|$(T 'инструменты без регистрации раннера' 'tools without registering a runner')|",
            "2|$(T 'Раннер внутри WSL (Linux в Windows)' 'Runner inside WSL (Linux on Windows)')||",
            "3|$(T 'Удаление раннеров' 'Remove runners')||",
            "4|$(T 'Удаление окружения раннера' 'Remove the runner environment')|$(T 'найти установленное и выбрать, что удалить' 'find what is installed and pick what to remove')|",
            "5|$(T 'Открыть папку логов' 'Open the log folder')|$(Join-Path -Path $env:TEMP -ChildPath 'runner-setup')|",
            "0|$(T 'Выход' 'Exit')||")
        if (-not $ok -or $script:MenuKey -eq '0') { return $false }
        $c = @{ '1' = '4'; '2' = '6'; '3' = '5'; '4' = '7'; '5' = '8' }[$script:MenuKey]; if (-not $c) { $c = $script:MenuKey }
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
            if (-not (Invoke-Menu '=1' (T 'Какой раннер удалить?' 'Which runner to remove?') '' @('1|GitHub||', '2|GitLab||', '3|Gitea||'))) { continue }
            $w.Sys = $script:MenuKey
        }
        $w.Plat = @{ '1' = 'github'; '2' = 'gitlab'; '3' = 'gitea' }[$w.Sys]
        $w.Script = @{ '1' = 'GitHub-Runner.ps1'; '2' = 'GitLab-Runner.ps1'; '3' = 'Gitea-Runner.ps1' }[$w.Sys]
        return $true
    }
}

# Пароль текущего/существующего пользователя: вводится скрыто и сразу проверяется (LogonUser), три попытки
function Read-AccountPassword([string]$User) {
    $script:PwTries = 0
    Reset-Form
    Add-FormField secret "$(T 'Пароль учётной записи' 'Account password') $User" '' -Required -Hint (T 'Нужен службе раннера; проверяется сразу (вход через LogonUser), три попытки.' 'Needed by the runner service; verified right away (LogonUser), three attempts.')
    $script:PwUser = $User
    $script:FormCheck = {
        $pw = [string]$script:Fields[0].Value
        if (Invoke-TuiBusy (T 'Проверка пароля' 'Checking the password') { Test-WindowsLogon $script:PwUser $pw }) { return $true }
        $script:PwTries++; $script:Fields[0].Value = ''; $script:Fields[0].Pos = 0
        if ($script:PwTries -ge 3) { Stop-Tui; throw (T "Не удалось войти от имени $($script:PwUser)" "Could not log in as $($script:PwUser)") }
        $script:FormErr = T "Не удалось войти от имени $($script:PwUser): неверный пароль или учётная запись недоступна (попытка $($script:PwTries) из 3)" "Could not log in as $($script:PwUser): wrong password or account unavailable (attempt $($script:PwTries) of 3)"
        $script:FormFocus = 0
        return $false
    }
    if (-not (Invoke-Form '=2' (T 'Пароль учётной записи' 'Account password'))) { return $false }
    $env:RUNNER_SERVICE_PASSWORD = [string](Get-FieldValue 0); $script:W.PwState = 'verified'
    if (-not $script:Tui) { Write-Step (T "Вход от имени $User проверен" "Login as $User verified") }
    return $true
}
# Новый пользователь и его права
function Read-NewUser {
    $w = $script:W
    Reset-Form
    Add-FormField text (T 'Имя нового пользователя' 'New user name') $(if ($w.NewName) { $w.NewName } else { 'runner' }) -Required -Hint (T 'Латинские буквы, цифры, _ . - (до 20 символов).' 'Latin letters, digits, _ . - (up to 20 characters).')
    Add-FormField secret (T 'Пароль' 'Password') '' -Required
    Add-FormField secret (T 'Повторите пароль' 'Repeat password') '' -Required
    Add-FormField bool (T 'Администратор (Administrators)' 'Administrator (Administrators)') ([bool]$w.NewAdmin)
    Add-FormField bool (T 'Группа docker-users' 'docker-users group') $(if ($null -eq $w.NewDocker) { $true } else { [bool]$w.NewDocker }) -Hint (T 'Работа с Docker Desktop. Право «Вход в качестве службы» выдаётся всегда.' 'Work with Docker Desktop. The "Log on as a service" right is always granted.')
    $script:FormCheck = {
        $n = [string]$script:Fields[0].Value
        if ($n -notmatch '^[A-Za-z0-9_.-]{1,20}$') { $script:FormErr = T 'Допустимо: латинские буквы, цифры, _ . - (до 20 символов)' 'Allowed: Latin letters, digits, _ . - (up to 20 characters)'; $script:FormFocus = 0; return $false }
        if (Get-LocalUser -Name $n -ErrorAction SilentlyContinue) { $script:FormErr = T "Пользователь $n уже существует — выберите «существующего» или другое имя" "User $n already exists — choose an existing user or another name"; $script:FormFocus = 0; return $false }
        if ([string]$script:Fields[1].Value -cne [string]$script:Fields[2].Value) { $script:FormErr = T 'Пароли не совпали' 'Passwords do not match'; $script:Fields[2].Value = ''; $script:Fields[2].Pos = 0; $script:FormFocus = 2; return $false }
        return $true
    }
    if (-not (Invoke-Form '=2' (T 'Новый пользователь и его права' 'New user and its rights'))) { return $false }
    $w.NewName = [string](Get-FieldValue 0); $w.NewPassword = [string](Get-FieldValue 1)
    $w.NewAdmin = [bool](Get-FieldValue 3); $w.NewDocker = [bool](Get-FieldValue 4)
    return $true
}
# Существующий локальный пользователь: в TUI — список, в обычном режиме — номер или имя
function Select-ExistingUser {
    $names = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.Enabled } | ForEach-Object -Process { $_.Name })
    if ($script:Tui) {
        $items = @(for ($i = 0; $i -lt $names.Count; $i++) { "$($i + 1)|$($names[$i])||" }) + @("m|$(T 'Ввести имя вручную (можно DOMAIN\user)' 'Enter a name manually (DOMAIN\user allowed)')$($script:Sym.Ell)||")
        if (-not (Invoke-Menu '2' (T 'Существующие пользователи' 'Existing users') '1' $items)) { return $null }
        if ($script:MenuKey -ne 'm') { return $names[[int]$script:MenuKey - 1] }
        Reset-Form; Add-FormField text (T 'Пользователь' 'User') '' -Required
        if (-not (Invoke-Form '2' (T 'Имя пользователя' 'User name'))) { return $null }
        return [string](Get-FieldValue 0)
    }
    if ($names.Count) {
        Write-Host -Object ''; Write-Host -Object (T 'Существующие пользователи:' 'Existing users:') -ForegroundColor White
        for ($i = 0; $i -lt $names.Count; $i++) { Write-Host -Object ("  {0,2}) {1}" -f ($i + 1), $names[$i]) }
        Write-Hint (T 'Номер из списка или имя пользователя (можно DOMAIN\user).' 'A number from the list or a user name (DOMAIN\user is allowed).')
    }
    $u = Read-Value (T 'Пользователь' 'User') $(if ($names.Count) { $names[0] } else { '' }) -Required
    if ($u -match '^\d+$' -and [int]$u -ge 1 -and [int]$u -le $names.Count) { $u = $names[[int]$u - 1] }
    return $u
}
# Пользователь: служебная учётная запись (по умолчанию) / системная / текущий / существующий / новый с нужными правами.
# $p.RunAs: Virtual | System | User (+ $p.ServiceUser). $false — назад.
function Step-User([hashtable]$p) {
    $w = $script:W
    $cur = "$env:USERDOMAIN\$env:USERNAME"
    $svcName = $(if ($w.Sys -eq '3') { T 'NETWORK SERVICE с SID задачи' 'NETWORK SERVICE with a task SID' } else { "NT SERVICE\<$(T 'служба раннера' 'runner service')>" })
    :userLoop while ($true) {
        $w.UserKind = 'virtual'; $p.RunAs = 'Virtual'; $p.Remove('ServiceUser')
        Remove-Item -Path Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue
        $script:UiInfo.Add((T 'Служебная учётная запись не имеет пароля и прав администратора: права на каталог раннера выдаются ей явно. Одноразовые раннеры и Gitea работают как задача планировщика — там это NETWORK SERVICE с собственным SID задачи.' 'The service account has no password and no admin rights: it gets explicit rights on the runner directory. Ephemeral runners and Gitea run as a scheduled task: there it is NETWORK SERVICE with its own task SID.'))
        $ok = Invoke-Menu '=2' (T 'Пользователь (учётная запись службы), от которого работает раннер' 'User (service account) the runner runs as') '1' @(
            "1|$(T 'Служебная учётная запись' 'Service account'): $svcName|$(T 'по умолчанию, без пароля и без прав администратора' 'default, no password and no admin rights')|",
            "2|$(T 'Системная учётная запись' 'System account'): NT AUTHORITY\SYSTEM|$(T 'полный доступ к хосту — не рекомендуется' 'full access to the host: not recommended')|",
            "3|$(T 'Текущий пользователь' 'Current user'): $cur|$(T 'не рекомендуется: задания видят его файлы и ключи' 'not recommended: jobs see the user''s files and keys')|",
            "4|$(T 'Выбрать существующего локального пользователя' 'Choose an existing local user')||",
            "5|$(T 'Создать нового с нужными правами' 'Create a new user with the required rights')||$(if ($w.Action -ne 'install') { 'off' })")
        if (-not $ok) { return $false }
        switch ($script:MenuKey) {
            '1' { return $true }
            '2' {
                if ($w.Action -eq 'install' -and -not (Invoke-Confirm (T 'Раннер от SYSTEM?' 'Runner as SYSTEM?') (T 'NT AUTHORITY\SYSTEM имеет полный доступ к хосту: код из заданий сможет всё (файлы, службы, ключи). Лучше служебная учётная запись. Продолжить от SYSTEM?' 'NT AUTHORITY\SYSTEM has full access to the host: job code can do anything (files, services, keys). A service account is better. Continue as SYSTEM?') $false)) { continue userLoop }
                $w.UserKind = 'system'; $p.RunAs = 'System'; return $true
            }
            '3' { $w.UserKind = 'current'; $p.RunAs = 'User'; $p.ServiceUser = $cur }
            '4' {
                $u = Select-ExistingUser
                if (-not $u) { continue userLoop }
                if ($u -notmatch '\\') { $u = "$env:COMPUTERNAME\$u" }
                $w.UserKind = 'existing'; $p.RunAs = 'User'; $p.ServiceUser = $u
            }
            '5' {
                if (-not (Read-NewUser)) { continue userLoop }
                $w.UserKind = 'new'; $p.RunAs = 'User'; $p.ServiceUser = "$env:COMPUTERNAME\$($w.NewName)"
                return $true
            }
        }
        if ($w.Action -eq 'install' -and $w.UserKind -in 'current', 'existing') { if (-not (Read-AccountPassword $p.ServiceUser)) { continue userLoop } }
        return $true
    }
}
# Учётная запись раннера для сводки и списков
function Get-RunAsText([hashtable]$p) {
    if (-not $p) { return '' }
    switch ([string]$p.RunAs) {
        'System' { return 'NT AUTHORITY\SYSTEM' }
        'User' { return [string]$p.ServiceUser }
        default { return $(if ($p.Mode -eq 'Docker') { 'NT AUTHORITY\SYSTEM' } else { T 'служебная (NT SERVICE / NETWORK SERVICE)' 'service account (NT SERVICE / NETWORK SERVICE)' }) }
    }
}

# Docker-режим: Docker Desktop установлен, запущен и в нужном режиме контейнеров? Иначе — предложить помочь или нативный режим.
function Confirm-DockerReady([hashtable]$r) {
    $want = $r.ContainerOs.ToLower()
    $ds = Get-DockerState
    if ($ds -eq 'missing') {
        if (Invoke-Confirm (T 'Docker не установлен' 'Docker is not installed') (T 'Docker не установлен. Установить Docker Desktop сейчас (winget)?' 'Docker is not installed. Install Docker Desktop now (winget)?') $true) {
            $code = 'if (-not (Install-DockerDesktop)) { throw ''Docker Desktop не установлен'' }'
            if (-not (Test-WslInstalled) -and (Invoke-Confirm 'WSL' (T 'WSL не установлен: Docker Desktop (бэкенд WSL 2) без него может не запуститься. Установить WSL тоже?' 'WSL is not installed: Docker Desktop (WSL 2 backend) may not start without it. Install WSL too?') $true)) { $code = "[void](Install-Wsl)`n$code" }
            if (Invoke-HelperTask (T 'Установка Docker Desktop' 'Installing Docker Desktop') $code { Install-DockerDesktop }) {
                Show-Note 'Docker Desktop' @((T 'После установки перезагрузите хост и запустите Docker Desktop; затем запустите меню снова.' 'After installing, reboot and start Docker Desktop, then run the menu again.'))
            } else { Show-Note 'Docker Desktop' @($script:DockerInstallHint) }
        } else { Show-Note 'Docker Desktop' @($script:DockerInstallHint) }
    } elseif ($ds -eq 'stopped') {
        if (Invoke-Confirm (T 'Docker не запущен' 'Docker is not running') (T 'Docker установлен, но не запущен. Запустить Docker Desktop сейчас?' 'Docker is installed but not running. Start Docker Desktop now?') $true) {
            if (Invoke-HelperTask (T 'Запуск Docker Desktop' 'Starting Docker Desktop') 'if (-not (Start-DockerDesktop)) { throw ''Docker Desktop не запустился'' }' { Start-DockerDesktop }) { $ds = 'ok' }
            else { Show-Note 'Docker Desktop' @((T 'Не удалось дождаться демона: запустите Docker Desktop вручную и дождитесь «Engine running».' 'The daemon did not come up: start Docker Desktop manually and wait for "Engine running".')) }
        }
    }
    if ($ds -eq 'ok' -and (Get-DockerOs) -ne $want) {
        $os = Get-DockerOs
        if (Invoke-Confirm (T 'Режим контейнеров' 'Container mode') (T "Docker сейчас в режиме $os-контейнеров, а выбран $want. Переключить Docker Desktop автоматически?" "Docker is in $os containers mode but $want was chosen. Switch Docker Desktop automatically?") $true) {
            if (-not (Invoke-HelperTask (T 'Переключение режима Docker' 'Switching Docker mode') "if (-not (Switch-DockerOs '$want')) { throw 'Docker не переключился' }" { Switch-DockerOs $want })) {
                $ds = 'wrongos'; Show-Note 'Docker Desktop' @((T "Не получилось: в трее Docker Desktop выберите «Switch to $($r.ContainerOs) containers»." "Failed: in the Docker Desktop tray choose 'Switch to $($r.ContainerOs) containers'."))
            }
        } else { $ds = 'wrongos'; Show-Note 'Docker Desktop' @((T "В трее Docker Desktop выберите «Switch to $($r.ContainerOs) containers»." "In the Docker Desktop tray choose 'Switch to $($r.ContainerOs) containers'.")) }
    }
    if ($ds -ne 'ok') {
        if (Invoke-Confirm (T 'Docker недоступен' 'Docker is unavailable') (T 'Docker пока недоступен. Переключиться на нативный режим?' 'Docker is not available yet. Switch to native mode?') $true) { $r.Mode = 'Native'; $r.Remove('ContainerOs') }
        else { Show-Note 'Docker' @((T 'Продолжаем в Docker-режиме: до установки Docker сам запуск раннера завершится ошибкой.' 'Continuing in Docker mode: the runner install will fail until Docker is available.')) }
    }
}

# Шаг 2: способ установки, пользователь, каталог -> хэш-таблица параметров. $false — назад.
function Step-Place {
    $w = $script:W; $r = @{}
    $s = 0; if ($w.Action -ne 'install') { $s = 1; if (-not $script:Tui) { Show-Header 2 (T 'Пользователь и каталог' 'User and directory') } }
    while ($true) {
        switch ($s) {
            0 {
                $def = '1'; if ($w.Place -and $w.Place.Mode -eq 'Docker') { $def = $(if ($w.Place.ContainerOs -eq 'Windows') { '3' } else { '2' }) }
                if (-not (Invoke-Menu '2' (T 'Способ установки' 'Install mode') $def @(
                        "1|$(T 'Нативно (служба / задача планировщика)' 'Native (service / scheduled task)')||",
                        "2|$(T 'В Docker-контейнере: linux-runner' 'In a Docker container: linux-runner')|$(T 'Linux-контейнер' 'Linux container')|",
                        "3|$(T 'В Docker-контейнере: windows-runner' 'In a Docker container: windows-runner')|$(T 'Windows-контейнер' 'Windows container')|"))) { return $false }
                $r = @{}
                if ($script:MenuKey -in '2', '3') { $r.Mode = 'Docker'; $r.ContainerOs = $(if ($script:MenuKey -eq '3') { 'Windows' } else { 'Linux' }); Confirm-DockerReady $r } else { $r.Mode = 'Native' }
                if ($w.Repo -and $w.Action -eq 'install' -and -not (Show-RepoConfirm $r)) {   # «Изменить ссылку» — снова форма ссылки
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
                    if (-not $script:Tui) { Write-Hint (T 'Docker-режим: отдельный пользователь службы не нужен.' 'Docker mode: no separate service user is needed.') }
                }
                $s = 2
            }
            2 {
                $profile_ = if ($r.ServiceUser -and $r.RunAs -eq 'User') { Join-Path -Path "$env:SystemDrive\Users" -ChildPath ($r.ServiceUser.Split('\')[-1]) } else { $env:USERPROFILE }
                $rp = $w.Repo; $sub = Get-DockerSubText $r
                # по ссылке каталог по умолчанию — от ссылки, отдельного экрана нет (он показан в «Что получилось из ссылки»);
                # другой — «2 — пользователь и каталог» в сводке (тогда $w.DirChosen уже задан и экран показывается)
                if ($rp -and $w.Action -eq 'install' -and -not $w.DirChosen) {
                    $w.DirChosen = $true; $r.Remove('Dir'); $r.Folder = $rp.Name; $w.DirDesc = "$profile_\git-runner\$($rp.Name)\$($w.Plat)$sub"
                    $w.Place = $r; return $true
                }
                $script:UiInfo.Add((T 'В Docker-режиме файлы лежат в подпапке: docker (Linux-контейнер) или docker-win (Windows-контейнер); она показана в путях.' 'In Docker mode the files are in a subfolder: docker (Linux container) or docker-win (Windows container); it is shown in the paths.'))
                if (-not (Invoke-Menu '=2' (T 'Каталог раннера' 'Runner directory') $(if ($rp) { 'r' } else { '1' }) @(
                        "r|$profile_\git-runner\$(if ($rp) { $rp.Name })\$($w.Plat)$sub|$(T 'по ссылке' 'from the link')|$(if (-not $rp) { 'off' })",
                        "1|$profile_\runner$sub|$(if (-not $rp) { T 'по умолчанию' 'default' })|",
                        "2|$profile_\git-runner\<$(T 'имя' 'name')>\$($w.Plat)$sub||",
                        "3|$(T 'Свой путь' 'Custom path')||"))) {
                    if ($r.Mode -eq 'Docker') { $s = 0 } else { $s = 1 }; continue
                }
                $r.Remove('Folder'); $r.Remove('Dir'); $w.DirDesc = "$profile_\runner$sub"
                if ($script:MenuKey -eq 'r') { $r.Folder = $rp.Name; $w.DirDesc = "$profile_\git-runner\$($rp.Name)\$($w.Plat)$sub" }
                elseif ($script:MenuKey -eq '2') {
                    Reset-Form
                    Add-FormField name (T 'Имя раннера (папка)' 'Runner name (folder)') '' -Required -Hint (T 'Только строчная латиница, цифры и тире: остальные символы не вводятся, заглавные становятся строчными.' 'Lowercase Latin letters, digits and dashes only: other characters are not typed, capitals become lowercase.')
                    if (-not (Invoke-Form '=2' (T 'Имя раннера' 'Runner name'))) { continue }
                    $r.Folder = [string](Get-FieldValue 0); $w.DirDesc = "$profile_\git-runner\$($r.Folder)\$($w.Plat)$sub"
                } elseif ($script:MenuKey -eq '3') {
                    Reset-Form; Add-FormField text (T 'Полный путь' 'Full path') '' -Required
                    if (-not (Invoke-Form '=2' (T 'Каталог раннера' 'Runner directory'))) { continue }
                    $r.Dir = [string](Get-FieldValue 0); $w.DirDesc = $r.Dir
                }
                $w.Place = $r
                return $true
            }
        }
    }
}

# Одноразовый раннер: кратко о плюсах и минусах (то же — в README)
function Get-EphHint { T 'Одно задание на регистрацию, затем раннер регистрируется заново: каждое задание в чистой среде (в Docker — новый контейнер), но без кэша между заданиями (зависимости, Docker-слои, _work) — сборки дольше.' 'One job per registration, then the runner registers again: every job starts clean (a new container in Docker mode), but nothing is cached between jobs (dependencies, Docker layers, _work), so builds take longer.' }
# Путь «по ссылке»: личный токен (PAT) / вход gh / токен self-hosted раннера — проверяются сразу. $false — назад.
function Step-RegisterRepo {
    $w = $script:W; $rp = $w.Repo; $old = $w.Reg; if (-not $old) { $old = @{} }
    $docker = ($w.Place.Mode -eq 'Docker')
    $lin = $docker -and ($w.Place.ContainerOs -ne 'Windows')
    $script:RegLin = $lin
    $tokHint = T 'Ввод скрыт; в скрипт токен уходит через окружение, в запросы — внутри процесса, не аргументом.' 'Input is hidden; the token goes to the script via the environment and to requests inside the process, never as an argument.'
    $sockHint = T 'Нужно для docker-задач в workflow.' 'Needed for docker jobs in workflows.'
    $org = ($rp.Kind -eq 'org'); $script:RegOrg = $org
    # Права личного токена (PAT): для репозитория — администратор репозитория, для организации — её владелец (см. Get-OrgNeedText)
    if ($org) {
        $patGh = T 'Classic: admin:org; fine-grained: эта организация, Self-hosted runners — Read and write. Вы — владелец организации. Пусто — через gh (gh auth refresh -s admin:org) или токен self-hosted раннера ниже.' 'Classic: admin:org; fine-grained: this organization, Self-hosted runners — Read and write. You own the organization. Empty — via gh (gh auth refresh -s admin:org) or the self-hosted runner token below.'
        $patGl = T 'Scope create_runner, роль Owner в группе. Пусто — токен self-hosted раннера ниже.' 'create_runner scope, Owner role in the group. Empty — the self-hosted runner token below.'
        $patGt = T 'Права write:organization, вы — владелец или администратор организации. Пусто — токен self-hosted раннера ниже.' 'write:organization scope, you own or administer the organization. Empty — the self-hosted runner token below.'
    } else {
        $patGh = T 'По нему меню само проверит права и получит токен self-hosted раннера. Fine-grained: этот репозиторий, Administration — Read and write (classic: repo). Пусто — через gh или токен self-hosted раннера ниже.' 'Fine-grained: this repository, Administration — Read and write (classic: repo). The menu uses it to check access and fetch the self-hosted runner token itself. Empty — via gh or the self-hosted runner token below.'
        $patGl = T 'Scope create_runner, роль Maintainer в проекте. Пусто — токен self-hosted раннера ниже.' 'create_runner scope, Maintainer role in the project. Empty — the self-hosted runner token below.'
        $patGt = T 'Права write:repository, вы — администратор репозитория. Пусто — токен self-hosted раннера ниже.' 'write:repository scope, you administer the repository. Empty — the self-hosted runner token below.'
    }
    Reset-Form
    switch ($w.Sys) {
        '1' {
            $ghn = ''; if (Invoke-TuiBusy (T 'Проверка входа в gh' 'Checking the gh login') { Test-GhLoggedIn $rp.Server }) { $ghn = ' ' + (T 'Сейчас вход в gh выполнен — можно оставить пустым.' 'gh is logged in now — you can leave it empty.') }
            $script:UiInfo.Add((T 'Токен можно получить двумя способами — заполните один: автоматически (личный токен (PAT) или вход gh; меню само получит токен self-hosted раннера) или вручную (токен self-hosted раннера из веб-интерфейса).' 'The token can be obtained in two ways — fill in one: automatically (a personal access token (PAT) or a gh login; the menu fetches the self-hosted runner token itself) or manually (the self-hosted runner token from the web interface).') + $ghn)
            Add-FormField secret (Get-TokenField -Kind Auto) ([string]$env:RUNNER_API_TOKEN) -Hint ($patGh + ' ' + $tokHint)
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Hint (T 'Только если нет личного токена (PAT) и входа gh: Settings -> Actions -> Runners -> New self-hosted runner (в репозитории или организации; живёт около часа).' 'Only without a personal access token (PAT) and gh login: Settings -> Actions -> Runners -> New self-hosted runner (repository or organization; lives about an hour).')
            Add-FormField text (T 'Метки через запятую' 'Labels, comma-separated') ([string]$old.Labels) -Hint (T 'Необязательно. self-hosted, ОС, архитектура и docker добавятся сами.' 'Optional. self-hosted, OS, architecture and docker are added automatically.')
            Add-FormField bool (T 'Одноразовый (ephemeral)' 'Ephemeral (one-off)') ([bool]$old.Ephemeral) -Hint (Get-EphHint)
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint $sockHint
            Add-FormField text (T 'Группа раннеров' 'Runner group') ([string]$old.Group) -Hint (T 'Необязательно, только для организации: группа из Settings -> Actions -> Runner groups (пусто — Default). Группа Default по умолчанию не пускает публичные репозитории.' 'Optional, organization only: a group from Settings -> Actions -> Runner groups (empty — Default). The Default group does not allow public repositories by default.')
            $script:FormShow = { param($i) if ($i -eq 4) { return $script:RegLin }; if ($i -eq 5) { return $script:RegOrg }; return $true }
        }
        '2' {
            $script:UiInfo.Add((T 'Два способа — заполните один: автоматически (личный токен (PAT): раннер проекта создаётся через API, его токен self-hosted раннера (glrt-...) и теги меню получит само) или вручную (токен self-hosted раннера glrt-... из веб-интерфейса, теги задаются там же).' 'Two ways — fill in one: automatic (a personal access token (PAT): the project runner is created via the API, the menu gets its self-hosted runner token (glrt-...) and tags itself) or manual (the self-hosted runner token glrt-... from the web interface, tags are set there).'))
            $opts = if ($docker -and -not $lin) { 'shell' } elseif ($docker) { 'shell/docker' } else { 'shell/docker-windows' }
            $ex = $(if ($old.Executor -and ($opts.Split('/') -contains $old.Executor)) { $old.Executor } else { 'shell' })
            Add-FormField secret (Get-TokenField -Kind Auto) ([string]$env:RUNNER_API_TOKEN) -Hint ($patGl + ' ' + $tokHint)
            Add-FormField secret ((Get-TokenField -Kind Manual) + ' (glrt-...)') ([string]$env:RUNNER_TOKEN) -Hint (T 'Только без личного токена (PAT): Settings -> CI/CD -> Runners -> New project runner (у группы: Build -> Runners -> New group runner).' 'Only without a personal access token (PAT): Settings -> CI/CD -> Runners -> New project runner (for a group: Build -> Runners -> New group runner).')
            Add-FormField choice 'Executor' $ex -Options $opts -Hint (T 'shell — задания прямо в системе; docker — каждое задание в новом контейнере (одноразового режима у GitLab нет, чистоту даёт docker).' 'shell — jobs run directly on the system; docker — each job in a new container (GitLab has no ephemeral mode; docker gives a clean environment).')
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint (T 'Без него executor docker в контейнере не работает.' 'The docker executor in a container needs it.')
            $script:FormShow = { param($i) if ($i -eq 2) { return ($script:Fields[2].Options.Contains('/')) }; if ($i -eq 3) { return ($script:RegLin -and $script:Fields[2].Value -eq 'docker') }; return $true }
        }
        '3' {
            $script:UiInfo.Add((T 'Токен можно получить двумя способами — заполните один: автоматически (личный токен (PAT) или вход gh; меню само получит токен self-hosted раннера) или вручную (токен self-hosted раннера из веб-интерфейса).' 'The token can be obtained in two ways — fill in one: automatically (a personal access token (PAT) or a gh login; the menu fetches the self-hosted runner token itself) or manually (the self-hosted runner token from the web interface).'))
            Add-FormField secret (Get-TokenField -Kind Auto) ([string]$env:RUNNER_API_TOKEN) -Hint ($patGt + ' ' + $tokHint)
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Hint (T 'Только без личного токена (PAT): Settings -> Actions -> Runners -> Create new runner (в репозитории или организации).' 'Only without a personal access token (PAT): Settings -> Actions -> Runners -> Create new runner (repository or organization).')
            $lab = $(if ($null -ne $old.Labels) { $old.Labels } else { '' })
            Add-FormField text (T 'Метки' 'Labels') $lab -Hint (T 'Обязательные метки добавятся сами. Пусто — остальные метки по умолчанию.' 'Required labels are added automatically. Empty — default extra labels.')
            Add-FormField bool (T 'Одноразовый (ephemeral)' 'Ephemeral (one-off)') ([bool]$old.Ephemeral) -Hint (Get-EphHint)
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) ($i -ne 4) -or $script:RegLin }
        }
    }
    $script:RegRepo = $rp; $script:RegSys = $w.Sys
    $script:FormCheck = {
        $rp = $script:RegRepo
        $env:RUNNER_API_TOKEN = [string]$script:Fields[0].Value; $env:RUNNER_TOKEN = [string]$script:Fields[1].Value
        $busy = $(if ($rp.Kind -eq 'org') { T 'Проверка доступа к организации' 'Checking organization access' } else { T 'Проверка доступа к репозиторию' 'Checking repository access' })
        $script:ForgeKind = $rp.Kind
        try {
            $kind = Invoke-TuiBusy $busy { Get-ForgeAuthKind $rp.Plat $rp.Server }
            if (-not $kind) {
                $script:FormErr = $(if ($script:RegSys -eq '1') { T "Нужен $(Get-TokenName -Kind Pat), вход в gh (gh auth login) или $(Get-TokenName -Kind Runner)" "A $(Get-TokenName -Kind Pat), a gh login (gh auth login) or a $(Get-TokenName -Kind Runner) is needed" } else { T "Нужен $(Get-TokenName -Kind Pat) или $(Get-TokenName -Kind Runner)" "A $(Get-TokenName -Kind Pat) or a $(Get-TokenName -Kind Runner) is needed" })
                $script:FormFocus = 0; return $false
            }
            if ($script:RegSys -eq '1' -and $script:Fields[3].Value -and $kind -eq 'reg') {
                $script:FormErr = T 'Одноразовому раннеру GitHub нужен личный токен (PAT) или вход gh: токен self-hosted раннера живёт час, а регистрироваться нужно перед каждым заданием' 'An ephemeral GitHub runner needs a personal access token (PAT) or a gh login: a self-hosted runner token lives one hour, but the runner registers before every job'
                $script:FormFocus = 0; return $false
            }
            if ($kind -ne 'reg') { $e = Invoke-TuiBusy $busy { Test-ForgeAccess $rp.Plat $rp.Server $rp.Path }; if ($e) { $script:FormErr = $e; $script:FormFocus = 0; return $false } }
            return $true
        } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN, Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue }
    }
    if (-not (Invoke-Form '4' "$(if ($org) { T 'Доступ к организации' 'Organization access' } else { T 'Доступ к репозиторию' 'Repository access' }) · $($rp.Path)")) { return $false }
    Remove-Item -Path Env:\RUNNER_API_TOKEN, Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    if (Get-FieldValue 0) { $env:RUNNER_API_TOKEN = [string](Get-FieldValue 0) }
    if (Get-FieldValue 1) { $env:RUNNER_TOKEN = [string](Get-FieldValue 1) }
    $p = @{ Repo = $rp.Url; Name = $rp.Name }   # URL, папку и площадку выводит сам скрипт из -Repo
    switch ($w.Sys) {
        '2' {
            $p.Executor = [string](Get-FieldValue 2)
            if ($lin -and $p.Executor -eq 'docker' -and (Get-FieldValue 3)) { $p.DockerSocket = $true }
        }
        default {
            if (Get-FieldValue 2) { $p.Labels = [string](Get-FieldValue 2) }
            if (Get-FieldValue 3) { $p.Ephemeral = $true }
            if ($lin -and (Get-FieldValue 4)) { $p.DockerSocket = $true }
            if ($w.Sys -eq '1' -and $org -and (Get-FieldValue 5)) { $p.Group = [string](Get-FieldValue 5) }
        }
    }
    $w.Reg = $p; $w.RegUrl = $rp.Url
    return $true
}
# Шаг 4: регистрация (токен вводится здесь, скрыто). $false — назад.
function Step-Register {
    if ($script:W.Repo) { return (Step-RegisterRepo) }
    Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue
    $w = $script:W; $old = $w.Reg; if (-not $old) { $old = @{} }
    $docker = ($w.Place.Mode -eq 'Docker')
    $lin = $docker -and ($w.Place.ContainerOs -ne 'Windows')   # docker.sock есть только у Linux-контейнеров
    $script:RegLin = $lin
    $tokHint = T 'Ввод скрыт; токен передаётся скрипту через окружение (RUNNER_TOKEN), не аргументом.' 'Input is hidden; the token is passed via the environment (RUNNER_TOKEN), not as an argument.'
    $sockHint = T 'Нужно для docker-задач в workflow.' 'Needed for docker jobs in workflows.'
    $name = $(if ($old.Name) { $old.Name } else { $env:COMPUTERNAME })
    Reset-Form
    switch ($w.Sys) {
        '1' {
            $script:UiInfo.Add((T 'Токен: Settings -> Actions -> Runners -> New self-hosted runner (действует около часа).' 'Token: Settings -> Actions -> Runners -> New self-hosted runner (valid for about an hour).'))
            Add-FormField text (T 'URL репозитория или организации' 'Repository or organization URL') ([string]$old.Url) -Required -Hint 'https://github.com/OWNER[/REPO]'
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T 'Имя раннера' 'Runner name') $name
            Add-FormField text (T 'Метки через запятую' 'Labels, comma-separated') ([string]$old.Labels) -Hint (T 'Необязательно. self-hosted, ОС, архитектура и docker добавятся сами.' 'Optional. self-hosted, OS, architecture and docker are added automatically.')
            Add-FormField bool (T 'Одноразовый (ephemeral)' 'Ephemeral (one-off)') ([bool]$old.Ephemeral) -Hint ((Get-EphHint) + ' ' + (T 'Для перерегистрации нужен вход gh или путь «по ссылке» с личным токеном (PAT).' 'Re-registration needs a gh login or the by-link path with a personal access token (PAT).'))
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) ($i -ne 5) -or $script:RegLin }
        }
        '2' {
            $script:UiInfo.Add((T 'Токен: Settings -> CI/CD -> Runners -> New project runner (glrt-...).' 'Token: Settings -> CI/CD -> Runners -> New project runner (glrt-...).'))
            $opts = if ($docker -and -not $lin) { 'shell' } elseif ($docker) { 'shell/docker' } else { 'shell/docker-windows' }
            $ex = $(if ($old.Executor -and ($opts.Split('/') -contains $old.Executor)) { $old.Executor } else { 'shell' })
            Add-FormField text 'URL GitLab' $(if ($old.Url) { $old.Url } else { 'https://gitlab.com' })
            Add-FormField secret ((Get-TokenField -Kind Manual) + ' (glrt-...)') ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T 'Имя раннера' 'Runner name') $name
            Add-FormField choice 'Executor' $ex -Options $opts -Hint (T 'shell — задания прямо в системе; docker — в контейнерах (нужен Docker).' 'shell — jobs run directly on the system; docker — in containers (needs Docker).')
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint (T 'Без него executor docker в контейнере не работает.' 'The docker executor in a container needs it.')
            $script:FormShow = { param($i) if ($i -eq 3) { return ($script:Fields[3].Options.Contains('/')) }; if ($i -eq 4) { return ($script:RegLin -and $script:Fields[3].Value -eq 'docker') }; return $true }
        }
        '3' {
            $script:UiInfo.Add((T 'Токен: Settings -> Actions -> Runners -> Create new runner.' 'Token: Settings -> Actions -> Runners -> Create new runner.'))
            Add-FormField text 'URL Gitea/Forgejo' ([string]$old.Url) -Required
            Add-FormField secret (Get-TokenField -Kind Manual) ([string]$env:RUNNER_TOKEN) -Required -Hint $tokHint
            Add-FormField text (T 'Имя раннера' 'Runner name') $name
            $lab = $(if ($null -ne $old.Labels) { $old.Labels } else { '' })
            Add-FormField text (T 'Метки' 'Labels') $lab -Hint (T 'Обязательные метки добавятся сами. Пусто — остальные метки по умолчанию.' 'Required labels are added automatically. Empty — default extra labels.')
            Add-FormField bool (T 'Одноразовый (ephemeral)' 'Ephemeral (one-off)') ([bool]$old.Ephemeral) -Hint (Get-EphHint)
            Add-FormField bool (T 'Пробросить docker.sock' 'Pass docker.sock') ([bool]$old.DockerSocket) -Hint $sockHint
            $script:FormShow = { param($i) ($i -ne 5) -or $script:RegLin }
        }
    }
    if (-not (Invoke-Form '4' (T 'Регистрация раннера и токен' 'Runner registration and token'))) { return $false }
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
            if ($p.Executor -like 'docker*' -and -not (Invoke-TuiBusy (T 'Проверка Docker' 'Checking Docker') { Test-DockerReady })) {
                Show-Note 'Executor docker' @((T 'Docker недоступен (не установлен или не запущен): executor docker потребует Docker Desktop. Используйте shell или сначала установите Docker.' 'Docker is unavailable (not installed or not running): the docker executor needs Docker Desktop. Use shell or install Docker first.'))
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
# Remove-токен GitHub; $false — назад
function Read-RemoveToken([string]$Title) {
    Reset-Form
    $script:UiInfo.Add((T 'Remove-токен: Settings -> Actions -> Runners -> ваш раннер -> Remove.' 'Remove token: Settings -> Actions -> Runners -> your runner -> Remove.'))
    Add-FormField secret (T 'Remove-токен GitHub' 'GitHub remove token') '' -Required -Hint (T 'Ввод скрыт.' 'Input is hidden.')
    if (-not (Invoke-Form '3' $Title)) { return $null }
    return [string](Get-FieldValue 0)
}
function Step-RemoveToken {
    if ($script:W.Sys -ne '1') { return $true }
    $t = Read-RemoveToken (T 'Токен удаления' 'Removal token')
    if (-not $t) { return $false }
    $env:RUNNER_TOKEN = $t
    return $true
}

# Откуда возьмётся токен self-hosted раннера (для сводки; сами токены не показываются)
function Get-TokenDesc {
    $w = $script:W; $eph = [bool]$w.Reg.Ephemeral
    if ($env:RUNNER_API_TOKEN) {
        $t = T "автоматически, через API (личный токен введён, $($env:RUNNER_API_TOKEN.Length) симв., скрыт)" "automatic, via the API (personal access token entered, $($env:RUNNER_API_TOKEN.Length) chars, hidden)"
        if ($eph) { $t += T '; хранится в %ProgramData%\runner-setup (доступ: администраторы, SYSTEM, учётная запись раннера) для перерегистрации' '; kept in %ProgramData%\runner-setup (access: administrators, SYSTEM, the runner account) for re-registration' }
        return $t
    }
    if ($env:RUNNER_TOKEN) { return (T "вручную: токен введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)" "manual: token entered ($($env:RUNNER_TOKEN.Length) chars, hidden)") }
    if ($w.Repo -and $w.Sys -eq '1') {
        $t = T 'автоматически, через gh (вход выполнен)' 'automatic, via gh (logged in)'
        if ($eph) { $t += T '; токен входа gh сохранится в %ProgramData%\runner-setup для перерегистрации' '; the gh login token is kept in %ProgramData%\runner-setup for re-registration' }
        return $t
    }
    return (T 'не задан' 'not set')
}
# Строки сводки
function Get-SummaryRows {
    $w = $script:W; $names = @{ '1' = 'GitHub Actions'; '2' = 'GitLab Runner'; '3' = 'Gitea / Forgejo' }
    if ($w.Action -in 'install', 'prepare') { Sync-ScopeArgs }
    $rows = New-Object -TypeName System.Collections.Generic.List[object]
    switch ($w.Action) {
        'prepare' { $rows.Add(@((T 'Действие' 'Action'), (T 'Подготовка окружения' 'Environment preparation'))); $rows.Add(@((T 'Инструменты' 'Tools'), (Get-ToolsSummary))) }
        'uninst' {
            $r = $w.RemSel
            $rows.Add(@((T 'Действие' 'Action'), "$(T 'Удаление раннера' 'Remove runner') $($r.Platform) ($($r.Mode))"))
            $rows.Add(@((T 'Пользователь' 'User'), $(if ($r.User) { $r.User } else { 'LocalSystem' })))
            $rows.Add(@((T 'Каталог' 'Directory'), "$($r.Dir) $(if ($w.RemArgs.KeepDir) { T '(оставить)' '(keep)' } else { T '(удалить)' '(delete)' })"))
            if ($r.Platform -eq 'github') { $rows.Add(@((T 'Токен' 'Token'), $(if ($w.RemArgs.Local) { T 'нет: удаление только на этой машине' 'none: remove on this machine only' } else { T 'введён (скрыт)' 'entered (hidden)' }))) }
        }
        'purge' {
            $rows.Add(@((T 'Действие' 'Action'), (T 'Удаление окружения раннера' 'Remove the runner environment')))
            $rows.Add(@((T 'Пакеты' 'Packages'), $(if ($w.PurgeArgs.KeepPackages) { T 'оставить' 'keep' } else { T 'удалить (только поставленные runner-setup)' 'remove (only those runner-setup installed)' })))
            foreach ($l in $w.PurgePlan) { $rows.Add(@('', $l)) }
        }
        'remove' {
            $rows.Add(@((T 'Действие' 'Action'), "$(T 'Удаление раннера' 'Remove runner') $($names[$w.Sys])"))
            $rows.Add(@((T 'Пользователь' 'User'), (Get-RunAsText $w.Place)))
            $rows.Add(@((T 'Каталог' 'Directory'), $w.DirDesc))
            if ($w.Sys -eq '1') { $rows.Add(@((T 'Токен' 'Token'), (T "введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)" "entered ($($env:RUNNER_TOKEN.Length) chars, hidden)"))) }
        }
        'install' {
            $kind = switch ($w.UserKind) { 'virtual' { T 'служебная, без пароля и прав администратора' 'service, no password and no admin rights' } 'docker' { T 'Docker-режим: задача от SYSTEM' 'Docker mode: task as SYSTEM' } 'system' { T 'системная: полный доступ к хосту, не рекомендуется' 'system: full access to the host, not recommended' } 'current' { T 'текущий, вход проверен, не рекомендуется' 'current, login verified, not recommended' } 'existing' { T 'существующий, вход проверен' 'existing, login verified' }
                'new' { "$(T 'будет создан' 'will be created'); Administrators: $(if ($w.NewAdmin) { T 'да' 'yes' } else { T 'нет' 'no' }); docker-users: $(if ($w.NewDocker) { T 'да' 'yes' } else { T 'нет' 'no' })" } }
            $rows.Add(@((T 'Площадка' 'Platform'), $names[$w.Sys]))
            $rows.Add(@((T 'Способ' 'Mode'), $(if ($w.Place.Mode -eq 'Docker') { "Docker ($(if ($w.Place.ContainerOs -eq 'Windows') { 'windows-runner' } else { 'linux-runner' }))" } else { T 'нативно (служба)' 'native (service)' })))
            $rows.Add(@((T 'Пользователь' 'User'), "$(Get-RunAsText $w.Place)  ($kind)"))
            $rows.Add(@((T 'Каталог' 'Directory'), $w.DirDesc)); $rows.Add(@((T 'Инструменты' 'Tools'), (Get-ToolsSummary)))
            $rows.Add(@('URL', $w.Repo.Url)); $rows.Add(@((T 'Токен' 'Token'), (T 'после подготовки окружения: форма токена, меток и регистрации откроется сразу после неё' 'after the environment is prepared: the token, labels and registration form opens right after it')))
            $rows.Add(@((T 'Имя раннера' 'Runner name'), $w.Repo.Name))
            $rows.Add(@((T 'Регистрация' 'Registration'), "$(Get-RepoTargetDesc $w.Repo) ($($w.Repo.Server))"))
            # итоговые метки: обязательные (self-hosted, ОС, архитектура, docker) + свои; по ним раннер получает задания
            $os = Get-LabelOs -Mode $w.Place.Mode -ContainerOs ([string]$w.Place.ContainerOs)
            $rows.Add(@((Get-LabelsTitle -Forge $w.Plat), "$(Get-RunnerLabels -Forge $w.Plat -Os $os -Mode $w.Place.Mode -User '') $(T '+ свои — после окружения' '+ your own — after the environment')"))
        }
    }
    # лицензии сторонних компаний, которые встретятся при установке (каталог — windows\Licenses.ps1)
    $ids = @(Get-MenuLicenses)
    for ($i = 0; $i -lt $ids.Count; $i++) {
        $li = Get-LicInfo $ids[$i]
        $rows.Add(@($(if ($i -eq 0) { "$($script:Sym.Lic) $(T 'Лицензии' 'Licenses')" } else { '' }), "$($li.Vendor) — $(Get-LicTerms $li)"))
    }
    if ($ids.Count) { $rows.Add(@('', $(if ($script:LicAutoMenu) { T 'принимаются автоматически (включено ниже)' 'accepted automatically (enabled below)' } else { T 'согласие спросят на каждом таком шаге во время установки' 'consent is asked at each such step during the install' }))) }
    if ($w.Action -in 'install', 'prepare') {
        $rows.Add(@((T 'Область' 'Scope'), $(if ($script:ScopeArgs.Scope -eq 'User') { "$(T 'только пользователь' 'user only') $($script:ScopeArgs.ScopeUser)" } else { T 'все пользователи' 'all users' })))
        if ($script:ScopeArgs.Scope -eq 'User') { $rows.Add(@('', "! $(T 'пакеты winget и choco, компоненты Windows и службы всё равно ставятся на всю машину' 'winget and choco packages, Windows features and services are still installed machine-wide')")) }
        $act = @(Get-ActNeeded $script:EnvArgs)
        for ($i = 0; $i -lt $act.Count; $i++) {
            $t = Get-ActText ($script:ActDb | Where-Object -FilterScript { $_.Id -eq $act[$i] } | Select-Object -First 1)
            $rows.Add(@($(if ($i -eq 0) { "! $(T 'Нужно от вас' 'Needed from you')" } else { '' }), $t))
        }
        $rows.Add(@((T 'Место' 'Disk space'), (Invoke-TuiBusy (T 'Оценка места на диске' 'Estimating disk space') { Get-SpaceDesc })))
    }
    return $rows
}
# Лицензии для сводки: инструменты (аргументы Prepare-Env.ps1), winget, Windows-контейнеры раннера
$script:LicAutoMenu = $false
function Get-MenuLicenses {
    $w = $script:W
    if ($w.Action -notin 'install', 'prepare') { return @() }
    $extra = @('@winget')
    if ($w.Action -eq 'install' -and (($w.Place.Mode -eq 'Docker' -and $w.Place.ContainerOs -eq 'Windows') -or $w.Reg.Executor -eq 'docker-windows')) { $extra += '@wincontainer' }
    return @(Get-LicNeeded $script:EnvArgs $extra)
}
# Окно во время установки: этап ждёт согласия с условиями (Start-PgPhase вызывает Invoke-PgAsk ID) -> 'y' | 'n'
function Invoke-PgAsk([string]$Id) {
    $li = Get-LicInfo $Id
    $script:TuiTitle = "$($script:Sym.Lic) $(T 'Лицензионное соглашение' 'License agreement')"; $script:TuiInfo.Clear()
    Add-TuiInfo (T 'Для этого шага нужно ваше согласие с условиями другой компании. Если отклонить, компонент будет пропущен.' "This step needs your consent to another company's terms. If you decline, the component is skipped.") 'D'
    $script:TuiInfo.Add('')
    Add-TuiInfo "$($li.Vendor) — $(Get-LicTerms $li)" 'W'
    if ($li.Url) { Add-TuiInfo $li.Url 'C' }
    $n = Get-LicNote $li; if ($n) { Add-TuiInfo $n 'D' }
    $script:TuiFoot = T '^v — выбор · Enter — ответить · y — принять · n — отклонить' '^v — move · Enter — answer · y — accept · n — decline'
    $ok = Show-TuiMenu 'n' @("y|$(T 'Принять условия' 'Accept the terms')||", "n|$(T 'Отклонить (компонент будет пропущен)' 'Decline (the component is skipped)')||")
    $script:TuiInfo.Clear()
    if ($ok -and $script:MenuKey -eq 'y') { return 'y' }
    return 'n'
}
# Шаг 5: сводка -> $script:SumChoice: run | place | tools | register | remtoken | restart | cancel | back | stay
function Step-Summary {
    $w = $script:W
    $rows = Get-SummaryRows
    if ($script:Tui) {
        $script:TuiInfo.Clear()
        foreach ($r in $rows) { $script:TuiInfo.Add((Cl 'D' (Get-Fit $r[0] 14)) + ' ' + (Get-Fit ([string]$r[1]) ($script:IW - 15)).TrimEnd()) }
        $script:TuiStep = 5; $script:TuiTitle = T 'Проверьте параметры' 'Review the settings'
        $script:TuiFoot = T '^v — выбор · Enter — выполнить · Esc — назад к последнему шагу' '^v — move · Enter — select · Esc — back to the last step'
        $ok = Show-TuiMenu 'r' @(
            "r|> $(T 'Запустить' 'Run')||",
            "2|$(T 'Изменить пользователя и каталог' 'Change user and directory')||$(if ($w.Action -in 'prepare', 'uninst', 'purge') { 'off' })",
            "3|$(T 'Изменить инструменты' 'Change tools')||$(if ($w.Action -in 'remove', 'uninst', 'purge') { 'off' })",
            "4|$(T 'Изменить токен и регистрацию' 'Change token and registration')||$(if ($w.Action -in 'prepare', 'install', 'uninst', 'purge' -or ($w.Action -eq 'remove' -and $w.Sys -ne '1')) { 'off' })",
            "l|$(if ($script:LicAutoMenu) { '[x]' } else { '[ ]' }) $(T 'Автоматически принимать условия лицензий' 'Automatically accept license terms')||$(if ($w.Action -in 'remove', 'uninst', 'purge') { 'off' })",
            "1|$(T 'Начать заново' 'Start over')||", "0|$(T 'Отмена' 'Cancel')||")
        $script:TuiInfo.Clear()
        if (-not $ok) { $script:SumChoice = 'back'; return }
        $c = $script:MenuKey
    } else {
        Show-Header 5 (T 'Проверьте параметры' 'Review the settings')
        foreach ($r in $rows) { Write-Row $r[0] ([string]$r[1]) }
        Write-Host -Object ''; Write-Rule
        Write-Hint (T 'Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен/регистрация · 1 — начать заново · 0 — отмена' 'Enter — run · 2 — user/directory · 3 — tools · 4 — token/registration · 1 — start over · 0 — cancel')
        if ($w.Action -ne 'remove') { Write-Hint "$(T 'l — автоматически принимать условия лицензий' 'l — automatically accept license terms'): $(if ($script:LicAutoMenu) { T 'вкл' 'on' } else { T 'выкл' 'off' })" }
        $c = Read-Value (T 'Выбор' 'Choice') (T 'запустить' 'run')
        if ($c -match '^(запустить|run|y|Y|д|Д)$') { $c = 'r' }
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

# ───────────────────────── WSL ─────────────────────────
# Установка раннера внутри WSL: запускаем Linux-меню (у него свой полноэкранный режим) в выбранном дистрибутиве
function Invoke-WslSetup {
    if (-not $script:Tui) { Show-Header 0 (T 'Раннер внутри WSL' 'Runner inside WSL') }
    $after = T 'После перезагрузки и первого запуска Ubuntu запустите это меню снова.' 'After rebooting and the first Ubuntu launch, run this menu again.'
    if (-not (Test-WslInstalled)) {
        if (Invoke-Confirm (T 'WSL не установлен' 'WSL is not installed') (T 'WSL не установлен. Установить сейчас (wsl --install --distribution Ubuntu, потребуется перезагрузка)?' 'WSL is not installed. Install it now (wsl --install --distribution Ubuntu, a reboot is required)?') $true) {
            [void](Invoke-HelperTask (T 'Установка WSL' 'Installing WSL') "if (-not (Install-Wsl)) { throw 'WSL не установлен' }`nif (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) { [void](Install-WslDistro -Name 'Ubuntu') }" { if ((Install-Wsl) -and (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue)) { [void](Install-WslDistro 'Ubuntu') }; $true })
            Show-Note 'WSL' @($after)
        } else { Show-Note 'WSL' @($script:WslInstallHint) }
        return
    }
    $distros = @(Invoke-TuiBusy (T 'Поиск дистрибутивов WSL' 'Looking for WSL distributions') {
        $old = [Console]::OutputEncoding
        try { [Console]::OutputEncoding = [Text.Encoding]::Unicode; wsl.exe --list --quiet | ForEach-Object -Process { ($_ -replace "`0", '').Trim() } | Where-Object -FilterScript { $_ } } finally { [Console]::OutputEncoding = $old }
    })
    $distros = @($distros | Where-Object -FilterScript { $_ -notmatch '^docker-desktop' })
    if (-not $distros.Count) {
        if (Invoke-Confirm (T 'Нет дистрибутивов' 'No distributions') (T 'Нет установленных дистрибутивов WSL. Установить Ubuntu сейчас?' 'No WSL distributions are installed. Install Ubuntu now?') $false) {
            [void](Invoke-HelperTask (T 'Установка Ubuntu' 'Installing Ubuntu') "if (-not (Install-WslDistro 'Ubuntu')) { throw 'Ubuntu не установлена' }" { Install-WslDistro 'Ubuntu' })
            Show-Note 'WSL' @($after)
        } else { Show-Note 'WSL' @((T 'Вручную: wsl --install --distribution Ubuntu (потребуется перезагрузка и первый запуск Ubuntu).' 'Manually: wsl --install --distribution Ubuntu (reboot and first Ubuntu launch required).')) }
        return
    }
    $script:UiInfo.Add((T 'Если в дистрибутиве выключен systemd, мастер включит его в /etc/wsl.conf и попросит выполнить wsl --shutdown.' 'If systemd is disabled in the distribution, the wizard will enable it in /etc/wsl.conf and ask you to run wsl --shutdown.'))
    $items = @(for ($i = 0; $i -lt $distros.Count; $i++) { "$($i + 1)|$($distros[$i])||" })
    if (-not (Invoke-Menu '1' (T 'Дистрибутивы WSL' 'WSL distributions') '1' $items)) { return }
    $d = $distros[[int]$script:MenuKey - 1]
    $linuxMenu = ([string](Invoke-TuiBusy (T 'Подготовка Linux-меню в WSL' 'Preparing the Linux menu in WSL') { & wsl.exe --distribution $d --user root -- wslpath -a ("$PSScriptRoot\..\menu-linux.sh" -replace '\\', '/') })).Trim()
    if (-not $linuxMenu) { Stop-Tui; throw (T 'Не удалось получить путь к menu-linux.sh внутри WSL' 'Could not get the path of menu-linux.sh inside WSL') }
    Stop-Tui   # дальше консоль принадлежит Linux-меню
    Write-Step (T "Запускаю Linux-меню в $d" "Starting the Linux menu in $d")
    # Start-Process -NoNewWindow: wsl.exe получает саму консоль (не перехваченный вывод), и Linux-меню включает свой полноэкранный режим
    $wslArgs = '--distribution "{0}" --user root -- env MENU_LANG={1} bash "{2}"' -f $d, $script:Lang, $linuxMenu
    $code = (Start-Process -FilePath 'wsl.exe' -ArgumentList $wslArgs -NoNewWindow -Wait -PassThru).ExitCode
    if ($code -eq 4) {
        if (Read-YesNo (T 'Перезапустить WSL сейчас (wsl --shutdown), чтобы включить systemd?' 'Restart WSL now (wsl --shutdown) to enable systemd?') $true) { wsl.exe --shutdown; Write-Step (T 'WSL остановлен. Запустите пункт «Раннер внутри WSL» снова.' 'WSL has been stopped. Run the "Runner inside WSL" option again.') }
        return
    }
    if (Read-YesNo (T "WSL останавливается без активных процессов. Создать задачу автозапуска, которая держит $d запущенным (при входе в Windows)?" "WSL stops when it has no active processes. Create a logon task that keeps $d running?")) {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-WindowStyle Hidden -NoProfile -Command `"wsl.exe --distribution '$d' --user root -- sleep infinity`""
        $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName "WSL-keepalive-$d" -Action $act -Trigger $trg -Settings $set -Force | Out-Null
        Write-Step (T "Задача WSL-keepalive-$d создана: дистрибутив будет запускаться при входе пользователя" "Task WSL-keepalive-$d created: the distribution will start at user logon")
    }
}

# ───────────────────────── мастер: переходы между шагами ─────────────────────────
# Esc в TUI возвращает к предыдущему шагу; после правки из сводки — снова сводка.
# $script:Go = $true — запускать установку (результат не возвращается функцией: её вывод не перехватывается,
# чтобы внешние программы, например wsl.exe, работали с консолью напрямую).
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
                # установка: токен, метки и регистрация — после окружения (Complete-RegAfterEnv), не в мастере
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

# ───────────────────────── выполнение ─────────────────────────
# Порядок установки (решение владельца): в мастере — только ссылка (имя, площадка, каталог) и инструменты. Всё, что
# требует ответа, кроме токена, спрашивается ДО окружения (раннер с таким именем уже есть? — другое имя или удаление,
# удаление идёт этапом перед окружением). После окружения сразу открывается форма токена, меток и регистрации
# (Step-Register, доступ проверяется тут же), затем раннер ставится без возврата в меню. Окружение с ошибкой — раннер не ставится.
function New-InstallParams {
    $w = $script:W
    $p = @{ Action = 'Install' }
    foreach ($k in $w.Place.Keys) { $p[$k] = $w.Place[$k] }
    if ($w.Repo) { $p.Repo = $w.Repo.Url; $p.Name = $w.Repo.Name }
    return $p
}
# Раннер с таким именем и площадкой уже есть? Возвращает $null («Выход») или @{ Remove = параметры удаления или $null;
# Token = remove-токен ('' — скрипт получит сам, $null — не менять) }. Другое имя меняет $P (Folder, Name).
function Resolve-RunnerConflict([hashtable]$P) {
    $w = $script:W
    while ($true) {
        Assert-Placement $P
        $existing = Find-ExistingRunner $w.Plat $P.Dir $P.Folder $P.ServiceUser
        if (-not $existing) { return @{ Remove = $null; Token = $null } }
        $script:UiInfo.Add((T "Раннер с таким именем и площадкой уже установлен: $existing. Скрипт его не перезаписывает." "A runner with this name and platform is already installed: $existing. The script does not overwrite it."))
        if (-not (Invoke-Menu '5' (T 'Такой раннер уже существует' 'This runner already exists') '1' @(
                "1|$(T 'Выбрать другое имя' 'Choose another name')||", "2|$(T 'Удалить текущий раннер и установить заново' 'Remove the current runner and reinstall')||", "0|$(T 'Выход' 'Exit')||"))) { return $null }
        switch ($script:MenuKey) {
            '1' {
                Reset-Form
                Add-FormField name (T 'Новое имя раннера' 'New runner name') '' -Required -Hint (T 'Только строчная латиница, цифры и тире.' 'Lowercase Latin letters, digits and dashes only.')
                if (-not (Invoke-Form '5' (T 'Другое имя' 'Another name'))) { return $null }
                $P.Remove('Dir'); $P.Folder = [string](Get-FieldValue 0); if ($w.Repo) { $P.Name = $P.Folder }   # иначе регистрация заменит раннер с прежним именем
                $script:Renamed = $P.Folder
            }
            '2' {
                $rm = @{ Action = 'Remove' }
                foreach ($k in 'Dir', 'Folder', 'ServiceUser', 'RunAs') { if ($P.ContainsKey($k)) { $rm[$k] = $P[$k] } }
                $tok = $null
                if (Test-AutoRemoveToken) { $tok = ''; $rm.Repo = $w.Repo.Url }
                elseif ($w.Sys -eq '1') {
                    $tok = Read-RemoveToken (T 'Remove-токен для удаления текущего раннера' 'Remove token to delete the current runner')
                    if (-not $tok) { return $null }
                }
                return @{ Remove = $rm; Token = $tok }
            }
            default { return $null }
        }
    }
}
# Сразу после окружения: форма токена, меток и регистрации; её параметры — в $P. $false — настройка раннера прервана.
function Complete-RegAfterEnv([hashtable]$P) {
    $w = $script:W
    while (-not (Step-Register)) {
        if (Invoke-Confirm (T 'Прервать настройку раннера?' 'Stop the runner setup?') (T 'Окружение уже установлено и останется. Раннер не будет зарегистрирован.' 'The environment is already installed and stays. The runner will not be registered.') $false) { return $false }
    }
    foreach ($k in $w.Reg.Keys) { if (-not ($script:Renamed -and $k -eq 'Name')) { $P[$k] = $w.Reg[$k] } }
    if ($script:LicAutoMenu) { $P.AcceptLicenses = $true }
    return $true
}
function Get-EnvFailedText([int]$Code) { T "Подготовка окружения завершилась ошибкой (код $Code) — раннер не настраивался. Подробности — в логе." "Environment preparation failed (code $Code) — the runner was not set up. See the log for details." }
function Get-RegCancelText { T 'Настройка раннера прервана: окружение установлено, раннер не регистрировался.' 'Runner setup stopped: the environment is installed, the runner was not registered.' }
# Обычный режим: как раньше, вывод скриптов идёт прямо в консоль
function Invoke-Plan {
    $w = $script:W
    function Stage([string]$t) { Write-Host -Object ''; Write-Host -Object "── $t ──" -ForegroundColor Green }
    if ($w.Action -eq 'prepare') { Stage (T 'Подготовка окружения' 'Environment preparation'); $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea; return }
    if ($w.Action -eq 'uninst') { Stage (T 'Удаление раннера' 'Removing the runner'); $ua = $w.RemArgs; & "$WinDir\Uninstall.ps1" @ua; return }
    if ($w.Action -eq 'purge') { Stage (T 'Удаление окружения раннера' 'Removing the runner environment'); $ua = $w.PurgeArgs; & "$WinDir\Uninstall.ps1" @ua; return }
    if ($w.Action -eq 'remove') {
        Assert-Placement $w.Place; Stage (T 'Удаление раннера' 'Removing the runner')
        $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
        & "$WinDir\$($w.Script)" @rm; return
    }
    # install: в мастере — только ссылка, место и инструменты; токен, метки и регистрация — сразу после окружения
    $p = New-InstallParams
    $pre = Resolve-RunnerConflict $p
    if (-not $pre) { return }   # «Выход» — назад в главное меню
    if ($w.UserKind -eq 'new') {
        Stage (T "Создание пользователя $($w.NewName)" "Creating user $($w.NewName)")
        $sec = ConvertTo-SecureString -String $w.NewPassword -AsPlainText -Force
        New-RunnerUser $w.NewName $sec $w.NewAdmin $w.NewDocker
        if (-not (Test-WindowsLogon $p.ServiceUser $w.NewPassword)) { throw (T "Созданный пользователь $($p.ServiceUser) не может войти" "The created user $($p.ServiceUser) cannot log in") }
        Write-Step (T "Вход от имени $($p.ServiceUser) проверен" "Login as $($p.ServiceUser) verified")
        $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
    }
    if ($pre.Remove) {
        Stage (T 'Удаление текущего раннера' 'Removing the current runner')
        $saved = $env:RUNNER_TOKEN; $rm = $pre.Remove
        if ($null -ne $pre.Token) { if ($pre.Token) { $env:RUNNER_TOKEN = $pre.Token } else { Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue } }
        try { & "$WinDir\$($w.Script)" @rm } finally { $env:RUNNER_TOKEN = $saved }
    }
    Stage (T 'Шаг 1 из 2 · Подготовка окружения' 'Step 1 of 2 · Environment preparation')
    $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea
    if ($LASTEXITCODE -eq 5) { throw (T 'Недостаточно места на диске: раннер не устанавливается' 'Not enough disk space: the runner is not installed') }
    if ($LASTEXITCODE) { throw (Get-EnvFailedText $LASTEXITCODE) }
    if (-not (Complete-RegAfterEnv $p)) { Write-Warn (Get-RegCancelText); return }
    Stage (T 'Шаг 2 из 2 · Настройка раннера' 'Step 2 of 2 · Setting up the runner')
    & "$WinDir\$($w.Script)" @p
    Stage (T 'Готово' 'Done')
}

# GitHub, путь «по ссылке» с личным токеном (PAT) или входом gh: remove-токен скрипт получит сам
function Test-AutoRemoveToken { $w = $script:W; return ([bool]$w.Repo -and $w.Sys -eq '1' -and ([bool]$env:RUNNER_API_TOKEN -or (Invoke-TuiBusy (T 'Проверка входа в gh' 'Checking the gh login') { Test-GhLoggedIn $w.Repo.Server }))) }
# TUI: этапы выполняются отдельными процессами, экран показывает шаги, команды и вывод; в конце — итоговый экран:
# Enter / Esc — снова главное меню (итог остаётся в консоли). Возвращает код выхода.
function Complete-Tui([bool]$Ok, [string]$Message = '') {
    Show-PgFinish $(if ($Ok) { T 'Готово' 'Done' } else { T 'Завершено с ошибкой' 'Finished with an error' }) $Message (T 'Enter / Esc — главное меню (итог останется в консоли) · L — вывод' 'Enter / Esc — main menu (the summary stays in the console) · L — output')
    $script:SummaryShown = $true   # итог уже подтверждён на экране: второй раз «вернуться в меню» не спрашиваем
    Stop-Tui
    Write-PgSummary; if ($Message) { Write-Warn $Message }
    if ($Ok) { return 0 } else { return 1 }
}
function Invoke-PlanTui {
    $w = $script:W
    $script:TuiStep = 5
    # Вопрос, который Prepare-Env.ps1 задал бы во время установки, задаём сейчас: дочерний процесс работает без ввода
    $ea = $script:EnvArgs
    if ($w.Action -notin 'remove', 'uninst', 'purge' -and $ea.Docker -and -not $ea.Wsl -and -not (Test-WslInstalled)) {
        if (Invoke-Confirm 'WSL' (T 'WSL не установлен: Docker Desktop (бэкенд WSL 2) без него может не запуститься. Установить WSL вместе с остальным (потребуется перезагрузка)?' 'WSL is not installed: Docker Desktop (WSL 2 backend) may not start without it. Install WSL along with the rest (a reboot is required)?') $true) { $ea.Wsl = $true }
    }
    $runner = "& '$($script:WinDirQ)\$($w.Script)'"
    if ($w.Action -eq 'prepare') {
        Initialize-Pg @((T 'Подготовка окружения' 'Environment preparation'))
        $ok = Start-PgPhase 0 "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $script:EnvArgs)"
        return (Complete-Tui $ok)
    }
    if ($w.Action -in 'uninst', 'purge') {
        Initialize-Pg @($(if ($w.Action -eq 'uninst') { T 'Удаление раннера' 'Removing the runner' } else { T 'Удаление окружения раннера' 'Removing the runner environment' }))
        $ua = if ($w.Action -eq 'uninst') { $w.RemArgs } else { $w.PurgeArgs }
        $ok = Start-PgPhase 0 "& '$($script:WinDirQ)\Uninstall.ps1' $(ConvertTo-PsArgs $ua)"
        return (Complete-Tui $ok)
    }
    if ($w.Action -eq 'remove') {
        Assert-Placement $w.Place
        Initialize-Pg @((T 'Удаление раннера' 'Removing the runner'))
        $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
        $ok = Start-PgPhase 0 "$runner $(ConvertTo-PsArgs $rm)"
        return (Complete-Tui $ok)
    }
    # install: в мастере — только ссылка, место и инструменты; токен, метки и регистрация — сразу после окружения
    $p = New-InstallParams
    $pre = Resolve-RunnerConflict $p
    if (-not $pre) { Stop-Tui; return 0 }   # «Выход» — назад в главное меню
    $titles = @()
    if ($w.UserKind -eq 'new') { $titles += "$(T 'Пользователь' 'User') $($w.NewName)" }
    if ($pre.Remove) { $titles += (T 'Удаление текущего' 'Removing current') }
    $titles += (T 'Подготовка окружения' 'Environment preparation'), (T 'Настройка раннера' 'Runner setup')
    Initialize-Pg $titles
    $ph = 0
    if ($w.UserKind -eq 'new') {
        # пароль — только через окружение дочернего процесса
        $env:RS_NEW_PW = $w.NewPassword
        $nameQ = $w.NewName -replace "'", "''"; $userQ = $p.ServiceUser -replace "'", "''"
        $code = @"
. '$($script:WinDirQ)\Common.ps1'
`$sec = ConvertTo-SecureString -String `$env:RS_NEW_PW -AsPlainText -Force
New-RunnerUser '$nameQ' `$sec `$$($w.NewAdmin.ToString().ToLower()) `$$($w.NewDocker.ToString().ToLower())
if (-not (Test-WindowsLogon '$userQ' `$env:RS_NEW_PW)) { throw '$(T "Созданный пользователь не может войти" "The created user cannot log in")' }
Write-Step '$(T "Вход проверен" "Login verified")'
"@
        if (-not (Start-PgPhase 0 $code)) { return (Complete-Tui $false (T "Не удалось создать пользователя $($w.NewName)" "Could not create user $($w.NewName)")) }
        $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
        $ph++
    }
    if ($pre.Remove) {
        $saved = $env:RUNNER_TOKEN; $ok = $false
        if ($null -ne $pre.Token) { if ($pre.Token) { $env:RUNNER_TOKEN = $pre.Token } else { Remove-Item -Path Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue } }
        try { $ok = Start-PgPhase $ph "$runner $(ConvertTo-PsArgs $pre.Remove)" } finally { $env:RUNNER_TOKEN = $saved }
        if (-not $ok) { return (Complete-Tui $false (T 'Не удалось удалить текущий раннер' 'Could not remove the current runner')) }
        $ph++
    }
    if (-not (Start-PgPhase $ph "& '$($script:WinDirQ)\Prepare-Env.ps1' $(ConvertTo-PsArgs $script:EnvArgs)")) {
        return (Complete-Tui $false (T 'Подготовка окружения завершилась ошибкой — раннер не настраивался.' 'Environment preparation failed — the runner was not set up.'))
    }
    $ph++
    if (-not (Complete-RegAfterEnv $p)) { return (Complete-Tui $true (Get-RegCancelText)) }
    $ok = Start-PgPhase $ph "$runner $(ConvertTo-PsArgs $p)"
    return (Complete-Tui $ok)
}

# После операции или ошибки (в консоли, не в TUI): Enter / Esc — главное меню. Без консоли для ответа — выход ($false).
function Read-BackToMenu {
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive) { return $false }
    try { if ([Console]::IsInputRedirected) { return $false } } catch { return $false }
    Write-Host -Object ''
    Write-Host -Object (T 'Enter или Esc — вернуться в главное меню' 'Enter or Esc — back to the main menu') -ForegroundColor Cyan
    while ($true) {
        $k = [Console]::ReadKey($true)
        if ($k.Key -in 'Enter', 'Escape') { return $true }
    }
}

# Главный цикл: после операции или ошибки — снова главное меню; выход — только пункт «Выход» или Esc на первом экране.
$rc = 0
while ($true) {
    $script:Quit = $false; $script:SummaryShown = $false   # SummaryShown: итог подтверждён на экране TUI, не спрашивать снова
    try {
        Invoke-Wizard
        if ($script:Go) {
            if ($script:LicAutoMenu) { $script:EnvArgs.AcceptLicenses = $true; if ($script:W.Reg) { $script:W.Reg.AcceptLicenses = $true } }
            if ($script:Tui) { $rc = Invoke-PlanTui } else { Invoke-Plan; $rc = 0 }
        }
    } catch {
        Stop-PgChild; Stop-Tui
        $rc = 1; $script:SummaryShown = $false
        Write-Host -Object ''
        Write-Host -Object "$(T 'Ошибка' 'Error'): $($_.Exception.Message)" -ForegroundColor Red
        if ($_.InvocationInfo -and $_.InvocationInfo.PositionMessage) { Write-Host -Object $_.InvocationInfo.PositionMessage -ForegroundColor DarkGray }
        if ($_.ScriptStackTrace) { Write-Host -Object $_.ScriptStackTrace -ForegroundColor DarkGray }
    } finally {
        Stop-Tui
        Remove-Item -Path Env:\RUNNER_TOKEN, Env:\RUNNER_API_TOKEN, Env:\RUNNER_SERVICE_PASSWORD, Env:\CI_SERVER_TOKEN, Env:\RS_NEW_PW -ErrorAction SilentlyContinue   # не оставляем секреты в сессии
    }
    if ($script:Quit) { break }
    if (-not $script:SummaryShown -and -not (Read-BackToMenu)) { break }
    if ($script:Tui) { Start-Tui }
}
exit $rc
