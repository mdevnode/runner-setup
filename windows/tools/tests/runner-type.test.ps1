$ErrorActionPreference = 'Stop'
$tmp = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath "rs-rtype-$PID"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
foreach ($v in 'ProgramData', 'TEMP', 'USERPROFILE', 'SystemDrive') { if (-not [Environment]::GetEnvironmentVariable($v)) { [Environment]::SetEnvironmentVariable($v, $tmp) } }
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Common.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
$src = Get-Content -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..\..\menu.ps1') -Raw
$m = [regex]::Match($src, '(?ms)^function Test-RegRepoRow.*?^}')
. ([scriptblock]::Create($m.Value))
function Get-Rows {
    $out = ''
    foreach ($i in 0..5) { if (Test-RegRepoRow $i) { $out += [string]$i } }
    return $out
}
foreach ($l in 'ru', 'en') {
    $env:MENU_LANG = $l
    $o = (Get-RunnerTypeOptions).Split('/')
    Test-Eq -Name "${l}: три значения переключателя" -Got $o.Count -Want '3'
    Test-Eq -Name "${l}: по подписи — ключ" -Got (($o | ForEach-Object -Process { Get-RunnerTypeKey -Label $_ }) -join '/') -Want 'persistent/once/auto'
    Test-Eq -Name "${l}: подпись по ключу" -Got (Get-RunnerTypeLabel -Type 'once') -Want $o[1]
}
$env:MENU_LANG = 'ru'
Test-Eq -Name 'неизвестное значение — постоянный' -Got (Get-RunnerTypeKey -Label 'xyz') -Want 'persistent'
Test-Eq -Name 'строка токена по типу' -Got (((@('persistent', 'once', 'auto') | ForEach-Object -Process { Get-RunnerTypeToken -Type $_ })) -join '/') -Want 'runner/runner/pat'
Test-Eq -Name 'организация: всегда PAT' -Got (Get-RunnerTypeToken -Type 'persistent' -Kind 'org') -Want 'pat'
$script:Fields = New-Object -TypeName System.Collections.Generic.List[object]
$script:Fields.Add([pscustomobject]@{ Value = '' })
$script:RegLin = $false
$cases = @(
    @('1', 'repo', 'persistent', '013', 'GitHub, постоянный: токен раннера'),
    @('1', 'repo', 'auto', '014', 'GitHub, одноразовый авто: PAT'),
    @('1', 'org', 'once', '014', 'GitHub, организация: PAT, группа — на экране ссылки'),
    @('3', 'org', 'persistent', '014', 'Gitea, организация: PAT, группы нет'),
    @('3', 'repo', 'once', '013', 'Gitea: токен раннера')
)
foreach ($c in $cases) {
    $script:RegSys = $c[0]; $script:RegOrg = ($c[1] -eq 'org'); $script:RegRepo = @{ Kind = $c[1] }
    $script:Fields[0].Value = Get-RunnerTypeLabel -Type $c[2]
    Test-Eq -Name $c[4] -Got (Get-Rows) -Want $c[3]
}
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
exit $script:Fail
