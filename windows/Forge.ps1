
if (-not (Get-Command -Name T -CommandType Function -ErrorAction SilentlyContinue)) { . (Join-Path -Path $PSScriptRoot -ChildPath 'Lang.ps1') }

function Invoke-NativeText([scriptblock]$NativeBlock, [switch]$NoStderr) {
    $ErrorActionPreference = 'Continue'
    if ($NoStderr) { & $NativeBlock 2>$null | ForEach-Object -Process { [string]$_ } }
    else { & $NativeBlock 2>&1 | ForEach-Object -Process { [string]$_ } }
}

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
    if (-not $Ref) { $o.Err = T forge.enter_repository_or_organization; return $o }
    $scheme = 'https'; $hostName = ''; $path = ''
    if ($Ref -match '^(https?)://([^/@]+@)?([^/]+)(/.*)?$') { $scheme = $Matches[1]; $hostName = $Matches[3]; $path = ([string]$Matches[4]).TrimStart('/') }
    elseif ($Ref -match '^ssh://([^@/]+@)?([^/:]+)(:[0-9]+)?/(.+)$') { $hostName = $Matches[2]; $path = $Matches[4] }
    elseif ($Ref -match '^[A-Za-z0-9._-]+@([^:/]+):(.+)$') { $hostName = $Matches[1]; $path = $Matches[2] }
    elseif ($Ref -match '^([A-Za-z0-9.-]+\.[A-Za-z]{2,}(:[0-9]+)?)/(.+)$') { $hostName = $Matches[1]; $path = $Matches[3] }
    else { $path = $Ref }
    $path = ($path -split '[?#]')[0].TrimEnd('/')
    $i = $path.IndexOf('/-/'); if ($i -ge 0) { $path = $path.Substring(0, $i) }
    if ($path.EndsWith('.git')) { $path = $path.Substring(0, $path.Length - 4) }
    if ($hostName) {
        $det = Get-RepoPlatByHost $hostName
        if ($det -and $Hint -and $Hint -ne $det) { $o.Err = T forge.link_points_but_selected "$det" "$Hint"; return $o }
        $o.Plat = $det; if (-not $o.Plat) { $o.Plat = $Hint }
        if (-not $o.Plat) { $o.Plat = Get-RepoPlatByProbe "${scheme}://$hostName" }
        if (-not $o.Plat) { $o.Err = T forge.cannot_tell_service_from "$hostName"; return $o }
    } else {
        $o.Plat = $(if ($Hint) { $Hint } else { 'github' })
        $hostName = @{ github = 'github.com'; gitlab = 'gitlab.com'; gitea = 'gitea.com' }[$o.Plat]
    }
    if ($o.Plat -notin 'github', 'gitlab', 'gitea') { $o.Err = "$(T forge.unknown_service): $($o.Plat)"; return $o }
    $seg = @($path -split '/' | Where-Object -FilterScript { $_ -ne '' })
    $first = $(if ($seg.Count) { $seg[0] } else { '' })
    if ($seg.Count -ge 2 -and (($o.Plat -eq 'github' -and $first -in 'orgs', 'organizations') -or ($o.Plat -eq 'gitea' -and $first -eq 'org'))) { $o.Kind = 'org'; $seg = @($seg[1]) }
    elseif ($seg.Count -ge 2 -and $o.Plat -eq 'gitlab' -and $first -eq 'groups') { $o.Kind = 'org'; $seg = @($seg | Select-Object -Skip 1) }
    elseif ($seg.Count -eq 1) { $o.Kind = 'org' }
    if ($Want -eq 'org') { $o.Kind = 'org' }
    if ($o.Kind -eq 'org') {
        if (-not $seg.Count) { $o.Err = T forge.enter_repository_or_organization; return $o }
        $path = $(if ($o.Plat -eq 'gitlab') { $seg -join '/' } else { $seg[0] })
    } else {
        if ($seg.Count -lt 2) { $o.Err = $(if ($o.Plat -eq 'gitlab') { T forge.path_form_group_project } else { T forge.path_form_owner_repo }); return $o }
        if ($o.Plat -ne 'gitlab') { $path = "$($seg[0])/$($seg[1])"; if ($path.EndsWith('.git')) { $path = $path.Substring(0, $path.Length - 4) } } else { $path = $seg -join '/' }
    }
    if ($path -cnotmatch '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$') { $o.Err = "$(T forge.invalid_characters_path): $path"; return $o }
    $o.Path = $path; $o.Server = "${scheme}://$hostName"; $o.Url = "$($o.Server)/$path"; $o.Name = Get-RepoRunnerName $path
    if ($o.Kind -eq 'org' -and $o.Plat -eq 'gitlab') { $o.Url = "$($o.Server)/groups/$path" }
    $script:ForgeKind = $o.Kind
    if (-not $o.Name) { $o.Err = T forge.could_not_derive_runner; return $o }
    $o.Ok = $true; return $o
}

