[CmdletBinding()]
param(
    [ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url = 'https://gitlab.com',
    [string]$Repo = '',
    [string]$Name = $env:COMPUTERNAME,
    [ValidateSet('shell','docker-windows','docker')][string]$Executor = 'shell',
    [string]$Image = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [int]$Number = 0,
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',
    [string]$ServicePasswordFile = '',
    [switch]$DockerSocket,
    [switch]$AcceptLicenses,
    [switch]$Purge,
    [switch]$Local,
    [switch]$NoSpaceCheck,
    [switch]$Help
)
$Token = $env:RUNNER_TOKEN
if ($Help -or -not $Action) { . (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1'); Write-Host -Object (T help.gitlab_runner_win); exit $(if ($Help) { 0 } else { 1 }) }
. "$PSScriptRoot\Common.ps1"
. Initialize-RunnerScript 'gitlab' $PSBoundParameters
$cfgDir = Join-Path -Path $Dir -ChildPath 'config'; $cfg = Join-Path -Path $cfgDir -ChildPath 'config.toml'
$service = $(if ($script:RunnerTag) { $script:RunnerTag } else { "gitlab-runner-$id" })
$glImage = $script:LinuxImageTags.gitlab
$exe = 'C:\GitLab-Runner\gitlab-runner.exe'

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'gitlab' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        $tags = Get-RunnerLabels -Forge 'gitlab' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode; Write-RunnerLabels $tags
        $tokenGiven = [bool]$Token
        $env:RS_GITLAB_TAGS = $tags
        try { $Token = Resolve-RegToken $Token 'gitlab' (Get-RegTarget 'gitlab' $ri $Url) $Name } finally { Remove-Item -Path Env:\RS_GITLAB_TAGS -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
        Write-Step (T runner.dir_mode $Dir $Mode)
        if (-not $Image) { $Image = if ($Mode -eq 'Docker') { 'alpine:latest' } else { 'mcr.microsoft.com/windows/servercore:ltsc2022' } }
        $env:CI_SERVER_TOKEN = $Token
        $reg = @('register','--non-interactive','--url',$Url,'--executor',$Executor,'--description',$Name)
        if ($Executor -eq 'shell' -and $Mode -eq 'Native') { $reg += @('--shell','powershell') }
        if ($Executor -like 'docker*') { $reg += @('--docker-image',$Image) }
        $reg += Get-GitLabTagArgs -Token $Token -Tags $tags
        if ($Token.StartsWith('glrt-') -and $tokenGiven) { Write-Warn "$(T runner.glrt_token_was_created): $tags" }
        if ($Mode -eq 'Native') {
            if ($Executor -eq 'docker') { throw (T runner.native_executor) }
            if ($Executor -eq 'docker-windows') { Assert-WinContainerLicense; Assert-Docker }
            if (-not (Test-Path -Path $exe)) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Path $exe) | Out-Null
                $ver  = '19.5.6'  # pinned; checksums come from the same versioned release.sha256
                $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                $base = "https://gitlab-runner-downloads.s3.amazonaws.com/v$ver"
                $tmp  = Join-Path -Path $env:TEMP -ChildPath "gitlab-runner-$ver-windows-$arch.exe"
                Save-File "$base/binaries/gitlab-runner-windows-$arch.exe" $tmp
                $raw  = (Invoke-WebRequest -Uri "$base/release.sha256" -UseBasicParsing).Content
                if ($raw -is [byte[]]) { $raw = [Text.Encoding]::UTF8.GetString($raw) }  # S3 sends application/octet-stream, so Content is bytes
                $sums = $raw -split "`n"
                $line = @($sums | Where-Object -FilterScript { $_ -match "\sbinaries/gitlab-runner-windows-$arch\.exe\s*$" }) | Select-Object -First 1
                $sha = $(if ($line) { ($line.Trim() -split '\s+')[0] } else { '' })
                Assert-Sha256 $tmp $sha
                Move-Item -LiteralPath $tmp -Destination $exe -Force
            }
            Grant-DirAccess $Dir $ServiceUser
            & $exe @reg --config $cfg;  if ($LASTEXITCODE) { throw (T runner.register_failed) }
            Remove-Item -Path Env:\CI_SERVER_TOKEN -ErrorAction SilentlyContinue
            $inst = @('install','--service',$service,'--working-directory',$Dir,'--config',$cfg)
            if ($ServiceUser -and -not $ServicePassword) { $inst += @('--user',$ServiceUser) }
            & $exe @inst;               if ($LASTEXITCODE) { Write-Warn (T runner.service_already) }
            if ($ServiceUser -and $ServicePassword) { Set-ServiceLogon -Service $service -User $ServiceUser -Password $ServicePassword }
            if ($RunAs -eq 'Virtual') {
                Set-ServiceAccount -Service $service -Account "NT SERVICE\$service" -Full @($Dir) -Read @((Split-Path -Path $exe))
                [void](Invoke-NativeText { & $exe stop --service $service })
                if ($Executor -eq 'docker-windows') {
                    try { Add-LocalGroupMember -Group 'docker-users' -Member "NT SERVICE\$service" -ErrorAction Stop } catch { Write-Warn "docker-users: $($_.Exception.Message)" }
                    Write-Warn (T runner.nt_service_docker_users "$service")
                }
            } else { $script:RunAsAccount = $(if ($RunAs -eq 'System') { 'NT AUTHORITY\SYSTEM' } else { $ServiceUser }) }
            & $exe start --service $service; if ($LASTEXITCODE) { throw (T runner.start_failed) }
            Set-Marker $Dir 'native'; Write-Step (T runner.done_service_win $service)
        } else {
            if ($Executor -eq 'docker-windows') { throw (T runner.docker_executor) }
            if ($ContainerOs -eq 'Windows') {
                if ($Executor -ne 'shell') { throw (T runner.wincontainer_shell_only) }
                Assert-Docker 'windows'
                Write-Step (T runner.building_gl_win)
                $spec = Get-WinImageSpec -Platform 'gitlab'
                Build-RunnerImage $Dir $spec.Source $spec.Tag $spec.BuildArgs
                Start-RunnerContainer $Dir $container $spec.Tag @("CI_SERVER_URL=$Url", "CI_SERVER_TOKEN=$Token", "RUNNER_NAME=$Name", "RUNNER_TAGS=$tags") @() $true
                Remove-Item -Path Env:\CI_SERVER_TOKEN -ErrorAction SilentlyContinue
                return
            }
            Assert-Docker 'linux'
            Write-Step (T runner.building_image_os $glImage 'Linux')
            Build-RunnerImage $Dir 'linux\gitlab' $glImage
            Invoke-Docker run --rm -e CI_SERVER_TOKEN -v "${cfgDir}:/etc/gitlab-runner" $glImage @reg
            $run = @('run','-d','--name',$container,'--restart','unless-stopped','-v',"${cfgDir}:/etc/gitlab-runner")
            if ($Executor -eq 'docker') { $run += Get-DockerSockArgs ([bool]$DockerSocket) $false -Missing (T runner.sock_missing_executor_win) }
            [void](Invoke-NativeText { & docker rm -f $container })
            Invoke-Docker @run $glImage
            Set-Marker $Dir 'docker' $container; Write-Step (T common.done_docker_logs $container)
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw (T runner.dir_not_found $Dir) }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') { Remove-RunnerContainer $Dir -Command @('gitlab-runner', 'unregister', '--all-runners')
        } else {
            Invoke-NativeText { & $exe stop --service $service } | ForEach-Object -Process { Write-Host -Object $_ }
            Invoke-NativeText { & $exe unregister --all-runners --config $cfg } | ForEach-Object -Process { Write-Host -Object $_ }
            if ($LASTEXITCODE) { if (-not $Local) { throw (T common.unregister_failed) }; Write-Warn (T runner.could_not_remove_registration_2) }
            Invoke-NativeText { & $exe uninstall --service $service } | ForEach-Object -Process { Write-Host -Object $_ }
        }
        Write-Step (T runner.runner_removed)
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
