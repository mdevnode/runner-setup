#!/usr/bin/env bash
# Работа с репозиторием по ссылке и API площадок (GitHub, GitLab, Gitea/Forgejo). Подключается из common.sh,
# а для одноразовых (ephemeral) раннеров копируется в /usr/local/lib/runner-setup/ и подключается скриптом перед запуском.
# Секреты не попадают в командную строку: личный токен (PAT) читается из RUNNER_API_TOKEN и уходит в curl через stdin (-K -).
#
#   repo_parse ССЫЛКА|owner/repo|ORG [github|gitlab|gitea] [repo|org] → RP_PLAT RP_SERVER RP_PATH RP_URL RP_NAME RP_KIND (ошибка: код 1 и RP_ERR)
#   forge_auth_kind ПЛОЩАДКА СЕРВЕР                      → api | gh | reg | ''  (каким способом получим токен self-hosted раннера)
#   forge_check ПЛОЩАДКА СЕРВЕР ПУТЬ                     → код 0, если личный токен (PAT) или вход gh даёт права админа на репозиторий или организацию
#
# Организация (GitHub, Gitea/Forgejo) или группа (GitLab) вместо репозитория — раннер уровня организации, его видят все её
# репозитории. Признак — RP_KIND=org (repo_parse) или путь без «/» (ORG): так работают и копии forge.sh в одноразовых службах.
#   forge_reg_token ПЛОЩАДКА СЕРВЕР ПУТЬ [ИМЯ] [ВИД]     → печатает токен self-hosted раннера (RUNNER_TOKEN, если задан; иначе — через API / gh)
#   forge_api_token ПЛОЩАДКА СЕРВЕР                      → печатает личный токен (PAT; RUNNER_API_TOKEN или токен входа gh) — для перерегистрации
#   forge_delete_runner ПЛОЩАДКА СЕРВЕР ПУТЬ ИМЯ         → снять регистрацию раннера по имени (GitHub, Gitea; нужен личный токен (PAT))

_fl() { [[ ${MENU_LANG:-ru} == en ]] && printf '%s' "$2" || printf '%s' "$1"; }

# Имя раннера из пути репозитория: строчная латиница, цифры и тире (owner/My.Repo → owner-my-repo)
repo_name_from_path() {
  local s=${1,,}
  s=$(printf '%s' "$s" | tr '/._ ' '----' | tr -cd 'a-z0-9-' | tr -s '-')
  s=${s#-}; s=${s%-}; s=${s:0:64}; s=${s%-}
  printf '%s' "$s"
}

# Площадка по имени хоста; пусто — не понять по ссылке
repo_detect_plat() {
  local h=${1,,}; h=${h%%:*}
  case $h in
    github.com|www.github.com|*.ghe.com) echo github ;;
    gitlab.com|gitlab.*|*.gitlab.*|*gitlab*) echo gitlab ;;
    gitea.com|codeberg.org|gitea.*|*.gitea.*|*gitea*|forgejo.*|*forgejo*) echo gitea ;;
    *github*) echo github ;;
    *) echo '' ;;
  esac
}

# Площадка по ответу API (для своих серверов с «безликим» именем): Gitea/Forgejo — /api/v1/version, GitLab — /api/v4/version
repo_probe_plat() {
  local b
  command -v curl >/dev/null 2>&1 || return 0
  b=$(curl -fsS --max-time 8 "$1/api/v1/version" 2>/dev/null) && [[ $b == *'"version"'* ]] && { echo gitea; return 0; }
  b=$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' "$1/api/v4/version" 2>/dev/null)
  [[ $b == 200 || $b == 401 ]] && { echo gitlab; return 0; }
  b=$(curl -fsS --max-time 8 "$1/api/v3/meta" 2>/dev/null) && [[ $b == *installed_version* ]] && { echo github; return 0; }
  return 0
}

