# Работа с репозиторием по ссылке и API площадок (GitHub, GitLab, Gitea/Forgejo). Подключается из Common.ps1,
# а для одноразовых (ephemeral) раннеров копируется в %ProgramData%\runner-setup и подключается циклом раннера.
# Секреты не попадают в командную строку: личный токен (PAT) — из $env:RUNNER_API_TOKEN, запросы — Invoke-WebRequest в этом же процессе.
#
#   ConvertFrom-RepoRef ССЫЛКА|owner/repo|ORG [github|gitlab|gitea] [repo|org] → @{ Ok; Err; Plat; Server; Path; Url; Name; Kind }
#   Get-ForgeAuthKind ПЛОЩАДКА СЕРВЕР                         → 'api' | 'gh' | 'reg' | ''
#   Test-ForgeAccess ПЛОЩАДКА СЕРВЕР ПУТЬ                      → '' (доступ есть) или текст ошибки
#   Get-ForgeRegToken ПЛОЩАДКА СЕРВЕР ПУТЬ [ИМЯ] [ВИД]         → токен self-hosted раннера ($env:RUNNER_TOKEN, если задан; иначе API / gh)
#   Get-ForgeApiToken ПЛОЩАДКА СЕРВЕР                          → личный токен (PAT) для перерегистрации ($env:RUNNER_API_TOKEN или вход gh)
#   Remove-ForgeRunner ПЛОЩАДКА СЕРВЕР ПУТЬ ИМЯ                → снять регистрацию по имени (GitHub, Gitea)
#
# Организация (GitHub, Gitea/Forgejo) или группа (GitLab) вместо репозитория — раннер уровня организации. Признак —
# Kind = 'org' последнего ConvertFrom-RepoRef ($script:ForgeKind) или путь без «/» (так работает и копия в одноразовой задаче).

function Get-ForgeText([string]$ru, [string]$en) { if ($env:MENU_LANG -eq 'en') { $en } else { $ru } }

# Внешняя программа с перехватом stderr. В Windows PowerShell 5.1 при $ErrorActionPreference = 'Stop' первая строка
# stderr под 2>&1, 2>$null или *>$null становится исключением NativeCommandError; здесь stderr — обычные строки.
#   Invoke-NativeText { & gh auth token } [-NoStderr] → строки вывода (stderr — тоже, без -NoStderr); код — в $LASTEXITCODE
# Блок видит переменные вызывающей функции; имя параметра необычное, чтобы их не перекрыть.
function Invoke-NativeText([scriptblock]$NativeBlock, [switch]$NoStderr) {
    $ErrorActionPreference = 'Continue'
    if ($NoStderr) { & $NativeBlock 2>$null | ForEach-Object -Process { [string]$_ } }
    else { & $NativeBlock 2>&1 | ForEach-Object -Process { [string]$_ } }
}

# Имя раннера из пути: строчная латиница, цифры и тире (owner/My.Repo → owner-my-repo)
function Get-RepoRunnerName([string]$Path) {
    $s = $Path.ToLowerInvariant() -replace '[/._ ]', '-' -replace '[^a-z0-9-]', '' -replace '-+', '-'
    $s = $s.Trim('-'); if ($s.Length -gt 64) { $s = $s.Substring(0, 64).TrimEnd('-') }
    return $s
}
function Get-RepoPlatByHost([string]$HostName) {
    $h = ($HostName.ToLowerInvariant() -split ':')[0]
    if ($h -in 'github.com', 'www.github.com' -or $h -like '*.ghe.com') { return 'github' }
    if ($h -like '*gitlab*') { return 'gitlab' }
    if ($h -in 'gitea.com', 'codeberg.org' -or $h -like '*gitea*' -or $h -like '*forgejo*') { return 'gitea' }
    if ($h -like '*github*') { return 'github' }
    return ''
}
# Площадка по ответу API (свой сервер с «безликим» именем)
function Get-RepoPlatByProbe([string]$Server) {
    try { $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri "$Server/api/v1/version"; if ($r.Content -match '"version"') { return 'gitea' } } catch { }
    try { $null = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri "$Server/api/v4/version"; return 'gitlab' }
    catch { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { return 'gitlab' } }
    try { $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri "$Server/api/v3/meta"; if ($r.Content -match 'installed_version') { return 'github' } } catch { }
    return ''
}

