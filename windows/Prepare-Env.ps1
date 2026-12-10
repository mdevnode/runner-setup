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
    Write-Step (L "Устанавливаю $Id" "Installing $Id")
    [void](Invoke-WingetInstall $Id $Override)
}

$Base = $true
Start-Plan $PSCommandPath
if (Section 'Base' (L 'Базовый набор' 'Base set')) { foreach ($id in 'Git.Git','GitHub.GitLFS','jqlang.jq','7zip.7zip','Kitware.CMake','Ninja-build.Ninja','Python.Python.3.12') { Install-Pkg $id }
    if (Get-Command git -ErrorAction SilentlyContinue) { Invoke-Cmd git lfs install --system } else { Write-Warn 'git lfs install не выполнен: git появится в PATH после перезапуска оболочки' }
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
if (Section 'Node' 'Node.js LTS')       { Install-Pkg 'OpenJS.NodeJS.LTS' }
if (Section 'Go' 'Go')         { Install-Pkg 'GoLang.Go' }
if (Section 'Java' 'Temurin JDK 17 + Maven')       { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK'; Install-Pkg 'Apache.Maven' }
if (Section 'Dotnet' '.NET SDK 8')     { Install-Pkg 'Microsoft.DotNet.SDK.8'; Install-Pkg 'Microsoft.DotNet.Framework.DeveloperPack_4' }
if (Section 'Rust' 'Rust (rustup)') {
    Install-Pkg 'Rustlang.Rustup'
    $rustup = Join-Path $env:USERPROFILE '.cargo\bin\rustup.exe'
    if (Test-Path $rustup) { Invoke-Cmd $rustup default stable; Invoke-Cmd $rustup component add clippy rustfmt }
    else { Write-Warn 'rustup не найден — после перезапуска оболочки: rustup default stable; rustup component add clippy rustfmt' }
}
if (Section 'Cloud' 'kubectl, Helm')      { Install-Pkg 'Kubernetes.kubectl'; Install-Pkg 'Helm.Helm' }


if (Section 'Gh' 'GitHub CLI')         { Install-Pkg 'GitHub.cli' }
if (Section 'Utils' 'yq, shellcheck, zstd, aria2, OpenSSL, SWIG, NuGet')      { Install-Pkg 'MikeFarah.yq'; Install-Pkg 'koalaman.shellcheck'; Install-Pkg 'Meta.Zstandard'; Install-Pkg 'aria2.aria2'; Install-Pkg 'ShiningLight.OpenSSL.Light'; Install-Pkg 'SWIG.SWIG'; Install-Pkg 'Microsoft.NuGet' }
if (Section 'Llvm' 'LLVM / Clang')       { Install-Pkg 'LLVM.LLVM' }
if (Section 'Gradle' 'Gradle') {
    if (-not (Get-Command java -ErrorAction SilentlyContinue) -and -not $Java) { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK' }
    Install-Pkg 'Gradle.Gradle'
}
if (Section 'Podman' 'Podman')     { Install-Pkg 'RedHat.Podman' }
if (Section 'Packer' 'Packer')     { Install-Pkg 'Hashicorp.Packer' }
if (Section 'Gcloud' 'Google Cloud SDK')     { Install-Pkg 'Google.CloudSDK' }
if (Section 'Mingw' 'MSYS2 + MinGW (gcc, gdb, make)') {
    Install-Pkg 'MSYS2.MSYS2'
    $bash = 'C:\msys64\usr\bin\bash.exe'
    if (Test-Path $bash) { Invoke-Cmd $bash -lc 'pacman -S --noconfirm --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-gdb make' }
    else { Write-Warn 'MSYS2 не найден в C:\msys64 — установите gcc вручную' }
}
if (Section 'Chocolatey' 'Chocolatey' -Present ([bool](Get-Command choco -ErrorAction SilentlyContinue))) {
    Write-Step 'Устанавливаю Chocolatey'
    Set-ExecutionPolicy Bypass -Scope Process -Force
    Invoke-Expression ((New-Object Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
}
if (Section 'Pwsh' 'PowerShell 7 + Pester, PSScriptAnalyzer') {
    Install-Pkg 'Microsoft.PowerShell'
    $pwshExe = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path $pwshExe) {
        Invoke-Cmd $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Pester,PSScriptAnalyzer -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
    } else { Write-Warn 'pwsh.exe не найден — перезапустите оболочку и поставьте модули Pester и PSScriptAnalyzer вручную' }
}
if (Section 'Webdrivers' 'ChromeDriver, Geckodriver, EdgeDriver') {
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
if (Section 'Wix3' 'WiX Toolset 3.14') {
    Write-Step 'Устанавливаю WiX Toolset 3.14 (нужен компонент Windows «.NET Framework 3.5»)'
    $wx = Join-Path $env:TEMP 'wix314.exe'
    Save-File 'https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314.exe' $wx
    Invoke-Installer $wx '/quiet'
    $wixBin = Join-Path ${env:ProgramFiles(x86)} 'WiX Toolset v3.14\bin'
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine')
    if ((Test-Path $wixBin) -and $mp -notlike "*$wixBin*") { [Environment]::SetEnvironmentVariable('Path', "$mp;$wixBin", 'Machine') }
}
if (Section 'Ruby' 'Ruby + DevKit')      { Install-Pkg 'RubyInstallerTeam.RubyWithDevKit.3.3' }
if (Section 'Php' 'PHP 8.3 + Composer')       { Install-Pkg 'PHP.PHP.8.3'; Install-Pkg 'Composer.Composer' }
if (Section 'Terraform' 'Terraform') { Install-Pkg 'Hashicorp.Terraform' }
if (Section 'Aws' 'AWS CLI')       { Install-Pkg 'Amazon.AWSCLI' }
if (Section 'Azure' 'Azure CLI')     { Install-Pkg 'Microsoft.AzureCLI' }
if (Section 'Chrome' 'Google Chrome')    { Install-Pkg 'Google.Chrome' }
if (Section 'Firefox' 'Mozilla Firefox')   { Install-Pkg 'Mozilla.Firefox' }
if (Section 'Android' 'Android SDK') {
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
        Invoke-Cmd $sdkm "--sdk_root=$sdk" 'platform-tools' 'platforms;android-34' 'build-tools;34.0.0'
        if ($LASTEXITCODE) { Write-Warn "sdkmanager вернул код $LASTEXITCODE (перезапустите оболочку, чтобы подхватился JAVA_HOME, и повторите)" }
        [Environment]::SetEnvironmentVariable('ANDROID_HOME', $sdk, 'Machine')
        [Environment]::SetEnvironmentVariable('ANDROID_SDK_ROOT', $sdk, 'Machine')
        $mp = [Environment]::GetEnvironmentVariable('Path','Machine')
        foreach ($d in "$sdk\cmdline-tools\latest\bin", "$sdk\platform-tools") { if ($mp -notlike "*$d*") { $mp += ";$d" } }
        [Environment]::SetEnvironmentVariable('Path', $mp, 'Machine')
    }
}
if (Section 'Ndk' 'Android NDK 27.3.13750724' -Skip (-not (Test-Path 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat'))) {
    Write-Step 'Устанавливаю Android NDK 27.3.13750724'
    Invoke-Cmd 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat' '--sdk_root=C:\Android\sdk' 'ndk;27.3.13750724'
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

if (Section 'Jdks' 'Temurin JDK 8, 11, 17, 21, 25')      { foreach ($v in 8,11,17,21,25) { Install-Pkg "EclipseAdoptium.Temurin.$v.JDK" } }
if (Section 'Dotnetall' '.NET SDK 8, 9, 10, preview') {
    Install-Pkg 'Microsoft.DotNet.SDK.8'; Install-Pkg 'Microsoft.DotNet.SDK.9'; Install-Pkg 'Microsoft.DotNet.SDK.10'; Install-Pkg 'Microsoft.DotNet.SDK.Preview'
    $dn = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
    if (Test-Path $dn) { Invoke-Cmd $dn tool install nbgv --tool-path (Join-Path $env:ProgramFiles 'dotnet-tools') }
}
if (Section 'Kotlin' 'Kotlin')    { Ensure-Jdk; Install-Pkg 'JetBrains.Kotlin.Compiler' }
if (Section 'Swift' 'Swift')     { Install-Pkg 'Swift.Toolchain' }
if (Section 'Bazel' 'Bazelisk')     { Install-Pkg 'Bazel.Bazelisk' }
if (Section 'Haskell' 'Haskell (GHC, Cabal, Stack)')   { Ensure-Choco; Invoke-Cmd choco install ghc cabal haskell-stack -y --no-progress }
if (Section 'Julia' 'Julia')     { Install-Pkg 'Julialang.Julia' }
if (Section 'R' 'R')         { Install-Pkg 'RProject.R' }
if (Section 'Perl' 'Strawberry Perl')      { Install-Pkg 'StrawberryPerl.StrawberryPerl' }
if (Section 'Miniconda' 'Miniconda') { Install-Pkg 'Anaconda.Miniconda3' }
if (Section 'Pipx' 'pipx')      { Invoke-Cmd python -m pip install --disable-pip-version-check --no-input pipx; if ($LASTEXITCODE) { Write-Warn 'pipx не установился (перезапустите оболочку, чтобы python был в PATH)' } }
if (Section 'Vcpkg' 'vcpkg (C:\vcpkg)' -Present (Test-Path 'C:\vcpkg')) {
    Write-Step 'Устанавливаю vcpkg (C:\vcpkg)'
    Invoke-Cmd git clone --depth 1 https://github.com/microsoft/vcpkg 'C:\vcpkg'
    Invoke-Cmd 'C:\vcpkg\bootstrap-vcpkg.bat' -disableMetrics
    [Environment]::SetEnvironmentVariable('VCPKG_INSTALLATION_ROOT', 'C:\vcpkg', 'Machine')
}
if (Section 'Ant' 'Apache Ant')       { Ensure-Jdk; Install-Pkg 'Apache.Ant' }
if (Section 'Sbt' 'sbt')       { Ensure-Jdk; Install-Pkg 'sbt.sbt' }
if (Section 'Databases' 'PostgreSQL, MySQL, MongoDB') {
    Install-Pkg 'PostgreSQL.PostgreSQL.17'; Install-Pkg 'Oracle.MySQL'; Install-Pkg 'MongoDB.Server'; Install-Pkg 'MongoDB.Shell'
    Disable-Svc @('postgresql*','MySQL*','MongoDB')
    Write-Step 'Службы баз данных остановлены и отключены (запуск: Set-Service ... -StartupType Manual; Start-Service ...)'
}
if (Section 'Webservers' 'nginx, Apache') {
    Ensure-Choco; Invoke-Cmd choco install nginx apache-httpd -y --no-progress
    Disable-Svc @('nginx','Apache*')
}
if (Section 'Bicep' 'Bicep')     { Install-Pkg 'Microsoft.Bicep' }
if (Section 'Azcopy' 'AzCopy')    { Install-Pkg 'Microsoft.Azure.AZCopy.10' }
if (Section 'Sam' 'AWS SAM CLI + Session Manager')       { Install-Pkg 'Amazon.SAM-CLI'; Install-Pkg 'Amazon.SessionManagerPlugin' }
if (Section 'Kind' 'kind, minikube, kustomize')      { Install-Pkg 'Kubernetes.kind'; Install-Pkg 'Kubernetes.minikube'; Install-Pkg 'Kubernetes.kustomize' }
if (Section 'Azdevops' 'Azure DevOps CLI') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command az -ErrorAction SilentlyContinue) { Invoke-Cmd az extension add -n azure-devops --yes } else { Write-Warn 'az не найден — перезапустите оболочку и выполните: az extension add -n azure-devops' }
}
if (Section 'Selenium' 'Selenium server') {
    Ensure-Jdk
    Write-Step 'Устанавливаю Selenium server (C:\selenium)'
    New-Item -ItemType Directory -Force 'C:\selenium' | Out-Null
    Save-File (Get-GhAsset 'SeleniumHQ/selenium' '^selenium-server-[0-9.]+\.jar$') 'C:\selenium\selenium-server.jar'
    [Environment]::SetEnvironmentVariable('SELENIUM_JAR_PATH', 'C:\selenium\selenium-server.jar', 'Machine')
}
if (Section 'Pulumi' 'Pulumi')       { Install-Pkg 'Pulumi.Pulumi' }
if (Section 'Edge' 'Microsoft Edge')         { Install-Pkg 'Microsoft.Edge' }
if (Section 'Imagemagick' 'ImageMagick')  { Install-Pkg 'ImageMagick.ImageMagick' }
if (Section 'Winappdriver' 'WinAppDriver') { Install-Pkg 'Microsoft.WinAppDriver' }
if (Section 'Npmtools' 'newman, lerna, parcel, yarn') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command npm -ErrorAction SilentlyContinue) { Invoke-Cmd npm install -g --no-fund --no-audit newman lerna parcel yarn } else { Write-Warn 'npm не найден — перезапустите оболочку и повторите' }
}
if (Section 'Fastlane' 'fastlane') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command gem -ErrorAction SilentlyContinue) { Invoke-Cmd gem install fastlane --no-document } else { Write-Warn 'gem не найден — перезапустите оболочку и выполните: gem install fastlane' }
}
if (Section 'Androidextra' 'Android: emulator, API 35/36, CMake' -Skip (-not (Test-Path 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat'))) {
    Write-Step 'Android: дополнительные платформы, build-tools, CMake и эмулятор'
    Invoke-Cmd 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat' '--sdk_root=C:\Android\sdk' 'emulator' 'platforms;android-35' 'platforms;android-36' 'build-tools;35.0.0' 'build-tools;36.0.0' 'cmake;3.31.5' 'extras;google;m2repository' 'extras;android;m2repository' 'extras;google;google_play_services'
}

# ---------- третья волна: остальное из hosted-образов и инструменты сверх них ----------
if (Section 'Nvm' 'NVM for Windows')        { Install-Pkg 'CoreyButler.NVMforWindows' }
if (Section 'Pythons' 'uv, Python 3.10-3.14, PyPy, Poetry') {
    Install-Pkg 'astral-sh.uv'
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command uv -ErrorAction SilentlyContinue) {
        Invoke-Cmd uv python install 3.10 3.11 3.12 3.13 3.14 pypy3.10 pypy3.11
        Invoke-Cmd uv tool install poetry
    } else { Write-Warn 'uv не найден — перезапустите оболочку и выполните: uv python install 3.10 3.11 3.12 3.13 3.14' }
}
if (Section 'Phpextras' 'PHPUnit') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command composer -ErrorAction SilentlyContinue) { Invoke-Cmd composer global require phpunit/phpunit --no-interaction } else { Write-Warn 'composer не найден (-Php) — перезапустите оболочку' }
}
if (Section 'Codeql' 'CodeQL bundle' -Present (Test-Path 'C:\codeql')) {
    Write-Step 'Устанавливаю CodeQL bundle (около 1 ГБ)'
    $cq = Get-GhAsset 'github/codeql-action' '^codeql-bundle-win64\.tar\.gz$'
    $tgz = Join-Path $env:TEMP 'codeql-bundle.tar.gz'; Save-File $cq $tgz
    Invoke-Cmd tar -xzf $tgz -C 'C:\'; Remove-Item $tgz
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine'); if ($mp -notlike '*C:\codeql*') { [Environment]::SetEnvironmentVariable('Path', "$mp;C:\codeql", 'Machine') }
}
if (Section 'Pwshmodules' 'Az, Microsoft.Graph, AWS modules') {
    $pwshExe = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path $pwshExe) { Invoke-Cmd $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Az,Microsoft.Graph,AWSPowerShell.NetCore -Repository PSGallery -Scope AllUsers -Force -SkipPublisherCheck'
    try { Install-Module PSWindowsUpdate,MarkdownPS -Repository PSGallery -Scope AllUsers -Force } catch { Write-Warn 'PSWindowsUpdate/MarkdownPS не установились' }
    } else { Write-Warn 'pwsh.exe не найден (-Pwsh) — модули не установлены' }
}
if (Section 'Security' 'trivy, grype, syft, cosign, hadolint, gitleaks')   { foreach ($id in 'AquaSecurity.Trivy','Anchore.Grype','Anchore.Syft','Sigstore.Cosign','Hadolint.Hadolint','Gitleaks.Gitleaks') { Install-Pkg $id } }
if (Section 'K8stools' 'k9s, argocd, flux, skaffold')   { foreach ($id in 'Derailed.k9s','Argoproj.ArgoCD','FluxCD.Flux','GoogleContainerTools.Skaffold') { Install-Pkg $id } }
if (Section 'Iactools' 'tflint, terragrunt, terraform-docs, checkov') {
    foreach ($id in 'TerraformLinters.tflint','Gruntwork.Terragrunt','Hashicorp.TerraformDocs') { Install-Pkg $id }
    if (Get-Command python -ErrorAction SilentlyContinue) { Invoke-Cmd python -m pip install --disable-pip-version-check --no-input checkov } else { Write-Warn 'python не найден — checkov не установлен' }
}
if (Section 'Golangci' 'golangci-lint')   { Install-Pkg 'GolangCI.golangci-lint' }
if (Section 'Buildcache' 'sccache, ccache') { Install-Pkg 'Mozilla.sccache'; Ensure-Choco; Invoke-Cmd choco install ccache -y --no-progress }
if (Section 'Webtools' 'pnpm, Deno, Bun')   { Install-Pkg 'pnpm.pnpm'; Install-Pkg 'DenoLand.Deno'; Install-Pkg 'Oven-sh.Bun' }
if (Section 'Zig' 'Zig')        { Install-Pkg 'zig.zig' }
if (Section 'Erlang' 'Erlang + Elixir')     { Install-Pkg 'Erlang.ErlangOTP'; Ensure-Choco; Invoke-Cmd choco install elixir -y --no-progress }
if (Section 'Flutter' 'Flutter (C:\flutter)' -Present (Test-Path 'C:\flutter')) {
    Write-Step 'Устанавливаю Flutter (C:\flutter)'
    Invoke-Cmd git clone --depth 1 -b stable https://github.com/flutter/flutter.git 'C:\flutter'
    $mp = [Environment]::GetEnvironmentVariable('Path','Machine'); if ($mp -notlike '*C:\flutter\bin*') { [Environment]::SetEnvironmentVariable('Path', "$mp;C:\flutter\bin", 'Machine') }
    Invoke-Cmd 'C:\flutter\bin\flutter.bat' precache
}
if (Section 'Playwright' 'Playwright + browsers') {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (Get-Command npm -ErrorAction SilentlyContinue) {
        Invoke-Cmd npm install -g --no-fund --no-audit playwright
        [Environment]::SetEnvironmentVariable('PLAYWRIGHT_BROWSERS_PATH', 'C:\ms-playwright', 'Machine'); $env:PLAYWRIGHT_BROWSERS_PATH = 'C:\ms-playwright'
        Invoke-Cmd playwright install chromium firefox webkit
    } else { Write-Warn 'npm не найден (-Node) — перезапустите оболочку и повторите' }
}
if (Section 'Docs' 'pandoc, graphviz, doxygen')       { foreach ($id in 'JohnMacFarlane.Pandoc','Graphviz.Graphviz','DimitriVanHeesch.Doxygen') { Install-Pkg $id } }
if (Section 'Latex' 'MiKTeX')      { Install-Pkg 'MiKTeX.MiKTeX' }
if (Section 'Windowssdk' 'Windows SDK 10.0.26100') { Install-Pkg 'Microsoft.WindowsSDK.10.0.26100' }
if (Section 'Vs' 'Visual Studio 2022 Community') {
    Write-Warn 'Visual Studio Community: проверьте условия лицензии (индивидуальные разработчики, OSS, малые команды). Для Enterprise установите свою лицензию вручную.'
    Install-Pkg 'Microsoft.VisualStudio.2022.Community' '--wait --quiet --add Microsoft.VisualStudio.Workload.ManagedDesktop --add Microsoft.VisualStudio.Workload.NativeDesktop --add Microsoft.VisualStudio.Workload.NetWeb --add Microsoft.VisualStudio.Workload.Azure --includeRecommended'
}
if (Section 'Sqltools' 'SQL tools (sqlcmd, SqlPackage, SqlServer)')   { try { Install-Module SqlServer -Repository PSGallery -Scope AllUsers -Force -AllowClobber } catch { Write-Warn 'Модуль SqlServer не установился' }; foreach ($id in 'Microsoft.Sqlcmd','Microsoft.SqlPackage','Microsoft.OLEDBDriver.19') { Install-Pkg $id }; Install-Pkg 'MongoDB.Shell' }
if (Section 'Cosmosdb' 'Cosmos DB Emulator')   { Install-Pkg 'Microsoft.Azure.CosmosEmulator' }
if (Section 'Servicefabric' 'Service Fabric Runtime + SDK') {
    Write-Step 'Устанавливаю Service Fabric Runtime и SDK'
    foreach ($u in @('https://aka.ms/servicefabricruntime','https://aka.ms/servicefabricsdk')) {
        $f = Join-Path $env:TEMP ([IO.Path]::GetRandomFileName() + '.msi')
        try { Save-File $u $f; Invoke-Installer 'msiexec.exe' "/i `"$f`" /quiet /norestart" } catch { Write-Warn "Service Fabric: не удалось установить $u" }
    }
}
if (Section 'Iedriver' 'IEDriverServer') {
    $wd = 'C:\SeleniumWebDrivers'; New-Item -ItemType Directory -Force "$wd\IEDriver" | Out-Null
    $iu = Get-GhAsset 'SeleniumHQ/selenium' '^IEDriverServer_Win32_[0-9.]+\.zip$'
    if ($iu) { $z = Join-Path $env:TEMP 'iedriver.zip'; Save-File $iu $z; Expand-Archive $z -DestinationPath "$wd\IEDriver" -Force; [Environment]::SetEnvironmentVariable('IEWEBDRIVER', "$wd\IEDriver", 'Machine') }
    else { Write-Warn 'IEDriverServer не найден в релизах Selenium' }
}
if (Section 'Wsl' 'WSL') {
    Write-Step 'Включаю WSL (может потребоваться перезагрузка)'
    Invoke-Cmd dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
    Invoke-Cmd dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
    if (Get-Command wsl.exe -ErrorAction SilentlyContinue) { try { Invoke-Cmd wsl.exe --install --no-distribution } catch { Write-Warn 'wsl --install не выполнен: компоненты включены через dism, установите WSL после перезагрузки (wsl --install)' } }
    else { Write-Warn 'wsl.exe не найден (старая сборка Windows?): компоненты включены через dism, после перезагрузки выполните wsl --install или обновите Windows' }
    Write-Warn 'Для завершения установки WSL перезагрузите хост.'
}

if (Section 'Installers' 'NSIS, Inno Setup, WiX (MSI/EXE)') {
    Install-Pkg 'NSIS.NSIS'
    Install-Pkg 'JRSoftware.InnoSetup'
    # WiX v4+ ставится как глобальный .NET-инструмент (нужен .NET SDK)
    Install-Pkg 'Microsoft.DotNet.SDK.8'
    $dotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
    $wixDir = Join-Path $env:ProgramFiles 'WiX-CLI'
    Write-Step 'Устанавливаю WiX Toolset (wix)'
    if (Test-Path (Join-Path $wixDir 'wix.exe')) { Invoke-Cmd $dotnet tool update wix --tool-path $wixDir } else { Invoke-Cmd $dotnet tool install wix --tool-path $wixDir }
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    if ($machinePath -notlike "*$wixDir*") { [Environment]::SetEnvironmentVariable('Path', "$machinePath;$wixDir", 'Machine') }
}

Write-Summary
if ($script:WingetFailed.Count -gt 0) {
    Write-Warn ("Не установлено пакетов: {0} из-за ошибок winget:" -f $script:WingetFailed.Count)
    foreach ($id in $script:WingetFailed) { Write-Host "      - $id" -ForegroundColor Yellow }
    Write-Warn ('Повторите позже или установите вручную: winget install -e --source winget --id <Id>')
    Write-Step 'Завершено с ошибками. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
} else {
    Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
}
if ($script:WingetRebootNeeded) { Write-Warn 'Часть пакетов требует перезагрузки хоста для завершения установки.' }
