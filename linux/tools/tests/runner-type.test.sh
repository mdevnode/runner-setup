#!/usr/bin/env bash
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
HERE=$(cd "$(dirname "$0")/../../.." && pwd)
source "$HERE/linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
user_home() { echo "$T/home"; }
eval "$(sed -n '/^_repo_reg_show() {/,/^}/p' "$HERE/menu-linux.sh")"
rows() { local i out=""; for i in 0 1 2 3 4 5; do _repo_reg_show "$i" && out+=$i; done; printf '%s' "$out"; }

for MENU_LANG in ru en; do
  export MENU_LANG
  IFS=/ read -ra O <<<"$(rtype_opts)"
  chk "$MENU_LANG: три значения переключателя" "${#O[@]}" 3
  chk "$MENU_LANG: по подписи — ключ" "$(rtype_key "${O[0]}")/$(rtype_key "${O[1]}")/$(rtype_key "${O[2]}")" persistent/once/auto
  chk "$MENU_LANG: подпись по ключу" "$(rtype_label once)" "${O[1]}"
done
MENU_LANG=ru
chk 'неизвестное значение — постоянный' "$(rtype_key xyz)" persistent
chk 'строка токена по типу' "$(rtype_token persistent)/$(rtype_token once)/$(rtype_token auto)" runner/runner/pat
chk 'флаги скрипта по типу' "[$(rtype_args persistent)]/$(rtype_args once)/$(rtype_args auto)" '[]/--once/--ephemeral'

MODE=native
SYS=1 RP_KIND=repo FV=("$(rtype_label persistent)");  chk 'GitHub, постоянный: метки и токен раннера' "$(rows)" 013
SYS=1 RP_KIND=repo FV=("$(rtype_label once)");        chk 'GitHub, одноразовый: токен раннера' "$(rows)" 013
SYS=1 RP_KIND=repo FV=("$(rtype_label auto)");        chk 'GitHub, пересоздаваемый: PAT' "$(rows)" 014
SYS=1 RP_KIND=org  FV=("$(rtype_label auto)");        chk 'GitHub, организация: PAT, группа — на экране ссылки' "$(rows)" 014
SYS=1 RP_KIND=org  FV=("$(rtype_label persistent)");  chk 'GitHub, организация, постоянный: токен раннера' "$(rows)" 013
SYS=3 RP_KIND=org  FV=("$(rtype_label once)");        chk 'Gitea, организация, одноразовый: токен раннера, группы нет' "$(rows)" 013
SYS=3 RP_KIND=repo FV=("$(rtype_label once)");        chk 'Gitea: группы нет' "$(rows)" 013
SYS=2 RP_KIND=org  FV=("" "" shell);                  chk 'GitLab, группа: оба токена' "$(rows)" 0125
SYS=2 RP_KIND=repo FV=("" "" shell);                  chk 'GitLab, проект: оба токена' "$(rows)" 0125
MODE=docker
SYS=3 RP_KIND=repo FV=("$(rtype_label auto)");        chk 'Gitea в Docker: PAT и docker.sock' "$(rows)" 0145

eval "$(sed -n '/^_check_repo_access() {/,/^}/p' "$HERE/menu-linux.sh")"
tui_busy() { shift; "$@"; }
forge_check() { return 0; }
forge_auth_kind() { if [[ -n ${RUNNER_API_TOKEN:-} ]]; then echo api; elif [[ -n ${RUNNER_TOKEN:-} ]]; then echo reg; elif (( GH )); then echo gh; fi; }
check() { FORM_ERR=; FORM_FOCUS=-1; if _check_repo_access; then printf ok; else printf 'err@%s' "$FORM_FOCUS"; fi; }
MODE=native RP_KIND=repo GH=0 RP_PLAT=github RP_SERVER=s RP_PATH=p
SYS=1 FV=("$(rtype_label persistent)" "" "" "" "pat");  chk 'постоянный без токена раннера — ошибка' "$(check)" err@3
SYS=1 FV=("$(rtype_label once)" "" "" "rt" "");         chk 'одноразовый с токеном раннера' "$(check)" ok
SYS=1 FV=("$(rtype_label auto)" "" "" "rt" "");         chk 'авто без PAT и gh — ошибка' "$(check)" err@4
GH=1; SYS=1 FV=("$(rtype_label auto)" "" "" "" "");     chk 'авто GitHub: хватает входа gh' "$(check)" ok
GH=0; SYS=3 FV=("$(rtype_label auto)" "" "" "" "");         chk 'авто Gitea без PAT — ошибка' "$(check)" err@4
SYS=3 FV=("$(rtype_label auto)" "" "" "" "pat");        chk 'авто Gitea с PAT' "$(check)" ok
RP_KIND=org
SYS=3 FV=("$(rtype_label persistent)" "" "" "rt" "");  chk 'организация Gitea: постоянный по токену раннера' "$(check)" ok
SYS=2 FV=("" "glrt" shell);                            chk 'группа GitLab: хватает glrt' "$(check)" ok
SYS=2 FV=("pat" "" shell);                             chk 'группа GitLab с PAT' "$(check)" ok
GH=1; SYS=1 FV=("$(rtype_label once)" "" "" "" "");   chk 'организация GitHub, одноразовый: нужен токен раннера' "$(check)" err@3
GH=1; SYS=1 FV=("$(rtype_label auto)" "" "" "" "");   chk 'организация GitHub, пересоздаваемый: вход gh' "$(check)" ok

unset -f runner_opt
source <(sed -n '/^runner_opt() {/,/^esac; }$/p' "$HERE/linux/github-runner.sh")
GROUP=""; EPHEMERAL=0; ONCE=0
runner_init github runner install --repo octo/hello --once
chk 'github --once: одноразовый без перерегистрации' "$EPHEMERAL/$ONCE" 1/1
source <(sed -n '/^runner_opt() {/p' "$HERE/linux/gitea-runner.sh")
EPHEMERAL=0; ONCE=0
runner_init gitea act_runner install --repo https://g.example/o/r --once
chk 'gitea --once' "$EPHEMERAL/$ONCE" 0/1
exit $fail
