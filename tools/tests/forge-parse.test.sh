#!/usr/bin/env bash
# Проверка разбора ссылок на репозиторий (linux/forge.sh): bash tools/tests/forge-parse.test.sh
# Сеть не нужна: для «безликих» адресов задаётся площадка явно.
set -u
source "$(dirname "$0")/../../linux/forge.sh"
repo_probe_plat() { :; }   # без сети
fail=0
ok()  { # ССЫЛКА ПОДСКАЗКА ПЛОЩАДКА СЕРВЕР ПУТЬ ИМЯ [ВИД repo|org] [URL] [ВИД-ПОДСКАЗКА]
  local k=${7:-repo} u=${8:-}
  if repo_parse "$1" "$2" "${9:-}" && [[ "$RP_PLAT|$RP_SERVER|$RP_PATH|$RP_NAME|$RP_KIND" == "$3|$4|$5|$6|$k" && ( -z $u || $RP_URL == "$u" ) ]]; then echo "ok   $1"
  else echo "FAIL $1 → $RP_PLAT|$RP_SERVER|$RP_PATH|$RP_NAME|$RP_KIND|$RP_URL ${RP_ERR:-}"; fail=1; fi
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
# организации и группы: раннер уровня организации
ok owner                                    ''     github https://github.com owner owner org https://github.com/owner
ok https://github.com/MyOrg                 ''     github https://github.com MyOrg myorg org https://github.com/MyOrg
ok https://github.com/orgs/MyOrg/people     ''     github https://github.com MyOrg myorg org https://github.com/MyOrg
ok https://github.com/organizations/o/settings/actions/runners '' github https://github.com o o org
ok https://github.com/o/r                   ''     github https://github.com o o org https://github.com/o org
ok https://codeberg.org/org/team/settings   ''     gitea  https://codeberg.org team team org
ok https://gitea.example.com/team           ''     gitea  https://gitea.example.com team team org
ok https://gitlab.com/groups/grp/sub/-/runners '' gitlab https://gitlab.com grp/sub grp-sub org https://gitlab.com/groups/grp/sub
ok https://gitlab.com/grp                   ''     gitlab https://gitlab.com grp grp org https://gitlab.com/groups/grp
ok https://gitlab.com/grp/sub               ''     gitlab https://gitlab.com grp/sub grp-sub org https://gitlab.com/groups/grp/sub org
ok https://gitlab.com/grp/sub               ''     gitlab https://gitlab.com grp/sub grp-sub repo https://gitlab.com/grp/sub
# повторный разбор URL организации (меню передаёт его скрипту) даёт то же
ok https://gitlab.com/groups/grp/sub        ''     gitlab https://gitlab.com grp/sub grp-sub org https://gitlab.com/groups/grp/sub
bad ''                                      ''
exit $fail
