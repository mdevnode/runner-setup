<#
.SYNOPSIS  Подготовка Windows-хоста к работе раннера через winget.
.DESCRIPTION
  Без флагов — базовый набор: Git, Git LFS, jq, 7-Zip, CMake, Ninja, Python 3.
  -Full         всё перечисленное ниже
  -BuildTools   Visual Studio 2022 Build Tools (MSVC, Windows SDK)  — большой, ~несколько ГБ
  -Docker       Docker Desktop
  -Node         Node.js LTS
  -Go           Go
  -Java         Temurin JDK 17 + Maven
  -Dotnet       .NET SDK 8
  -Rust         Rustup
  -Cloud        kubectl + Helm
  -Ruby / -Php (+Composer) / -Terraform / -Aws / -Azure   Ruby+DevKit, PHP, Terraform, AWS CLI, Azure CLI
  -Android      Android SDK (cmdline-tools, platform-tools, build-tools 34, platform 34), ставит JDK при необходимости
  -Chrome / -Firefox   браузеры
  -Gh / -Utils (yq, shellcheck, zstd) / -Llvm / -Mingw (MSYS2 gcc, gdb) / -Gradle / -Podman / -Packer / -Gcloud
  -Pwsh         PowerShell 7 + Pester + PSScriptAnalyzer
  -Webdrivers   ChromeDriver + Geckodriver (C:\SeleniumWebDrivers, переменные CHROMEWEBDRIVER/GECKOWEBDRIVER)
  -Chocolatey   Chocolatey
  -Wix3         WiX Toolset 3.14 (для старых проектов; WiX v4+ ставит -Installers)
  -Ndk          Android NDK (подразумевает -Android)
  Дополнительно (паритет с GitHub-hosted): -Jdks (JDK 8/11/17/21/25) -Dotnetall (.NET 8/9/10) -Kotlin -Swift -Bazel -Haskell (choco) -Julia -R -Perl
    -Miniconda -Pipx -Vcpkg -Ant -Sbt -Databases (PostgreSQL, MySQL, MongoDB; службы отключены) -Webservers (nginx, Apache через choco; службы отключены)
    -Bicep -Azcopy -Sam (SAM CLI + Session Manager plugin) -Kind (kind, minikube, kustomize) -Azdevops -Selenium -Edge -Imagemagick -Winappdriver
    -Androidextra (эмулятор, платформы 35/36, build-tools 35/36, CMake) -Npmtools (newman, lerna, parcel, yarn) -Fastlane -Pulumi
  Третья волна: -Nvm -Pythons (uv, Python 3.10–3.14, PyPy, Poetry) -Phpextras (PHPUnit) -Codeql -Pwshmodules (Az, Graph, AWSPowerShell) -Security (trivy, grype, syft, cosign, hadolint, gitleaks)
    -K8stools (k9s, argocd, flux, skaffold) -Iactools (tflint, terragrunt, terraform-docs, checkov) -Golangci -Buildcache (sccache, ccache) -Webtools (pnpm, deno, bun) -Zig -Erlang (+Elixir)
    -Flutter -Playwright -Docs (pandoc, graphviz, doxygen) -Latex (MiKTeX) -Windowssdk -Vs (Visual Studio 2022 Community) -Sqltools -Cosmosdb -Servicefabric -Iedriver -Wsl
  -Installers   создание установщиков: WiX Toolset (MSI), NSIS и Inno Setup (EXE)
  -AcceptLicenses  автоматически принимать условия лицензий сторонних компаний (winget, Visual Studio, Docker Desktop, Android SDK,
                Chrome, Edge, Miniconda, CodeQL, MongoDB, программы Microsoft). Без него установка спрашивает на каждом таком шаге;
                без консоли — условия отклоняются, компонент пропускается. Строка «Лицензия …: принята/отклонена» печатается всегда.
  Несколько версий рядом — в кэше инструментов раннера (%AGENT_TOOLSDIRECTORY%, по умолчанию C:\hostedtoolcache\windows),
  где их находят actions/setup-python, setup-node, setup-java, setup-go. Список — через запятую:
  -PythonVersion 3.9,3.12   CPython через winget (Python.Python.3.X, все пользователи) + py launcher; включает -Pythons
  -NodeVersion 22,24        Node.js (zip с nodejs.org, SHA-256 из SHASUMS256.txt); включает -Node
  -JavaVersion 8,17,21      Temurin JDK через winget; включает -Jdks (без списка: 8, 11, 17, 21, 25)
  -GoVersion 1.25,1.26      Go (zip с go.dev, SHA-256 из go.dev); включает -Go
  -DotnetVersion 8,10       .NET SDK через winget рядом друг с другом; включает -Dotnetall (без списка: 8, 9, 10)
  -PythonDefault 3.12 | -NodeDefault 24 | -JavaDefault 17 | -GoDefault 1.26   версия «по умолчанию» (PATH, py.ini, JAVA_HOME)
    без флага: 3.12 / 24 / 17 / новейшая из списка; -Pythons без списка — 3.9–3.14
  Область установки: -Scope All (по умолчанию: C:\, C:\hostedtoolcache, переменные машины) | -Scope User [-ScopeUser ИМЯ]
    (профиль пользователя: %USERPROFILE%\runner-tools, %USERPROFILE%\hostedtoolcache\windows, его переменные и PATH;
    без имени — текущий пользователь). Пакеты winget и choco ставятся для всей машины при любой области.
  Место на диске: перед установкой оценивается по data\catalog\packages.tsv (без уже установленного) и сравнивается со свободным
    местом дисков; на каждом диске всегда остаётся 5% объёма. При нехватке — остановка (код 5). -Estimate — только
    показать оценку (код 5 — не хватает), -NoSpaceCheck — не останавливаться.
.EXAMPLE   .\Prepare-Env.ps1 -Full
.EXAMPLE   .\Prepare-Env.ps1 -PythonVersion 3.8,3.10,3.12,3.13 -PythonDefault 3.12 -NodeVersion 22,24
#>
[CmdletBinding()]
param([switch]$Full,[switch]$BuildTools,[switch]$Docker,[switch]$Node,[switch]$Go,[switch]$Java,[switch]$Dotnet,[switch]$Rust,[switch]$Cloud,[switch]$Installers,[switch]$Ruby,[switch]$Php,[switch]$Terraform,[switch]$Aws,[switch]$Azure,[switch]$Android,[switch]$Chrome,[switch]$Firefox,[switch]$Gh,[switch]$Utils,[switch]$Llvm,[switch]$Mingw,[switch]$Gradle,[switch]$Podman,[switch]$Packer,[switch]$Gcloud,[switch]$Pwsh,[switch]$Webdrivers,[switch]$Chocolatey,[switch]$Wix3,[switch]$Ndk,[switch]$Jdks,[switch]$Dotnetall,[switch]$Kotlin,[switch]$Swift,[switch]$Bazel,[switch]$Haskell,[switch]$Julia,[switch]$R,[switch]$Perl,[switch]$Miniconda,[switch]$Pipx,[switch]$Vcpkg,[switch]$Ant,[switch]$Sbt,[switch]$Databases,[switch]$Webservers,[switch]$Bicep,[switch]$Azcopy,[switch]$Sam,[switch]$Kind,[switch]$Azdevops,[switch]$Selenium,[switch]$Edge,[switch]$Imagemagick,[switch]$Androidextra,[switch]$Npmtools,[switch]$Fastlane,[switch]$Winappdriver,[switch]$Pulumi,[switch]$Nvm,[switch]$Pythons,[switch]$Phpextras,[switch]$Codeql,[switch]$Pwshmodules,[switch]$Security,[switch]$K8stools,[switch]$Iactools,[switch]$Golangci,[switch]$Buildcache,[switch]$Webtools,[switch]$Zig,[switch]$Erlang,[switch]$Flutter,[switch]$Playwright,[switch]$Docs,[switch]$Latex,[switch]$Windowssdk,[switch]$Vs,[switch]$Sqltools,[switch]$Cosmosdb,[switch]$Servicefabric,[switch]$Iedriver,[switch]$Wsl,
      [string[]]$PythonVersion,[string]$PythonDefault,[string[]]$NodeVersion,[string]$NodeDefault,[string[]]$JavaVersion,[string]$JavaDefault,
      [string[]]$GoVersion,[string]$GoDefault,[string[]]$DotnetVersion,
      [ValidateSet('All','User')][string]$Scope = 'All',[string]$ScopeUser = '',[switch]$Estimate,[switch]$NoSpaceCheck,[string[]]$EstimateExtra,[switch]$AcceptLicenses,[switch]$SavePackages,[switch]$Offline,[string]$Store = '')
