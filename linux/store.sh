#!/usr/bin/env bash
# Локальная папка пакетов: скачанные архивы с проверкой SHA-256 (подключается из common.sh).
#   --save-packages  сохранять скачанное в папку (и дописывать index.tsv: пакет, версия, файл, sha256, размер, дата, ссылка)
#   --offline        не ходить в сеть: брать только из папки (хеш — из index.tsv, если его нет в вызове); нет файла — остановка до установки
#   --store ПАПКА    своя папка (общая для машины, флешка, сетевой диск); по умолчанию ~/.cache/runner-setup/packages пользователя,
#                    запустившего sudo
# Сейчас через папку идут архивы uv, Node.js и Go; системные пакеты (apt, dnf …) и JDK — следующими шагами.
STORE_DIR=${RS_STORE:-}
KEEP_PKGS=${KEEP_PKGS:-0}
OFFLINE=${OFFLINE:-0}

store_root() {
  [[ -n $STORE_DIR ]] && { printf '%s' "$STORE_DIR"; return; }
  local h; h=$(user_home "${SUDO_USER:-root}"); printf '%s/.cache/runner-setup/packages' "${h:-/root}"
}
# store_sha КЛЮЧ ФАЙЛ → sha256 из index.tsv (последняя запись), пусто если нет
store_sha() {
  local ix; ix=$(store_root)/index.tsv; [[ -f $ix ]] || return 0
  awk -F'\t' -v k="$1" -v f="$1/$2" '$1 == k && $3 == f { h = $4 } END { if (h != "") print h }' "$ix"
}
# store_version КЛЮЧ ПРЕФИКС → самая новая версия из index.tsv, начинающаяся с ПРЕФИКС (22 → 22.11.0), пусто если нет; без сети
store_version() {
  local ix; ix=$(store_root)/index.tsv; [[ -f $ix ]] || return 0
  awk -F'\t' -v k="$1" -v p="$2" '$1 == k && ($2 == p || index($2, p ".") == 1) { print $2 }' "$ix" | sort -uV | tail -n 1
}
# fetch_pkg КЛЮЧ ВЕРСИЯ ССЫЛКА ФАЙЛ_НАЗНАЧЕНИЯ [SHA256]: из папки пакетов (хеш сверен) или из сети (хеш сверен), сохраняет по --save-packages.
# Код 1 — файла нет и сеть недоступна/запрещена (сообщение уже выведено).
fetch_pkg() {
  local key=$1 ver=$2 url=$3 dest=$4 sha=${5:-} f root got
  f=${url##*/}; f=${f%%\?*}; root=$(store_root)
  [[ -n $sha ]] || sha=$(store_sha "$key" "$f")
  if [[ -f $root/$key/$f ]]; then
    got=$(sha256sum "$root/$key/$f" | cut -d' ' -f1)
    if [[ -n $sha && ${got,,} == "${sha,,}" ]]; then cp -f -- "$root/$key/$f" "$dest"; log "$(_t env.store_hit "$root/$key/$f")"; return 0; fi
    warn "$(_t env.store_bad_hash "$root/$key/$f")"
  fi
  if (( OFFLINE )); then
    if [[ -z $sha ]]; then warn "$(_t env.offline_no_hash "$f" "$root")"; else warn "$(_t env.offline_missing "$f" "$root/$key")"; fi
    return 1
  fi
  run curl -fsSL -o "$dest" "$url" || return 1
  sha256_check "$dest" "$sha"
  if (( KEEP_PKGS )); then
    mkdir -p "$root/$key"; cp -f -- "$dest" "$root/$key/$f"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$key" "$ver" "$key/$f" "$(sha256sum "$dest" | cut -d' ' -f1)" "$(stat -c %s "$dest")" "$(date -u +%Y-%m-%d)" "$url" >> "$root/index.tsv"
    log "$(_t env.store_saved "$root/$key/$f")"
  fi
}
