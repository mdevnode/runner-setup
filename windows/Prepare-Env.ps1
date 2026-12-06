<#
.SYNOPSIS  Подготовка Windows-хоста к работе раннера: Git, jq и (опционально) Docker через winget.
.EXAMPLE   .\Prepare-Env.ps1 -Docker
#>
[CmdletBinding()]
param([switch]$Docker)
. "$PSScriptRoot\Common.ps1"
Assert-Admin

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw 'winget не найден. Установите «App Installer» из Microsoft Store или используйте Windows Server 2025 / Windows 10 1809+.'
}

function Install-Pkg([string]$Id) {
    Write-Step "Устанавливаю $Id"
    winget install --id $Id -e --silent --accept-package-agreements --accept-source-agreements
    # 0x8A150061 = пакет уже установлен
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) { Write-Warn "winget вернул код $LASTEXITCODE для $Id" }
}

Install-Pkg 'Git.Git'
Install-Pkg 'jqlang.jq'
if ($Docker) { Install-Pkg 'Docker.DockerDesktop' }
Write-Step 'Готово. Перезапустите оболочку, чтобы обновился PATH.'
