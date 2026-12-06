<#
.SYNOPSIS  Gitea / Forgejo Actions runner (act_runner) на Windows. Запускается задачей планировщика при старте системы.
.EXAMPLE
  .\Gitea-Runner.ps1 -Action Install -Url https://gitea.example.com -Token TOKEN [-Labels "windows:host"]
  .\Gitea-Runner.ps1 -Action Remove
.NOTES     Токен можно передать через переменную окружения RUNNER_TOKEN.
           Docker-метки на Windows обычно недоступны, поэтому по умолчанию метка windows:host.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [string]$Url,
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = 'windows:host',
    [string]$Dir = 'C:\act_runner'
)
. "$PSScriptRoot\Common.ps1"
Assert-Admin
$exe = Join-Path $Dir 'act_runner.exe'; $task = 'act_runner'

switch ($Action) {
    'Install' {
        if (-not $Url -or -not $Token) { throw 'Нужны -Url и -Token' }
        New-Item -ItemType Directory -Force $Dir | Out-Null
        if (-not (Test-Path $exe)) {
            $ver  = (Invoke-RestMethod 'https://gitea.com/api/v1/repos/gitea/act_runner/releases/latest').tag_name.TrimStart('v')
            $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
            Save-File "https://dl.gitea.com/act_runner/$ver/act_runner-$ver-windows-$arch.exe" $exe
        }
        Push-Location $Dir
        try {
            & $exe generate-config | Out-File -Encoding utf8 config.yaml
            & $exe register --no-interactive --instance $Url --token $Token --name $Name --labels $Labels --config config.yaml
            if ($LASTEXITCODE) { throw 'register не удался' }
        } finally { Pop-Location }
        $act = New-ScheduledTaskAction -Execute $exe -Argument 'daemon --config config.yaml' -WorkingDirectory $Dir
        $trg = New-ScheduledTaskTrigger -AtStartup
        $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $set = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
               -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable
        Register-ScheduledTask -TaskName $task -Action $act -Trigger $trg -Principal $prn -Settings $set -Force | Out-Null
        Start-ScheduledTask -TaskName $task
        Write-Step 'Готово: задача планировщика act_runner запущена'
    }
    'Remove' {
        Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        Write-Step "Задача удалена. Удалите раннер в веб-интерфейсе Gitea; данные: $Dir"
    }
}
