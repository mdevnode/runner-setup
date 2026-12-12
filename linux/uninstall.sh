#!/usr/bin/env bash
# Удаление того, что поставил runner-setup: всё сразу или раннеры по отдельности.
#
#   sudo ./uninstall.sh list                       установленные раннеры и журналы установки инструментов
#   sudo ./uninstall.sh runner НОМЕР|КАТАЛОГ [--keep-dir] [--local] [--yes]
#                                                  удалить один раннер (номер из list или каталог): служба/контейнер,
#                                                  регистрация, каталог; --keep-dir — каталог оставить
#   sudo ./uninstall.sh items                      что найдено, по пунктам для выбора: КЛЮЧ<TAB>ПОДПИСЬ<TAB>ПОДРОБНО
#                                                  (runner:КАТАЛОГ, tool:ШАГ — инструменты шага prepare-env, tool:- — без
#                                                  шага, tool:runner — программы раннеров, own — служебные файлы, logs — логи)
#   sudo ./uninstall.sh all [--only КЛЮЧ ...] [--scope all|user] [--scope-user ИМЯ] [--keep-packages] [--keep-runners]
#                           [--keep-logs] [--dry-run] [--yes]
#                                                  всё или только выбранные пункты (--only, можно несколько): раннеры,
#                                                  инструменты из журналов установки (пакеты, каталоги, переменные окружения,
#                                                  блоки в ~/.profile), служебные файлы runner-setup. Пакет или путь, который
#                                                  записан и за невыбранным шагом, остаётся
#
# Перед удалением показывается список того, что будет удалено, и спрашивается подтверждение (--yes — без вопроса,
# без терминала подтверждение обязательно через --yes). --dry-run — только показать список.
# Регистрация раннера на GitHub снимается remove-токеном: RUNNER_TOKEN, RUNNER_API_TOKEN или вход gh. Без него
# (и с --local) раннер удаляется только на этой машине. Пакеты удаляются только те, которых не было до установки.
DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); source "$DIR/common.sh"
require_root

CMD=${1:-}; shift || true
YES=0 DRY=0 KEEP_PKG=0 KEEP_RUN=0 KEEP_LOGS=0 KEEP_DIR=0 U_LOCAL=0 F_SCOPE='' F_USER='' TARGET='' ONLY=()
while [[ $# -gt 0 ]]; do case $1 in
  --yes) YES=1; shift ;; --dry-run) DRY=1; shift ;; --keep-packages) KEEP_PKG=1; shift ;; --keep-runners) KEEP_RUN=1; shift ;;
  --keep-logs) KEEP_LOGS=1; shift ;; --keep-dir) KEEP_DIR=1; shift ;; --local) U_LOCAL=1; shift ;;
  --only) ONLY+=("${2:?}"); shift 2 ;;
  --scope) F_SCOPE=${2:?}; shift 2 ;; --scope-user) F_USER=${2:?}; F_SCOPE=user; shift 2 ;;
  -h|--help) sed -n '2,/^DIR=/p' "$0" | sed '$d'; exit 0 ;;
  -*) die "$(_l 'Неизвестный аргумент' 'Unknown argument'): $1" ;;
  *) TARGET=$1; shift ;;
esac; done

RUNNERS=()
load_runners() { mapfile -t RUNNERS < <(runners_scan); }
# Подтверждение: в терминале — вопрос (по умолчанию «нет»), без терминала — только с --yes
confirm() {
  (( YES )) && return 0
  [[ -t 0 ]] || die "$(_l 'Нет терминала для подтверждения: добавьте --yes' 'No terminal to confirm: add --yes')"
  local a; read -r -p "$1 [y/N] " a; [[ ${a,,} == y || ${a,,} == yes || ${a,,} == д || ${a,,} == да ]]
}
# Удалить один раннер: «площадка|пользователь|каталог|аргументы|режим»
remove_runner() {
  local plat user base args mode a=()
  IFS='|' read -r plat user base args mode <<<"$1"
  [[ $plat == unknown ]] && { warn "$(_l "Площадка раннера не определена, удаляю только каталог" "Runner platform unknown, deleting the directory only"): $base"; (( KEEP_DIR )) || rm -rf -- "$base"; registry_del "$base"; return 0; }
  read -ra a <<<"$args"
  a+=(--user "$user"); (( KEEP_DIR )) || a+=(--purge); (( U_LOCAL || ${2:-0} )) && a+=(--local)
  log "$(_l 'Удаляю раннер' 'Removing runner') $plat: $base"
  "$DIR/$plat-runner.sh" remove "${a[@]}"
}

