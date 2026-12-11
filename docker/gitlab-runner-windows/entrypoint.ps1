# Переменные: CI_SERVER_URL, CI_SERVER_TOKEN (glrt-...), [RUNNER_NAME]. Конфигурация хранится в C:\data\config.toml.
$ErrorActionPreference = 'Stop'
$cfg = 'C:\data\config.toml'
$exe = 'C:\gitlab-runner\gitlab-runner.exe'
if (-not (Test-Path -Path $cfg)) {
    if (-not $env:CI_SERVER_URL -or -not $env:CI_SERVER_TOKEN) { throw 'Нужны CI_SERVER_URL и CI_SERVER_TOKEN' }
    $name = if ($env:RUNNER_NAME) { $env:RUNNER_NAME } else { $env:COMPUTERNAME }
    & $exe register --non-interactive --url $env:CI_SERVER_URL --executor shell --shell powershell --description $name --config $cfg
    if ($LASTEXITCODE) { throw 'register не удался' }
}
& $exe run --config $cfg --working-directory C:\builds
exit $LASTEXITCODE
