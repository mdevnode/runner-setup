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

# Имя раннера (-Folder): только строчная латиница, цифры и тире
$script:NameRegex = '^[a-z0-9-]+$'
function Test-RunnerName([string]$Name) { $Name -cmatch $script:NameRegex }
function Assert-RunnerName([string]$Name) {
    if (-not (Test-RunnerName $Name)) {
        throw "Недопустимое имя раннера «$Name»: разрешены только строчные латинские буквы, цифры и тире (без кириллицы, заглавных букв, пробелов и других символов)."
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

# Состояние Docker: missing (не установлен) | stopped (установлен, демон не отвечает) | ok
function Get-DockerState {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { return 'missing' }
    try { & docker info *> $null; if ($LASTEXITCODE -eq 0) { return 'ok' } } catch { }
    return 'stopped'
}
function Test-DockerReady { (Get-DockerState) -eq 'ok' }

# WSL: wsl.exe есть и компонент WSL включён (wsl --status возвращает 0)
function Test-WslInstalled {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return $false }
    try { & wsl.exe --status *> $null; return ($LASTEXITCODE -eq 0) } catch { return $false }
}

# ОС контейнеров, с которыми сейчас работает Docker: linux | windows
function Get-DockerOs { try { ((& docker info --format '{{.OSType}}') | Select-Object -First 1).Trim() } catch { '' } }

$script:DockerInstallHint = 'Установите Docker Desktop: .\Prepare-Env.ps1 -Docker (или winget install -e --id Docker.DockerDesktop --source winget; либо скачайте установщик с https://www.docker.com/products/docker-desktop/), затем перезагрузите хост, запустите Docker Desktop и выберите нужный режим контейнеров. Docker Desktop использует WSL 2: при необходимости сначала .\Prepare-Env.ps1 -Wsl. Без Docker используйте нативный режим (-Mode Native).'
$script:WslInstallHint = 'Установите WSL: wsl --install --no-distribution (затем wsl --install -d Ubuntu) или .\Prepare-Env.ps1 -Wsl; потребуется перезагрузка. Нужна Windows 10 2004+ / Windows 11 / Server 2022+ и включённая виртуализация в BIOS/UEFI.'

# Вопрос да/нет; в неинтерактивном запуске (или RUNNER_NONINTERACTIVE=1) всегда «нет»
function Read-Confirm([string]$Question, [bool]$Default = $true) {
    if ($env:RUNNER_NONINTERACTIVE -eq '1' -or -not [Environment]::UserInteractive) { return $false }
    try { $a = Read-Host "$Question [$(if ($Default) { 'Y/n' } else { 'y/N' })]" } catch { return $false }
    if (-not $a) { return $Default }
    return ($a -match '^(y|yes|д|да)$')
}

# --- winget ---------------------------------------------------------------
# Всегда указываем --source winget: иначе winget ищет и в msstore, и если тот недоступен
# (ошибка сертификата 0x8A15005E из-за прокси/антивируса с TLS-инспекцией), установка падает целиком.
$script:WingetFailed = New-Object System.Collections.Generic.List[string]
$script:WingetRebootNeeded = $false
# Коды, которые считаем успехом: 0x8A15002B нет применимого обновления, 0x8A150061 и 0x8A15010D уже установлено
$script:WingetOkCodes = @(0, -1978335189, -1978335135, -1978334963)
# 0x8A150109: установлено, для завершения нужна перезагрузка
$script:WingetRebootCodes = @(-1978334967)
$script:WingetCertCode = -1978335138  # 0x8A15005E: сертификат сервера не совпал с ожидаемым
$script:WingetInteractivityArg = $null

function Get-WingetCommonArgs {
    if ($null -eq $script:WingetInteractivityArg) {
        # --disable-interactivity есть в winget 1.4+; на старых версиях неизвестный ключ ломает команду
        $help = try { & winget install --help | Out-String } catch { '' }
        $script:WingetInteractivityArg = if ($help -match 'disable-interactivity') { '--disable-interactivity' } else { '' }
    }
    $a = @('--source','winget','--accept-source-agreements')
    if ($script:WingetInteractivityArg) { $a += $script:WingetInteractivityArg }
    return ,$a
}

# Установка пакета из источника winget. $true — установлен (или уже был); при ошибке пакет попадает в $script:WingetFailed.
function Invoke-WingetInstall([string]$Id, [string]$Override = '') {
    $a = @('install','--id',$Id,'-e','--silent','--accept-package-agreements') + (Get-WingetCommonArgs)
    if ($Override) { $a += @('--override',$Override) }
    & winget @a | Out-Host  # вывод winget на экран, а не в возвращаемое значение функции
    $code = $LASTEXITCODE
    if ($script:WingetOkCodes -contains $code) { return $true }
    if ($script:WingetRebootCodes -contains $code) { $script:WingetRebootNeeded = $true; Write-Warn "$Id установлен, но для завершения нужна перезагрузка."; return $true }
    $hex = '0x{0:X8}' -f $code
    if ($code -eq $script:WingetCertCode) {
        Write-Warn "Не удалось установить $Id ($hex): сертификат сервера не прошёл проверку. Обычно это прокси или антивирус, подменяющий HTTPS. Добавьте исключение для winget / *.cdn.winget.microsoft.com или установите пакет вручную."
    } else {
        Write-Warn "Не удалось установить $Id (winget вернул код $code, $hex). Пакет пропущен, установка продолжается."
    }
    if (-not $script:WingetFailed.Contains($Id)) { $script:WingetFailed.Add($Id) }
    return $false
}

# Установка Docker Desktop через winget. $true — команда выполнена; перезагрузка и первый запуск всё равно нужны.
function Install-DockerDesktop {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-Warn "winget не найден, автоматическая установка невозможна. $script:DockerInstallHint"; return $false }
    if (-not (Test-WslInstalled)) { Write-Warn 'WSL не установлен: Docker Desktop (бэкенд WSL 2) может не запуститься. Рекомендуется сначала установить WSL.'; if (Read-Confirm 'Установить WSL сейчас?') { [void](Install-Wsl) } }
    Write-Step 'Устанавливаю Docker Desktop (winget)'
    if (-not (Invoke-WingetInstall 'Docker.DockerDesktop')) { Write-Warn $script:DockerInstallHint; return $false }
    Write-Warn 'Docker Desktop установлен. Дальше: перезагрузите хост, запустите Docker Desktop, примите лицензию и дождитесь «Engine running». Группа docker-users создана установщиком: добавьте в неё нужных пользователей (Add-LocalGroupMember -Group docker-users -Member NAME) и попросите их перелогиниться.'
    return $true
}

