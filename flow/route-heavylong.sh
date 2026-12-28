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
# The job runs flow/route-job.sh, which runs `klt place-and-route --backend
# local` on the heavy image exactly as the klt batch harness does, so the
# toolchain is the same one and only the ceiling differs. The source tarball is
# cut from HEAD: the request, the bound netlist, the vendored SRAM views, the
# PDK pin and the job script, in the repository's own layout. Commit before
# submitting so the job id names the commit. Collections land under
# flow/.klt/route-heavylong/ (gitignored); copy what the record keeps.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
submit="${REPO_SCRIPT_SUBMIT:-$HOME/GitHub/2am/infra/aws/repo-script-submit.py}"
out="${REPO_SCRIPT_OUT:-$root/flow/.klt/route-heavylong}"
inputs=(flow/place-and-route.json flow/netlist-pnr flow/macros flow/pdk.env flow/route-job.sh)
profile=heavylong
pdk=gf180mcuD

[ -f "$submit" ] || { echo "route-heavylong.sh: no $submit (set REPO_SCRIPT_SUBMIT)" >&2; exit 2; }
. "$here/pdk.env"
[ "$pdk" = "$PDK" ] || { echo "route-heavylong.sh: pdk.env says $PDK, this script runs $pdk" >&2; exit 2; }

case "${1:-}" in
  --submit)
    if [ $# -gt 2 ] || { [ $# -eq 2 ] && [ "$2" != "--dry-run" ]; }; then
      sed -n '6,7p' "$0" | sed 's/^# //' >&2
      exit 2
    fi
    dry=()
    if [ "${2:-}" = "--dry-run" ]; then dry=(--dry-run); fi
    commit="$(git -C "$root" rev-parse --short=7 HEAD)"
    stage="$(mktemp -d /tmp/route-heavylong-XXXXXX)"
    git -C "$root" archive --format=tar.gz -o "$stage/source.tar.gz" HEAD "${inputs[@]}"
    echo "source.tar.gz sha256 $(sha256sum "$stage/source.tar.gz" | cut -d' ' -f1) from $commit: ${inputs[*]}" >&2
    exec python3 "$submit" --tarball "$stage/source.tar.gz" \
      --script flow/route-job.sh --output build/pnr \
      --repo "${REPO_SCRIPT_REPO:-2AMLogic/gf180-jpeg-codec}" --issue 31 --commit "$commit" \
      --image-profile "$profile" --needs "pdk:$pdk" \
      --out "$out" --wait-for-capacity 600 --no-wait "${dry[@]}"
    ;;
  --collect)
    group="${2:?group id}"
    exec python3 "$submit" --collect "$group" --image-profile "$profile" --out "$out" --wait "${3:-9000}"
    ;;
  *)
    sed -n '6,7p' "$0" | sed 's/^# //' >&2
    exit 2
    ;;
esac
