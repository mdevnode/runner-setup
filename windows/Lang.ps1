# Тексты интерфейса на нескольких языках. Подключается из Common.ps1 (и из Forge.ps1, если тот работает без Common.ps1).
# Тексты лежат в lang\КОД.lang (КЛЮЧ=значение; формат — в начале lang\ru.lang), в коде — только ключи.
#   T КЛЮЧ [ЗНАЧЕНИЕ …]  текст на языке $env:MENU_LANG (по умолчанию ru); {1}, {2} … заменяются значениями.
#                        Нет ключа в выбранном языке — русский текст, нет и в русском — сам ключ.
#   Get-LangList         @{ Code; Name } для каждого lang\*.lang, русский первым (меню выбора языка)
# Каталог: $env:RS_LANG_DIR, иначе lang рядом с этим файлом (копия в %ProgramData%\runner-setup\ЗАДАЧА), иначе ..\data\lang.
$script:LangDir = $env:RS_LANG_DIR
if (-not $script:LangDir) {
    $script:LangDir = Join-Path -Path $PSScriptRoot -ChildPath 'lang'
    if (-not (Test-Path -LiteralPath $script:LangDir -PathType Container)) { $script:LangDir = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'data\lang' }
}
$script:LangText = @{}; $script:LangRu = @{}; $script:LangCur = ''

# Файл языка → хэш КЛЮЧ → текст (\n, \t, \\ — как в формате файла)
function Read-LangFile([string]$Path) {
    $h = @{}
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $h }
    $unesc = [System.Text.RegularExpressions.MatchEvaluator] { param($m) switch ($m.Groups[1].Value) { 'n' { "`n" } 't' { "`t" } default { '\' } } }
    foreach ($line in [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        $i = $line.IndexOf('=')
        if ($i -lt 1) { continue }
        $v = $line.Substring($i + 1)
        if ($v.Contains('\')) { $v = [regex]::Replace($v, '\\([nt\\])', $unesc) }
        $h[$line.Substring(0, $i)] = $v
    }
    return $h
}
# Загрузить язык $env:MENU_LANG (и русский как запасной); T вызывает её сам при смене языка
function Import-LangText {
    $l = if ($env:MENU_LANG) { $env:MENU_LANG } else { 'ru' }
    $script:LangText = Read-LangFile (Join-Path -Path $script:LangDir -ChildPath "$l.lang")
    if ($l -ne 'ru' -and -not $script:LangRu.Count) { $script:LangRu = Read-LangFile (Join-Path -Path $script:LangDir -ChildPath 'ru.lang') }
    $script:LangCur = $l
}
function T {
    param([string]$Key, [Parameter(ValueFromRemainingArguments = $true)][object[]]$Values)
    $l = if ($env:MENU_LANG) { $env:MENU_LANG } else { 'ru' }
    if ($script:LangCur -ne $l) { Import-LangText }
    $v = if ($script:LangText.ContainsKey($Key)) { $script:LangText[$Key] } elseif ($script:LangRu.ContainsKey($Key)) { $script:LangRu[$Key] } else { $Key }
    if ($null -ne $Values) { for ($i = 0; $i -lt $Values.Count; $i++) { $v = $v.Replace("{$($i + 1)}", [string]$Values[$i]) } }
    return $v
}
function Get-LangList {
    $files = @(Get-ChildItem -LiteralPath $script:LangDir -Filter '*.lang' -File -ErrorAction SilentlyContinue | Sort-Object -Property @{ Expression = { $_.BaseName -ne 'ru' } }, Name)
    foreach ($f in $files) {
        $n = (Read-LangFile $f.FullName)['lang.name']
        [pscustomobject]@{ Code = $f.BaseName; Name = $(if ($n) { $n } else { $f.BaseName }) }
    }
}
Import-LangText
