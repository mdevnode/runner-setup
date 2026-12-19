#!/usr/bin/env bash
# Образы раннеров: ровно 6 папок docker/<ОС>/<площадка>, скрипты ссылаются только на них, entrypoint-ы берут тексты из .lang.
set -u
HERE=$(cd "$(dirname "$0")/../../.." && pwd); cd "$HERE" || exit 1
export LC_ALL=C.UTF-8
fail=0
chk() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: «$2» вместо «$3»"; fail=1; fi; }

chk 'ровно 6 папок образов' "$(find docker -mindepth 2 -maxdepth 2 -type d | sort | tr '\n' ' ')" \
  'docker/linux/gitea docker/linux/github docker/linux/gitlab docker/windows/gitea docker/windows/github docker/windows/gitlab '
for d in docker/*/*/; do [[ -f $d/Dockerfile ]] || { echo "FAIL нет $d/Dockerfile"; fail=1; }; done
chk 'в корне docker/ только linux и windows' "$(ls docker | tr '\n' ' ')" 'linux windows '

refs=$( { grep -h -o -E 'build_image [a-z]+/[a-z]+' linux/*.sh | sed 's/build_image //'
          grep -h -o -E "Build-RunnerImage \\\$Dir '[a-z]+\\\\[a-z]+'" windows/*.ps1 | sed -E "s/.*'(.*)'/\1/; s#\\\\#/#"
          grep -h -o -E "'(linux|windows)\\\\(github|gitea|gitlab)'" windows/GitHub-Runner.ps1 | tr -d "'" | sed 's#\\#/#'; } | sort -u)
chk 'скрипты собирают все 6 образов' "$(tr '\n' ' ' <<<"$refs")" 'linux/gitea linux/github linux/gitlab windows/gitea windows/github windows/gitlab '
while read -r r; do [[ -f docker/$r/Dockerfile ]] || { echo "FAIL ссылка на несуществующий образ docker/$r"; fail=1; }; done <<<"$refs"
old=$(grep -n -E 'gitea/act_runner:latest|gitlab/gitlab-runner:latest|(linux|windows)[/\\]docker[/\\]' linux/*.sh windows/*.ps1 menu-linux.sh)
chk 'нет старых путей и прямых официальных образов в скриптах' "$old" ''

for d in docker/*/*/; do
  if grep -q -E '(_t|T) +image\.' "$d"entrypoint.* 2>/dev/null; then
    grep -q -E '^COPY lang/ ' "$d/Dockerfile" || { echo "FAIL $d: entrypoint берёт тексты из .lang, а Dockerfile не копирует lang/"; fail=1; }
  fi
done

# _t из entrypoint Linux-образа: перевод, подстановки, запасной русский, ключ не показывается
eval "$(sed -n '/^_t() {/,/^}/p' docker/linux/github/entrypoint.sh)"
export RS_IMAGE_LANG_DIR=$HERE/data/lang
chk 'entrypoint _t: en' "$(MENU_LANG=en _t image.need_vars A B)" 'Environment variables A and B are required'
chk 'entrypoint _t: ru' "$(MENU_LANG=ru _t image.step_failed config.sh 3)" 'config.sh завершился с кодом 3'
chk 'entrypoint _t: нет языка xx -> ru' "$(MENU_LANG=xx _t image.need_vars A B)" 'Нужны переменные окружения A и B'
if command -v pwsh >/dev/null 2>&1; then
  for f in docker/windows/*/entrypoint.ps1; do
    v=$(MENU_LANG=en pwsh -NoProfile -Command "\$s = Get-Content -LiteralPath '$f' -Raw; \$m = [regex]::Match(\$s, '(?s)function T \{.*?\n\}'); Invoke-Expression \$m.Value; T image.need_vars 'A' 'B'")
    chk "$f: T на en" "$v" 'Environment variables A and B are required'
  done
else echo "skip pwsh нет: T в Windows-entrypoint не проверен"; fi
exit $fail
