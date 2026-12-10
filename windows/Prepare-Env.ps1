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
.EXAMPLE   .\Prepare-Env.ps1 -Full
#>
[CmdletBinding()]
param([switch]$Full,[switch]$BuildTools,[switch]$Docker,[switch]$Node,[switch]$Go,[switch]$Java,[switch]$Dotnet,[switch]$Rust,[switch]$Cloud,[switch]$Installers,[switch]$Ruby,[switch]$Php,[switch]$Terraform,[switch]$Aws,[switch]$Azure,[switch]$Android,[switch]$Chrome,[switch]$Firefox,[switch]$Gh,[switch]$Utils,[switch]$Llvm,[switch]$Mingw,[switch]$Gradle,[switch]$Podman,[switch]$Packer,[switch]$Gcloud,[switch]$Pwsh,[switch]$Webdrivers,[switch]$Chocolatey,[switch]$Wix3,[switch]$Ndk,[switch]$Jdks,[switch]$Dotnetall,[switch]$Kotlin,[switch]$Swift,[switch]$Bazel,[switch]$Haskell,[switch]$Julia,[switch]$R,[switch]$Perl,[switch]$Miniconda,[switch]$Pipx,[switch]$Vcpkg,[switch]$Ant,[switch]$Sbt,[switch]$Databases,[switch]$Webservers,[switch]$Bicep,[switch]$Azcopy,[switch]$Sam,[switch]$Kind,[switch]$Azdevops,[switch]$Selenium,[switch]$Edge,[switch]$Imagemagick,[switch]$Androidextra,[switch]$Npmtools,[switch]$Fastlane,[switch]$Winappdriver,[switch]$Pulumi,[switch]$Nvm,[switch]$Pythons,[switch]$Phpextras,[switch]$Codeql,[switch]$Pwshmodules,[switch]$Security,[switch]$K8stools,[switch]$Iactools,[switch]$Golangci,[switch]$Buildcache,[switch]$Webtools,[switch]$Zig,[switch]$Erlang,[switch]$Flutter,[switch]$Playwright,[switch]$Docs,[switch]$Latex,[switch]$Windowssdk,[switch]$Vs,[switch]$Sqltools,[switch]$Cosmosdb,[switch]$Servicefabric,[switch]$Iedriver,[switch]$Wsl)
. "$PSScriptRoot\Common.ps1"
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

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw 'winget не найден. Установите «App Installer» из Microsoft Store (Windows 10 1809+ / Server 2025).'
}

function Install-Pkg([string]$Id, [string]$Override = '') {
    Write-Step "Устанавливаю $Id"
    [void](Invoke-WingetInstall $Id $Override)
}

