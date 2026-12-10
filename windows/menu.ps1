<#
.SYNOPSIS  Меню-мастер: площадка → пользователь → инструменты → токен → запуск.
           Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются после подтверждения.
.EXAMPLE   .\menu-windows.cmd   (двойной клик или cmd; сам запросит права администратора)
#>
$WinDir = $PSScriptRoot   # скрипты лежат рядом с этим файлом (windows\)
. "$WinDir\Common.ps1"
Assert-Admin
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ───────────────────────── язык интерфейса / UI language ─────────────────────────
# $env:MENU_LANG = ru|en пропускает вопрос о языке. Тексты самих скриптов установки остаются на русском; ход установки (шаги, результаты, итог) — на выбранном языке.
$script:Lang = $env:MENU_LANG
function T([string]$ru, [string]$en) { if ($script:Lang -eq 'en') { $en } else { $ru } }   # T 'по-русски' 'English'
function Select-Language {
    if ($script:Lang -in 'ru', 'en') { return }
    Write-Host ''; Write-Host '  1) Русский'; Write-Host '  2) English'
    while ($true) {
        $r = Read-Host '› Язык / Language [1]'
        if (-not $r -or $r -in '1', 'ru', 'RU') { $script:Lang = 'ru'; break }
        if ($r -in '2', 'en', 'EN') { $script:Lang = 'en'; break }
    }
    $env:MENU_LANG = $script:Lang
}
Select-Language

# ───────────────────────── оформление ─────────────────────────
function Get-Width { try { $w = $Host.UI.RawUI.WindowSize.Width } catch { $w = 80 }; if ($w -gt 100) { $w = 100 }; if ($w -lt 60) { $w = 60 }; return $w }
function Get-Pad([string]$s, [int]$w) { if ($s.Length -gt $w) { $s = $s.Substring(0, $w - 1) + '…' }; return $s + (' ' * ($w - $s.Length)) }
$script:StepNames = if ($script:Lang -eq 'en') { @('Platform', 'User', 'Tools', 'Token', 'Run') } else { @('Площадка', 'Пользователь', 'Инструменты', 'Токен', 'Запуск') }
function Show-Header([int]$N, [string]$Title) {
    try { Clear-Host } catch { }
    $inner = (Get-Width) - 2
    Write-Host ('╔' + ('═' * $inner) + '╗') -ForegroundColor Cyan
    Write-Host '║ ' -NoNewline -ForegroundColor Cyan; Write-Host (Get-Pad "RUNNER SETUP · Windows · $Title" ($inner - 1)) -NoNewline; Write-Host '║' -ForegroundColor Cyan
    Write-Host ('╚' + ('═' * $inner) + '╝') -ForegroundColor Cyan
    if ($N -gt 0) {
        Write-Host ' ' -NoNewline
        for ($i = 0; $i -lt $script:StepNames.Count; $i++) {
            $t = "{0} {1}" -f ($i + 1), $script:StepNames[$i]
            if ($i + 1 -eq $N) { Write-Host "● $t" -NoNewline -ForegroundColor Green }
            elseif ($i + 1 -lt $N) { Write-Host "✓ $t" -NoNewline -ForegroundColor DarkGray }
            else { Write-Host "○ $t" -NoNewline -ForegroundColor DarkGray }
            if ($i -lt $script:StepNames.Count - 1) { Write-Host ' › ' -NoNewline -ForegroundColor DarkGray }
        }
        Write-Host ''
    }
    Write-Host ''
}
function Write-Hint([string]$t) { Write-Host $t -ForegroundColor DarkGray }
function Write-Rule { Write-Host ('─' * (Get-Width)) -ForegroundColor DarkGray }
function Write-Row([string]$k, [string]$v) { Write-Host (Get-Pad $k 14) -NoNewline -ForegroundColor DarkGray; Write-Host " $v" }

