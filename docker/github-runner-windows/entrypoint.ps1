# Переменные: RUNNER_URL, RUNNER_TOKEN, RUNNER_NAME, [RUNNER_LABELS], [RUNNER_GROUP], [RUNNER_EPHEMERAL=1]
# Конфигурация раннера сохраняется в C:\data, чтобы переживать перезапуск контейнера.
$ErrorActionPreference = 'Stop'
Set-Location -Path C:\actions-runner
$files = '.runner', '.credentials', '.credentials_rsaparams'
if (Test-Path -Path C:\data\.runner) {
    foreach ($f in $files) { Copy-Item -Path "C:\data\$f" -Destination . -Force }
} else {
    if (-not $env:RUNNER_URL -or -not $env:RUNNER_TOKEN) { throw 'Нужны RUNNER_URL и RUNNER_TOKEN' }
    $name = if ($env:RUNNER_NAME) { $env:RUNNER_NAME } else { $env:COMPUTERNAME }
    $a = @('--unattended', '--replace', '--url', $env:RUNNER_URL, '--name', $name)
    if ($env:RUNNER_LABELS) { $a += @('--labels', $env:RUNNER_LABELS) }
    if ($env:RUNNER_GROUP)  { $a += @('--runnergroup', $env:RUNNER_GROUP) }
    if ($env:RUNNER_EPHEMERAL -eq '1') { $a += '--ephemeral' }
    $env:ACTIONS_RUNNER_INPUT_TOKEN = $env:RUNNER_TOKEN
    & .\config.cmd @a
    if ($LASTEXITCODE) { throw "config.cmd завершился с кодом $LASTEXITCODE" }
    if ($env:RUNNER_EPHEMERAL -ne '1') { foreach ($f in $files) { Copy-Item -Path $f -Destination C:\data -Force } }
}
& .\run.cmd
exit $LASTEXITCODE
