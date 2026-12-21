#!/usr/bin/env bash

[[ $(type -t _t) == function ]] || source "$(dirname "${BASH_SOURCE[0]}")/lang.sh"

repo_name_from_path() {
  local s=${1,,}
  s=$(printf '%s' "$s" | tr '/._ ' '----' | tr -cd 'a-z0-9-' | tr -s '-')
  s=${s#-}; s=${s%-}; s=${s:0:64}; s=${s%-}
  printf '%s' "$s"
}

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

repo_probe_plat() {
  local b
  command -v curl >/dev/null 2>&1 || return 0
  b=$(curl -fsS --max-time 8 "$1/api/v1/version" 2>/dev/null) && [[ $b == *'"version"'* ]] && { echo gitea; return 0; }
  b=$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' "$1/api/v4/version" 2>/dev/null)
  [[ $b == 200 || $b == 401 ]] && { echo gitlab; return 0; }
  b=$(curl -fsS --max-time 8 "$1/api/v3/meta" 2>/dev/null) && [[ $b == *installed_version* ]] && { echo github; return 0; }
  return 0
}

repo_parse() {
  local ref=$1 hint=${2:-} want=${3:-} scheme=https host='' path='' n seg=()
  RP_PLAT='' RP_SERVER='' RP_PATH='' RP_URL='' RP_NAME='' RP_ERR='' RP_KIND=repo
  [[ $hint == auto ]] && hint=''
  [[ $want == auto ]] && want=''
  ref=${ref#"${ref%%[![:space:]]*}"}; ref=${ref%"${ref##*[![:space:]]}"}
  [[ -n $ref ]] || { RP_ERR=$(_t forge.enter_repository_or_organization); return 1; }
  if [[ $ref =~ ^(https?)://([^/@]+@)?([^/]+)(/.*)?$ ]]; then
    scheme=${BASH_REMATCH[1]}; host=${BASH_REMATCH[3]}; path=${BASH_REMATCH[4]#/}
  elif [[ $ref =~ ^ssh://([^@/]+@)?([^/:]+)(:[0-9]+)?/(.+)$ ]]; then
    host=${BASH_REMATCH[2]}; path=${BASH_REMATCH[4]}
  elif [[ $ref =~ ^[A-Za-z0-9._-]+@([^:/]+):(.+)$ ]]; then
    host=${BASH_REMATCH[1]}; path=${BASH_REMATCH[2]}
  elif [[ $ref =~ ^([A-Za-z0-9.-]+\.[A-Za-z]{2,}(:[0-9]+)?)/(.+)$ ]]; then
    host=${BASH_REMATCH[1]}; path=${BASH_REMATCH[3]}
  else
    path=$ref
  fi
  path=${path%%[?#]*}; path=${path%/}
  path=${path%%/-/*}
  path=${path%.git}
  if [[ -n $host ]]; then
    RP_PLAT=$(repo_detect_plat "$host")
    [[ -z $RP_PLAT ]] && RP_PLAT=$hint
    [[ -z $RP_PLAT ]] && RP_PLAT=$(repo_probe_plat "$scheme://$host")
    [[ -n $RP_PLAT ]] || { RP_ERR=$(_t forge.cannot_tell_service_from "$host"); return 1; }
    [[ -n $hint && $hint != "$RP_PLAT" && $(repo_detect_plat "$host") == "$RP_PLAT" ]] && \
      { RP_ERR=$(_t forge.link_points_but_selected "$RP_PLAT" "$hint"); return 1; }
  else
    RP_PLAT=${hint:-github}
    case $RP_PLAT in github) host=github.com ;; gitlab) host=gitlab.com ;; gitea) host=gitea.com ;; esac
  fi
  case $RP_PLAT in github|gitlab|gitea) ;; *) RP_ERR="$(_t forge.unknown_service): $RP_PLAT"; return 1 ;; esac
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
    (( n >= 2 )) || { RP_ERR=$(_t forge.path_form_owner_repo); return 1; }
    path="${seg[0]}/${seg[1]}"; path=${path%.git}
  else
    (( n >= 2 )) || { RP_ERR=$(_t forge.path_form_group_project); return 1; }
  fi
  [[ $path =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]] || { RP_ERR="$(_t forge.invalid_characters_path): $path"; return 1; }
  RP_PATH=$path
  RP_SERVER="$scheme://$host"
  RP_URL="$RP_SERVER/$RP_PATH"
  [[ $RP_KIND == org && $RP_PLAT == gitlab ]] && RP_URL="$RP_SERVER/groups/$RP_PATH"
  RP_NAME=$(repo_name_from_path "$RP_PATH")
  [[ -n $RP_NAME ]] || { RP_ERR=$(_t forge.could_not_derive_runner); return 1; }
  return 0
}

url_split() { local u=${1%/}; u=${u%.git}; US_SERVER=$(sed -E 's#^(https?://[^/]+).*#\1#' <<<"$u"); US_PATH=${u#"$US_SERVER"}; US_PATH=${US_PATH#/}; }

_json() {
  if command -v jq >/dev/null 2>&1; then jq -r ".$1 // empty" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys
v=json.load(sys.stdin)
for k in sys.argv[1].split("."): v=v.get(k) if isinstance(v,dict) else None
print("" if v is None else (str(v).lower() if isinstance(v,bool) else v))' "$1" 2>/dev/null
  else local k=${1##*.}; tr -d '\n' | grep -oE "\"$k\"[[:space:]]*:[[:space:]]*(\"[^\"]*\"|[0-9]+|true|false)" | head -n1 | sed -E 's/^[^:]*:[[:space:]]*"?//; s/"$//'; fi
}
_api() {
  local m=$1 u=$2 s=$3 out; shift 3
  out=$(printf 'header = "Authorization: %s %s"\n' "$s" "${RUNNER_API_TOKEN:-}" | \
        curl -sS -X "$m" -K - -H 'Accept: application/json' -H 'User-Agent: runner-setup' --max-time 30 -w '\n%{http_code}' "$@" "$u" 2>&1) || true
  FC=${out##*$'\n'}; FB=${out%$'\n'*}
  [[ $FC =~ ^[0-9]{3}$ ]] || { FB=$out; FC=000; }
}
_gh_api_base() { [[ ${1#*://} == github.com ]] && echo https://api.github.com || echo "$1/api/v3"; }
_gh_host() { local h=${1#*://}; echo "${h%%/*}"; }
_gh() { if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]] && id "$SUDO_USER" >/dev/null 2>&1; then sudo -u "$SUDO_USER" -H gh "$@"; else gh "$@"; fi; }
gh_logged_in() { command -v gh >/dev/null 2>&1 && _gh auth status --hostname "$(_gh_host "$1")" >/dev/null 2>&1; }

forge_is_org() { [[ ${RP_KIND:-} == org || $1 != */* ]]; }
_forge_ep() { if forge_is_org "$1"; then echo "orgs/$1"; else echo "repos/$1"; fi; }
_gl_enc() { printf '%s' "${1//\//%2F}"; }

gh_app_set() { [[ -n ${RUNNER_APP_ID:-} && ( -n ${RUNNER_APP_KEY:-} || -n ${RUNNER_APP_KEY_FILE:-} ) ]]; }
_b64url() { base64 -w0 | tr '+/' '-_' | tr -d '='; }
gh_app_jwt() {
  local kf now h p sig
  command -v openssl >/dev/null 2>&1 || { RP_ERR=$(_t forge.app_needs_openssl); return 1; }
  kf=$(umask 077; mktemp) || return 1
  if [[ -n ${RUNNER_APP_KEY:-} ]]; then printf '%s\n' "$RUNNER_APP_KEY" > "$kf"; else cat -- "$RUNNER_APP_KEY_FILE" > "$kf" 2>/dev/null; fi
  now=$(date +%s)
  h=$(printf '{"alg":"RS256","typ":"JWT"}' | _b64url)
  p=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now - 60)) $((now + 540)) "$RUNNER_APP_ID" | _b64url)
  sig=$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -sign "$kf" -binary 2>/dev/null | _b64url)
  rm -f -- "$kf"
  [[ -n $sig ]] || { RP_ERR=$(_t forge.app_key_invalid); return 1; }
  printf '%s.%s.%s' "$h" "$p" "$sig"
}
gh_app_mint() {
  [[ $1 == github && -z ${RUNNER_API_TOKEN:-} ]] && gh_app_set || return 0
  local base jwt id t
  jwt=$(gh_app_jwt) || return 1
  base=$(_gh_api_base "$2")
  RUNNER_API_TOKEN=$jwt _api GET "$base/$(_forge_ep "$3")/installation" Bearer
  id=$(printf '%s' "$FB" | _json id)
  [[ $FC == 200 && -n $id ]] || { RP_ERR="$(_t forge.app_not_installed "$3") (HTTP $FC)"; return 1; }
  RUNNER_API_TOKEN=$jwt _api POST "$base/app/installations/$id/access_tokens" Bearer
  t=$(printf '%s' "$FB" | _json token)
  [[ -n $t ]] || { RP_ERR="$(_t forge.app_token_failed) (HTTP $FC)"; return 1; }
  RUNNER_API_TOKEN=$t
}
forge_auth_kind() {
  if [[ -n ${RUNNER_API_TOKEN:-} ]]; then echo api
  elif [[ $1 == github ]] && gh_app_set; then echo api
  elif [[ $1 == github ]] && gh_logged_in "$2"; then echo gh
  elif [[ -n ${RUNNER_TOKEN:-} ]]; then echo reg
  else echo ''; fi
}

_http_err() {
  case $FC in
    000) _t forge.server_unreachable ;;
    401) _t forge.token_rejected_401 ;;
    403) _t forge.insufficient_rights_403_admin ;;
    404) _t forge.repository_or_organization_not ;;
    *)   printf '%s %s' "HTTP $FC" "$(printf '%s' "$FB" | _json message)" ;;
  esac
}

