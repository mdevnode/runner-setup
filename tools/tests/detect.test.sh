#!/usr/bin/env bash
# Проверка детектора стека репозитория (linux/detect.sh): bash tools/tests/detect.test.sh
# Сеть не нужна: вместо сервера — локальные bare-репозитории, а git подменён обёрткой, которая эмулирует публичный и приватный репозиторий
# (запрос без заголовка Authorization отклоняется), отсутствие сети, медленный сервер и сервер без частичного клона.
set -u
HERE=$(cd "$(dirname "$0")/../.." && pwd)
export LC_ALL=C.UTF-8 MENU_LANG=ru
command -v git >/dev/null && command -v jq >/dev/null || { echo "SKIP нужны git и jq"; exit 0; }
source "$HERE/linux/detect.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
check() { # описание значение ожидание
  if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1: получено «$2», ожидалось «$3»"; fi
}

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
source "$HERE/tools/tests/detect.fixture.sh" "$T"
export PATH="$T/bin:$PATH"
fetches() { grep -c '^fetch ' "$MOCK_LOG"; }
j() { jq -r "$2" <<<"$1"; }

echo "== нормализация ссылки"
check "схема, логин, .git, регистр хоста" "$(detect_norm_url 'https://user:pw@GitHub.com/Owner/Name.git/')" "github.com/Owner/Name"
check "без схемы остаётся как есть" "$(detect_norm_url 'owner/name')" "owner/name"