repo_parse() { # $1 ссылка, owner/repo или ORG, $2 площадка (если по ссылке не понять или это короткая форма), $3 repo|org|auto
  local ref=$1 hint=${2:-} want=${3:-} scheme=https host='' path='' n seg=()
  RP_PLAT='' RP_SERVER='' RP_PATH='' RP_URL='' RP_NAME='' RP_ERR='' RP_KIND=repo
  [[ $hint == auto ]] && hint=''
  [[ $want == auto ]] && want=''
  ref=${ref#"${ref%%[![:space:]]*}"}; ref=${ref%"${ref##*[![:space:]]}"}
  [[ -n $ref ]] || { RP_ERR=$(_fl "Укажите ссылку на репозиторий или организацию (owner/repo, ORG)" "Enter a repository or organization link (owner/repo, ORG)"); return 1; }
  if [[ $ref =~ ^(https?)://([^/@]+@)?([^/]+)(/.*)?$ ]]; then
    scheme=${BASH_REMATCH[1]}; host=${BASH_REMATCH[3]}; path=${BASH_REMATCH[4]#/}
  elif [[ $ref =~ ^ssh://([^@/]+@)?([^/:]+)(:[0-9]+)?/(.+)$ ]]; then
    host=${BASH_REMATCH[2]}; path=${BASH_REMATCH[4]}
  elif [[ $ref =~ ^[A-Za-z0-9._-]+@([^:/]+):(.+)$ ]]; then          # git@host:owner/repo.git
    host=${BASH_REMATCH[1]}; path=${BASH_REMATCH[2]}
  elif [[ $ref =~ ^([A-Za-z0-9.-]+\.[A-Za-z]{2,}(:[0-9]+)?)/(.+)$ ]]; then      # github.com/owner[/repo] без схемы
    host=${BASH_REMATCH[1]}; path=${BASH_REMATCH[3]}
  else
    path=$ref                                                          # короткая форма owner/repo
  fi
  path=${path%%[?#]*}; path=${path%/}
  path=${path%%/-/*}                                                   # GitLab: всё после /-/ — страницы репозитория
  path=${path%.git}
  if [[ -n $host ]]; then
    RP_PLAT=$(repo_detect_plat "$host")
    [[ -z $RP_PLAT ]] && RP_PLAT=$hint
    [[ -z $RP_PLAT ]] && RP_PLAT=$(repo_probe_plat "$scheme://$host")
    [[ -n $RP_PLAT ]] || { RP_ERR=$(_fl "По ссылке не понять, какой это сервис ($host): выберите GitHub, GitLab или Gitea" "Cannot tell the service from the link ($host): choose GitHub, GitLab or Gitea"); return 1; }
    [[ -n $hint && $hint != "$RP_PLAT" && $(repo_detect_plat "$host") == "$RP_PLAT" ]] && \
      { RP_ERR=$(_fl "Ссылка ведёт на $RP_PLAT, а выбран $hint" "The link points to $RP_PLAT, but $hint is selected"); return 1; }
  else
    RP_PLAT=${hint:-github}
    case $RP_PLAT in github) host=github.com ;; gitlab) host=gitlab.com ;; gitea) host=gitea.com ;; esac
  fi
  case $RP_PLAT in github|gitlab|gitea) ;; *) RP_ERR="$(_fl "Неизвестная площадка" "Unknown service"): $RP_PLAT"; return 1 ;; esac
  # GitHub и Gitea: владелец/репозиторий — первые два сегмента (дальше — /tree/main и т.п.); GitLab допускает подгруппы.
  # Организация: один сегмент (ORG) или страница организации (GitHub /orgs/ORG, Gitea /org/ORG, GitLab /groups/ГРУППА).
  IFS=/ read -r -a seg <<<"$path"
  n=${#seg[@]}
  case $RP_PLAT:${seg[0]:-} in
    github:orgs|github:organizations|gitea:org) (( n >= 2 )) && { RP_KIND=org; path=${seg[1]}; } ;;
    gitlab:groups) (( n >= 2 )) && { RP_KIND=org; path=${path#groups/}; } ;;
    *) (( n == 1 )) && RP_KIND=org ;;
  esac
  [[ $want == org ]] && RP_KIND=org
  if [[ $RP_KIND == org ]]; then
    [[ $RP_PLAT == gitlab ]] || path=${path%%/*}
  elif [[ $RP_PLAT != gitlab ]]; then
    (( n >= 2 )) || { RP_ERR=$(_fl "Нужен путь вида владелец/репозиторий" "A path of the form owner/repo is needed"); return 1; }
    path="${seg[0]}/${seg[1]}"; path=${path%.git}
  else
    (( n >= 2 )) || { RP_ERR=$(_fl "Нужен путь вида группа/проект" "A path of the form group/project is needed"); return 1; }
  fi
  [[ $path =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] || { RP_ERR="$(_fl "Недопустимые символы в пути" "Invalid characters in the path"): $path"; return 1; }
  RP_PATH=$path
  RP_SERVER="$scheme://$host"
  RP_URL="$RP_SERVER/$RP_PATH"
  # GitLab: ссылка на группу с подгруппами неотличима от ссылки на проект, поэтому для группы — однозначная /groups/…
  [[ $RP_KIND == org && $RP_PLAT == gitlab ]] && RP_URL="$RP_SERVER/groups/$RP_PATH"
  RP_NAME=$(repo_name_from_path "$RP_PATH")
  [[ -n $RP_NAME ]] || { RP_ERR=$(_fl "Из пути не получилось имя раннера (нужны латинские буквы или цифры)" "Could not derive a runner name from the path (Latin letters or digits needed)"); return 1; }
  return 0
}

# URL сервера и путь из ссылки регистрации (https://host/owner[/repo]) → US_SERVER, US_PATH
url_split() { local u=${1%/}; u=${u%.git}; US_SERVER=$(sed -E 's#^(https?://[^/]+).*#\1#' <<<"$u"); US_PATH=${u#"$US_SERVER"}; US_PATH=${US_PATH#/}; }

# ── HTTP ──
_json() { # _json ПОЛЕ — значение поля верхнего уровня (или a.b) из JSON на stdin
  if command -v jq >/dev/null 2>&1; then jq -r ".$1 // empty" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys
v=json.load(sys.stdin)
for k in sys.argv[1].split("."): v=v.get(k) if isinstance(v,dict) else None
print("" if v is None else (str(v).lower() if isinstance(v,bool) else v))' "$1" 2>/dev/null
  else local k=${1##*.}; tr -d '\n' | grep -oE "\"$k\"[[:space:]]*:[[:space:]]*(\"[^\"]*\"|[0-9]+|true|false)" | head -n1 | sed -E 's/^[^:]*:[[:space:]]*"?//; s/"$//'; fi
}
# _api МЕТОД URL СХЕМА [аргументы curl] → тело ответа в FB, код HTTP в FC. Токен — из RUNNER_API_TOKEN, через stdin.
_api() {
  local m=$1 u=$2 s=$3 out; shift 3
  out=$(printf 'header = "Authorization: %s %s"\n' "$s" "${RUNNER_API_TOKEN:-}" | \
        curl -sS -X "$m" -K - -H 'Accept: application/json' -H 'User-Agent: runner-setup' --max-time 30 -w '\n%{http_code}' "$@" "$u" 2>&1) || true
  FC=${out##*$'\n'}; FB=${out%$'\n'*}
  [[ $FC =~ ^[0-9]{3}$ ]] || { FB=$out; FC=000; }
}
_gh_api_base() { [[ ${1#*://} == github.com ]] && echo https://api.github.com || echo "$1/api/v3"; }
_gh_host() { local h=${1#*://}; echo "${h%%/*}"; }
# gh от имени того, кто запустил sudo (у него обычно и выполнен gh auth login)
_gh() { if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]] && id "$SUDO_USER" >/dev/null 2>&1; then sudo -u "$SUDO_USER" -H gh "$@"; else gh "$@"; fi; }
gh_logged_in() { command -v gh >/dev/null 2>&1 && _gh auth status --hostname "$(_gh_host "$1")" >/dev/null 2>&1; }

# Путь — организация/группа? (RP_KIND=org от repo_parse или путь без «/»)
forge_is_org() { [[ ${RP_KIND:-} == org || $1 != */* ]]; }
_forge_ep() { if forge_is_org "$1"; then echo "orgs/$1"; else echo "repos/$1"; fi; }   # GitHub, Gitea
_gl_enc() { printf '%s' "${1//\//%2F}"; }

forge_auth_kind() { # ПЛОЩАДКА СЕРВЕР
  if [[ -n ${RUNNER_API_TOKEN:-} ]]; then echo api
  elif [[ $1 == github ]] && gh_logged_in "$2"; then echo gh
  elif [[ -n ${RUNNER_TOKEN:-} ]]; then echo reg
  else echo ''; fi
}

_http_err() { # понятное сообщение по коду ответа
  case $FC in
    000) _fl "сервер недоступен" "server unreachable" ;;
    401) _fl "токен не принят (401)" "token rejected (401)" ;;
    403) _fl "недостаточно прав (403): нужен доступ администратора/maintainer к репозиторию или владельца/администратора организации" "insufficient rights (403): admin/maintainer access to the repository or owner/admin of the organization is needed" ;;
    404) _fl "репозиторий или организация не найдены, либо нет доступа (404)" "repository or organization not found, or no access (404)" ;;
    *)   printf '%s %s' "HTTP $FC" "$(printf '%s' "$FB" | _json message)" ;;
  esac
}

forge_check() { # ПЛОЩАДКА СЕРВЕР ПУТЬ -> 0, если доступ есть; иначе RP_ERR
  local p=$1 srv=$2 path=$3 adm
  RP_ERR=''
  if forge_is_org "$path"; then forge_check_org "$@"; return; fi
  case $(forge_auth_kind "$p" "$srv") in
    gh)  adm=$(_gh api --hostname "$(_gh_host "$srv")" "repos/$path" --jq .permissions.admin 2>&1) || { RP_ERR="gh: ${adm##*$'\n'}"; return 1; }
         [[ $adm == true ]] || { RP_ERR=$(_fl "gh: у вашей учётной записи нет прав администратора на $path" "gh: your account has no admin rights on $path"); return 1; } ;;
    api) case $p in
           github) _api GET "$(_gh_api_base "$srv")/repos/$path" Bearer ;;
           gitea)  _api GET "$srv/api/v1/repos/$path" token ;;
           gitlab) _api GET "$srv/api/v4/projects/$(_gl_enc "$path")" Bearer ;;
         esac
         [[ $FC == 200 ]] || { RP_ERR="$(_fl "Проверка личного токена (PAT)" "Personal access token (PAT) check"): $(_http_err)"; return 1; }
         if [[ $p != gitlab ]]; then
           adm=$(printf '%s' "$FB" | _json permissions.admin)
           [[ -z $adm || $adm == true ]] || { RP_ERR=$(_fl "У токена нет прав администратора на $path" "The token has no admin rights on $path"); return 1; }
         fi ;;
    reg) return 0 ;;
    *)   RP_ERR=$(_fl "Нужен личный токен (PAT), вход в gh (только GitHub) или токен self-hosted раннера" "A personal access token (PAT), a gh login (GitHub only) or a self-hosted runner token is needed"); return 1 ;;
  esac
  return 0
}

