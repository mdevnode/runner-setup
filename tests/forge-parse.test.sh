#!/usr/bin/env bash
# Проверка разбора ссылок на репозиторий (linux/forge.sh): bash tests/forge-parse.test.sh
# Сеть не нужна: для «безликих» адресов задаётся площадка явно.
set -u
source "$(dirname "$0")/../linux/forge.sh"
repo_probe_plat() { :; }   # без сети
fail=0
ok()  { # ССЫЛКА ПОДСКАЗКА ПЛОЩАДКА СЕРВЕР ПУТЬ ИМЯ
  if repo_parse "$1" "$2" && [[ "$RP_PLAT|$RP_SERVER|$RP_PATH|$RP_NAME" == "$3|$4|$5|$6" ]]; then echo "ok   $1"
  else echo "FAIL $1 → $RP_PLAT|$RP_SERVER|$RP_PATH|$RP_NAME ${RP_ERR:-}"; fail=1; fi
}
bad() { if repo_parse "$1" "$2"; then echo "FAIL $1 (ожидалась ошибка)"; fail=1; else echo "ok   $1 → $RP_ERR"; fi; }
ok https://github.com/mdevnode/runner-setup ''     github https://github.com mdevnode/runner-setup mdevnode-runner-setup
ok mdevnode/Runner.Setup                    ''     github https://github.com mdevnode/Runner.Setup mdevnode-runner-setup
ok https://github.com/o/r/tree/main/docs    ''     github https://github.com o/r o-r
ok git@github.com:o/r.git                   ''     github https://github.com o/r o-r
ok github.com/o/r                           ''     github https://github.com o/r o-r
ok 'https://github.com/o/r?tab=readme'      ''     github https://github.com o/r o-r
ok https://gitlab.com/grp/sub/proj/-/tree/main ''  gitlab https://gitlab.com grp/sub/proj grp-sub-proj
ok grp/sub/proj                             gitlab gitlab https://gitlab.com grp/sub/proj grp-sub-proj
ok https://gitlab.example.org/a/b.git       ''     gitlab https://gitlab.example.org a/b a-b
ok https://codeberg.org/u/r                 ''     gitea  https://codeberg.org u/r u-r
ok http://git.corp.local:3000/u/R_1         gitea  gitea  http://git.corp.local:3000 u/R_1 u-r-1
ok u/r                                      gitea  gitea  https://gitea.com u/r u-r
bad https://git.corp.local/u/r              ''
bad https://github.com/a/b                  gitlab
bad 'Владелец/репо'                         ''
bad owner                                   ''
bad ''                                      ''
exit $fail
