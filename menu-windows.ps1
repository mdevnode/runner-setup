<#
.SYNOPSIS  Меню-мастер: площадка → пользователь → инструменты → токен → запуск.
           Все вопросы (пользователь, пароль, токен) задаются ДО установки; тяжёлые операции начинаются после подтверждения.
.EXAMPLE   .\menu-windows.cmd   (двойной клик или cmd; сам запросит права администратора)
#>
$WinDir = Join-Path $PSScriptRoot 'windows'   # скрипты лежат в windows\ рядом с этим меню
. "$WinDir\Common.ps1"
Assert-Admin
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ───────────────────────── оформление ─────────────────────────
function Get-Width { try { $w = $Host.UI.RawUI.WindowSize.Width } catch { $w = 80 }; if ($w -gt 100) { $w = 100 }; if ($w -lt 60) { $w = 60 }; return $w }
function Get-Pad([string]$s, [int]$w) { if ($s.Length -gt $w) { $s = $s.Substring(0, $w - 1) + '…' }; return $s + (' ' * ($w - $s.Length)) }
$script:StepNames = @('Площадка', 'Пользователь', 'Инструменты', 'Токен', 'Запуск')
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
        Write-Warn 'Поле обязательно'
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
        Write-Warn 'Имя не может быть пустым: допустимы строчные кириллические буквы, цифры и тире.'
    }
}
# Повторная проверка перед запуском: имя не пустое и соответствует правилу
function Assert-Placement([hashtable]$H) { if ($H.ContainsKey('Folder')) { Assert-RunnerName ([string]$H.Folder) } }
function ConvertTo-Plain([Security.SecureString]$s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
function Read-Secret([string]$Prompt) {
    while ($true) {
        $s = Read-Host "› $Prompt (ввод скрыт)" -AsSecureString
        $v = ConvertTo-Plain $s
        if ($v) { return $v }
        Write-Warn 'Поле обязательно'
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
function Get-ToolsSummary { if (Test-AllSelected) { "Full package (все $(Get-SelectedCount) пунктов) + базовая группа" } else { "выбрано $(Get-SelectedCount) из $($script:Stacks.Count) + базовая группа" } }

function Show-GroupScreen([string]$g) {
    $keys = Get-GroupKeys $g
    while ($true) {
        Show-Header 3 "Инструменты · $g"
        $st = Get-GroupState $g
        Write-Host ("  [{0}] Все в группе ({1}/{2})   " -f (Get-GroupMark $g), $st.On, $st.Total) -NoNewline
        Write-Hint '«a» — отметить/снять все'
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
        Write-Hint 'Номер — переключить (можно несколько через пробел) · a — все в группе · Enter — назад к группам'
        $line = (Read-Host '› Выбор') -replace ',', ' '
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
        Show-Header 3 'Набор инструментов'
        Write-Host '  [x] ' -NoNewline -ForegroundColor DarkGray; Write-Host 'Базовая группа' -NoNewline; Write-Host ' — Git, jq, CMake, Python, установка раннера (заблокирована)' -ForegroundColor DarkGray
        $m = if (Test-AllSelected) { 'x' } else { ' ' }
        Write-Host ("   0) [{0}] Full package — все группы целиком  (выбрано {1} из {2})" -f $m, (Get-SelectedCount), $script:Stacks.Count)
        Write-Host ''
        for ($i = 0; $i -lt $names.Count; $i++) {
            $s = Get-GroupState $names[$i]
            Write-Host ("  {0,2}) [{1}] {2} ({3}/{4})" -f ($i + 1), (Get-GroupMark $names[$i]), (Get-Pad $names[$i] 26), $s.On, $s.Total)
        }
        Write-Host ''; Write-Rule
        Write-Hint 'N — открыть группу · tN — отметить/снять группу целиком · 0 — Full package · Enter — продолжить'
        if ($msg) { Write-Warn $msg; $msg = '' }
        $line = (Read-Host '› Выбор') -replace ',', ' '
        if (-not $line.Trim()) { break }
        foreach ($t in ($line -split '\s+' | Where-Object { $_ })) {
            if ($t -eq '0') { $v = -not (Test-AllSelected); foreach ($k in $script:Stacks.Keys) { $script:Sel[$k] = $v } }
            elseif ($t -match '^[tTтТ](\d+)$' -and [int]$Matches[1] -ge 1 -and [int]$Matches[1] -le $names.Count) { Switch-Group $names[[int]$Matches[1] - 1] }
            elseif ($t -match '^\d+$' -and [int]$t -ge 1 -and [int]$t -le $names.Count) { Show-GroupScreen $names[[int]$t - 1] }
            elseif ($t -in 'b', 'B') { $msg = 'Базовую группу снять нельзя' }
            else { $msg = "Неизвестный пункт: $t" }
        }
    }
    $e = @{}
    if (Test-AllSelected) { $e.Full = $true } else { foreach ($k in $script:Stacks.Keys) { if ($script:Sel[$k]) { $e[$k] = $true } } }
    $script:EnvArgs = $e
}

# ───────────────────────── шаги мастера ─────────────────────────
$script:W = @{}    # состояние мастера
function Step-Platform {
    Show-Header 1 'Куда подключаем раннер?'
    Write-Host '  1) GitHub Actions'
    Write-Host '  2) GitLab Runner'
    Write-Host '  3) Gitea / Forgejo'
    Write-Host '  4) Только подготовить окружение (без раннера)'
    Write-Host '  5) Удалить раннер'
    Write-Host '  6) Раннер внутри WSL (Linux в Windows)'
    Write-Host '  0) Выход'
    Write-Host ''; Write-Rule
    while ($true) {
        $c = Read-Value 'Выбор' -Required
        if ($c -in '0', '1', '2', '3', '4', '5', '6') { break }
        Write-Warn "Неизвестный пункт: $c"
    }
    $script:W.Sys = $c; $script:W.Action = 'install'
    if ($c -eq '0') { return $false }
    if ($c -eq '6') { $script:W.Action = 'wsl'; return $true }
    if ($c -eq '4') { $script:W.Action = 'prepare'; return $true }
    if ($c -eq '5') {
        $script:W.Action = 'remove'
        Write-Host ''
        while ($true) { $r = Read-Value 'Какой раннер удалить? 1) GitHub 2) GitLab 3) Gitea' -Required; if ($r -in '1', '2', '3') { break }; Write-Warn 'Неизвестный пункт' }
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
    Write-Host 'Пользователь (учётная запись службы), от которого работает раннер' -ForegroundColor White
    Write-Host '  1) Системная учётная запись (по умолчанию, пароль не нужен)'
    Write-Host "  2) Текущий пользователь: $cur"
    Write-Host '  3) Выбрать существующего локального пользователя'
    if ($w.Action -eq 'install') { Write-Host '  4) Создать нового с нужными правами' }
    while ($true) {
        $c = Read-Value 'Выбор' '1'
        if (($c -in '1', '2', '3') -or ($c -eq '4' -and $w.Action -eq 'install')) { break }
        Write-Warn "Неизвестный пункт: $c"
    }
    switch ($c) {
        '1' { return }
        '2' { $w.UserKind = 'current'; $p.ServiceUser = $cur }
        '3' {
            $w.UserKind = 'existing'
            $names = @(Get-LocalUser -ErrorAction SilentlyContinue | Where-Object { $_.Enabled } | ForEach-Object { $_.Name })
            if ($names.Count) {
                Write-Host ''; Write-Host 'Существующие пользователи:' -ForegroundColor White
                for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ("  {0,2}) {1}" -f ($i + 1), $names[$i]) }
                Write-Hint 'Номер из списка или имя пользователя (можно DOMAIN\user).'
            }
            $u = Read-Value 'Пользователь' $(if ($names.Count) { $names[0] } else { '' }) -Required
            if ($u -match '^\d+$' -and [int]$u -ge 1 -and [int]$u -le $names.Count) { $u = $names[[int]$u - 1] }
            if ($u -notmatch '\\') { $u = "$env:COMPUTERNAME\$u" }
            $p.ServiceUser = $u
        }
        '4' {
            $w.UserKind = 'new'
            while ($true) {
                $n = Read-Value 'Имя нового пользователя' 'runner'
                if ($n -notmatch '^[A-Za-z0-9_.-]{1,20}$') { Write-Warn 'Допустимо: латинские буквы, цифры, _ . - (до 20 символов)'; continue }
                if (Get-LocalUser -Name $n -ErrorAction SilentlyContinue) { Write-Warn "Пользователь $n уже существует — выберите «существующего» или другое имя"; continue }
                break
            }
            $p.ServiceUser = "$env:COMPUTERNAME\$n"; $w.NewName = $n
            while ($true) {
                $a = Read-Secret "Пароль для $n"; $b = Read-Secret 'Повторите пароль'
                if ($a -eq $b) { $w.NewPassword = $a; break }
                Write-Warn 'Пароли не совпали'
            }
            while ($true) {
                Write-Host ''; Write-Host 'Права нового пользователя (номер — переключить, Enter — готово)' -ForegroundColor White
                Write-Host ("  1) [{0}] Администратор (группа Administrators)" -f $(if ($w.NewAdmin) { 'x' } else { ' ' }))
                Write-Host ("  2) [{0}] Группа docker-users — работа с Docker Desktop" -f $(if ($w.NewDocker) { 'x' } else { ' ' }))
                Write-Hint '  Право «Вход в качестве службы» выдаётся всегда.'
                $l = Read-Host '› Выбор'
                if (-not $l.Trim()) { break }
                foreach ($t in ($l -split '[\s,]+' | Where-Object { $_ })) { if ($t -eq '1') { $w.NewAdmin = -not $w.NewAdmin } elseif ($t -eq '2') { $w.NewDocker = -not $w.NewDocker } }
            }
        }
    }
    # Текущий/существующий: пароль вводится скрыто и проверяется (LogonUser), три попытки
    if ($w.Action -eq 'install' -and $w.UserKind -in 'current', 'existing') {
        $u = $p.ServiceUser; $ok = $false
        for ($try = 1; $try -le 3 -and -not $ok; $try++) {
            $pw = Read-Secret "Пароль учётной записи $u"
            if (Test-WindowsLogon $u $pw) { $env:RUNNER_SERVICE_PASSWORD = $pw; $ok = $true; Write-Step "Вход от имени $u проверен" }
            else { Write-Warn "Не удалось войти от имени ${u}: неверный пароль или учётная запись недоступна (попытка $try из 3)" }
        }
        if (-not $ok) { throw "Не удалось войти от имени $u" }
    }
}

# Шаг 2: способ установки, пользователь, каталог -> хэш-таблица параметров
function Step-Place {
    $w = $script:W; $r = @{}
    Show-Header 2 'Способ установки, пользователь, каталог'
    if ($w.Action -eq 'install') {
        Write-Host 'Способ установки' -ForegroundColor White
        Write-Host '  1) Нативно (служба / задача планировщика)'
        Write-Host '  2) В Docker-контейнере (Linux-контейнер)'
        if ((Read-Value 'Выбор' '1') -eq '2') { $r.Mode = 'Docker' } else { $r.Mode = 'Native' }
        Write-Host ''
    }
    if ($r.Mode -ne 'Docker') { Step-User $r } else { $w.UserKind = 'system'; Write-Hint 'Docker-режим: отдельный пользователь службы не нужен.' }
    $profile_ = if ($r.ServiceUser) { Join-Path "$env:SystemDrive\Users" ($r.ServiceUser.Split('\')[-1]) } else { $env:USERPROFILE }
    Write-Host ''; Write-Host 'Каталог раннера (в Docker-режиме файлы лежат в подпапке docker)' -ForegroundColor White
    Write-Host "  1) $profile_\runner (по умолчанию)"
    Write-Host "  2) $profile_\git-runner\<имя>\$($w.Plat)"
    Write-Host '  3) Свой путь'
    $w.DirDesc = "$profile_\runner"
    switch (Read-Value 'Выбор' '1') {
        '2' { $r.Folder = Read-RunnerName 'Имя — строчная кириллица, цифры, тире'; $w.DirDesc = "$profile_\git-runner\$($r.Folder)\$($w.Plat)" }
        '3' { $r.Dir = Read-Value 'Полный путь' -Required; $w.DirDesc = $r.Dir }
    }
    $w.Place = $r
}

# Шаг 4: регистрация (токен вводится здесь, скрыто)
function Step-Register {
    $w = $script:W; $p = @{}; Remove-Item Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue
    $docker = ($w.Place.Mode -eq 'Docker')
    Show-Header 4 'Регистрация раннера и токен'
    switch ($w.Sys) {
        '1' {
            Write-Hint 'Токен: Settings → Actions → Runners → New self-hosted runner (действует около часа).'
            $p.Url = Read-Value 'URL репозитория или организации (https://github.com/OWNER[/REPO])' -Required
            $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
            $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
            $l = Read-Value 'Метки через запятую (необязательно)'; if ($l) { $p.Labels = $l }
            if (Read-YesNo 'Одноразовый (ephemeral)?') { $p.Ephemeral = $true }
            if ($docker -and (Read-YesNo 'Пробросить docker.sock в контейнер (docker-задачи в workflow)?')) { $p.DockerSocket = $true }
        }
        '2' {
            Write-Hint 'Токен: Settings → CI/CD → Runners → New project runner (glrt-…).'
            $p.Url = Read-Value 'URL GitLab' 'https://gitlab.com'
            $env:RUNNER_TOKEN = Read-Secret 'Runner-токен (glrt-...)'
            $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
            $p.Executor = if ($docker) { Read-Value 'Executor (shell/docker)' 'shell' } else { Read-Value 'Executor (shell/docker-windows)' 'shell' }
        }
        '3' {
            Write-Hint 'Токен: Settings → Actions → Runners → Create new runner.'
            $p.Url = Read-Value 'URL Gitea/Forgejo' -Required
            $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
            $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
            $p.Labels = if ($docker) { Read-Value 'Метки (пусто = по умолчанию образа)' } else { Read-Value 'Метки' 'windows:host' }
        }
    }
    $w.Reg = $p
}
function Step-RemoveToken {
    if ($script:W.Sys -eq '1') {
        Show-Header 3 'Токен удаления'
        Write-Hint 'Remove-токен: Settings → Actions → Runners → ваш раннер → Remove.'
        $env:RUNNER_TOKEN = Read-Secret 'Remove-токен GitHub'
    }
}

function Show-Summary {
    $w = $script:W; $names = @{ '1' = 'GitHub Actions'; '2' = 'GitLab Runner'; '3' = 'Gitea / Forgejo' }
    Show-Header 5 'Проверьте параметры'
    switch ($w.Action) {
        'prepare' { Write-Row 'Действие' 'Подготовка окружения'; Write-Row 'Инструменты' (Get-ToolsSummary) }
        'remove' {
            Write-Row 'Действие' "Удаление раннера $($names[$w.Sys])"; Write-Row 'Пользователь' $(if ($w.Place.ServiceUser) { $w.Place.ServiceUser } else { 'системная учётная запись' }); Write-Row 'Каталог' $w.DirDesc
            if ($w.Sys -eq '1') { Write-Row 'Токен' "введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)" }
        }
        'install' {
            $kind = switch ($w.UserKind) { 'system' { 'системная, пароль не нужен' } 'current' { 'текущий, вход проверен' } 'existing' { 'существующий, вход проверен' }
                'new' { "будет создан; Administrators: $(if ($w.NewAdmin) { 'да' } else { 'нет' }); docker-users: $(if ($w.NewDocker) { 'да' } else { 'нет' })" } }
            Write-Row 'Площадка' $names[$w.Sys]
            Write-Row 'Способ' $(if ($w.Place.Mode -eq 'Docker') { 'Docker' } else { 'нативно (служба)' })
            Write-Row 'Пользователь' "$(if ($w.Place.ServiceUser) { $w.Place.ServiceUser } else { 'LocalSystem' })  ($kind)"
            Write-Row 'Каталог' $w.DirDesc; Write-Row 'Инструменты' (Get-ToolsSummary)
            Write-Row 'URL' $w.Reg.Url; Write-Row 'Токен' "введён ($($env:RUNNER_TOKEN.Length) симв., скрыт)"; Write-Row 'Имя раннера' $w.Reg.Name
            if ($w.Reg.Labels) { Write-Row 'Метки' $w.Reg.Labels }
        }
    }
    Write-Host ''; Write-Rule
}

# ───────────────────────── WSL ─────────────────────────
# Установка раннера внутри WSL: запускаем Linux-меню в выбранном дистрибутиве
function Invoke-WslSetup {
    Show-Header 0 'Раннер внутри WSL'
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
        Write-Warn 'WSL не установлен. Установка (потребуется перезагрузка): wsl --install -d Ubuntu'
        if (Read-YesNo 'Установить WSL с Ubuntu сейчас?') { wsl.exe --install -d Ubuntu; Write-Step 'После перезагрузки и первого запуска Ubuntu запустите это меню снова.' }
        return
    }
    $old = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = [Text.Encoding]::Unicode; $distros = @(wsl.exe -l -q | ForEach-Object { ($_ -replace "`0", '').Trim() } | Where-Object { $_ }) } finally { [Console]::OutputEncoding = $old }
    $distros = @($distros | Where-Object { $_ -notmatch '^docker-desktop' })
    if (-not $distros.Count) {
        Write-Warn 'Нет установленных дистрибутивов WSL.'
        if (Read-YesNo 'Установить Ubuntu сейчас?') { wsl.exe --install -d Ubuntu; Write-Step 'После перезагрузки и первого запуска Ubuntu запустите это меню снова.' }
        return
    }
    Write-Host 'Дистрибутивы WSL:' -ForegroundColor White
    for ($i = 0; $i -lt $distros.Count; $i++) { Write-Host ("  {0}) {1}" -f ($i + 1), $distros[$i]) }
    $c = Read-Value 'Выбор' '1'
    if ($c -notmatch '^\d+$' -or [int]$c -lt 1 -or [int]$c -gt $distros.Count) { throw 'Неизвестный пункт' }
    $d = $distros[[int]$c - 1]
    $linuxMenu = (& wsl.exe -d $d -u root -- wslpath -a ("$PSScriptRoot\menu-linux.sh" -replace '\\', '/')).Trim()
    if (-not $linuxMenu) { throw 'Не удалось получить путь к menu-linux.sh внутри WSL' }
    Write-Hint 'Если в дистрибутиве выключен systemd, мастер включит его в /etc/wsl.conf и попросит выполнить wsl --shutdown.'
    Write-Step "Запускаю Linux-меню в $d"
    wsl.exe -d $d -u root -- bash $linuxMenu
    if ($LASTEXITCODE -eq 4) {
        if (Read-YesNo 'Перезапустить WSL сейчас (wsl --shutdown), чтобы включить systemd?' $true) { wsl.exe --shutdown; Write-Step 'WSL остановлен. Запустите пункт «Раннер внутри WSL» снова.' }
        return
    }
    if (Read-YesNo "WSL останавливается без активных процессов. Создать задачу автозапуска, которая держит $d запущенным (при входе в Windows)?") {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-WindowStyle Hidden -NoProfile -Command `"wsl.exe -d '$d' -u root -- sleep infinity`""
        $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
        Register-ScheduledTask -TaskName "WSL-keepalive-$d" -Action $act -Trigger $trg -Settings $set -Force | Out-Null
        Write-Step "Задача WSL-keepalive-$d создана: дистрибутив будет запускаться при входе пользователя"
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
        Write-Hint 'Enter — запустить · 2 — пользователь/каталог · 3 — инструменты · 4 — токен/регистрация · 1 — начать заново · 0 — отмена'
        $c = Read-Value 'Выбор' 'запустить'
        switch -Regex ($c) {
            '^(запустить|y|Y|д|Д)$' { break }
            '^0$' { Write-Host 'Отменено.'; return }
            '^1$' { Invoke-Wizard; return }
            '^2$' { if ($w.Action -ne 'prepare') { Step-Place } }
            '^3$' { if ($w.Action -ne 'remove') { Select-Tools } }
            '^4$' { if ($w.Action -eq 'install') { Step-Register } elseif ($w.Action -eq 'remove') { Step-RemoveToken } }
        }
        if ($c -match '^(запустить|y|Y|д|Д)$') { break }
    }
    Invoke-Plan
}

function Invoke-Plan {
    $w = $script:W
    function Stage([string]$t) { Write-Host ''; Write-Host "━━ $t ━━" -ForegroundColor Green }
    try {
        if ($w.Action -eq 'prepare') { Stage 'Подготовка окружения'; $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea; return }
        if ($w.Action -eq 'remove') {
            Assert-Placement $w.Place; Stage 'Удаление раннера'
            $rm = @{ Action = 'Remove' }; foreach ($k in $w.Place.Keys) { $rm[$k] = $w.Place[$k] }
            & "$WinDir\$($w.Script)" @rm; return
        }
        # install
        $p = @{ Action = 'Install' }
        foreach ($k in $w.Place.Keys) { $p[$k] = $w.Place[$k] }
        foreach ($k in $w.Reg.Keys) { $p[$k] = $w.Reg[$k] }
        if ($w.UserKind -eq 'new') {
            Stage "Создание пользователя $($w.NewName)"
            $sec = ConvertTo-SecureString $w.NewPassword -AsPlainText -Force
            New-RunnerUser $w.NewName $sec $w.NewAdmin $w.NewDocker
            if (-not (Test-WindowsLogon $p.ServiceUser $w.NewPassword)) { throw "Созданный пользователь $($p.ServiceUser) не может войти" }
            Write-Step "Вход от имени $($p.ServiceUser) проверен"
            $env:RUNNER_SERVICE_PASSWORD = $w.NewPassword
        }
        Stage 'Шаг 1 из 2 · Подготовка окружения'
        $ea = $script:EnvArgs; & "$WinDir\Prepare-Env.ps1" @ea
        # Раннер с таким именем и площадкой уже существует? Предлагаем другое имя или удаление текущего.
        while ($true) {
            Assert-Placement $p
            $existing = Find-ExistingRunner $w.Plat $p.Dir $p.Folder $p.ServiceUser
            if (-not $existing) { break }
            Write-Warn "Раннер с таким именем и площадкой уже существует: $existing"
            Write-Host '  1) Выбрать другое имя'; Write-Host '  2) Удалить текущий раннер и установить заново'; Write-Host '  0) Выход'
            switch (Read-Value 'Выбор' -Required) {
                '1' { $p.Remove('Dir'); $p.Folder = Read-RunnerName 'Новое имя — строчная кириллица, цифры, тире' }
                '2' {
                    Assert-Placement $p
                    $rm = @{ Action = 'Remove' }
                    foreach ($k in 'Dir', 'Folder', 'ServiceUser') { if ($p.ContainsKey($k)) { $rm[$k] = $p[$k] } }
                    $saved = $env:RUNNER_TOKEN
                    if ($w.Sys -eq '1') { $env:RUNNER_TOKEN = Read-Secret 'Remove-токен GitHub для удаления текущего раннера' }
                    try { & "$WinDir\$($w.Script)" @rm } finally { $env:RUNNER_TOKEN = $saved }
                }
                default { return }
            }
        }
        Stage 'Шаг 2 из 2 · Установка раннера'
        & "$WinDir\$($w.Script)" @p
        Stage 'Готово'
    }
    finally { Remove-Item Env:\RUNNER_TOKEN, Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue }   # не оставляем секреты в сессии
}

Invoke-Wizard
