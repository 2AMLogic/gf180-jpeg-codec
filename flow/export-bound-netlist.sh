#!/usr/bin/env bash
# Write the P&R netlist for a Git revision to stdout, using that revision's binder.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# != 1 ]]; then
  echo "usage: flow/export-bound-netlist.sh REVISION" >&2
  exit 2
fi
commit=$(git rev-parse --verify --end-of-options "$1^{commit}")
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT

git archive "$commit" -- bind-sram.sh netlist/jpeg_codec_top_synth.v | tar -x -C "$stage"
bash "$stage/bind-sram.sh" > /dev/null
cat "$stage/netlist-pnr/jpeg_codec_top_pnr.v"
