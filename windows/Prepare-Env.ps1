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
  -Installers   создание установщиков: WiX Toolset (MSI), NSIS и Inno Setup (EXE)
.EXAMPLE   .\Prepare-Env.ps1 -Full
#>
[CmdletBinding()]
param([switch]$Full,[switch]$BuildTools,[switch]$Docker,[switch]$Node,[switch]$Go,[switch]$Java,[switch]$Dotnet,[switch]$Rust,[switch]$Cloud,[switch]$Installers)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
if ($Full) { $BuildTools=$Docker=$Node=$Go=$Java=$Dotnet=$Rust=$Cloud=$Installers=$true }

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

try { & if ($Installers) {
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
