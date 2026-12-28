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
set -uo pipefail

request=flow/place-and-route.json
work=flow/.klt/place-and-route
out=build/pnr
pdk=gf180mcuD
copy_interval=${ROUTE_COPY_INTERVAL_S:-120}

mkdir -p "$out/klt" || exit 1
seen=$(mktemp)
trap 'rm -f -- "$seen"' EXIT

log() {
  printf '[route-job %s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$out/job.log"
}

pin=$(cat flow/route-klt.version 2>/dev/null || true)
if [[ ! $pin =~ ^[0-9][0-9A-Za-z.]*$ ]]; then
  log "refused: missing or invalid klt pin in flow/route-klt.version"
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
  free -g | head -n 2
  echo "== klt pdk find --pdk $pdk"
  klt pdk find --pdk "$pdk" 2>&1
  echo "== SOURCES"
  cat "$PDK_ROOT/$pdk/SOURCES" 2>&1
  echo "== /etc/eda-batch-image.json"
  cat /etc/eda-batch-image.json 2>&1
  echo "== request sha256"
  sha256sum "$request" flow/netlist-pnr/jpeg_codec_top_pnr.v flow/macros/gf180-sram/*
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

log "start: klt place-and-route $request --pdk $pdk --backend local (request threads per $request)"
start=$(date +%s)
klt place-and-route "$request" --pdk "$pdk" --backend local --format json \
  > "$out/place-and-route.json" 2> "$out/place-and-route.stderr"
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
[[ $rc == 0 ]] || exit "$rc"

if ! jq -e '.status == "ok" and .stage_reached == "route" and .power.pdn == true' \
    "$out/place-and-route.json" >/dev/null; then
  log "missing successful route response with power.pdn true"
  exit 1
fi
for artifact in jpeg_codec_top.{gds,def,v} jpeg_codec_top_route.{spef,sdf}; do
  if [[ ! -f $out/klt/$artifact || ! -s $out/klt/$artifact ]]; then
    log "missing or empty routed artifact: $artifact"
    exit 1
  fi
done
