<#
.SYNOPSIS  Интерактивное меню: выбор системы CI, запрос параметров и запуск нужного скрипта.
.EXAMPLE   .\menu-windows.ps1   (PowerShell от администратора)
#>
$WinDir = Join-Path $PSScriptRoot 'windows'   # скрипты лежат в windows\ рядом с этим меню
. "$WinDir\Common.ps1"
Assert-Admin

function Read-Value([string]$Prompt, [string]$Default = '', [switch]$Required) {
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $v = Read-Host "$Prompt$suffix"
        if (-not $v) { $v = $Default }
        if ($v -or -not $Required) { return $v }
        Write-Warn 'Поле обязательно'
    }
}
# Ввод имени с «живой» очисткой: недопустимые символы стираются сразу при наборе, заглавные становятся строчными.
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
function Read-Secret([string]$Prompt) {
    while ($true) {
        $s = Read-Host $Prompt -AsSecureString
        $v = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
        if ($v) { return $v }
        Write-Warn 'Поле обязательно'
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host "$Prompt ($d)"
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
function Invoke-PrepareEnv {
    $keys = @($script:Stacks.Keys)
    $sel = @{}; foreach ($k in $keys) { $sel[$k] = $true }     # по умолчанию отмечено всё (Full package)
    $allOn = { foreach ($k in $keys) { if (-not $sel[$k]) { return $false } }; return $true }
    while ($true) {
        Write-Host ''
        Write-Host 'Набор инструментов (номер — переключить, несколько через пробел; Enter — продолжить):'
        Write-Host '  [x] (заблокировано) Базовая группа: подготовка окружения (Git, jq, CMake, Python…) и установка раннера' -ForegroundColor DarkGray
        $mark = if (& $allOn) { 'x' } else { ' ' }
        Write-Host ("   0) [{0}] Full package (все остальные пункты)" -f $mark)
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $m = if ($sel[$keys[$i]]) { 'x' } else { ' ' }
            Write-Host ("  {0,2}) [{1}] {2}" -f ($i + 1), $m, $script:Stacks[$keys[$i]])
        }
        $line = (Read-Host 'Выбор') -replace ',', ' '
        if (-not $line.Trim()) { break }
        foreach ($n in ($line -split '\s+' | Where-Object { $_ })) {
            if ($n -eq '0') { $v = -not (& $allOn); foreach ($k in $keys) { $sel[$k] = $v } }
            elseif ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $keys.Count) { $k = $keys[[int]$n - 1]; $sel[$k] = -not $sel[$k] }
            elseif ($n -in 'b','B') { Write-Warn 'Базовую группу снять нельзя' }
            else { Write-Warn "Неизвестный пункт: $n" }
        }
    }
    $e = @{}
    if (& $allOn) { $e.Full = $true } else { foreach ($k in $keys) { if ($sel[$k]) { $e[$k] = $true } } }
    & "$WinDir\Prepare-Env.ps1" @e
}


