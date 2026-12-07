# Общие функции для скриптов раннеров. Подключается через dot-sourcing: . "$PSScriptRoot\Common.ps1"
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Step([string]$Message) { Write-Host "[+] $Message" -ForegroundColor Cyan }
function Write-Warn([string]$Message) { Write-Host "[!] $Message" -ForegroundColor Yellow }

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Запустите PowerShell от имени администратора.'
    }
}

# Архитектура: x64 | arm64
function Get-RunnerArch {
    switch ($env:PROCESSOR_ARCHITECTURE) {
        'AMD64' { 'x64' }
        'ARM64' { 'arm64' }
        default { throw "Неподдерживаемая архитектура: $env:PROCESSOR_ARCHITECTURE" }
    }
}

function Get-LatestGitHubTag([string]$Repo) {
    (Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest").tag_name.TrimStart('v')
}

function Save-File([string]$Url, [string]$Path) {
    Write-Step "Скачиваю $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
}

# ---------- каталог, учётная запись, Docker ----------

# Имя раннера (-Folder): только строчная кириллица, цифры и тире (\u0430-\u044f = а-я, \u0451 = ё)
$script:NameRegex = '^[\u0430-\u044f\u0451' + '0-9-]+$'
function Test-RunnerName([string]$Name) { $Name -cmatch $script:NameRegex }
function Assert-RunnerName([string]$Name) {
    if (-not (Test-RunnerName $Name)) {
        throw "Недопустимое имя раннера «$Name»: разрешены только строчные кириллические буквы, цифры и тире (без латиницы, заглавных букв, пробелов и других символов)."
    }
}

function Get-SafeName([string]$s) { ($s -replace '[^A-Za-z0-9_.-]', '-').Trim('-') }

# Каталог раннера (нативный — BASE, файлы Docker-режима — BASE\docker):
#   -Folder NAME   — ~\git-runner\NAME\<платформа>
#   -Dir PATH      — явный путь (~ = профиль пользователя)
#   по умолчанию   — ~\runner
# «~» — профиль учётной записи службы (если задана), иначе текущего пользователя.
function Get-RunnerId([string]$Dir, [string]$Folder) {
    if ($Dir) { return Get-SafeName $Dir }
    if ($Folder) { return $Folder }   # уже проверено Assert-RunnerName
    return 'default'
}
function Resolve-RunnerDir([string]$Platform, [string]$Dir, [string]$Folder, [string]$User, [bool]$Docker, [bool]$Remove) {
    $home_ = $env:USERPROFILE
    if ($User) { $home_ = Join-Path "$env:SystemDrive\Users" ($User.Split('\')[-1]) }
    if ($Dir) { $base = if ($Dir.StartsWith('~')) { $home_ + $Dir.Substring(1) } else { $Dir } }
    elseif ($Folder) { $base = Join-Path $home_ "git-runner\$(Get-RunnerId '' $Folder)\$Platform" }
    else      { $base = Join-Path $home_ 'runner' }
    $dockerDir = Join-Path $base 'docker'
    if ($Remove) { if (Test-Path (Join-Path $dockerDir '.runner-setup')) { return $dockerDir } else { return $base } }
    if ($Docker) { return $dockerDir }
    return $base
}

function Grant-DirAccess([string]$Path, [string]$User) {
    if ($User) { icacls $Path /grant "${User}:(OI)(CI)F" /T /C | Out-Null }
}

function Assert-Docker {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw 'Docker не найден. Установите: .\Prepare-Env.ps1 -Docker (нужен Docker Desktop в режиме Linux-контейнеров).'
    }
    docker info *> $null
    if ($LASTEXITCODE) { throw 'Docker не запущен. Запустите Docker Desktop.' }
}

function Invoke-Docker { & docker @args; if ($LASTEXITCODE) { throw "docker $($args[0]) завершился с кодом $LASTEXITCODE" } }

function Write-EnvFile([string]$Path, [string[]]$Lines) {
    [IO.File]::WriteAllLines($Path, $Lines, (New-Object Text.UTF8Encoding $false))
    icacls $Path /inheritance:r /grant:r "$($env:USERNAME):F" "SYSTEM:F" "Administrators:F" 2>$null | Out-Null
}

function Set-Marker([string]$Dir, [string]$Mode, [string]$Container = '') {
    Set-Content -Path (Join-Path $Dir '.runner-setup') -Value @("MODE=$Mode", "CONTAINER=$Container")
}
function Get-Marker([string]$Dir, [string]$Key) {
    $f = Join-Path $Dir '.runner-setup'
    if (-not (Test-Path $f)) { return '' }
    $l = Get-Content $f | Where-Object { $_ -like "$Key=*" } | Select-Object -First 1
    if ($l) { $l.Substring($Key.Length + 1) } else { '' }
}

# Путь уже установленного раннера с тем же именем и площадкой (нативного или Docker), иначе $null.
function Find-ExistingRunner([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $base = Resolve-RunnerDir $Platform $Dir $Folder $User $false $false
    foreach ($d in @($base, (Join-Path $base 'docker'))) {
        if (Test-Path (Join-Path $d '.runner-setup')) { return $base }
    }
    return $null
}
function Assert-RunnerNotExists([string]$Platform, [string]$Dir, [string]$Folder, [string]$User) {
    $e = Find-ExistingRunner $Platform $Dir $Folder $User
    if ($e) {
        throw "Раннер с таким именем и площадкой уже существует: $e. Выберите другое имя (-Folder NAME) или сначала удалите текущий раннер (-Action Remove)."
    }
}

# ---------- учётная запись службы: пароль и проверка входа ----------
# Пароль никогда не передаётся параметром: только переменная окружения RUNNER_SERVICE_PASSWORD
# или файл -ServicePasswordFile (доступ только у владельца, Administrators и SYSTEM).
function Get-ServicePassword([string]$File) {
    if ($File) {
        if (-not (Test-Path $File)) { throw "Файл с паролем не найден: $File" }
        $allowed = @('NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators', [Security.Principal.WindowsIdentity]::GetCurrent().Name)
        $extra = (Get-Acl $File).Access | Where-Object { $_.AccessControlType -eq 'Allow' -and $allowed -notcontains $_.IdentityReference.Value }
        if ($extra) { throw "Файл с паролем доступен другим пользователям ($($extra[0].IdentityReference)). Оставьте доступ только владельцу, Administrators и SYSTEM (аналог chmod 600)." }
        return (Get-Content $File -TotalCount 1)
    }
    return $env:RUNNER_SERVICE_PASSWORD
}

# Проверка пары логин/пароль через LogonUser (advapi32); тип 3 — сетевой вход, права «вход как служба» не нужны.
function Test-WindowsLogon([string]$User, [string]$Password) {
    if (-not ('RunnerSetup.NativeLogon' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeLogon -MemberDefinition @'
[DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool LogonUser(string user, string domain, string password, int logonType, int provider, out IntPtr token);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool CloseHandle(IntPtr handle);
'@
    }
    $domain = '.'; $name = $User
    if ($User -match '^(?<d>[^\\]+)\\(?<n>.+)$') { $domain = $Matches.d; $name = $Matches.n; if ($domain -eq $env:COMPUTERNAME) { $domain = '.' } }
    elseif ($User -match '@') { $domain = $null }
    $token = [IntPtr]::Zero
    $ok = [RunnerSetup.NativeLogon]::LogonUser($name, $domain, $Password, 3, 0, [ref]$token)
    if ($ok) { [void][RunnerSetup.NativeLogon]::CloseHandle($token) }
    return $ok
}

# Встроенные учётные записи не требуют пароля.
function Test-BuiltinAccount([string]$User) { $User -match '^(NT AUTHORITY\\|NT SERVICE\\)|^(LocalSystem|SYSTEM|LocalService|NetworkService)$' }

# Проверка учётной записи службы перед установкой: пароль обязателен, вход должен проходить.
function Assert-ServiceAccount([string]$User, [string]$Password) {
    if (-not $User) { return }
    if (Test-BuiltinAccount $User) { Write-Step "Учётная запись $User встроенная: пароль и проверка входа не нужны"; return }
    if (-not $Password) { throw "Для учётной записи $User нужен пароль: переменная RUNNER_SERVICE_PASSWORD или -ServicePasswordFile (не параметром командной строки)." }
    if (-not (Test-WindowsLogon $User $Password)) { throw "Не удалось войти от имени ${User}: неверный пароль, учётная запись не существует, отключена или заблокирована." }
    Write-Step "Вход от имени $User проверен"
}
