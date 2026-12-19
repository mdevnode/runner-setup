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
Set-Location -Path C:\data
$exe = 'C:\act\act_runner.exe'
if (-not (Test-Path -Path .runner)) {
    if (-not $env:GITEA_INSTANCE_URL -or -not $env:GITEA_RUNNER_REGISTRATION_TOKEN) { throw (T image.need_vars 'GITEA_INSTANCE_URL' 'GITEA_RUNNER_REGISTRATION_TOKEN') }
    $name = if ($env:GITEA_RUNNER_NAME) { $env:GITEA_RUNNER_NAME } else { $env:COMPUTERNAME }
    $opt = @()
    if ($env:GITEA_RUNNER_LABELS) { $opt += @('--labels', $env:GITEA_RUNNER_LABELS) }
    if ($env:GITEA_RUNNER_EPHEMERAL -eq '1') { $opt += '--ephemeral' }
    & $exe register --no-interactive --instance $env:GITEA_INSTANCE_URL --token $env:GITEA_RUNNER_REGISTRATION_TOKEN --name $name @opt
    if ($LASTEXITCODE) { throw (T image.step_failed 'register' $LASTEXITCODE) }
}
& $exe daemon
exit $LASTEXITCODE
