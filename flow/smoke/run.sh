#!/usr/bin/env bash
# Cold-start smoke flow: synthesize -> place-and-route -> drc -> extract -> lvs -> sta
# on the pinned PDK, with one report per stage under records/<timestamp>-<sha>/.
# A failing stage is recorded as it ran and the script carries on; it exits
# non-zero if any stage failed. Nothing here is evidence about the codec.
#
#   flow/smoke/run.sh        (from anywhere; needs klt, yosys, openroad, klayout)
set -uo pipefail
cd "$(dirname "$0")" || exit 1
# shellcheck source=../pdk.env
. ../pdk.env || exit 2

KLT="${KLT:-klt}"
# klt-watchdog.sh bounds every stage (issue #156) -- all six are "$KLT" calls
# funnelled through stage(). A stage that exceeds KLT_TIMEOUT (default 900 s)
# is recorded with rc=124 and the flow carries on, matching this script's
# record-failures-and-continue contract.
# shellcheck source=../klt-watchdog.sh
. ../klt-watchdog.sh
TOP=smoke_counter
LIB=gf180mcu_fd_sc_mcu9t5v0
SHA=$(git rev-parse --short HEAD) || exit 1
REC="records/$(date -u +%Y%m%dT%H%M%SZ)-$SHA"
mkdir -p records .klt || exit 1
# Reserve a new record even when two runs start in the same second.
if ! mkdir "$REC" 2>/dev/null; then
  REC=$(mktemp -d "$REC-XXXXXX") || exit 1
fi
WORK=".klt/${REC##*/}"
mkdir "$WORK" || exit 1
cp "$TOP.v" synthesize.json place-and-route.json lvs.json sta.json "$WORK/" || exit 1
rc=0

stage() {  # stage <name> <command...>; the JSON report is stdout, stderr kept beside it
  local name="$1" s=0
  shift
  echo "=== $name"
  klt_bounded "$REC/$name.json" "$REC/$name.stderr" "$REC/$name.watchdog.diag.txt" \
    "$@" || s=$?
  if [ "$s" -ne 0 ]; then
    echo "--- $name FAILED (rc=$s)" >&2
    rc=1
  fi
}

stage synthesize "$KLT" synthesize "$WORK/synthesize.json" --format json
stage place-and-route "$KLT" place-and-route "$WORK/place-and-route.json" --format json
GDS="$WORK/.klt/place-and-route/$TOP.gds"
stage drc "$KLT" drc "$GDS" --deck gf180mcu --top "$TOP" --format json
stage extract "$KLT" extract "$GDS" --deck gf180mcu --abstract-cells "${LIB}__*" \
  --def-net-names -o "$WORK/$TOP.gate.spice" --format json
stage lvs "$KLT" lvs "$WORK/lvs.json" --format json
stage sta "$KLT" sta "$WORK/sta.json" --format json

{
  echo "klt:      $("$KLT" --version)"
  echo "yosys:    $(yosys -V)"
  echo "openroad: $(openroad -version 2>&1 | head -1)"
  echo "pdk:      $PDK, open_pdks $OPEN_PDKS_REV (ciel $CIEL_VERSION)"
  echo "git:      $(git rev-parse HEAD)"
} > "$REC/versions.txt"

# Reports carry absolute host paths; make them repo-relative before they are committed.
# The per-record watchdog diags only exist after an expiry, but a timed-out
# run must not commit host paths or fd tables either.
ROOT=$(git rev-parse --show-toplevel)
sed -i "s#$ROOT/#./#g; s#$HOME#~#g" "$REC"/*.json "$REC"/*.stderr
for f in "$REC"/*.watchdog.diag.txt; do
  [ -e "$f" ] && sed -i "s#$ROOT/#./#g; s#$HOME#~#g" "$f"
done
echo "records in flow/smoke/$REC"
exit $rc
