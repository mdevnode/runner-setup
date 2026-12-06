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
  -Installers   создание установщиков: WiX Toolset (MSI), NSIS и Inno Setup (EXE)
.EXAMPLE   .\Prepare-Env.ps1 -Full
#>
[CmdletBinding()]
param([switch]$Full,[switch]$BuildTools,[switch]$Docker,[switch]$Node,[switch]$Go,[switch]$Java,[switch]$Dotnet,[switch]$Rust,[switch]$Cloud,[switch]$Installers,[switch]$Ruby,[switch]$Php,[switch]$Terraform,[switch]$Aws,[switch]$Azure,[switch]$Android,[switch]$Chrome,[switch]$Firefox)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
if ($Full) { $BuildTools=$Docker=$Node=$Go=$Java=$Dotnet=$Rust=$Cloud=$Installers=$Ruby=$Php=$Terraform=$Aws=$Azure=$Android=$Chrome=$Firefox=$true }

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

try { & if ($Ruby)      { Install-Pkg 'RubyInstallerTeam.RubyWithDevKit.3.3' }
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

git lfs install --system } catch { Write-Warn 'git lfs install не выполнен (появится после перезапуска оболочки)' }
Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH (и перезагрузите хост, если ставились Build Tools или Docker).'