. "$PSScriptRoot\Common.ps1"
$script:LicAuto = [bool]$AcceptLicenses
Assert-Admin
if ($Full) { $BuildTools=$Docker=$Node=$Go=$Java=$Dotnet=$Rust=$Cloud=$Installers=$Ruby=$Php=$Terraform=$Aws=$Azure=$Android=$Chrome=$Firefox=$Gh=$Utils=$Llvm=$Mingw=$Gradle=$Podman=$Packer=$Gcloud=$Pwsh=$Webdrivers=$Chocolatey=$Wix3=$Ndk=$Jdks=$Dotnetall=$Kotlin=$Swift=$Bazel=$Haskell=$Julia=$R=$Perl=$Miniconda=$Pipx=$Vcpkg=$Ant=$Sbt=$Databases=$Webservers=$Bicep=$Azcopy=$Sam=$Kind=$Azdevops=$Selenium=$Edge=$Imagemagick=$Androidextra=$Npmtools=$Fastlane=$Winappdriver=$Pulumi=$Nvm=$Pythons=$Phpextras=$Codeql=$Pwshmodules=$Security=$K8stools=$Iactools=$Golangci=$Buildcache=$Webtools=$Zig=$Erlang=$Flutter=$Playwright=$Docs=$Latex=$Windowssdk=$Vs=$Sqltools=$Cosmosdb=$Servicefabric=$Iedriver=$Wsl=$true }
# зависимости между флагами (до установки)
if ($Ndk) { $Android = $true }
if ($Androidextra) { $Android = $true }
if ($Npmtools) { $Node = $true }
if ($Fastlane) { $Ruby = $true }
if ($Phpextras) { $Php = $true }
if ($Pwshmodules) { $Pwsh = $true }
if ($Playwright) { $Node = $true }
if ($Azdevops) { $Azure = $true }

# ── несколько версий рядом: списки, версия по умолчанию ──
function ConvertTo-VersionKey([string]$v) { $p = @($v -split '\.'); while ($p.Count -lt 3) { $p += '0' }; [version](($p[0..2]) -join '.') }
function Get-VersionList($Given, [string]$Default, [string]$Flag, [string]$Extra = '') {
    $l = @(@($Given) | ForEach-Object -Process { "$_" -split '[,\s]+' } | Where-Object -FilterScript { $_ })
    if (-not $l.Count -and $Default) { $l = @($Default -split ',') }
    if ($Extra) { $l += $Extra }
    foreach ($v in $l) { if ($v -notmatch '^\d+(\.\d+)*$') { throw "-$Flag`: $(T env.invalid_version) '$v' ($(T env.example): 3.9,3.12)" } }
    return ,@($l | Select-Object -Unique | Sort-Object -Property { ConvertTo-VersionKey $_ })
}
function Get-DefaultVersion([string[]]$List, [string]$Given, [string]$Preferred) {
    if ($Given) { return $Given }
    if ($Preferred -and $List -contains $Preferred) { return $Preferred }
    if ($List.Count) { return $List[-1] }
    return ''
}
if ($PythonVersion) { $Pythons = $true }
if ($NodeVersion) { $Node = $true }
if ($JavaVersion) { $Jdks = $true }
if ($GoVersion) { $Go = $true }
if ($DotnetVersion) { $Dotnetall = $true }
# списки (версия по умолчанию всегда входит в список); -Pythons, -Jdks, -Dotnetall без списка — набор по умолчанию
$PyList = @(); $NodeList = @(); $JdkList = @(); $GoList = @(); $DotnetList = @()
$VerStacks = @{}; foreach ($st in Get-VersionStacks) { $VerStacks[$st.Key] = $st }   # наборы и версии по умолчанию — data\catalog\versions.tsv
if ($Pythons) { $PyList = Get-VersionList $PythonVersion $VerStacks['Pythons'].List 'PythonVersion' $PythonDefault }
if ($NodeVersion) { $NodeList = Get-VersionList $NodeVersion $VerStacks['Node'].List 'NodeVersion' $NodeDefault }
if ($Jdks) { $JdkList = Get-VersionList $JavaVersion $VerStacks['Jdks'].List 'JavaVersion' $JavaDefault }
if ($GoVersion) { $GoList = Get-VersionList $GoVersion $VerStacks['Go'].List 'GoVersion' $GoDefault }
if ($Dotnetall) { $DotnetList = @((Get-VersionList $DotnetVersion $VerStacks['Dotnetall'].List 'DotnetVersion') | ForEach-Object -Process { ($_ -split '\.')[0] } | Select-Object -Unique) }
$PyDef = Get-DefaultVersion $PyList $PythonDefault $VerStacks['Pythons'].Pref
$NodeDef = Get-DefaultVersion $NodeList $NodeDefault $VerStacks['Node'].Pref
$JdkDef = Get-DefaultVersion $JdkList $JavaDefault $VerStacks['Jdks'].Pref
$GoDef = Get-DefaultVersion $GoList $GoDefault $VerStacks['Go'].Pref
function Format-VersionTitle([string[]]$List, [string]$Def) { $t = $List -join ' '; if ($Def) { $t += " ($(T env.default) $Def)" }; return $t }

if (-not (Get-Command -Name winget -ErrorAction SilentlyContinue)) {
    throw 'winget не найден. Установите «App Installer» из Microsoft Store (Windows 10 1809+ / Server 2025).'
}

# $Agree — условия пакета уже приняты (Test-License в коде шага): winget получит ключи согласия
function Install-Pkg([string]$Id, [string]$Override = '', [bool]$Agree = $false) {
    if ($Offline) { throw (T env.offline_system_pkgs $Id) }   # без сети пакеты winget не ставим (папка пакетов пока только для архивов)
    Write-Step (T env.installing "$Id")
    [void](Invoke-WingetInstall $Id $Override $Agree)
}
# Пакеты шага из data\catalog\methods.tsv (os windows). Строки с одним item — способы установки одного пакета (winget, choco, scoop) в порядке
# приоритета: если способ не сработал, пробуется следующий, об этом пишется в сводку и журнал; в журнал установленного (manifest) идёт способ,
# которым поставлено на самом деле. Разные item шага ставятся все. Колонки: os key method id args flags item
function Install-Item([object[]]$Rows) {
    if ($Offline) { throw (T env.offline_system_pkgs (@($Rows | ForEach-Object -Process { [string]$_[3] }) -join ', ')) }
    $prev = ''; $item = [string]$Rows[0][6]
    foreach ($r in $Rows) {
        $m = [string]$r[2]; $id = [string]$r[3]; $extra = $(if ($r[4] -eq '-') { '' } else { [string]$r[4] })
        if ($prev) { Write-Warn (T env.method_fallback $item $prev $m); Write-LogLine "method fallback: $item $prev -> $m" }
        $ok = $false
        switch ($m) {
            'winget' { Write-Step (T env.installing $id); $ok = Invoke-WingetInstall $id $extra ($r[5] -eq 'agree') }
            'choco' {
                Ensure-Choco; Write-Step (T env.installing "$id (choco)")
                $res = Invoke-Logged 'choco' @('install', $id, '--yes', '--no-progress')
                $ok = @(0, 1641, 3010) -contains $res.Code
                Write-CmdResult $(if ($ok) { 'ok' } else { 'fail' }) $res
                if ($res.Code -eq 0) { Add-ManifestEntry 'pkg' $id 'choco' }
            }
            'scoop' {
                if (Get-Command -Name scoop -ErrorAction SilentlyContinue) {
                    Write-Step (T env.installing "$id (scoop)")
                    $res = Invoke-Logged 'scoop' @('install', $id)
                    $ok = ($res.Code -eq 0); Write-CmdResult $(if ($ok) { 'ok' } else { 'fail' }) $res
                    if ($ok) { Add-ManifestEntry 'pkg' $id 'scoop' }
                }
            }
        }
        if ($ok) {
            if ($prev) {
                Write-Step (T env.method_used $item $m); Write-LogLine "method used: $item $m"
                [void]$script:WingetFailed.Remove($item)   # основной способ не сработал, но пакет поставлен запасным
            }
            return $true
        }
        $prev = $m
    }
    return $false
}
function Install-Catalog([string]$Key) {
    if (-not $script:MethodRows) { $script:MethodRows = @(Get-CatalogRows -Name 'methods.tsv' | Where-Object -FilterScript { $_[0] -eq 'windows' }) }
    $rows = @($script:MethodRows | Where-Object -FilterScript { $_[1] -eq $Key })
    foreach ($item in @($rows | ForEach-Object -Process { $_[6] } | Select-Object -Unique)) {
        [void](Install-Item -Rows @($rows | Where-Object -FilterScript { $_[6] -eq $item }))
    }
}

