#!/usr/bin/env bash
# Derive the place-and-route netlist (issue #31, decision option a).
#
# The synthesized netlist instantiates the SRAM as `gf180_sram_256x32`; the
# published gf180-sram LEF master, GDS top cell and model are `sram_256x32`.
# klt 0.9.2 binds a netlist module to a LEF master by name only
# (2AMLogic/klayout-tools#9326), so P&R reads a derived copy in which that one
# instantiation is renamed. RTL, simulation model and the item 1 evidence
# (netlist/jpeg_codec_top_synth.v, report.json) are untouched; the vendored
# LEF/GDS are untouched.
#
# The whole derivation is one sed expression, replacing the module name only
# where it is the instantiated type (start of line, followed by an instance
# name): the script refuses unless exactly one such line exists.
#
#   flow/bind-sram.sh           write netlist-pnr/jpeg_codec_top_pnr.v
#   flow/bind-sram.sh --check   exit 0 iff the committed derived netlist equals
#                               a fresh derivation of netlist/jpeg_codec_top_synth.v
set -euo pipefail
cd "$(dirname "$0")"

SRC=netlist/jpeg_codec_top_synth.v
DST=netlist-pnr/jpeg_codec_top_pnr.v
FROM=gf180_sram_256x32
TO=sram_256x32

n=$(grep -cE "^[[:space:]]*${FROM}[[:space:]]+[^[:space:]]+[[:space:]]*\(" "$SRC" || true)
if [ "$n" != 1 ]; then
  echo "bind-sram.sh: expected exactly 1 ${FROM} instantiation in $SRC, found $n" >&2
  exit 2
fi

derive() {
  sed -E "s/^([[:space:]]*)${FROM}([[:space:]]+[^[:space:]]+[[:space:]]*\()/\1${TO}\2/" "$SRC"
}

if [ "${1:-}" = "--check" ]; then
  if [ ! -f "$DST" ]; then echo "bind-sram.sh --check: $DST missing" >&2; exit 1; fi
  if derive | cmp -s - "$DST"; then
    echo "bind-sram.sh --check: $DST is current"
  else
    echo "bind-sram.sh --check: $DST is stale; run flow/bind-sram.sh" >&2
    exit 1
  fi
  exit 0
fi

mkdir -p netlist-pnr
derive > "$DST"
echo "derived netlist in flow/$DST"