# Пути из журналов: что удалять. Каталоги-корни (~/.local/bin, /usr/local/share …) только освобождаются (rmdir, если пусты).
is_root_dir() { case ${1##*/} in bin|opt|share|lib|include|.local|.config|keyrings|sources.list.d|yum.repos.d|profile.d) return 0 ;; esac; return 1; }
# Защита: удаляем только внутри известных мест
safe_path() {
  case $1 in
    /usr/local/*|/opt/*|/etc/profile.d/*|/usr/share/*|/etc/apt/sources.list.d/*|/etc/apt/keyrings/*|/etc/yum.repos.d/*) return 0 ;;
    /home/*/.local/*|/home/*/.config/runner-setup*|/root/.local/*|/root/.config/runner-setup*) return 0 ;;
  esac
  return 1
}
manifests() {
  local f
  for f in "$RS_STATE"/manifest-*.tsv; do
    [[ -f $f ]] || continue
    case ${F_SCOPE:-any} in
      any) ;; all) [[ $f == */manifest-all.tsv ]] || continue ;;
      user) [[ $f == */manifest-user-* ]] || continue; [[ -z $F_USER || $f == */manifest-user-$F_USER.tsv ]] || continue ;;
    esac
    printf '%s\n' "$f"
  done
}
# Выбран ли пункт (без --only — выбрано всё)
picked() { (( ${#ONLY[@]} == 0 )) && return 0; local k; for k in "${ONLY[@]}"; do [[ $k == "$1" ]] && return 0; done; return 1; }
# Журналы -> MF_ITEMS (строки «тип<TAB>поле<TAB>поле»), MF_GROUPS[строка] — группы через пробел, MF_TITLE[группа]
declare -A MF_GROUPS=() MF_TITLE=()
MF_ITEMS=()
load_manifests() {
  local f l k g
  while IFS= read -r f; do
    while IFS= read -r l; do
      [[ -n $l ]] || continue
      mf_split "$l"; g=${MF_G:--}
      if [[ $MF_T == group ]]; then MF_TITLE[$MF_A]=$MF_B; continue; fi
      k="$MF_T"$'\t'"$MF_A"$'\t'"$MF_B"
      [[ -v MF_GROUPS[$k] ]] || MF_ITEMS+=("$k")
      [[ " ${MF_GROUPS[$k]:-} " == *" $g "* ]] || MF_GROUPS[$k]="${MF_GROUPS[$k]:-}${MF_GROUPS[$k]:+ }$g"
    done < "$f"
  done < <(manifests)
}
group_title() {
  case $1 in
    -) _l 'Без шага: общие настройки и записи старых журналов' 'No step: shared settings and entries of older logs' ;;
    runner) _l 'Программы раннеров (gitlab-runner, act_runner)' 'Runner programs (gitlab-runner, act_runner)' ;;
    *) printf '%s' "${MF_TITLE[$1]:-$1}" ;;
  esac
}
# Удалять запись журнала, только если выбраны все шаги, за которыми она записана (общий пакет нужен невыбранному)
item_picked() { local g; for g in ${MF_GROUPS[$1]}; do picked "tool:$g" || return 1; done; return 0; }

pkg_remove() {
  if   command -v apt-get >/dev/null; then run apt-get purge -y "$@" && run apt-get autoremove -y
  elif command -v dnf >/dev/null;     then run dnf remove -y "$@"
  elif command -v yum >/dev/null;     then run yum remove -y "$@"
  elif command -v zypper >/dev/null;  then run zypper --non-interactive remove "$@"
  elif command -v pacman >/dev/null;  then run pacman -Rns --noconfirm "$@"
  elif command -v apk >/dev/null;     then run apk del "$@"
  else warn "$(_l 'Пакетный менеджер не найден' 'No package manager found')"; return 1; fi
}

case $CMD in
  list)
    load_runners
    printf '%s%s%s\n' "$C_H" "$(_l 'Раннеры' 'Runners')" "$C_0"
    if (( ${#RUNNERS[@]} == 0 )); then echo "  $(_l 'не найдены' 'none found')"; fi
    n=0; for r in "${RUNNERS[@]}"; do n=$((n+1)); IFS='|' read -r plat user base args mode <<<"$r"
      printf '  %2d) %-7s %-7s %-14s %s\n' "$n" "$plat" "$mode" "$user" "$base"; done
    printf '\n%s%s%s\n' "$C_H" "$(_l 'Журналы установки инструментов' 'Tool install logs')" "$C_0"
    found=0; while IFS= read -r f; do found=1
      printf '  %s: %s %s, %s %s\n' "$(basename "$f" .tsv | sed 's/^manifest-//')" "$(grep -c '^pkg' "$f")" "$(_l пакетов packages)" "$(grep -c '^path' "$f")" "$(_l путей paths)"
    done < <(manifests)
    (( found )) || echo "  $(_l 'нет' 'none')"
    ;;
  items)
    load_runners
    for r in "${RUNNERS[@]}"; do IFS='|' read -r plat user base args mode <<<"$r"
      printf 'runner:%s\t%s\t%s\n' "$base" "$(_l 'Раннер' 'Runner') $plat ($mode, $user)" "$base"; done
    load_manifests
    declare -A np=() nf=() ne=()
    gs=()
    for k in "${MF_ITEMS[@]}"; do
      t=${k%%$'\t'*}
      for g in ${MF_GROUPS[$k]}; do
        [[ -v np[$g] ]] || { gs+=("$g"); np[$g]=0; nf[$g]=0; ne[$g]=0; }
        case $t in pkg) np[$g]=$(( np[$g] + 1 )) ;; path) nf[$g]=$(( nf[$g] + 1 )) ;; *) ne[$g]=$(( ne[$g] + 1 )) ;; esac
      done
    done
    for g in "${gs[@]}"; do
      printf 'tool:%s\t%s\t%s\n' "$g" "$(group_title "$g")" "$(_l пакетов packages) ${np[$g]}, $(_l путей paths) ${nf[$g]}, $(_l настроек settings) ${ne[$g]}"
    done
    [[ -z $F_SCOPE ]] && for p in "$EPH_ETC" "$EPH_LIB" "$RS_STATE" /etc/profile.d/toolcache.sh; do
      [[ -e $p ]] && { printf 'own\t%s\t%s\n' "$(_l 'Служебные файлы runner-setup (реестр, журналы установки, секреты служб)' 'runner-setup own files (registry, install logs, service secrets)')" "$EPH_ETC $EPH_LIB $RS_STATE"; break; }
    done
    [[ -z $F_SCOPE && -d $RS_LOG_DIR ]] && printf 'logs\t%s\t%s\n' "$(_l 'Логи установки' 'Install logs')" "$RS_LOG_DIR"
    ;;
  runner)
    load_runners
    [[ -n $TARGET ]] || die "$(_l 'Укажите номер раннера из list или его каталог' 'Give the runner number from list or its directory')"
    sel=''
    if [[ $TARGET =~ ^[0-9]+$ ]]; then sel=${RUNNERS[TARGET-1]:-}
    else for r in "${RUNNERS[@]}"; do IFS='|' read -r _ _ base _ _ <<<"$r"; [[ $base == "${TARGET%/}" ]] && sel=$r; done; fi
    [[ -n $sel ]] || die "$(_l 'Раннер не найден' 'Runner not found'): $TARGET ($(_l 'см.' 'see') $0 list)"
    IFS='|' read -r plat user base args mode <<<"$sel"
    echo "$(_l 'Будет удалено' 'Will be removed'):"
    echo "  $(_l 'раннер' 'runner') $plat ($mode, $(_l 'пользователь' 'user') $user): $(_l 'служба или контейнер, регистрация' 'service or container, registration')"
    (( KEEP_DIR )) || echo "  $(_l 'каталог' 'directory') $base"
    (( DRY )) && exit 0
    confirm "$(_l 'Удалить?' 'Remove?')" || { echo "$(_l 'Отменено' 'Cancelled')"; exit 0; }
    remove_runner "$sel"
    ;;
  all)
    load_runners
    (( KEEP_RUN )) && RUNNERS=()
    [[ -n $F_SCOPE ]] && RUNNERS=()   # область задана — только инструменты этой области
    SEL=(); for r in "${RUNNERS[@]}"; do IFS='|' read -r _ _ base _ _ <<<"$r"; picked "runner:$base" && SEL+=("$r"); done; RUNNERS=("${SEL[@]}")
    PKGS=() PATHS=() ENVS=() BLOCKS=() SKIPPED=0
    load_manifests
    for k in "${MF_ITEMS[@]}"; do
      item_picked "$k" || { SKIPPED=$(( SKIPPED + 1 )); continue; }
      IFS=$'\x1f' read -r t a b <<<"${k//$'\t'/$'\x1f'}"
      case $t in pkg) PKGS+=("$a") ;; path) PATHS+=("$a") ;; env) ENVS+=("$a"$'\t'"$b") ;; block) BLOCKS+=("$a") ;; esac
    done
    # пакеты, которые сейчас нужны другим (уже удалены или стали зависимостями), apt пропустит сам
    (( KEEP_PKG )) && PKGS=()
    mapfile -t PATHS < <(printf '%s\n' "${PATHS[@]}" | awk 'NF' | sort -u -r)   # глубже — раньше
    OWN=()
    [[ -z $F_SCOPE ]] && picked own && for p in "$EPH_ETC" "$EPH_LIB" "$RS_STATE" /etc/profile.d/toolcache.sh; do [[ -e $p ]] && OWN+=("$p"); done
    [[ -z $F_SCOPE ]] && (( ! KEEP_LOGS )) && picked logs && [[ -d $RS_LOG_DIR ]] && OWN+=("$RS_LOG_DIR")

    echo "$(_l 'Будет удалено' 'Will be removed'):"
    if (( ${#RUNNERS[@]} )); then echo "  $(_l 'Раннеры' 'Runners') (${#RUNNERS[@]}):"
      for r in "${RUNNERS[@]}"; do IFS='|' read -r plat user base args mode <<<"$r"; echo "    $plat $mode $user $base"; done; fi
    if (( ${#PKGS[@]} )); then echo "  $(_l 'Пакеты' 'Packages') (${#PKGS[@]}): ${PKGS[*]}"; fi
    if (( ${#PATHS[@]} )); then echo "  $(_l 'Файлы и каталоги' 'Files and directories') (${#PATHS[@]}):"; printf '    %s\n' "${PATHS[@]}"; fi
    if (( ${#ENVS[@]} )); then echo "  $(_l 'Переменные окружения' 'Environment variables'):"; for e in "${ENVS[@]}"; do echo "    ${e%%$'\t'*} ($(_l в in) ${e#*$'\t'})"; done; fi
    if (( ${#BLOCKS[@]} )); then echo "  $(_l 'Блок runner-setup в' 'runner-setup block in'): ${BLOCKS[*]}"; fi
    if (( ${#OWN[@]} )); then echo "  $(_l 'Служебные файлы runner-setup' 'runner-setup own files'): ${OWN[*]}"; fi
    (( SKIPPED )) && echo "  $(_l 'Остаётся (не выбрано или нужно невыбранному шагу)' 'Kept (not selected or needed by an unselected step)'): $SKIPPED"
    if (( ! ${#RUNNERS[@]} && ! ${#PKGS[@]} && ! ${#PATHS[@]} && ! ${#ENVS[@]} && ! ${#BLOCKS[@]} && ! ${#OWN[@]} )); then
      echo "  $(_l 'ничего: runner-setup на этой машине ничего не записал (или журналов нет — установка до этой версии)' 'nothing: runner-setup has recorded nothing on this machine (or the install predates install logs)')"; exit 0
    fi
    (( DRY )) && exit 0
    confirm "$(_l 'Удалить всё перечисленное?' 'Remove everything listed?')" || { echo "$(_l 'Отменено' 'Cancelled')"; exit 0; }

    fails=0
    for r in "${RUNNERS[@]}"; do remove_runner "$r" 1 || { fails=$((fails+1)); warn "$(_l 'Раннер удалён не полностью' 'Runner not fully removed'): $r"; }; done
    if (( ${#PKGS[@]} )); then log "$(_l 'Удаляю пакеты' 'Removing packages')"; pkg_remove "${PKGS[@]}" || fails=$((fails+1)); fi
    for p in "${PATHS[@]}"; do
      [[ -e $p || -L $p ]] || continue
      safe_path "$p" || { warn "$(_l 'Пропущено (вне разрешённых мест)' 'Skipped (outside allowed locations)'): $p"; continue; }
      pkg_owned "$p" && { warn "$(_l 'Пропущено (теперь принадлежит пакету)' 'Skipped (now owned by a package)'): $p"; continue; }
      if [[ -d $p && ! -L $p ]] && is_root_dir "$p"; then rmdir -- "$p" 2>/dev/null || true; else rm -rf -- "$p"; fi
    done
    # висячие ссылки в каталогах bin на удалённое
    for b in /usr/local/bin /home/*/.local/bin /root/.local/bin; do [[ -d $b ]] && find "$b" -maxdepth 1 -xtype l -delete 2>/dev/null; done
    for e in "${ENVS[@]}"; do k=${e%%$'\t'*}; f=${e#*$'\t'}; [[ -f $f ]] && sed -i "/^$k=/d" "$f"; done
    for f in "${BLOCKS[@]}"; do [[ -f $f ]] && sed -i '/^# >>> runner-setup >>>$/,/^# <<< runner-setup <<<$/d' "$f"; done
    for p in "${OWN[@]}"; do rm -rf -- "$p"; done
    # файлы журналов выбранной области (если удалено всё); при выборе пунктов — убрать из журналов удалённое
    if [[ -n $F_SCOPE ]] && (( ! ${#ONLY[@]} )); then while IFS= read -r f; do rm -f -- "$f"; done < <(manifests)
    elif (( ${#ONLY[@]} )); then
      while IFS= read -r f; do
        [[ -f $f ]] || continue
        tmp=$(mktemp)
        while IFS= read -r l; do
          mf_split "$l"; k="$MF_T"$'\t'"$MF_A"$'\t'"$MF_B"
          # удалённое — из журнала; то, что удалить не вышло (путь остался, пакет стоит), остаётся в журнале
          if [[ $MF_T != group ]] && [[ -v MF_GROUPS[$k] ]] && item_picked "$k"; then
            case $MF_T in path) [[ -e $MF_A || -L $MF_A ]] || continue ;; pkg) (( KEEP_PKG )) || pkg_installed "$MF_A" || continue ;; *) continue ;; esac
          fi
          printf '%s\n' "$l"
        done < "$f" > "$tmp"
        cat "$tmp" > "$f"; rm -f "$tmp"
      done < <(manifests)
    fi
    systemctl daemon-reload 2>/dev/null || true
    if (( fails )); then warn "$(_l 'Готово с ошибками' 'Done with errors'): $fails"; exit 1; fi
    log "$(_l 'Готово: всё перечисленное удалено' 'Done: everything listed was removed')"
    ;;
  *) sed -n '2,/^DIR=/p' "$0" | sed '$d'; exit 1 ;;
esac