# Организация/группа: права на раннеры уровня организации. GitHub — владелец организации (classic PAT: admin:org;
# fine-grained: организация, Self-hosted runners — Read and write; gh: gh auth refresh -s admin:org);
# Gitea — владелец/администратор организации (write:organization); GitLab — роль Owner в группе (create_runner).
_org_need() {
  case $1 in
    github) _fl "нужен владелец организации: classic PAT с admin:org, fine-grained — Self-hosted runners: Read and write (gh: gh auth refresh -s admin:org)" "organization owner needed: classic PAT with admin:org, fine-grained — Self-hosted runners: Read and write (gh: gh auth refresh -s admin:org)" ;;
    gitea)  _fl "нужен владелец или администратор организации, права токена write:organization" "organization owner or admin needed, token scope write:organization" ;;
    gitlab) _fl "нужна роль Owner в группе и scope create_runner" "the Owner role in the group and the create_runner scope are needed" ;;
  esac
}
forge_check_org() { # ПЛОЩАДКА СЕРВЕР ОРГ -> 0, если можно регистрировать раннеры организации; иначе RP_ERR
  local p=$1 srv=$2 org=$3 out who lvl
  RP_ERR=''
  case $(forge_auth_kind "$p" "$srv") in
    gh)  out=$(_gh api --hostname "$(_gh_host "$srv")" "orgs/$org/actions/runners" --jq .total_count 2>&1) && return 0
         RP_ERR="gh: ${out##*$'\n'} — $(_org_need github)"; return 1 ;;
    api) case $p in
           github) _api GET "$(_gh_api_base "$srv")/orgs/$org/actions/runners?per_page=1" Bearer
                   [[ $FC == 200 ]] && return 0
                   case $FC in
                     404) RP_ERR=$(_fl "Организация $org не найдена или нет доступа (404). У личного аккаунта GitHub раннеров уровня аккаунта нет: укажите репозиторий" "Organization $org not found or no access (404). A personal GitHub account has no account-level runners: enter a repository") ;;
                     401) RP_ERR="$(_fl "Проверка личного токена (PAT)" "Personal access token (PAT) check"): $(_http_err)" ;;
                     *)   RP_ERR="$(_fl "Организация" "Organization") $org: $(_org_need github) (HTTP $FC)" ;;
                   esac; return 1 ;;
           gitea)  _api GET "$srv/api/v1/user" token; who=$(printf '%s' "$FB" | _json login)
                   [[ $FC == 200 && -n $who ]] || { RP_ERR="$(_fl "Проверка личного токена (PAT)" "Personal access token (PAT) check"): $(_http_err)"; return 1; }
                   _api GET "$srv/api/v1/users/$who/orgs/$org/permissions" token
                   [[ $FC == 200 ]] || { RP_ERR="$(_fl "Организация" "Organization") $org: $(_http_err)"; return 1; }
                   [[ $(printf '%s' "$FB" | _json is_owner) == true || $(printf '%s' "$FB" | _json is_admin) == true ]] && return 0
                   RP_ERR="$(_fl "Организация" "Organization") $org: $(_org_need gitea)"; return 1 ;;
           gitlab) _api GET "$srv/api/v4/user" Bearer; who=$(printf '%s' "$FB" | _json id)
                   [[ $FC == 200 && -n $who ]] || { RP_ERR="$(_fl "Проверка личного токена (PAT)" "Personal access token (PAT) check"): $(_http_err)"; return 1; }
                   _api GET "$srv/api/v4/groups/$(_gl_enc "$org")/members/all/$who" Bearer
                   [[ $FC == 200 ]] || { RP_ERR="$(_fl "Группа" "Group") $org: $(_http_err)"; return 1; }
                   lvl=$(printf '%s' "$FB" | _json access_level)
                   (( ${lvl:-0} >= 50 )) && return 0
                   RP_ERR="$(_fl "Группа" "Group") $org: $(_org_need gitlab)"; return 1 ;;
         esac ;;
    reg) return 0 ;;
    *)   RP_ERR=$(_fl "Нужен личный токен (PAT), вход в gh (только GitHub) или токен self-hosted раннера" "A personal access token (PAT), a gh login (GitHub only) or a self-hosted runner token is needed"); return 1 ;;
  esac
  return 0
}