function Read-Value([string]$Prompt, [string]$Default = '', [switch]$Required) {
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $v = Read-Host "› $Prompt$suffix"
        if (-not $v) { $v = $Default }
        if ($v -or -not $Required) { return $v }
        Write-Warn (T 'Поле обязательно' 'Required field')
    }
}
function Read-RunnerName([string]$Prompt) {
    while ($true) {
        $buf = ''
        try {
            Write-Host "${Prompt}: " -NoNewline
            while ($true) {
                $k = [Console]::ReadKey($true)
                if ($k.Key -eq 'Enter') { break }
                if ($k.Key -eq 'Backspace') {
                    if ($buf.Length) { $buf = $buf.Substring(0, $buf.Length - 1); Write-Host "`b `b" -NoNewline }
                    continue
                }
                $c = ([string]$k.KeyChar).ToLowerInvariant()
                if ($c.Length -eq 1 -and (Test-RunnerName $c)) { $buf += $c; Write-Host $c -NoNewline }
            }
            Write-Host ''
        } catch [InvalidOperationException] {
            # ввод перенаправлен (не консоль): читаем строку и чистим целиком
            $buf = (-join ((Read-Host $Prompt).ToLowerInvariant().ToCharArray() | Where-Object { Test-RunnerName ([string]$_) }))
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
        $s = Read-Host "› $Prompt $(T '(ввод скрыт)' '(input hidden)')" -AsSecureString
        $v = ConvertTo-Plain $s
        if ($v) { return $v }
        Write-Warn (T 'Поле обязательно' 'Required field')
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host "› $Prompt ($d)"
    if (-not $v) { return $Default }
    return $v -match '^[yYдД]'
}

# Чекбоксы стеков. Базовая группа (подготовка окружения + установка раннера) всегда включена и заблокирована.
# «Full package» = все остальные пункты: ввод 0 отмечает/снимает все; сам он отмечен, только когда отмечены все.
$script:Stacks = [ordered]@{
    BuildTools='Visual Studio Build Tools (MSVC)'; Docker='Docker Desktop'; Node='Node.js LTS'; Go='Go'
    Java='Temurin JDK 17 + Maven'; Dotnet='.NET SDK 8'; Rust='Rust (rustup)'; Cloud='kubectl + Helm'
    Installers='Установщики: WiX v4+, NSIS, Inno Setup'; Wix3='WiX Toolset 3.14'; Ruby='Ruby + DevKit'; Php='PHP + Composer'
    Terraform='Terraform'; Aws='AWS CLI v2'; Azure='Azure CLI'; Android='Android SDK'; Ndk='Android NDK (включает Android SDK)'
    Chrome='Google Chrome'; Firefox='Firefox'; Webdrivers='ChromeDriver + Geckodriver'; Gh='GitHub CLI'
    Utils='yq, shellcheck, zstd'; Llvm='Clang / LLVM'; Mingw='MSYS2 (gcc, gdb)'; Gradle='Gradle (включает JDK)'
    Pwsh='PowerShell 7 + Pester + PSScriptAnalyzer'; Podman='Podman'; Packer='Packer'; Gcloud='Google Cloud CLI'
    Chocolatey='Chocolatey'
    Jdks='JDK 8, 11, 17, 21, 25 (Temurin)'; Dotnetall='.NET SDK 8, 9, 10'; Kotlin='Kotlin'; Swift='Swift'; Bazel='Bazel (Bazelisk)'
    Haskell='Haskell: GHC, Cabal, Stack (через Chocolatey)'; Julia='Julia'; R='R'; Perl='Strawberry Perl'; Miniconda='Miniconda'
    Pipx='pipx'; Vcpkg='vcpkg'; Ant='Apache Ant'; Sbt='sbt'; Databases='PostgreSQL, MySQL, MongoDB (службы выключены)'
    Webservers='nginx, Apache (через Chocolatey; службы выключены)'; Bicep='Bicep'; Azcopy='AzCopy'; Sam='AWS SAM CLI + Session Manager plugin'
    Kind='Kind, Minikube, Kustomize'; Azdevops='Azure CLI: расширение azure-devops'; Selenium='Selenium server'; Edge='Microsoft Edge'
    Imagemagick='ImageMagick'; Winappdriver='WinAppDriver'; Androidextra='Android: эмулятор, платформы 35/36, build-tools 35/36, CMake'
    Npmtools='Node-инструменты: newman, lerna, parcel, yarn'; Fastlane='Fastlane'; Pulumi='Pulumi'
    Nvm='nvm-windows'; Pythons='uv, Python 3.10–3.14, PyPy, Poetry'; Phpextras='PHPUnit'; Codeql='CodeQL bundle (~1 ГБ)'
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
    }
    foreach ($k in $en.Keys) { $script:Stacks[$k] = $en[$k] }
}
$script:GroupEn = @{
    'Языки и рантаймы' = 'Languages and runtimes'; 'Сборка и компиляторы' = 'Build and compilers'; 'Контейнеры и облако' = 'Containers and cloud'
    'Базы и сервисы' = 'Databases and services'; 'Android и мобильные' = 'Android and mobile'; 'Браузеры и тесты' = 'Browsers and testing'
    'Установщики' = 'Installers'; 'Безопасность' = 'Security'; 'Инструменты' = 'Tools'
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
    $listed = ($script:Groups.Values | ForEach-Object { $_ -split ' ' }) | Where-Object { $_ }
    $script:Groups['Инструменты'] = ((@($script:Stacks.Keys) | Where-Object { $listed -notcontains $_ }) -join ' ')
    foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel.ContainsKey($k)) { $script:Sel[$k] = $true } }   # по умолчанию отмечено всё
}
function Get-GroupKeys([string]$g) { @($script:Groups[$g] -split ' ' | Where-Object { $_ -and $script:Stacks.Contains($_) }) }
function Get-GroupState([string]$g) { $ks = Get-GroupKeys $g; $n = @($ks | Where-Object { $script:Sel[$_] }).Count; return @{ On = $n; Total = $ks.Count } }
function Get-GroupMark([string]$g) { $s = Get-GroupState $g; if ($s.On -eq $s.Total) { 'x' } elseif ($s.On -eq 0) { ' ' } else { '~' } }
function Switch-Group([string]$g) { $v = ((Get-GroupMark $g) -ne 'x'); foreach ($k in (Get-GroupKeys $g)) { $script:Sel[$k] = $v } }
function Test-AllSelected { foreach ($k in $script:Stacks.Keys) { if (-not $script:Sel[$k]) { return $false } }; return $true }
function Get-SelectedCount { @($script:Stacks.Keys | Where-Object { $script:Sel[$_] }).Count }
function Get-ToolsSummary { if (Test-AllSelected) { "Full package ($(T 'все' 'all') $(Get-SelectedCount)) + $(T 'базовая группа' 'base group')" } else { "$(T 'выбрано' 'selected') $(Get-SelectedCount) / $($script:Stacks.Count) + $(T 'базовая группа' 'base group')" } }

