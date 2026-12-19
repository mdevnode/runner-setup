[CmdletBinding()]
param(
    [ValidateSet('github', 'gitlab', 'gitea')]
    [string[]]$Only = @('github', 'gitlab', 'gitea'),
    [switch]$Help
)
$ErrorActionPreference = 'Stop'
$winDir = Split-Path -Path $PSScriptRoot -Parent
if ($Help) { . (Join-Path -Path $winDir -ChildPath 'Lang.ps1'); Write-Host -Object (T help.refresh_images_win); exit 0 }
. (Join-Path -Path $winDir -ChildPath 'Common.ps1')
Assert-Docker 'windows'
$work = Join-Path -Path $env:TEMP -ChildPath 'runner-setup-images'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$ok = @(); $bad = @()
foreach ($p in $Only) {
    $tag = $p
    try {
        $spec = Get-WinImageSpec -Platform $p
        $tag = $spec.Tag
        $df = Join-Path -Path (Split-Path -Path $winDir -Parent) -ChildPath "docker\$($spec.Source)\Dockerfile"
        $base = @(Get-Content -LiteralPath $df | Where-Object -FilterScript { $_ -match '^\s*FROM\s+' } | ForEach-Object -Process { ($_ -split '\s+')[1] })[0]
        Write-Step (T images.win_start $tag $base)
        Build-RunnerImage $work $spec.Source $tag $spec.BuildArgs
        $ok += $tag
    } catch {
        Write-Warn "$(T images.build_failed $tag): $($_.Exception.Message)"
        $bad += $tag
    }
}
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
if ($ok) { Write-Step (T images.done ($ok -join ' ')) }
if ($bad) { Write-Warn (T images.some_failed ($bad -join ' ')); exit 1 }
exit 0
