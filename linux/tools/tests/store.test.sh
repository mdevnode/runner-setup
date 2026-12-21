#!/usr/bin/env bash
set -u
source "$(dirname "$0")/../../../linux/common.sh" >/dev/null 2>&1
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
T=$(mktemp -d); trap 'command rm -rf -- "$T"' EXIT
printf 'payload' > "$T/src.tgz"; H=$(sha256sum "$T/src.tgz" | cut -d' ' -f1)
STORE_DIR="$T/store"
run() { "$@"; }
curl() { local o= a; while [[ $# -gt 0 ]]; do [[ $1 == -o ]] && { o=$2; shift; }; a=$1; shift; done; cp -f -- "${a#file://}" "$o"; }
sha256_check() { local g; g=$(sha256sum "$1" | cut -d' ' -f1); [[ -z ${2:-} || ${g,,} == "${2,,}" ]]; }

KEEP_PKGS=0; OFFLINE=0
fetch_pkg demo 1.0 "file://$T/src.tgz" "$T/o1" "$H" >/dev/null 2>&1; chk 'сеть без --save-packages: файл получен' "$(cat "$T/o1")" payload
chk 'без --save-packages папка не создана' "$([[ -e $T/store ]] && echo есть || echo нет)" нет
KEEP_PKGS=1
fetch_pkg demo 1.0 "file://$T/src.tgz" "$T/o2" "$H" >/dev/null 2>&1
chk 'сохранён в папку' "$(cat "$T/store/demo/src.tgz")" payload
chk 'index.tsv: 7 столбцов' "$(awk -F'\t' '{print NF}' "$T/store/index.tsv")" 7
chk 'index.tsv: хеш' "$(cut -f4 "$T/store/index.tsv")" "$H"
chk 'store_sha по индексу' "$(store_sha demo src.tgz)" "$H"
KEEP_PKGS=0; OFFLINE=1
fetch_pkg demo 1.0 "file:///nope/src.tgz" "$T/o3" >/dev/null 2>&1; chk 'офлайн, есть в папке, хеш из индекса' "$(cat "$T/o3")" payload
printf 'broken' > "$T/store/demo/src.tgz"
fetch_pkg demo 1.0 "file:///nope/src.tgz" "$T/o4" >/dev/null 2>&1; chk 'офлайн, плохой хеш: код 1' "$?" 1
command rm -f -- "$T/store/demo/src.tgz"
fetch_pkg demo 1.0 "file:///nope/src.tgz" "$T/o5" >/dev/null 2>&1; chk 'офлайн, файла нет: код 1' "$?" 1
fetch_pkg other 1.0 "file:///nope/x.tgz" "$T/o6" >/dev/null 2>&1; chk 'офлайн, нет хеша: код 1' "$?" 1
chk 'папка по умолчанию' "$(STORE_DIR= SUDO_USER= store_root)" "$(user_home root)/.cache/runner-setup/packages"
chk 'store_version: самая новая 1.x' "$(printf 'demo\t1.0\tdemo/a\th\t1\td\tu\ndemo\t1.10.2\tdemo/b\th\t1\td\tu\ndemo\t1.9.0\tdemo/c\th\t1\td\tu\n' > "$T/store/index.tsv"; store_version demo 1)" 1.10.2
chk 'store_version: нет такой' "$(store_version demo 2)" ''
chk 'store_version: точная' "$(store_version demo 1.9.0)" 1.9.0

STORE_DIR="$T/store2"; mkdir -p "$STORE_DIR"
printf 'node\t22.1.0\tnode/a\tx\t1\td\tu\nnode\t22.10.2\tnode/b\ty\t1\td\tu\nnode\t24.0.0\tnode/c\tz\t1\td\tu\ngo\t1.26.3\tgo/a\tx\t1\td\tu\ngo\t1.26\tgo/b\tx\t1\td\tu\n' > "$STORE_DIR/index.tsv"
chk 'store_version: новейший патч major' "$(store_version node 22)" 22.10.2
chk 'store_version: нет такой major' "$(store_version node 20)" ""
chk 'store_version: линия Go' "$(store_version go 1.26)" 1.26.3
chk 'store_version: точная версия' "$(store_version go 1.26.3)" 1.26.3
TOOLCACHE="$T/tc"; TCA=x64
for v in 22.1.0 22.3.4 24.0.0 220.1.0; do mkdir -p "$TOOLCACHE/node/$v/$TCA"; touch "$TOOLCACHE/node/$v/$TCA.complete"; done
tc_prune node 22.10.2 22 >/dev/null 2>&1
chk 'tc_prune: старые патчи линии удалены' "$(ls "$TOOLCACHE/node" | tr '\n' ' ')" '220.1.0 24.0.0 '
STORE_DIR="$T/store3"; KEEP_PKGS=1; OFFLINE=0; CALLS=''
log() { :; }; warn() { :; }; lic_ask() { return 1; }
pacman() { local a c=''; CALLS+="pacman $* | "; for a in "$@"; do [[ $c == 1 ]] && { mkdir -p "$a"; printf 'p' > "$a/jq-1.7-1-x86_64.pkg.tar.zst"; printf 's' > "$a/jq-1.7-1-x86_64.pkg.tar.zst.sig"; }; c=''; [[ $a == --cachedir ]] && c=1; done; return 0; }
zypper() { local a c=''; CALLS+="zypper $* | "; for a in "$@"; do [[ $c == 1 ]] && { mkdir -p "$a/repo-oss/x86_64"; printf 'z' > "$a/repo-oss/x86_64/jq-1.7-1.x86_64.rpm"; }; c=''; [[ $a == --pkg-cache-dir ]] && c=1; done; return 0; }
store_mgr() { echo pacman; }
store_pkgs jq; chk 'pacman: файл в индексе, .sig пропущен' "$(cut -f1,2,3 "$STORE_DIR/index.tsv")" "pacman	jq-1.7-1-x86_64	pacman/jq-1.7-1-x86_64.pkg.tar.zst"
KEEP_PKGS=0; OFFLINE=1; CALLS=''
store_pkgs jq; chk 'pacman офлайн: ставится из папки' "$CALLS" "pacman -U --needed --noconfirm $STORE_DIR/pacman/jq-1.7-1-x86_64.pkg.tar.zst | "
printf 'x' > "$STORE_DIR/pacman/jq-1.7-1-x86_64.pkg.tar.zst"; store_pkgs jq; chk 'pacman офлайн: плохой хеш — код 1' "$?" 1
store_mgr() { echo zypper; }; KEEP_PKGS=1; OFFLINE=0
store_pkgs jq; chk 'zypper: вложенная папка репозитория в индексе' "$(grep -c "^zypper	.*	zypper/repo-oss/x86_64/jq-1.7-1.x86_64.rpm	" "$STORE_DIR/index.tsv")" 1
KEEP_PKGS=0; OFFLINE=1; CALLS=''
store_pkgs jq; chk 'zypper офлайн: без обновления репозиториев' "$CALLS" "zypper --non-interactive --no-refresh install $STORE_DIR/zypper/repo-oss/x86_64/jq-1.7-1.x86_64.rpm | "
store_mgr() { return 1; }; chk 'нет менеджера пакетов: код 2' "$(store_pkgs jq; echo $?)" 2
STORE_DIR="$T/store4"; mkdir -p "$STORE_DIR"
printf 'node\t22.10.2\tnode/a\th\t20971520\td\tu\nnode\t24.0.0\tnode/b\th\t10485760\td\tu\nnode\t220.1.0\tnode/c\th\t10485760\td\tu\ngo\t1.26.3\tgo/a\th\t5242880\td\tu\n' > "$STORE_DIR/index.tsv"
chk 'store_cached_mb: версия 22 (не 220)' "$(store_cached_mb node 22)" 20
chk 'store_cached_mb: две версии' "$(store_cached_mb node 22 24)" 30
chk 'store_cached_mb: без версий — всё по ключу' "$(store_cached_mb go)" 5
chk 'store_cached_mb: нет в папке' "$(store_cached_mb rust)" 0
exit $fail
