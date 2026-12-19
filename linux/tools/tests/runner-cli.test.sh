#!/usr/bin/env bash
set -u
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export RS_STATE=$T/state RS_LOG_DIR=$T/log
source "$(dirname "$0")/../../../linux/common.sh"
set +e
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2' != '$3'"; fail=1; fi; }
user_home() { echo "$T/home"; }
hostname() { echo host1; }
machine_id() { echo ab12cd34; }

unset -f runner_opt
runner_init gitea act_runner install --url https://g.example --name r1 --folder My-Run --mode docker --docker-socket --purge
chk 'CMD'                 "$CMD" install
chk 'URL и URL_GIVEN'     "$URL/$URL_GIVEN" https://g.example/1
chk 'имя и контейнер (без ссылки: <площадка>.runner.<имя>-N)' "$NAME/$CONTAINER" r1/gitea.runner.r1-1
chk 'папка в нижнем регистре' "$RUNNER_ID" my-run
chk 'каталог Docker-режима' "$RUNNER_DIR" "$T/home/git-runner/my-run/gitea/docker"
chk 'флаги'               "$MODE/$SOCK/$PURGE/$RUNNER_USER" docker/1/1/act_runner
PURGE=0

LABELS=x; GROUP=""; EPHEMERAL=0
runner_opt() { case $1 in --labels) LABELS=$2; OPT_N=2 ;; --group) GROUP=$2; OPT_N=2 ;; --ephemeral) EPHEMERAL=1; OPT_N=1 ;; esac; }
runner_init github runner install --repo octo/hello --labels a,b --ephemeral --group G --user root
chk 'свои флаги площадки' "$LABELS/$GROUP/$EPHEMERAL" a,b/G/1
chk '--repo: URL'         "$URL" https://github.com/octo/hello
chk '--repo: имя на площадке <машина>-N, папка repos.<владелец>/N' "$NAME/$RUNNER_SLOT/$RUNNER_DIR" "host1-ab12cd34-1/repos.octo/1/$T/home/git-runner/repos.octo/1"
chk '--repo: имя контейнера и службы' "$RUNNER_TAG/$CONTAINER/$RUNNER_NUM" "github.repo.octo.hello-1/github.repo.octo.hello-1/1"

# Номер: первый свободный для цели (занятые — из маркеров, контейнеров, служб)
USED=$'\n'"github.repo.octo.hello-1"$'\n'"github.repo.octo.hello-3"$'\n'"github.repo.other.hello-2"$'\n'; RUNNER_USED=$USED
runner_init github runner install --repo octo/hello --user root
chk 'номер общий: 1 и 3 заняты этой целью, 2 — другой' "$RUNNER_NUM/$CONTAINER/$NAME" "4/github.repo.octo.hello-4/host1-ab12cd34-4"
chk 'номер: занятые для цели' "$(runner_nums_used)" "1, 3"
runner_init github runner install --repo other/hello --user root
chk 'номер общий и для другой цели' "$RUNNER_NUM" 4
runner_init github runner install --repo octo/hello --number 5 --user root
chk '--number: свой номер' "$RUNNER_TAG/$NAME" "github.repo.octo.hello-5/host1-ab12cd34-5"
out=$(runner_init github runner install --repo octo/hello --number 3 --user root 2>&1); chk '--number: занятый — ошибка' "$?" 1
out=$(runner_init github runner install --repo octo/hello --number 0 --user root 2>&1); chk '--number: 0 — ошибка' "$?" 1
runner_init github runner install --repo https://github.com/MyOrg --group Build --user root
chk 'организация: <площадка>.org.<орг>.<группа>-N' "$RUNNER_TAG" "github.org.myorg.build-4"
GROUP=""; runner_init github runner install --repo https://github.com/MyOrg --user root
chk 'организация без группы: default' "$RUNNER_TAG" "github.org.myorg.default-4"
runner_init gitlab gitlab-runner install --repo https://gitlab.com/a/b/proj --user root
chk 'GitLab: вложенные группы через точку' "$RUNNER_TAG" "gitlab.repo.a.b.proj-4"
runner_init github runner install --url https://github.com/octo/hello --user root
chk 'GitHub по --url без --repo: цель из ссылки, имя прежнее' "$RUNNER_TAG/$NAME" "github.repo.octo.hello-4/host1"
RUNNER_USED=$USED
mkdir -p "$T/rm"; printf 'MODE=docker\nCONTAINER=github.repo.octo.hello-4\nRUNNER=github.repo.octo.hello-4\nNUMBER=4\n' > "$T/rm/.runner-setup"
runner_init github runner remove --dir "$T/rm" --user root
chk 'удаление: имя и номер из маркера' "$RUNNER_TAG/$RUNNER_NUM/$CONTAINER" "github.repo.octo.hello-4/4/github.repo.octo.hello-4"
mkdir -p "$T/old"; printf 'MODE=docker\nCONTAINER=github-runner-old\n' > "$T/old/.runner-setup"
runner_init github runner remove --dir "$T/old" --user root
chk 'удаление раннера до номеров: прежние имена' "$RUNNER_TAG/$CONTAINER" "/github-runner-host1"

