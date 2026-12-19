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
$cfg = 'C:\data\config.toml'
$exe = 'C:\gitlab-runner\gitlab-runner.exe'
if (-not (Test-Path -Path $cfg)) {
    if (-not $env:CI_SERVER_URL -or -not $env:CI_SERVER_TOKEN) { throw (T image.need_vars 'CI_SERVER_URL' 'CI_SERVER_TOKEN') }
    $name = if ($env:RUNNER_NAME) { $env:RUNNER_NAME } else { $env:COMPUTERNAME }
    $tags = @(); if ($env:RUNNER_TAGS -and -not $env:CI_SERVER_TOKEN.StartsWith('glrt-')) { $tags = @('--tag-list', $env:RUNNER_TAGS, '--run-untagged') }
    & $exe register --non-interactive --url $env:CI_SERVER_URL --executor shell --shell powershell --description $name --config $cfg @tags
    if ($LASTEXITCODE) { throw (T image.step_failed 'register' $LASTEXITCODE) }
}
& $exe run --config $cfg --working-directory C:\builds
exit $LASTEXITCODE
