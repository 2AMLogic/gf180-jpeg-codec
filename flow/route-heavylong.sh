#!/usr/bin/env bash
# Submit the committed route request as one `repo-script` job on the fleet's
# `heavylong` profile (the heavy image on a 32-vCPU instance, 28,800 s job cap),
# or collect a job submitted earlier:
#
#   flow/route-heavylong.sh --submit [--dry-run]   stage, upload, launch; prints the group id
#   flow/route-heavylong.sh --collect GROUP [SECS]  wait up to SECS (default 9000) and collect
#
# klt's own batch backend accepts only the `heavy` profile (7,200 s), which the
# codec route outlives (flow/records/20261227T194625Z-batch-route-a86ad08/).
# The job runs flow/route-job.sh with a pinned klt on the heavy image.
# Before staging, `--submit` runs flow/preflight-route.py on the same pin
# against the local PDK: every check klt makes before its first stage, so a
# request the pin refuses costs no fleet slot.
# The source tarball is cut from HEAD: the request, the bound netlist, the
# vendored SRAM views, the PDK pin and the job script. Commit before
# submitting so the job id names the commit. Collections land under
# flow/.klt/route-heavylong/GROUP/collection-XXXXXX/ (gitignored).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
submit="${REPO_SCRIPT_SUBMIT:-$HOME/GitHub/2am/infra/aws/repo-script-submit.py}"
out="${REPO_SCRIPT_OUT:-$root/flow/.klt/route-heavylong}"
request=flow/place-and-route.json
inputs=("$request" flow/netlist-pnr flow/macros flow/pdk.env flow/route-job.sh)
profile=heavylong
pdk=gf180mcuD
pin=0.10.13

[ -f "$submit" ] || { echo "route-heavylong.sh: no $submit (set REPO_SCRIPT_SUBMIT)" >&2; exit 2; }

case "${1:-}" in
  --submit)
    if [ $# -gt 2 ] || { [ $# -eq 2 ] && [ "$2" != "--dry-run" ]; }; then
      sed -n '6,7p' "$0" | sed 's/^# //' >&2
      exit 2
    fi
    dry=()
    if [ "${2:-}" = "--dry-run" ]; then dry=(--dry-run); fi
    # shellcheck disable=SC1091
    . "$here/pdk.env" || exit 2
    uv run --quiet --no-project --with "klayout-tools==$pin" \
      python3 "$here/preflight-route.py" "$root/$request" "$pdk" || exit 1
    commit="$(git -C "$root" rev-parse --short=7 HEAD)"
    stage="$(mktemp -d)"
    trap 'rm -rf -- "$stage"' EXIT
    git -C "$root" archive --format=tar.gz -o "$stage/source.tar.gz" HEAD "${inputs[@]}"
    echo "source.tar.gz sha256 $(sha256sum "$stage/source.tar.gz" | cut -d' ' -f1) from $commit: ${inputs[*]}" >&2
    python3 "$submit" --tarball "$stage/source.tar.gz" \
      --script flow/route-job.sh --output build/pnr \
      --repo "${REPO_SCRIPT_REPO:-2AMLogic/gf180-jpeg-codec}" --issue 31 --commit "$commit" \
      --image-profile "$profile" --needs "pdk:$pdk" --pip "klayout-tools==$pin" \
      --out "$out" --wait-for-capacity 600 --no-wait "${dry[@]}"
    ;;
  --collect)
    group="${2:-}"
    if [[ $# -gt 3 || ! $group =~ ^[A-Za-z0-9._-]+$ || $group == . || $group == .. ]]; then
      echo "route-heavylong.sh: expected --collect GROUP [SECS]" >&2
      exit 2
    fi
    # The collector overlays s00/ and group.json, even for partial downloads.
    mkdir -p -- "$out/$group"
    collection=$(mktemp -d -- "$out/$group/collection-XXXXXX")
    echo "Collecting $group into $collection" >&2
    exec python3 "$submit" --collect "$group" --image-profile "$profile" --out "$collection" --wait "${3:-9000}"
    ;;
  *)
    sed -n '6,7p' "$0" | sed 's/^# //' >&2
    exit 2
    ;;
esac