forge_reg_token() { # ПЛОЩАДКА СЕРВЕР ПУТЬ [ИМЯ] [registration-token|remove-token] -> токен на stdout; ошибка — код 1 и текст на stderr
  local p=$1 srv=$2 path=$3 name=${4:-runner} kind=${5:-registration-token} t id ep
  [[ -n ${RUNNER_TOKEN:-} ]] && { printf '%s' "$RUNNER_TOKEN"; return 0; }
  ep=$(_forge_ep "$path")
  case $(forge_auth_kind "$p" "$srv") in
    gh)  t=$(_gh api --hostname "$(_gh_host "$srv")" -X POST "$ep/actions/runners/$kind" --jq .token 2>/dev/null) ;;
    api) case $p in
           github) _api POST "$(_gh_api_base "$srv")/$ep/actions/runners/$kind" Bearer
                   t=$(printf '%s' "$FB" | _json token) ;;
           gitea)  _api POST "$srv/api/v1/$ep/actions/runners/registration-token" token   # Gitea 1.24+
                   [[ $FC == 2* ]] || _api GET "$srv/api/v1/$ep/actions/runners/registration-token" token
                   t=$(printf '%s' "$FB" | _json token) ;;
           gitlab) # новый порядок регистрации GitLab 16+: создать раннер проекта (или группы) и получить его токен glrt-…
                   local rt=project_type ent=projects what
                   forge_is_org "$path" && { rt=group_type; ent=groups; }
                   _api GET "$srv/api/v4/$ent/$(_gl_enc "$path")" Bearer; id=$(printf '%s' "$FB" | _json id)
                   what=$(if [[ $ent == groups ]]; then _fl "GitLab: группа не найдена" "GitLab: group not found"; else _fl "GitLab: проект не найден" "GitLab: project not found"; fi)
                   [[ -n $id ]] || { echo "$what: $(_http_err)" >&2; return 1; }
                   _api POST "$srv/api/v4/user/runners" Bearer --data-urlencode "runner_type=$rt" \
                     --data-urlencode "${ent%s}_id=$id" --data-urlencode "description=$name" \
                     ${RS_GITLAB_TAGS:+--data-urlencode "tag_list=$RS_GITLAB_TAGS" --data-urlencode run_untagged=true}   # с тегами — и задания без тегов, как раньше
                   t=$(printf '%s' "$FB" | _json token) ;;
         esac ;;
    *) echo "$(_fl "Нет способа получить токен self-hosted раннера" "No way to get a self-hosted runner token")" >&2; return 1 ;;
  esac
  [[ -n $t && $t != null ]] || { echo "$(_fl "Не удалось получить токен self-hosted раннера" "Could not get a self-hosted runner token") ($p $path): $(_http_err)" >&2; return 1; }
  printf '%s' "$t"
}

