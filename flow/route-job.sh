#!/usr/bin/env bash
# What the `repo-script` heavylong job runs for issue #31: the committed
# `flow/place-and-route.json` through `klt place-and-route --backend local` on
# the heavy image with a job-local klt pin and the heavylong profile's
# 28,800 s ceiling instead of heavy's 7,200 s.
#
# The source root is the tarball `flow/route-heavylong.sh` builds: the repo's
# own `flow/` layout for the request's inputs. The script runs from that root
# and writes everything under the declared output `build/pnr/`. While klt runs,
# a background loop copies klt's working directory (minus the `.odb`
# checkpoints) into `build/pnr/klt/` so the repo-script runner's periodic S3
# sync preserves stage scripts and OpenROAD logs even if the job is ended at
# its ceiling or the Spot instance is reclaimed. The same loop writes
# `build/pnr/timeline.log` (each file's first sight, with its own mtime) and
# `build/pnr/process.log` (executable names and counters at each copy): the
# OpenROAD stages carry no clock, so these logs help time them.
#
#   flow/route-job.sh                  route the request
#   flow/route-job.sh --check REPORT   reproduction pass: route it again and
#                                      compare with the committed REPORT
#
# With `--check REPORT` (a path in the source root) the job runs
# `klt place-and-route REQUEST --check REPORT --rerun`: klt routes the request
# again and diffs the fresh report against REPORT. The comparison is written to
# `build/pnr/place-and-route.check.json` and its `fresh` report to
# `build/pnr/place-and-route.json`, so `build/pnr/` reads like a first run's.
# The job exits 0 on `status: match`, 3 on `drifted` (klt's own codes), and
# keeps the regenerated artifacts either way. REPORT must come from the pinned
# klt release. `build/pnr/artifacts.sha256` lists the SHA-256 of the five routed
# files in both modes; `environment.txt` announces it, so that
# flow/check-route.sh can tell a lost list from a job that never wrote one.
set -uo pipefail

request=flow/place-and-route.json
work=flow/.klt/place-and-route
out=build/pnr
copy_interval=${ROUTE_COPY_INTERVAL_S:-120}

report=
case $# in
  0) ;;
  2) [[ $1 == --check && -n $2 ]] || { echo "usage: flow/route-job.sh [--check REPORT]" >&2; exit 2; }
     report=$2 ;;
  *) echo "usage: flow/route-job.sh [--check REPORT]" >&2; exit 2 ;;
esac

mkdir -p "$out/klt" || exit 1
seen=$(mktemp)
trap 'rm -f -- "$seen"' EXIT

log() {
  printf '[route-job %s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$out/job.log"
}

if ! pin=$(bash flow/read-route-klt.sh flow/route-klt.version); then
  log "refused: missing or invalid klt pin in flow/route-klt.version"
  exit 2
fi
# A reproduction pass against nothing would cost a whole route to say so.
if [[ -n $report ]] && ! jq -e 'type == "object" and has("status")' "$report" >/dev/null 2>&1; then
  log "refused: --check $report is not a place-and-route report in the source"
  exit 2
fi
# klt leaves its own version out of the comparison: two releases can `match`.
if [[ -n $report ]] && ! jq -e --arg pin "$pin" '.provenance.klt_version == $pin' \
    "$report" >/dev/null 2>&1; then
  log "refused: --check $report does not name the pinned klt $pin"
  exit 2
fi

# The harness exports PDK_ROOT for `--needs pdk:<variant>`; pdk.env checks that
# tree's open_pdks revision against the pin and refuses a different one before
# any route time is spent.
# shellcheck disable=SC1091
if ! . flow/pdk.env > "$out/pdk.env.txt" 2>&1; then
  log "refused: flow/pdk.env rejected the image's $PDK tree"
  cat "$out/pdk.env.txt" >&2
  exit 2
fi

# The image's klt 0.10.0 omits macro Liberty in post-route STA. Check the
# executable selected by the runner even when the job is staged by hand.
if ! version=$(klt --version 2>&1) || [[ $version != "klt $pin" ]]; then
  log "refused: expected klt $pin with SRAM Liberty support, got: $version"
  exit 2
fi

copy_work() {
  [[ -d $work ]] || return 0  # klt refused the request before creating it.
  (cd "$work" && tar --exclude='*.odb' -cf - .) | (cd "$out/klt" && tar -xf -)
}

record_timeline() {
  [[ -d $work ]] || return 0
  local observed
  observed=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  (cd "$work" && find . -type f ! -name '*.odb' -printf '%T@ %s %p\n' | sort -k3) \
    | while read -r mtime size path; do
        grep -qxF -- "$path" "$seen" && continue
        printf '%s\n' "$path" >> "$seen"
        printf '%s %s %s %s\n' "$observed" "$mtime" "$size" "$path"
      done >> "$out/timeline.log"
}

