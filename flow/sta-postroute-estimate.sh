#!/usr/bin/env bash
# Preliminary wire-aware STA of an archived routed jpeg_codec_top, at the five
# spec §10 library pairings (issue #432).
#
# The December 28 route (flow/records/20261228T100121Z-heavylong-route-bcc08f0)
# ended before SPEF, SDF or a response were collected, and its 15-corner sweep
# read the nominal SRAM Liberty at every view. This script rebuilds a physical
# database from the archived routed DEF and times it with estimated interconnect:
#
#   1. decompress the archived routed DEF into flow/.klt/ (gitignored);
#   2. derive a placement-only DEF by removing every `+ ROUTED` clause from the
#      NETS section (the archived DEF carries no GCell guides: DEF has no guide
#      section, and OpenROAD refuses `estimate_parasitics -global_routing`
#      without them -- EST-0005 -- while FastRoute skips nets that already carry
#      wires). COMPONENTS, PINS, ROWS, TRACKS, BLOCKAGES, VIAS and the SPECIALNETS
#      (PDN) sections are kept byte for byte;
#   3. per view, read the pinned 9-track Liberty and the §10-paired SRAM
#      Liberty (2.97 V in the ss views, 3.63 V in the ff views, 3.30 V in tt)
#      once each, read the three LEFs, read the derived DEF, drop the three
#      macro blockages exactly as the saved route script did before its own
#      `global_route`, run `global_route -signal Metal2-Metal5`, restore the
#      blockages, `set_wire_rc -layer Metal4` and `estimate_parasitics
#      -global_routing` -- the saved corner sweep's own sequence -- then the
#      20 ns clock with propagated clocks;
#   4. three OpenROAD sessions per view: `main` (wire-aware, sweep constraints),
#      `cellonly` (metal RC and via resistance set to 0, for matched data-path comparisons) and `io` (the main
#      session plus 2 ns input and output delays on the non-clock ports, the
#      convention of flow/sta-preroute.sh, which times the IO paths the sweep
#      leaves unconstrained).
#
# This is NOT signoff evidence and NOT T1 item 5 evidence (#34 owns that, with
# extracted SPEF). The interconnect is a global-route estimate re-derived on the
# archived placement, not the original guides (which did not survive) and not
# the archived detailed-route wires. Records are append-only: each run writes a
# new directory and never edits an old one.
#
#   flow/sta-postroute-estimate.sh                 run every view into a new record dir
#   flow/sta-postroute-estimate.sh --out DIR       write into DIR instead
#   flow/sta-postroute-estimate.sh --record DIR    archived record to analyse (default below)
#   flow/sta-postroute-estimate.sh --only tt_025C_3v30   run one view (repeatable)
#   flow/sta-postroute-estimate.sh --list-views    print the five pairings
#
# Needs openroad (the repository's Docker wrapper), python3 and the pinned PDK
# (see pdk.env). No placement, CTS, detailed route or klt post-merge flow runs.
# The OpenROAD sessions run sequentially, never fanned out, with two threads.
set -euo pipefail
cd "$(dirname "$0")" || exit 2
# shellcheck source=pdk.env
. ./pdk.env || exit 2

RECORD_ROOT="${RECORD_ROOT:-records/20261228T100121Z-heavylong-route-bcc08f0}"
KLT_DIR="$RECORD_ROOT/s00/files/build/pnr/klt"
SC_LIB_DIR="$PDK_ROOT/$PDK/libs.ref/gf180mcu_fd_sc_mcu9t5v0"
SRAM_LIB_DIR="macros/gf180-sram"
TECH_LEF="$SC_LIB_DIR/techlef/gf180mcu_fd_sc_mcu9t5v0__nom.tlef"
SC_LEF="$SC_LIB_DIR/lef/gf180mcu_fd_sc_mcu9t5v0.lef"
SRAM_LEF="$SRAM_LIB_DIR/sram_256x32.lef"
CLOCK_PERIOD=20.0
IO_DELAY=2.0
# view -> paired SRAM Liberty suffix (spec/codec.md §10 bracketing rule)
VIEWS=(
  "ss_125C_3v00:ss_125C_2v97"
  "ss_n40C_3v00:ss_n40C_2v97"
  "tt_025C_3v30:tt_025C_3v30"
  "ff_n40C_3v60:ff_n40C_3v63"
  "ff_125C_3v60:ff_125C_3v63"
)

