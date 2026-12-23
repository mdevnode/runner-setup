$ErrorActionPreference = 'Stop'
$root = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
if (-not (Get-Command -Name bash -ErrorAction SilentlyContinue) -or -not (Get-Command -Name git -ErrorAction SilentlyContinue)) { Write-Host -Object 'SKIP нужны bash и git'; exit 0 }
. (Join-Path -Path $root -ChildPath 'windows\Detect.ps1')
$script:fail = 0
function Test-Check([string]$Name, $Got, $Want) {
    if ([string]$Got -ceq [string]$Want) { Write-Host -Object "ok   $Name" } else { Write-Host -Object "FAIL ${Name}: получено «$Got», ожидалось «$Want»"; $script:fail = 1 }
}
function Get-Ver($r, [string]$Key) { $s = @($r.stacks | Where-Object -FilterScript { $_.key -eq $Key }); if ($s.Count) { return (@($s[0].versions) -join ',') }; return '<нет>' }
function Get-Src($r, [string]$Key) { $s = @($r.stacks | Where-Object -FilterScript { $_.key -eq $Key }); if ($s.Count) { return $s[0].source }; return '<нет>' }

function New-GitShim([string]$Dir, [string]$Bash, [string]$Script) {
    # Process.Start запускает только .exe, а мок git — bash-скрипт без расширения. Собираем тонкий git.exe, который передаёт аргументы этому скрипту через bash.
    $p = Join-Path -Path $Dir -ChildPath 'shim'
    New-Item -ItemType Directory -Force -Path $p | Out-Null
    $src = @"
using System.Diagnostics;
var psi = new ProcessStartInfo(@"$Bash") { UseShellExecute = false };
psi.ArgumentList.Add(@"$Script");
foreach (var a in args) psi.ArgumentList.Add(a);
using var proc = Process.Start(psi);
proc.WaitForExit();
return proc.ExitCode;
"@
    [System.IO.File]::WriteAllText((Join-Path -Path $p -ChildPath 'Program.cs'), $src)
    [System.IO.File]::WriteAllText((Join-Path -Path $p -ChildPath 'git.csproj'), '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><TargetFramework>net8.0</TargetFramework><AssemblyName>git</AssemblyName><UseAppHost>true</UseAppHost></PropertyGroup></Project>')
    & dotnet build (Join-Path -Path $p -ChildPath 'git.csproj') -c Release -o (Join-Path -Path $p -ChildPath 'out') --nologo -v q --disable-build-servers | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'сборка git.exe не удалась' }
    Copy-Item -Path (Join-Path -Path $p -ChildPath 'out\*') -Destination $Dir -Force
}
$T = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rs-dt-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $T | Out-Null
try {
    & bash (Join-Path -Path $root -ChildPath 'linux/tools/tests/detect.fixture.sh') $T | Out-Null
    New-GitShim -Dir (Join-Path -Path $T -ChildPath 'bin') -Bash (Get-Command -Name bash -CommandType Application | Select-Object -First 1).Source -Script (Join-Path -Path $T -ChildPath 'bin\git')
    $env:MOCK_SRV = Join-Path -Path $T -ChildPath 'srv'; $env:MOCK_LOG = Join-Path -Path $T -ChildPath 'git.log'
    $env:REAL_GIT = (Get-Command -Name git -CommandType Application | Select-Object -First 1).Source
    $env:MOCK_TOKEN = 'ghp_SECRET_TOKEN_123'; $env:MOCK_PRIVATE = 'priv'; $env:RS_DETECT_CACHE = Join-Path -Path $T -ChildPath 'cache'
    $env:GIT_CONFIG_GLOBAL = '/dev/null'; $env:GIT_CONFIG_SYSTEM = '/dev/null'
    $env:PATH = (Join-Path -Path $T -ChildPath 'bin') + [System.IO.Path]::PathSeparator + $env:PATH
    Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue
    $log = { Get-Content -LiteralPath $env:MOCK_LOG -Encoding UTF8 }

    Write-Host -Object '== нормализация ссылки'
    Test-Check 'схема, логин, .git, регистр хоста' (Get-DetectNormUrl 'https://user:pw@GitHub.com/Owner/Name.git/') 'github.com/Owner/Name'

    Write-Host -Object '== публичный репозиторий без токена'
    $r = Invoke-RepoDetect -Url 'https://git.mock/pub'
    Test-Check 'видимость' $r.visibility 'public'
    Test-Check 'ошибки нет' $r.error ''
    Test-Check 'репозиторий' $r.repo 'git.mock/pub'
    Test-Check 'node из engines' (Get-Ver $r 'Node') '20'
    Test-Check 'python: матрица из workflow' (Get-Ver $r 'Pythons') '3.10,3.11,3.12'
    Test-Check 'python: по умолчанию старшая' (@($r.stacks | Where-Object -FilterScript { $_.key -eq 'Pythons' })[0].default) '3.12'
    Test-Check 'jdk: 1.8 -> 8' (Get-Ver $r 'Jdks') '8'
    Test-Check 'docker из вложенного Dockerfile' (Get-Src $r 'Docker') 'svc/api/Dockerfile'
    Test-Check 'maven (java) по pom.xml' (Get-Src $r 'Java') 'svc/pom.xml'
    Test-Check 'rust по Cargo.toml' (Get-Src $r 'Rust') 'Cargo.toml'
    Test-Check 'go найден, версии нет (1.21 вне каталога)' (Get-Ver $r 'Go') ''
    Test-Check 'не распознано' ((@($r.unknown) | Sort-Object) -join ', ') 'go 1.21, node 12'
    Test-Check 'не из кеша' $r.cached $false
    Test-Check 'токен не нужен: заголовок не отправлялся' @(& $log | Where-Object -FilterScript { $_ -match 'AUTH=ok' }).Count 0
    Test-Check 'ls-tree без -l' @(& $log | Where-Object -FilterScript { $_ -match 'ls-tree.* -l' }).Count 0
    Test-Check 'два запроса fetch: дерево без файлов и выбранные файлы' @(& $log | Where-Object -FilterScript { $_ -match '^fetch ' }).Count 2

    Write-Host -Object '== кеш'
    $d = $env:RS_DETECT_CACHE
    $f = (Get-ChildItem -LiteralPath $d -Filter '*.json' | Select-Object -First 1).FullName
    $c = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($f))
    Test-Check 'в кеше: ссылка, SHA, правила' "$($c.repo),$($c.sha.Length),$($c.rules.Length)" 'git.mock/pub,40,16'
    $before = @(& $log | Where-Object -FilterScript { $_ -match '^fetch ' }).Count
    $r2 = Invoke-RepoDetect -Url 'https://git.mock/pub'
    Test-Check 'второй запуск из кеша' $r2.cached $true
    Test-Check 'из кеша: тот же результат' @($r2.stacks).Count @($r.stacks).Count
    Test-Check 'из кеша: fetch не выполнялся' @(& $log | Where-Object -FilterScript { $_ -match '^fetch ' }).Count $before
    Set-Content -LiteralPath (Join-Path -Path $T -ChildPath 'w/pub/Gemfile') -Value 'x'
    & git -C (Join-Path -Path $T -ChildPath 'w/pub') add -A; & git -C (Join-Path -Path $T -ChildPath 'w/pub') -c user.name=t -c user.email=t@t commit -q -m new; & git -C (Join-Path -Path $T -ChildPath 'w/pub') push -q origin main
    $r3 = Invoke-RepoDetect -Url 'https://git.mock/pub'
    Test-Check 'новый коммит: кеш не подходит' $r3.cached $false
    Test-Check 'новый коммит: найден Ruby' (Get-Src $r3 'Ruby') 'Gemfile'
    $rt = Join-Path -Path $T -ChildPath 'rules'; New-Item -ItemType Directory -Force -Path (Join-Path -Path $rt -ChildPath 'data') | Out-Null
    Copy-Item -LiteralPath (Join-Path -Path $root -ChildPath 'data\catalog') -Destination (Join-Path -Path $rt -ChildPath 'data') -Recurse
    Add-Content -LiteralPath (Join-Path -Path $rt -ChildPath 'data/catalog/detect.tsv') -Value '# изменено'
    $saved = $script:DetectRoot; $script:DetectRoot = $rt
    $r4 = Invoke-RepoDetect -Url 'https://git.mock/pub'
    $script:DetectRoot = $saved
    Test-Check 'правила изменились: кеш недействителен' $r4.cached $false

    Write-Host -Object '== приватный репозиторий'
    $r = Invoke-RepoDetect -Url 'https://git.mock/priv'; Test-Check 'без токена: access' $r.error 'access'
    $env:RUNNER_API_TOKEN = 'wrong'; $r = Invoke-RepoDetect -Url 'https://git.mock/priv'; Test-Check 'неверный токен: access' $r.error 'access'
    $env:RUNNER_API_TOKEN = $env:MOCK_TOKEN
    $r = Invoke-RepoDetect -Url 'https://git.mock/priv'
    Test-Check 'с токеном: видимость' $r.visibility 'private'
    Test-Check 'с токеном: node 22' (Get-Ver $r 'Node') '22'
    Test-Check 'с токеном: go 1.25' (Get-Ver $r 'Go') '1.25'
    Test-Check 'заголовок авторизации ушёл' (@(& $log | Where-Object -FilterScript { $_ -match 'AUTH=ok' }).Count -gt 0) $true
    Test-Check 'токен не в командной строке git' @(& $log | Where-Object -FilterScript { $_ -match [regex]::Escape($env:MOCK_TOKEN) }).Count 0
    Test-Check 'токена нет в кеше' @(Get-ChildItem -LiteralPath $d -Filter '*.json' | Where-Object -FilterScript { [System.IO.File]::ReadAllText($_.FullName).Contains($env:MOCK_TOKEN) }).Count 0
    $r = Invoke-RepoDetect -Url 'https://git.mock/priv'; Test-Check 'приватный из кеша после проверки доступа' $r.cached $true
    Remove-Item -Path Env:\RUNNER_API_TOKEN
    $r = Invoke-RepoDetect -Url 'https://git.mock/priv'; Test-Check 'кеш приватного без токена не отдаётся' $r.error 'access'
    $env:RUNNER_API_TOKEN = $env:MOCK_TOKEN; Set-Content -LiteralPath $env:MOCK_LOG -Value ''
    $null = Invoke-RepoDetect -Url 'https://git.mock/pub'
    Test-Check 'публичному токен не отправляется' @(& $log | Where-Object -FilterScript { $_ -match 'AUTH=ok' }).Count 0
    Remove-Item -Path Env:\RUNNER_API_TOKEN

    Write-Host -Object '== сеть, тайм-аут, сервер без частичного клона, пустой репозиторий'
    $env:MOCK_OFFLINE = '1'
    $r = Invoke-RepoDetect -Url 'https://git.mock/pub'; Test-Check 'нет сети: запись кеша' "$($r.cached),$($r.offline)" 'True,True'
    $f = (Get-ChildItem -LiteralPath $d -Filter '*.json' | Where-Object -FilterScript { [System.IO.File]::ReadAllText($_.FullName) -match '"repo":"git.mock/pub"' } | Select-Object -First 1).FullName
    $c = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($f)); $c.checked = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 31 * 86400
    [System.IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject $c -Depth 8 -Compress))
    $r = Invoke-RepoDetect -Url 'https://git.mock/pub'; Test-Check 'нет сети, запись старше 30 дней: network' $r.error 'network'
    $r = Invoke-RepoDetect -Url 'https://git.mock/never-seen'; Test-Check 'нет сети и нет записи: network' $r.error 'network'
    Remove-Item -Path Env:\MOCK_OFFLINE
    $r = Invoke-RepoDetect -Url 'https://git.mock/missing'; Test-Check 'репозитория нет: access' $r.error 'access'
    $r = Invoke-RepoDetect -Url 'https://git.mock/plain'; Test-Check 'сервер без --filter: nofilter' $r.error 'nofilter'
    $r = Invoke-RepoDetect -Url 'https://git.mock/sha256'; Test-Check 'репозиторий SHA-256: ошибки нет' ([string]$r.error) ''
    Test-Check 'репозиторий SHA-256: стек node 22' (@($r.stacks | Where-Object -FilterScript { $_.key -eq 'node' } | ForEach-Object -Process { $_.versions }) -join ',') '22'
    $env:MOCK_SLOW = '1'; $env:DETECT_TIMEOUT = '2'
    $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-RepoDetect -Url 'https://git.mock/slow'; $sw.Stop()
    Test-Check 'тайм-аут: ошибка timeout' $r.error 'timeout'
    Test-Check 'тайм-аут сработал вовремя' ($sw.Elapsed.TotalSeconds -le 6) $true
    Remove-Item -Path Env:\MOCK_SLOW, Env:\DETECT_TIMEOUT
    $r = Invoke-RepoDetect -Url 'https://git.mock/empty'; Test-Check 'пустой репозиторий: без ошибки, без стеков' "$($r.error),$(@($r.stacks).Count)" ',0'

    Write-Host -Object '== покрытие пунктов меню'
    $r = Invoke-RepoDetect -Url 'https://git.mock/cov'
    Test-Check 'характерные файлы инструментов находятся (ключи Windows)' (($r.stacks | ForEach-Object -Process { $_.key } | Sort-Object) -join ' ') 'Android Ant Aws Azdevops Azure Bazel Bicep BuildTools Cloud Codeql Databases Docker Docs Fastlane Gcloud Gh Golangci Gradle Iactools Java Julia K8stools Kind Latex Llvm Miniconda Ndk Node Npmtools Nvm Packer Perl Phpextras Playwright Podman Pulumi Pwsh Pwshmodules R Rabbitmq Redis Ruby Sam Sbt Security Selenium Servicefabric Sqltools Swift Terraform Utils Vcpkg Webdrivers Webservers Webtools Wix3'
    Test-Check 'образы в compose' ((@($r.stacks | Where-Object -FilterScript { $_.source -eq 'docker-compose.yml' } | ForEach-Object -Process { $_.key }) | Sort-Object) -join ' ') 'Databases Docker Rabbitmq Redis'
    Test-Check 'версия в имени образа не даёт «не распознано»' @($r.unknown).Count 0
    $rl = Import-DetectRules
    $miss = @(); foreach ($k in $rl.Opts.Keys) { foreach ($v in ([string]$rl.Opts[$k] -split ' ' | Where-Object -FilterScript { $_ -and $_ -ne '-' })) { if ((ConvertTo-DetectVersion $k "$v.9" $rl.Opts) -ne $v) { $miss += "${k}:$v" } } }
    Test-Check 'любая версия из versions.tsv распознаётся' ($miss -join ' ') ''
    Test-Check 'версия вне каталога не распознаётся (идёт в «не распознано»)' (ConvertTo-DetectVersion 'node' '99' $rl.Opts) ''

    Write-Host -Object '== лимиты файлов'
    Get-ChildItem -LiteralPath $d -Filter '*.json' | Remove-Item -Force
    $env:DETECT_MAX_FILES = '1'; $r = Invoke-RepoDetect -Url 'https://git.mock/lim'; Remove-Item -Path Env:\DETECT_MAX_FILES
    Test-Check 'не больше N файлов: читается ближайший к корню' (Get-Ver $r 'Node') '22'
    Test-Check 'не больше N файлов: python только по наличию' (Get-Ver $r 'Pythons') ''
    Get-ChildItem -LiteralPath $d -Filter '*.json' | Remove-Item -Force
    $env:DETECT_MAX_BYTES = '2000'; $r = Invoke-RepoDetect -Url 'https://git.mock/lim'; Remove-Item -Path Env:\DETECT_MAX_BYTES
    Test-Check 'файл больше предела не читается' (Get-Ver $r 'Pythons') '3.12'
    Get-ChildItem -LiteralPath $d -Filter '*.json' | Remove-Item -Force

    Write-Host -Object '== очистка кеша старше 90 дней'
    Set-Content -LiteralPath (Join-Path -Path $d -ChildPath 'old.json') -Value '{}'; (Get-Item -LiteralPath (Join-Path -Path $d -ChildPath 'old.json')).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-100)
    Set-Content -LiteralPath (Join-Path -Path $d -ChildPath 'fresh.json') -Value '{}'
    $null = Invoke-RepoDetect -Url 'https://git.mock/pub'
    Test-Check 'старше 90 дней удалена, свежая осталась' "$(Test-Path -LiteralPath (Join-Path -Path $d -ChildPath 'old.json')),$(Test-Path -LiteralPath (Join-Path -Path $d -ChildPath 'fresh.json'))" 'False,True'

    Write-Host -Object '== список репозиториев для меню'
    function Test-DetectToken([string]$Plat, [string]$Server, [string]$Token) { [pscustomobject]@{ Ok = ($Token -eq $env:MOCK_TOKEN); Code = 401; User = 'me' } }
    function Get-DetectPages([string]$Url, [string]$Token, [string]$Owner = '') {
        if ($Url -like '*/user/repos*') { return @("acme/mine`tprivate`torg", "other/x`tpublic`tuser") }
        if ($Url -like '*/orgs/acme/repos*') { $script:DtFirst = 200; return @("acme/api`tpublic`torg", "acme/web`tprivate`torg") }
    }
    $l = @(Get-DetectList -Plat 'github' -Server 'https://git.mock' -Path 'pub' -Kind 'repo' -Url 'https://git.mock/pub')
    Test-Check 'публичная ссылка без токена: один пункт' ($l.Name -join ',') 'github:pub'
    Test-Check 'публичная ссылка: текущий репозиторий' ($l[0].Vis) 'current'
    Test-Check 'приватная без токена: ничего не найдено' @(Get-DetectList -Plat 'github' -Server 'https://git.mock' -Path 'priv' -Kind 'repo' -Url 'https://git.mock/priv').Count 0
    $l = @(Get-DetectList -Plat 'github' -Server 'https://git.mock' -Path 'priv' -Kind 'repo' -Url 'https://git.mock/priv' -Token $env:MOCK_TOKEN)
    Test-Check 'приватная с токеном: её пункт и все доступные по токену, приватные первыми' ($l.Name -join ',') 'github:priv,github:acme/mine,github:other/x'
    Test-Check 'видимость пунктов' ($l.Vis -join ',') 'current,private,public'
    $l = @(Get-DetectList -Plat 'github' -Server 'https://api.mock' -Path 'acme' -Kind 'org' -Url 'https://api.mock/acme' -Token $env:MOCK_TOKEN)
    Test-Check 'организация с токеном: приватные, затем публичные' "$($l.Name -join ',')|$($l.Vis -join ',')" 'github:acme/mine,github:acme/web,github:acme/api,github:other/x|private,private,public,public'
    Test-Check 'тип владельца: org и user' (($l | ForEach-Object -Process { $_.Kind }) -join ',') 'org,org,org,user'
    Test-Check 'человеческий разбор: токен, итог, организация' ($script:DtSummary -join '|') 'Токен принят, аккаунт me.|Найдено репозиториев: 4 (приватных 2, публичных 2).|Организация acme: доступ есть, репозиториев 3.'
    Test-Check 'в разборе нет сырых кодов' (@($script:DtSummary | Where-Object -FilterScript { $_ -match 'HTTP|http' }).Count) 0
    Test-Check 'нет такого репозитория: ссылка пропущена, остальные репозитории токена показаны' @(Get-DetectList -Plat 'github' -Server 'https://git.mock' -Path 'nope' -Kind 'repo' -Url 'https://git.mock/nope' -Token $env:MOCK_TOKEN).Count 2
    Test-Check 'неверный токен: пусто, признак token' "$(@(Get-DetectList -Plat 'github' -Server 'https://api.mock' -Path 'acme' -Kind 'org' -Url 'https://api.mock/acme' -Token 'wrong').Count),$script:DtListErr" '0,token'

    Write-Host -Object '== замена выбора меню'
    $script:Stacks = [ordered]@{ Node = 'Node'; Pythons = 'Py'; Jdks = 'JDK'; Go = 'Go'; Docker = 'Docker'; Rust = 'Rust'; Ruby = 'Ruby'; Dotnetall = 'Net' }
    $script:Sel = @{}; foreach ($k in $script:Stacks.Keys) { $script:Sel[$k] = $true }
    $script:VerOpts = [ordered]@{ Node = '18 20 22 24 26'; Pythons = '3.9 3.10 3.11 3.12'; Jdks = '8 11 17 21'; Go = '1.25 1.26'; Dotnetall = '8 9' }
    $script:VerSel = @{ Node = @('22', '24'); Pythons = @('3.9', '3.12'); Jdks = @('8', '11', '17', '21'); Go = @('1.25', '1.26'); Dotnetall = @('8', '9') }
    $script:VerDef = @{ Node = '24'; Pythons = '3.12'; Jdks = '17'; Go = '1.26'; Dotnetall = '' }
    $r = Invoke-RepoDetect -Url 'https://git.mock/pub'
    $n = Set-DetectedSelection $r
    Test-Check 'найденное отмечено, остальное снято' (($script:Stacks.Keys | ForEach-Object -Process { if ($script:Sel[$_]) { 1 } else { 0 } }) -join '') '11111110'
    Test-Check 'версии заменены найденными' "$($script:VerSel['Node'] -join ' ')|$($script:VerSel['Pythons'] -join ' ')|$($script:VerSel['Jdks'] -join ' ')" '20 24|3.10 3.11 3.12|8'
    Test-Check 'по умолчанию — старшая найденная' "$($script:VerDef['Node'])|$($script:VerDef['Pythons'])|$($script:VerDef['Jdks'])" '20|3.12|8'
    Test-Check 'нет версий в каталоге: остаётся версия по умолчанию меню' ($script:VerSel['Go'] -join ' ') '1.26'
    Test-Check 'число отмеченных' $n 7

    Write-Host -Object '== версия вне каталога: ближайшая или рекомендуемая'
    $env:MENU_LANG = 'ru'
    function Get-Sg([string]$k, [string]$v, [string]$o, [string]$d) { $x = Get-DetectSuggestion $k $v $o $d; if ($x) { "$($x.Kind) $($x.Version)" } else { 'none' } }
    Test-Check 'node 28 при 18…26: ближайшая 26' (Get-Sg 'node' '28' '18 20 22 24 26' '24') 'nearest 26'
    Test-Check 'node 21: при равенстве старшая' (Get-Sg 'node' '21' '18 20 22 24 26' '24') 'nearest 22'
    Test-Check 'node 12: слишком далеко — рекомендуемая' (Get-Sg 'node' '12' '18 20 22 24 26' '24') 'recommended 24'
    Test-Check 'python 3.15 при …3.14' (Get-Sg 'pythons' '3.15.0' '3.9 3.10 3.11 3.12 3.13 3.14' '3.12') 'nearest 3.14'
    Test-Check 'python 3.99: слишком далеко' (Get-Sg 'pythons' '3.99' '3.9 3.10 3.11 3.12 3.13 3.14' '3.12') 'recommended 3.12'
    Test-Check 'python 4.0: другой мажорный' (Get-Sg 'pythons' '4.0' '3.12 3.13' '3.12') 'recommended 3.12'
    Test-Check 'go 1.21 при 1.23…1.27' (Get-Sg 'go' '1.21' '1.23 1.24 1.25 1.26 1.27' '1.26') 'nearest 1.23'
    Test-Check 'jdk 1.7 → 7: ближайшая 8' (Get-Sg 'jdks' '1.7' '8 11 17 21 25' '17') 'nearest 8'
    Test-Check '.NET 12 при 8.0…11.0' (Get-Sg 'dotnetall' '12' '6.0 8.0 9.0 10.0 11.0' '-') 'nearest 11.0'
    Test-Check 'нет версии по умолчанию: старшая из каталога' (Get-Sg 'node' '1' '18 20 22' '-') 'recommended 22'
    Test-Check 'не число: рекомендуемая' (Get-Sg 'node' 'latest' '18 20 22' '20') 'recommended 20'
    Test-Check 'у стека нет каталога' (Get-Sg 'rust' '1.80' '' '') 'none'
    $script:Stacks = [ordered]@{ Node = 'Node'; Go = 'Go' }
    $script:Sel = @{}; $script:VerOpts = [ordered]@{ Node = '18 20 22 24 26'; Go = '1.25 1.26' }; $script:VerSel = @{}; $script:VerDef = @{ Node = '24'; Go = '1.26' }
    $res = [pscustomobject]@{ stacks = @([pscustomobject]@{ key = 'node'; versions = @(); default = ''; source = 'package.json' }, [pscustomobject]@{ key = 'go'; versions = @('1.25'); default = '1.25'; source = 'go.mod' }); unknown = @('node 28', 'go 1.99'); error = $null; cached = $false }
    $null = Set-DetectedSelection $res
    Test-Check 'версии вне каталога добавлены к выбору' "$($script:VerSel['Node'] -join ' ')|$($script:VerSel['Go'] -join ' ')" '26|1.25 1.26'
    Test-Check 'по умолчанию' "$($script:VerDef['Node'])|$($script:VerDef['Go'])" '26|1.25'
    Test-Check 'в сообщении видно, что выбрано вместо' (Get-DetectReport $res 2) 'Проиндексировано, выбрано инструментов: 2. Не распознано: node 28 (выбрана ближайшая: 26), go 1.99 (выбрана рекомендуемая: 1.26).'

    Write-Host -Object '== несколько репозиториев сразу'
    $m = Merge-DetectResults @([pscustomobject]@{ repo = 'a'; stacks = @([pscustomobject]@{ key = 'node'; versions = @('20'); default = '20'; source = 'p.json' }); unknown = @('go 1.1'); cached = $false }, [pscustomobject]@{ repo = 'b'; stacks = @([pscustomobject]@{ key = 'node'; versions = @('22', '20'); default = '22'; source = 'q.json' }, [pscustomobject]@{ key = 'go'; versions = @(); default = ''; source = 'go.mod' }); unknown = @('go 1.1'); cached = $false })
    Test-Check 'объединение: стеки и версии без дублей' "$(($m.stacks | ForEach-Object -Process { $_.key }) -join ',')|$($m.stacks[0].versions -join ',')|$($m.stacks[0].default)|$($m.unknown -join ',')" 'node,go|20,22|22|go 1.1'
    $script:Stacks = [ordered]@{ Node = 'Node'; Go = 'Go' }; $script:Sel = @{}; $script:VerOpts = [ordered]@{ Node = '18 20 22 24 26'; Go = '1.25 1.26' }; $script:VerSel = @{}; $script:VerDef = @{ Node = '24'; Go = '1.26' }
    Invoke-DetectApplyMany -Urls @('https://git.mock/pub', 'https://git.mock/plain')
    Test-Check 'один репозиторий не прочитался: остальное применено, в сообщении видно' "$script:DtFailed,$($script:DtMsg -like '*Не удалось проверить репозиториев: 1.')" '1,True'
    Invoke-DetectApplyMany -Urls @('https://git.mock/plain')
    Test-Check 'ни один не прочитался: сообщение об ошибке' ($script:DtMsg -like 'Индексация не удалась*') $true

    Write-Host -Object '== причина ошибки человеческим языком'
    $env:MENU_LANG = 'ru'; Remove-Item -Path Env:\RUNNER_API_TOKEN -ErrorAction SilentlyContinue
    $r = Invoke-RepoDetect -Url 'https://git.mock/priv'
    Test-Check 'закрытый без токена: access и последняя строка git' "$($r.error),$($r.detail -match 'could not read Username')" 'access,True'
    Test-Check 'сообщение: причина и строка git' ((Get-DetectReport $r) -match 'нужен личный токен \(PAT\).*git: fatal') $true
    Test-Check 'в detail нет токена' (($r | ConvertTo-Json -Depth 5) -notmatch $env:MOCK_TOKEN) $true
    Test-Check 'git: «denied to» — это access' (Get-DetectErrorClass 'remote: Permission to a/b.git denied to c.') 'access'

    Write-Host -Object '== итоговое сообщение'
    $env:MENU_LANG = 'ru'
    Invoke-DetectApply -Url 'https://git.mock/pub'
    Test-Check 'успех: одна строка' (@($script:DtMsg -split "`n").Count) 1
    Test-Check 'успех: начало' $script:DtMsg.StartsWith('Проиндексировано, выбрано инструментов: ') $true
    Invoke-DetectApply -Url 'https://git.mock/priv'
    Test-Check 'приватный без токена: сообщение об ошибке' ($script:DtMsg -like 'Индексация не удалась: *Выбор инструментов не изменён.') $true
    Invoke-DetectApply -Url 'https://git.mock/priv' -Token $env:MOCK_TOKEN
    Test-Check 'токен аргументом работает' ($script:DtMsg -like 'Проиндексировано*') $true
    Test-Check 'токен не остался в окружении' ([string]$env:RUNNER_API_TOKEN) ''
} finally {
    Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
}
exit $script:fail