function ConvertFrom-RepoRef([string]$Ref, [string]$Hint = '', [string]$Want = '') {
    $o = @{ Ok = $false; Err = ''; Plat = ''; Server = ''; Path = ''; Url = ''; Name = ''; Kind = 'repo' }
    $script:ForgeKind = 'repo'
    if ($Hint -eq 'auto') { $Hint = '' }
    if ($Want -eq 'auto') { $Want = '' }
    $Ref = ([string]$Ref).Trim()
    if (-not $Ref) { $o.Err = Get-ForgeText 'Укажите ссылку на репозиторий или организацию (owner/repo, ORG)' 'Enter a repository or organization link (owner/repo, ORG)'; return $o }
    $scheme = 'https'; $hostName = ''; $path = ''
    if ($Ref -match '^(https?)://([^/@]+@)?([^/]+)(/.*)?$') { $scheme = $Matches[1]; $hostName = $Matches[3]; $path = ([string]$Matches[4]).TrimStart('/') }
    elseif ($Ref -match '^ssh://([^@/]+@)?([^/:]+)(:[0-9]+)?/(.+)$') { $hostName = $Matches[2]; $path = $Matches[4] }
    elseif ($Ref -match '^[A-Za-z0-9._-]+@([^:/]+):(.+)$') { $hostName = $Matches[1]; $path = $Matches[2] }
    elseif ($Ref -match '^([A-Za-z0-9.-]+\.[A-Za-z]{2,}(:[0-9]+)?)/(.+)$') { $hostName = $Matches[1]; $path = $Matches[3] }
    else { $path = $Ref }
    $path = ($path -split '[?#]')[0].TrimEnd('/')
    $i = $path.IndexOf('/-/'); if ($i -ge 0) { $path = $path.Substring(0, $i) }   # GitLab: дальше — страницы репозитория
    if ($path.EndsWith('.git')) { $path = $path.Substring(0, $path.Length - 4) }
    if ($hostName) {
        $det = Get-RepoPlatByHost $hostName
        if ($det -and $Hint -and $Hint -ne $det) { $o.Err = Get-ForgeText "Ссылка ведёт на $det, а выбран $Hint" "The link points to $det, but $Hint is selected"; return $o }
        $o.Plat = $det; if (-not $o.Plat) { $o.Plat = $Hint }
        if (-not $o.Plat) { $o.Plat = Get-RepoPlatByProbe "${scheme}://$hostName" }
        if (-not $o.Plat) { $o.Err = Get-ForgeText "По ссылке не понять, какой это сервис ($hostName): выберите GitHub, GitLab или Gitea" "Cannot tell the service from the link ($hostName): choose GitHub, GitLab or Gitea"; return $o }
    } else {
        $o.Plat = $(if ($Hint) { $Hint } else { 'github' })
        $hostName = @{ github = 'github.com'; gitlab = 'gitlab.com'; gitea = 'gitea.com' }[$o.Plat]
    }
    if ($o.Plat -notin 'github', 'gitlab', 'gitea') { $o.Err = "$(Get-ForgeText 'Неизвестная площадка' 'Unknown service'): $($o.Plat)"; return $o }
    $seg = @($path -split '/' | Where-Object -FilterScript { $_ -ne '' })
    # Организация: один сегмент (ORG) или страница организации (GitHub /orgs/ORG, Gitea /org/ORG, GitLab /groups/ГРУППА)
    $first = $(if ($seg.Count) { $seg[0] } else { '' })
    if ($seg.Count -ge 2 -and (($o.Plat -eq 'github' -and $first -in 'orgs', 'organizations') -or ($o.Plat -eq 'gitea' -and $first -eq 'org'))) { $o.Kind = 'org'; $seg = @($seg[1]) }
    elseif ($seg.Count -ge 2 -and $o.Plat -eq 'gitlab' -and $first -eq 'groups') { $o.Kind = 'org'; $seg = @($seg | Select-Object -Skip 1) }
    elseif ($seg.Count -eq 1) { $o.Kind = 'org' }
    if ($Want -eq 'org') { $o.Kind = 'org' }
    if ($o.Kind -eq 'org') {
        if (-not $seg.Count) { $o.Err = Get-ForgeText 'Укажите ссылку на репозиторий или организацию (owner/repo, ORG)' 'Enter a repository or organization link (owner/repo, ORG)'; return $o }
        $path = $(if ($o.Plat -eq 'gitlab') { $seg -join '/' } else { $seg[0] })
    } else {
        if ($seg.Count -lt 2) { $o.Err = $(if ($o.Plat -eq 'gitlab') { Get-ForgeText 'Нужен путь вида группа/проект' 'A path of the form group/project is needed' } else { Get-ForgeText 'Нужен путь вида владелец/репозиторий' 'A path of the form owner/repo is needed' }); return $o }
        if ($o.Plat -ne 'gitlab') { $path = "$($seg[0])/$($seg[1])"; if ($path.EndsWith('.git')) { $path = $path.Substring(0, $path.Length - 4) } } else { $path = $seg -join '/' }
    }
    if ($path -cnotmatch '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$') { $o.Err = "$(Get-ForgeText 'Недопустимые символы в пути' 'Invalid characters in the path'): $path"; return $o }
    $o.Path = $path; $o.Server = "${scheme}://$hostName"; $o.Url = "$($o.Server)/$path"; $o.Name = Get-RepoRunnerName $path
    # GitLab: ссылка на группу с подгруппами неотличима от ссылки на проект, поэтому для группы — однозначная /groups/…
    if ($o.Kind -eq 'org' -and $o.Plat -eq 'gitlab') { $o.Url = "$($o.Server)/groups/$path" }
    $script:ForgeKind = $o.Kind
    if (-not $o.Name) { $o.Err = Get-ForgeText 'Из пути не получилось имя раннера (нужны латинские буквы или цифры)' 'Could not derive a runner name from the path (Latin letters or digits needed)'; return $o }
    $o.Ok = $true; return $o
}

