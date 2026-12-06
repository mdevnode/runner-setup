<#
.SYNOPSIS  Интерактивное меню: выбор системы CI, запрос параметров и запуск нужного скрипта.
.EXAMPLE   .\Menu.ps1   (PowerShell от администратора)
#>
. "$PSScriptRoot\Common.ps1"
Assert-Admin

function Read-Value([string]$Prompt, [string]$Default = '', [switch]$Required) {
    while ($true) {
        $suffix = if ($Default) { " [$Default]" } else { '' }
        $v = Read-Host "$Prompt$suffix"
        if (-not $v) { $v = $Default }
        if ($v -or -not $Required) { return $v }
        Write-Warn 'Поле обязательно'
    }
}
function Read-Secret([string]$Prompt) {
    while ($true) {
        $s = Read-Host $Prompt -AsSecureString
        $v = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
        if ($v) { return $v }
        Write-Warn 'Поле обязательно'
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $d = if ($Default) { 'Y/n' } else { 'y/N' }
    $v = Read-Host "$Prompt ($d)"
    if (-not $v) { return $Default }
    return $v -match '^[yYдД]'
}

function Invoke-PrepareEnv {
    Write-Host 'Набор инструментов для раннера:'
    Write-Host '  1) Полный: git, сборка (MSVC), Python, Node, Go, Java, .NET, Rust, Docker, kubectl/helm (рекомендуется)'
    Write-Host '  2) Базовый: git, git-lfs, jq, 7-Zip, CMake, Ninja, Python'
    Write-Host '  3) Выборочно'
    $c = Read-Value 'Выбор' '1'
    $e = @{}
    switch ($c) {
        '1' { $e.Full = $true }
        '2' { }
        '3' { foreach ($t in 'BuildTools','Docker','Node','Go','Java','Dotnet','Rust','Cloud') { if (Read-YesNo "  Установить $t?") { $e[$t] = $true } } }
        default { throw 'Неизвестный пункт' }
    }
    & "$PSScriptRoot\Prepare-Env.ps1" @e
}

Write-Host '=== Настройка раннера (Windows) ==='
Write-Host 'Куда подключаем раннер?'
Write-Host '  1) GitHub Actions'
Write-Host '  2) GitLab Runner'
Write-Host '  3) Gitea / Forgejo'
Write-Host '  4) Только подготовить окружение (git, jq, Docker)'
Write-Host '  5) Удалить раннер'
Write-Host '  0) Выход'
$sys = Read-Value 'Выбор' -Required

switch ($sys) {
    '0' { return }
    '4' {
        Invoke-PrepareEnv
        return
    }
    '5' {
        $r = Read-Value 'Какой раннер удалить? 1) GitHub 2) GitLab 3) Gitea' -Required
        switch ($r) {
            '1' { $env:RUNNER_TOKEN = Read-Secret 'Remove-токен GitHub'; & "$PSScriptRoot\GitHub-Runner.ps1" -Action Remove }
            '2' { & "$PSScriptRoot\GitLab-Runner.ps1" -Action Remove }
            '3' { & "$PSScriptRoot\Gitea-Runner.ps1" -Action Remove }
            default { throw 'Неизвестный пункт' }
        }
        return
    }
    { $_ -in '1','2','3' } { }
    default { throw "Неизвестный пункт: $sys" }
}

if (Read-YesNo 'Подготовить окружение (инструменты сборки и CI) сначала?' $true) { Invoke-PrepareEnv }

$p = @{ Action = 'Install' }
switch ($sys) {
    '1' {
        $p.Url = Read-Value 'URL репозитория или организации (https://github.com/OWNER[/REPO])' -Required
        $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $l = Read-Value 'Метки через запятую (необязательно)'; if ($l) { $p.Labels = $l }
        if (Read-YesNo 'Одноразовый (ephemeral)?') { $p.Ephemeral = $true }
        $script = 'GitHub-Runner.ps1'
    }
    '2' {
        $p.Url = Read-Value 'URL GitLab' 'https://gitlab.com'
        $env:RUNNER_TOKEN = Read-Secret 'Runner-токен (glrt-...)'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $p.Executor = Read-Value 'Executor (shell/docker-windows)' 'shell'
        $script = 'GitLab-Runner.ps1'
    }
    '3' {
        $p.Url = Read-Value 'URL Gitea/Forgejo' -Required
        $env:RUNNER_TOKEN = Read-Secret 'Registration-токен'
        $p.Name = Read-Value 'Имя раннера' $env:COMPUTERNAME
        $p.Labels = Read-Value 'Метки' 'windows:host'
        $script = 'Gitea-Runner.ps1'
    }
}
Write-Step "Запускаю: $script"
try { & "$PSScriptRoot\$script" @p }
finally { Remove-Item Env:\RUNNER_TOKEN -ErrorAction SilentlyContinue }  # не оставляем токен в сессии