# Установка дистрибутива WSL. Сначала --web-download (загрузка с GitHub, а не из Microsoft Store:
# работает, когда источник msstore недоступен), на старых wsl.exe без этого ключа — обычная установка.
function Install-WslDistro([string]$Name = 'Ubuntu') {
    & wsl.exe --install --distribution $Name --web-download
    if ($LASTEXITCODE -ne 0) { & wsl.exe --install --distribution $Name }
    if ($LASTEXITCODE -ne 0) { Write-Warn "wsl --install --distribution $Name вернул код $LASTEXITCODE"; return $false }
    return $true
}

# Включение WSL. $true — выполнено; нужна перезагрузка.
function Install-Wsl {
    Write-Step 'Включаю WSL'
    try {
        if (Get-Command wsl.exe -ErrorAction SilentlyContinue) { & wsl.exe --install --no-distribution; if ($LASTEXITCODE -ne 0) { throw "wsl --install вернул код $LASTEXITCODE" } }
        else {
            & dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
            & dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
        }
    } catch { Write-Warn "Автоматическая установка WSL не удалась ($($_.Exception.Message)). $script:WslInstallHint"; return $false }
    Write-Warn 'WSL включён. Перезагрузите хост, затем при необходимости установите дистрибутив: wsl --install -d Ubuntu.'
    return $true
}

