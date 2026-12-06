<#
.SYNOPSIS  GitHub Actions self-hosted runner на Windows как служба.
.EXAMPLE
  .\GitHub-Runner.ps1 -Action Install -Url https://github.com/OWNER/REPO -Token TOKEN -Labels build,win
  .\GitHub-Runner.ps1 -Action Remove -Token REMOVE_TOKEN
.NOTES     Токен можно передать через переменную окружения RUNNER_TOKEN.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [string]$Url,
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = '',
    [string]$Group = '',
    [string]$Dir = 'C:\actions-runner',
    [switch]$Ephemeral
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
if (-not $Token) { throw 'Нужен -Token (или RUNNER_TOKEN)' }

switch ($Action) {
    'Install' {
        if (-not $Url) { throw 'Нужен -Url' }
        New-Item -ItemType Directory -Force $Dir | Out-Null
        if (-not (Test-Path "$Dir\config.cmd")) {
            $ver = Get-LatestGitHubTag 'actions/runner'
            $zip = Join-Path $env:TEMP "actions-runner-$ver.zip"
            Save-File "https://github.com/actions/runner/releases/download/v$ver/actions-runner-win-$(Get-RunnerArch)-$ver.zip" $zip
            Expand-Archive $zip -DestinationPath $Dir -Force
            Remove-Item $zip
        }
        $cfg = @('--unattended','--replace','--url',$Url,'--token',$Token,'--name',$Name,'--runasservice')
        if ($Labels)    { $cfg += @('--labels',$Labels) }
        if ($Group)     { $cfg += @('--runnergroup',$Group) }
        if ($Ephemeral) { $cfg += '--ephemeral' }
        Write-Step 'Регистрирую раннер и устанавливаю службу'
        Push-Location $Dir
        try { & .\config.cmd @cfg; if ($LASTEXITCODE) { throw "config.cmd завершился с кодом $LASTEXITCODE" } }
        finally { Pop-Location }
        Write-Step 'Готово'
        Get-Service "actions.runner.*" | Format-Table Name, Status
    }
    'Remove' {
        Push-Location $Dir
        try { & .\config.cmd remove --token $Token } finally { Pop-Location }
        Write-Step "Раннер удалён (каталог $Dir оставлен)"
    }
}