forge_api_token() { # ПЛОЩАДКА СЕРВЕР -> личный токен (PAT) для перерегистрации (пусто — нет)
  if [[ -n ${RUNNER_API_TOKEN:-} ]]; then printf '%s' "$RUNNER_API_TOKEN"
  elif [[ $1 == github ]] && gh_logged_in "$2"; then _gh auth token --hostname "$(_gh_host "$2")" 2>/dev/null; fi
}

forge_delete_runner() { # ПЛОЩАДКА СЕРВЕР ПУТЬ ИМЯ — снять регистрацию по имени (нужен RUNNER_API_TOKEN и jq)
  local p=$1 srv=$2 path=$3 name=$4 base scheme id
  [[ -n ${RUNNER_API_TOKEN:-} ]] && command -v jq >/dev/null 2>&1 || return 1
  local ep; ep=$(_forge_ep "$path")
  case $p in github) base="$(_gh_api_base "$srv")/$ep/actions/runners"; scheme=Bearer ;;
             gitea)  base="$srv/api/v1/$ep/actions/runners"; scheme=token ;; *) return 1 ;; esac
  _api GET "$base?per_page=100" "$scheme"
  id=$(printf '%s' "$FB" | jq -r --arg n "$name" '(.runners // .)[]? | select(.name == $n) | .id' 2>/dev/null | head -n1)
  [[ -n $id ]] || return 1
  _api DELETE "$base/$id" "$scheme"; [[ $FC == 2* ]]
}
