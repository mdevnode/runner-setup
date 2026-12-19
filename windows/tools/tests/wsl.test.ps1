$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
$script:fail = 0
function Test-Check([string]$Name, $Got, $Want) {
    if ([string]$Got -ceq [string]$Want) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL ${Name}: получено «$Got», ожидалось «$Want»"; $script:fail = 1 }
}
$tk = $null; $er = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $root -ChildPath 'windows\Common.ps1'), [ref]$tk, [ref]$er)
foreach ($name in 'Get-WslDefaultVersion', 'Get-WslDistros', 'Get-WslState', 'Test-WslInstalled', 'ConvertTo-WslName', 'Get-WslDistroNames', 'Find-WslDistros', 'Test-WslDistro', 'Format-WslDistroError', 'Get-WslMenuArgs') {
    $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
}
$enStatus = "Default Distribution: Ubuntu`nDefault Version: 2`n`nWSL version: 2.1.5.0`nKernel version: 5.15.133.1-1"
$ruStatus = "Дистрибутив по умолчанию: Ubuntu`nВерсия по умолчанию: 2`n`nВерсия WSL: 2.1.5.0"
$enList = "  NAME            STATE           VERSION`n* Ubuntu          Running         2`n  Debian          Stopped         1`n"
$ruList = "  ИМЯ             СОСТОЯНИЕ       ВЕРСИЯ`n* Ubuntu-22.04    Остановлено     2`n  docker-desktop  Выполняется     2`n"

Write-Host -Object '== версия по умолчанию (wsl --status)'
Test-Check 'английский' (Get-WslDefaultVersion $enStatus) '2'
Test-Check 'русский' (Get-WslDefaultVersion $ruStatus) '2'
Test-Check 'версия 1' (Get-WslDefaultVersion "Default Version: 1") '1'
Test-Check 'пустой вывод' (Get-WslDefaultVersion '') ''
Test-Check 'справка без версии (WSL не установлен)' (Get-WslDefaultVersion "The Windows Subsystem for Linux is not installed. Run 'wsl.exe --install'.") ''

Write-Host -Object '== дистрибутивы (wsl -l -v)'
$d = @(Get-WslDistros $enList)
Test-Check 'английский: два дистрибутива' $d.Count 2
Test-Check 'английский: первый — Ubuntu, версия 2, по умолчанию' "$($d[0].Name),$($d[0].State),$($d[0].Version),$($d[0].Default)" 'Ubuntu,Running,2,True'
Test-Check 'английский: второй — Debian, версия 1' "$($d[1].Name),$($d[1].Version),$($d[1].Default)" 'Debian,1,False'
$d = @(Get-WslDistros $ruList)
Test-Check 'русский: два дистрибутива (заголовок пропущен)' $d.Count 2
Test-Check 'русский: Ubuntu-22.04, Остановлено, 2' "$($d[0].Name),$($d[0].State),$($d[0].Version)" 'Ubuntu-22.04,Остановлено,2'
Test-Check 'пустой список' @(Get-WslDistros '').Count 0

