<#
.SYNOPSIS  GitLab Runner на Windows: нативно (служба) или в Docker-контейнере (Linux-контейнер).
.EXAMPLE
  .\GitLab-Runner.ps1 -Action Install (-Repo ССЫЛКА|group/project | -Url https://gitlab.example.com) [-Token glrt-XXXX] [-Mode Native|Docker] [-ContainerOs Linux|Windows]
        [-Dir PATH | -Folder NAME] [-RunAs Virtual|System|User] [-ServiceUser DOMAIN\user -ServicePasswordFile FILE] [-Executor shell|docker-windows|docker] [-DockerSocket]
  .\GitLab-Runner.ps1 -Action Remove [-Purge] [-Local] [-Dir PATH | -Folder NAME]
.NOTES
  -Purge (Remove): удалить и каталог раннера. -Local (Remove): без remove-токена удалить только на этой машине. -NoSpaceCheck (Install): не останавливаться при нехватке места.
  Каталог: по умолчанию ~\runner; -Folder NAME => ~\git-runner\NAME\gitlab; файлы Docker-режима — в подпапке docker. ~ — профиль учётной записи службы или текущего пользователя.
  Токен: -Token или RUNNER_TOKEN (при регистрации передаётся через окружение CI_SERVER_TOKEN, а не аргументом); пароль: RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки).
  -DockerSocket: в Docker-режиме с executor docker пробросить /var/run/docker.sock в контейнер (права root на хосте; по умолчанию выключено).
  -Repo: ссылка или group/project; из неё — сервер, имя и папка ~\git-runner\<group-project>\gitlab. Без -Token раннер проекта
  создаётся через API (RUNNER_API_TOKEN: личный токен (PAT) со scope create_runner, роль Maintainer) и получает свой токен self-hosted раннера (glrt-...).
  Одноразового режима у GitLab Runner нет: чистую среду на каждое задание даёт executor docker.
  В Docker-режиме executor: shell или docker (Linux-контейнеры).
  От чьего имени (-RunAs): Virtual (по умолчанию) — виртуальная учётная запись службы NT SERVICE\gitlab-runner-<id> без пароля
  и прав администратора; System — LocalSystem (полный доступ к хосту, с предупреждением); User — -ServiceUser с паролем
  (текущий пользователь не рекомендуется). executor docker-windows с Virtual: учётка добавляется в docker-users (доступ к Docker = администратор).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Install','Remove')][string]$Action,
    [ValidateSet('Native','Docker')][string]$Mode = 'Native',
    [ValidateSet('Linux','Windows')][string]$ContainerOs = 'Linux',
    [string]$Url = 'https://gitlab.com',
    [string]$Repo = '',
    [string]$Token = $env:RUNNER_TOKEN,
    [string]$Name = $env:COMPUTERNAME,
    [ValidateSet('shell','docker-windows','docker')][string]$Executor = 'shell',
    [string]$Image = '',
    [string]$Dir = '',
    [string]$Folder = '',
    [string]$ServiceUser = '',
    [ValidateSet('','Virtual','System','User')][string]$RunAs = '',   # от чьего имени раннер: служебная учётка (по умолчанию) | SYSTEM | -ServiceUser
    [string]$ServicePasswordFile = '',
    [switch]$DockerSocket,
    [switch]$AcceptLicenses,   # принимать условия лицензий (Docker Desktop, базовые образы Windows-контейнеров) без вопроса
    [switch]$Purge,
    [switch]$Local,
    [switch]$NoSpaceCheck
)
. "$PSScriptRoot\Common.ps1"
$script:LicAuto = [bool]$AcceptLicenses
Assert-Admin
$ServicePassword = Get-ServicePassword $ServicePasswordFile
$RunAs = Resolve-RunAs $RunAs $ServiceUser
if ($RunAs -ne 'User') { $ServiceUser = '' }   # служебная и системная учётки: без пароля, каталог — в профиле текущего администратора
$ri = Resolve-RepoParams $Repo 'gitlab' $PSBoundParameters ([ref]$Url) ([ref]$Name) ([ref]$Folder)
if ($ri -and -not $PSBoundParameters.ContainsKey('Folder') -and -not $Dir) { $PSBoundParameters['Folder'] = $Folder }
if ($PSBoundParameters.ContainsKey('Folder')) { $Folder = $Folder.ToLowerInvariant(); Assert-RunnerName $Folder }   # повторная проверка перед использованием (install и remove)   # заглавные -> строчные
if ($Action -eq 'Install') { Assert-RunnerNotExists 'gitlab' $Dir $Folder $ServiceUser }
$id = Get-RunnerId $Dir $Folder
$Dir = Resolve-RunnerDir 'gitlab' $Dir $Folder $ServiceUser ($Mode -eq 'Docker') ($Action -eq 'Remove') $ContainerOs
$cfgDir = Join-Path -Path $Dir -ChildPath 'config'; $cfg = Join-Path -Path $cfgDir -ChildPath 'config.toml'
$service = "gitlab-runner-$id"
$container = "gitlab-runner-$(Get-SafeName $Name)"
$glImage = 'gitlab/gitlab-runner:latest'
$exe = 'C:\GitLab-Runner\gitlab-runner.exe'