echo "== публичный репозиторий без токена"
unset RUNNER_API_TOKEN
out=$(detect_run https://git.mock/pub); rc=$?
check "код 0" "$rc" 0
check "видимость" "$(j "$out" .visibility)" public
check "ошибки нет" "$(j "$out" .error)" null
check "репозиторий" "$(j "$out" .repo)" git.mock/pub
check "node из engines" "$(j "$out" '.stacks[]|select(.key=="node")|.versions|join(",")')" 20
check "node: источник" "$(j "$out" '.stacks[]|select(.key=="node")|.source')" package.json
check "python: матрица из workflow" "$(j "$out" '.stacks[]|select(.key=="pythons")|.versions|join(",")')" "3.10,3.11,3.12"
check "python: версия по умолчанию — старшая" "$(j "$out" '.stacks[]|select(.key=="pythons")|.default')" 3.12
check "jdk: 1.8 → 8" "$(j "$out" '.stacks[]|select(.key=="jdks")|.versions|join(",")')" 8
check "docker из вложенного Dockerfile" "$(j "$out" '.stacks[]|select(.key=="docker")|.source')" svc/api/Dockerfile
check "maven (java) по pom.xml" "$(j "$out" '.stacks[]|select(.key=="java")|.source')" svc/pom.xml
check "rust по Cargo.toml без чтения файла" "$(j "$out" '.stacks[]|select(.key=="rust")|.source')" Cargo.toml
check "go найден, версии нет (1.21 вне каталога)" "$(j "$out" '.stacks[]|select(.key=="go")|.versions|length')" 0
check "не распознано" "$(j "$out" '.unknown|sort|join(", ")')" "go 1.21, node 12"
check "не из кеша" "$(j "$out" .cached)" false
check "токен не нужен: заголовок не отправлялся" "$(grep -c 'AUTH=ok' "$MOCK_LOG")" 0
check "частичный клон: есть --filter=blob:none и --depth 1" "$(grep -c 'fetch.*--depth 1.*--filter=blob:none\|fetch.*--filter=blob:none.*--depth 1' "$MOCK_LOG")" 1
check "ls-tree без -l (иначе все файлы скачаются)" "$(grep -c 'ls-tree.* -l\|ls-tree.*-r -l' "$MOCK_LOG")" 0
check "два запроса fetch: дерево без файлов и выбранные файлы" "$(grep -c '^fetch ' "$MOCK_LOG")" 2
check "большой файл docs/big.txt (135 КБ) не скачан: второй fetch добавил меньше 40 КБ" "$(awk -F= '/^GITSIZE=/{n++; if(n==1)a=$2; if(n==2)b=$2} END{print (b-a<40)?"yes":"no"}' "$MOCK_LOG")" yes

echo "== кеш"
d=$RS_DETECT_CACHE
check "каталог кеша 0700" "$(stat -c %a "$d")" 700
f=$(ls "$d"/*.json | head -n 1)
check "файл кеша 0600" "$(stat -c %a "$f")" 600
check "в кеше: ссылка, SHA, правила, время" "$(jq -r '[.repo,(.sha|length),(.rules|length),(.checked>0)]|join(",")' "$f")" "git.mock/pub,40,16,true"
before=$(fetches)
out2=$(detect_run https://git.mock/pub)
check "второй запуск из кеша" "$(j "$out2" .cached)" true
check "из кеша: тот же результат" "$(j "$out2" '.stacks|length')" "$(j "$out" '.stacks|length')"
check "из кеша: fetch не выполнялся (только ls-remote)" "$(fetches)" "$before"
w=$T/w/pub; echo 'x' > "$w/Gemfile"; push pub new
out3=$(detect_run https://git.mock/pub)
check "новый коммит: кеш не подходит" "$(j "$out3" .cached)" false
check "новый коммит: найден Ruby" "$(j "$out3" '.stacks[]|select(.key=="ruby")|.source')" Gemfile
# версия правил входит в ключ кеша
R=$T/rules; mkdir -p "$R/data"; cp -r "$HERE/data/catalog" "$R/data/"; echo '# изменено' >> "$R/data/catalog/detect.tsv"
DETECT_ROOT_SAVE=$DETECT_ROOT; DETECT_ROOT=$R
out4=$(detect_run https://git.mock/pub)
DETECT_ROOT=$DETECT_ROOT_SAVE
check "правила изменились: кеш недействителен" "$(j "$out4" .cached)" false
check "в кеше нет токена" "$(grep -rl "$MOCK_TOKEN" "$d" | wc -l)" 0

echo "== приватный репозиторий"
out=$(detect_run https://git.mock/priv); rc=$?
check "без токена: код 1" "$rc" 1
check "без токена: ошибка access" "$(j "$out" .error)" access
check "без токена: стеков нет" "$(j "$out" '.stacks|length')" 0
export RUNNER_API_TOKEN=wrong
out=$(detect_run https://git.mock/priv); check "неверный токен: access" "$(j "$out" .error)" access
export RUNNER_API_TOKEN=$MOCK_TOKEN
out=$(detect_run https://git.mock/priv); rc=$?
check "с токеном: код 0" "$rc" 0
check "с токеном: видимость" "$(j "$out" .visibility)" private
check "с токеном: node 22" "$(j "$out" '.stacks[]|select(.key=="node")|.versions|join(",")')" 22
check "с токеном: go 1.25" "$(j "$out" '.stacks[]|select(.key=="go")|.versions|join(",")')" 1.25
check "заголовок авторизации ушёл" "$(grep -c 'AUTH=ok' "$MOCK_LOG" | awk '{print ($1>0)?"yes":"no"}')" yes
check "токен не в командной строке git" "$(grep -c "$MOCK_TOKEN" "$MOCK_LOG")" 0
check "токена нет в JSON" "$(grep -c "$MOCK_TOKEN" <<<"$out")" 0
check "токена нет в кеше" "$(grep -rl "$MOCK_TOKEN" "$d" | wc -l)" 0
before=$(fetches)
out=$(detect_run https://git.mock/priv)
check "приватный из кеша после проверки доступа" "$(j "$out" .cached)" true
check "приватный из кеша: fetch не выполнялся" "$(fetches)" "$before"
unset RUNNER_API_TOKEN
out=$(detect_run https://git.mock/priv)
check "кеш приватного без токена не отдаётся (доступ не подтверждён)" "$(j "$out" .error)" access
export RUNNER_API_TOKEN=$MOCK_TOKEN; : > "$MOCK_LOG"
detect_run https://git.mock/pub >/dev/null
check "публичному токен не отправляется, даже если задан" "$(grep -c 'AUTH=ok' "$MOCK_LOG")" 0
unset RUNNER_API_TOKEN

echo "== сеть, тайм-аут, сервер без частичного клона, пустой репозиторий"
export MOCK_OFFLINE=1
out=$(detect_run https://git.mock/pub); check "нет сети: запись кеша не старше 30 дней" "$(j "$out" '[.cached,.offline]|join(",")')" "true,true"
f=$(grep -l '"repo":"git.mock/pub"' "$d"/*.json | head -n 1)
jq -c --argjson t "$(( $(date +%s) - 31 * 86400 ))" '.checked=$t' "$f" > "$f.n" && mv "$f.n" "$f"
out=$(detect_run https://git.mock/pub); check "нет сети, запись старше 30 дней: ошибка network" "$(j "$out" .error)" network
out=$(detect_run https://git.mock/never-seen); check "нет сети и нет записи: ошибка network" "$(j "$out" .error)" network
unset MOCK_OFFLINE
out=$(detect_run https://git.mock/missing); check "репозитория нет: access" "$(j "$out" .error)" access
out=$(detect_run https://git.mock/plain); rc=$?; check "сервер без --filter: nofilter, код 1" "$rc,$(j "$out" .error)" "1,nofilter"
check "полный клон не делается: в кеш ничего не записано" "$(grep -l 'git.mock/plain' "$d"/*.json 2>/dev/null | wc -l)" 0
s=$SECONDS; out=$(MOCK_SLOW=1 DETECT_TIMEOUT=2 detect_run https://git.mock/slow); e=$(( SECONDS - s ))
check "тайм-аут: ошибка timeout" "$(j "$out" .error)" timeout
(( e <= 6 )) && ok "тайм-аут сработал за ${e} с" || bad "тайм-аут не сработал вовремя: ${e} с"
out=$(detect_run https://git.mock/empty); check "пустой репозиторий: без ошибки, без стеков" "$(j "$out" '[.error,(.stacks|length)]|join(",")')" ",0"

echo "== репозиторий в формате SHA-256"
out=$(detect_run https://git.mock/sha256)
check "sha256: стек найден (node 22)" "$(j "$out" '.stacks[]|select(.key=="node")|.versions|join(",")')" 22
check "sha256: ошибки нет" "$(j "$out" '.error // ""')" ""
check "sha256: временный репозиторий создан с --object-format=sha256" "$(grep -c '^init .*--object-format=sha256' "$MOCK_LOG")" 1
tt=$(mktemp -d); DG_DIR=$tt DG_END=$((SECONDS + 60)) DG_BASE=https://git.mock/ _detect_scan https://git.mock/sha256 "$tt" public "$(printf 'a%.0s' {1..40})"; rc=$?   # формат угадан неверно (40 символов): повтор с sha256
check "sha256: неверно выбранный формат — повтор, код 0" "$rc" 0
check "sha256: после повтора стек найден" "${ST_VERS[node]% }" 22
rm -rf "$tt"
out=$(detect_report '{"error":"hash"}'); check "sha256: понятный текст ошибки hash" "$([[ $out == *SHA* ]] && echo yes)" yes

echo "== лимиты файлов"
out=$(DETECT_MAX_FILES=1 detect_run https://git.mock/lim)
check "не больше N файлов: читается ближайший к корню (package.json)" "$(j "$out" '.stacks[]|select(.key=="node")|.versions|join(",")')" 22
check "не больше N файлов: workflow не прочитан, python только по наличию" "$(j "$out" '.stacks[]|select(.key=="pythons")|.versions|length')" 0
rm -f "$d"/*.json
out=$(DETECT_MAX_BYTES=2000 detect_run https://git.mock/lim)
check "файл больше предела не читается (3.9 не найден)" "$(j "$out" '.stacks[]|select(.key=="pythons")|.versions|join(",")')" "3.12"
rm -f "$d"/*.json

echo "== очистка кеша старше 90 дней"
mkdir -p "$d"; echo '{}' > "$d/old.json"; touch -d '100 days ago' "$d/old.json"; echo '{}' > "$d/fresh.json"
detect_run https://git.mock/pub >/dev/null
[[ ! -e $d/old.json && -e $d/fresh.json ]] && ok "старше 90 дней удалена, свежая осталась" || bad "очистка кеша"

echo "== список репозиториев для меню"
cat > "$T/bin/curl" <<'EOC'
#!/usr/bin/env bash
# Поддельный curl (API GitHub): токен приходит через stdin (-K -), в аргументах его быть не должно. Умеет -o ФАЙЛ и -w '%{http_code}'.
cfg=""; [[ " $* " == *" -K "* ]] && cfg=$(cat); out=''; prev=''
for a in "$@"; do [[ $prev == -o ]] && out=$a; prev=$a; done
url=${*: -1}; echo "CURL=${url%%\?*}" >> "$MOCK_LOG"
tok=no; [[ $cfg == *"Bearer $MOCK_TOKEN"* ]] && tok=yes
code=200; body='[]'
case $url in
  *page=[2-5]*) ;;
  */orgs/acme/repos*) if [[ $tok == yes ]]; then body='[{"full_name":"acme/api","private":false,"owner":{"type":"Organization"}},{"full_name":"acme/web","private":true,"owner":{"type":"Organization"}}]'; else body='[{"full_name":"acme/api","private":false,"owner":{"type":"Organization"}}]'; fi ;;
  */user) if [[ $tok == yes ]]; then body='{"login":"me"}'; else code=401; body='{}'; fi ;;
  */user/repos*) if [[ $tok == yes ]]; then body='[{"full_name":"acme/mine","private":true,"owner":{"login":"Acme","type":"Organization"}},{"full_name":"other/x","private":false,"owner":{"login":"other","type":"User"}}]'; else code=401; body='{"message":"Requires authentication"}'; fi ;;
  */api/v4/projects*) if [[ $tok == yes ]]; then body='[{"path_with_namespace":"g/p","visibility":"internal"},{"path_with_namespace":"g/q","visibility":"public"}]'; else code=401; fi ;;
  */orgs/locked/repos*) code=403; body='{"message":"Forbidden"}' ;;
  */orgs/*|*/users/*) code=404; body='{"message":"Not Found"}' ;;
esac
printf '%s' "$body" > "$out"; printf '%s' "$code"
EOC
chmod +x "$T/bin/curl"
detect_list github https://git.mock pub repo https://git.mock/pub ''
check "публичная ссылка без токена: один пункт" "${DT_LIST[*]%%$'\t'*}" "github:pub"
check "публичная ссылка: текущий репозиторий" "$(printf '%s' "${DT_LIST[0]}" | cut -f3)" "current"
detect_list github https://git.mock priv repo https://git.mock/priv ''
check "приватная без токена: ничего не найдено" "${#DT_LIST[@]}" 0
detect_list github https://git.mock priv repo https://git.mock/priv "$MOCK_TOKEN"
check "ссылка на репозиторий — первым пунктом «текущий», затем приватные и публичные" "$(printf '%s,' "${DT_LIST[@]%%$'\t'*}")" "github:priv,github:acme/mine,github:other/x,"
check "видимость пунктов" "$(printf '%s\n' "${DT_LIST[@]}" | cut -f3 | tr '\n' ',')" "current,private,public,"
detect_list github https://git.mock nope repo https://git.mock/nope "$MOCK_TOKEN"
check "нет такого репозитория: ссылка пропущена, остальные репозитории токена показаны" "${#DT_LIST[@]},$DT_LIST_ERR" "2,none"
detect_list github https://api.mock acme org https://api.mock/acme ''
check "организация без токена: только публичные" "$(printf '%s,' "${DT_LIST[@]%%$'\t'*}")" "github:acme/api,"
detect_list github https://api.mock acme org https://api.mock/acme "$MOCK_TOKEN"
check "организация с токеном: все доступные по токену, приватные первыми, затем публичные" "$(printf '%s,' "${DT_LIST[@]%%$'\t'*}")" "github:acme/mine,github:acme/web,github:acme/api,github:other/x,"
check "видимость: сначала приватные" "$(printf '%s\n' "${DT_LIST[@]}" | cut -f3 | tr '\n' ',')" "private,private,public,public,"
check "организация без токена: пометка публичный" "$(detect_list github https://api.mock acme org https://api.mock/acme ''; printf '%s' "$(printf '%s' "${DT_LIST[0]}" | cut -f3)")" "public"
detect_list github https://api.mock acme org https://api.mock/acme "$MOCK_TOKEN"
check "ссылка на репозиторий в списке" "$(printf '%s' "${DT_LIST[0]#*$'\t'}" | cut -f1)" "https://api.mock/acme/mine"
check "диагностика без токена: есть коды HTTP" "$(printf '%s\n' "${DT_DIAG[@]}" | grep -c 'HTTP 200')" 5
check "диагностика не содержит токен" "$(printf '%s\n' "${DT_DIAG[@]}" | grep -c "$MOCK_TOKEN")" 0
detect_list github https://api.mock locked org https://api.mock/locked "$MOCK_TOKEN"
check "403 у организации: репозитории токена всё равно показаны" "${#DT_LIST[@]},$DT_LIST_ERR" "2,none"
check "403: код виден в диагностике" "$(printf '%s\n' "${DT_DIAG[@]}" | grep -c 'orgs/locked/repos page=1: HTTP 403')" 1
detect_list github https://api.mock other org https://api.mock/other ''
check "ничего нет (404): пусто, не auth" "${#DT_LIST[@]},$DT_LIST_ERR" "0,none"
detect_list github https://git.mock priv repo https://git.mock/priv ''
check "приватный репозиторий без токена: признак auth" "${#DT_LIST[@]},$DT_LIST_ERR" "0,auth"
check "токен API не в командной строке curl" "$(grep -c "$MOCK_TOKEN" "$MOCK_LOG" | awk '{print ($1>0)?"in-argv":"clean"}')" clean

detect_list github https://api.mock acme org https://api.mock/acme "$MOCK_TOKEN"
check "токен принят: проверка и имя" "$DT_TOK_STATE,$DT_TOK_USER" "ok,me"
RC=$(grep -c 'CURL=' "$MOCK_LOG")
detect_list github https://api.mock acme org https://api.mock/acme wrong
check "токен не прошёл проверку: пусто, признак token, публичный поиск не запускался" "${#DT_LIST[@]},$DT_LIST_ERR,$DT_TOK_STATE,$DT_TOK_CODE,$(( $(grep -c 'CURL=' "$MOCK_LOG") - RC ))" "0,token,bad,401,1"
: > "$MOCK_LOG"
detect_list github https://git.mock pub repo https://git.mock/pub wrong
check "неверный токен у репозитория: git не вызывался" "$(grep -c '^ls-remote' "$MOCK_LOG")" 0
RUNNER_API_TOKEN=$MOCK_TOKEN detect_list github https://api.mock acme org https://api.mock/acme ''
check "поле пустое: токен окружения не используется, только публичное" "$DT_TOK_STATE,$(printf '%s,' "${DT_LIST[@]%%$'\t'*}")" "none,github:acme/api,"

echo "== причина ошибки человеческим языком"
unset RUNNER_API_TOKEN
out=$(detect_run https://git.mock/priv)
check "закрытый без токена: код access и последняя строка git в detail" "$(j "$out" .error),$(j "$out" '.detail|test("could not read Username")')" "access,true"
check "в сообщении: причина и что сделать, строка git" "$(detect_report "$out" | grep -c 'нужен личный токен (PAT).*git: fatal')" 1
check "в detail нет токена" "$(printf '%s' "$out" | grep -c "$MOCK_TOKEN")" 0
check "git сообщает «denied to» — это access" "$(_dclass 'remote: Permission to a/b.git denied to c.')" access

echo "== покрытие пунктов меню"
out=$(detect_run https://git.mock/cov)
check "характерные файлы инструментов находятся" "$(j "$out" '[.stacks[].key]|sort|join(" ")')" "android ansible ant aws azdevops azure bazel bicep clojure cloud codeql databases docker docs fastlane fortran gccs gcloud gh golangci gradle homebrew iactools java julia k8stools kind latex llvm lua miniconda mongodb ndk node npmtools nvm ocaml packer phpextras playwright podman pulumi pwsh pwshmodules r rabbitmq redis ruby sam sbt security selenium swift terraform utils vcpkg webdrivers webservers webtools"
check "образы в compose: redis, rabbitmq, mongodb, базы (и сам docker)" "$(j "$out" '[.stacks[]|select(.source=="docker-compose.yml")|.key]|sort|join(" ")')" "databases docker mongodb rabbitmq redis"
check "версия в имени образа не даёт «не распознано»" "$(j "$out" '.unknown|length')" 0
# каждый пункт меню (любой ОС) есть среди правил detect.tsv или в списке detect-none.tsv, и нигде не дважды
menu=$(awk -F'\t' '!/^#/ && NF {print tolower($2)}' "$HERE/data/catalog/stacks.tsv" | sort -u)
rules=$(awk -F'\t' '!/^#/ && NF {print tolower($2)}' "$HERE/data/catalog/detect.tsv" | sort -u)
none=$(awk -F'\t' '!/^#/ && NF {print tolower($1)}' "$HERE/data/catalog/detect-none.tsv" | sort -u)
check "каждый пункт меню — в detect.tsv или detect-none.tsv" "$(comm -23 <(printf '%s\n' "$menu") <(sort -u <(printf '%s\n' "$rules" "$none")) | tr '\n' ' ')" ""
check "правила только для существующих пунктов" "$(comm -13 <(printf '%s\n' "$menu") <(printf '%s\n' "$rules") | tr '\n' ' ')" ""
check "пункт не одновременно с правилом и в detect-none.tsv" "$(comm -12 <(printf '%s\n' "$rules") <(printf '%s\n' "$none") | tr '\n' ' ')" ""
check "в detect-none.tsv только пункты меню" "$(comm -13 <(printf '%s\n' "$menu") <(printf '%s\n' "$none") | tr '\n' ' ')" ""

echo "== версии из каталога и новые версии"
shopt -s nocasematch; _detect_load; shopt -u nocasematch
miss=''
for k in "${!DT_OPTS[@]}"; do
  for v in ${DT_OPTS[$k]}; do
    [[ $v == - ]] && continue
    [[ $(_dnorm "$k" "$v.9") == "$v" ]] || miss+="$k:$v "
  done
done
check "любая версия из versions.tsv (с патч-номером) распознаётся — новые версии добавляются только в каталог" "$miss" ""
DT_UNKNOWN=(); ST_VERS=()
_dadd_ver node 99; _dadd_ver pythons 3.99.1; _dadd_ver jdks 1.99
check "версия вне каталога: не теряется, попадает в «не распознано»" "${DT_UNKNOWN[*]}" "node 99 pythons 3.99.1 jdks 1.99"
check "версия вне каталога не попадает в выбор" "${ST_VERS[node]:-}${ST_VERS[pythons]:-}${ST_VERS[jdks]:-}" ""
_dadd_ver node 99
check "повтор не дублируется" "${#DT_UNKNOWN[@]}" 3

echo "== версия вне каталога: ближайшая или рекомендуемая"
check "node 28 при 18…26: ближайшая 26" "$(detect_suggest node 28 '18 20 22 24 26' 24)" "nearest 26"
check "node 21 между 20 и 22: при равенстве старшая" "$(detect_suggest node 21 '18 20 22 24 26' 24)" "nearest 22"
check "node 12: слишком далеко — рекомендуемая по умолчанию" "$(detect_suggest node 12 '18 20 22 24 26' 24)" "recommended 24"
check "python 3.15 при …3.14: ближайшая 3.14" "$(detect_suggest pythons 3.15.0 '3.9 3.10 3.11 3.12 3.13 3.14' 3.12)" "nearest 3.14"
check "python 3.99: другой минор слишком далеко — рекомендуемая" "$(detect_suggest pythons 3.99 '3.9 3.10 3.11 3.12 3.13 3.14' 3.12)" "recommended 3.12"
check "python 4.0: другой мажорный — рекомендуемая" "$(detect_suggest pythons 4.0 '3.12 3.13' 3.12)" "recommended 3.12"
check "go 1.21 при 1.23…1.27: ближайшая 1.23" "$(detect_suggest go 1.21 '1.23 1.24 1.25 1.26 1.27' 1.26)" "nearest 1.23"
check "jdk 1.7 → 7: ближайшая 8" "$(detect_suggest jdks 1.7 '8 11 17 21 25' 17)" "nearest 8"
check ".NET 12 при 8.0…11.0: ближайшая 11.0" "$(detect_suggest dotnetall 12 '6.0 8.0 9.0 10.0 11.0' -)" "nearest 11.0"
check "нет версии по умолчанию: старшая из каталога" "$(detect_suggest node 1 '18 20 22' -)" "recommended 22"
check "не число: рекомендуемая" "$(detect_suggest node latest '18 20 22' 20)" "recommended 20"
check "у стека нет каталога: код 1" "$(detect_suggest rust 1.80 '' ''; echo "rc=$?")" "rc=1"
declare -A SEL=() VER_OPTS=([node]='18 20 22 24 26' [go]='1.25 1.26') VER_SEL=() VER_DEF=([node]=24 [go]=1.26)
STACK_KEYS=(node go)
detect_select '{"stacks":[{"key":"node","versions":[],"source":"package.json"},{"key":"go","versions":["1.25"],"default":"1.25","source":"go.mod"}],"unknown":["node 28","go 1.99"]}'
check "версии вне каталога добавлены к выбору" "${VER_SEL[node]}|${VER_SEL[go]}" "26|1.25 1.26"
check "по умолчанию: старшая найденная, а без найденных — выбранная" "${VER_DEF[node]}|${VER_DEF[go]}" "26|1.25"
check "в сообщении видно, что выбрано вместо" "$(detect_report '{"stacks":[],"unknown":["node 28","go 1.99"]}' 2)" "Проиндексировано, выбрано инструментов: 2. Не распознано: node 28 (выбрана ближайшая: 26), go 1.99 (выбрана рекомендуемая: 1.26)."

detect_list github https://api.mock acme org https://api.mock/acme "$MOCK_TOKEN"
check "тип владельца: org / user (в списке и в пункте)" "$(printf '%s\n' "${DT_LIST[@]}" | cut -f4 | tr '\n' ',')" "org,org,org,user,"
check "человеческий разбор: токен, итог, организация" "$(printf '%s|' "${DT_SUMMARY[@]}")" "Токен принят, аккаунт me.|Найдено репозиториев: 4 (приватных 2, публичных 2).|Организация acme: доступ есть, репозиториев 3.|"
check "в разборе нет сырых кодов и адресов" "$(printf '%s' "${DT_SUMMARY[*]}" | grep -c 'HTTP\|http')" 0
detect_list github https://api.mock locked org https://api.mock/locked "$MOCK_TOKEN"
check "403 у организации: понятная фраза, что делать" "${DT_SUMMARY[-1]}" "Нет доступа к организации locked: одобрите токен у владельца организации."
detect_list github https://api.mock ghost org https://api.mock/ghost "$MOCK_TOKEN"
check "организация без репозиториев: понятная фраза" "${DT_SUMMARY[-1]%% (*}" "Организация ghost: репозиториев не найдено"
detect_list github https://git.mock priv repo https://git.mock/priv "$MOCK_TOKEN"
check "репозиторий по ссылке — «текущий», тип по владельцу" "$(printf '%s' "${DT_LIST[0]}" | cut -f1,3,4,5 | tr '\t' ' ')" "github:priv current user private"
echo "== несколько репозиториев сразу"
unset RUNNER_API_TOKEN
merged=$(detect_merge "$(detect_run https://git.mock/pub)" "$(detect_run https://git.mock/pub)")
check "объединение одинаковых: стеки не дублируются" "$(j "$merged" '.stacks|length')" "$(j "$(detect_run https://git.mock/pub)" '.stacks|length')"
check "объединение: версии не дублируются" "$(j "$merged" '.stacks[]|select(.key=="node")|.versions|join(",")')" 20
detect_apply_many "" https://git.mock/pub https://git.mock/plain
check "один репозиторий не прочитался: остальное применено, в сообщении видно" "$DT_FAILED,$(grep -c 'Не удалось проверить репозиториев: 1' <<<"$DT_MSG")" "1,1"
detect_apply_many "" https://git.mock/plain
check "ни один не прочитался: сообщение об ошибке" "$(grep -c 'не удалась\|Индексация' <<<"$DT_MSG")" 1
detect_list gitlab https://gl.mock g org https://gl.mock/g "$MOCK_TOKEN"
check "GitLab: все проекты токена, internal — приватный" "$(printf '%s,' "${DT_LIST[@]%%$'\t'*}")$(printf '%s\n' "${DT_LIST[@]}" | cut -f3 | tr '\n' ',')" "gitlab:g/p,gitlab:g/q,private,public,"

echo "== замена выбора меню"
declare -A SEL=() VER_OPTS=() VER_SEL=() VER_DEF=()
STACK_KEYS=(node pythons jdks go docker rust ruby dotnetall)
for k in "${STACK_KEYS[@]}"; do SEL[$k]=1; done
VER_OPTS=([node]="18 20 22 24 26" [pythons]="3.9 3.10 3.11 3.12" [jdks]="8 11 17 21" [go]="1.25 1.26" [dotnetall]="8.0 9.0")
VER_SEL=([node]="22 24" [pythons]="3.9 3.12" [jdks]="8 11 17 21" [go]="1.25 1.26" [dotnetall]="8.0 9.0"); VER_DEF=([node]=24 [pythons]=3.12 [jdks]=17 [go]=1.26)
detect_select "$(detect_run https://git.mock/pub)"
check "найденное отмечено, остальное снято" "${SEL[node]}${SEL[pythons]}${SEL[jdks]}${SEL[go]}${SEL[docker]}${SEL[rust]}${SEL[ruby]}${SEL[dotnetall]}" 11111110
check "версии заменены найденными" "${VER_SEL[node]}|${VER_SEL[pythons]}|${VER_SEL[jdks]}" "20 24|3.10 3.11 3.12|8"
check "по умолчанию — старшая найденная" "${VER_DEF[node]}|${VER_DEF[pythons]}|${VER_DEF[jdks]}" "20|3.12|8"
check "нет версий в каталоге: остаётся версия по умолчанию меню" "${VER_SEL[go]}" "1.26"
check "число отмеченных" "$DT_COUNT" 7

echo "== итоговое сообщение"
detect_apply https://git.mock/pub
check "успех: одна строка, без отдельного экрана" "$(wc -l <<<"$DT_MSG")" 1
[[ $DT_MSG == "Проиндексировано, выбрано инструментов: "*"(из кеша)"*"Не распознано: go 1.21, node 12"* || $DT_MSG == "Проиндексировано, выбрано инструментов: "*"Не распознано:"* ]] && ok "сообщение: $DT_MSG" || bad "сообщение: $DT_MSG"
SEL[node]=1; VER_SEL[node]="22 24"
detect_apply https://git.mock/priv
check "приватный без токена: сообщение об ошибке, выбор не менялся" "${VER_SEL[node]}" "22 24"
[[ $DT_MSG == "Индексация не удалась: "*"личный токен"*"Выбор инструментов не изменён." ]] && ok "сообщение: $DT_MSG" || bad "сообщение: $DT_MSG"
detect_apply https://git.mock/priv "$MOCK_TOKEN"
check "токен через аргумент detect_apply работает" "${VER_SEL[node]}" 22
check "токен не остался в окружении меню" "${RUNNER_API_TOKEN:-}" ""
MENU_LANG=en detect_apply https://git.mock/plain
[[ $DT_MSG == "Indexing failed: the server does not support partial clone. The tool selection is unchanged." ]] && ok "английский текст: $DT_MSG" || bad "английский текст: $DT_MSG"

exit $fail