{
  echo "klt: $version"
  echo "openroad: $(openroad -version 2>&1 | head -n 1)"
  echo "klayout: $(python3 -m pip show klayout 2>/dev/null | grep -i '^Version:' | head -n 1)"
  echo "yosys: $(yosys -V 2>&1 | head -n 1)"
  echo "PDK_ROOT=$PDK_ROOT"
  echo "PDK_VARIANT=${PDK_VARIANT:-}"
  echo "open_pdks pin=$OPEN_PDKS_REV"
  echo "vcpus=$(nproc)"
  echo "artifact digests: artifacts.sha256"
  free -g | head -n 2
  echo "== klt pdk find --pdk $PDK"
  klt pdk find --pdk "$PDK" 2>&1
  echo "== SOURCES"
  cat "$PDK_ROOT/$PDK/SOURCES" 2>&1
  echo "== /etc/eda-batch-image.json"
  cat /etc/eda-batch-image.json 2>&1
  echo "== request sha256"
  sha256sum "$request" flow/netlist-pnr/jpeg_codec_top_pnr.v flow/macros/gf180-sram/*
  if [[ -n $report ]]; then
    echo "== reference report sha256 (--check)"
    sha256sum "$report"
  fi
} > "$out/environment.txt" 2>&1 || exit 1

# Closing the pipe wakes an idle writer. A writer already inside tar finishes
# both sides of the pipeline before it sees EOF, so the final copy is exclusive.
coproc SYNC {
  while :; do
    read -r -t "$copy_interval" && break
    [[ $? -gt 128 ]] || break  # Only a timeout starts a snapshot.
    record_timeline || log "timeline recording failed" >&2
    copy_work || log "periodic copy failed" >&2
    {
      date -u +%Y-%m-%dT%H:%M:%SZ
      ps -eo pid,etimes,time,pcpu,rss,nlwp,comm --sort=-pcpu | head -n 7
    } >> "$out/process.log"
  done
}
syncer=$SYNC_PID
sync_fd=${SYNC[1]}

response=$out/place-and-route.json
check=()
if [[ -n $report ]]; then
  response=$out/place-and-route.check.json
  check=(--check "$report" --rerun)
fi
log "start: klt place-and-route $request --pdk $PDK --backend local${report:+ --check $report --rerun} (request threads per $request)"
start=$(date +%s)
klt place-and-route "$request" --pdk "$PDK" --backend local "${check[@]}" --format json \
  > "$response" 2> "$out/place-and-route.stderr"
rc=$?
elapsed=$(( $(date +%s) - start ))
exec {sync_fd}>&-
wait "$syncer" || exit 1
log "klt exit $rc after ${elapsed} s"
record_timeline || log "timeline recording failed" >&2
if ! copy_work; then
  log "final copy failed"
  exit 1
fi
(
  cd "$out/klt" && find . -type f -printf '%s %p\n' | sort -k2
) > "$out/klt-files.txt" || exit 1
artifacts=(jpeg_codec_top.{gds,def,v} jpeg_codec_top_route.{spef,sdf})
# The digests a reproduction pass is compared on, taken where the files were
# written. A failure is logged here and fails the job below, after klt's own
# exit code and the loop that names an absent file.
digests=written
# `||`, not `if !`: bash does not invert a failed redirection of a subshell.
(cd "$out/klt" && sha256sum -- "${artifacts[@]}") > "$out/artifacts.sha256" 2>/dev/null || digests=failed
[[ $digests == written ]] || log "artifacts.sha256 is missing or incomplete"
if [[ -n $report ]]; then
  # A drifted comparison still routed: keep its fresh report and say what moved.
  if jq -e '.fresh | type == "object"' "$response" > /dev/null 2>&1; then
    jq '.fresh' "$response" > "$out/place-and-route.json" || exit 1
  fi
  check_status=$(jq -er '.status | strings' "$response" 2>/dev/null) || check_status=unreadable
  drifted=$(jq -er '.drift | arrays | length' "$response" 2>/dev/null) || drifted=unknown
  log "check: status $check_status, $drifted drifted field(s) against $report"
fi
[[ $rc == 0 ]] || exit "$rc"

if [[ -n $report ]] && ! jq -e '.mode == "rerun" and .status == "match" and .drift == []' \
    "$response" >/dev/null; then
  log "klt exited 0 without a matching rerun comparison"
  exit 1
fi
# klt exits 0 with `ok`, and with `ok_partial` when OpenROAD disclosed
# technology-LEF rules it does not apply. The job records which; whether they
# are the ones this flow accepts is flow/check-route.sh's question.
if ! jq -e '(.status == "ok" or .status == "ok_partial") and .stage_reached == "route"
    and .power.pdn == true' "$out/place-and-route.json" >/dev/null; then
  log "missing successful route response with power.pdn true"
  exit 1
fi
if [[ $(jq -r '.status' "$out/place-and-route.json") == ok_partial ]]; then
  log "status ok_partial: OpenROAD skipped technology-LEF rules:" \
    "$(jq -r '[.lef_rule_coverage | objects | .skipped_rules | arrays | .[] | objects
              | "\(.layer) \(.property)"] | join(", ")
             | if . == "" then "none listed" else . end' "$out/place-and-route.json")"
fi
for artifact in "${artifacts[@]}"; do
  if [[ ! -f $out/klt/$artifact || ! -s $out/klt/$artifact ]]; then
    log "missing or empty routed artifact: $artifact"
    exit 1
  fi
done
[[ $digests == written ]] || exit 1