REC=""
record_arg=""
list_views=""
ONLY=()
while [ $# -gt 0 ]; do
  case "$1" in
    --out|--record|--only)
      [ "$#" -ge 2 ] && [ -n "$2" ] || { echo "missing value for $1" >&2; exit 2; }
      case "$1" in
        --out) REC="$2" ;;
        --record) record_arg="$2" ;;
        --only) ONLY+=("$2") ;;
      esac
      shift 2 ;;
    --list-views) list_views=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
if [ -n "$record_arg" ]; then
  RECORD_ROOT="${record_arg%/}"
  KLT_DIR="$RECORD_ROOT/s00/files/build/pnr/klt"
fi

if [ -n "$list_views" ]; then
  printf '%s\n' "${VIEWS[@]}" | awk -F: '{ printf "%-14s gf180mcu_fd_sc_mcu9t5v0__%s.lib  +  sram_256x32__%s.lib\n", $1, $1, $2 }'
  exit 0
fi

archive_inputs=(
  "$KLT_DIR/jpeg_codec_top.def.gz" "$KLT_DIR/jpeg_codec_top.v.gz"
  "$KLT_DIR/pnr_jpeg_codec_top_route.tcl" "$KLT_DIR/pnr_jpeg_codec_top_route_corner_tt_025C_3v30.tcl"
  "$KLT_DIR/jpeg_codec_top_route_metrics.json"
)
for v in "${VIEWS[@]}"; do
  archive_inputs+=("$KLT_DIR/jpeg_codec_top_route_corner_${v%%:*}_metrics.json")
done
for f in "${archive_inputs[@]}" "$TECH_LEF" "$SC_LEF" "$SRAM_LEF"; do
  [ -f "$f" ] || { echo "missing input: $f" >&2; exit 2; }
done
command -v openroad >/dev/null || { echo "openroad not on PATH" >&2; exit 2; }
for v in "${VIEWS[@]}"; do
  std="${v%%:*}"; sram="${v##*:}"
  [ -f "$SC_LIB_DIR/lib/gf180mcu_fd_sc_mcu9t5v0__$std.lib" ] || { echo "missing $std Liberty" >&2; exit 2; }
  [ -f "$SRAM_LIB_DIR/sram_256x32__$sram.lib" ] || { echo "missing SRAM view $sram" >&2; exit 2; }
done