forge_check() {
  local p=$1 srv=$2 path=$3 adm
  RP_ERR=''
  gh_app_mint "$p" "$srv" "$path" || return 1
  if forge_is_org "$path"; then forge_check_org "$@"; return; fi
  case $(forge_auth_kind "$p" "$srv") in
    gh)  adm=$(_gh api --hostname "$(_gh_host "$srv")" "repos/$path" --jq .permissions.admin 2>&1) || { RP_ERR="gh: ${adm##*$'\n'}"; return 1; }
         [[ $adm == true ]] || { RP_ERR=$(_t forge.gh_your_account_has "$path"); return 1; } ;;
    api) case $p in
           github) _api GET "$(_gh_api_base "$srv")/repos/$path" Bearer ;;
           gitea)  _api GET "$srv/api/v1/repos/$path" token ;;
           gitlab) _api GET "$srv/api/v4/projects/$(_gl_enc "$path")" Bearer ;;
         esac
         [[ $FC == 200 ]] || { RP_ERR="$(_t forge.personal_access_token_pat): $(_http_err)"; return 1; }
         if [[ $p != gitlab ]]; then
           adm=$(printf '%s' "$FB" | _json permissions.admin)
           [[ -z $adm || $adm == true ]] || { RP_ERR=$(_t forge.token_has_no_admin "$path"); return 1; }
         fi ;;
    reg) return 0 ;;
    *)   RP_ERR=$(_t forge.personal_access_token_pat_2); return 1 ;;
  esac
  return 0
}

