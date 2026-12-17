#!/usr/bin/env bash
# Заготовка для проверок детектора (detect.test.sh, detect.test.ps1): локальные bare-репозитории вместо сервера и обёртка над git.
# Использование: source detect.fixture.sh КАТАЛОГ (задаёт окружение) или bash detect.fixture.sh КАТАЛОГ (только создаёт репозитории).
# Репозитории по ссылке https://git.mock/ИМЯ: pub (публичный), priv (нужен токен), plain (сервер без частичного клона), empty, lim, slow.
# Обёртка bin/git подменяет ссылку на локальный репозиторий и эмулирует: приватность (без заголовка Authorization — отказ), MOCK_OFFLINE=1 (нет сети),
# MOCK_SLOW=1 (fetch зависает на 10 с); все вызовы пишет в git.log (подкоманда, AUTH=ok|none, аргументы; GITSIZE — размер .git после fetch).
T=$1
REAL_GIT=$(command -v git); export REAL_GIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
SRV=$T/srv; mkdir -p "$SRV" "$T/bin"; export MOCK_SRV=$SRV MOCK_LOG=$T/git.log; : > "$MOCK_LOG"
export RS_DETECT_CACHE=$T/cache
export MOCK_TOKEN='ghp_SECRET_TOKEN_123'