function Show-GroupScreen([string]$g) {
    $keys = Get-GroupKeys $g
    while ($true) {
        Show-Header 3 "$(T "Инструменты" "Tools") · $(Get-GroupLabel $g)"
        $st = Get-GroupState $g
        Write-Host ("  [{0}] {3} ({1}/{2})   " -f (Get-GroupMark $g), $st.On, $st.Total, (T 'Все в группе' 'All in group')) -NoNewline
        Write-Hint (T '«a» — отметить/снять все' '«a» — select/clear all')
        Write-Host ''
        $colw = (Get-Width) - 6; $two = ((Get-Width) -ge 96); if ($two) { $colw = [int][Math]::Floor(((Get-Width) - 8) / 2) }
        $step = if ($two) { 2 } else { 1 }
        for ($i = 0; $i -lt $keys.Count; $i += $step) {
            $line = ''
            for ($n = $i; $n -lt $i + $step -and $n -lt $keys.Count; $n++) {
                $m = if ($script:Sel[$keys[$n]]) { 'x' } else { ' ' }
                $line += ('  {0,2}) [{1}] ' -f ($n + 1), $m) + (Get-Pad $script:Stacks[$keys[$n]] ($colw - 10))
            }
            Write-Host $line
        }
        Write-Host ''; Write-Rule
        Write-Hint (T 'Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам' 'Number — toggle (several separated by spaces) · a — whole group · Enter — back to groups')
        $line = (Read-Host ("› " + (T 'Выбор' 'Choice'))) -replace ',', ' '
        if (-not $line.Trim()) { return }
        foreach ($t in ($line -split '\s+' | Where-Object { $_ })) {
            if ($t -in 'a', 'A', 'ф', 'Ф') { Switch-Group $g }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $keys.Count) { $k = $keys[[int]$t - 1]; $script:Sel[$k] = -not $script:Sel[$k] }
        }
    }
}
function Select-Tools {
    Initialize-Groups
    $names = @($script:Groups.Keys); $msg = ''
    while ($true) {
        Show-Header 3 (T 'Набор инструментов' 'Tool set')
        Write-Host '  [x] ' -NoNewline -ForegroundColor DarkGray; Write-Host (T 'Базовая группа' 'Base group') -NoNewline; Write-Host (' — ' + (T 'Git, jq, CMake, Python, установка раннера (заблокирована)' 'Git, jq, CMake, Python, runner install (locked)')) -ForegroundColor DarkGray
        $m = if (Test-AllSelected) { 'x' } else { ' ' }
        Write-Host ("   0) [{0}] Full package — {3}  ({4} {1}/{2})" -f $m, (Get-SelectedCount), $script:Stacks.Count, (T 'все группы целиком' 'all groups'), (T 'выбрано' 'selected'))
        Write-Host ''
        for ($i = 0; $i -lt $names.Count; $i++) {
            $s = Get-GroupState $names[$i]
            Write-Host ("  {0,2}) [{1}] {2} ({3}/{4})" -f ($i + 1), (Get-GroupMark $names[$i]), (Get-Pad (Get-GroupLabel $names[$i]) 26), $s.On, $s.Total)
        }
        Write-Host ''; Write-Rule
        Write-Hint (T 'N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить' 'N — open group · tN — toggle whole group · 0 — Full package · Enter — continue')
        if ($msg) { Write-Warn $msg; $msg = '' }
        $line = (Read-Host ("› " + (T 'Выбор' 'Choice'))) -replace ',', ' '
        if (-not $line.Trim()) { break }
        foreach ($t in ($line -split '\s+' | Where-Object { $_ })) {
            if ($t -eq '0') { $v = -not (Test-AllSelected); foreach ($k in $script:Stacks.Keys) { $script:Sel[$k] = $v } }
            elseif ($t -match '^[tTтТ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $names.Count) { Switch-Group $names[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $names.Count) { Show-GroupScreen $names[[int]$t - 1] }
            elseif ($t -in 'b', 'B') { $msg = (T 'Базовую группу снять нельзя' 'The base group cannot be cleared') }
            else { $msg = "$(T 'Неизвестный пункт' 'Unknown option'): $t" }
        }
    }
    $e = @{}
    if (Test-AllSelected) { $e.Full = $true } else { foreach ($k in $script:Stacks.Keys) { if ($script:Sel[$k]) { $e[$k] = $true } } }
    $script:EnvArgs = $e
}

# ───────────────────────── шаги мастера ─────────────────────────
$script:W = @{}    # состояние мастера
function Step-Platform {
    Show-Header 1 (T 'Куда подключаем раннер?' 'Where should the runner connect?')
    Write-Host '  1) GitHub Actions'
    Write-Host '  2) GitLab Runner'
    Write-Host '  3) Gitea / Forgejo'
    Write-Host (T '  4) Только подготовить окружение (без раннера)' '  4) Only prepare the environment (no runner)')
    Write-Host (T '  5) Удалить раннер' '  5) Remove a runner')
    Write-Host (T '  6) Раннер внутри WSL (Linux в Windows)' '  6) Runner inside WSL (Linux on Windows)')
    Write-Host (T '  0) Выход' '  0) Exit')
    Write-Host ''; Write-Rule
    while ($true) {
        $c = Read-Value (T 'Выбор' 'Choice') -Required
        if ($c -in '0', '1', '2', '3', '4', '5', '6') { break }
        Write-Warn "$(T 'Неизвестный пункт' 'Unknown option'): $c"
    }
    $script:W.Sys = $c; $script:W.Action = 'install'
    if ($c -eq '0') { return $false }
    if ($c -eq '6') { $script:W.Action = 'wsl'; return $true }
    if ($c -eq '4') { $script:W.Action = 'prepare'; return $true }
    if ($c -eq '5') {
        $script:W.Action = 'remove'
        Write-Host ''
        while ($true) { $r = Read-Value (T 'Какой раннер удалить? 1) GitHub 2) GitLab 3) Gitea' 'Which runner to remove? 1) GitHub 2) GitLab 3) Gitea') -Required; if ($r -in '1', '2', '3') { break }; Write-Warn (T 'Неизвестный пункт' 'Unknown option') }
        $script:W.Sys = $r
    }
    $script:W.Plat = @{ '1' = 'github'; '2' = 'gitlab'; '3' = 'gitea' }[$script:W.Sys]
    $script:W.Script = @{ '1' = 'GitHub-Runner.ps1'; '2' = 'GitLab-Runner.ps1'; '3' = 'Gitea-Runner.ps1' }[$script:W.Sys]
    return $true
}

# Пользователь: системная учётная запись / текущий / существующий / новый с нужными правами
function Step-User([hashtable]$p) {
    $w = $script:W; $w.UserKind = 'system'; $w.NewAdmin = $false; $w.NewDocker = $true; $w.PwdState = ''
    Remove-Item Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue
    $cur = "$env:USERDOMAIN\$env:USERNAME"
    Write-Host (T 'Пользователь (учётная запись службы), от которого работает раннер' 'User (service account) the runner runs as') -ForegroundColor White
    Write-Host (T '  1) Системная учётная запись (по умолчанию, пароль не нужен)' '  1) System account (default, no password needed)')
    Write-Host "  2) $(T 'Текущий пользователь' 'Current user'): $cur"
    Write-Host (T '  3) Выбрать существующего локального пользователя' '  3) Choose an existing local user')
    if ($w.Action -eq 'install') { Write-Host (T '  4) Создать нового с нужными правами' '  4) Create a new user with the required rights') }
    while ($true) {
        $c = Read-Value (T 'Выбор' 'Choice') '1'
        if (($c -in '1', '2', '3') -or ($c -eq '4' -and $w.Action -eq 'install')) { break }
        Write-Warn "$(T 'Неизвестный пункт' 'Unknown option'): $c"
    }
    switch ($c) {
        '1' { return }
        '2' { $w.UserKind = 'current'; $p.ServiceUser = $cur }
        '3' {
            $w.UserKind = 'existing'
            $names = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Enabled } | ForEach-Object { $_.Name })
            if ($names.Count) {
                Write-Host ''; Write-Host (T 'Существующие пользователи:' 'Existing users:') -ForegroundColor White
                for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ("  {0,2}) {1}" -f ($i + 1), $names[$i]) }
                Write-Hint (T 'Номер из списка или имя пользователя (можно DOMAIN\user).' 'A number from the list or a user name (DOMAIN\user is allowed).')
            }
            $u = Read-Value (T 'Пользователь' 'User') $(if ($names.Count) { $names[0] } else { '' }) -Required
            if ($u -match '^\d+$' -and [int]$u -ge 1 -and [int]$u -le $names.Count) { $u = $names[[int]$u - 1] }
            if ($u -notmatch '\\') { $u = "$env:COMPUTERNAME\$u" }
            $p.ServiceUser = $u
        }
        '4' {
            $w.UserKind = 'new'
            while ($true) {
                $n = Read-Value (T 'Имя нового пользователя' 'New user name') 'runner'
                if ($n -notmatch '^[A-Za-z0-9_.-]{1,20}$') { Write-Warn (T 'Допустимо: латинские буквы, цифры, _ . - (до 20 символов)' 'Allowed: Latin letters, digits, _ . - (up to 20 characters)'); continue }
                if (Get-LocalUser -Name $n -ErrorAction SilentlyContinue) { Write-Warn (T "Пользователь $n уже существует — выберите «существующего» или другое имя" "User $n already exists — choose an existing user or another name"); continue }
                break
            }
            $p.ServiceUser = "$env:COMPUTERNAME\$n"; $w.NewName = $n
            while ($true) {
                $a = Read-Secret "$(T 'Пароль для' 'Password for') $n"; $b = Read-Secret (T 'Повторите пароль' 'Repeat password')
                if ($a -eq $b) { $w.NewPassword = $a; break }
                Write-Warn (T 'Пароли не совпали' 'Passwords do not match')
            }
            while ($true) {
                Write-Host ''; Write-Host (T 'Права нового пользователя (номер — переключить, Enter — готово)' 'Rights of the new user (number — toggle, Enter — done)') -ForegroundColor White
                Write-Host (("  1) [{0}] " + (T 'Администратор (группа Administrators)' 'Administrator (Administrators group)')) -f $(if ($w.NewAdmin) { 'x' } else { ' ' }))
                Write-Host (("  2) [{0}] " + (T 'Группа docker-users — работа с Docker Desktop' 'docker-users group — work with Docker Desktop')) -f $(if ($w.NewDocker) { 'x' } else { ' ' }))
                Write-Hint (T '  Право «Вход в качестве службы» выдаётся всегда.' '  The "Log on as a service" right is always granted.')
                $l = Read-Host ("› " + (T 'Выбор' 'Choice'))
                if (-not $l.Trim()) { break }
                foreach ($t in ($l -split '[\s,]+' | Where-Object { $_ })) { if ($t -eq '1') { $w.NewAdmin = -not $w.NewAdmin } elseif ($t -eq '2') { $w.NewDocker = -not $w.NewDocker } }
            }
        }
    }
    # Текущий/существующий: пароль вводится скрыто и проверяется (LogonUser), три попытки
    if ($w.Action -eq 'install' -and $w.UserKind -in 'current', 'existing') {
        $u = $p.ServiceUser; $ok = $false
        for ($try = 1; $try -le 3 -and -not $ok; $try++) {
            $pw = Read-Secret "$(T 'Пароль учётной записи' 'Account password') $u"
            if (Test-WindowsLogon $u $pw) { $env:RUNNER_SERVICE_PASSWORD = $pw; $ok = $true; Write-Step (T "Вход от имени $u проверен" "Login as $u verified") }
            else { Write-Warn (T "Не удалось войти от имени ${u}: неверный пароль или учётная запись недоступна (попытка $try из 3)" "Could not log in as ${u}: wrong password or account unavailable (attempt $try of 3)") }
        }
        if (-not $ok) { throw (T "Не удалось войти от имени $u" "Could not log in as $u") }
    }
}