# ── область установки: все пользователи (Machine) или один пользователь (его профиль, переменные и PATH) ──
if ($ScopeUser) { $Scope = 'User' }
$script:ToolRoot = $env:SystemDrive   # свои каталоги инструментов: C:\vcpkg, C:\Android …
$scopeTag = 'all'
if ($Scope -eq 'User') {
    if (-not $ScopeUser) { $ScopeUser = $env:USERNAME }
    $isMe = $ScopeUser.Split('\')[-1] -eq $env:USERNAME
    $sid = try { Get-UserSid $ScopeUser } catch { $null }
    $prof = if ($isMe) { $env:USERPROFILE } elseif ($sid) { Get-UserProfileDir $sid } else { $null }
    if (-not $prof -and $Estimate) { $prof = Join-Path -Path "$env:SystemDrive\Users" -ChildPath $ScopeUser.Split('\')[-1] }   # пользователь будет создан меню
    if (-not $prof -and $sid) {   # учётная запись раннера ещё ни разу не входила: создать её профиль
        $prof = New-UserProfile $sid $ScopeUser
        Write-Step "$(T env.user_profile_created) ${ScopeUser}: $prof"
    }
    if (-not $prof) { throw "$(T env.user_or_user_profile): $ScopeUser" }
    $script:ScopeTarget = if ($isMe) { 'User' } else { $sid }
    $script:ToolRoot = Join-Path -Path $prof -ChildPath 'runner-tools'
    $env:AGENT_TOOLSDIRECTORY = Join-Path -Path $prof -ChildPath 'hostedtoolcache\windows'
    $scopeTag = "user-$($ScopeUser.Split('\')[-1])"
}

# ── кэш инструментов раннера (tool cache): <Инструмент>\<версия>\<arch> + <arch>.complete, как на GitHub-hosted ──
$script:ToolCache = if ($env:AGENT_TOOLSDIRECTORY) { $env:AGENT_TOOLSDIRECTORY } else { 'C:\hostedtoolcache\windows' }
$script:TcArch = try { Get-RunnerArch } catch { 'x64' }
$script:TcReady = $false
function Initialize-ToolCache {
    if ($script:TcReady) { return }; $script:TcReady = $true
    New-Item -ItemType Directory -Force -Path $script:ToolCache | Out-Null
    # раннер-служба получает переменные машины после перезапуска службы
    foreach ($n in 'AGENT_TOOLSDIRECTORY', 'RUNNER_TOOL_CACHE') { Set-ScopedEnv $n $script:ToolCache }
}
function Test-ToolCache([string]$Tool, [string]$Ver) { Test-Path -Path (Join-Path -Path $script:ToolCache -ChildPath "$Tool\$Ver\$($script:TcArch).complete") }
function Remove-DirOrLink([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $it = Get-Item -LiteralPath $Path -Force
    # у ссылки (junction) удаляем только саму ссылку: Remove-Item -Recurse в PowerShell 5.1 удалил бы и содержимое цели
    if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($Path) } else { Remove-Item -LiteralPath $Path -Recurse -Force }
}
# Add-ToolCache Инструмент Версия Каталог [move|link] — положить каталог в кэш (link — junction на установленный каталог)
function Add-ToolCache([string]$Tool, [string]$Ver, [string]$Src, [string]$Mode = 'move') {
    Initialize-ToolCache
    $dst = Join-Path -Path $script:ToolCache -ChildPath "$Tool\$Ver\$($script:TcArch)"
    Remove-DirOrLink $dst; Remove-Item -LiteralPath "$dst.complete" -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path (Split-Path -Path $dst) | Out-Null
    if ($Mode -eq 'link') { New-Item -ItemType Junction -Path $dst -Target $Src | Out-Null } else { Move-Item -LiteralPath $Src -Destination $dst }
    New-Item -ItemType File -Force -Path "$dst.complete" | Out-Null
    Write-Step "$(T env.tool_cache): $Tool $Ver -> $dst"
}
# Поставить каталог первым в PATH машины, убрав из PATH прежние каталоги, подходящие под $DropPattern (другие версии того же инструмента)
function Set-MachinePathFirst([string[]]$Dirs, [string]$DropPattern) { Add-ScopedPath -Dirs $Dirs -First -DropPattern $DropPattern }   # PATH выбранной области (-Scope)
# Скачать zip и проверить SHA-256; распаковать во временный каталог; вернуть путь к единственному вложенному каталогу
# ── локальная папка пакетов (-SavePackages, -Offline, -Store; по умолчанию %LOCALAPPDATA%\runner-setup\packages) ──
# index.tsv: пакет, версия, пакет\файл, sha256, байты, дата, ссылка (как linux/store.sh)
function Get-StoreRoot { if ($Store) { return $Store }; return (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'runner-setup\packages') }
function Get-StoreRows([string]$Key) {
    $ix = Join-Path -Path (Get-StoreRoot) -ChildPath 'index.tsv'
    if (-not (Test-Path -LiteralPath $ix)) { return }
    foreach ($l in (Get-Content -LiteralPath $ix -Encoding UTF8)) { $c = $l -split "`t"; if ($c.Count -ge 7 -and $c[0] -eq $Key) { , $c } }
}
function Get-StoreSha([string]$Key, [string]$File) {
    $h = ''; foreach ($c in @(Get-StoreRows $Key)) { if ($c[2] -eq "$Key/$File") { $h = $c[3] } }
    return $h
}
# Последняя версия пакета с данным началом (без сети): 22 → 22.11.0
function Get-StoreVersion([string]$Key, [string]$Prefix) {
    $found = @(Get-StoreRows $Key | Where-Object -FilterScript { $_[1].TrimStart('v') -eq $Prefix -or $_[1].TrimStart('v').StartsWith("$Prefix.") } | ForEach-Object -Process { $_[1] })
    if (-not $found.Count) { return '' }
    return (@($found | Sort-Object -Property { ConvertTo-VersionKey ($_.TrimStart('v') -replace '[^\d.].*$', '') } -Descending) | Select-Object -First 1)
}
# Файл из папки пакетов (хеш сверен) или из сети (хеш сверен); -SavePackages сохраняет копию и пишет index.tsv
function Get-StoredFile([string]$Key, [string]$Version, [string]$Url, [string]$Sha, [string]$Dest) {
    $f = ($Url -split '/')[-1]; $root = Get-StoreRoot; $stored = Join-Path -Path (Join-Path -Path $root -ChildPath $Key) -ChildPath $f
    if (-not $Sha) { $Sha = Get-StoreSha $Key $f }
    if (Test-Path -LiteralPath $stored) {
        $got = (Get-FileHash -LiteralPath $stored -Algorithm SHA256).Hash
        if ($Sha -and $got -eq $Sha.Trim().ToUpperInvariant()) { Copy-Item -LiteralPath $stored -Destination $Dest -Force; Write-Step (T env.store_hit $stored); return }
        Write-Warn (T env.store_bad_hash $stored)
    }
    if ($Offline) {
        if (-not $Sha) { throw (T env.offline_no_hash $f $root) }
        throw (T env.offline_missing $f (Join-Path -Path $root -ChildPath $Key))
    }
    Save-File $Url $Dest
    Assert-Sha256 $Dest $Sha
    if ($SavePackages) {
        New-Item -ItemType Directory -Path (Split-Path -Path $stored -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $Dest -Destination $stored -Force
        $line = (@($Key, $Version, "$Key/$f", (Get-FileHash -LiteralPath $Dest -Algorithm SHA256).Hash, (Get-Item -LiteralPath $Dest).Length, (Get-Date -Format 'yyyy-MM-dd'), $Url)) -join "`t"
        Add-Content -LiteralPath (Join-Path -Path $root -ChildPath 'index.tsv') -Value $line -Encoding UTF8
        Write-Step (T env.store_saved $stored)
    }
}
function Get-VerifiedZip([string]$Url, [string]$Sha, [string]$Name, [string]$Key = '', [string]$Version = '') {
    $zip = Join-Path -Path $env:TEMP -ChildPath "$Name.zip"; $x = Join-Path -Path $env:TEMP -ChildPath "$Name-x"
    if ($Key) { Get-StoredFile $Key $Version $Url $Sha $zip }
    else { Save-File $Url $zip; Assert-Sha256 $zip $Sha }
    Remove-DirOrLink $x; Expand-Archive -LiteralPath $zip -DestinationPath $x -Force; Remove-Item -LiteralPath $zip -Force
    $inner = @(Get-ChildItem -LiteralPath $x -Directory)
    if ($inner.Count -eq 1) { return $inner[0].FullName } else { return $x }
}
# Версия JDK для кэша, как у setup-java: 17.0.13+11 → 17.0.13-11, 1.8.0_432-b06 → 8.0.432-6
function Get-JdkCacheVersion([string]$JdkDir) {
    $rel = Join-Path -Path $JdkDir -ChildPath 'release'
    if (-not (Test-Path -Path $rel)) { return '' }
    $m = Select-String -LiteralPath $rel -Pattern '^JAVA_RUNTIME_VERSION="([^"]+)"' | Select-Object -First 1
    if (-not $m) { return '' }
    $r = $m.Matches[0].Groups[1].Value -replace '-LTS$', ''
    if ($r -match '^1\.8\.0_(\d+)-b0*(\d+)') { return "8.0.$($Matches[1])-$($Matches[2])" }
    if ($r -match '^(\d[\d.]*)\+(\d+)') { $v = $Matches[1]; $b = $Matches[2]; if ($v -notmatch '\.') { $v = "$v.0.0" }; return "$v-$b" }
    return ''
}

$Base = $true
# ── место на диске: размеры из data\catalog\packages.tsv по включённым шагам, без уже установленного; на диске остаётся 5% ──
$verLists = @{ pythons = $PyList; node = $NodeList; jdks = $JdkList; go = $GoList; dotnetall = $DotnetList }
# только свои флаги-переключатели: [CmdletBinding()] добавляет общие параметры (Verbose, Debug), переменных для них нет
$selfParams = (Get-Command -Name $PSCommandPath).Parameters
$commonParams = @([System.Management.Automation.PSCmdlet]::CommonParameters) + @([System.Management.Automation.PSCmdlet]::OptionalCommonParameters)
$stepFlags = @($selfParams.Keys | Where-Object -FilterScript { $selfParams[$_].SwitchParameter -and $_ -notin $commonParams -and $_ -notin 'Full', 'Estimate', 'NoSpaceCheck', 'AcceptLicenses' })
foreach ($k in @('Base') + $stepFlags) {
    if ($k -ne 'Base' -and -not [bool](Get-Variable -Name $k -ValueOnly -ErrorAction SilentlyContinue)) { continue }
    $chk = ''
    foreach ($l in Get-Content -LiteralPath $script:SizesFile -Encoding UTF8) { $p = $l -split "`t"; if ($p.Count -ge 6 -and $p[0] -eq $k.ToLowerInvariant()) { $chk = $p[5] } }
    if ($chk -and $chk -ne '-' -and (Get-Command -Name $chk -ErrorAction SilentlyContinue)) { continue }   # уже установлено
    $n = 0
    foreach ($v in @($verLists[$k.ToLowerInvariant()])) {
        if (-not $v) { continue }
        $tool = switch ($k) { 'Node' { 'node' } 'Go' { 'go' } 'Pythons' { 'Python' } default { '' } }
        if ($tool -and (Get-ChildItem -Path (Join-Path -Path $script:ToolCache -ChildPath "$tool\$v*\$($script:TcArch).complete") -ErrorAction SilentlyContinue)) { continue }
        $n++
    }
    $mb = Get-SizeOf $k $n
    $dest = switch (Get-SizeWhere $k) { 'tc' { $script:ToolCache } 'own' { $script:ToolRoot } default { $env:ProgramFiles } }
    Add-SpaceNeed $dest $mb
}
Add-SpaceNeed $env:TEMP 1024   # загрузки
foreach ($e in @($EstimateExtra)) { if ($e -match '^(.+)\|(\d+)$') { Add-SpaceNeed $Matches[1] ([int]$Matches[2]) } }   # «ПУТЬ|МБ» — меню: раннер
$spaceOk = Show-SpaceReport
if ($Estimate) { if ($spaceOk) { exit 0 } else { exit 5 } }
if (-not $spaceOk) {
    if ($NoSpaceCheck) { Write-Warn (T env.there_may_not_enough_2) }
    else {
        Write-Host -Object "[x] $(T env.not_enough_disk_space_3)" -ForegroundColor Red
        Send-Event err (T env.not_enough_disk_space); exit 5
    }
}
Initialize-Manifest $scopeTag
Start-Snapshot @($script:ToolRoot, $script:ToolCache, "$env:SystemDrive\hostedtoolcache")
trap { Save-Snapshot; Dismount-ScopeHive; break }
if ($Scope -eq 'User') {
    if (-not (Test-Path -LiteralPath $script:ToolRoot)) { New-Item -ItemType Directory -Force -Path $script:ToolRoot | Out-Null; Add-ManifestEntry 'path' $script:ToolRoot }
    Write-Step "$(T env.install_scope_user_only) $ScopeUser ($script:ToolRoot)"
    Write-Warn (Get-ScopeMachineText); Write-LogLine "SCOPE user ${ScopeUser}: $(Get-ScopeMachineText)"
} else { Write-Step (T env.install_scope_all_users) }
Write-LicBanner (Get-LicNeeded -Extra @('@winget'))
Write-ActBanner (Get-ActNeeded)
Start-Plan $PSCommandPath
if (Section 'Base' (T env.base_set)) { foreach ($id in 'Git.Git','GitHub.GitLFS','jqlang.jq','7zip.7zip','Kitware.CMake','Ninja-build.Ninja','Python.Python.3.12') { Install-Pkg $id }
    if (Get-Command -Name git -ErrorAction SilentlyContinue) { Invoke-Cmd git lfs install --system } else { Write-Warn 'git lfs install не выполнен: git появится в PATH после перезапуска оболочки' }
}
if (Section 'BuildTools' 'Visual Studio 2022 Build Tools') { Install-Pkg 'Microsoft.VisualStudio.Locator'; Install-Pkg 'Microsoft.VisualStudio.2022.BuildTools' '--wait --quiet --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended' }
if (Section 'Docker' 'Docker Desktop') {
    if (-not $Wsl -and -not (Test-WslInstalled)) {
        Write-Warn 'WSL не установлен: Docker Desktop (бэкенд WSL 2) без него может не запуститься (если не используете Hyper-V).'
        if (Read-Confirm 'Установить WSL сейчас?') { [void](Install-Wsl) } else { Write-Warn $script:WslInstallHint }
    }
    Install-Pkg 'Docker.DockerDesktop'
    Write-Warn 'Docker Desktop: после установки перезагрузите хост и запустите Docker Desktop один раз; группа docker-users появится после установки.'
}
if (Section 'Node' "Node.js $(if ($NodeList.Count) { Format-VersionTitle $NodeList $NodeDef } else { 'LTS' })") {
    if (-not $NodeList.Count) { Install-Pkg 'OpenJS.NodeJS.LTS' }
    else {
        $na = $(if ($script:TcArch -eq 'arm64') { 'arm64' } else { 'x64' })
        $idx = $(if ($Offline) { @() } else { Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' })
        foreach ($v in $NodeList) {
            $nv = $(if ($Offline) { Get-StoreVersion 'node' $v } else { (@($idx | Where-Object -FilterScript { $_.version.StartsWith("v$v.") }) | Select-Object -First 1).version })
            if (-not $nv) { Write-Warn "Node.js $v`: $(T env.version_not_found_nodejs)"; continue }
            $ver = $nv.TrimStart('v')
            if (Test-ToolCache 'node' $ver) { Write-Step "Node.js $nv`: $(T env.already_tool_cache)" }
            else {
                try {
                    $f = "node-$nv-win-$na.zip"
                    $sha = ''
                    if (-not $Offline) { $sha = ((Invoke-WebRequest -Uri "https://nodejs.org/dist/$nv/SHASUMS256.txt" -UseBasicParsing).Content -split "`n" | Where-Object -FilterScript { $_ -match "\s$([regex]::Escape($f))$" } | Select-Object -First 1) -replace '\s.*$', '' }
                    $dir = Get-VerifiedZip "https://nodejs.org/dist/$nv/$f" $sha "node-$ver" 'node' $nv
                    Add-ToolCache 'node' $ver $dir
                } catch { Write-Warn "Node.js $nv $(T env.failed_install): $($_.Exception.Message)"; continue }
            }
            if ($v -eq $NodeDef) {
                Write-Step "$(T env.default_node_js): $nv"
                Set-MachinePathFirst @((Join-Path -Path $script:ToolCache -ChildPath "node\$ver\$($script:TcArch)")) '\\node\\[\d.]+\\(x64|arm64)\\?$'
            }
        }
    }
}
if (Section 'Go' "Go $(Format-VersionTitle $GoList $GoDef)") {
    if (-not $GoList.Count) { Install-Pkg 'GoLang.Go' }
    else {
        $ga = $(if ($script:TcArch -eq 'arm64') { 'arm64' } else { 'amd64' })
        $gj = $(if ($Offline) { @() } else { Invoke-RestMethod -Uri 'https://go.dev/dl/?mode=json&include=all' })
        foreach ($v in $GoList) {
            $rel = @($gj | Where-Object -FilterScript { $_.stable -and ($_.version -eq "go$v" -or $_.version.StartsWith("go$v.")) }) | Select-Object -First 1
            if ($Offline) { $sv = Get-StoreVersion 'go' $v; if ($sv) { $rel = [pscustomobject]@{ version = "go$sv"; files = @([pscustomobject]@{ filename = "go$sv.windows-$ga.zip"; sha256 = '' }) } } }
            if (-not $rel) { Write-Warn "Go $v`: $(T env.version_not_found_go)"; continue }
            $ver = $rel.version.Substring(2)
            if (Test-ToolCache 'go' $ver) { Write-Step "Go $ver`: $(T env.already_tool_cache)" }
            else {
                try {
                    $file = @($rel.files | Where-Object -FilterScript { $_.filename -eq "$($rel.version).windows-$ga.zip" }) | Select-Object -First 1
                    if (-not $file) { throw "$($rel.version).windows-$ga.zip" }
                    $dir = Get-VerifiedZip "https://go.dev/dl/$($file.filename)" $file.sha256 "go-$ver" 'go' $ver
                    Add-ToolCache 'go' $ver $dir
                } catch { Write-Warn "Go $ver $(T env.failed_install): $($_.Exception.Message)"; continue }
            }
            if ($v -eq $GoDef) {
                Write-Step "$(T env.default_go): $ver"
                Set-MachinePathFirst @((Join-Path -Path $script:ToolCache -ChildPath "go\$ver\$($script:TcArch)\bin")) '\\go\\[\d.]+\\(x64|arm64)\\bin\\?$'
            }
        }
    }
}
if (Section 'Java' 'Temurin JDK 17 + Maven')       { Install-Catalog 'Java' }
if (Section 'Dotnet' '.NET SDK 8')     { Install-Pkg 'Microsoft.DotNet.SDK.8'; if (Test-License 'mssdk') { Install-Pkg 'Microsoft.DotNet.Framework.DeveloperPack_4' '' $true } }
if (Section 'Rust' 'Rust (rustup)') {
    Install-Pkg 'Rustlang.Rustup'
    $rustup = Join-Path -Path $env:USERPROFILE -ChildPath '.cargo\bin\rustup.exe'
    if (Test-Path -Path $rustup) { Invoke-Cmd $rustup default stable; Invoke-Cmd $rustup component add clippy rustfmt }
    else { Write-Warn 'rustup не найден — после перезапуска оболочки: rustup default stable; rustup component add clippy rustfmt' }
}
if (Section 'Cloud' 'kubectl, Helm')      { Install-Catalog 'Cloud' }


if (Section 'Gh' 'GitHub CLI')         { Install-Catalog 'Gh' }
if (Section 'Utils' 'yq, shellcheck, zstd, aria2, OpenSSL, SWIG, NuGet')      { Install-Catalog 'Utils' }
if (Section 'Llvm' 'LLVM / Clang')       { Install-Catalog 'Llvm' }
if (Section 'Gradle' 'Gradle') {
    if (-not (Get-Command -Name java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' }
    Install-Pkg 'Gradle.Gradle'
}
if (Section 'Podman' 'Podman')     { Install-Catalog 'Podman' }
if (Section 'Packer' 'Packer')     { Install-Catalog 'Packer' }
if (Section 'Gcloud' 'Google Cloud SDK')     { Install-Catalog 'Gcloud' }
if (Section 'Mingw' 'MSYS2 + MinGW (gcc, gdb, make)') {
    Install-Pkg 'MSYS2.MSYS2'
    $bash = 'C:\msys64\usr\bin\bash.exe'
    if (Test-Path -Path $bash) { Invoke-Cmd $bash --login -c 'pacman --sync --noconfirm --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-gdb make' }
    else { Write-Warn 'MSYS2 не найден в C:\msys64 — установите gcc вручную' }
}
if (Section 'Chocolatey' 'Chocolatey' -Present ([bool](Get-Command -Name choco -ErrorAction SilentlyContinue))) {
    Write-Step 'Устанавливаю Chocolatey'
    Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force
    Invoke-Expression -Command ((New-Object -TypeName Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
}
if (Section 'Pwsh' 'PowerShell 7 + Pester, PSScriptAnalyzer') {
    Install-Pkg 'Microsoft.PowerShell'
    $pwshExe = Join-Path -Path $env:ProgramFiles -ChildPath 'PowerShell\7\pwsh.exe'
    if (Test-Path -Path $pwshExe) {
        Invoke-Cmd $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Pester,PSScriptAnalyzer -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
    } else { Write-Warn 'pwsh.exe не найден — перезапустите оболочку и поставьте модули Pester и PSScriptAnalyzer вручную' }
}
if (Section 'Webdrivers' 'ChromeDriver, Geckodriver, EdgeDriver') {
    Write-Step 'Устанавливаю ChromeDriver и Geckodriver'
    $wd = "$($script:ToolRoot)\SeleniumWebDrivers"
    $cdUrl = ((Invoke-RestMethod -Uri 'https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json').channels.Stable.downloads.chromedriver | Where-Object -Property platform -eq -Value 'win64').url
    $zip = Join-Path -Path $env:TEMP -ChildPath 'chromedriver.zip'; Save-File $cdUrl $zip
    $tmp = Join-Path -Path $env:TEMP -ChildPath 'chromedriver-x'; Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Force -Path "$wd\ChromeDriver", "$wd\GeckoDriver" | Out-Null
    Copy-Item -Path (Join-Path -Path $tmp -ChildPath 'chromedriver-win64\chromedriver.exe') -Destination "$wd\ChromeDriver\" -Force
    $gk = Invoke-RestMethod -Uri 'https://api.github.com/repos/mozilla/geckodriver/releases/latest'
    $asset = $gk.assets | Where-Object -Property name -like -Value '*-win64.zip' | Select-Object -First 1
    $gz = Join-Path -Path $env:TEMP -ChildPath 'geckodriver.zip'; Save-File $asset.browser_download_url $gz
    Expand-Archive -Path $gz -DestinationPath "$wd\GeckoDriver" -Force
    Set-ScopedEnv 'CHROMEWEBDRIVER' "$wd\ChromeDriver"
    Set-ScopedEnv 'GECKOWEBDRIVER' "$wd\GeckoDriver"
    try {
        $ev = (Invoke-WebRequest -Uri 'https://msedgedriver.microsoft.com/LATEST_STABLE' -UseBasicParsing).Content.Trim([char]0xFEFF).Trim()
        $ez = Join-Path -Path $env:TEMP -ChildPath 'edgedriver.zip'; Save-File "https://msedgedriver.microsoft.com/$ev/edgedriver_win64.zip" $ez
        New-Item -ItemType Directory -Force -Path "$wd\EdgeDriver" | Out-Null; Expand-Archive -Path $ez -DestinationPath "$wd\EdgeDriver" -Force
        Set-ScopedEnv 'EDGEWEBDRIVER' "$wd\EdgeDriver"
    } catch { Write-Warn 'Edge WebDriver не установился' }
}
if (Section 'Wix3' 'WiX Toolset 3.14') {
    Write-Step 'Устанавливаю WiX Toolset 3.14 (нужен компонент Windows «.NET Framework 3.5»)'
    $wx = Join-Path -Path $env:TEMP -ChildPath 'wix314.exe'
    Save-File 'https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314.exe' $wx
    Invoke-Installer $wx '/quiet'
    $wixBin = Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'WiX Toolset v3.14\bin'
    if (Test-Path -Path $wixBin) { Add-ScopedPath -Dirs $wixBin }
}
if (Section 'Ruby' 'Ruby + DevKit')      { Install-Catalog 'Ruby' }
if (Section 'Php' 'PHP 8.3 + Composer')       { Install-Catalog 'Php' }
if (Section 'Terraform' 'Terraform') { Install-Catalog 'Terraform' }
if (Section 'Aws' 'AWS CLI')       { Install-Catalog 'Aws' }
if (Section 'Azure' 'Azure CLI')     { Install-Catalog 'Azure' }
if (Section 'Chrome' 'Google Chrome')    { Install-Catalog 'Chrome' }
if (Section 'Firefox' 'Mozilla Firefox')   { Install-Catalog 'Firefox' }
# sdkmanager: после согласия пользователя (Test-License 'android') принять лицензии (ответы «y» на stdin), затем ставить пакеты. stdin закрыт после ответов,
# поэтому новый вопрос не ждёт клавиатуру; тайм-аут и «нет вывода 15 мин» снимают зависший sdkmanager/java.
$script:AndroidSdk = "$($script:ToolRoot)\Android\sdk"
$script:SdkManager = Join-Path -Path $script:AndroidSdk -ChildPath 'cmdline-tools\latest\bin\sdkmanager.bat'
function Invoke-SdkManager([string[]]$Packages) {
    # ответы «y» на лицензии sdkmanager — только после согласия пользователя
    if (-not (Test-License 'android')) { Write-Warn (T env.android_license_terms_not); $global:LASTEXITCODE = 0; return }
    $yes = @('y') * 200
    Invoke-LoggedTimed $script:SdkManager @("--sdk_root=$($script:AndroidSdk)", '--licenses') $yes 600 300
    Invoke-LoggedTimed $script:SdkManager (@("--sdk_root=$($script:AndroidSdk)") + $Packages) $yes 3600 900
}
if (Section 'Android' 'Android SDK') {
    if (-not (Get-Command -Name java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' }
    $sdk = $script:AndroidSdk
    $sdkm = $script:SdkManager
    if (-not (Test-Path -Path $sdkm)) {
        Write-Step 'Устанавливаю Android SDK (command-line tools)'
        $zip = Join-Path -Path $env:TEMP -ChildPath 'cmdline-tools.zip'
        Save-File 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip' $zip
        $tmp = Join-Path -Path $env:TEMP -ChildPath 'android-cmdline'; Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive -Path $zip -DestinationPath $tmp -Force; Remove-Item -Path $zip
        New-Item -ItemType Directory -Force -Path (Join-Path -Path $sdk -ChildPath 'cmdline-tools') | Out-Null
        Remove-Item -Path (Join-Path -Path $sdk -ChildPath 'cmdline-tools\latest') -Recurse -Force -ErrorAction SilentlyContinue
        Move-Item -Path (Join-Path -Path $tmp -ChildPath 'cmdline-tools') -Destination (Join-Path -Path $sdk -ChildPath 'cmdline-tools\latest')
    }
    # sdkmanager требует JAVA_HOME/java в PATH текущей сессии
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    # пакеты ставятся и при повторном запуске: прошлый запуск мог прерваться после распаковки cmdline-tools
    Invoke-SdkManager @('platform-tools', 'platforms;android-34', 'build-tools;34.0.0')
    if ($LASTEXITCODE) { Write-Warn "sdkmanager вернул код $LASTEXITCODE (перезапустите оболочку, чтобы подхватился JAVA_HOME, и повторите)" }
    Set-ScopedEnv 'ANDROID_HOME' $sdk
    Set-ScopedEnv 'ANDROID_SDK_ROOT' $sdk
    Add-ScopedPath -Dirs @("$sdk\cmdline-tools\latest\bin", "$sdk\platform-tools")
}
if (Section 'Ndk' 'Android NDK 27.3.13750724' -Skip (-not (Test-Path -Path $script:SdkManager))) {
    Write-Step 'Устанавливаю Android NDK 27.3.13750724'
    Invoke-SdkManager @('ndk;27.3.13750724')
    Set-ScopedEnv 'ANDROID_NDK_HOME' "$($script:ToolRoot)\Android\sdk\ndk\27.3.13750724"
    Set-ScopedEnv 'ANDROID_NDK_ROOT' "$($script:ToolRoot)\Android\sdk\ndk\27.3.13750724"
}

function Ensure-Jdk { if (-not (Get-Command -Name java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' } }
function Ensure-Choco {
    if (-not (Get-Command -Name choco -ErrorAction SilentlyContinue)) {
        Write-Step 'Устанавливаю Chocolatey'
        Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force
        Invoke-Expression -Command ((New-Object -TypeName Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
        $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    }
}
function Disable-Svc([string[]]$Patterns) {
    foreach ($p in $Patterns) { Get-Service -Name $p -ErrorAction SilentlyContinue | ForEach-Object -Process { Stop-Service -InputObject $_ -Force -ErrorAction SilentlyContinue; Set-Service -InputObject $_ -StartupType Disabled } }
}
function Get-GhAsset([string]$Repo, [string]$Pattern) {
    ((Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest").assets | Where-Object -Property name -match -Value $Pattern | Select-Object -First 1).browser_download_url
}

if (Section 'Jdks' "Temurin JDK $(Format-VersionTitle $JdkList $JdkDef)") {
    $jroot = Join-Path -Path $env:ProgramFiles -ChildPath 'Eclipse Adoptium'
    foreach ($v in $JdkList) {
        Install-Pkg "EclipseAdoptium.Temurin.$v.JDK"
        $d = @(Get-ChildItem -LiteralPath $jroot -Directory -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.Name -match "^jdk-$([regex]::Escape($v))[.+_-]" } |
               Sort-Object -Property { ConvertTo-VersionKey (($_.Name -replace '^jdk-', '' -replace '[^\d.].*$', '').TrimEnd('.')) } | Select-Object -Last 1)
        if (-not $d) { Write-Warn "JDK $v`: $(T env.folder_not_found) $jroot"; continue }
        $jh = $d[0].FullName
        Set-ScopedEnv "JAVA_HOME_$($v)_$($script:TcArch.ToUpperInvariant())" $jh
        $jv = Get-JdkCacheVersion $jh
        if ($jv -and -not (Test-ToolCache 'Java_Temurin-Hotspot_jdk' $jv)) { Add-ToolCache 'Java_Temurin-Hotspot_jdk' $jv $jh 'link' }
        if ($v -eq $JdkDef) {
            Write-Step "$(T env.default_jdk): $v ($jh)"
            Set-ScopedEnv 'JAVA_HOME' $jh
            Set-MachinePathFirst @((Join-Path -Path $jh -ChildPath 'bin')) '\\Eclipse Adoptium\\jdk-[^\\]+\\bin\\?$'
        }
    }
}
if (Section 'Dotnetall' ".NET SDK $($DotnetList -join ' ')") {
    foreach ($v in $DotnetList) { Install-Pkg "Microsoft.DotNet.SDK.$v" }
    $dn = Join-Path -Path $env:ProgramFiles -ChildPath 'dotnet\dotnet.exe'
    if (Test-Path -Path $dn) { Invoke-Cmd $dn tool install nbgv --tool-path (Join-Path -Path $env:ProgramFiles -ChildPath 'dotnet-tools') }
}
if (Section 'Kotlin' 'Kotlin')    { Ensure-Jdk; Install-Pkg 'JetBrains.Kotlin.Compiler' }
if (Section 'Swift' 'Swift')     { Install-Catalog 'Swift' }
if (Section 'Bazel' 'Bazelisk')     { Install-Catalog 'Bazel' }
if (Section 'Haskell' 'Haskell (GHC, Cabal, Stack)')   { Ensure-Choco; Invoke-Cmd choco install ghc cabal haskell-stack --yes --no-progress }
if (Section 'Julia' 'Julia')     { Install-Catalog 'Julia' }
if (Section 'R' 'R')         { Install-Catalog 'R' }
if (Section 'Perl' 'Strawberry Perl')      { Install-Catalog 'Perl' }
if (Section 'Miniconda' 'Miniconda') { Install-Catalog 'Miniconda' }
if (Section 'Pipx' 'pipx')      { Invoke-Cmd python -m pip install --disable-pip-version-check --no-input pipx; if ($LASTEXITCODE) { Write-Warn 'pipx не установился (перезапустите оболочку, чтобы python был в PATH)' } }
if (Section 'Vcpkg' 'vcpkg (C:\vcpkg)' -Present (Test-Path -Path "$($script:ToolRoot)\vcpkg")) {
    Write-Step 'Устанавливаю vcpkg (C:\vcpkg)'
    Invoke-Cmd git clone --depth 1 https://github.com/microsoft/vcpkg "$($script:ToolRoot)\vcpkg"
    Invoke-Cmd "$($script:ToolRoot)\vcpkg\bootstrap-vcpkg.bat" -disableMetrics
    Set-ScopedEnv 'VCPKG_INSTALLATION_ROOT' "$($script:ToolRoot)\vcpkg"
}
if (Section 'Ant' 'Apache Ant')       { Ensure-Jdk; Install-Pkg 'Apache.Ant' }
if (Section 'Sbt' 'sbt')       { Ensure-Jdk; Install-Pkg 'sbt.sbt' }
if (Section 'Databases' 'PostgreSQL, MySQL, MongoDB') {
    Install-Pkg 'PostgreSQL.PostgreSQL.17'; Install-Pkg 'Oracle.MySQL'; if (Test-License 'mongodb') { Install-Pkg 'MongoDB.Server' '' $true }; Install-Pkg 'MongoDB.Shell'
    Disable-Svc @('postgresql*','MySQL*','MongoDB')
    Write-Step 'Службы баз данных остановлены и отключены (запуск: Set-Service ... -StartupType Manual; Start-Service ...)'
}
if (Section 'Webservers' 'nginx, Apache') {
    Ensure-Choco; Invoke-Cmd choco install nginx apache-httpd --yes --no-progress
    Disable-Svc @('nginx','Apache*')
}
if (Section 'Bicep' 'Bicep')     { Install-Catalog 'Bicep' }
if (Section 'Azcopy' 'AzCopy')    { Install-Catalog 'Azcopy' }
if (Section 'Sam' 'AWS SAM CLI + Session Manager')       { Install-Catalog 'Sam' }
if (Section 'Kind' 'kind, minikube, kustomize')      { Install-Catalog 'Kind' }
if (Section 'Azdevops' 'Azure DevOps CLI') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name az -ErrorAction SilentlyContinue) { Invoke-Cmd az extension add --name azure-devops --yes } else { Write-Warn 'az не найден — перезапустите оболочку и выполните: az extension add -n azure-devops' }
}
if (Section 'Selenium' 'Selenium server') {
    Ensure-Jdk
    Write-Step 'Устанавливаю Selenium server (C:\selenium)'
    New-Item -ItemType Directory -Force -Path "$($script:ToolRoot)\selenium" | Out-Null
    Save-File (Get-GhAsset 'SeleniumHQ/selenium' '^selenium-server-[0-9.]+\.jar$') "$($script:ToolRoot)\selenium\selenium-server.jar"
    Set-ScopedEnv 'SELENIUM_JAR_PATH' "$($script:ToolRoot)\selenium\selenium-server.jar"
}
if (Section 'Pulumi' 'Pulumi')       { Install-Catalog 'Pulumi' }
if (Section 'Edge' 'Microsoft Edge')         { Install-Catalog 'Edge' }
if (Section 'Imagemagick' 'ImageMagick')  { Install-Catalog 'Imagemagick' }
if (Section 'Winappdriver' 'WinAppDriver') { Install-Catalog 'Winappdriver' }
if (Section 'Npmtools' 'newman, lerna, parcel, yarn') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name npm -ErrorAction SilentlyContinue) { Invoke-Cmd npm install --global --no-fund --no-audit newman lerna parcel yarn } else { Write-Warn 'npm не найден — перезапустите оболочку и повторите' }
}
if (Section 'Fastlane' 'fastlane') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name gem -ErrorAction SilentlyContinue) { Invoke-Cmd gem install fastlane --no-document } else { Write-Warn 'gem не найден — перезапустите оболочку и выполните: gem install fastlane' }
}
if (Section 'Androidextra' 'Android: emulator, API 35/36, CMake' -Skip (-not (Test-Path -Path $script:SdkManager))) {
    Write-Step 'Android: дополнительные платформы, build-tools, CMake и эмулятор'
    Invoke-SdkManager @('emulator', 'platforms;android-35', 'platforms;android-36', 'build-tools;35.0.0', 'build-tools;36.0.0', 'cmake;3.31.5', 'extras;google;m2repository', 'extras;android;m2repository', 'extras;google;google_play_services')
}

# ---------- третья волна: остальное из hosted-образов и инструменты сверх них ----------
if (Section 'Nvm' 'NVM for Windows')        { Install-Catalog 'Nvm' }
if (Section 'Pythons' "Python $(Format-VersionTitle $PyList $PyDef), py launcher, PyPy, Poetry") {
    # CPython из winget для всех пользователей (C:\Program Files\Python3XX), без правки PATH: PATH и py.ini задаёт версия по умолчанию
    function Find-PythonDir([string]$v) {
        $n = "Python" + ($v -replace '\.', '')
        foreach ($d in (Join-Path -Path $env:ProgramFiles -ChildPath $n), (Join-Path -Path $env:LOCALAPPDATA -ChildPath "Programs\Python\$n")) { if (Test-Path -Path (Join-Path -Path $d -ChildPath 'python.exe')) { return $d } }
        if (Get-Command -Name py -ErrorAction SilentlyContinue) {   # установлен иначе — спрашиваем py launcher
            $p = try { (Invoke-NativeText { & py "-$v" -c 'import sys; print(sys.prefix)' } -NoStderr | Select-Object -First 1) } catch { '' }
            if ($p -and (Test-Path -Path (Join-Path -Path $p.Trim() -ChildPath 'python.exe'))) { return $p.Trim() }
        }
        return ''
    }
    foreach ($v in $PyList) {
        $pdir = Find-PythonDir $v
        if (-not $pdir) {
            $pdir = Join-Path -Path $env:ProgramFiles -ChildPath ("Python" + ($v -replace '\.', ''))
            Install-Pkg "Python.Python.$v" "/quiet InstallAllUsers=1 PrependPath=0 Include_launcher=1 InstallLauncherAllUsers=1 Include_test=0 TargetDir=`"$pdir`""
            $pdir = Find-PythonDir $v
        }
        if (-not $pdir) { Write-Warn "Python $v`: $(T env.not_found_after_install)"; continue }
        if ($pdir.StartsWith($env:LOCALAPPDATA)) { Write-Warn "Python $v $(T env.installed_current_user_only): $pdir" }
        $exe = Join-Path -Path $pdir -ChildPath 'python.exe'
        $full = ([string](& $exe -c 'import platform; print(platform.python_version())' | Select-Object -First 1)).Trim()
        if ($full -and -not (Test-ToolCache 'Python' $full)) { Add-ToolCache 'Python' $full $pdir 'link' }
        if ($v -eq $PyDef) {
            Write-Step "$(T env.default_python): $full (PATH, py.ini, PY_PYTHON)"
            Set-MachinePathFirst @($pdir, (Join-Path -Path $pdir -ChildPath 'Scripts')) '\\Python3\d+(\\Scripts)?\\?$'
            Set-Content -LiteralPath (Join-Path -Path $env:WINDIR -ChildPath 'py.ini') -Value "[defaults]`r`npython=$v" -Encoding ASCII
            Set-ScopedEnv 'PY_PYTHON' $v
        }
    }
    Install-Pkg 'astral-sh.uv'
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name uv -ErrorAction SilentlyContinue) {
        Invoke-Cmd uv python install pypy3.10 pypy3.11
        if (-not (Get-Command -Name poetry -ErrorAction SilentlyContinue)) { Invoke-Cmd uv tool install poetry }
    } else { Write-Warn (T env.uv_not_found_restart) }
}
if (Section 'Phpextras' 'PHPUnit') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name composer -ErrorAction SilentlyContinue) { Invoke-Cmd composer global require phpunit/phpunit --no-interaction } else { Write-Warn 'composer не найден (-Php) — перезапустите оболочку' }
}
if (Section 'Codeql' 'CodeQL bundle' -Present (Test-Path -Path "$($script:ToolRoot)\codeql")) {
    Write-Step 'Устанавливаю CodeQL bundle (около 1 ГБ)'
    $cq = Get-GhAsset 'github/codeql-action' '^codeql-bundle-win64\.tar\.gz$'
    $tgz = Join-Path -Path $env:TEMP -ChildPath 'codeql-bundle.tar.gz'; Save-File $cq $tgz
    Invoke-Cmd tar.exe --extract --gzip --file $tgz --directory "$($script:ToolRoot)\"; Remove-Item -Path $tgz
    Add-ScopedPath -Dirs "$($script:ToolRoot)\codeql"
}
if (Section 'Pwshmodules' 'Az, Microsoft.Graph, AWS modules') {
    $pwshExe = Join-Path -Path $env:ProgramFiles -ChildPath 'PowerShell\7\pwsh.exe'
    if (Test-Path -Path $pwshExe) { Invoke-Cmd $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Az,Microsoft.Graph,AWSPowerShell.NetCore -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
    Initialize-PsGallery
    try { Install-Module -Name PSWindowsUpdate,MarkdownPS -Repository PSGallery -Scope AllUsers -Force } catch { Write-Warn 'PSWindowsUpdate/MarkdownPS не установились' }
    } else { Write-Warn 'pwsh.exe не найден (-Pwsh) — модули не установлены' }
}
if (Section 'Security' 'trivy, grype, syft, cosign, hadolint, gitleaks')   { Install-Catalog 'Security' }
if (Section 'K8stools' 'k9s, argocd, flux, skaffold')   { Install-Catalog 'K8stools' }
if (Section 'Iactools' 'tflint, terragrunt, terraform-docs, checkov') {
    foreach ($id in 'TerraformLinters.tflint','Gruntwork.Terragrunt','Hashicorp.TerraformDocs') { Install-Pkg $id }
    if (Get-Command -Name python -ErrorAction SilentlyContinue) { Invoke-Cmd python -m pip install --disable-pip-version-check --no-input checkov } else { Write-Warn 'python не найден — checkov не установлен' }
}
if (Section 'Golangci' 'golangci-lint')   { Install-Catalog 'Golangci' }
if (Section 'Buildcache' 'sccache, ccache') { Install-Pkg 'Mozilla.sccache'; Ensure-Choco; Invoke-Cmd choco install ccache --yes --no-progress }
if (Section 'Webtools' 'pnpm, Deno, Bun')   { Install-Catalog 'Webtools' }
if (Section 'Zig' 'Zig')        { Install-Catalog 'Zig' }
if (Section 'Erlang' 'Erlang + Elixir')     { Install-Pkg 'Erlang.ErlangOTP'; Ensure-Choco; Invoke-Cmd choco install elixir --yes --no-progress }
if (Section 'Flutter' 'Flutter (C:\flutter)' -Present (Test-Path -Path "$($script:ToolRoot)\flutter")) {
    Write-Step 'Устанавливаю Flutter (C:\flutter)'
    Invoke-Cmd git clone --depth 1 --branch stable https://github.com/flutter/flutter.git "$($script:ToolRoot)\flutter"
    Add-ScopedPath -Dirs "$($script:ToolRoot)\flutter\bin"
    Invoke-Cmd "$($script:ToolRoot)\flutter\bin\flutter.bat" precache
}
if (Section 'Playwright' 'Playwright + browsers') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command -Name npm -ErrorAction SilentlyContinue) {
        Invoke-Cmd npm install --global --no-fund --no-audit playwright
        Set-ScopedEnv 'PLAYWRIGHT_BROWSERS_PATH' "$($script:ToolRoot)\ms-playwright"; $env:PLAYWRIGHT_BROWSERS_PATH = "$($script:ToolRoot)\ms-playwright"
        Invoke-Cmd playwright install chromium firefox webkit
    } else { Write-Warn 'npm не найден (-Node) — перезапустите оболочку и повторите' }
}
if (Section 'Docs' 'pandoc, graphviz, doxygen')       { Install-Catalog 'Docs' }
if (Section 'Latex' 'MiKTeX')      { Install-Catalog 'Latex' }
if (Section 'Windowssdk' 'Windows SDK 10.0.26100') { Install-Catalog 'Windowssdk' }
if (Section 'Vs' 'Visual Studio 2022 Community') {
    Install-Pkg 'Microsoft.VisualStudio.2022.Community' '--wait --quiet --add Microsoft.VisualStudio.Workload.ManagedDesktop --add Microsoft.VisualStudio.Workload.NativeDesktop --add Microsoft.VisualStudio.Workload.NetWeb --add Microsoft.VisualStudio.Workload.Azure --includeRecommended'
}
if (Section 'Sqltools' 'SQL tools (sqlcmd, SqlPackage, SqlServer)')   { Initialize-PsGallery; try { Install-Module -Name SqlServer -Repository PSGallery -Scope AllUsers -Force -AllowClobber } catch { Write-Warn 'Модуль SqlServer не установился' }; Install-Pkg 'Microsoft.Sqlcmd'; if (Test-License 'mssdk') { foreach ($id in 'Microsoft.SqlPackage','Microsoft.OLEDBDriver.19') { Install-Pkg $id '' $true } }; Install-Pkg 'MongoDB.Shell' }
if (Section 'Cosmosdb' 'Cosmos DB Emulator')   { Install-Catalog 'Cosmosdb' }
if (Section 'Servicefabric' 'Service Fabric Runtime + SDK') {
    Write-Step 'Устанавливаю Service Fabric Runtime и SDK'
    foreach ($u in @('https://aka.ms/servicefabricruntime','https://aka.ms/servicefabricsdk')) {
        $f = Join-Path -Path $env:TEMP -ChildPath ([IO.Path]::GetRandomFileName() + '.msi')
        try { Save-File $u $f; Invoke-Installer 'msiexec.exe' "/i `"$f`" /quiet /norestart" } catch { Write-Warn "Service Fabric: не удалось установить $u" }
    }
}
if (Section 'Iedriver' 'IEDriverServer') {
    $wd = "$($script:ToolRoot)\SeleniumWebDrivers"; New-Item -ItemType Directory -Force -Path "$wd\IEDriver" | Out-Null
    $iu = Get-GhAsset 'SeleniumHQ/selenium' '^IEDriverServer_Win32_[0-9.]+\.zip$'
    if ($iu) { $z = Join-Path -Path $env:TEMP -ChildPath 'iedriver.zip'; Save-File $iu $z; Expand-Archive -Path $z -DestinationPath "$wd\IEDriver" -Force; Set-ScopedEnv 'IEWEBDRIVER' "$wd\IEDriver" }
    else { Write-Warn 'IEDriverServer не найден в релизах Selenium' }
}
if (Section 'Wsl' 'WSL') {
    Write-Step 'Включаю WSL (может потребоваться перезагрузка)'
    Invoke-Cmd dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
    Invoke-Cmd dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
    if (Get-Command -Name wsl.exe -ErrorAction SilentlyContinue) { try { Invoke-Cmd wsl.exe --install --no-distribution } catch { Write-Warn 'wsl --install не выполнен: компоненты включены через dism, установите WSL после перезагрузки (wsl --install)' } }
    else { Write-Warn 'wsl.exe не найден (старая сборка Windows?): компоненты включены через dism, после перезагрузки выполните wsl --install или обновите Windows' }
    Write-Warn 'Для завершения установки WSL перезагрузите хост.'
}

if (Section 'Installers' 'NSIS, Inno Setup, WiX (MSI/EXE)') {
    Install-Pkg 'NSIS.NSIS'
    Install-Pkg 'JRSoftware.InnoSetup'
    # WiX v4+ ставится как глобальный .NET-инструмент (нужен .NET SDK)
    Install-Pkg 'Microsoft.DotNet.SDK.8'
    $dotnet = Join-Path -Path $env:ProgramFiles -ChildPath 'dotnet\dotnet.exe'
    $wixDir = Join-Path -Path $env:ProgramFiles -ChildPath 'WiX-CLI'
    Write-Step 'Устанавливаю WiX Toolset (wix)'
    if (Test-Path -Path (Join-Path -Path $wixDir -ChildPath 'wix.exe')) { Invoke-Cmd $dotnet tool update wix --tool-path $wixDir } else { Invoke-Cmd $dotnet tool install wix --tool-path $wixDir }
    Add-ScopedPath -Dirs $wixDir
}

Save-Snapshot; Dismount-ScopeHive
Write-Summary
if ($script:WingetFailed.Count -gt 0) {
    Write-Warn ("Не установлено пакетов: {0} из-за ошибок winget:" -f $script:WingetFailed.Count)
    foreach ($id in $script:WingetFailed) { Write-Host -Object "      - $id" -ForegroundColor Yellow }
    Write-Warn ('Повторите позже или установите вручную: winget install --exact --source winget --id <Id>')
    Write-Step 'Завершено с ошибками. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
} else {
    Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
}
if ($script:WingetRebootNeeded) { Write-Warn 'Часть пакетов требует перезагрузки хоста для завершения установки.' }
