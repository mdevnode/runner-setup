#!/usr/bin/env bash
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
P=$R/linux/prepare-env.sh
W=$R/windows/Prepare-Env.ps1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
source "$R/linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }

chk 'установщик dotnet: нет dot.net без закрепления' "$(grep -cE 'dot\.net/v1|install-scripts/main|/HEAD/install\.sh' "$P")" 0
chk 'установщик dotnet: вызов через закреплённую функцию (LTS и dotnetall)' "$(grep -c '^  fetch_dotnet_install$' "$P")" 2
chk 'Homebrew: install.sh берётся по коммиту, не по HEAD' "$(grep -c 'Homebrew/install/\$HOMEBREW_INSTALL_COMMIT/install.sh' "$P")" 1
chk 'Homebrew: SHA256 сверяется до запуска' "$(grep -c 'sha256_check "\$HI" "\$HOMEBREW_INSTALL_SHA"' "$P")" 1
chk 'dotnet-install: SHA256 сверяется в функции' "$(grep -c 'sha256_check "\$f" "\$DOTNET_INSTALL_SHA"' "$P")" 1
chk 'nbgv (Linux и Windows): версия закреплена' "$(grep -E 'tool install nbgv' "$P" "$W" | grep -c -- '--version')" 2
chk 'wix (Windows): установка и обновление с версией' "$(grep -cE 'tool install wix --version 7\.0\.1 .*tool update wix --version 7\.0\.1 |tool update wix --version 7\.0\.1 .*tool install wix --version 7\.0\.1 ' "$W")" 1
chk 'dotnet tool без версии не осталось' "$(grep -E 'tool (install|update) (nbgv|wix)' "$P" "$W" | grep -vc -- '--version')" 0

dn=$(sed -n 's/.*DOTNET_INSTALL_SHA=\([0-9a-f]*\).*/\1/p' "$P"); dc=$(sed -n 's/^DOTNET_INSTALL_COMMIT=\([0-9a-f]*\).*/\1/p' "$P")
hn=$(sed -n 's/.*HOMEBREW_INSTALL_SHA=\([0-9a-f]*\).*/\1/p' "$P"); hc=$(sed -n 's/^HOMEBREW_INSTALL_COMMIT=\([0-9a-f]*\);.*/\1/p' "$P")
chk 'формат SHA256 dotnet-install' "$([[ $dn =~ ^[0-9a-f]{64}$ ]] && echo ok)" ok
chk 'формат SHA256 Homebrew install.sh' "$([[ $hn =~ ^[0-9a-f]{64}$ ]] && echo ok)" ok
chk 'формат коммита dotnet/install-scripts' "$([[ $dc =~ ^[0-9a-f]{40}$ ]] && echo ok)" ok
chk 'формат коммита Homebrew/install' "$([[ $hc =~ ^[0-9a-f]{40}$ ]] && echo ok)" ok

awk '/^fetch_dotnet_install\(\) \{/,/^\}/' "$P" > "$T/fn.sh"
run() { printf '%s\n' "$*" > "$T/run-args"; printf 'x' > "${@: -2:1}"; }
(
  TMPD=$T/tmpd; mkdir -p "$TMPD"
  DOTNET_INSTALL_COMMIT=$dc; DOTNET_INSTALL_SHA=$(printf 'x' | sha256sum | cut -d' ' -f1)
  source "$T/fn.sh"; fetch_dotnet_install
  echo "rc=$?"
) > "$T/ok.out" 2>&1
chk 'dotnet-install: совпавший SHA256 пропускается' "$(tail -n1 "$T/ok.out")" 'rc=0'
chk 'dotnet-install: URL закреплён коммитом' "$(grep -c "install-scripts/$dc/src/dotnet-install.sh" "$T/run-args")" 1

(
  TMPD=$T/tmpd2; mkdir -p "$TMPD"
  DOTNET_INSTALL_COMMIT=$dc; DOTNET_INSTALL_SHA=$dn
  source "$T/fn.sh"; fetch_dotnet_install
  echo "rc=$?"
) > "$T/bad.out" 2>&1
chk 'dotnet-install: чужой файл отклоняется (нет rc=0)' "$(grep -c '^rc=0$' "$T/bad.out")" 0

if (( fail )); then echo "FAIL dotnet-homebrew-pins"; exit 1; fi
echo "ok   dotnet-homebrew-pins"
