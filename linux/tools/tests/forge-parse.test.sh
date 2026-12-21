#!/usr/bin/env bash
set -u
source "$(dirname "$0")/../../../linux/forge.sh"
repo_probe_plat() { :; }
fail=0
ok()  {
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
ok https://gitlab.com/groups/grp/sub        ''     gitlab https://gitlab.com grp/sub grp-sub org https://gitlab.com/groups/grp/sub
bad ''                                      ''
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
openssl genrsa -traditional -out "$T/app.pem" 2048 2>/dev/null || openssl genrsa -out "$T/app.pem" 2048 2>/dev/null
openssl rsa -in "$T/app.pem" -pubout -out "$T/app.pub" 2>/dev/null
unb64() { local s; s=$(tr -- '-_' '+/'); while (( ${#s} % 4 )); do s+='='; done; printf '%s' "$s" | base64 -d; }
RUNNER_APP_ID=12345 RUNNER_APP_KEY_FILE=$T/app.pem; export RUNNER_APP_ID RUNNER_APP_KEY_FILE
jwt=$(gh_app_jwt); IFS=. read -r jh jp js <<<"$jwt"
chk 'GitHub App: в JWT издатель — ID приложения' "$(printf '%s' "$jp" | unb64 | sed -n 's/.*"iss":"\([0-9]*\)".*/\1/p')" 12345
printf '%s' "$js" | unb64 > "$T/sig"
chk 'GitHub App: подпись RS256 проверяется ключом' "$(printf '%s.%s' "$jh" "$jp" | openssl dgst -sha256 -verify "$T/app.pub" -signature "$T/sig" 2>/dev/null)" 'Verified OK'
RUNNER_APP_KEY=$(cat "$T/app.pem"); unset RUNNER_APP_KEY_FILE
chk 'GitHub App: ключ из переменной' "$(gh_app_jwt | cut -d. -f1)" "$jh"
chk 'GitHub App: auth kind api' "$(forge_auth_kind github https://github.com)" api
CALLS=''
_api() { CALLS+="$1 $2 | "; FC=200; case $2 in */installation) FB='{"id": 77}' ;; */access_tokens) FC=201; FB='{"token": "ghs_x"}' ;; esac; }
_json() { sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\).*/\1/p"; }
unset RUNNER_API_TOKEN; gh_app_mint github https://github.com myorg
chk 'GitHub App: токен установки' "${RUNNER_API_TOKEN:-}" ghs_x
chk 'GitHub App: запросы' "$CALLS" 'GET https://api.github.com/orgs/myorg/installation | POST https://api.github.com/app/installations/77/access_tokens | '
CALLS=''; gh_app_mint github https://github.com myorg; chk 'GitHub App: токен уже есть — без запросов' "$CALLS" ''
unset RUNNER_API_TOKEN; _api() { FC=404; FB='{}'; }; gh_app_mint github https://github.com o/r; chk 'GitHub App: не установлено — ошибка' "$?" 1
exit $fail