Write-Host -Object '== состояние WSL с подставленным выводом'
function Get-Command { param([string]$Name, $ErrorAction) if ($script:HasWsl) { return [pscustomobject]@{ Name = $Name } } }
$script:Out = @{}
function Invoke-WslText([string[]]$WslArgs) { return $script:Out[$WslArgs[0]] }
$script:HasWsl = $true
$script:Out = @{ '--status' = @{ Code = 0; Text = $ruStatus }; '--list' = @{ Code = 0; Text = $ruList } }
$s = Get-WslState -Refresh
Test-Check 'WSL 2 по-русски: установлен, версия 2' "$($s.Installed),$($s.Version),$($s.Distros.Count)" 'True,2,2'
$script:Out = @{ '--status' = @{ Code = 0; Text = $enStatus }; '--list' = @{ Code = 0; Text = '' } }
$s = Get-WslState -Refresh
Test-Check 'WSL 2 без дистрибутивов: установлен, версия 2' "$($s.Installed),$($s.Version)" 'True,2'
$script:Out = @{ '--status' = @{ Code = 1; Text = '' }; '--list' = @{ Code = 0; Text = $enList } }
$s = Get-WslState -Refresh
Test-Check 'статус с ошибкой, но дистрибутивы есть: установлен, старшая версия 2' "$($s.Installed),$($s.Version)" 'True,2'
$script:Out = @{ '--status' = @{ Code = 1; Text = "The Windows Subsystem for Linux is not installed." }; '--list' = @{ Code = 1; Text = '' } }
$s = Get-WslState -Refresh
Test-Check 'заглушка wsl.exe без компонента: не установлен' $s.Installed $false
Test-Check 'Test-WslInstalled берёт кеш состояния' (Test-WslInstalled) $false
$script:HasWsl = $false
$s = Get-WslState -Refresh
Test-Check 'нет wsl.exe: не установлен' $s.Installed $false
Write-Host -Object '== имя дистрибутива для wsl --distribution'
function T { param([string]$Key) ((@($Key) + $args) -join '|') }
$bomList = "$([char]0xFEFF)  NAME            STATE           VERSION`n* $([char]0x200B)Ubuntu$([char]0)          Stopped         2`n  docker-desktop  Running         2`n"
$n = @(Get-WslDistroNames $bomList '')
Test-Check 'BOM, нулевой символ и невидимый пробел убраны, docker-desktop пропущен' ($n -join ',') 'Ubuntu'
Test-Check 'имя без скрытых символов совпадает с Ubuntu' ($n[0] -ceq 'Ubuntu') $true
$n = @(Get-WslDistroNames '' "$([char]0xFEFF)Ubuntu-24.04`r`n`r`nDebian `r`n")
Test-Check 'запасной список --quiet: BOM и пробелы убраны' ($n -join ',') 'Ubuntu-24.04,Debian'
$n = @(Get-WslDistroNames '' "В подсистеме Windows для Linux нет установленных дистрибутивов.`nДистрибутивы можно установить, выполнив команду: wsl.exe --install")
Test-Check 'сообщение WSL «нет дистрибутивов» не считается именем' $n.Count 0
$script:Out = @{ '--list' = @{ Code = 0; Text = $ruList } }
$n = @(Find-WslDistros)
Test-Check 'поиск через wsl -l -v по-русски' ($n -join ',') 'Ubuntu-22.04'
function Invoke-WslText([string[]]$WslArgs) { $script:LastWslArgs = $WslArgs; return $script:Probe }
$script:Probe = @{ Code = 0; Text = '' }
Test-Check 'проверка дистрибутива: успешный запуск' (Test-WslDistro 'Ubuntu').Ok $true
Test-Check 'проверка запускает true от root в этом дистрибутиве' ($script:LastWslArgs -join ' ') '--distribution Ubuntu --user root -- true'
$script:Probe = @{ Code = -1; Text = "Отсутствует распределение с указанным именем.`r`nКод ошибки: Wsl/Service/WSL_E_DISTRO_NOT_FOUND`r`n" }
$r = Test-WslDistro 'Ubuntu'
Test-Check 'проверка дистрибутива: WSL_E_DISTRO_NOT_FOUND — не запускать' $r.Ok $false
Test-Check 'ответ WSL одной строкой' $r.Text 'Отсутствует распределение с указанным именем. Код ошибки: Wsl/Service/WSL_E_DISTRO_NOT_FOUND'
$e = Format-WslDistroError 'Ubuntu' @('Ubuntu-24.04', 'Debian') $r.Text
Test-Check 'сообщение называет найденные дистрибутивы' (($e -split "`n")[1]) "menu.wsl_distros_found|'Ubuntu-24.04', 'Debian'"
Test-Check 'сообщение называет выбранное имя и ответ WSL' ((($e -split "`n")[0]) + ' / ' + (($e -split "`n")[2]).Substring(0, 14)) 'menu.wsl_distro_not_found|Ubuntu / menu.wsl_said|'
$e = Format-WslDistroError 'Ubuntu' @() ''
Test-Check 'без дистрибутивов: «ни одного», подсказка про пользователя' ((($e -split "`n")[1]) + ' ' + ($e -split "`n").Count) 'menu.wsl_distros_found|menu.wsl_distro_none_found 3'
Write-Host -Object '== запуск Linux-меню в WSL'
$a = @(Get-WslMenuArgs 'Ubuntu' 'ru' '/mnt/b/Documents/GitHub/runner-setup/menu-linux.sh')
Test-Check 'аргументы wsl.exe отдельными элементами' ($a -join '|') '--distribution|Ubuntu|--user|root|--|env|MENU_LANG=ru|bash|/mnt/b/Documents/GitHub/runner-setup/menu-linux.sh'
Test-Check 'имя дистрибутива без кавычек (WSL 2.7 берёт их в имя)' (@($a | Where-Object -FilterScript { $_ -match '"' }).Count) 0
$m = Get-Content -Raw -Path (Join-Path -Path $root -ChildPath 'windows\menu.ps1')
Test-Check 'меню не запускает wsl.exe строкой через Start-Process' ($m -match "Start-Process -FilePath 'wsl\.exe'") $false
exit $script:fail