# Сервер и путь из ссылки регистрации (https://host/owner[/repo])
function Split-RegUrl([string]$Url) {
    $u = $Url.TrimEnd('/'); if ($u.EndsWith('.git')) { $u = $u.Substring(0, $u.Length - 4) }
    if ($u -match '^(https?://[^/]+)/?(.*)$') { return @{ Server = $Matches[1]; Path = $Matches[2] } }
    return @{ Server = $u; Path = '' }
}

# ── HTTP ──
function Get-GhApiBase([string]$Server) { if ($Server -match '^https?://github\.com$') { 'https://api.github.com' } else { "$Server/api/v3" } }
function Get-GhHost([string]$Server) { ($Server -replace '^https?://', '').Split('/')[0] }
# Запрос к API: @{ Code; Body (объект или $null); Text }
function Invoke-ForgeApi([string]$Method, [string]$Url, [string]$Scheme, [hashtable]$Form = $null) {
    $h = @{ Authorization = "$Scheme $env:RUNNER_API_TOKEN"; Accept = 'application/json'; 'User-Agent' = 'runner-setup' }
    $p = @{ Method = $Method; Uri = $Url; Headers = $h; UseBasicParsing = $true; TimeoutSec = 30 }
    if ($Form) { $p.Body = $Form }
    try {
        $r = Invoke-WebRequest @p
        $b = $null; try { $b = $r.Content | ConvertFrom-Json } catch { }
        return @{ Code = [int]$r.StatusCode; Body = $b; Text = $r.Content }
    } catch {
        $code = 0; if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        return @{ Code = $code; Body = $null; Text = $_.Exception.Message }
    }
}
function Get-ForgeHttpError($R) {
    switch ($R.Code) {
        0 { Get-ForgeText 'сервер недоступен' 'server unreachable' }
        401 { Get-ForgeText 'токен не принят (401)' 'token rejected (401)' }
        403 { Get-ForgeText 'недостаточно прав (403): нужен доступ администратора/maintainer к репозиторию или владельца/администратора организации' 'insufficient rights (403): admin/maintainer access to the repository or owner/admin of the organization is needed' }
        404 { Get-ForgeText 'репозиторий или организация не найдены, либо нет доступа (404)' 'repository or organization not found, or no access (404)' }
        default { "HTTP $($R.Code) $($R.Text)" }
    }
}
function Test-GhLoggedIn([string]$Server) {
    if (-not (Get-Command -Name gh -ErrorAction SilentlyContinue)) { return $false }
    [void](Invoke-NativeText { & gh auth status --hostname (Get-GhHost $Server) })
    return ($LASTEXITCODE -eq 0)
}
function Get-ForgeAuthKind([string]$Plat, [string]$Server) {
    if ($env:RUNNER_API_TOKEN) { return 'api' }
    if ($Plat -eq 'github' -and (Test-GhLoggedIn $Server)) { return 'gh' }
    if ($env:RUNNER_TOKEN) { return 'reg' }
    return ''
}
# Путь — организация/группа? (Kind 'org' последнего разбора или путь без «/»)
function Test-ForgeOrg([string]$Path) { return ($script:ForgeKind -eq 'org' -or -not $Path.Contains('/')) }
function Get-ForgeEndpoint([string]$Path) { if (Test-ForgeOrg $Path) { "orgs/$Path" } else { "repos/$Path" } }