foreach ($id in 'Git.Git','GitHub.GitLFS','jqlang.jq','7zip.7zip','Kitware.CMake','Ninja-build.Ninja','Python.Python.3.12') { Install-Pkg $id }
if ($BuildTools) { Install-Pkg 'Microsoft.VisualStudio.Locator'; Install-Pkg 'Microsoft.VisualStudio.2022.BuildTools' '--wait --quiet --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended' }
if ($Docker) {
    if (-not $Wsl -and -not (Test-WslInstalled)) {
        Write-Warn 'WSL не установлен: Docker Desktop (бэкенд WSL 2) без него может не запуститься (если не используете Hyper-V).'
        if (Read-Confirm 'Установить WSL сейчас?') { [void](Install-Wsl) } else { Write-Warn $script:WslInstallHint }
    }
    Install-Pkg 'Docker.DockerDesktop'
    Write-Warn 'Docker Desktop: после установки перезагрузите хост и запустите Docker Desktop один раз; группа docker-users появится после установки.'
}
if ($Node)       { Install-Pkg 'OpenJS.NodeJS.LTS' }
if ($Go)         { Install-Pkg 'GoLang.Go' }
if ($Java)       { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK'; Install-Pkg 'Apache.Maven' }
if ($Dotnet)     { Install-Pkg 'Microsoft.DotNet.SDK.8'; Install-Pkg 'Microsoft.DotNet.Framework.DeveloperPack_4' }
if ($Rust) {
    Install-Pkg 'Rustlang.Rustup'
    $rustup = Join-Path $env:USERPROFILE '.cargo\bin\rustup.exe'
    if (Test-Path $rustup) { & $rustup default stable; & $rustup component add clippy rustfmt }
    else { Write-Warn 'rustup не найден — после перезапуска оболочки: rustup default stable; rustup component add clippy rustfmt' }
}
if ($Cloud)      { Install-Pkg 'Kubernetes.kubectl'; Install-Pkg 'Helm.Helm' }


if ($Gh)         { Install-Pkg 'GitHub.cli' }
if ($Utils)      { Install-Pkg 'MikeFarah.yq'; Install-Pkg 'koalaman.shellcheck'; Install-Pkg 'Meta.Zstandard'; Install-Pkg 'aria2.aria2'; Install-Pkg 'ShiningLight.OpenSSL.Light'; Install-Pkg 'SWIG.SWIG'; Install-Pkg 'Microsoft.NuGet' }
if ($Llvm)       { Install-Pkg 'LLVM.LLVM' }
if ($Gradle) {
    if (-not (Get-Command java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' }
    Install-Pkg 'Gradle.Gradle'
}
if ($Podman)     { Install-Pkg 'RedHat.Podman' }
if ($Packer)     { Install-Pkg 'Hashicorp.Packer' }
if ($Gcloud)     { Install-Pkg 'Google.CloudSDK' }
if ($Mingw) {
    Install-Pkg 'MSYS2.MSYS2'
    $bash = 'C:\msys64\usr\bin\bash.exe'
    if (Test-Path $bash) { & $bash -lc 'pacman -S --noconfirm --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-gdb make' }
    else { Write-Warn 'MSYS2 не найден в C:\msys64 — установите gcc вручную' }
}
if ($Chocolatey -and -not (Get-Command choco -ErrorAction SilentlyContinue)) {
    Write-Step 'Устанавливаю Chocolatey'
    Set-ExecutionPolicy Bypass -Scope Process -Force
    Invoke-Expression ((New-Object Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
}
if ($Pwsh) {
    Install-Pkg 'Microsoft.PowerShell'
    $pwshExe = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path $pwshExe) {
        & $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Pester,PSScriptAnalyzer -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
        if ($LASTEXITCODE) { Write-Warn 'Модули Pester/PSScriptAnalyzer не установились' }
    } else { Write-Warn 'pwsh.exe не найден — перезапустите оболочку и поставьте модули Pester и PSScriptAnalyzer вручную' }
}
if ($Webdrivers) {
    Write-Step 'Устанавливаю ChromeDriver и Geckodriver'
    $wd = 'C:\SeleniumWebDrivers'
    $cdUrl = ((Invoke-RestMethod 'https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json').channels.Stable.downloads.chromedriver | Where-Object platform -eq 'win64').url
    $zip = Join-Path $env:TEMP 'chromedriver.zip'; Save-File $cdUrl $zip
    $tmp = Join-Path $env:TEMP 'chromedriver-x'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive $zip -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Force "$wd\ChromeDriver", "$wd\GeckoDriver" | Out-Null
    Copy-Item (Join-Path $tmp 'chromedriver-win64\chromedriver.exe') "$wd\ChromeDriver\" -Force
    $gk = Invoke-RestMethod 'https://api.github.com/repos/mozilla/geckodriver/releases/latest'
    $asset = $gk.assets | Where-Object name -like '*-win64.zip' | Select-Object -First 1
    $gz = Join-Path $env:TEMP 'geckodriver.zip'; Save-File $asset.browser_download_url $gz
    Expand-Archive $gz -DestinationPath "$wd\GeckoDriver" -Force
    [Environment]::SetEnvironmentVariable('CHROMEWEBDRIVER', "$wd\ChromeDriver", 'Machine')
    [Environment]::SetEnvironmentVariable('GECKOWEBDRIVER', "$wd\GeckoDriver", 'Machine')
    try {
        $ev = (Invoke-WebRequest 'https://msedgedriver.microsoft.com/LATEST_STABLE' -UseBasicParsing).Content.Trim([char]0xFEFF).Trim()
        $ez = Join-Path $env:TEMP 'edgedriver.zip'; Save-File "https://msedgedriver.microsoft.com/$ev/edgedriver_win64.zip" $ez
        New-Item -ItemType Directory -Force "$wd\EdgeDriver" | Out-Null; Expand-Archive $ez -DestinationPath "$wd\EdgeDriver" -Force
        [Environment]::SetEnvironmentVariable('EDGEWEBDRIVER', "$wd\EdgeDriver", 'Machine')
    } catch { Write-Warn 'Edge WebDriver не установился' }
}
if ($Wix3) {
    Write-Step 'Устанавливаю WiX Toolset 3.14 (нужен компонент Windows «.NET Framework 3.5»)'
    $wx = Join-Path $env:TEMP 'wix314.exe'
    Save-File 'https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314.exe' $wx
    Start-Process $wx -ArgumentList '/quiet' -Wait
    $wixBin = Join-Path ${env:ProgramFiles(x86)} 'WiX Toolset v3.14\bin'
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine')
    if ((Test-Path $wixBin) -and $mp -notlike "*$wixBin*") { [Environment]::SetEnvironmentVariable('Path', "$mp;$wixBin", 'Machine') }
}
if ($Ruby)      { Install-Pkg 'RubyInstallerTeam.RubyWithDevKit.3.3' }
if ($Php)       { Install-Pkg 'PHP.PHP.8.3'; Install-Pkg 'Composer.Composer' }
if ($Terraform) { Install-Pkg 'Hashicorp.Terraform' }
if ($Aws)       { Install-Pkg 'Amazon.AWSCLI' }
if ($Azure)     { Install-Pkg 'Microsoft.AzureCLI' }
if ($Chrome)    { Install-Pkg 'Google.Chrome' }
if ($Firefox)   { Install-Pkg 'Mozilla.Firefox' }
if ($Android) {
    if (-not (Get-Command java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' }
    $sdk = 'C:\Android\sdk'
    $sdkm = Join-Path $sdk 'cmdline-tools\latest\bin\sdkmanager.bat'
    if (-not (Test-Path $sdkm)) {
        Write-Step 'Устанавливаю Android SDK (command-line tools)'
        $zip = Join-Path $env:TEMP 'cmdline-tools.zip'
        Save-File 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip' $zip
        $tmp = Join-Path $env:TEMP 'android-cmdline'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive $zip -DestinationPath $tmp -Force; Remove-Item $zip
        New-Item -ItemType Directory -Force (Join-Path $sdk 'cmdline-tools') | Out-Null
        Remove-Item (Join-Path $sdk 'cmdline-tools\latest') -Recurse -Force -ErrorAction SilentlyContinue
        Move-Item (Join-Path $tmp 'cmdline-tools') (Join-Path $sdk 'cmdline-tools\latest')
        # sdkmanager требует JAVA_HOME/java в PATH текущей сессии
        $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
        'y','y','y','y','y','y','y','y' | & $sdkm "--sdk_root=$sdk" --licenses | Out-Null
        & $sdkm "--sdk_root=$sdk" 'platform-tools' 'platforms;android-34' 'build-tools;34.0.0'
        if ($LASTEXITCODE) { Write-Warn "sdkmanager вернул код $LASTEXITCODE (перезапустите оболочку, чтобы подхватился JAVA_HOME, и повторите)" }
        [Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'Machine')
        [Environment]::SetEnvironmentVariable('ANDROID_SDK_ROOT', $sdk, 'Machine')
        $mp = [Environment]::GetEnvironmentVariable('Path','Machine')
        foreach ($d in "$sdk\cmdline-tools\latest\bin", "$sdk\platform-tools") { if ($mp -notlike "*$d*") { $mp += ";$d" } }
        [Environment]::SetEnvironmentVariable('Path', $mp, 'Machine')
    }
}
if ($Ndk -and (Test-Path 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat')) {
    Write-Step 'Устанавливаю Android NDK 27.3.13750724'
    & 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat' '--sdk_root=C:\Android\sdk' 'ndk;27.3.13750724'
    if ($LASTEXITCODE) { Write-Warn "sdkmanager (ndk) вернул код $LASTEXITCODE" }
    [Environment]::SetEnvironmentVariable('ANDROID_NDK_HOME', 'C:\Android\sdk\ndk\27.3.13750724', 'Machine')
    [Environment]::SetEnvironmentVariable('ANDROID_NDK_ROOT', 'C:\Android\sdk\ndk\27.3.13750724', 'Machine')
}

function Ensure-Jdk { if (-not (Get-Command java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' } }
function Ensure-Choco {
    if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
        Write-Step 'Устанавливаю Chocolatey'
        Set-ExecutionPolicy Bypass -Scope Process -Force
        Invoke-Expression ((New-Object Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
        $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    }
}
function Disable-Svc([string[]]$Patterns) {
    foreach ($p in $Patterns) { Get-Service -Name $p -ErrorAction SilentlyContinue | ForEach-Object { Stop-Service $_ -Force -ErrorAction SilentlyContinue; Set-Service $_ -StartupType Disabled } }
}
function Get-GhAsset([string]$Repo, [string]$Pattern) {
    ((Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest").assets | Where-Object name -match $Pattern | Select-Object -First 1).browser_download_url
}

if ($Jdks)      { foreach ($v in 8,11,17,21,25) { Install-Pkg "EclipseAdoptium.Temurin.$v.JDK" } }
if ($Dotnetall) {
    Install-Pkg 'Microsoft.DotNet.SDK.8'; Install-Pkg 'Microsoft.DotNet.SDK.9'; Install-Pkg 'Microsoft.DotNet.SDK.10'; Install-Pkg 'Microsoft.DotNet.SDK.Preview'
    $dn = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
    if (Test-Path $dn) { & $dn tool install nbgv --tool-path (Join-Path $env:ProgramFiles 'dotnet-tools') }
}
if ($Kotlin)    { Ensure-Jdk; Install-Pkg 'JetBrains.Kotlin.Compiler' }
if ($Swift)     { Install-Pkg 'Swift.Toolchain' }
if ($Bazel)     { Install-Pkg 'Bazel.Bazelisk' }
if ($Haskell)   { Ensure-Choco; choco install ghc cabal haskell-stack -y --no-progress; if ($LASTEXITCODE) { Write-Warn "choco (haskell) вернул код $LASTEXITCODE" } }
if ($Julia)     { Install-Pkg 'Julialang.Julia' }
if ($R)         { Install-Pkg 'RProject.R' }
if ($Perl)      { Install-Pkg 'StrawberryPerl.StrawberryPerl' }
if ($Miniconda) { Install-Pkg 'Anaconda.Miniconda3' }
if ($Pipx)      { python -m pip install --quiet --disable-pip-version-check --no-input pipx; if ($LASTEXITCODE) { Write-Warn 'pipx не установился (перезапустите оболочку, чтобы python был в PATH)' } }
if ($Vcpkg -and -not (Test-Path 'C:\vcpkg')) {
    Write-Step 'Устанавливаю vcpkg (C:\vcpkg)'
    git clone --depth 1 https://github.com/microsoft/vcpkg C:\vcpkg
    & C:\vcpkg\bootstrap-vcpkg.bat -disableMetrics
    [Environment]::SetEnvironmentVariable('VCPKG_INSTALLATION_ROOT', 'C:\vcpkg', 'Machine')
}
if ($Ant)       { Ensure-Jdk; Install-Pkg 'Apache.Ant' }
if ($Sbt)       { Ensure-Jdk; Install-Pkg 'sbt.sbt' }
if ($Databases) {
    Install-Pkg 'PostgreSQL.PostgreSQL.17'; Install-Pkg 'Oracle.MySQL'; Install-Pkg 'MongoDB.Server'; Install-Pkg 'MongoDB.Shell'
    Disable-Svc @('postgresql*','MySQL*','MongoDB')
    Write-Step 'Службы баз данных остановлены и отключены (запуск: Set-Service ... -StartupType Manual; Start-Service ...)'
}
if ($Webservers) {
    Ensure-Choco; choco install nginx apache-httpd -y --no-progress
    if ($LASTEXITCODE) { Write-Warn "choco (веб-серверы) вернул код $LASTEXITCODE" }
    Disable-Svc @('nginx','Apache*')
}
if ($Bicep)     { Install-Pkg 'Microsoft.Bicep' }
if ($Azcopy)    { Install-Pkg 'Microsoft.Azure.AZCopy.10' }
if ($Sam)       { Install-Pkg 'Amazon.SAM-CLI'; Install-Pkg 'Amazon.SessionManagerPlugin' }
if ($Kind)      { Install-Pkg 'Kubernetes.kind'; Install-Pkg 'Kubernetes.minikube'; Install-Pkg 'Kubernetes.kustomize' }
if ($Azdevops) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command az -ErrorAction SilentlyContinue) { az extension add -n azure-devops --yes } else { Write-Warn 'az не найден — перезапустите оболочку и выполните: az extension add -n azure-devops' }
}
if ($Selenium) {
    Ensure-Jdk
    Write-Step 'Устанавливаю Selenium server (C:\selenium)'
    New-Item -ItemType Directory -Force 'C:\selenium' | Out-Null
    Save-File (Get-GhAsset 'SeleniumHQ/selenium' '^selenium-server-[0-9.]+\.jar$') 'C:\selenium\selenium-server.jar'
    [Environment]::SetEnvironmentVariable('SELENIUM_JAR_PATH', 'C:\selenium\selenium-server.jar', 'Machine')
}
if ($Pulumi)       { Install-Pkg 'Pulumi.Pulumi' }
if ($Edge)         { Install-Pkg 'Microsoft.Edge' }
if ($Imagemagick)  { Install-Pkg 'ImageMagick.ImageMagick' }
if ($Winappdriver) { Install-Pkg 'Microsoft.WinAppDriver' }
if ($Npmtools) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command npm -ErrorAction SilentlyContinue) { npm install -g --no-fund --no-audit newman lerna parcel yarn } else { Write-Warn 'npm не найден — перезапустите оболочку и повторите' }
}
if ($Fastlane) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command gem -ErrorAction SilentlyContinue) { gem install fastlane --no-document } else { Write-Warn 'gem не найден — перезапустите оболочку и выполните: gem install fastlane' }
}
if ($Androidextra -and (Test-Path 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat')) {
    Write-Step 'Android: дополнительные платформы, build-tools, CMake и эмулятор'
    & 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat' '--sdk_root=C:\Android\sdk' 'emulator' 'platforms;android-35' 'platforms;android-36' 'build-tools;35.0.0' 'build-tools;36.0.0' 'cmake;3.31.5' 'extras;google;m2repository' 'extras;android;m2repository' 'extras;google;google_play_services'
}

# ---------- третья волна: остальное из hosted-образов и инструменты сверх них ----------
if ($Nvm)        { Install-Pkg 'CoreyButler.NVMforWindows' }
if ($Pythons) {
    Install-Pkg 'astral-sh.uv'
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command uv -ErrorAction SilentlyContinue) {
        uv python install 3.10 3.11 3.12 3.13 3.14 pypy3.10 pypy3.11
        uv tool install poetry
    } else { Write-Warn 'uv не найден — перезапустите оболочку и выполните: uv python install 3.10 3.11 3.12 3.13 3.14' }
}
if ($Phpextras) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command composer -ErrorAction SilentlyContinue) { composer global require phpunit/phpunit --no-interaction } else { Write-Warn 'composer не найден (-Php) — перезапустите оболочку' }
}
if ($Codeql -and -not (Test-Path 'C:\codeql')) {
    Write-Step 'Устанавливаю CodeQL bundle (около 1 ГБ)'
    $cq = Get-GhAsset 'github/codeql-action' '^codeql-bundle-win64\.tar\.gz$'
    $tgz = Join-Path $env:TEMP 'codeql-bundle.tar.gz'; Save-File $cq $tgz
    tar -xzf $tgz -C C:\; Remove-Item $tgz
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine'); if ($mp -notlike '*C:\codeql*') { [Environment]::SetEnvironmentVariable('Path', "$mp;C:\codeql", 'Machine') }
}
if ($Pwshmodules) {
    $pwshExe = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path $pwshExe) { & $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Az,Microsoft.Graph,AWSPowerShell.NetCore -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
    try { Install-Module PSWindowsUpdate,MarkdownPS -Repository PSGallery -Scope AllUsers -Force } catch { Write-Warn 'PSWindowsUpdate/MarkdownPS не установились' }
    } else { Write-Warn 'pwsh.exe не найден (-Pwsh) — модули не установлены' }
}
if ($Security)   { foreach ($id in 'AquaSecurity.Trivy','Anchore.Grype','Anchore.Syft','Sigstore.Cosign','Hadolint.Hadolint','Gitleaks.Gitleaks') { Install-Pkg $id } }
if ($K8stools)   { foreach ($id in 'Derailed.k9s','Argoproj.ArgoCD','FluxCD.Flux','GoogleContainerTools.Skaffold') { Install-Pkg $id } }
if ($Iactools) {
    foreach ($id in 'TerraformLinters.tflint','Gruntwork.Terragrunt','Hashicorp.TerraformDocs') { Install-Pkg $id }
    if (Get-Command python -ErrorAction SilentlyContinue) { python -m pip install --quiet --disable-pip-version-check --no-input checkov } else { Write-Warn 'python не найден — checkov не установлен' }
}
if ($Golangci)   { Install-Pkg 'GolangCI.golangci-lint' }
if ($Buildcache) { Install-Pkg 'Mozilla.sccache'; Ensure-Choco; choco install ccache -y --no-progress }
if ($Webtools)   { Install-Pkg 'pnpm.pnpm'; Install-Pkg 'DenoLand.Deno'; Install-Pkg 'Oven-sh.Bun' }
if ($Zig)        { Install-Pkg 'zig.zig' }
if ($Erlang)     { Install-Pkg 'Erlang.ErlangOTP'; Ensure-Choco; choco install elixir -y --no-progress }
if ($Flutter -and -not (Test-Path 'C:\flutter')) {
    Write-Step 'Устанавливаю Flutter (C:\flutter)'
    git clone --depth 1 -b stable https://github.com/flutter/flutter.git C:\flutter
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine'); if ($mp -notlike '*C:\flutter\bin*') { [Environment]::SetEnvironmentVariable('Path', "$mp;C:\flutter\bin", 'Machine') }
    & C:\flutter\bin\flutter.bat precache
}
if ($Playwright) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command npm -ErrorAction SilentlyContinue) {
        npm install -g --no-fund --no-audit playwright
        [Environment]::SetEnvironmentVariable('PLAYWRIGHT_BROWSERS_PATH', 'C:\ms-playwright', 'Machine'); $env:PLAYWRIGHT_BROWSERS_PATH = 'C:\ms-playwright'
        playwright install chromium firefox webkit
    } else { Write-Warn 'npm не найден (-Node) — перезапустите оболочку и повторите' }
}
if ($Docs)       { foreach ($id in 'JohnMacFarlane.Pandoc','Graphviz.Graphviz','DimitriVanHeesch.Doxygen') { Install-Pkg $id } }
if ($Latex)      { Install-Pkg 'MiKTeX.MiKTeX' }
if ($Windowssdk) { Install-Pkg 'Microsoft.WindowsSDK.10.0.26100' }
if ($Vs) {
    Write-Warn 'Visual Studio Community: проверьте условия лицензии (индивидуальные разработчики, OSS, малые команды). Для Enterprise установите свою лицензию вручную.'
    Install-Pkg 'Microsoft.VisualStudio.2022.Community' '--wait --quiet --add Microsoft.VisualStudio.Workload.ManagedDesktop --add Microsoft.VisualStudio.Workload.NativeDesktop --add Microsoft.VisualStudio.Workload.NetWeb --add Microsoft.VisualStudio.Workload.Azure --includeRecommended'
}
if ($Sqltools)   { try { Install-Module SqlServer -Repository PSGallery -Scope AllUsers -Force -AllowClobber } catch { Write-Warn 'Модуль SqlServer не установился' }; foreach ($id in 'Microsoft.Sqlcmd','Microsoft.SqlPackage','Microsoft.OLEDBDriver.19') { Install-Pkg $id }; Install-Pkg 'MongoDB.Shell' }
if ($Cosmosdb)   { Install-Pkg 'Microsoft.Azure.CosmosEmulator' }
if ($Servicefabric) {
    Write-Step 'Устанавливаю Service Fabric Runtime и SDK'
    foreach ($u in @('https://aka.ms/servicefabricruntime','https://aka.ms/servicefabricsdk')) {
        $f = Join-Path $env:TEMP ([IO.Path]::GetRandomFileName() + '.msi')
        try { Save-File $u $f; Start-Process msiexec.exe -ArgumentList "/i `"$f`" /quiet /norestart" -Wait } catch { Write-Warn "Service Fabric: не удалось установить $u" }
    }
}
if ($Iedriver) {
    $wd = 'C:\SeleniumWebDrivers'; New-Item -ItemType Directory -Force "$wd\IEDriver" | Out-Null
    $iu = Get-GhAsset 'SeleniumHQ/selenium' '^IEDriverServer_Win32_[0-9.]+\.zip$'
    if ($iu) { $z = Join-Path $env:TEMP 'iedriver.zip'; Save-File $iu $z; Expand-Archive $z -DestinationPath "$wd\IEDriver" -Force; [Environment]::SetEnvironmentVariable('IEWEBDRIVER', "$wd\IEDriver", 'Machine') }
    else { Write-Warn 'IEDriverServer не найден в релизах Selenium' }
}
if ($Wsl) {
    Write-Step 'Включаю WSL (может потребоваться перезагрузка)'
    dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
    dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
    if (Get-Command wsl.exe -ErrorAction SilentlyContinue) { try { & wsl.exe --install --no-distribution *> $null } catch { Write-Warn 'wsl --install не выполнен: компоненты включены через dism, установите WSL после перезагрузки (wsl --install)' } }
    else { Write-Warn 'wsl.exe не найден (старая сборка Windows?): компоненты включены через dism, после перезагрузки выполните wsl --install или обновите Windows' }
    Write-Warn 'Для завершения установки WSL перезагрузите хост.'
}

if ($Installers) {
    Install-Pkg 'NSIS.NSIS'
    Install-Pkg 'JRSoftware.InnoSetup'
    # WiX v4+ ставится как глобальный .NET-инструмент (нужен .NET SDK)
    Install-Pkg 'Microsoft.DotNet.SDK.8'
    $dotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
    $wixDir = Join-Path $env:ProgramFiles 'WiX-CLI'
    Write-Step 'Устанавливаю WiX Toolset (wix)'
    if (Test-Path (Join-Path $wixDir 'wix.exe')) { & $dotnet tool update wix --tool-path $wixDir } else { & $dotnet tool install wix --tool-path $wixDir }
    if ($LASTEXITCODE) { Write-Warn "dotnet tool вернул код $LASTEXITCODE для wix" }
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    if ($machinePath -notlike "*$wixDir*") { [Environment]::SetEnvironmentVariable('Path', "$machinePath;$wixDir", 'Machine') }
}

try { & git lfs install --system } catch { Write-Warn 'git lfs install не выполнен (появится после перезапуска оболочки)' }
if ($script:WingetFailed.Count -gt 0) {
    Write-Warn ("Не установлено пакетов: {0} из-за ошибок winget:" -f $script:WingetFailed.Count)
    foreach ($id in $script:WingetFailed) { Write-Host "      - $id" -ForegroundColor Yellow }
    Write-Warn ('Повторите позже или установите вручную: winget install -e --source winget --id <Id>')
    Write-Step 'Завершено с ошибками. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
} else {
    Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
}
if ($script:WingetRebootNeeded) { Write-Warn 'Часть пакетов требует перезагрузки хоста для завершения установки.' }
