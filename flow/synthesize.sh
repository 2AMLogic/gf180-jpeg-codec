#!/usr/bin/env bash
# Regenerate the committed gate-level netlist of jpeg_codec_top from the RTL
# (T1 item 1). Runs `klt synthesize synthesize.json`, which claims flow/netlist/
# as its run directory (it must not exist, so the old one is removed first),
# then makes the report and scripts repo-relative so nothing host-specific is
# committed. Yosys *.log files stay untracked (see .gitignore).
#
#   flow/synthesize.sh           regenerate flow/netlist/ and flow/netlist/report.json
#   flow/synthesize.sh --check   cheap freshness check: exit 0 iff the committed
#                                report still matches the RTL and library hashes
#                                (what manifests/attest/item1.inventory.json runs)
#
# klt version guard (issue #405): the regeneration runs only under the klt that
# produced the committed report -- provenance.klt_version in netlist/report.json
# is the pin (read from the working tree, or from HEAD when an earlier run timed
# out after `rm -rf netlist`); nothing is hardcoded here. A different klt build
# maps a different netlist from the same RTL (klt 0.10.14: 13,998 fewer tie
# cells), and the cheap --check passes under any klt because it only re-hashes
# its inputs, so without the guard a newer host klt would silently replace the
# baseline that bind-sram.sh and place-and-route read. Any other version, or a
# "$KLT" that does not answer --version, exits 2 BEFORE `rm -rf netlist`;
# --check only warns on stderr; KLT_ALLOW_VERSION_MISMATCH=1 lifts the refusal
# for a deliberate re-pin (a decision record and a manifests/ refresh, see
# flow/README.md).
#
# Needs klt, yosys, python3 and the pinned PDK (see pdk.env).
# Dispatch hosts: run with TMPDIR=/tmp (a deep ambient TMPDIR can stall this run until the watchdog fires, rc=124) -- see README.md "TMPDIR on dispatch hosts" (klayout-tools#6076).
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=pdk.env
. ./pdk.env

KLT="${KLT:-klt}"
# klt-watchdog.sh bounds every "$KLT" call below (issue #156): KLT_TIMEOUT
# seconds, default 900; on expiry it captures diagnostics, kills the run's
# process group and returns 124, which this script then exits with.
# shellcheck source=klt-watchdog.sh
. ./klt-watchdog.sh

REPORT=netlist/report.json

# The version "$KLT" prints for --version: the second word of its first line
# (`klt 0.9.2`), or nothing when the probe fails or prints nothing. Bounded
# like every other "$KLT" call: a cold klt takes seconds just to answer this.
klt_version() {
  local f rc=0 v
  f=$(mktemp) || return 1
  klt_bounded "$f" - "klt-watchdog-version-$$.diag.txt" "$KLT" --version || rc=$?
  v=$(awk 'NR == 1 { print $2; exit }' "$f" 2> /dev/null)
  rm -f "$f"
  if [ "$rc" -ne 0 ] || [ -z "$v" ]; then return 1; fi
  printf '%s\n' "$v"
}

# The pin: provenance.klt_version of the report JSON on stdin, or nothing when
# it cannot be read or carries none.
klt_pin() {
  python3 -I -c '
import json, sys
v = json.load(sys.stdin).get("provenance", {}).get("klt_version")
if not isinstance(v, str) or not v.strip():
    sys.exit(1)
print(v)'
}

# klt_guard <refuse|warn>: compare the klt on hand with the pin the report
# records: the working tree's, or the committed one at HEAD when a timed-out
# run has left netlist/ deleted (rm -rf runs first). A matching version is
# silent. refuse (the regeneration): any difference exits 2 with
# flow/netlist/ untouched, unless KLT_ALLOW_VERSION_MISMATCH=1 is set, which
# runs on with a notice. warn (--check): the difference is a stderr warning
# and nothing more, because --check does not write and still propagates klt's
# own exit status.
klt_guard() {
  local mode="$1" found pinned report pin_src="$REPORT"
  found=$(klt_version) || found=
  if [ -f "$REPORT" ]; then
    report=$(cat "$REPORT" 2> /dev/null) || report=
  else
    pin_src="$REPORT at HEAD"
    report=$(git show "HEAD:$(git rev-parse --show-prefix)$REPORT" 2> /dev/null) || report=
  fi
  pinned=$(printf '%s\n' "$report" | klt_pin) || pinned=
  if [ -z "$found" ]; then
    problem="'$KLT' did not report a version (--version failed or printed nothing); the committed report was made by klt '$pinned'"
  elif [ -z "$pinned" ]; then
    problem="$pin_src records no provenance.klt_version (unreadable, or no python3 to read it), so klt '$found' has no pin to check against"
  elif [ "$found" != "$pinned" ]; then
    problem="klt '$found' is not the klt '$pinned' that produced $pin_src"
  else
    return 0
  fi
  if [ "$mode" = warn ]; then
    echo "synthesize.sh: warning: $problem. --check only re-hashes its inputs and passes under any klt; a regeneration with this klt is refused (issue #405)" >&2
    return 0
  fi
  if [ "${KLT_ALLOW_VERSION_MISMATCH:-}" = 1 ]; then
    echo "synthesize.sh: KLT_ALLOW_VERSION_MISMATCH=1 set: $problem -- regenerating anyway; a re-pin needs a decision record and a manifests/ refresh" >&2
    return 0
  fi
  echo "synthesize.sh: $problem -- not regenerating netlist/ (issue #405)" >&2
  if [ -n "$pinned" ]; then
    echo "  A different klt build maps a different netlist; the committed baseline is left as it is." >&2
    echo "  Run the pinned release instead: pip install klayout-tools==$pinned" >&2
    echo "  or point KLT at a shim that execs: uvx --from klayout-tools==$pinned klt \"\$@\"  (flow/README.md, \"klt version guard\")" >&2
  fi
  echo "  Deliberate re-pin (needs a decision record and a manifests/ refresh): KLT_ALLOW_VERSION_MISMATCH=1 bash flow/synthesize.sh" >&2
  exit 2
}

if [ "${1:-}" = "--check" ]; then
  klt_guard warn
  rc=0
  # Bounded too (issue #156): --check also runs the synthesis engine, and
  # exec would replace this wrapper, leaving nothing to time it out. The
  # leading "-" arguments pass klt's stdout/stderr straight through, and
  # klt's own exit status is propagated unchanged.
  klt_bounded - - "klt-watchdog-check-$$.diag.txt" \
    "$KLT" synthesize synthesize.json --check "$REPORT" || rc=$?
  exit "$rc"
fi

klt_guard refuse
rm -rf netlist
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
# On expiry klt_bounded returns 124 and this script exits with it (set -e);
# on engine failure its status propagates the same way the direct call's did.
klt_bounded "$tmp" - "klt-watchdog-$$.diag.txt" \
  "$KLT" synthesize synthesize.json --format json
mv "$tmp" netlist/report.json
ROOT=$(git rev-parse --show-toplevel)
sed -i "s#$ROOT/#./#g; s#$HOME#~#g" netlist/*.ys netlist/*.json
echo "netlist in flow/netlist/jpeg_codec_top_synth.v"