# Права на раннеры организации: GitHub — владелец (classic PAT admin:org; fine-grained — Self-hosted runners: Read and write;
# gh auth refresh -s admin:org); Gitea — владелец/администратор (write:organization); GitLab — роль Owner в группе (create_runner)
function Get-OrgNeedText([string]$Plat) {
    switch ($Plat) {
        'github' { Get-ForgeText 'нужен владелец организации: classic PAT с admin:org, fine-grained — Self-hosted runners: Read and write (gh: gh auth refresh -s admin:org)' 'organization owner needed: classic PAT with admin:org, fine-grained — Self-hosted runners: Read and write (gh: gh auth refresh -s admin:org)' }
        'gitea' { Get-ForgeText 'нужен владелец или администратор организации, права токена write:organization' 'organization owner or admin needed, token scope write:organization' }
        default { Get-ForgeText 'нужна роль Owner в группе и scope create_runner' 'the Owner role in the group and the create_runner scope are needed' }
    }
}
function Test-ForgeOrgAccess([string]$Plat, [string]$Server, [string]$Org) {
    $patErr = Get-ForgeText 'Проверка личного токена (PAT)' 'Personal access token (PAT) check'
    $orgWord = $(if ($Plat -eq 'gitlab') { Get-ForgeText 'Группа' 'Group' } else { Get-ForgeText 'Организация' 'Organization' })
    switch (Get-ForgeAuthKind $Plat $Server) {
        'gh' {
            $out = @(Invoke-NativeText { & gh api --hostname (Get-GhHost $Server) "orgs/$Org/actions/runners" --jq .total_count })
            if ($LASTEXITCODE) { return "gh: $(@($out)[-1]) - $(Get-OrgNeedText 'github')" }
            return ''
        }
        'api' {
            switch ($Plat) {
                'github' {
                    $r = Invoke-ForgeApi GET "$(Get-GhApiBase $Server)/orgs/$Org/actions/runners?per_page=1" Bearer
                    if ($r.Code -eq 200) { return '' }
                    if ($r.Code -eq 404) { return (Get-ForgeText "Организация $Org не найдена или нет доступа (404). У личного аккаунта GitHub раннеров уровня аккаунта нет: укажите репозиторий" "Organization $Org not found or no access (404). A personal GitHub account has no account-level runners: enter a repository") }
                    if ($r.Code -eq 401) { return "${patErr}: $(Get-ForgeHttpError $r)" }
                    return "$orgWord ${Org}: $(Get-OrgNeedText 'github') (HTTP $($r.Code))"
                }
                'gitea' {
                    $u = Invoke-ForgeApi GET "$Server/api/v1/user" token
                    if ($u.Code -ne 200 -or -not $u.Body -or -not $u.Body.login) { return "${patErr}: $(Get-ForgeHttpError $u)" }
                    $r = Invoke-ForgeApi GET "$Server/api/v1/users/$($u.Body.login)/orgs/$Org/permissions" token
                    if ($r.Code -ne 200) { return "$orgWord ${Org}: $(Get-ForgeHttpError $r)" }
                    if ($r.Body -and ($r.Body.is_owner -or $r.Body.is_admin)) { return '' }
                    return "$orgWord ${Org}: $(Get-OrgNeedText 'gitea')"
                }
                'gitlab' {
                    $u = Invoke-ForgeApi GET "$Server/api/v4/user" Bearer
                    if ($u.Code -ne 200 -or -not $u.Body -or -not $u.Body.id) { return "${patErr}: $(Get-ForgeHttpError $u)" }
                    $r = Invoke-ForgeApi GET "$Server/api/v4/groups/$([uri]::EscapeDataString($Org))/members/all/$($u.Body.id)" Bearer
                    if ($r.Code -ne 200) { return "$orgWord ${Org}: $(Get-ForgeHttpError $r)" }
                    if ($r.Body -and [int]$r.Body.access_level -ge 50) { return '' }
                    return "$orgWord ${Org}: $(Get-OrgNeedText 'gitlab')"
                }
            }
        }
        'reg' { return '' }
        default { return (Get-ForgeText 'Нужен личный токен (PAT), вход в gh (только GitHub) или токен self-hosted раннера' 'A personal access token (PAT), a gh login (GitHub only) or a self-hosted runner token is needed') }
    }
}