# Режим установки, учётная запись службы и каталог -> хэш-таблица параметров
function Read-Placement([string]$Platform, [string]$Action = 'Install') {
    $r = @{}
    if ($Action -eq 'Install') {
        Write-Host 'Способ установки:  1) Нативно (служба / задача планировщика)  2) В Docker-контейнере (Linux-контейнер)'
        $m = Read-Value 'Выбор' '1'
        if ($m -eq '2') { $r.Mode = 'Docker' } elseif ($m -eq '1') { $r.Mode = 'Native' } else { throw 'Неизвестный пункт' }
    }
    $isDocker = ($r.Mode -eq 'Docker')
    if (-not $isDocker) {
        $u = Read-Value 'Учётная запись службы (DOMAIN\user; пусто = по умолчанию)'
        if ($u) {
            $r.ServiceUser = $u
            if ($Action -eq 'Install') {
                if (Test-BuiltinAccount $u) { Write-Step "Учётная запись $u встроенная: пароль не нужен" }
                else {
                    # Пароль вводится скрыто, передаётся скриптам через RUNNER_SERVICE_PASSWORD (не параметром); вход проверяется через LogonUser, три попытки
                    $okLogon = $false
                    for ($try = 1; $try -le 3 -and -not $okLogon; $try++) {
                        $pw = Read-Secret "Пароль учётной записи $u"
                        if (Test-WindowsLogon $u $pw) { $env:RUNNER_SERVICE_PASSWORD = $pw; $okLogon = $true; Write-Step "Вход от имени $u проверен" }
                        else { Write-Warn "Не удалось войти от имени ${u}: неверный пароль или учётная запись недоступна (попытка $try из 3)" }
                    }
                    if (-not $okLogon) { throw "Не удалось войти от имени $u" }
                }
            }
        }
    }
    $profile_ = if ($r.ServiceUser) { Join-Path "$env:SystemDrive\Users" ($r.ServiceUser.Split('\')[-1]) } else { $env:USERPROFILE }
    Write-Host 'Каталог раннера (в Docker-режиме файлы лежат в подпапке docker):'
    Write-Host "  1) $profile_\runner (по умолчанию)"
    Write-Host "  2) $profile_\git-runner\<имя>\$Platform"
    Write-Host '  3) Свой путь'
    switch (Read-Value 'Выбор' '1') {
        '1' { }
        '2' { $r.Folder = Read-RunnerName "Имя — строчная кириллица, цифры, тире (git-runner\<имя>\$Platform)" }
        '3' { $r.Dir = Read-Value 'Полный путь' -Required }
        default { throw 'Неизвестный пункт' }
    }
    return $r
}

Write-Host '=== Настройка раннера (Windows) ==='
Write-Host 'Куда подключаем раннер?'
Write-Host '  1) GitHub Actions'
Write-Host '  2) GitLab Runner'
Write-Host '  3) Gitea / Forgejo'
Write-Host '  4) Только подготовить окружение (git, jq, Docker)'
Write-Host '  5) Удалить раннер'
Write-Host '  0) Выход'
$sys = Read-Value 'Выбор' -Required

switch ($sys) {
    '0' { return }
    '4' {
        Invoke-PrepareEnv
        return
    }
    '5' {
        $r = Read-Value 'Какой раннер удалить? 1) GitHub 2) GitLab 3) Gitea' -Required
        switch ($r) {
            '1' { $pl = Read-Placement 'github' 'Remove'; Assert-Placement $pl; $env:RUNNER_TOKEN = Read-Secret 'Remove-токен GitHub'
                  try { & "$WinDir\GitHub-Runner.ps1" -Action Remove @pl } finally { Remove-Item Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue } }
            '2' { $pl = Read-Placement 'gitlab' 'Remove'; Assert-Placement $pl; & "$WinDir\GitLab-Runner.ps1" -Action Remove @pl }
            '3' { $pl = Read-Placement 'gitea' 'Remove'; Assert-Placement $pl; & "$WinDir\Gitea-Runner.ps1" -Action Remove @pl }
            default { throw 'Неизвестный пункт' }
        }
        return
    }
    { $_ -in '1','2','3' } { }
    default { throw "Неизвестный пункт: $sys" }
}

# Базовая группа заблокирована: окружение готовится всегда (выбор стеков — в чекбоксах)
Invoke-PrepareEnv

$p = @{ Action = 'Install' }
$plat = @{ '1'='github'; '2'='gitlab'; '3'='gitea' }[$sys]
$pl = Read-Placement $plat
foreach ($k in $pl.Keys) { $p[$k] = $pl[$k] }
switch ($sys) {
    '1' {
        $p.Url = Read-Value 'URL репозитория или организации (https://github.com/OWNER[/REPO])' -Required
        $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $l = Read-Value 'Метки через запятую (необязательно)'; if ($l) { $p.Labels = $l }
        if (Read-YesNo 'Одноразовый (ephemeral)?') { $p.Ephemeral = $true }
        if ($p.Mode -eq 'Docker' -and (Read-YesNo 'Пробросить docker.sock в контейнер (для docker-задач в workflow)?')) { $p.DockerSocket = $true }
        $script = 'GitHub-Runner.ps1'
    }
    '2' {
        $p.Url = Read-Value 'URL GitLab' 'https://gitlab.com'
        $env:RUNNER_TOKEN = Read-Secret 'Runner-токен (glrt-...)'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $p.Executor = if ($p.Mode -eq 'Docker') { Read-Value 'Executor (shell/docker)' 'shell' } else { Read-Value 'Executor (shell/docker-windows)' 'shell' }
        $script = 'GitLab-Runner.ps1'
    }
    '3' {
        $p.Url = Read-Value 'URL Gitea/Forgejo' -Required
        $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $p.Labels = if ($p.Mode -eq 'Docker') { Read-Value 'Метки (пусто = по умолчанию образа)' } else { Read-Value 'Метки' 'windows:host' }
        $script = 'Gitea-Runner.ps1'
    }
}
# Раннер с таким именем и площадкой уже существует? Предлагаем другое имя или удаление текущего.
while ($true) {
    Assert-Placement $p
    $existing = Find-ExistingRunner $plat $p.Dir $p.Folder $p.ServiceUser
    if (-not $existing) { break }
    Write-Warn "Раннер с таким именем и площадкой уже существует: $existing"
    Write-Host '  1) Выбрать другое имя'
    Write-Host '  2) Удалить текущий раннер и установить заново'
    Write-Host '  0) Выход'
    switch (Read-Value 'Выбор' -Required) {
        '1' { $p.Remove('Dir'); $p.Folder = Read-RunnerName 'Новое имя — строчная кириллица, цифры, тире' }
        '2' {
            Assert-Placement $p
            $rm = @{ Action = 'Remove' }
            foreach ($k in 'Dir','Folder','ServiceUser') { if ($p.ContainsKey($k)) { $rm[$k] = $p[$k] } }
            $saved = $env:RUNNER_TOKEN
            if ($sys -eq '1') { $env:RUNNER_TOKEN = Read-Secret 'Remove-токен GitHub для удаления текущего раннера' }
            try { & "$WinDir\$script" @rm } finally { $env:RUNNER_TOKEN = $saved }
        }
        default { return }
    }
}
Write-Step "Запускаю: $script"
try { & "$WinDir\$script" @p }
finally { Remove-Item Env:\RUNNER_TOKEN, Env:\RUNNER_SERVICE_PASSWORD -ErrorAction SilentlyContinue }  # не оставляем секреты в сессии
