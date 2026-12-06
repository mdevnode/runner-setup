<#
.SYNOPSIS  GitLab Runner на Windows как служба.
.EXAMPLE
  .\GitLab-Runner.ps1 -Action Install -Url https://gitlab.example.com -Token glrt-XXXX [-Executor shell|docker-windows]
  .\GitLab-Runner.ps1 -Action Remove
.NOTES     Токен можно передать через переменную окружения RUNNER_TOKEN.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [string]$Url = 'https://gitlab.com',
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [ValidateSet('shell','docker-windows')][string]$Executor = 'shell',
    [string]$Image = 'mcr.microsoft.com/windows/servercore:ltsc2022',
    [string]$Dir = 'C:\GitLab-Runner'
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
$exe = Join-Path $Dir 'gitlab-runner.exe'

switch ($Action) {
    'Install' {
        if (-not $Token) { throw 'Нужен -Token (или RUNNER_TOKEN)' }
        New-Item -ItemType Directory -Force $Dir | Out-Null
        if (-not (Test-Path $exe)) {
            $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
            Save-File "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-windows-$arch.exe" $exe
        }
        $reg = @('register','--non-interactive','--url',$Url,'--token',$Token,'--executor',$Executor,'--description',$Name)
        if ($Executor -eq 'shell') { $reg += @('--shell','powershell') } else { $reg += @('--docker-image',$Image) }
        Write-Step 'Регистрирую раннер'
        Push-Location $Dir
        try {
            & $exe @reg;                if ($LASTEXITCODE) { throw 'register не удался' }
            & $exe install;             if ($LASTEXITCODE) { Write-Warn 'Служба уже установлена' }
            & $exe start;               if ($LASTEXITCODE) { throw 'start не удался' }
        } finally { Pop-Location }
        Write-Step 'Готово'; & $exe status
    }
    'Remove' {
        Push-Location $Dir
        try { & $exe stop; & $exe unregister --all-runners; & $exe uninstall } finally { Pop-Location }
        Write-Step "Раннер удалён (каталог $Dir оставлен)"
    }
}