function Test-ForgeAccess([string]$Plat, [string]$Server, [string]$Path) {
    if (Test-ForgeOrg $Path) { return (Test-ForgeOrgAccess $Plat $Server $Path) }
    switch (Get-ForgeAuthKind $Plat $Server) {
        'gh' {
            $adm = @(Invoke-NativeText { & gh api --hostname (Get-GhHost $Server) "repos/$Path" --jq .permissions.admin })
            if ($LASTEXITCODE) { return "gh: $(@($adm)[-1])" }
            if ("$adm".Trim() -ne 'true') { return (Get-ForgeText "gh: у вашей учётной записи нет прав администратора на $Path" "gh: your account has no admin rights on $Path") }
            return ''
        }
        'api' {
            $r = switch ($Plat) {
                'github' { Invoke-ForgeApi GET "$(Get-GhApiBase $Server)/repos/$Path" Bearer }
                'gitea' { Invoke-ForgeApi GET "$Server/api/v1/repos/$Path" token }
                'gitlab' { Invoke-ForgeApi GET "$Server/api/v4/projects/$([uri]::EscapeDataString($Path))" Bearer }
            }
            if ($r.Code -ne 200) { return "$(Get-ForgeText 'Проверка личного токена (PAT)' 'Personal access token (PAT) check'): $(Get-ForgeHttpError $r)" }
            if ($Plat -ne 'gitlab' -and $r.Body -and $r.Body.permissions -and -not $r.Body.permissions.admin) { return (Get-ForgeText "У токена нет прав администратора на $Path" "The token has no admin rights on $Path") }
            return ''
        }
        'reg' { return '' }
        default { return (Get-ForgeText 'Нужен личный токен (PAT), вход в gh (только GitHub) или токен self-hosted раннера' 'A personal access token (PAT), a gh login (GitHub only) or a self-hosted runner token is needed') }
    }
}

