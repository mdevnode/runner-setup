$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
$env:RS_LANG_DIR = Join-Path -Path $root -ChildPath 'data/lang'
$env:MENU_LANG = 'en'
. (Join-Path -Path $root -ChildPath 'windows/Lang.ps1')
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows/Common.ps1'), [ref]$null, [ref]$null)
$want = 'Get-AccountHome', 'Test-BuiltinAccount', 'Format-SummaryCounts', 'Get-EnvVerdict', 'Format-ServiceDiag', 'Resolve-RunnerDir', 'Get-RunnerId', 'Get-SafeName', 'Get-DockerSubdir'
foreach ($f in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in $want }, $true)) { . ([scriptblock]::Create($f.Extent.Text)) }
$script:DockerSubdirs = @('docker', 'docker-win')
$bad = 0
function Assert-Eq([string]$Name, $Got, $Exp) {
    $g = @($Got) -join "`n"; $e = @($Exp) -join "`n"
    if ($g -ceq $e) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL $Name`n  got:  $($g -replace "`n", ' | ')`n  want: $($e -replace "`n", ' | ')"; $script:bad++ }
}

if (-not (Get-PSDrive -Name C -ErrorAction SilentlyContinue)) { $null = New-PSDrive -Name C -PSProvider FileSystem -Root ([IO.Path]::GetTempPath()) }
$env:SystemDrive = 'C:'; $env:USERPROFILE = 'C:\Users\admin'
$script:Profiles = @{ 'S-1-5-21-1-1012' = 'C:\Users\runner.000' }
function Get-UserSid([string]$User) { if ($User -match 'runner$') { 'S-1-5-21-1-1012' } elseif ($User -match 'fresh$') { 'S-1-5-21-1-1013' } else { throw 'unknown account' } }
function Get-UserProfileDir([string]$Sid) { $script:Profiles[$Sid] }
Assert-Eq 'account home: profile from ProfileList (runner.000)' (Get-AccountHome 'HOST\runner') 'C:\Users\runner.000'
Assert-Eq 'account home: no profile yet -> C:\Users\name' ((Get-AccountHome 'HOST\fresh') -replace '/', '\') 'C:\Users\fresh'
Assert-Eq 'account home: unknown account -> C:\Users\name' ((Get-AccountHome 'HOST\ghost') -replace '/', '\') 'C:\Users\ghost'
Assert-Eq 'account home: built-in account -> current profile' (Get-AccountHome 'NT AUTHORITY\SYSTEM') 'C:\Users\admin'
Assert-Eq 'account home: no account -> current profile' (Get-AccountHome '') 'C:\Users\admin'
Assert-Eq 'runner dir follows the real profile' ((Resolve-RunnerDir 'github' '' 'mdevnode' 'HOST\runner' $false $false) -replace '/', '\') 'C:\Users\runner.000\git-runner\mdevnode\github'

$cnt = @{ ok = 3; present = 1; warn = 2; fail = 0; skipped = 0 }
Assert-Eq 'summary: failed packages shown next to step counters' (Format-SummaryCounts -Counts $cnt -FailedPackages 1) '  steps: installed: 3 · present: 1 · warnings: 2 · failed: 0 · skipped: 0 · packages not installed: 1'
Assert-Eq 'summary: no package line when all installed' (Format-SummaryCounts -Counts $cnt -FailedPackages 0) '  steps: installed: 3 · present: 1 · warnings: 2 · failed: 0 · skipped: 0'
Assert-Eq 'verdict: failed package = warning, not failure' (Get-EnvVerdict -Counts @{ ok = 3; present = 0; warn = 0; fail = 0; skipped = 0 } -FailedPackages 1) 'warn'
Assert-Eq 'verdict: failed step = fail' (Get-EnvVerdict -Counts @{ ok = 3; present = 0; warn = 0; fail = 1; skipped = 0 } -FailedPackages 1) 'fail'
Assert-Eq 'verdict: clean run = ok' (Get-EnvVerdict -Counts @{ ok = 3; present = 1; warn = 0; fail = 0; skipped = 0 }) 'ok'

$svc = [pscustomobject]@{ Name = 'actions.runner.o.r'; State = 'Stopped'; StartName = 'HOST\runner'; ExitCode = 1067 }
$ev = @([pscustomobject]@{ TimeCreated = [datetime]'2026-12-17 22:31:48'; Id = 7034; Message = "The service terminated unexpectedly.`r`nSecond line" })
Assert-Eq 'service diag: state, events, runner log' (Format-ServiceDiag -Service $svc -Events $ev -LogName 'C:\r\_diag\Runner_1.log' -LogLines @(' [ERR Listener] boom ')) @(
    'Runner service diagnostics:', '  service actions.runner.o.r: state Stopped, account HOST\runner, exit code 1067',
    '  Windows event log:', '    22:31:48 7034: The service terminated unexpectedly.',
    '  runner log C:\r\_diag\Runner_1.log:', '    [ERR Listener] boom')
Assert-Eq 'service diag: service missing' (Format-ServiceDiag -Service $null) @('Runner service diagnostics:', '  runner service not found: config.cmd stopped before installing it')

$gh = [IO.File]::ReadAllText((Join-Path -Path $root -ChildPath 'windows/GitHub-Runner.ps1'))
Assert-Eq 'config.cmd runs with a timeout and logged output' ([bool]($gh -match "Invoke-Logged -Exe \(Join-Path -Path \`$Dir -ChildPath 'config.cmd'\)[^\r\n]*-TimeoutSec")) $true
Assert-Eq 'config.cmd failure prints service diagnostics' ([bool]($gh -match 'Write-RunnerServiceDiag')) $true
$menu = [IO.File]::ReadAllText((Join-Path -Path $root -ChildPath 'windows/menu.ps1'))
Assert-Eq 'menu dir preview uses the real profile' ([bool]($menu -match 'Get-AccountHome \$r\.ServiceUser')) $true
$tui = [IO.File]::ReadAllText((Join-Path -Path $root -ChildPath 'windows/Tui.ps1'))
Assert-Eq 'failed phase (runner too) offers back-to-menu and log folder' ([bool]($tui -match 'State -eq ''fail''' -and $tui -match '"1\|\$\(T tui\.back_to_main_menu\)\|\|", "2\|\$\(T menu\.open_log_folder\)')) $true
Assert-Eq 'runner phase result decides the finish screen' ([bool]($menu -match '\$ok = Start-PgPhase \$ph "\$runner \$\(ConvertTo-PsArgs \$p\)"\s+return \(Complete-Tui \$ok\)')) $true
if ($bad) { exit 1 }