_org_need() {
  case $1 in
    github) _t forge.organization_owner_needed_classic ;;
    gitea)  _t forge.organization_owner_or_admin ;;
    gitlab) _t forge.owner_role_group_create ;;
  esac
}
forge_check_org() {
  local p=$1 srv=$2 org=$3 out who lvl
  RP_ERR=''
  case $(forge_auth_kind "$p" "$srv") in
    gh)  out=$(_gh api --hostname "$(_gh_host "$srv")" "orgs/$org/actions/runners" --jq .total_count 2>&1) && return 0
         RP_ERR="gh: ${out##*$'\n'} - $(_org_need github)"; return 1 ;;
    api) case $p in
           github) _api GET "$(_gh_api_base "$srv")/orgs/$org/actions/runners?per_page=1" Bearer
                   [[ $FC == 200 ]] && return 0
                   case $FC in
                     404) RP_ERR=$(_t forge.organization_not_found_or "$org") ;;
                     401) RP_ERR="$(_t forge.personal_access_token_pat): $(_http_err)" ;;
                     *)   RP_ERR="$(_t forge.organization) $org: $(_org_need github) (HTTP $FC)" ;;
                   esac; return 1 ;;
           gitea)  _api GET "$srv/api/v1/user" token; who=$(printf '%s' "$FB" | _json login)
                   [[ $FC == 200 && -n $who ]] || { RP_ERR="$(_t forge.personal_access_token_pat): $(_http_err)"; return 1; }
                   _api GET "$srv/api/v1/users/$who/orgs/$org/permissions" token
                   [[ $FC == 200 ]] || { RP_ERR="$(_t forge.organization) $org: $(_http_err)"; return 1; }
                   [[ $(printf '%s' "$FB" | _json is_owner) == true || $(printf '%s' "$FB" | _json is_admin) == true ]] && return 0
                   RP_ERR="$(_t forge.organization) $org: $(_org_need gitea)"; return 1 ;;
           gitlab) _api GET "$srv/api/v4/user" Bearer; who=$(printf '%s' "$FB" | _json id)
                   [[ $FC == 200 && -n $who ]] || { RP_ERR="$(_t forge.personal_access_token_pat): $(_http_err)"; return 1; }
                   _api GET "$srv/api/v4/groups/$(_gl_enc "$org")/members/all/$who" Bearer
                   [[ $FC == 200 ]] || { RP_ERR="$(_t forge.group) $org: $(_http_err)"; return 1; }
                   lvl=$(printf '%s' "$FB" | _json access_level)
                   (( ${lvl:-0} >= 50 )) && return 0
                   RP_ERR="$(_t forge.group) $org: $(_org_need gitlab)"; return 1 ;;
         esac ;;
    reg) return 0 ;;
    *)   RP_ERR=$(_t forge.personal_access_token_pat_2); return 1 ;;
  esac
  return 0
}

