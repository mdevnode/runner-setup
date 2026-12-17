$script:LabelsFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data\labels.tsv'
$script:LabelRules = $null

function Get-LabelRules([string]$Kind) {
    if ($null -eq $script:LabelRules) {
        $script:LabelRules = @(foreach ($line in [System.IO.File]::ReadAllLines($script:LabelsFile)) {
            if (-not $line -or $line.StartsWith('#')) { continue }
            , $line.Split("`t")
        })
    }
    return @(foreach ($r in $script:LabelRules) { if ($r[0] -eq $Kind) { , @($r | Select-Object -Skip 1) } })
}
function Find-LabelRule([string]$Kind, [string[]]$Keys = @()) {
    foreach ($r in (Get-LabelRules -Kind $Kind)) {
        $ok = $true
        for ($i = 0; $i -lt $Keys.Count; $i++) { if ($r[$i] -ne $Keys[$i] -and $r[$i] -ne '*') { $ok = $false; break } }
        if ($ok) { return , @($r | Select-Object -Skip $Keys.Count) }
    }
    return $null
}
function Get-ArchLabel([string]$Arch = $env:PROCESSOR_ARCHITECTURE) {
    foreach ($r in (Get-LabelRules -Kind 'arch')) {
        if (@($r[1].Split(',') | Where-Object -FilterScript { $_ -eq $Arch.ToLowerInvariant() }).Count) { return $r[0] }
    }
    return ''
}
function Get-LabelOs([string]$Mode, [string]$ContainerOs = '', [string]$HostOs = 'Windows') {
    if ($Mode -eq 'Docker' -and $ContainerOs) { return $ContainerOs } else { return $HostOs }
}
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
function Get-LabelKey([string]$Label, [bool]$IgnoreCase) {
    $k = $Label.Split(':')[0]; if ($IgnoreCase) { $k = $k.ToLowerInvariant() }
    return $k
}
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
function Get-RunnerLabels([string]$Forge, [string]$Os, [string]$Mode, [string]$User = '') {
    $rule = Find-LabelRule -Kind 'forge' -Keys @($Forge)
    $scheme = '-'; $ci = $false
    if ($rule) { $scheme = $rule[0]; $ci = ($rule[1] -eq 'ci') }
    if (-not $User.Trim(',', ' ')) { $d = Find-LabelRule -Kind 'default' -Keys @($Forge, $Os); $User = $(if ($d) { $d[0] } else { '' }) }
    return (Merge-Labels -Required (Get-RequiredLabels -Os $Os -Mode $Mode) -User $User -Scheme $scheme -IgnoreCase $ci)
}
function Get-LabelsTitle([string]$Forge) {
    if ($Forge -eq 'gitlab') { return (T labels.tags_required) } else { return (T labels.labels_required_custom) }
}
function Get-GitLabTagArgs([string]$Token, [string]$Tags) {
    if (-not $Tags -or $Token.StartsWith('glrt-')) { return @() }
    return @('--tag-list', $Tags, '--run-untagged')
}
function Write-RunnerLabels([string]$Labels) {
    Write-Step ((T labels.runner_labels_required_self) + ": $Labels")
}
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
