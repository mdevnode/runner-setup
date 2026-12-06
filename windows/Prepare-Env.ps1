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
  -Installers   создание установщиков: WiX Toolset (MSI), NSIS и Inno Setup (EXE)
.EXAMPLE   .\Prepare-Env.ps1 -Full
#>
[CmdletBinding()]
param([switch]$Full,[switch]$BuildTools,[switch]$Docker,[switch]$Node,[switch]$Go,[switch]$Java,[switch]$Dotnet,[switch]$Rust,[switch]$Cloud,[switch]$Installers,[switch]$Ruby,[switch]$Php,[switch]$Terraform,[switch]$Aws,[switch]$Azure,[switch]$Android,[switch]$Chrome,[switch]$Firefox,[switch]$Gh,[switch]$Utils,[switch]$Llvm,[switch]$Mingw,[switch]$Gradle,[switch]$Podman,[switch]$Packer,[switch]$Gcloud,[switch]$Pwsh,[switch]$Webdrivers,[switch]$Chocolatey,[switch]$Wix3,[switch]$Ndk)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
if ($Full) { $BuildTools=$Docker=$Node=$Go=$Java=$Dotnet=$Rust=$Cloud=$Installers=$Ruby=$Php=$Terraform=$Aws=$Azure=$Android=$Chrome=$Firefox=$Gh=$Utils=$Llvm=$Mingw=$Gradle=$Podman=$Packer=$Gcloud=$Pwsh=$Webdrivers=$Chocolatey=$Wix3=$Ndk=$true }

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw 'winget не найден. Установите «App Installer» из Microsoft Store (Windows 10 1809+ / Server 2025).'
}

function Install-Pkg([string]$Id, [string]$Override = '') {
    Write-Step "Устанавливаю $Id"
    $a = @('install','--id',$Id,'-e','--silent','--accept-package-agreements','--accept-source-agreements')
    if ($Override) { $a += @('--override',$Override) }
    winget @a
    # -1978335189 (0x8A15002B) / -1978335135: уже установлено или нет обновлений
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189 -and $LASTEXITCODE -ne -1978335135) {
        Write-Warn "winget вернул код $LASTEXITCODE для $Id"
    }
}

foreach ($id in 'Git.Git','GitHub.GitLFS','jqlang.jq','7zip.7zip','Kitware.CMake','Ninja-build.Ninja','Python.Python.3.12') { Install-Pkg $id }
if ($BuildTools) { Install-Pkg 'Microsoft.VisualStudio.2022.BuildTools' '--wait --quiet --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended' }
if ($Docker)     { Install-Pkg 'Docker.DockerDesktop' }
if ($Node)       { Install-Pkg 'OpenJS.NodeJS.LTS' }
if ($Go)         { Install-Pkg 'GoLang.Go' }
if ($Java)       { Install-Pkg 'EclipseAdoptium.Temurin.17.JDK'; Install-Pkg 'Apache.Maven' }
if ($Dotnet)     { Install-Pkg 'Microsoft.DotNet.SDK.8' }
if ($Rust)       { Install-Pkg 'Rustlang.Rustup' }
if ($Cloud)      { Install-Pkg 'Kubernetes.kubectl'; Install-Pkg 'Helm.Helm' }

if ($Ndk) { $Android = $true }
if ($Gh)         { Install-Pkg 'GitHub.cli' }
if ($Utils)      { Install-Pkg 'MikeFarah.yq'; Install-Pkg 'koalaman.shellcheck'; Install-Pkg 'Meta.Zstandard' }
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
        & $pwshExe -NoProfile -Command 'Set-PSRepository PSGallery -InstallationPolicy Trusted; Install-Module Pester,PSScriptAnalyzer -Scope AllUsers -Force -SkipPublisherCheck'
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
        'y','y','y','y','y','y','y','y' | & $sdkm --licenses | Out-Null
        & $sdkm 'platform-tools' 'platforms;android-34' 'build-tools;34.0.0'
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
    & 'C:\Android\sdk\cmdline-tools\latest\bin\sdkmanager.bat' 'ndk;27.3.13750724'
    if ($LASTEXITCODE) { Write-Warn "sdkmanager (ndk) вернул код $LASTEXITCODE" }
    [Environment]::SetEnvironmentVariable('ANDROID_NDK_HOME', 'C:\Android\sdk\ndk\27.3.13750724', 'Machine')
    [Environment]::SetEnvironmentVariable('ANDROID_NDK_ROOT', 'C:\Android\sdk\ndk\27.3.13750724', 'Machine')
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
Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