# Запустить Docker Desktop и подождать демон (до 3 минут)
function Start-DockerDesktop {
    $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (-not (Test-Path $exe)) { return $false }
    Write-Step 'Запускаю Docker Desktop и жду готовности демона (до 3 минут)'
    Start-Process $exe
    for ($i = 0; $i -lt 36; $i++) { Start-Sleep 5; if (Test-DockerReady) { return $true } }
    return $false
}

# Переключить Docker Desktop между Linux и Windows контейнерами ($Os: linux|windows)
function Switch-DockerOs([string]$Os) {
    $cli = Join-Path $env:ProgramFiles 'Docker\Docker\DockerCli.exe'
    if (-not (Test-Path $cli)) { return $false }
    Write-Step "Переключаю Docker Desktop на $Os-контейнеры"
    & $cli -SwitchDaemon
    for ($i = 0; $i -lt 24; $i++) { Start-Sleep 5; if ((Test-DockerReady) -and (Get-DockerOs) -eq $Os) { return $true } }
    return $false
}

# Docker готов к работе (демон отвечает, режим контейнеров совпадает с $Os). Если нет — предлагает установить/запустить/переключить.
function Assert-Docker([string]$Os = '') {
    switch (Get-DockerState) {
        'missing' {
            if (Read-Confirm 'Docker не установлен. Установить Docker Desktop сейчас?') {
                if (Install-DockerDesktop) { throw 'Docker Desktop установлен, но для работы нужна перезагрузка и первый запуск. Выполните их и повторите команду.' }
            }
            throw "Docker не установлен. $script:DockerInstallHint"
        }
        'stopped' {
            if (-not ((Read-Confirm 'Docker установлен, но не запущен. Запустить Docker Desktop сейчас?') -and (Start-DockerDesktop))) {
                throw 'Docker установлен, но не запущен. Запустите Docker Desktop, дождитесь статуса «Engine running» и повторите.'
            }
        }
    }
    if ($Os) {
        $cur = Get-DockerOs
        if ($cur -and $cur -ne $Os) {
            $sw = if ($Os -eq 'windows') { 'Switch to Windows containers' } else { 'Switch to Linux containers' }
            if ((Read-Confirm "Docker сейчас в режиме $cur-контейнеров, а нужен $Os. Переключить автоматически?") -and (Switch-DockerOs $Os)) { return }
            throw "Docker сейчас работает в режиме $cur-контейнеров, а нужен $Os. В трее Docker Desktop выберите «$sw» (или: & `"`$env:ProgramFiles\Docker\Docker\DockerCli.exe`" -SwitchDaemon)."
        }
    }
}

function Invoke-Docker { & docker @args; if ($LASTEXITCODE) { throw "docker $($args[0]) завершился с кодом $LASTEXITCODE" } }

