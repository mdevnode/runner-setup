# Общие функции для скриптов раннеров. Подключается через dot-sourcing: . "$PSScriptRoot\Common.ps1"
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Step([string]$Message) { Write-Host "[+] $Message" -ForegroundColor Cyan }
function Write-Warn([string]$Message) { Write-Host "[!] $Message" -ForegroundColor Yellow }

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Запустите PowerShell от имени администратора.'
    }
}

# Архитектура: x64 | arm64
function Get-RunnerArch {
    switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw "Неподдерживаемая архитектура: $env:PROCESSOR_ARCHITECTURE" }
    }
}

function Get-LatestGitHubTag([string]$Repo) {
    (Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest").tag_name.TrimStart('v')
}

function Save-File([string]$Url, [string]$Path) {
    Write-Step "Скачиваю $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
}
