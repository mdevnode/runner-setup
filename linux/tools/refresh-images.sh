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
mapfile -t IMGS < <(linux_images "${FORGES[@]}") && (( ${#IMGS[@]} )) || die "$(_t images.unknown_forge "${FORGES[*]}")"
ensure_docker
log "$(_t images.start "${IMGS[*]}")"
if IMAGE_SOFT=1 images_refresh "${IMGS[@]}"; then log "$(_t images.done)"; else warn "$(_t images.some_failed)"; exit 1; fi
