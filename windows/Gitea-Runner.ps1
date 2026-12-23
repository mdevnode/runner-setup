[CmdletBinding()]
param(
    [ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url,
    [string]$Repo = '',
    [string]$Name = $env:COMPUTERNAME,
    [string]$Labels = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [int]$Number = 0,
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',
    [string]$ServicePasswordFile = '',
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
if ($Help -or -not $Action) { . (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1'); Write-Host -Object (T help.gitea_runner_win); exit $(if ($Help) { 0 } else { 1 }) }
. "$PSScriptRoot\Common.ps1"
. Initialize-RunnerScript 'gitea' $PSBoundParameters
$exe = 'C:\act_runner\act_runner.exe'
$task = $(if ($script:RunnerTag) { $script:RunnerTag } else { "act_runner-$id" })
$etask = $(if ($script:RunnerTag) { $script:RunnerTag } else { "act_runner-eph-$id" })
if ($Once) { $Ephemeral = [switch]$false }

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'gitea' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        if (-not $Url) { throw (T runner.need_url_or_repo_win) }
        $tg = Get-RegTarget 'gitea' $ri $Url
        $Token = Resolve-RegToken $Token 'gitea' $tg $Name
        $sec = @{ RUNNER_TOKEN = $Token; T_PLAT = 'gitea'; T_SERVER = $tg.Server; T_PATH = $tg.Path; R_NAME = $Name }
        $Labels = Get-RunnerLabels -Forge 'gitea' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode -User $Labels; Write-RunnerLabels $Labels
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        Write-Step (T runner.dir_mode $Dir $Mode)
        if ($Mode -eq 'Native') {
            if (-not (Test-Path -Path $exe)) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Path $exe) | Out-Null
                $ver  = '6.2.1'  # pinned; same release as linux/gitea-runner.sh
                $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                $shaByArch = @{
                    amd64 = '2a733d13c892166fc1e339d6f23ef68ba09bc47dddc65795d53e1ff96ffba15e'
                    arm64 = 'f1d522b513e2e0e1864a2029b2c637b6b561ebf6bd8d22a02fc2d6f24873ba82'
                }
                $dlUrl = "https://dl.gitea.com/act_runner/$ver/gitea-runner-$ver-windows-$arch.exe"
                $tmp   = Join-Path -Path $env:TEMP -ChildPath "gitea-runner-$ver-windows-$arch.exe"
                Save-File $dlUrl $tmp
                Assert-Sha256 $tmp $shaByArch[$arch]
                Move-Item -LiteralPath $tmp -Destination $exe -Force
            }
            Grant-DirAccess $Dir $ServiceUser
            Push-Location -Path $Dir
            try { & $exe generate-config | Out-File -Encoding utf8 -FilePath config.yaml; Clear-ActConfigLabels -Path (Join-Path -Path $Dir -ChildPath 'config.yaml') } finally { Pop-Location }
            $reg = @('register','--no-interactive','--instance',$Url,'--name',$Name,'--labels',$Labels,'--config',"$Dir\config.yaml")
            if ($Once) { $reg += '--ephemeral' }
            if ($Ephemeral) {
                Write-Step (T runner.ephemeral_runner_task_registers "$etask")
                $body = @"
        Remove-Item -Path .runner -Force -ErrorAction SilentlyContinue
        `$t = Get-RegTokenNow
        `$env:GITEA_RUNNER_REGISTRATION_TOKEN = `$t
        & $(ConvertTo-PsLiteral $exe) $(ConvertTo-PsArray ($reg + '--ephemeral'))
        Remove-Item -Path Env:GITEA_RUNNER_REGISTRATION_TOKEN -ErrorAction SilentlyContinue
        Remove-Variable -Name t
        if (`$LASTEXITCODE) { throw "register: `$LASTEXITCODE" }
        & $(ConvertTo-PsLiteral $exe) daemon --config $(ConvertTo-PsLiteral "$Dir\config.yaml")
"@
                Install-EphemeralTask $etask $RunAs $ServiceUser $ServicePassword $Dir $body $sec
                Grant-DirAccess (Split-Path -Path $exe) $script:RunAsAccount 'RX'
                Set-Marker $Dir 'native' '' $etask
                return
            }
            Push-Location -Path $Dir
            try {
                Write-Host -Object "  `$ GITEA_RUNNER_REGISTRATION_TOKEN=*** $(Format-CommandLine $exe $reg)" -ForegroundColor DarkGray
                $env:GITEA_RUNNER_REGISTRATION_TOKEN = $Token
                try { & $exe @reg } finally { Remove-Item -Path Env:GITEA_RUNNER_REGISTRATION_TOKEN -ErrorAction SilentlyContinue }
                if ($LASTEXITCODE) { throw (T runner.register_failed) }
            } finally { Pop-Location }
            $act = New-ScheduledTaskAction -Execute $exe -Argument 'daemon --config config.yaml' -WorkingDirectory $Dir
            $id = Register-RunnerTask $task $act $RunAs $ServiceUser $ServicePassword
            Grant-DirAccess $Dir $id; Grant-DirAccess (Split-Path -Path $exe) $id 'RX'
            Start-ScheduledTask -TaskName $task
            Set-Marker $Dir 'native'; Write-Step (T runner.done_task $task)
        } else {
            $win = ($ContainerOs -eq 'Windows')
            Assert-Docker $ContainerOs.ToLower()
            New-Item -ItemType Directory -Force -Path "$Dir\data" | Out-Null
            if ($win) {
                Write-Step (T runner.building_gitea_win)
                $spec = Get-WinImageSpec -Platform 'gitea'
                Build-RunnerImage $Dir $spec.Source $spec.Tag $spec.BuildArgs
            } else {
                Write-Step (T runner.building_image_os $script:LinuxImageTags.gitea 'Linux')
                Build-RunnerImage $Dir 'linux\gitea' $script:LinuxImageTags.gitea
            }
            $sock = Get-DockerSockArgs ([bool]$DockerSocket) $win -Missing (T runner.sock_missing_jobs_win)
            $img = $(if ($win) { 'gitea-runner-win' } else { $script:LinuxImageTags.gitea })
            $kv = @("GITEA_INSTANCE_URL=$Url", "GITEA_RUNNER_NAME=$Name", "GITEA_RUNNER_LABELS=$Labels")
            if ($Ephemeral) { Install-EphemeralContainer $etask $Dir $container $img ($kv + 'GITEA_RUNNER_EPHEMERAL=1') 'GITEA_RUNNER_REGISTRATION_TOKEN' $sock $sec }
            elseif ($Once) { Start-RunnerContainer $Dir $container $img ($kv + @("GITEA_RUNNER_REGISTRATION_TOKEN=$Token", 'GITEA_RUNNER_EPHEMERAL=1')) $sock $win 'no' }
            else { Start-RunnerContainer $Dir $container $img ($kv + "GITEA_RUNNER_REGISTRATION_TOKEN=$Token") $sock $win }
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw (T runner.dir_not_found $Dir) }
        $eph = Remove-EphemeralRunner $Dir
        if (-not $eph -and (Get-Marker $Dir 'MODE') -eq 'docker') { Remove-RunnerContainer $Dir }
        elseif (-not $eph) {
            Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        }
        Stop-ProcessUnder $Dir
        Write-Step (T runner.runner_stopped_delete_gitea)
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