G=$T/home/git-runner
mk() { mkdir -p "$1"; printf 'MODE=native\nPLATFORM=github\nRUNNER=%s\nNUMBER=%s\nKIND=%s\nSERVER=https://github.com\nARG1=%s\nARG2=%s\n' "$2" "${2##*-}" "$3" "$4" "$5" > "$1/.runner-setup"; }
rm -rf "$G"; RUNNER_USED=$'\n'
mk "$G/repos.octo/1" github.repo.octo.hello-1 repo octo hello
runner_init github runner install --repo octo/hello --user root
chk 'папка: repos.<владелец>/N, N общий' "$RUNNER_SLOT/$BASE_DIR/$RUNNER_TAG" "repos.octo/2/$G/repos.octo/2/github.repo.octo.hello-2"
chk 'папка: занята сразу при выборе' "$([[ -d $G/repos.octo/2 ]] && echo 1)" 1
mk "$G/repos.octo/2" github.repo.octo.hello-2 repo octo hello
RUNNER_USED=''
runner_init github runner install --repo https://github.com/MyOrg --group Build --user root
chk 'организация: orgs.<орг>/N, тот же общий счёт' "$RUNNER_SLOT/$RUNNER_TAG" "orgs.myorg/3/github.org.myorg.build-3"
mk "$G/orgs.myorg/3" github.org.myorg.build-3 org myorg build
mkdir -p "$G/repos.zed/4"; touch "$G/repos.zed/4/junk"; RUNNER_USED=''
runner_init github runner install --repo other/app --user root --mode docker
chk 'номер занят папкой с файлами в другой цели' "$RUNNER_SLOT/$RUNNER_DIR" "repos.other/5/$G/repos.other/5/docker"
RUNNER_USED=''; runner_init github runner install --repo octo/hello --number 7 --user root
chk '--number: и папка, и имя' "$BASE_DIR/$RUNNER_TAG" "$G/repos.octo/7/github.repo.octo.hello-7"
RUNNER_USED=''; out=$(runner_init github runner install --repo other/x --number 2 --user root 2>&1); chk '--number занят другой целью — ошибка' "$?" 1
runner_init github runner remove --number 2 --user root
chk 'удаление по --number: папка по общему номеру' "$BASE_DIR/$RUNNER_TAG" "$G/repos.octo/2/github.repo.octo.hello-2"
runner_init github runner remove --repo octo/hello --user root
chk 'удаление по --repo без номера: несколько раннеров — прежний путь' "$BASE_DIR" "$T/home/runner"
mkdir -p "$G/legacy-x/github"; printf 'MODE=native\nPLATFORM=github\n' > "$G/legacy-x/github/.runner-setup"
runner_init github runner remove --repo legacy/x --user root
chk 'удаление по --repo: старая папка <имя>/<площадка>' "$BASE_DIR" "$G/legacy-x/github"
RUNNER_USER=root; runners_map "$T/home"
chk 'карта: строки из маркеров' "$(grep -c -v '^#' "$G/runners.tsv")" 4
chk 'карта: поля' "$(grep '^repos.octo/2' "$G/runners.tsv" | cut -f1-8 | tr '\t' '|')" 'repos.octo/2|github|repo|https://github.com|octo|hello|2|github.repo.octo.hello-2'
registry_add github root "$G/repos.octo/2"
chk 'список удаления: --dir' "$(runners_scan | grep -F "$G/repos.octo/2|" | cut -d'|' -f4)" "--dir $G/repos.octo/2"
rm -rf "$G"/repos.* "$G"/orgs.* "$G"/legacy-x; runners_map "$T/home"
chk 'карта: без раннеров удаляется' "$([[ -e $G/runners.tsv ]] && echo 1 || echo 0)" 0
mk "$T/m" github.repo.octo.hello-9 repo octo hello
RUNNER_DIR=$T/m BASE_DIR=$T/m RUNNER_KIND=repo RUNNER_SERVER=https://github.com RUNNER_ARG1=octo RUNNER_ARG2=hello RUNNER_SLOT=repos.octo/9 RUNNER_TAG=x RUNNER_NUM=9
( registry_add() { :; }; runners_map() { :; }; chown() { :; }; basename() { echo github; }; write_marker native c )
chk 'маркер: новые поля' "$(grep -E '^(KIND|SERVER|ARG1|ARG2|SLOT)=' "$T/m/.runner-setup" | tr '\n' '|')" 'KIND=repo|SERVER=https://github.com|ARG1=octo|ARG2=hello|SLOT=repos.octo/9|'
chk 'ID машины: первые 8 знаков' "$(bash -c 'source "$1"; machine_id' _ "$(dirname "$0")/../../../linux/common.sh" 2>/dev/null | grep -cE '^[0-9a-f]{8}$')" "$( [[ -s /etc/machine-id || -s /var/lib/dbus/machine-id || -r /sys/class/dmi/id/product_uuid ]] && echo 1 || echo 0)"
chk 'ID машины нет — имя без него' "$(machine_id() { return 1; }; host_runner_name)" host1
chk 'TOKEN из RUNNER_TOKEN' "$(RUNNER_TOKEN=tk; runner_init github runner install; echo "$TOKEN")" tk
unset -f runner_opt
out=$(runner_init gitlab gitlab-runner install --labels a 2>&1); chk 'чужой флаг — ошибка' "$?/${out##*: }" '1/--labels'
out=$(runner_init gitlab gitlab-runner install --mode vm 2>&1); chk 'неверный --mode' "$?" 1
out=$(runner_init gitlab gitlab-runner install --folder 'Плохое имя' 2>&1); chk 'недопустимая папка' "$?" 2