function Get-ForgeRegToken([string]$Plat, [string]$Server, [string]$Path, [string]$Name = 'runner', [string]$Kind = 'registration-token') {
    if ($env:RUNNER_TOKEN) { return $env:RUNNER_TOKEN }
    $ep = Get-ForgeEndpoint $Path; $t = ''; $r = @{ Code = 0; Text = '' }
    switch (Get-ForgeAuthKind $Plat $Server) {
        'gh' { $t = (@(Invoke-NativeText { & gh api --hostname (Get-GhHost $Server) -X POST "$ep/actions/runners/$Kind" --jq .token } -NoStderr) -join '') }
        'api' {
            switch ($Plat) {
                'github' { $r = Invoke-ForgeApi POST "$(Get-GhApiBase $Server)/$ep/actions/runners/$Kind" Bearer }
                'gitea' {
                    $r = Invoke-ForgeApi POST "$Server/api/v1/$ep/actions/runners/registration-token" token   # Gitea 1.24+
                    if ($r.Code -lt 200 -or $r.Code -ge 300) { $r = Invoke-ForgeApi GET "$Server/api/v1/$ep/actions/runners/registration-token" token }
                }
                'gitlab' {
                    # GitLab 16+: создать раннер проекта (или группы) и получить его токен glrt-…
                    $grp = Test-ForgeOrg $Path
                    $ent = $(if ($grp) { 'groups' } else { 'projects' })
                    $pr = Invoke-ForgeApi GET "$Server/api/v4/$ent/$([uri]::EscapeDataString($Path))" Bearer
                    if (-not $pr.Body -or -not $pr.Body.id) { throw "$(if ($grp) { Get-ForgeText 'GitLab: группа не найдена' 'GitLab: group not found' } else { Get-ForgeText 'GitLab: проект не найден' 'GitLab: project not found' }): $(Get-ForgeHttpError $pr)" }
                    $form = @{ description = $Name; tag_list = $env:RS_GITLAB_TAGS; run_untagged = 'true' }   # с тегами — и задания без тегов, как раньше
                    if ($grp) { $form.runner_type = 'group_type'; $form.group_id = [string]$pr.Body.id } else { $form.runner_type = 'project_type'; $form.project_id = [string]$pr.Body.id }
                    $r = Invoke-ForgeApi POST "$Server/api/v4/user/runners" Bearer $form
                }
            }
            if ($r.Body) { $t = [string]$r.Body.token }
        }
        default { throw (Get-ForgeText 'Нет способа получить токен self-hosted раннера' 'No way to get a self-hosted runner token') }
    }
    $t = $t.Trim()
    if (-not $t -or $t -eq 'null') { throw "$(Get-ForgeText 'Не удалось получить токен self-hosted раннера' 'Could not get a self-hosted runner token') ($Plat $Path): $(Get-ForgeHttpError $r)" }
    return $t
}

function Get-ForgeApiToken([string]$Plat, [string]$Server) {
    if ($env:RUNNER_API_TOKEN) { return $env:RUNNER_API_TOKEN }
    if ($Plat -eq 'github' -and (Test-GhLoggedIn $Server)) { return (@(Invoke-NativeText { & gh auth token --hostname (Get-GhHost $Server) } -NoStderr) -join '').Trim() }
    return ''
}

function Remove-ForgeRunner([string]$Plat, [string]$Server, [string]$Path, [string]$Name) {
    if (-not $env:RUNNER_API_TOKEN) { return $false }
    $ep = Get-ForgeEndpoint $Path
    switch ($Plat) { 'github' { $base = "$(Get-GhApiBase $Server)/$ep/actions/runners"; $sch = 'Bearer' } 'gitea' { $base = "$Server/api/v1/$ep/actions/runners"; $sch = 'token' } default { return $false } }
    $r = Invoke-ForgeApi GET "${base}?per_page=100" $sch
    if (-not $r.Body) { return $false }
    $list = if ($r.Body.runners) { $r.Body.runners } else { $r.Body }
    $x = @($list | Where-Object -FilterScript { $_.name -eq $Name }) | Select-Object -First 1
    if (-not $x) { return $false }
    $d = Invoke-ForgeApi DELETE "$base/$($x.id)" $sch
    return ($d.Code -ge 200 -and $d.Code -lt 300)
}
