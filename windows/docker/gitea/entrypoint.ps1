$ErrorActionPreference = 'Stop'
Set-Location -Path C:\data
$exe = 'C:\act\act_runner.exe'
if (-not (Test-Path -Path .runner)) {
    if (-not $env:GITEA_INSTANCE_URL -or -not $env:GITEA_RUNNER_REGISTRATION_TOKEN) { throw 'Нужны GITEA_INSTANCE_URL и GITEA_RUNNER_REGISTRATION_TOKEN' }
    $name = if ($env:GITEA_RUNNER_NAME) { $env:GITEA_RUNNER_NAME } else { $env:COMPUTERNAME }
    $opt = @()
    if ($env:GITEA_RUNNER_LABELS) { $opt += @('--labels', $env:GITEA_RUNNER_LABELS) }
    if ($env:GITEA_RUNNER_EPHEMERAL -eq '1') { $opt += '--ephemeral' }
    & $exe register --no-interactive --instance $env:GITEA_INSTANCE_URL --token $env:GITEA_RUNNER_REGISTRATION_TOKEN --name $name @opt
    if ($LASTEXITCODE) { throw 'register не удался' }
}
& $exe daemon
exit $LASTEXITCODE
