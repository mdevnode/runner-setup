#!/usr/bin/env bash
set -u
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export MENU_LANG=ru RS_STATE=$T/state RS_LOG_DIR=$T/log RS_LOG=
mkdir -p "$RS_STATE" "$T/bin"
source "$ROOT/linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: «$2» != «$3»"; fail=1; fi; }
PKGS=''
pkg_installed() { [[ " $PKGS " == *" $1 "* ]]; }
mkdock() {
  case $1 in
    ok)   printf '#!/bin/sh\n[ "$1" = "--version" ] && echo "Docker version 27.3.1, build ce12230"; exit 0\n' ;;
    down) printf '#!/bin/sh\n[ "$1" = "--version" ] && { echo "Docker version 27.3.1, build ce12230"; exit 0; }\nexit 1\n' ;;
    broken) printf '#!/bin/sh\necho oops >&2; exit 127\n' ;;
  esac > "$T/bin/docker"; chmod +x "$T/bin/docker"
}
mkdir -p "$T/sys"; for c in awk grep head tr sed cat date mkdir timeout sh dirname printf rm chmod env sleep mktemp; do for d in /usr/bin /bin; do [[ -x $d/$c ]] && { ln -sf "$d/$c" "$T/sys/$c"; break; }; done; done
export PATH="$T/bin:$T/sys"
run() { tool_state_reset; tool_state "$1"; }

echo "== ключ не описан в state.tsv"
run base; chk "base: код 1 (проверка по столбцу check)" "$?" 1

echo "== ничего нет"
PKGS=''; rm -f "$T/bin/docker"; run docker
chk "нет пакета и команды: не установлен" "$TS_INSTALLED" 0

echo "== только команда"
mkdock ok; PKGS=''; run docker
chk "команда без пакета: установлен, источник command" "$TS_INSTALLED,$TS_SOURCE" "1,command"
chk "версия из вывода команды" "$TS_VERSION" "27.3.1"
chk "docker info отвечает" "$TS_PROBE" ok

echo "== установщик и команда"
PKGS='docker-ce'; run docker
chk "пакет и команда: источник installer, версия из команды" "$TS_INSTALLED,$TS_SOURCE,$TS_VERSION,$TS_BROKEN" "1,installer,27.3.1,0"
chk "подпись: уже установлено (установщик), 27.3.1" "$(ts_note)" "уже установлено (установщик), 27.3.1"

echo "== служба не отвечает"
mkdock down; run docker
chk "команда есть, docker info — нет: проба fail" "$TS_PROBE" fail
chk "подпись с «не отвечает»" "$(ts_note)" "уже установлено (установщик), 27.3.1 / не отвечает"

echo "== установщик знает, команда не работает"
mkdock broken; run docker
chk "установлен, но не работает" "$TS_INSTALLED,$TS_BROKEN,$TS_SOURCE" "1,1,installer"
chk "подпись: установлено, но не работает" "$(ts_note)" "установлено, но не работает (установщик)"

echo "== пакет из журнала установок (группа ключа)"
rm -f "$T/bin/docker"; PKGS='my-docker-pkg'
printf 'pkg\tmy-docker-pkg\t\tDOCKER\n' > "$RS_STATE/manifest-all.tsv"
run docker
chk "пакет из manifest с группой DOCKER найден" "$TS_INSTALLED,$TS_SOURCE,$TS_BROKEN" "1,installer,1"

echo "== строка state: в логе"
RS_LOG=$T/log/test.log; mkdir -p "$T/log"; : > "$RS_LOG"; export RS_LOG
mkdock ok; PKGS='docker-ce'; run docker
chk "в лог записана одна строка state: docker" "$(grep -c 'state: docker = стоит' "$RS_LOG")" 1
tool_state docker; chk "повторный запрос берётся из кеша (строка не дублируется)" "$(grep -c 'state: docker' "$RS_LOG")" 1