# Обёртка над git: https://git.mock/ИМЯ → локальный bare-репозиторий; приватные (MOCK_PRIVATE) требуют заголовок Authorization
cat > "$T/bin/git" <<'EOF'
#!/usr/bin/env bash
args=() sub='' url=''
for a in "$@"; do
  if [[ $a == https://git.mock/* ]]; then url=$a; n=${a#https://git.mock/}; n=${n%.git}; a=file://$MOCK_SRV/$n.git; fi
  [[ -z $sub && $a != -* && $a != *=* && $a != credential.helper= ]] && sub=$a
  args+=("$a")
done
hdr=none; i=0
while (( i < ${GIT_CONFIG_COUNT:-0} )); do v=GIT_CONFIG_VALUE_$i; [[ ${!v} == "Authorization: Basic $(printf 'x-access-token:%s' "$MOCK_TOKEN" | base64 -w0)" ]] && hdr=ok; i=$((i + 1)); done
printf '%s AUTH=%s ARGS=%s\n' "$sub" "$hdr" "$*" >> "$MOCK_LOG"
if [[ $sub == ls-remote || $sub == fetch ]]; then
  if [[ -n ${MOCK_OFFLINE:-} ]]; then echo "fatal: unable to access '$url': Could not resolve host: git.mock" >&2; exit 128; fi
  if [[ -n $url ]]; then n=${url#https://git.mock/}; n=${n%.git}
    [[ -d $MOCK_SRV/$n.git ]] || { echo "fatal: repository '$url' not found" >&2; exit 128; }
    if [[ " ${MOCK_PRIVATE:-} " == *" $n "* && $hdr != ok ]]; then echo "fatal: could not read Username for 'https://git.mock': terminal prompts disabled" >&2; exit 128; fi
  fi
  [[ $sub == fetch && -n ${MOCK_SLOW:-} ]] && sleep 10
fi
"$REAL_GIT" -c protocol.file.allow=always "${args[@]}"; rc=$?
[[ $sub == fetch && -d .git ]] && echo "GITSIZE=$(du -sk .git | cut -f1)" >> "$MOCK_LOG"
exit $rc
EOF
chmod +x "$T/bin/git"

mkrepo() { # имя [filter=1|0]: рабочая копия $T/w/ИМЯ и bare $SRV/ИМЯ.git
  local n=$1 f=${2:-1}
  "$REAL_GIT" init -q -b main "$T/w/$n" && "$REAL_GIT" init -q --bare -b main "$SRV/$n.git"
  [[ $f == 1 ]] && "$REAL_GIT" -C "$SRV/$n.git" config uploadpack.allowFilter true
  "$REAL_GIT" -C "$SRV/$n.git" config uploadpack.allowAnySHA1InWant true
  "$REAL_GIT" -C "$T/w/$n" remote add origin "$SRV/$n.git"
}
push() { "$REAL_GIT" -C "$T/w/$1" add -A && "$REAL_GIT" -C "$T/w/$1" commit -q -m "${2:-c}" && "$REAL_GIT" -C "$T/w/$1" push -q origin main; }

# Проект: Node (engines), Python-матрица в workflow, Go (версии вне каталога), Docker, Maven + Java 1.8, Rust
mkrepo pub
W=$T/w/pub; mkdir -p "$W/.github/workflows" "$W/svc/api" "$W/docs"
echo '{"name":"x","engines":{"node":">=20"}}' > "$W/package.json"
printf 'name: ci\njobs:\n  t:\n    steps:\n      - uses: actions/setup-python@v5\n        with:\n          python-version: ["3.10", "3.11", "3.12"]\n      - uses: actions/setup-node@v4\n        with:\n          node-version: 12\n' > "$W/.github/workflows/ci.yml"
printf 'module x\n\ngo 1.21\n' > "$W/go.mod"
printf 'FROM python:3.12-slim\n' > "$W/svc/api/Dockerfile"
printf '<project><properties><java.version>1.8</java.version></properties></project>\n' > "$W/svc/pom.xml"
echo '[package]' > "$W/Cargo.toml"
head -c 100000 /dev/urandom | base64 > "$W/docs/big.txt"
push pub

# Приватный репозиторий (нужен токен), пустой и без частичного клона
mkrepo priv; echo '{"engines":{"node":"22"}}' > "$T/w/priv/package.json"; printf 'go 1.25\n' > "$T/w/priv/go.mod"; push priv
mkrepo plain 0; echo '{"engines":{"node":"22"}}' > "$T/w/plain/package.json"; push plain
"$REAL_GIT" init -q --bare -b main "$SRV/empty.git"
export MOCK_PRIVATE=priv

mkrepo lim; W=$T/w/lim; mkdir -p "$W/.github/workflows"
echo '{"engines":{"node":"22"}}' > "$W/package.json"
printf 'python-version: 3.12\n' > "$W/.github/workflows/ci.yml"
{ printf '[project]\n'; head -c 3000 /dev/zero | tr '\0' '#'; printf '\nrequires-python = ">=3.9"\n'; } > "$W/pyproject.toml"; push lim
# Репозиторий в формате SHA-256 («sha256»): временный sha1-репозиторий на нём падает с «mismatched algorithms»
"$REAL_GIT" init -q -b main --object-format=sha256 "$T/w/sha256" && "$REAL_GIT" init -q --bare -b main --object-format=sha256 "$SRV/sha256.git"
"$REAL_GIT" -C "$SRV/sha256.git" config uploadpack.allowFilter true; "$REAL_GIT" -C "$SRV/sha256.git" config uploadpack.allowAnySHA1InWant true
"$REAL_GIT" -C "$T/w/sha256" remote add origin "$SRV/sha256.git"; echo '{"engines":{"node":"22"}}' > "$T/w/sha256/package.json"; push sha256
mkrepo slow; echo '{}' > "$T/w/slow/package.json"; push slow

# Репозиторий «cov»: характерные файлы инструментов (проверка покрытия правил)
mkrepo cov
W=$T/w/cov; mkdir -p "$W/.github/workflows" "$W/helm" "$W/ops"
touch "$W/build.xml" "$W/WORKSPACE" "$W/build.sbt" "$W/deps.edn" "$W/Project.toml" "$W/a.lua" "$W/dune-project" "$W/m.f90" "$W/x.Rproj" "$W/Makefile.PL" "$W/a.swift" "$W/A.java" \
  "$W/phpunit.xml" "$W/CMakeLists.txt" "$W/.clang-format" "$W/vcpkg.json" "$W/a.vcxproj" "$W/a.wxs" "$W/ServiceManifest.xml" "$W/environment.yml" "$W/.nvmrc" "$W/pnpm-lock.yaml" \
  "$W/yarn.lock" "$W/Brewfile" "$W/a.tex" "$W/Doxyfile" "$W/.shellcheckrc" "$W/.golangci.yml" "$W/a.ps1" "$W/a.sql" "$W/Android.mk" "$W/Appfile" "$W/Containerfile" "$W/Pulumi.yaml" \
  "$W/a.pkr.hcl" "$W/.terraform-version" "$W/.tflint.hcl" "$W/.gitleaks.toml" "$W/a.bicep" "$W/azure-pipelines.yml" "$W/azure.yaml" "$W/samconfig.toml" "$W/cdk.json" "$W/cloudbuild.yaml" \
  "$W/helm/Chart.yaml" "$W/kustomization.yaml" "$W/skaffold.yaml" "$W/ansible.cfg" "$W/nginx.conf" "$W/codeql-config.yml" "$W/playwright.config.ts"
printf 'apply plugin: "com.android.application"\nandroid { ndkVersion "26.1" }\n' > "$W/build.gradle"
printf "gem 'fastlane'\n" > "$W/Gemfile"
printf 'Import-Module Az.Accounts\n' > "$W/b.ps1"
printf 'services:\n  a:\n    image: redis:7\n  b:\n    image: "rabbitmq:3"\n  c:\n    image: mongo:6\n  d:\n    image: postgres:16\n' > "$W/docker-compose.yml"
printf 'jobs:\n  s:\n    steps:\n      - uses: github/codeql-action/init@v3\n' > "$W/.github/workflows/codeql.yml"
printf '{"devDependencies":{"@playwright/test":"1","selenium-webdriver":"4","chromedriver":"1"}}\n' > "$W/package.json"
push cov
