[CmdletBinding()]
param(
    [ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url,
    [string]$Repo = '',
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = '',
    [string]$Group = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [int]$Number = 0,
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',
    [string]$ServicePasswordFile = '',
    [string]$AppId = '',
    [string]$AppKeyFile = '',
    [switch]$Ephemeral,
    [switch]$Once,
    [switch]$DockerSocket,
    [switch]$AcceptLicenses,
    [switch]$Purge,
    [switch]$Local,
    [switch]$NoSpaceCheck,
    [switch]$Help
)
$Token = $env:RUNNER_TOKEN
if ($Help -or -not $Action) { . (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1'); Write-Host -Object (T help.github_runner_win); exit $(if ($Help) { 0 } else { 1 }) }
. "$PSScriptRoot\Common.ps1"
. Initialize-RunnerScript 'github' $PSBoundParameters
if ($AppId) { $env:RUNNER_APP_ID = $AppId }
if ($AppKeyFile) { $env:RUNNER_APP_KEY_FILE = $AppKeyFile }
$task = $(if ($script:RunnerTag) { $script:RunnerTag } else { "github-runner-eph-$id" })

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'github' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw (T runner.need_url_or_repo_win) }
        $tg = Get-RegTarget 'github' $ri $Url
        $api = ''
        if ($Once) { $Ephemeral = [switch]$true }
        if ($Ephemeral -and -not $Once) {
            if (Test-GhAppSet) { Set-GhAppToken 'github' $tg.Server $tg.Path; $api = 'app' }
            else { $api = Get-ForgeApiToken 'github' $tg.Server }
            if (-not $api) { Write-Warn (T runner.re_registration_after_each) }
        }
        if (-not $api) { $Token = Resolve-RegToken $Token 'github' $tg $Name }
        $sec = @{ RUNNER_API_TOKEN = $api; T_PLAT = 'github'; T_SERVER = $tg.Server; T_PATH = $tg.Path; R_NAME = $Name }
        if ($api -eq 'app') {
            $sec.Remove('RUNNER_API_TOKEN')
            $sec.RUNNER_APP_ID = $env:RUNNER_APP_ID
            $sec.RUNNER_APP_KEY = $(if ($env:RUNNER_APP_KEY) { $env:RUNNER_APP_KEY } else { [IO.File]::ReadAllText($env:RUNNER_APP_KEY_FILE) })
        }
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        Write-Step (T runner.dir_mode_eph $Dir $Mode $(if ($api) { ', ephemeral' }))
        $Labels = Get-RunnerLabels -Forge 'github' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode -User $Labels; Write-RunnerLabels $Labels
        $ver = '2.339.1'  # pinned; bump deliberately together with the release notes checksums
        if ($Mode -eq 'Native') {
            if (-not (Test-Path -Path "$Dir\config.cmd")) {
                $arch = Get-RunnerArch
                $zip = Join-Path -Path $env:TEMP -ChildPath "actions-runner-$ver.zip"
                Save-File "https://github.com/actions/runner/releases/download/v$ver/actions-runner-win-$arch-$ver.zip" $zip
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/actions/runner/releases/tags/v$ver"
                $sha = $(if ($rel.body -match "BEGIN SHA win-$arch -->([0-9a-fA-F]{64})<!--") { $Matches[1] } else { '' })
                Assert-Sha256 $zip $sha
                Expand-Archive -Path $zip -DestinationPath $Dir -Force; Remove-Item -Path $zip
            }
            Grant-DirAccess $Dir $ServiceUser
            $base = @('--unattended','--replace','--url',$Url,'--name',$Name)
            $base += @('--labels',$Labels)
            if ($Group)     { $base += @('--runnergroup',$Group) }
            if ($api) {
                Write-Step (T runner.ephemeral_runner_task_registers "$task")
                $body = @"
        Remove-Item -Path _work, .runner, .credentials, .credentials_rsaparams -Recurse -Force -ErrorAction SilentlyContinue
        `$env:ACTIONS_RUNNER_INPUT_TOKEN = Get-RegTokenNow
        try { & .\config.cmd $(ConvertTo-PsArray ($base + '--ephemeral')) } finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
        if (`$LASTEXITCODE) { throw "config.cmd: `$LASTEXITCODE" }
        & .\run.cmd
"@
                Install-EphemeralTask $task $RunAs $ServiceUser $ServicePassword $Dir $body $sec
                Set-Marker $Dir 'native' '' $task
            } else {
                $cfg = $base + @('--runasservice')
                if ($RunAs -eq 'User') { $cfg += @('--windowslogonaccount',$ServiceUser) }
                if ($Ephemeral) { $cfg += '--ephemeral' }
                Write-Step (T runner.registering_service)
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                if ($ServiceUser -and $ServicePassword) { $env:ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD = $ServicePassword }
                $since = Get-Date
                try { $r = Invoke-Logged -Exe (Join-Path -Path $Dir -ChildPath 'config.cmd') -Arguments $cfg -TimeoutSec $script:ConfigTimeoutSec -StallSec $script:ConfigStallSec -BeatSec 30 }
                finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN, Env:\ACTIONS_RUNNER_INPUT_WINDOWSLOGONPASSWORD -ErrorAction SilentlyContinue }
                if ($r.Code) {
                    Write-CmdResult 'fail' $r
                    if ($r.Code -eq 124) { Write-Warn (T runner.config_timed_out (Format-Duration $script:ConfigTimeoutSec)) }
                    Write-RunnerServiceDiag -Dir $Dir -Since $since
                    throw (T runner.config_failed "$($r.Code)" (Get-InstallLog))
                }
                Write-CmdResult 'ok' $r
                $sf = Join-Path -Path $Dir -ChildPath '.service'
                $svc = $(if (Test-Path -LiteralPath $sf) { (Get-Content -LiteralPath $sf -TotalCount 1).Trim() } else { @(Get-CimInstance -ClassName Win32_Service | Where-Object -FilterScript { $_.PathName -like "*$Dir\*" })[0].Name })
                if (-not $svc) { throw (T runner.runner_service_not_found) }
                $svc = Rename-RunnerService $svc $script:RunnerTag $Dir $ServicePassword
                if ($RunAs -ne 'User') {
                    $acct = $(if ($RunAs -eq 'System') { 'LocalSystem' } else { "NT SERVICE\$svc" })
                    Set-ServiceAccount -Service $svc -Account $acct -Full @($Dir)
                    if ($RunAs -eq 'Virtual') { [void](Invoke-NativeText { & icacls.exe $Dir /remove 'NT AUTHORITY\NETWORK SERVICE' /T /C }) }
                }
                else { Start-Service -Name $svc }
                Set-Marker $Dir 'native'
                Get-Service -Name $svc | Format-Table -Property Name, Status
            }
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            if ($win) { $spec = Get-WinImageSpec -Platform 'github' -Version $ver }
            else { $spec = [pscustomobject]@{ Tag = $script:LinuxImageTags.github; Source = 'linux\github'; BuildArgs = @() } }
            $img = $spec.Tag
            Write-Step (T runner.building_image_os $img $ContainerOs)
            Build-RunnerImage $Dir $spec.Source $img $spec.BuildArgs
            $sock = Get-DockerSockArgs ([bool]$DockerSocket) $win -GroupAdd -Missing (T runner.sock_missing_jobs_win)
            $kv = @("RUNNER_URL=$Url", "RUNNER_NAME=$Name", "RUNNER_LABELS=$Labels", "RUNNER_GROUP=$Group")
            if ($api) { Install-EphemeralContainer $task $Dir $container $img ($kv + 'RUNNER_EPHEMERAL=1') 'RUNNER_TOKEN' $sock $sec }
            else { Start-RunnerContainer $Dir $container $img ($kv + @("RUNNER_TOKEN=$Token", "RUNNER_EPHEMERAL=$([int][bool]$Ephemeral)")) $sock $win $(if ($Ephemeral) { 'no' } else { 'unless-stopped' }) }
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw (T runner.dir_not_found $Dir) }
        $eph = Remove-EphemeralRunner $Dir
        if ($eph) {
            $s = $eph.Secrets; $ok = $false
            if ($s -and $s.RUNNER_API_TOKEN) {
                $env:RUNNER_API_TOKEN = $s.RUNNER_API_TOKEN
                try { $ok = Remove-ForgeRunner 'github' $s.T_SERVER $s.T_PATH $s.R_NAME } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue }
            } elseif ($s -and $s.RUNNER_APP_ID) {
                $env:RUNNER_APP_ID = $s.RUNNER_APP_ID; $env:RUNNER_APP_KEY = $s.RUNNER_APP_KEY
                try { $ok = Remove-ForgeRunner 'github' $s.T_SERVER $s.T_PATH $s.R_NAME } finally { Remove-Item -Path Env:\RUNNER_API_TOKEN, Env:\RUNNER_APP_ID, Env:\RUNNER_APP_KEY -ErrorAction SilentlyContinue }
            }
            if ($ok) { Write-Step (T runner.registration_removed) }
            else { Write-Warn (T runner.could_not_remove_registration) }
            Write-Step (T runner.runner_removed)
            Remove-RunnerDir $Dir ([bool]$Purge)
            return
        }
        if (-not $Token) {
            $rf = Join-Path -Path $Dir -ChildPath '.runner'
            if (-not $Url -and (Test-Path -LiteralPath $rf)) {
                try { $rj = Get-Content -LiteralPath $rf -Raw -Encoding UTF8 | ConvertFrom-Json; $Url = $rj.gitHubUrl; if (-not $PSBoundParameters.ContainsKey('Name') -and $rj.agentName) { $Name = $rj.agentName } } catch { }
            }
            $tg = Get-RegTarget 'github' $ri $Url
            if ($tg.Path -and (Get-ForgeAuthKind 'github' $tg.Server)) { $Token = Get-ForgeRegToken 'github' $tg.Server $tg.Path $Name 'remove-token' }
            if (-not $Token) {
                if (-not $Local) { throw (T runner.need_token_remove_token_2) }
                Write-Warn (T runner.no_remove_token_runner)
            }
        }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            if ($Token) {
                $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
                try { Remove-RunnerContainer $Dir @('-e', 'ACTIONS_RUNNER_INPUT_TOKEN') @('./config.sh', 'remove') }
                finally { Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
            } else { Remove-RunnerContainer $Dir }
        } elseif ($Token) {
            Push-Location -Path $Dir
            $env:ACTIONS_RUNNER_INPUT_TOKEN = $Token
            $rmCode = 0
            try { Invoke-NativeText { & .\config.cmd remove } | ForEach-Object -Process { Write-Host -Object $_ }; $rmCode = $LASTEXITCODE } finally { Pop-Location; Remove-Item -Path Env:\ACTIONS_RUNNER_INPUT_TOKEN -ErrorAction SilentlyContinue }
            if ($rmCode) { if (-not $Local) { throw (T runner.config_sh_remove_failed) }; Write-Warn (T runner.could_not_remove_registration_2) }
            Remove-RunnerServicesUnder $Dir
        } else { Remove-RunnerServicesUnder $Dir }
        Write-Step (T runner.runner_removed)
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
