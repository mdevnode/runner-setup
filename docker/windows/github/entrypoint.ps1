$ErrorActionPreference = 'Stop'
# Тексты — из data/lang/*.lang, скопированных в образ при сборке (C:\lang); язык — MENU_LANG из env-файла раннера.
function T {
    param([string]$Key, [Parameter(ValueFromRemainingArguments = $true)][object[]]$Values)
    $v = $null
    foreach ($l in @($env:MENU_LANG, 'ru')) {
        if (-not $l) { continue }
        $f = Join-Path -Path $(if ($env:RS_IMAGE_LANG_DIR) { $env:RS_IMAGE_LANG_DIR } else { 'C:\lang' }) -ChildPath "$l.lang"
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        foreach ($line in [System.IO.File]::ReadAllLines($f, [System.Text.Encoding]::UTF8)) { if ($line.StartsWith("$Key=")) { $v = $line.Substring($Key.Length + 1); break } }
        if ($null -ne $v) { break }
    }
    if ($null -eq $v) { $v = $Key }
    if ($null -ne $Values) { for ($i = 0; $i -lt $Values.Count; $i++) { $v = $v.Replace("{$($i + 1)}", [string]$Values[$i]) } }
    return $v
}
Set-Location -Path C:\actions-runner
$files = '.runner', '.credentials', '.credentials_rsaparams'
if (Test-Path -Path C:\data\.runner) {
    foreach ($f in $files) { Copy-Item -Path "C:\data\$f" -Destination . -Force }
} else {
    if (-not $env:RUNNER_URL -or -not $env:RUNNER_TOKEN) { throw (T image.need_vars 'RUNNER_URL' 'RUNNER_TOKEN') }
    $name = if ($env:RUNNER_NAME) { $env:RUNNER_NAME } else { $env:COMPUTERNAME }
    $a = @('--unattended', '--replace', '--url', $env:RUNNER_URL, '--name', $name)
    if ($env:RUNNER_LABELS) { $a += @('--labels', $env:RUNNER_LABELS) }
    if ($env:RUNNER_GROUP)  { $a += @('--runnergroup', $env:RUNNER_GROUP) }
    if ($env:RUNNER_EPHEMERAL -eq '1') { $a += '--ephemeral' }
    $env:ACTIONS_RUNNER_INPUT_TOKEN = $env:RUNNER_TOKEN
    & .\config.cmd @a
    if ($LASTEXITCODE) { throw (T image.step_failed 'config.cmd' $LASTEXITCODE) }
    if ($env:RUNNER_EPHEMERAL -ne '1') { foreach ($f in $files) { Copy-Item -Path $f -Destination C:\data -Force } }
}
& .\run.cmd
exit $LASTEXITCODE