SOCK=0; sock_args --group-add; chk 'без --docker-socket — пусто' "${#SOCK_ARGS[@]}" 0
out=$(SOCK=0; sock_args 'нет сокета' 2>&1); chk 'предупреждение без сокета' "$([[ $out == *'нет сокета'* ]] && echo 1)" 1

RUNNER_DIR="$T/run dir"; RUNNER_USER=runner; CONTAINER=gitea-runner-r1; EPH_UNIT=act_runner-eph-x; SOCK_ARGS=()
pre=$(eph_token_pre gitea .runner _work)
bash -n <<<"$pre"; chk 'eph_token_pre — корректный bash' $? 0
chk 'eph_token_pre: очистка' "$(sed -n 2p <<<"$pre")" 'rm -rf .runner _work '
chk 'eph_token_pre: токен площадки' "$([[ $pre == *'forge_reg_token gitea "$T_SERVER"'* ]] && echo 1)" 1
eph_install() { printf '%s\0' "$@" > "$T/eph"; }
write_marker() { echo "$*" > "$T/marker"; }
EPH_KV=(RUNNER_TOKEN=s)
eph_docker gitea img:1 GITEA_RUNNER_REGISTRATION_TOKEN 'GITEA_RUNNER_NAME=r 1' GITEA_RUNNER_EPHEMERAL=1 >/dev/null
mapfile -d '' -t E < "$T/eph"
chk 'eph_docker: служба от root' "${E[0]}/${E[1]}" act_runner-eph-x/
bash -n <<<"${E[3]}"; chk 'eph_docker: PRE — корректный bash' $? 0
( forge_reg_token() { echo NEWTOKEN; }; docker() { :; }; T_SERVER= T_PATH= R_NAME=; mkdir -p "$RUNNER_DIR"; eval "${E[3]}" )
chk 'eph_docker: env-файл' "$(tr '\n' '|' < "$RUNNER_DIR/.env")" 'GITEA_RUNNER_NAME=r 1|GITEA_RUNNER_EPHEMERAL=1|MENU_LANG=ru|GITEA_RUNNER_REGISTRATION_TOKEN=NEWTOKEN|'
chk 'eph_docker: запуск контейнера' "${E[4]}" "exec docker run --rm --name gitea-runner-r1 --env-file $(printf '%q' "$RUNNER_DIR/.env") img:1 "
chk 'eph_docker: секреты службы' "${E[5]}" RUNNER_TOKEN=s
chk 'eph_docker: маркер' "$(cat "$T/marker")" 'docker gitea-runner-r1 act_runner-eph-x'

marker_get() { echo cont1; }
docker_ready() { return 0; }
docker() { echo "docker $*" >> "$T/docker"; }
: > "$T/docker"; docker_remove -e TOK -w /ar -- ./config.sh remove
chk 'docker_remove с командой' "$(tr '\n' '|' < "$T/docker")" 'docker exec -e TOK -w /ar cont1 ./config.sh remove|docker rm -f cont1|'
: > "$T/docker"; docker_remove
chk 'docker_remove без команды' "$(tr '\n' '|' < "$T/docker")" 'docker rm -f cont1|'
docker_ready() { return 1; }
out=$(docker_remove 2>&1); chk 'docker_remove без Docker — предупреждение' "$([[ $out == *cont1* ]] && echo 1)" 1

exit $fail