forge_reg_token() {
  local p=$1 srv=$2 path=$3 name=${4:-runner} kind=${5:-registration-token} t id ep
  [[ -n ${RUNNER_TOKEN:-} ]] && { printf '%s' "$RUNNER_TOKEN"; return 0; }
  gh_app_mint "$p" "$srv" "$path" || return 1
  ep=$(_forge_ep "$path")
  case $(forge_auth_kind "$p" "$srv") in
    gh)  t=$(_gh api --hostname "$(_gh_host "$srv")" -X POST "$ep/actions/runners/$kind" --jq .token 2>/dev/null) ;;
    api) case $p in
           github) _api POST "$(_gh_api_base "$srv")/$ep/actions/runners/$kind" Bearer
                   t=$(printf '%s' "$FB" | _json token) ;;
           gitea)  _api POST "$srv/api/v1/$ep/actions/runners/registration-token" token
                   [[ $FC == 2* ]] || _api GET "$srv/api/v1/$ep/actions/runners/registration-token" token
                   t=$(printf '%s' "$FB" | _json token) ;;
           gitlab)
                   local rt=project_type ent=projects what
                   forge_is_org "$path" && { rt=group_type; ent=groups; }
                   _api GET "$srv/api/v4/$ent/$(_gl_enc "$path")" Bearer; id=$(printf '%s' "$FB" | _json id)
                   what=$(if [[ $ent == groups ]]; then _t forge.gitlab_group_not_found; else _t forge.gitlab_project_not_found; fi)
                   [[ -n $id ]] || { echo "$what: $(_http_err)" >&2; return 1; }
                   _api POST "$srv/api/v4/user/runners" Bearer --data-urlencode "runner_type=$rt" \
                     --data-urlencode "${ent%s}_id=$id" --data-urlencode "description=$name" \
                     ${RS_GITLAB_TAGS:+--data-urlencode "tag_list=$RS_GITLAB_TAGS" --data-urlencode run_untagged=true}
                   t=$(printf '%s' "$FB" | _json token) ;;
         esac ;;
    *) echo "$(_t forge.no_way_get_self)" >&2; return 1 ;;
  esac
  [[ -n $t && $t != null ]] || { echo "$(_t forge.could_not_get_self) ($p $path): $(_http_err)" >&2; return 1; }
  printf '%s' "$t"
}

forge_api_token() {
  if [[ -n ${RUNNER_API_TOKEN:-} ]]; then printf '%s' "$RUNNER_API_TOKEN"
  elif [[ $1 == github ]] && gh_logged_in "$2"; then _gh auth token --hostname "$(_gh_host "$2")" 2>/dev/null; fi
}

forge_delete_runner() {
  local p=$1 srv=$2 path=$3 name=$4 base scheme id
  gh_app_mint "$p" "$srv" "$path" || return 1
  [[ -n ${RUNNER_API_TOKEN:-} ]] && command -v jq >/dev/null 2>&1 || return 1
  local ep; ep=$(_forge_ep "$path")
  case $p in github) base="$(_gh_api_base "$srv")/$ep/actions/runners"; scheme=Bearer ;;
             gitea)  base="$srv/api/v1/$ep/actions/runners"; scheme=token ;; *) return 1 ;; esac
  _api GET "$base?per_page=100" "$scheme"
  id=$(printf '%s' "$FB" | jq -r --arg n "$name" '(.runners // .)[]? | select(.name == $n) | .id' 2>/dev/null | head -n1)
  [[ -n $id ]] || return 1
  _api DELETE "$base/$id" "$scheme"; [[ $FC == 2* ]]
}
