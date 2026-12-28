#!/usr/bin/env bash
# What the `repo-script` heavylong job runs for issue #31: the committed
# `flow/place-and-route.json` through `klt place-and-route --backend local` on
# the heavy image, exactly as the klt batch harness runs it, but under the
# heavylong profile's 28,800 s ceiling instead of heavy's 7,200 s.
#
# The source root is the tarball `flow/route-heavylong.sh` builds: the repo's
# own `flow/` layout for the request's inputs. The script runs from that root
# and writes everything under the declared output `build/pnr/`. While klt runs,
# a background loop copies klt's working directory (minus the `.odb`
# checkpoints) into `build/pnr/klt/` so the repo-script runner's periodic S3
# sync preserves stage scripts and OpenROAD logs even if the job is ended at
# its ceiling or the Spot instance is reclaimed.
set -uo pipefail

request=flow/place-and-route.json
work=flow/.klt/place-and-route
out=build/pnr
pdk=gf180mcuD

mkdir -p "$out" "$out/klt"

log() {
  printf '[route-job %s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$out/job.log"
}

# The harness exports PDK_ROOT for `--needs pdk:<variant>`; pdk.env checks that
# tree's open_pdks revision against the pin and refuses a different one before
# any route time is spent.
# shellcheck disable=SC1091
if ! . flow/pdk.env > "$out/pdk.env.txt" 2>&1; then
  log "refused: flow/pdk.env rejected the image's $PDK tree"
  cat "$out/pdk.env.txt" >&2
  exit 2
fi

copy_work() {
  [ -d "$work" ] || return 0
  (cd "$work" && tar --exclude='*.odb' -cf - .) | (cd "$out/klt" && tar -xf -)
}

{
  echo "klt: $(klt --version 2>&1)"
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
} > "$out/environment.txt" 2>&1

(
  while sleep 120; do
    copy_work
  done
) &
syncer=$!
trap 'kill "$syncer" 2>/dev/null' EXIT

log "start: klt place-and-route $request --pdk $pdk --backend local (request threads per $request)"
start=$(date +%s)
klt place-and-route "$request" --pdk "$pdk" --backend local --format json \
  > "$out/place-and-route.json" 2> "$out/place-and-route.stderr"
rc=$?
elapsed=$(( $(date +%s) - start ))
log "klt exit $rc after ${elapsed} s"
copy_work
(
  cd "$out/klt" && find . -type f -printf '%s %p\n' | sort -k2
) > "$out/klt-files.txt"
exit "$rc"
