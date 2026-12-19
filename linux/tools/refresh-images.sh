#!/usr/bin/env bash
set -u
HERE=$(cd "$(dirname "$0")/../.." && pwd)
source "$HERE/linux/common.sh"
FORGES=()
while (( $# )); do case $1 in
  --only) [[ -n ${2:-} ]] || die "$(_t images.unknown_param "$1")"; IFS=, read -r -a FORGES <<<"$2"; shift 2 ;;
  -h|--help) _t help.refresh_images; echo; exit 0 ;;
  *) die "$(_t images.unknown_param "$1")" ;;
esac; done
(( ${#FORGES[@]} )) || FORGES=(github gitlab gitea)
for f in "${FORGES[@]}"; do linux_image_tag "$f" >/dev/null || die "$(_t images.unknown_forge "$f")"; done
ensure_docker
RUNNER_DIR=$(mktemp -d "${TMPDIR:-/tmp}/rs-images.XXXXXX"); RUNNER_USER=root
trap 'rm -rf "$RUNNER_DIR"' EXIT
ok=() bad=()
for f in "${FORGES[@]}"; do
  tag=$(linux_image_tag "$f")
  log "$(_t images.start "$tag" "$(linux_images "$f" | paste -sd ' ')")"
  if IMAGE_SOFT=1 build_image "linux/$f" "$tag" && [[ -n $(image_id "$tag") ]]; then ok+=("$tag"); else bad+=("$tag"); warn "$(_t images.build_failed "$tag")"; fi
done
(( ${#ok[@]} )) && log "$(_t images.done "${ok[*]}")"
(( ${#bad[@]} )) && { warn "$(_t images.some_failed "${bad[*]}")"; exit 1; }
exit 0
