# Метки (GitHub, Gitea/Forgejo) и теги (GitLab) раннера. Подключается из Common.ps1. Правила — в data\labels.tsv
# (общие с linux/labels.sh); здесь только их применение. Точка входа для скриптов и меню — Get-RunnerLabels.
# Обязательные метки всегда добавляются и не убираются вводом пользователя: self-hosted, ОС, архитектура, docker в контейнере.
$script:LabelsFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data\labels.tsv'
$script:LabelRules = $null

# Строки правил вида $Kind (поля после вида), без комментариев и пустых строк
function Get-LabelRules([string]$Kind) {
    if ($null -eq $script:LabelRules) {
        $script:LabelRules = @(foreach ($line in [System.IO.File]::ReadAllLines($script:LabelsFile)) {
            if (-not $line -or $line.StartsWith('#')) { continue }
            , $line.Split("`t")
        })
    }
    return @(foreach ($r in $script:LabelRules) { if ($r[0] -eq $Kind) { , @($r | Select-Object -Skip 1) } })
}
# Первое правило вида $Kind, у которого первые поля совпали с $Keys («*» — любое значение); $null — нет правила
function Find-LabelRule([string]$Kind, [string[]]$Keys = @()) {
    foreach ($r in (Get-LabelRules -Kind $Kind)) {
        $ok = $true
        for ($i = 0; $i -lt $Keys.Count; $i++) { if ($r[$i] -ne $Keys[$i] -and $r[$i] -ne '*') { $ok = $false; break } }
        if ($ok) { return , @($r | Select-Object -Skip $Keys.Count) }
    }
    return $null
}
# Метка архитектуры: X64|X86|ARM64|ARM (пусто — неизвестная); $Arch — значение PROCESSOR_ARCHITECTURE или uname -m
function Get-ArchLabel([string]$Arch = $env:PROCESSOR_ARCHITECTURE) {
    foreach ($r in (Get-LabelRules -Kind 'arch')) {
        if (@($r[1].Split(',') | Where-Object -FilterScript { $_ -eq $Arch.ToLowerInvariant() }).Count) { return $r[0] }
    }
    return ''
}
# ОС меток: в Docker — ОС контейнера, иначе — ОС хоста (Windows)
function Get-LabelOs([string]$Mode, [string]$ContainerOs = '', [string]$HostOs = 'Windows') {
    if ($Mode -eq 'Docker' -and $ContainerOs) { return $ContainerOs } else { return $HostOs }
}
# Обязательные метки по шаблону required из labels.tsv: self-hosted, ОС, архитектура, docker (только в контейнере)
function Get-RequiredLabels([string]$Os, [string]$Mode) {
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    $arch = Get-ArchLabel
    foreach ($t in (Find-LabelRule -Kind 'required')[0].Split(' ')) {
        switch ($t) {
            '{os}' { $out.Add($Os) }
            '{arch}' { if ($arch) { $out.Add($arch) } }
            '{docker}' { if ($Mode -eq 'Docker') { $out.Add('docker') } }
            default { if ($t) { $out.Add($t) } }
        }
    }
    return $out.ToArray()
}
# Ключ сравнения метки: имя без схемы («имя:схема» у act_runner), при $IgnoreCase — в нижнем регистре
function Get-LabelKey([string]$Label, [bool]$IgnoreCase) {
    $k = $Label.Split(':')[0]; if ($IgnoreCase) { $k = $k.ToLowerInvariant() }
    return $k
}
# Склейка: обязательные первыми (в своём регистре), затем свои без повторов. Если пользователь задал обязательное имя
# со схемой, берётся его схема, иначе — $Scheme.
function Merge-Labels([string[]]$Required, [string]$User, [string]$Scheme = '', [bool]$IgnoreCase = $false) {
    if ($Scheme -eq '-') { $Scheme = '' }
    $usr = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($l in $User.Split(',')) { $t = $l.Trim(); if ($t) { $usr.Add($t) } }
    $by = @{}
    foreach ($l in $usr) { $k = Get-LabelKey -Label $l -IgnoreCase $IgnoreCase; if (-not $by.ContainsKey($k)) { $by[$k] = $l } }
    $seen = New-Object -TypeName System.Collections.Generic.HashSet[string]
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($n in $Required) {
        if (-not $seen.Add((Get-LabelKey -Label $n -IgnoreCase $IgnoreCase))) { continue }
        $u = [string]$by[(Get-LabelKey -Label $n -IgnoreCase $IgnoreCase)]
        if ($u.Contains(':')) { $out.Add("${n}:$($u.Substring($u.IndexOf(':') + 1))") }
        elseif ($Scheme) { $out.Add("${n}:$Scheme") }
        else { $out.Add($n) }
    }
    foreach ($l in $usr) { if ($seen.Add((Get-LabelKey -Label $l -IgnoreCase $IgnoreCase))) { $out.Add($l) } }
    return ($out.ToArray() -join ',')
}
# Итоговые метки (GitHub, act_runner) или теги (GitLab). $Os — Linux|Windows (см. Get-LabelOs), $Mode — Native|Docker.
# Пустые свои — метки по умолчанию из labels.tsv (если есть).
function Get-RunnerLabels([string]$Forge, [string]$Os, [string]$Mode, [string]$User = '') {
    $rule = Find-LabelRule -Kind 'forge' -Keys @($Forge)
    $scheme = '-'; $ci = $false
    if ($rule) { $scheme = $rule[0]; $ci = ($rule[1] -eq 'ci') }
    if (-not $User.Trim(',', ' ')) { $d = Find-LabelRule -Kind 'default' -Keys @($Forge, $Os); $User = $(if ($d) { $d[0] } else { '' }) }
    return (Merge-Labels -Required (Get-RequiredLabels -Os $Os -Mode $Mode) -User $User -Scheme $scheme -IgnoreCase $ci)
}
# Подпись для сводки: «Теги» у GitLab, «Метки» у остальных
function Get-LabelsTitle([string]$Forge) {
    if ($Forge -eq 'gitlab') { return (L 'Теги (обязательные)' 'Tags (required)') } else { return (L 'Метки (обязательные + свои)' 'Labels (required + custom)') }
}
# Аргументы gitlab-runner register для тегов: старый токен регистрации принимает теги при регистрации (--tag-list)
# и с --run-untagged продолжает брать задания без тегов; glrt-токен теги не принимает (пустой список)
function Get-GitLabTagArgs([string]$Token, [string]$Tags) {
    if (-not $Tags -or $Token.StartsWith('glrt-')) { return @() }
    return @('--tag-list', $Tags, '--run-untagged')
}
function Write-RunnerLabels([string]$Labels) {
    Write-Step ((L 'Метки раннера (обязательные: self-hosted, ОС, архитектура, docker в контейнере)' 'Runner labels (required: self-hosted, OS, architecture, docker in a container)') + ": $Labels")
}
# act_runner: метки из config.yaml перекрывают --labels, поэтому в сгенерированном конфиге список меток очищается
function Clear-ActConfigLabels([string]$Path) {
    $out = New-Object -TypeName System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line -match '^  labels:') { $out.Add('  labels: []'); $skip = $true; continue }
        if ($skip -and $line -match '^    - ') { continue }
        $skip = $false; $out.Add($line)
    }
    [System.IO.File]::WriteAllLines($Path, $out.ToArray(), (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
}