function Write-EnvFile([string]$Path, [string[]]$Lines) {
    # Сначала создаём пустой файл и закрываем доступ, и только потом пишем секреты
    [IO.File]::WriteAllText($Path, '')
    icacls $Path /inheritance:r /grant:r "$($env:USERNAME):F" "SYSTEM:F" "Administrators:F" 2>$null | Out-Null
    if ($LASTEXITCODE) { Remove-Item $Path -Force -ErrorAction SilentlyContinue; throw "Не удалось ограничить доступ к $Path (icacls код $LASTEXITCODE)" }
    [IO.File]::WriteAllLines($Path, $Lines, (New-Object Text.UTF8Encoding $false))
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
# Выдать учётной записи право «Вход в качестве службы» (SeServiceLogonRight) через LSA API (LsaAddAccountRights).
# secedit /configure не используется: он падает с кодом 1 на экспортированном шаблоне (локализованные/неразрешимые SID, права на %TEMP\%) и скрывает причину.
function Grant-LogonAsService([string]$Account) {
    $sid = (New-Object Security.Principal.NTAccount($Account)).Translate([Security.Principal.SecurityIdentifier])
    if (-not ('RunnerSetup.NativeLsa' -as [type])) {
        Add-Type -Namespace RunnerSetup -Name NativeLsa -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct LSA_OBJECT_ATTRIBUTES { public int Length; public IntPtr RootDirectory; public IntPtr ObjectName; public int Attributes; public IntPtr SecurityDescriptor; public IntPtr SecurityQualityOfService; }
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct LSA_UNICODE_STRING { public ushort Length; public ushort MaximumLength; public string Buffer; }
[DllImport("advapi32.dll")] public static extern uint LsaOpenPolicy(IntPtr systemName, ref LSA_OBJECT_ATTRIBUTES attrs, int access, out IntPtr policy);
[DllImport("advapi32.dll")] public static extern uint LsaAddAccountRights(IntPtr policy, byte[] sid, LSA_UNICODE_STRING[] rights, int count);
[DllImport("advapi32.dll")] public static extern uint LsaClose(IntPtr policy);
[DllImport("advapi32.dll")] public static extern int LsaNtStatusToWinError(uint status);
public static void AddRight(byte[] sid, string right) {
    var attrs = new LSA_OBJECT_ATTRIBUTES(); attrs.Length = Marshal.SizeOf(typeof(LSA_OBJECT_ATTRIBUTES));
    IntPtr policy;
    uint st = LsaOpenPolicy(IntPtr.Zero, ref attrs, 0x810, out policy); // POLICY_CREATE_ACCOUNT | POLICY_LOOKUP_NAMES
    if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
    try {
        var r = new LSA_UNICODE_STRING { Buffer = right, Length = (ushort)(right.Length * 2), MaximumLength = (ushort)(right.Length * 2 + 2) };
        st = LsaAddAccountRights(policy, sid, new[] { r }, 1);
        if (st != 0) throw new System.ComponentModel.Win32Exception(LsaNtStatusToWinError(st));
    } finally { LsaClose(policy); }
}
'@ -UsingNamespace 'System.Runtime.InteropServices'
    }
    $bytes = New-Object byte[] $sid.BinaryLength
    $sid.GetBinaryForm($bytes, 0)
    [RunnerSetup.NativeLsa]::AddRight($bytes, 'SeServiceLogonRight')
    Write-Step "Право «Вход в качестве службы» выдано: $Account"
}
# Создать локального пользователя для раннера. Пароль — SecureString. Группы: Administrators / docker-users по флагам.
function New-RunnerUser([string]$Name, [Security.SecureString]$Password, [bool]$Admin, [bool]$DockerUsers) {
    if (Get-LocalUser -Name $Name -ErrorAction SilentlyContinue) { throw "Пользователь $Name уже существует" }
    Write-Step "Создаю локального пользователя $Name"
    New-LocalUser -Name $Name -Password $Password -PasswordNeverExpires -UserMayNotChangePassword -Description 'CI runner' | Out-Null
    if ($Admin) {
        $adm = ([Security.Principal.SecurityIdentifier]'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        Add-LocalGroupMember -Group $adm -Member $Name; Write-Step "Добавлен в $adm"
    }
    if ($DockerUsers) {
        if (Get-LocalGroup -Name 'docker-users' -ErrorAction SilentlyContinue) { Add-LocalGroupMember -Group 'docker-users' -Member $Name; Write-Step 'Добавлен в docker-users' }
        else { Write-Warn 'Группа docker-users не найдена: Docker Desktop ещё не установлен (это нормально). Она появится после установки (.\Prepare-Env.ps1 -Docker); затем добавьте пользователя: Add-LocalGroupMember -Group docker-users -Member NAME' }
    }
    try { Grant-LogonAsService "$env:COMPUTERNAME\$Name" }
    catch { Write-Warn "Не удалось выдать право «Вход в качестве службы» ($($_.Exception.Message)): выдайте его вручную (secpol.msc → Локальные политики → Назначение прав пользователя)" }
}