echo "== облачные CLI (kubectl, terraform): версия из вывода"
printf '#!/bin/sh\necho "Client Version: v1.31.0"; echo "Kustomize Version: v5.4.2"\n' > "$T/bin/kubectl"; chmod +x "$T/bin/kubectl"
printf '#!/bin/sh\necho "Terraform v1.9.5"; echo "on linux_amd64"\n' > "$T/bin/terraform"; chmod +x "$T/bin/terraform"
PKGS=''; run cloud;     chk "kubectl: версия 1.31.0 (первое совпадение)" "$TS_INSTALLED,$TS_VERSION,$TS_SOURCE" "1,1.31.0,command"
run terraform; chk "terraform: версия 1.9.5" "$TS_VERSION" "1.9.5"
run aws; chk "aws без команды: не установлен" "$TS_INSTALLED" 0

echo "== языки: версия из вывода (stderr, нестандартные форматы)"
printf '#!/bin/sh\necho "javac 17.0.9" >&2\n' > "$T/bin/javac"; printf '#!/bin/sh\necho "Lua 5.4.6  Copyright (C) 1994-2023 Lua.org, PUC-Rio"\n' > "$T/bin/lua"
printf '#!/bin/sh\necho "This is perl 5, version 36, subversion 0 (v5.36.0) built for x86_64-linux"\n' > "$T/bin/perl"
chmod +x "$T/bin/javac" "$T/bin/lua" "$T/bin/perl"
run java; chk "javac -version (вывод в stderr): 17.0.9" "$TS_VERSION" "17.0.9"
run lua;  chk "lua -v: 5.4.6" "$TS_VERSION" "5.4.6"
run perl; chk "perl -v: 5.36.0 (первое совпадение с точкой)" "$TS_VERSION" "5.36.0"
run rust; chk "rustc нет: не установлен" "$TS_INSTALLED" 0

