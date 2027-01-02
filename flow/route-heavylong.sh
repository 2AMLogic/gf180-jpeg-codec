#!/usr/bin/env bash
# Submit the committed route request as one `repo-script` job on the fleet's
# `heavylong` profile (the heavy image on a 32-vCPU instance, 28,800 s job cap),
# or collect a job submitted earlier:
#
#   flow/route-heavylong.sh --submit [--check REPORT] [--dry-run]   stage, upload, launch; prints the group id
#   flow/route-heavylong.sh --collect GROUP [SECS]  wait up to SECS (default 9000) and collect
#
# `--check REPORT` submits the reproduction pass instead of a first route:
# REPORT is a committed `klt place-and-route` response of this request (a
# record's `place-and-route.json`, by its path in the repository). It travels
# in the tarball and the job runs `klt place-and-route REQUEST --check REPORT
# --rerun` (flow/route-job.sh). REPORT must be tracked at HEAD, read `route`
# reached with `ok` or `ok_partial`, name HEAD's bound netlist, and come from
# the klt release HEAD pins: a rerun of anything else would spend a whole route
# to report drift, or to compare two releases, which klt does not report.
#
# klt's own batch backend accepts only the `heavy` profile (7,200 s), which the
# codec route outlives (flow/records/20261227T194625Z-batch-route-a86ad08/).
# The job runs flow/route-job.sh with a pinned klt on the heavy image.
# The source tarball uses the request and freshly bound netlist from HEAD, the
# vendored SRAM views, the PDK pin, the klt pin and the job script. Before
# upload, `--submit` preflights an extraction of that tarball on the worker's
# klt pin and the local PDK. Commit before submitting so the job id names
# the commit.
# Collections land under
# flow/.klt/route-heavylong/GROUP/collection-XXXXXX/ (gitignored).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
submit="${REPO_SCRIPT_SUBMIT:-$HOME/GitHub/2am/infra/aws/repo-script-submit.py}"
out="${REPO_SCRIPT_OUT:-$root/flow/.klt/route-heavylong}"
request=flow/place-and-route.json
pin_file=flow/route-klt.version
pin_reader=flow/read-route-klt.sh
inputs=("$request" flow/macros flow/pdk.env flow/route-job.sh "$pin_file" "$pin_reader")
profile=heavylong

usage() {
  sed -n '6,7p' "$0" | sed 's/^# //' >&2
  exit 2
}

[ -f "$submit" ] || { echo "route-heavylong.sh: no $submit (set REPO_SCRIPT_SUBMIT)" >&2; exit 2; }

case "${1:-}" in
  --submit)
    shift
    dry=()
    report=
    while [ $# -gt 0 ]; do
      case "$1" in
        --dry-run)
          [ ${#dry[@]} -eq 0 ] || usage
          dry=(--dry-run) ;;
        --check)
          { [ -z "$report" ] && [ $# -ge 2 ] && [ -n "$2" ]; } || usage
          report=$2
          shift ;;
        *) usage ;;
      esac
      shift
    done
    commit="$(git -C "$root" rev-parse --verify HEAD)"
    if ! git -C "$root" cat-file -e "$commit:$pin_file" 2>/dev/null; then
      echo "route-heavylong.sh: missing $pin_file at commit $commit" >&2
      exit 2
    fi
    short_commit="$(git -C "$root" rev-parse --short=7 "$commit")"
    stage="$(mktemp -d)"
    trap 'rm -rf -- "$stage"' EXIT
    archive="$stage/source.tar.gz"
    payload="$stage/payload"
    bound="$stage/jpeg_codec_top_pnr.v"
    bash "$here/export-bound-netlist.sh" "$commit" > "$bound"
    shard=()
    if [ -n "$report" ]; then
      # The path is an argument on the worker and a member of the archive.
      if [[ ! $report =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ || /$report/ == */../* ]] \
          || [ "$(git -C "$root" cat-file -t "$commit:$report" 2>/dev/null)" != blob ]; then
        echo "route-heavylong.sh: --check $report is not a file committed at $commit" >&2
        exit 2
      fi
      reference="$stage/reference.json"
      git -C "$root" cat-file blob "$commit:$report" > "$reference"
      if ! jq -e '(.status == "ok" or .status == "ok_partial") and .stage_reached == "route"' \
          "$reference" > /dev/null 2>&1; then
        echo "route-heavylong.sh: --check $report is not a response that reached route" >&2
        exit 2
      fi
      if [ "$(jq -r '.provenance.input.content_hash' "$reference")" \
          != "sha256:$(sha256sum "$bound" | cut -d' ' -f1)" ]; then
        echo "route-heavylong.sh: --check $report was routed from another netlist than $commit binds" >&2
        exit 2
      fi
      inputs+=("$report")
      shard=(--shard "--check $report")
    fi
    # The first prefix places the extra file at the request path. The empty
    # prefix keeps the Git-tracked worker inputs at their repository paths.
    git -C "$root" archive --format=tar.gz -o "$archive" \
      --prefix=flow/netlist-pnr/ --add-file="$bound" --prefix= "$commit" "${inputs[@]}"
    mkdir "$payload"
    tar -xzf "$archive" -C "$payload"
    if ! pin=$(bash "$payload/$pin_reader" "$payload/$pin_file"); then
      echo "route-heavylong.sh: missing or invalid klt pin in the packaged $pin_file" >&2
      exit 2
    fi
    # klt leaves its own version out of the comparison, so a report from another
    # release, or one that names none, could still read `match`.
    if [ -n "$report" ] && ! jq -e --arg pin "$pin" '.provenance.klt_version == $pin' \
        "$reference" > /dev/null; then
      echo "route-heavylong.sh: --check $report was routed on klt $(jq -r \
        '.provenance.klt_version // "(none named)"' "$reference"), not the pinned $pin" >&2
      exit 2
    fi
    # Keep a caller's relative PDK_ROOT relative to the original directory.
    if [[ -n ${PDK_ROOT:-} ]]; then
      PDK_ROOT="$(realpath -m -- "$PDK_ROOT")"
      export PDK_ROOT
    fi
    # The packaged pin selects the deck for preflight and the fleet's --needs.
    # shellcheck disable=SC1091
    . "$payload/flow/pdk.env" || exit 2
    (
      cd "$payload" || exit 2
      KLT_LOCK_DIR="$stage/locks" uv run --quiet --no-project --with "klayout-tools==$pin" \
        python3 "$here/preflight-route.py" "$request" "$PDK"
    )
    echo "source.tar.gz sha256 $(sha256sum "$archive" | cut -d' ' -f1) from $commit: ${inputs[*]} flow/netlist-pnr/jpeg_codec_top_pnr.v" >&2
    python3 "$submit" --tarball "$archive" \
      --script flow/route-job.sh --output build/pnr \
      --repo "${REPO_SCRIPT_REPO:-2AMLogic/gf180-jpeg-codec}" --issue 31 --commit "$short_commit" \
      --image-profile "$profile" --needs "pdk:$PDK" --pip "klayout-tools==$pin" \
      --out "$out" --wait-for-capacity 600 --no-wait "${shard[@]}" "${dry[@]}"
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
    usage
    ;;
esac
