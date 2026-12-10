# Переменные: GITEA_INSTANCE_URL, GITEA_RUNNER_REGISTRATION_TOKEN, [GITEA_RUNNER_NAME], [GITEA_RUNNER_LABELS] (по умолчанию windows:host).
# Конфигурация хранится в C:\data\.runner.
$ErrorActionPreference = 'Stop'
Set-Location C:\data
$exe = 'C:\act\act_runner.exe'
if (-not (Test-Path .runner)) {
    if (-not $env:GITEA_INSTANCE_URL -or -not $env:GITEA_RUNNER_REGISTRATION_TOKEN) { throw 'Нужны GITEA_INSTANCE_URL и GITEA_RUNNER_REGISTRATION_TOKEN' }
    $name = if ($env:GITEA_RUNNER_NAME) { $env:GITEA_RUNNER_NAME } else { $env:COMPUTERNAME }
    $labels = if ($env:GITEA_RUNNER_LABELS) { $env:GITEA_RUNNER_LABELS } else { 'windows:host' }
    & $exe register --no-interactive --instance $env:GITEA_INSTANCE_URL --token $env:GITEA_RUNNER_REGISTRATION_TOKEN --name $name --labels $labels
    if ($LASTEXITCODE) { throw 'register не удался' }
}
& $exe daemon
exit $LASTEXITCODE