# Шаг 2: способ установки, пользователь, каталог -> хэш-таблица параметров
function Step-Place {
    $w = $script:W; $r = @{}
    Show-Header 2 (T 'Способ установки, пользователь, каталог' 'Install mode, user, directory')
    if ($w.Action -eq 'install') {
        Write-Host (T 'Способ установки' 'Install mode') -ForegroundColor White
        Write-Host (T '  1) Нативно (служба / задача планировщика)' '  1) Native (service / scheduled task)')
        Write-Host (T '  2) В Docker-контейнере: linux-runner (Linux-контейнер)' '  2) In a Docker container: linux-runner (Linux container)')
        Write-Host (T '  3) В Docker-контейнере: windows-runner (Windows-контейнер)' '  3) In a Docker container: windows-runner (Windows container)')
        $ch = Read-Value (T 'Выбор' 'Choice') '1'
        if ($ch -eq '2' -or $ch -eq '3') { $r.Mode = 'Docker'; $r.ContainerOs = $(if ($ch -eq '3') { 'Windows' } else { 'Linux' }) } else { $r.Mode = 'Native' }
        if ($r.Mode -eq 'Docker') {
            $want = $r.ContainerOs.ToLower()
            $ds = Get-DockerState
            if ($ds -eq 'missing') {
                Write-Warn (T 'Docker не установлен.' 'Docker is not installed.')
                if (Read-YesNo (T 'Установить Docker Desktop сейчас (winget)?' 'Install Docker Desktop now (winget)?') $true) {
                    if (-not (Install-DockerDesktop)) { Write-Hint (T $script:DockerInstallHint $script:DockerInstallHint) }
                    else { Write-Hint (T 'После установки перезагрузите хост и запустите Docker Desktop; затем запустите меню снова.' 'After installing, reboot and start Docker Desktop, then run the menu again.') }
                } else { Write-Hint $script:DockerInstallHint }
            } elseif ($ds -eq 'stopped') {
                Write-Warn (T 'Docker установлен, но не запущен.' 'Docker is installed but not running.')
                if (Read-YesNo (T 'Запустить Docker Desktop сейчас?' 'Start Docker Desktop now?') $true) {
                    if (Start-DockerDesktop) { $ds = 'ok' } else { Write-Hint (T 'Не удалось дождаться демона: запустите Docker Desktop вручную и дождитесь «Engine running».' 'The daemon did not come up: start Docker Desktop manually and wait for "Engine running".') }
                }
            }
            if ($ds -eq 'ok' -and (Get-DockerOs) -ne $want) {
                Write-Warn (T "Docker сейчас в режиме $(Get-DockerOs)-контейнеров, а выбран $want." "Docker is in $(Get-DockerOs) containers mode but $want was chosen.")
                if (Read-YesNo (T 'Переключить Docker Desktop автоматически?' 'Switch Docker Desktop automatically?') $true) { if (-not (Switch-DockerOs $want)) { $ds = 'wrongos'; Write-Hint (T "Не получилось: в трее Docker Desktop выберите «Switch to $($r.ContainerOs) containers»." "Failed: in the Docker Desktop tray choose 'Switch to $($r.ContainerOs) containers'.") } }
                else { $ds = 'wrongos'; Write-Hint (T "В трее Docker Desktop выберите «Switch to $($r.ContainerOs) containers»." "In the Docker Desktop tray choose 'Switch to $($r.ContainerOs) containers'.") }
            }
            if ($ds -ne 'ok') {
                if (Read-YesNo (T 'Переключиться на нативный режим?' 'Switch to native mode?') $true) { $r.Mode = 'Native' }
                else { Write-Hint (T 'Продолжаем в Docker-режиме: до установки Docker сам запуск раннера завершится ошибкой.' 'Continuing in Docker mode: the runner install will fail until Docker is available.') }
            }
        }
        Write-Host ''
    }
    if ($r.Mode -ne 'Docker') { Step-User $r } else { $w.UserKind = 'system'; Write-Hint (T 'Docker-режим: отдельный пользователь службы не нужен.' 'Docker mode: no separate service user is needed.') }
    $profile_ = if ($r.ServiceUser) { Join-Path "$env:SystemDrive\Users" ($r.ServiceUser.Split('\')[-1]) } else { $env:USERPROFILE }
    Write-Host ''; Write-Host (T 'Каталог раннера (в Docker-режиме файлы лежат в подпапке docker)' 'Runner directory (in Docker mode the files are in the docker subfolder)') -ForegroundColor White
    Write-Host "  1) $profile_\runner ($(T 'по умолчанию' 'default'))"
    Write-Host "  2) $profile_\git-runner\<$(T 'имя' 'name')>\$($w.Plat)"
    Write-Host (T '  3) Свой путь' '  3) Custom path')
    $w.DirDesc = "$profile_\runner"
    switch (Read-Value (T 'Выбор' 'Choice') '1') {
        '2' { $r.Folder = Read-RunnerName (T 'Имя — строчная латиница, цифры, тире' 'Name — lowercase Latin letters, digits, dashes'); $w.DirDesc = "$profile_\git-runner\$($r.Folder)\$($w.Plat)" }
        '3' { $r.Dir = Read-Value (T 'Полный путь' 'Full path') -Required; $w.DirDesc = $r.Dir }
    }
    $w.Place = $r
}

# Шаг 4: регистрация (токен вводится здесь, скрыто)
function Step-Register {
    $w = $script:W; $p = @{}; Remove-Item Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    $docker = ($w.Place.Mode -eq 'Docker')
    $lin = $docker -and ($w.Place.ContainerOs -ne 'Windows')   # docker.sock есть только у Linux-контейнеров
    Show-Header 4 (T 'Регистрация раннера и токен' 'Runner registration and token')
    switch ($w.Sys) {
        '1' {
            Write-Hint (T 'Токен: Settings → Actions → Runners → New self-hosted runner (действует около часа).' 'Token: Settings → Actions → Runners → New self-hosted runner (valid for about an hour).')
            $p.Url = Read-Value (T 'URL репозитория или организации (https://github.com/OWNER[/REPO])' 'Repository or organization URL (https://github.com/OWNER[/REPO])') -Required
            $env:RUNNER_TOKEN = Read-Secret (T 'Registration-токен' 'Registration token')
            $p.Name = Read-Value (T 'Имя раннера' 'Runner name') $env:COMPUTERNAME
            $l = Read-Value (T 'Метки через запятую (необязательно)' 'Labels, comma-separated (optional)'); if ($l) { $p.Labels = $l }
            if (Read-YesNo (T 'Одноразовый (ephemeral)?' 'Ephemeral (one-off)?')) { $p.Ephemeral = $true }
            if ($lin -and (Read-YesNo (T 'Пробросить docker.sock в контейнер (docker-задачи в workflow)?' 'Pass docker.sock into the container (docker jobs in workflows)?'))) { $p.DockerSocket = $true }
        }
        '2' {
            Write-Hint (T 'Токен: Settings → CI/CD → Runners → New project runner (glrt-…).' 'Token: Settings → CI/CD → Runners → New project runner (glrt-…).')
            $p.Url = Read-Value 'URL GitLab' 'https://gitlab.com'
            $env:RUNNER_TOKEN = Read-Secret (T 'Runner-токен (glrt-...)' 'Runner token (glrt-...)')
            $p.Name = Read-Value (T 'Имя раннера' 'Runner name') $env:COMPUTERNAME
            $p.Executor = if ($docker -and -not $lin) { 'shell' } elseif ($docker) { Read-Value 'Executor (shell/docker)' 'shell' } else { Read-Value 'Executor (shell/docker-windows)' 'shell' }
            if ($p.Executor -like 'docker*' -and -not (Test-DockerReady)) { Write-Warn (T 'Docker недоступен (не установлен или не запущен): executor docker потребует Docker Desktop. Используйте shell или сначала установите Docker.' 'Docker is unavailable (not installed or not running): the docker executor needs Docker Desktop. Use shell or install Docker first.') }
            if ($lin -and $p.Executor -eq 'docker' -and (Read-YesNo (T 'Пробросить docker.sock в контейнер (без него executor docker не работает)?' 'Pass docker.sock into the container (executor docker needs it)?'))) { $p.DockerSocket = $true }
        }
        '3' {
            Write-Hint (T 'Токен: Settings → Actions → Runners → Create new runner.' 'Token: Settings → Actions → Runners → Create new runner.')
            $p.Url = Read-Value 'URL Gitea/Forgejo' -Required
            $env:RUNNER_TOKEN = Read-Secret (T 'Registration-токен' 'Registration token')
            $p.Name = Read-Value (T 'Имя раннера' 'Runner name') $env:COMPUTERNAME
            $p.Labels = if ($docker) { Read-Value (T 'Метки (пусто = по умолчанию образа)' 'Labels (empty = image default)') } else { Read-Value (T 'Метки' 'Labels') 'windows:host' }
            if ($lin -and (Read-YesNo (T 'Пробросить docker.sock в контейнер (docker-задачи в workflow)?' 'Pass docker.sock into the container (docker jobs in workflows)?'))) { $p.DockerSocket = $true }
        }
    }
    $w.Reg = $p
}
function Step-RemoveToken {
    if ($script:W.Sys -eq '1') {
        Show-Header 3 (T 'Токен удаления' 'Removal token')
        Write-Hint (T 'Remove-токен: Settings → Actions → Runners → ваш раннер → Remove.' 'Remove token: Settings → Actions → Runners → your runner → Remove.')
        $env:RUNNER_TOKEN = Read-Secret (T 'Remove-токен GitHub' 'GitHub remove token')
    }
}

function Show-Summary {
    $w = $script:W; $names = @{ '1' = 'GitHub Actions'; '2' = 'GitLab Runner'; '3' = 'Gitea / Forgejo' }
    Show-Header 5 (T 'Проверьте параметры' 'Review the settings')
    switch ($w.Action) {
        'prepare' { Write-Row (T 'Действие' 'Action') (T 'Подготовка окружения' 'Environment preparation'); Write-Row (T 'Инструменты' 'Tools') (Get-ToolsSummary) }
        'remove' {
            Write-Row (T 'Действие' 'Action') "$(T 'Удаление раннера' 'Remove runner') $($names[$w.Sys])"; Write-Row (T 'Пользователь' 'User') $(if ($w.Place.ServiceUser) { $w.Place.ServiceUser } else { T 'системная учётная запись' 'system account' }); Write-Row (T 'Каталог' 'Directory') $w.DirDesc
            if ($w.Sys -eq '1') { Write-Row (T 'Токен' 'Token') (T "введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)" "entered ($($env:RUNNER_TOKEN.Length) chars, hidden)") }
        }
        'install' {
            $kind = switch ($w.UserKind) { 'system' { T 'системная, пароль не нужен' 'system, no password needed' } 'current' { T 'текущий, вход проверен' 'current, login verified' } 'existing' { T 'существующий, вход проверен' 'existing, login verified' }
                'new' { "$(T 'будет создан' 'will be created'); Administrators: $(if ($w.NewAdmin) { T 'да' 'yes' } else { T 'нет' 'no' }); docker-users: $(if ($w.NewDocker) { T 'да' 'yes' } else { T 'нет' 'no' })" } }
            Write-Row (T 'Площадка' 'Platform') $names[$w.Sys]
            Write-Row (T 'Способ' 'Mode') $(if ($w.Place.Mode -eq 'Docker') { "Docker ($(if ($w.Place.ContainerOs -eq 'Windows') { 'windows-runner' } else { 'linux-runner' }))" } else { T 'нативно (служба)' 'native (service)' })
            Write-Row (T 'Пользователь' 'User') "$(if ($w.Place.ServiceUser) { $w.Place.ServiceUser } else { 'LocalSystem' })  ($kind)"
            Write-Row (T 'Каталог' 'Directory') $w.DirDesc; Write-Row (T 'Инструменты' 'Tools') (Get-ToolsSummary)
            Write-Row 'URL' $w.Reg.Url; Write-Row (T 'Токен' 'Token') (T "введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)" "entered ($($env:RUNNER_TOKEN.Length) chars, hidden)"); Write-Row (T 'Имя раннера' 'Runner name') $w.Reg.Name
            if ($w.Reg.Labels) { Write-Row (T 'Метки' 'Labels') $w.Reg.Labels }
        }
    }
    Write-Host ''; Write-Rule
}

# ───────────────────────── WSL ─────────────────────────
# Установка раннера внутри WSL: запускаем Linux-меню в выбранном дистрибутиве
function Invoke-WslSetup {
    Show-Header 0 (T 'Раннер внутри WSL' 'Runner inside WSL')
    if (-not (Test-WslInstalled)) {
        Write-Warn (T 'WSL не установлен. Установка (потребуется перезагрузка): wsl --install -d Ubuntu' 'WSL is not installed. Install it (a reboot is required): wsl --install -d Ubuntu')
        if (Read-YesNo (T 'Установить WSL сейчас?' 'Install WSL now?') $true) {
            if ((Install-Wsl) -and (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { [void](Install-WslDistro 'Ubuntu') }
            Write-Step (T 'После перезагрузки и первого запуска Ubuntu запустите это меню снова.' 'After rebooting and the first Ubuntu launch, run this menu again.')
        } else { Write-Hint $script:WslInstallHint }
        return
    }
    $old = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = [Text.Encoding]::Unicode; $distros = @(wsl.exe -l -q | ForEach-Object { ($_ -replace "`0", '').Trim() } | Where-Object { $_ }) } finally { [Console]::OutputEncoding = $old }
    $distros = @($distros | Where-Object { $_ -notmatch '^docker-desktop' })
    if (-not $distros.Count) {
        Write-Warn (T 'Нет установленных дистрибутивов WSL.' 'No WSL distributions are installed.')
        if (-not (Read-YesNo (T 'Установить Ubuntu сейчас?' 'Install Ubuntu now?'))) { Write-Hint (T 'Вручную: wsl --install -d Ubuntu (потребуется перезагрузка и первый запуск Ubuntu).' 'Manually: wsl --install -d Ubuntu (reboot and first Ubuntu launch required).') }
        else { [void](Install-WslDistro 'Ubuntu'); Write-Step (T 'После перезагрузки и первого запуска Ubuntu запустите это меню снова.' 'After rebooting and the first Ubuntu launch, run this menu again.') }
        return
    }
    Write-Host (T 'Дистрибутивы WSL:' 'WSL distributions:') -ForegroundColor White
    for ($i = 0; $i -lt $distros.Count; $i++) { Write-Host ("  {0}) {1}" -f ($i + 1), $distros[$i]) }
    $c = Read-Value (T 'Выбор' 'Choice') '1'
    if ($c -notmatch '^\d+$' -or [int]$c -lt 1 -or [int]$c -gt $distros.Count) { throw (T 'Неизвестный пункт' 'Unknown option') }
    $d = $distros[[int]$c - 1]
    $linuxMenu = (& wsl.exe -d $d -u root -- wslpath -a ("$PSScriptRoot\..\menu-linux.sh" -replace '\\', '/')).Trim()
    if (-not $linuxMenu) { throw (T 'Не удалось получить путь к menu-linux.sh внутри WSL' 'Could not get the path of menu-linux.sh inside WSL') }
    Write-Hint (T 'Если в дистрибутиве выключен systemd, мастер включит его в /etc/wsl.conf и попросит выполнить wsl --shutdown.' 'If systemd is disabled in the distribution, the wizard will enable it in /etc/wsl.conf and ask you to run wsl --shutdown.')
    Write-Step (T "Запускаю Linux-меню в $d" "Starting the Linux menu in $d")
    wsl.exe -d $d -u root -- env "MENU_LANG=$($script:Lang)" bash $linuxMenu
    if ($LASTEXITCODE -eq 4) {
        if (Read-YesNo (T 'Перезапустить WSL сейчас (wsl --shutdown), чтобы включить systemd?' 'Restart WSL now (wsl --shutdown) to enable systemd?') $true) { wsl.exe --shutdown; Write-Step (T 'WSL остановлен. Запустите пункт «Раннер внутри WSL» снова.' 'WSL has been stopped. Run the "Runner inside WSL" option again.') }
        return
    }
    if (Read-YesNo (T "WSL останавливается без активных процессов. Создать задачу автозапуска, которая держит $d запущенным (при входе в Windows)?" "WSL stops when it has no active processes. Create a logon task that keeps $d running?")) {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-WindowStyle Hidden -NoProfile -Command `"wsl.exe -d '$d' -u root -- sleep infinity`""
        $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName "WSL-keepalive-$d" -Action $act -Trigger $trg -Settings $set -Force | Out-Null
        Write-Step (T "Задача WSL-keepalive-$d создана: дистрибутив будет запускаться при входе пользователя" "Task WSL-keepalive-$d created: the distribution will start at user logon")
    }
}

# ───────────────────────── основной сценарий ─────────────────────────
function Invoke-Wizard {
    $script:W = @{}; $script:EnvArgs = @{}
    if (-not (Step-Platform)) { return }
    $w = $script:W
    if ($w.Action -eq 'wsl') { Invoke-WslSetup; return }
    switch ($w.Action) {
        'prepare' { Select-Tools }
        'remove'  { Step-Place; Step-RemoveToken }
        'install' { Step-Place; Select-Tools; Step-Register }
    }
    while ($true) {
        Show-Summary
        Write-Hint (T 'Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен/регистрация · 1 — начать заново · 0 — отмена' 'Enter — run · 2 — user/directory · 3 — tools · 4 — token/registration · 1 — start over · 0 — cancel')
        $c = Read-Value (T 'Выбор' 'Choice') (T 'запустить' 'run')
        switch -Regex ($c) {
            '^(запустить|run|y|Y|д|Д)$' { break }
            '^0$' { Write-Host (T 'Отменено.' 'Cancelled.'); return }
            '^1$' { Invoke-Wizard; return }
            '^2$' { if ($w.Action -ne 'prepare') { Step-Place } }
            '^3$' { if ($w.Action -ne 'remove') { Select-Tools } }
            '^4$' { if ($w.Action -eq 'install') { Step-Register } elseif ($w.Action -eq 'remove') { Step-RemoveToken } }
        }
        if ($c -match '^(запустить|run|y|Y|д|Д)$') { break }
    }
    Invoke-Plan
}

function Invoke-Plan {
    $w = $script:W
    function Stage([string]$t) { Write-Host ''; Write-Host "━━ $t ━━" -ForegroundColor Green }
    try {
        if ($w.Action -eq 'prepare') { Stage (T 'Подготовка окружения' 'Environment preparation'); $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea; return }
        if ($w.Action -eq 'remove') {
            Assert-Placement $w.Place; Stage (T 'Удаление раннера' 'Removing the runner')
            $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
            & "$WinDir\$($w.Script)" @rm; return
        }
        # install
        $p = @{ Action = 'Install' }
        foreach ($k in $w.Place.Keys) { $p[$k] = $w.Place[$k] }
        foreach ($k in $w.Reg.Keys) { $p[$k] = $w.Reg[$k] }
        if ($w.UserKind -eq 'new') {
            Stage (T "Создание пользователя $($w.NewName)" "Creating user $($w.NewName)")
            $sec = ConvertTo-SecureString $w.NewPassword -AsPlainText -Force
            New-RunnerUser $w.NewName $sec $w.NewAdmin $w.NewDocker
            if (-not (Test-WindowsLogon $p.ServiceUser $w.NewPassword)) { throw (T "Созданный пользователь $($p.ServiceUser) не может войти" "The created user $($p.ServiceUser) cannot log in") }
            Write-Step (T "Вход от имени $($p.ServiceUser) проверен" "Login as $($p.ServiceUser) verified")
            $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
        }
        Stage (T 'Шаг 1 из 2 · Подготовка окружения' 'Step 1 of 2 · Environment preparation')
        $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea
        # Раннер с таким именем и площадкой уже существует? Предлагаем другое имя или удаление текущего.
        while ($true) {
            Assert-Placement $p
            $existing = Find-ExistingRunner $w.Plat $p.Dir $p.Folder $p.ServiceUser
            if (-not $existing) { break }
            Write-Warn (T "Раннер с таким именем и площадкой уже существует: $existing" "A runner with this name and platform already exists: $existing")
            Write-Host (T '  1) Выбрать другое имя' '  1) Choose another name'); Write-Host (T '  2) Удалить текущий раннер и установить заново' '  2) Remove the current runner and reinstall'); Write-Host (T '  0) Выход' '  0) Exit')
            switch (Read-Value (T 'Выбор' 'Choice') -Required) {
                '1' { $p.Remove('Dir'); $p.Folder = Read-RunnerName (T 'Новое имя — строчная латиница, цифры, тире' 'New name — lowercase Latin letters, digits, dashes') }
                '2' {
                    Assert-Placement $p
                    $rm = @{ Action = 'Remove' }
                    foreach ($k in 'Dir', 'Folder', 'ServiceUser') { if ($p.ContainsKey($k)) { $rm[$k] = $p[$k] } }
                    $saved = $env:RUNNER_TOKEN
                    if ($w.Sys -eq '1') { $env:RUNNER_TOKEN = Read-Secret (T 'Remove-токен GitHub для удаления текущего раннера' 'GitHub remove token to delete the current runner') }
                    try { & "$WinDir\$($w.Script)" @rm } finally { $env:RUNNER_TOKEN = $saved }
                }
                default { return }
            }
        }
        Stage (T 'Шаг 2 из 2 · Установка раннера' 'Step 2 of 2 · Installing the runner')
        & "$WinDir\$($w.Script)" @p
        Stage (T 'Готово' 'Done')
    }
    finally { Remove-Item Env:\RUNNER_TOKEN, Env:\RUNNER_SERVICE_PASSWORD, Env:\CI_SERVER_TOKEN -ErrorAction SilentlyContinue }   # не оставляем секреты в сессии
}

Invoke-Wizard