echo "== сборка: нестандартные форматы"
printf '#!/bin/sh\necho "Version: ImageMagick 7.1.1-8 Q16-HDRI x86_64 https://imagemagick.org"\n' > "$T/bin/magick"
printf '#!/bin/sh\necho "vcpkg package management program version 2024-09-30-abc"\n' > "$T/bin/vcpkg"
chmod +x "$T/bin/magick" "$T/bin/vcpkg"
run imagemagick; chk "magick -version: 7.1.1" "$TS_VERSION" "7.1.1"
run vcpkg; chk "vcpkg: установлен, версия-дата не разбирается" "$TS_INSTALLED,$TS_VERSION" "1,"
run sbt;   chk "sbt не описан: код 1 (проверка по check)" "$?" 1
echo "== службы: версия из вывода"
printf '#!/bin/sh\necho "Redis server v=7.2.4 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64"\n' > "$T/bin/redis-server"
printf '#!/bin/sh\necho "db version v8.0.1"\n' > "$T/bin/mongod"
printf '#!/bin/sh\necho "3.13.7"\n' > "$T/bin/rabbitmqctl"
chmod +x "$T/bin/redis-server" "$T/bin/mongod" "$T/bin/rabbitmqctl"
run redis;    chk "redis-server --version: 7.2.4" "$TS_VERSION" "7.2.4"
run mongodb;  chk "mongod --version: 8.0.1" "$TS_VERSION" "8.0.1"
run rabbitmq; chk "rabbitmqctl version: 3.13.7" "$TS_VERSION" "3.13.7"
PKGS='redis-server'; rm -f "$T/bin/mongod"; run redis; chk "redis: пакет и команда — источник installer" "$TS_SOURCE" installer
run mongodb;  chk "mongod нет: не установлен" "$TS_INSTALLED" 0
echo "== Node/Python, браузеры, БД: версия из вывода (в том числе stderr)"
printf '#!/bin/sh\necho "conda 24.1.2"\n' > "$T/bin/conda"
printf '#!/bin/sh\necho "nginx version: nginx/1.24.0" >&2\n' > "$T/bin/nginx"
printf '#!/bin/sh\necho "Google Chrome 126.0.6478.55"\n' > "$T/bin/google-chrome"
printf '#!/bin/sh\necho "psql (PostgreSQL) 16.2"\n' > "$T/bin/psql"
chmod +x "$T/bin/conda" "$T/bin/nginx" "$T/bin/google-chrome" "$T/bin/psql"
PKGS=''
run miniconda;  chk "conda --version: 24.1.2" "$TS_VERSION" "24.1.2"
run webservers; chk "nginx -v (stderr): 1.24.0" "$TS_VERSION" "1.24.0"
run chrome;     chk "google-chrome --version: 126.0.6478.55" "$TS_VERSION" "126.0.6478.55"
run databases;  chk "psql --version: 16.2" "$TS_VERSION" "16.2"
run pipx;       chk "pipx нет: не установлен" "$TS_INSTALLED" 0
echo "== полный выбор: проверка состояния параллельно и один раз (замер времени)"
for c in gradle ant bazel golangci-lint latex magick clang redis-server rabbitmqctl conda psql nginx; do printf '#!/bin/sh\nsleep 0.3\necho "v 1.2.3"\n' > "$T/bin/$c"; chmod +x "$T/bin/$c"; done
KEYS=(gradle ant bazel golangci latex imagemagick llvm redis rabbitmq miniconda databases webservers)
tool_state_reset; PKGS=''
t0=$(date +%s%N); tool_state_warm "${KEYS[@]}"; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
chk "12 команд по 0.3 с проверены параллельно быстрее 2.5 с (последовательно ~3.6 с): ${ms} мс" "$(( ms < 2500 ))" 1
t0=$(date +%s%N); for k in "${KEYS[@]}"; do tool_state "$k"; done; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
chk "повторный проход по всем пунктам — из кеша, быстрее 0.3 с: ${ms} мс" "$(( ms < 300 ))" 1
tool_state gradle; chk "результат прогрева виден в кеше (версия 1.2.3)" "$TS_VERSION" "1.2.3"
eval "$(sed -n '/^declare -A KS_MEMO/,/^_key_size()/p' "$ROOT/menu-linux.sh" | sed '$d')"
CALLS=0; _key_size() { CALLS=$((CALLS + 1)); KS_MB=5 KS_DL='' KS_EST=0 KS_HAVE=1 KS_NOTE=note; }
declare -A VER_SEL=([node]="20 22")
key_size node; key_size node; key_size node
chk "key_size пересчитывается один раз, пока выбор версий не менялся" "$CALLS,$KS_MB,$KS_NOTE" "1,5,note"
VER_SEL[node]="22"; key_size node
chk "смена выбора версий пересчитывает пункт" "$CALLS" 2
export TC_ROOT=$T/tc TC_ARCH=x64 JDK_ROOT=$T/jvm DOTNET_DIRS=$T/dotnet
mkdir -p "$TC_ROOT/node/22.11.0" "$TC_ROOT/Python/3.12.7" "$TC_ROOT/go/1.26.1" "$JDK_ROOT/temurin-17-jdk/bin" "$DOTNET_DIRS/sdk/8.0.404"
for f in node/22.11.0 Python/3.12.7 go/1.26.1; do : > "$TC_ROOT/$f/x64.complete"; done
printf '#!/bin/sh\n' > "$JDK_ROOT/temurin-17-jdk/bin/java"; chmod +x "$JDK_ROOT/temurin-17-jdk/bin/java"
chk "стек: нет только недостающих версий node" "$(ver_missing node 22 24 | tr '\n' ' ')" "24 "
chk "стек: 3.1 не совпадает с 3.12" "$(ver_missing pythons 3.1 3.12 | tr '\n' ' ')" "3.1 "
chk "стек: go 1.26 есть, 1.2 нет" "$(ver_missing go 1.26 1.2 | tr '\n' ' ')" "1.2 "
chk "стек: JDK по папке temurin" "$(ver_missing jdks 17 21 | tr '\n' ' ')" "21 "
chk "стек: .NET по папке sdk" "$(ver_missing dotnetall 8.0 9.0 | tr '\n' ' ')" "9.0 "
chk "стек: не версионный ключ" "$(ver_stack docker && echo y || echo n)" n
exit $fail
