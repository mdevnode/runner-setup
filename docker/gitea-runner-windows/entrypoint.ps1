# Переменные: GITEA_INSTANCE_URL, GITEA_RUNNER_REGISTRATION_TOKEN, [GITEA_RUNNER_NAME], [GITEA_RUNNER_LABELS] (по умолчанию windows:host),
# [GITEA_RUNNER_EPHEMERAL=1] — одно задание на регистрацию (act_runner 0.2.12+), после него контейнер завершается.
# Конфигурация хранится в C:\data\.runner.
$ErrorActionPreference = 'Stop'
Set-Location -Path C:\data
$exe = 'C:\act\act_runner.exe'
if (-not (Test-Path -Path .runner)) {
    if (-not $env:GITEA_INSTANCE_URL -or -not $env:GITEA_RUNNER_REGISTRATION_TOKEN) { throw 'Нужны GITEA_INSTANCE_URL и GITEA_RUNNER_REGISTRATION_TOKEN' }
    $name = if ($env:GITEA_RUNNER_NAME) { $env:GITEA_RUNNER_NAME } else { $env:COMPUTERNAME }
    $labels = if ($env:GITEA_RUNNER_LABELS) { $env:GITEA_RUNNER_LABELS } else { 'self-hosted:host,Windows:host,docker:host' }   # install-скрипты всегда передают полный список
    $eph = @(); if ($env:GITEA_RUNNER_EPHEMERAL -eq '1') { $eph = @('--ephemeral') }
    & $exe register --no-interactive --instance $env:GITEA_INSTANCE_URL --token $env:GITEA_RUNNER_REGISTRATION_TOKEN --name $name --labels $labels @eph
    if ($LASTEXITCODE) { throw 'register не удался' }
}
& $exe daemon
exit $LASTEXITCODE
