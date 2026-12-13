# Проверка без сети и без прав администратора: метки и теги раннера (windows\Labels.ps1 по правилам data\labels.tsv).
# Случаи — в tools\tests\labels.cases.tsv, те же, что у tools/tests/labels.test.sh. Запуск: pwsh -NoProfile -File tools/tests/labels.test.ps1
$ErrorActionPreference = 'Stop'
$env:MENU_LANG = 'ru'
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\windows\Lang.ps1')   # тексты T (data\lang\*.lang)
. (Join-Path -Path $PSScriptRoot -ChildPath '..\..\windows\Labels.ps1')
$script:Fail = 0
function Test-Eq([string]$Name, [string]$Got, [string]$Want) {
    if ($Got -ceq $Want) { Write-Output -InputObject "ok   $Name" } else { Write-Output -InputObject "FAIL ${Name}: '$Got' != '$Want'"; $script:Fail = 1 }
}
$env:PROCESSOR_ARCHITECTURE = 'AMD64'
$a = Get-ArchLabel
foreach ($line in [System.IO.File]::ReadAllLines((Join-Path -Path $PSScriptRoot -ChildPath 'labels.cases.tsv'))) {
    if (-not $line -or $line.StartsWith('#')) { continue }
    $f = $line.Split("`t")
    $usr = $(if ($f[4] -eq '-') { '' } else { $f[4].Replace('{arch_lc}', $a.ToLowerInvariant()) })
    $d = Find-LabelRule -Kind 'default' -Keys @($f[1], $f[2])
    $want = $f[5].Replace('{arch}', $a).Replace('{default}', $(if ($d) { $d[0] } else { '' }))
    $mode = $(if ($f[3] -eq 'docker') { 'Docker' } else { 'Native' })
    Test-Eq -Name $f[0] -Got (Get-RunnerLabels -Forge $f[1] -Os $f[2] -Mode $mode -User $usr) -Want $want
}
Test-Eq -Name 'arch AMD64' -Got (Get-ArchLabel -Arch 'AMD64') -Want 'X64'
Test-Eq -Name 'arch ARM64' -Got (Get-ArchLabel -Arch 'ARM64') -Want 'ARM64'
Test-Eq -Name 'arch x86' -Got (Get-ArchLabel -Arch 'x86') -Want 'X86'
Test-Eq -Name 'ОС: native' -Got (Get-LabelOs -Mode 'Native' -ContainerOs 'Linux') -Want 'Windows'
Test-Eq -Name 'ОС: Docker Windows' -Got (Get-LabelOs -Mode 'Docker' -ContainerOs 'Windows') -Want 'Windows'
Test-Eq -Name 'gitlab glrt: без тегов' -Got ((Get-GitLabTagArgs -Token 'glrt-x' -Tags 'a,b') -join ' ') -Want ''
Test-Eq -Name 'gitlab старый токен: теги + untagged' -Got ((Get-GitLabTagArgs -Token 'old' -Tags 'a,b') -join ' ') -Want '--tag-list a,b --run-untagged'
exit $script:Fail