function Split-RegUrl([string]$Url) {
    $u = $Url.TrimEnd('/'); if ($u.EndsWith('.git')) { $u = $u.Substring(0, $u.Length - 4) }
    if ($u -match '^(https?://[^/]+)/?(.*)$') { return @{ Server = $Matches[1]; Path = $Matches[2] } }
    return @{ Server = $u; Path = '' }
}

function Get-GhApiBase([string]$Server) { if ($Server -match '^https?://github\.com$') { 'https://api.github.com' } else { "$Server/api/v3" } }
function Get-GhHost([string]$Server) { ($Server -replace '^https?://', '').Split('/')[0] }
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
        0 { T forge.server_unreachable }
        401 { T forge.token_rejected_401 }
        403 { T forge.insufficient_rights_403_admin }
        404 { T forge.repository_or_organization_not }
        default { "HTTP $($R.Code) $($R.Text)" }
    }
}
function Test-GhLoggedIn([string]$Server) {
    if (-not (Get-Command -Name gh -ErrorAction SilentlyContinue)) { return $false }
    [void](Invoke-NativeText { & gh auth status --hostname (Get-GhHost $Server) })
    return ($LASTEXITCODE -eq 0)
}
function Test-GhAppSet { return [bool]($env:RUNNER_APP_ID -and ($env:RUNNER_APP_KEY -or $env:RUNNER_APP_KEY_FILE)) }
function ConvertTo-Base64Url([byte[]]$Bytes) { return ([Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')) }
function Read-DerItem([byte[]]$B, [ref]$Pos) {
    $tag = $B[$Pos.Value]; $Pos.Value++
    $len = [int]$B[$Pos.Value]; $Pos.Value++
    if ($len -band 0x80) { $n = $len -band 0x7f; $len = 0; for ($i = 0; $i -lt $n; $i++) { $len = ($len -shl 8) -bor $B[$Pos.Value]; $Pos.Value++ } }
    $start = $Pos.Value
    return @{ Tag = $tag; Start = $start; Len = $len }
}
function Get-RsaFromPem([string]$Pem) {
    $b64 = ($Pem -split "`r?`n" | Where-Object -FilterScript { $_ -and $_ -notmatch '^-----' }) -join ''
    [byte[]]$der = [Convert]::FromBase64String($b64)
    $pos = 0
    $seq = Read-DerItem $der ([ref]$pos)
    $ver = Read-DerItem $der ([ref]$pos); $pos = $ver.Start + $ver.Len
    $nx = Read-DerItem $der ([ref]$pos)
    if ($nx.Tag -eq 0x30) {
        $pos = $nx.Start + $nx.Len
        $oct = Read-DerItem $der ([ref]$pos)
        [byte[]]$der = $der[$oct.Start..($oct.Start + $oct.Len - 1)]
        $pos = 0; $seq = Read-DerItem $der ([ref]$pos); $ver = Read-DerItem $der ([ref]$pos); $pos = $ver.Start + $ver.Len
    } else { $pos = $ver.Start + $ver.Len }
    $parts = @()
    for ($i = 0; $i -lt 8; $i++) {
        $it = Read-DerItem $der ([ref]$pos)
        [byte[]]$v = $der[$it.Start..($it.Start + $it.Len - 1)]
        if ($v.Length -gt 1 -and $v[0] -eq 0) { [byte[]]$v = $v[1..($v.Length - 1)] }
        $parts += , $v
        $pos = $it.Start + $it.Len
    }
    $pad = { param([byte[]]$x, [int]$n) if ($x.Length -ge $n) { return , $x }; [byte[]]$r = New-Object -TypeName byte[] -ArgumentList $n; [Array]::Copy($x, 0, $r, $n - $x.Length, $x.Length); return , $r }
    $h = [int][Math]::Ceiling($parts[0].Length / 2)
    $rp = New-Object -TypeName System.Security.Cryptography.RSAParameters
    $rp.Modulus = $parts[0]; $rp.Exponent = $parts[1]; $rp.D = (& $pad $parts[2] $parts[0].Length)
    $rp.P = (& $pad $parts[3] $h); $rp.Q = (& $pad $parts[4] $h); $rp.DP = (& $pad $parts[5] $h); $rp.DQ = (& $pad $parts[6] $h); $rp.InverseQ = (& $pad $parts[7] $h)
    $rsa = New-Object -TypeName System.Security.Cryptography.RSACryptoServiceProvider
    $rsa.ImportParameters($rp)
    return $rsa
}
function Get-GhAppJwt {
    $pem = $(if ($env:RUNNER_APP_KEY) { $env:RUNNER_APP_KEY } else { [IO.File]::ReadAllText($env:RUNNER_APP_KEY_FILE) })
    $rsa = try { Get-RsaFromPem $pem } catch { throw (T forge.app_key_invalid) }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $enc = New-Object -TypeName Text.UTF8Encoding -ArgumentList $false
    $hd = ConvertTo-Base64Url ($enc.GetBytes('{"alg":"RS256","typ":"JWT"}'))
    $pl = ConvertTo-Base64Url ($enc.GetBytes(('{{"iat":{0},"exp":{1},"iss":"{2}"}}' -f ($now - 60), ($now + 540), $env:RUNNER_APP_ID)))
    $sig = $rsa.SignData($enc.GetBytes("$hd.$pl"), [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $rsa.Dispose()
    return "$hd.$pl.$(ConvertTo-Base64Url $sig)"
}
function Set-GhAppToken([string]$Plat, [string]$Server, [string]$Path) {
    if ($Plat -ne 'github' -or $env:RUNNER_API_TOKEN -or -not (Test-GhAppSet)) { return }
    $jwt = Get-GhAppJwt; $base = Get-GhApiBase $Server
    $env:RUNNER_API_TOKEN = $jwt
    try {
        $r = Invoke-ForgeApi GET "$base/$(Get-ForgeEndpoint $Path)/installation" Bearer
        if ($r.Code -ne 200 -or -not $r.Body -or -not $r.Body.id) { throw "$(T forge.app_not_installed $Path) (HTTP $($r.Code))" }
        $t = Invoke-ForgeApi POST "$base/app/installations/$($r.Body.id)/access_tokens" Bearer
        if (-not $t.Body -or -not $t.Body.token) { throw "$(T forge.app_token_failed) (HTTP $($t.Code))" }
        $env:RUNNER_API_TOKEN = [string]$t.Body.token
    } catch { Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue; throw }
}
function Get-ForgeAuthKind([string]$Plat, [string]$Server) {
    if ($env:RUNNER_API_TOKEN) { return 'api' }
    if ($Plat -eq 'github' -and (Test-GhAppSet)) { return 'api' }
    if ($Plat -eq 'github' -and (Test-GhLoggedIn $Server)) { return 'gh' }
    if ($env:RUNNER_TOKEN) { return 'reg' }
    return ''
}
function Test-ForgeOrg([string]$Path) { return ($script:ForgeKind -eq 'org' -or -not $Path.Contains('/')) }
function Get-ForgeEndpoint([string]$Path) { if (Test-ForgeOrg $Path) { "orgs/$Path" } else { "repos/$Path" } }

function Get-OrgNeedText([string]$Plat) {
    switch ($Plat) {
        'github' { T forge.organization_owner_needed_classic }
        'gitea' { T forge.organization_owner_or_admin }
        default { T forge.owner_role_group_create }
    }
}
function Test-ForgeOrgAccess([string]$Plat, [string]$Server, [string]$Org) {
    $patErr = T forge.personal_access_token_pat
    $orgWord = $(if ($Plat -eq 'gitlab') { T forge.group } else { T forge.organization })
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
                    if ($r.Code -eq 404) { return (T forge.organization_not_found_or "$Org") }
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
        default { return (T forge.personal_access_token_pat_2) }
    }
}

function Test-ForgeAccess([string]$Plat, [string]$Server, [string]$Path) {
    try { Set-GhAppToken $Plat $Server $Path } catch { return $_.Exception.Message }
    if (Test-ForgeOrg $Path) { return (Test-ForgeOrgAccess $Plat $Server $Path) }
    switch (Get-ForgeAuthKind $Plat $Server) {
        'gh' {
            $adm = @(Invoke-NativeText { & gh api --hostname (Get-GhHost $Server) "repos/$Path" --jq .permissions.admin })
            if ($LASTEXITCODE) { return "gh: $(@($adm)[-1])" }
            if ("$adm".Trim() -ne 'true') { return (T forge.gh_your_account_has "$Path") }
            return ''
        }
        'api' {
            $r = switch ($Plat) {
                'github' { Invoke-ForgeApi GET "$(Get-GhApiBase $Server)/repos/$Path" Bearer }
                'gitea' { Invoke-ForgeApi GET "$Server/api/v1/repos/$Path" token }
                'gitlab' { Invoke-ForgeApi GET "$Server/api/v4/projects/$([uri]::EscapeDataString($Path))" Bearer }
            }
            if ($r.Code -ne 200) { return "$(T forge.personal_access_token_pat): $(Get-ForgeHttpError $r)" }
            if ($Plat -ne 'gitlab' -and $r.Body -and $r.Body.permissions -and -not $r.Body.permissions.admin) { return (T forge.token_has_no_admin "$Path") }
            return ''
        }
        'reg' { return '' }
        default { return (T forge.personal_access_token_pat_2) }
    }
}

function Get-ForgeRegToken([string]$Plat, [string]$Server, [string]$Path, [string]$Name = 'runner', [string]$Kind = 'registration-token') {
    if ($env:RUNNER_TOKEN) { return $env:RUNNER_TOKEN }
    Set-GhAppToken $Plat $Server $Path
    $ep = Get-ForgeEndpoint $Path; $t = ''; $r = @{ Code = 0; Text = '' }
    switch (Get-ForgeAuthKind $Plat $Server) {
        'gh' { $t = (@(Invoke-NativeText { & gh api --hostname (Get-GhHost $Server) -X POST "$ep/actions/runners/$Kind" --jq .token } -NoStderr) -join '') }
        'api' {
            switch ($Plat) {
                'github' { $r = Invoke-ForgeApi POST "$(Get-GhApiBase $Server)/$ep/actions/runners/$Kind" Bearer }
                'gitea' {
                    $r = Invoke-ForgeApi POST "$Server/api/v1/$ep/actions/runners/registration-token" token
                    if ($r.Code -lt 200 -or $r.Code -ge 300) { $r = Invoke-ForgeApi GET "$Server/api/v1/$ep/actions/runners/registration-token" token }
                }
                'gitlab' {
                    $grp = Test-ForgeOrg $Path
                    $ent = $(if ($grp) { 'groups' } else { 'projects' })
                    $pr = Invoke-ForgeApi GET "$Server/api/v4/$ent/$([uri]::EscapeDataString($Path))" Bearer
                    if (-not $pr.Body -or -not $pr.Body.id) { throw "$(if ($grp) { T forge.gitlab_group_not_found } else { T forge.gitlab_project_not_found }): $(Get-ForgeHttpError $pr)" }
                    $form = @{ description = $Name; tag_list = $env:RS_GITLAB_TAGS; run_untagged = 'true' }
                    if ($grp) { $form.runner_type = 'group_type'; $form.group_id = [string]$pr.Body.id } else { $form.runner_type = 'project_type'; $form.project_id = [string]$pr.Body.id }
                    $r = Invoke-ForgeApi POST "$Server/api/v4/user/runners" Bearer $form
                }
            }
            if ($r.Body) { $t = [string]$r.Body.token }
        }
        default { throw (T forge.no_way_get_self) }
    }
    $t = $t.Trim()
    if (-not $t -or $t -eq 'null') { throw "$(T forge.could_not_get_self) ($Plat $Path): $(Get-ForgeHttpError $r)" }
    return $t
}

function Get-ForgeApiToken([string]$Plat, [string]$Server) {
    if ($env:RUNNER_API_TOKEN) { return $env:RUNNER_API_TOKEN }
    if ($Plat -eq 'github' -and (Test-GhLoggedIn $Server)) { return (@(Invoke-NativeText { & gh auth token --hostname (Get-GhHost $Server) } -NoStderr) -join '').Trim() }
    return ''
}

function Remove-ForgeRunner([string]$Plat, [string]$Server, [string]$Path, [string]$Name) {
    try { Set-GhAppToken $Plat $Server $Path } catch { return $false }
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