switch ($Action) {
    'Install' {
        Assert-RunnerSpace 'gitlab' $Dir ($Mode -eq 'Docker') ([bool]$NoSpaceCheck)
        if ($Mode -ne 'Docker') { Write-RunAs $RunAs $ServiceUser; Assert-ServiceAccount $ServiceUser $ServicePassword }
        $tags = Get-RunnerLabels -Forge 'gitlab' -Os (Get-LabelOs -Mode $Mode -ContainerOs $ContainerOs) -Mode $Mode; Write-RunnerLabels $tags   # обязательные теги GitLab
        $tokenGiven = [bool]$Token
        $env:RS_GITLAB_TAGS = $tags   # раннер, созданный через API, сразу получает теги (tag_list)
        try { $Token = Resolve-RegToken $Token 'gitlab' (Get-RegTarget 'gitlab' $ri $Url) $Name } finally { Remove-Item -Path Env:\RS_GITLAB_TAGS -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
        Write-Step "Каталог раннера: $Dir (режим $Mode)"
        if (-not $Image) { $Image = if ($Mode -eq 'Docker') { 'alpine:latest' } else { 'mcr.microsoft.com/windows/servercore:ltsc2022' } }
        $env:CI_SERVER_TOKEN = $Token   # токен — через окружение, а не аргументом командной строки
        $reg = @('register','--non-interactive','--url',$Url,'--executor',$Executor,'--description',$Name)
        if ($Executor -eq 'shell' -and $Mode -eq 'Native') { $reg += @('--shell','powershell') }
        if ($Executor -like 'docker*') { $reg += @('--docker-image',$Image) }
        $reg += Get-GitLabTagArgs -Token $Token -Tags $tags   # старый токен регистрации: теги и задания без тегов
        if ($Token.StartsWith('glrt-') -and $tokenGiven) { Write-Warn "$(L 'Токен glrt-... создан в GitLab заранее: GitLab не принимает теги при регистрации. Добавьте их в настройках раннера в GitLab' 'The glrt-... token was created in GitLab beforehand: GitLab does not accept tags at registration. Add them in the runner settings in GitLab'): $tags" }
        if ($Mode -eq 'Native') {
            if ($Executor -eq 'docker') { throw 'Для нативного режима используйте executor shell или docker-windows' }
            if ($Executor -eq 'docker-windows') { Assert-WinContainerLicense; Assert-Docker }   # нужен Docker Desktop в режиме Windows-контейнеров; без него — executor shell
            if (-not (Test-Path -Path $exe)) {
                New-Item -ItemType Directory -Force -Path (Split-Path -Path $exe) | Out-Null
                $arch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Save-File "https://gitlab-runner-downloads.s3.amazonaws.com/latest/binaries/gitlab-runner-windows-$arch.exe" $exe
            }
            Grant-DirAccess $Dir $ServiceUser
            & $exe @reg --config $cfg;  if ($LASTEXITCODE) { throw 'register не удался' }
            Remove-Item -Path Env:\CI_SERVER_TOKEN -ErrorAction SilentlyContinue
            $inst = @('install','--service',$service,'--working-directory',$Dir,'--config',$cfg)
            if ($ServiceUser) { $inst += @('--user',$ServiceUser); if ($ServicePassword) { $inst += @('--password',$ServicePassword) } }
            & $exe @inst;               if ($LASTEXITCODE) { Write-Warn 'Служба уже установлена' }
            if ($RunAs -eq 'Virtual') {
                # служба ставится от LocalSystem и переводится на виртуальную учётку NT SERVICE\<служба>
                Set-ServiceAccount -Service $service -Account "NT SERVICE\$service" -Full @($Dir) -Read @((Split-Path -Path $exe))
                [void](Invoke-NativeText { & $exe stop --service $service })
                if ($Executor -eq 'docker-windows') {
                    try { Add-LocalGroupMember -Group 'docker-users' -Member "NT SERVICE\$service" -ErrorAction Stop } catch { Write-Warn "docker-users: $($_.Exception.Message)" }
                    Write-Warn (L "NT SERVICE\$service в группе docker-users: доступ к Docker по сути равен правам администратора" "NT SERVICE\$service is in docker-users: Docker access effectively equals admin rights")
                }
            } else { $script:RunAsAccount = $(if ($RunAs -eq 'System') { 'NT AUTHORITY\SYSTEM' } else { $ServiceUser }) }
            & $exe start --service $service; if ($LASTEXITCODE) { throw 'start не удался' }
            Set-Marker $Dir 'native'; Write-Step "Готово: служба $service"
        } else {
            if ($Executor -eq 'docker-windows') { throw 'В Docker-режиме используйте executor shell или docker' }
            if ($ContainerOs -eq 'Windows') {
                if ($Executor -ne 'shell') { throw 'Для Windows-контейнера доступен только executor shell (PowerShell внутри контейнера)' }
                Assert-Docker 'windows'
                Write-Step 'Собираю образ gl-runner-win (Windows-контейнер)'
                New-Item -ItemType Directory -Force -Path "$Dir\build", "$Dir\data" | Out-Null
                Copy-Item -Path (Join-Path -Path $PSScriptRoot -ChildPath '..\docker\gitlab-runner-windows\*') -Destination "$Dir\build" -Force
                $garch = if ((Get-RunnerArch) -eq 'arm64') { 'arm64' } else { 'amd64' }
                Invoke-Docker build -t gl-runner-win --build-arg "ARCH=$garch" "$Dir\build"
                Write-EnvFile "$Dir\.env" @("CI_SERVER_URL=$Url","CI_SERVER_TOKEN=$Token","RUNNER_NAME=$Name","RUNNER_TAGS=$tags")
                [void](Invoke-NativeText { & docker rm -f $container })
                Invoke-Docker run -d --name $container --restart unless-stopped --env-file "$Dir\.env" -v "$Dir\data:C:\data" gl-runner-win
                Set-Marker $Dir 'docker' $container; Write-Step "Готово: docker logs -f $container"
                Remove-Item -Path Env:\CI_SERVER_TOKEN -ErrorAction SilentlyContinue
                return
            }
            Assert-Docker 'linux'
            Invoke-Docker run --rm -e CI_SERVER_TOKEN -v "${cfgDir}:/etc/gitlab-runner" $glImage @reg
            $run = @('run','-d','--name',$container,'--restart','unless-stopped','-v',"${cfgDir}:/etc/gitlab-runner")
            if ($Executor -eq 'docker') {
                if ($DockerSocket) { $run += @('-v','/var/run/docker.sock:/var/run/docker.sock') }
                else { Write-Warn 'docker.sock не проброшен (нужен -DockerSocket): executor docker не сможет запускать задания' }
            }
            [void](Invoke-NativeText { & docker rm -f $container })
            Invoke-Docker @run $glImage
            Set-Marker $Dir 'docker' $container; Write-Step "Готово: docker logs -f $container"
        }
    }
    'Remove' {
        if (-not (Test-Path -Path $Dir)) { throw "Каталог $Dir не найден" }
        if ((Get-Marker $Dir 'MODE') -eq 'docker') {
            $c = Get-Marker $Dir 'CONTAINER'
            if (Test-DockerReady) {
                docker exec $c gitlab-runner unregister --all-runners
                docker rm -f $c | Out-Null
            } else { Write-Warn "Docker не установлен или не запущен: контейнер $c не остановлен, регистрацию удалите вручную в веб-интерфейсе" }
        } else {
            & $exe stop --service $service; & $exe unregister --all-runners --config $cfg; & $exe uninstall --service $service
        }
        Write-Step (L 'Раннер удалён' 'Runner removed')
        Remove-RunnerDir $Dir ([bool]$Purge)
    }
}