selected=()
for v in "${VIEWS[@]}"; do
  if [ ${#ONLY[@]} -gt 0 ]; then
    keep=""
    for want in "${ONLY[@]}"; do [ "$want" = "${v%%:*}" ] && keep=1; done
    [ -n "$keep" ] || continue
  fi
  selected+=("$v")
done
[ ${#selected[@]} -gt 0 ] || { echo "--only matched no view (see --list-views)" >&2; exit 2; }

ROOT=$(git rev-parse --show-toplevel)
if [ -z "$REC" ]; then
  REC="records/$(date -u +%Y%m%dT%H%M%SZ)-prelim-sta-$(git rev-parse --short HEAD)"
fi
mkdir -p -- "$(dirname -- "$REC")"
mkdir -- "$REC" || { echo "cannot reserve fresh record: $REC" >&2; exit 2; }
REC_ABS=$(realpath -- "$REC")
mkdir -p .klt
WORK=$(mktemp -d .klt/sta-postroute-estimate.XXXXXXXX)
WORK_ABS=$(realpath -- "$WORK")
trap 'rm -rf -- "$WORK"' EXIT
mkdir "$WORK/tcl"

# ---------------------------------------------------------------- inputs
{
  echo "klt:      (not used; archived record $RECORD_ROOT)"
  echo "openroad: $(openroad -version 2>&1 | head -1)"
  echo "image:    $(sed -n 's/^#   \(openroad\/orfs@sha256:[0-9a-f]*\)$/\1/p' "$(command -v openroad)" | head -1)"
  echo "pdk:      $PDK, open_pdks $OPEN_PDKS_REV (ciel $CIEL_VERSION)"
  echo "git:      $(git rev-parse HEAD)"
  echo "clock:    ${CLOCK_PERIOD} ns on clk, propagated; no I/O delays in the main and cellonly sessions"
  echo
  echo "# inputs (sha256)"
  sha256sum -- "${archive_inputs[@]}" "$TECH_LEF" "$SC_LEF" "$SRAM_LEF"
  for v in "${VIEWS[@]}"; do
    std="${v%%:*}"; sram="${v##*:}"
    echo "$(sha256sum "$SC_LIB_DIR/lib/gf180mcu_fd_sc_mcu9t5v0__$std.lib" | cut -d' ' -f1)  $SC_LIB_DIR/lib/gf180mcu_fd_sc_mcu9t5v0__$std.lib"
    echo "$(sha256sum "$SRAM_LIB_DIR/sram_256x32__$sram.lib" | cut -d' ' -f1)  $SRAM_LIB_DIR/sram_256x32__$sram.lib"
  done
  echo
  echo "# openroad as reported by its own -version, per session, in <view>/<session>.log"
} > "$REC/versions.txt"

echo "=== restoring the archived DEF"
gzip -dc "$KLT_DIR/jpeg_codec_top.def.gz" > "$WORK/jpeg_codec_top.def" || exit 2
(cd "$WORK" && sha256sum jpeg_codec_top.def) > "$REC/inputs.def.sha256"

echo "=== deriving the placement-only DEF (stripping + ROUTED from NETS)"
python3 -I - "$WORK/jpeg_codec_top.def" "$WORK/jpeg_codec_top_unrouted.def" > "$REC/inputs.unrouted.txt" <<'PY' || exit 2
import sys
src, dst = sys.argv[1], sys.argv[2]
in_nets = skip = False
prev = None
routed = kept_nets = 0
with open(src) as f, open(dst, 'w') as out:
    for line in f:
        if not in_nets:
            if line.startswith('NETS '):
                in_nets = True
            if prev is not None:
                out.write(prev)
            prev = line
            continue
        if line.startswith('END NETS'):
            if prev is not None:
                out.write(prev)
            prev = None
            out.write(line)
            in_nets = False
            continue
        if skip:
            if line.rstrip().endswith(';'):
                skip = False
            continue
        s = line.lstrip()
        if s.startswith('+ ROUTED '):
            routed += 1
            if not line.rstrip().endswith(';'):
                skip = True
            if prev is not None:
                if not prev.rstrip().endswith(';'):
                    prev = prev.rstrip() + ' ;\n'
                out.write(prev)
                prev = None
            continue
        if s.startswith('- '):
            kept_nets += 1
        if prev is not None:
            out.write(prev)
        prev = line
    if prev is not None:
        out.write(prev)
print('nets kept: %d' % kept_nets)
print('+ ROUTED clauses removed from NETS: %d' % routed)
PY
(cd "$WORK" && sha256sum jpeg_codec_top_unrouted.def) >> "$REC/inputs.unrouted.txt"

# ---------------------------------------------------------------- Tcl
# Tcl paths must be visible to the OpenROAD process or its wrapper.
common_head() {  # common_head <std view> <sram suffix>
  cat <<EOF
set_thread_count 2
read_liberty {$SC_LIB_DIR/lib/gf180mcu_fd_sc_mcu9t5v0__$1.lib}
read_liberty {$ROOT/flow/$SRAM_LIB_DIR/sram_256x32__$2.lib}
read_lef {$TECH_LEF}
read_lef {$SC_LEF}
read_lef {$ROOT/flow/$SRAM_LEF}
read_def {$WORK_ABS/jpeg_codec_top_unrouted.def}
set klt_block [ord::get_db_block]
# Match the three archive macro halos by rectangle before removing them.
set klt_halos {}
foreach rect {{15.16 35.32 701.69 656.945} {705.08 35.32 1391.61 656.945} {1395.0 35.32 2081.53 656.945}} {
  lappend klt_halos [lmap v \$rect {\$klt_block micronsToDbu \$v}]
}
set klt_dropped {}
foreach klt_blk [\$klt_block getBlockages] {
  if {[odb::dbBlockage_isSoft \$klt_blk]} continue
  if {[odb::dbBlockage_getMaxDensity \$klt_blk] != 0} continue
  if {[odb::dbBlockage_getInstance \$klt_blk] ne "NULL"} continue
  set bbox [odb::dbBlockage_getBBox \$klt_blk]
  set rect [list [\$bbox xMin] [\$bbox yMin] [\$bbox xMax] [\$bbox yMax]]
  if {\$rect ni \$klt_halos} continue
  lappend klt_dropped \$rect
  odb::dbBlockage_destroy \$klt_blk
}
puts "KLT_BLOCKAGES_DROPPED_BEFORE_GR [llength \$klt_dropped]"
set_cmd_units -time ns -capacitance pF
create_clock -name clk -period $CLOCK_PERIOD [get_ports clk]
set_propagated_clock [all_clocks]
set_routing_layers -signal Metal2-Metal5
global_route -verbose
foreach rect \$klt_dropped { odb::dbBlockage_create \$klt_block {*}\$rect }
EOF
}

# Reports shared by every session: metrics, path lists and coverage.
common_reports() {
  local o="$1"
  cat <<EOF
set klt_out {$o}
utl::metric_integer timing__unclocked__registers [expr {[llength [all_registers]] - [llength [all_registers -clock [all_clocks]]]}]
report_worst_slack_metric -setup
report_worst_slack_metric -hold
report_tns_metric -setup
report_tns_metric -hold
report_clock_skew_metric -setup
catch {report_fmax_metric}
report_check_types -max_delay -violators -format end -digits 4 > [file join \$klt_out ct_setup_end.txt]
report_check_types -min_delay -violators -format end -digits 4 > [file join \$klt_out ct_hold_end.txt]
report_checks -path_delay max -slack_max 0 -endpoint_path_count 1 -group_path_count 1000000 -sort_by_slack -format summary -digits 4 > [file join \$klt_out viol_setup_summary.txt]
report_checks -path_delay max -slack_max 0 -endpoint_path_count 1 -group_path_count 1000000 -sort_by_slack -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 > [file join \$klt_out viol_setup_full.rpt]
report_checks -path_delay min -slack_max 0 -endpoint_path_count 1 -group_path_count 1000000 -sort_by_slack -format summary -digits 4 > [file join \$klt_out viol_hold_summary.txt]
report_checks -path_delay min -slack_max 0 -endpoint_path_count 1 -group_path_count 1000000 -sort_by_slack -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 > [file join \$klt_out viol_hold_full.rpt]
report_checks -path_delay max -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out worst_setup_full.rpt]
report_checks -path_delay min -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out worst_hold_full.rpt]
check_setup -verbose > [file join \$klt_out check_setup.txt]
report_checks -unconstrained -format summary -endpoint_path_count 1 -group_path_count 1000000 -digits 4 > [file join \$klt_out unconstrained_summary.txt]
report_check_types -min_pulse_width -violators -format end -digits 4 > [file join \$klt_out ct_min_pulse_width.txt]
report_check_types -max_slew -violators -format end -digits 4 > [file join \$klt_out ct_max_slew.txt]
report_check_types -max_capacitance -violators -format end -digits 4 > [file join \$klt_out ct_max_capacitance.txt]
puts "===KLT_SRAM_COVERAGE_BEGIN==="
foreach klt_i {0 1 2} {
  foreach klt_p {A* D* WEN* CEN GWEN} {
    set klt_q [find_timing_paths -to [get_pins u_m\$klt_i/u_macro/\$klt_p] -path_delay max -group_path_count 100000 -endpoint_path_count 1]
    set klt_sl "none"
    if {[llength \$klt_q]} { set klt_sl [format %.4f [expr {1e9 * [[lindex \$klt_q 0] slack]}]] }
    set klt_qh [find_timing_paths -to [get_pins u_m\$klt_i/u_macro/\$klt_p] -path_delay min -group_path_count 100000 -endpoint_path_count 1]
    set klt_slh "none"
    if {[llength \$klt_qh]} { set klt_slh [format %.4f [expr {1e9 * [[lindex \$klt_qh 0] slack]}]] }
    puts "KLT_INTO m\$klt_i \$klt_p setup_endpoints=[llength \$klt_q] worst_setup_slack=\$klt_sl hold_endpoints=[llength \$klt_qh] worst_hold_slack=\$klt_slh"
  }
  foreach klt_mm {max:setup min:hold} {
    lassign [split \$klt_mm :] klt_pd klt_lbl
    set klt_q [find_timing_paths -from [get_pins u_m\$klt_i/u_macro/CLK] -path_delay \$klt_pd -sort_by_slack -group_path_count 100000 -endpoint_path_count 1]
    set klt_sl "none"
    if {[llength \$klt_q]} { set klt_sl [format %.4f [expr {1e9 * [[lindex \$klt_q 0] slack]}]] }
    puts "KLT_OUT m\$klt_i CLK \$klt_lbl endpoints=[llength \$klt_q] worst_slack=\$klt_sl"
  }
  foreach klt_j {0 1 2} {
    set klt_q [find_timing_paths -from [get_pins u_m\$klt_i/u_macro/Q*] -to [get_pins u_m\$klt_j/u_macro/*] -path_delay max -group_path_count 100000 -endpoint_path_count 1]
    puts "KLT_SRAM_TO_SRAM m\$klt_i->m\$klt_j endpoints=[llength \$klt_q]"
  }
}
puts "===KLT_SRAM_COVERAGE_END==="
puts "===KLT_SRAM_NETS_BEGIN==="
foreach klt_i {0 1 2} {
  foreach klt_p {A[0] D[0] WEN[0] WEN[31] CEN GWEN CLK Q[0]} {
    set klt_it [\$klt_block findITerm u_m\$klt_i/u_macro/\$klt_p]
    if {\$klt_it eq "NULL"} { puts "KLT_SRAM_NET m\$klt_i \$klt_p NOTFOUND"; continue }
    set klt_n [\$klt_it getNet]
    if {\$klt_n eq "NULL"} { puts "KLT_SRAM_NET m\$klt_i \$klt_p UNCONNECTED"; continue }
    set klt_drv {}
    foreach klt_t [\$klt_n getITerms] {
      if {[\$klt_t getIoType] eq "OUTPUT"} { lappend klt_drv "[[\$klt_t getInst] getName]/[[\$klt_t getMTerm] getName]" }
    }
    foreach klt_b [\$klt_n getBTerms] { lappend klt_drv "port:[\$klt_b getName]" }
    puts "KLT_SRAM_NET m\$klt_i \$klt_p net=[\$klt_n getName] terms=[llength [\$klt_n getITerms]] drivers=\$klt_drv"
  }
}
puts "===KLT_SRAM_NETS_END==="
puts "===KLT_WEN_DRIVERS_BEGIN==="
set klt_wen_drv {}
foreach klt_i {0 1 2} {
  for {set klt_k 0} {\$klt_k < 32} {incr klt_k} {
    set klt_it [\$klt_block findITerm u_m\$klt_i/u_macro/WEN\[\$klt_k\]]
    if {\$klt_it eq "NULL"} { lappend klt_wen_drv "m\$klt_i/WEN\[\$klt_k\]:NOTFOUND"; continue }
    set klt_n [\$klt_it getNet]
    set klt_d {}
    foreach klt_t [\$klt_n getITerms] {
      if {[\$klt_t getIoType] eq "OUTPUT"} { lappend klt_d "[[\$klt_t getInst] getName]([[[\$klt_t getInst] getMaster] getName])" }
    }
    foreach klt_b [\$klt_n getBTerms] { lappend klt_d "port:[\$klt_b getName]" }
    lappend klt_wen_drv "m\$klt_i/WEN\[\$klt_k\]=[\$klt_n getName]:[join \$klt_d ,]"
  }
}
puts "KLT_WEN_DRIVERS [llength \$klt_wen_drv]"
foreach klt_l \$klt_wen_drv { puts "KLT_WEN_DRIVER \$klt_l" }
puts "===KLT_WEN_DRIVERS_END==="
puts "===KLT_UNDRIVEN_BEGIN==="
set klt_d [\$klt_block findITerm u_tl/_4206_/D]
if {\$klt_d eq "NULL"} { puts "KLT_UNDRIVEN u_tl/_4206_/D NOTFOUND" } else {
  set klt_n [\$klt_d getNet]
  set klt_drv {}
  foreach klt_t [\$klt_n getITerms] { if {[\$klt_t getIoType] eq "OUTPUT"} { lappend klt_drv "[[\$klt_t getInst] getName]([[[\$klt_t getInst] getMaster] getName])" } }
  foreach klt_b [\$klt_n getBTerms] { lappend klt_drv "port:[\$klt_b getName]" }
  puts "KLT_UNDRIVEN u_tl/_4206_/D net=[\$klt_n getName] terms=[llength [\$klt_n getITerms]] drivers=[join \$klt_drv ,]"
}
puts "===KLT_UNDRIVEN_END==="
EOF
}

sram_reports() {
  cat <<EOF
foreach klt_i {0 1 2} {
  report_checks -from [get_pins u_m\$klt_i/u_macro/CLK] -path_delay max -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out sram_m\${klt_i}_clk_to_q_setup.rpt]
  report_checks -from [get_pins u_m\$klt_i/u_macro/CLK] -path_delay min -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out sram_m\${klt_i}_clk_to_q_hold.rpt]
  report_checks -to [get_pins u_m\$klt_i/u_macro/D*] -path_delay max -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out sram_m\${klt_i}_into_D_setup.rpt]
  report_checks -to [get_pins u_m\$klt_i/u_macro/D*] -path_delay min -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out sram_m\${klt_i}_into_D_hold.rpt]
  report_checks -to [get_pins u_m\$klt_i/u_macro/A*] -path_delay max -format full -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 -endpoint_path_count 1 -group_path_count 1 > [file join \$klt_out sram_m\${klt_i}_into_A_setup.rpt]
}
EOF
}

run_session() {
  local out="$1" name="$2" tcl="$WORK_ABS/tcl/connectivity.tcl"
  [ "$name" = connectivity ] || tcl="$WORK_ABS/tcl/$std.$name.tcl"
  local driver="$WORK/tcl/driver.tcl"
  cat > "$driver" <<EOF
if {[catch {source {$tcl}} result options]} {
  puts stderr [dict get \$options -errorinfo]
  exit 1
}
puts KLT_SESSION_COMPLETE
EOF
  if ! openroad -exit -no_init -metrics "$out/$name.metrics.json" "$driver" > "$out/$name.log" 2>&1 ||
     ! grep -Fxq KLT_SESSION_COMPLETE "$out/$name.log" ||
     grep -q '^\[ERROR' "$out/$name.log"; then
    echo "OpenROAD $std/$name failed; see $out/$name.log" >&2
    tail -n 15 "$out/$name.log" >&2
    return 1
  fi
}

for v in "${selected[@]}"; do
  std="${v%%:*}"; sram="${v##*:}"
  out="$REC_ABS/$std"
  mkdir -p "$out"/{main,cellonly,io}
  echo "=== $std + sram_256x32__$sram"

  {
    common_head "$std" "$sram"
    echo 'set_wire_rc -layer Metal4'
    echo 'estimate_parasitics -global_routing'
    common_reports "$out/main"
    sram_reports
    echo "source {$ROOT/flow/sta-postroute-annotation.tcl}"
    echo "source {$ROOT/flow/sta-postroute-groups.tcl}"
  } > "$WORK/tcl/$std.main.tcl"
  run_session "$out" main

  {
    common_head "$std" "$sram"
    echo 'foreach layer {Metal1 Metal2 Metal3 Metal4 Metal5} { set_layer_rc -layer $layer -capacitance 0 -resistance 0 }'
    echo 'foreach via {Via1 Via2 Via3 Via4} { set_layer_rc -via $via -resistance 0 }'
    echo 'estimate_parasitics -global_routing'
    common_reports "$out/cellonly"
    python3 -I sta-postroute-estimate.py cell-queries "$out/main"
  } > "$WORK/tcl/$std.cellonly.tcl"
  run_session "$out" cellonly

  {
    common_head "$std" "$sram"
    echo 'set_wire_rc -layer Metal4'
    echo 'estimate_parasitics -global_routing'
    echo 'set klt_inputs [all_inputs -no_clocks]'
    echo 'set klt_outputs [all_outputs]'
    echo "set_input_delay $IO_DELAY -clock clk \$klt_inputs"
    echo "set_output_delay $IO_DELAY -clock clk \$klt_outputs"
    echo 'puts "KLT_IO_INPUTS [join [lsort [lmap port $klt_inputs {get_full_name $port}]] { }]"'
    echo 'puts "KLT_IO_OUTPUTS [join [lsort [lmap port $klt_outputs {get_full_name $port}]] { }]"'
    common_reports "$out/io"
    echo "source {$ROOT/flow/sta-postroute-groups.tcl}"
  } > "$WORK/tcl/$std.io.tcl"
  run_session "$out" io

  for f in "$out"/*/viol_*_full.rpt "$out"/*/unconstrained_summary.txt "$out"/main/launch_*.rpt "$out"/io/launch_*.rpt "$out"/main/parasitic_annotation.rpt; do
    gzip -9 -n "$f"
  done
done

# Classify the unannotated drivers from the database (no Liberty or route needed).
{
  echo "set klt_lefs [list {$TECH_LEF} {$SC_LEF} {$ROOT/flow/$SRAM_LEF}]"
  echo "set klt_def {$WORK_ABS/jpeg_codec_top_unrouted.def}"
  printf 'set klt_dirs [list'
  for v in "${selected[@]}"; do printf ' {%s}' "$REC_ABS/${v%%:*}/main"; done
  echo ']'
  echo "source {$ROOT/flow/sta-postroute-connectivity.tcl}"
} > "$WORK/tcl/connectivity.tcl"
std=all
run_session "$REC_ABS" connectivity

python3 -I sta-postroute-estimate.py summarize --archive "$RECORD_ROOT" "$REC_ABS" "${selected[@]%%:*}"

# Normalize paths in the evidence for this run only.
find "$REC_ABS" -type f \( -name '*.log' -o -name '*.txt' -o -name '*.rpt' -o -name '*.json' -o -name '*.md' \) \
  -exec sed -i "s#$WORK_ABS/#<scratch>/#g; s#$ROOT/#./#g; s#$HOME#~#g" {} +
echo "records in $REC_ABS"
