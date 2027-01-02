read_db /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/.klt/place-and-route/jpeg_codec_top_floorplan.odb
read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
# Free routing tracks in each macro pin gap (issue #10486). Called after the
# floorplan checkpoint is written: klt_macro_gap_grid empties the design.

# How many of one macro edge's pins the netlist wires. Read before
# klt_macro_gap_grid deletes the nets.
proc klt_macro_gap_wired {index edge instance pins} {
  set inst [[ord::get_db_block] findInst $instance]
  if {$inst eq "NULL"} { error "macro instance $instance is not in the design" }
  set wired 0
  foreach pin $pins {
    set iterm [$inst findITerm $pin]
    if {$iterm eq "NULL"} continue
    set net [$iterm getNet]
    if {$net ne "NULL" && ![$net isSpecial]} { incr wired }
  }
  puts "KLT_MACRO_GAP_WIRED $index $edge $wired"
}

proc klt_macro_gap_grid {} {
  set block [ord::get_db_block]
  # FastRoute needs every pin of a routed net placed, and it charges an
  # unplaced instance's shapes to the GCell at the origin. Only the fixed
  # geometry (macros, power grid, tap cells) decides a gap's capacity.
  foreach net [$block getNets] {
    if {![$net isSpecial]} { odb::dbNet_destroy $net }
  }
  foreach inst [$block getInsts] {
    if {![$inst isPlaced]} { odb::dbInst_destroy $inst }
  }
  # An empty incremental bracket builds FastRoute's adjusted capacity grid
  # without assigning any wire. OpenDB stores the lost tracks as usage.
  global_route -start_incremental
  global_route -end_incremental
}

proc klt_macro_gap_index {lines coordinate} {
  set index 0
  set count [llength $lines]
  while {$index + 1 < $count && [lindex $lines [expr {$index + 1}]] <= $coordinate} {
    incr index
  }
  return $index
}

# One gap: the GCells lying wholly between `low` and `high` (um, or `die` for
# the die boundary on that side), and the free tracks they offer on the
# signal layers running along the gap, at the cross-section between
# `span_low` and `span_high` that offers the fewest.
proc klt_macro_gap_tracks {index horizontal low high span_low span_high} {
  set block [ord::get_db_block]
  set dbu [$block getDbUnitsPerMicron]
  set die [$block getDieArea]
  set grid [$block getGCellGrid]
  if {$horizontal} {
    set across [$grid getGridY]
    set along [$grid getGridX]
    set bounds [list [$die yMin] [$die yMax]]
    set direction HORIZONTAL
  } else {
    set across [$grid getGridX]
    set along [$grid getGridY]
    set bounds [list [$die xMin] [$die xMax]]
    set direction VERTICAL
  }
  set low [expr {$low eq "die" ? [lindex $bounds 0] : round($low * $dbu)}]
  set high [expr {$high eq "die" ? [lindex $bounds 1] : round($high * $dbu)}]
  set cells {}
  set count [llength $across]
  for {set cell 0} {$cell < $count} {incr cell} {
    set next [expr {$cell + 1 < $count ? [lindex $across [expr {$cell + 1}]] : [lindex $bounds 1]}]
    if {[lindex $across $cell] >= $low && $next <= $high} { lappend cells $cell }
  }
  set layers {}
  foreach layer [[ord::get_db_tech] getLayers] {
    set level [$layer getRoutingLevel]
    if {$level >= [$block getMinRoutingLayer] && $level <= [$block getMaxRoutingLayer]
        && $level > 0 && [$layer getDirection] eq $direction} {
      lappend layers $layer
    }
  }
  set first [klt_macro_gap_index $along [expr {round($span_low * $dbu)}]]
  set last [klt_macro_gap_index $along [expr {round($span_high * $dbu)}]]
  set fewest ""
  for {set step $first} {$step <= $last} {incr step} {
    set total 0
    set by_layer {}
    foreach layer $layers {
      set free 0
      foreach cell $cells {
        lassign [expr {$horizontal ? [list $step $cell] : [list $cell $step]}] x y
        set tracks [expr {int([$grid getCapacity $layer $x $y] - [$grid getUsage $layer $x $y])}]
        if {$tracks > 0} { incr free $tracks }
      }
      incr total $free
      lappend by_layer "[$layer getName]=$free"
    }
    if {$fewest eq "" || $total < $fewest} {
      set fewest $total
      set fewest_by_layer $by_layer
    }
  }
  set extent "[expr {double($low) / $dbu}] [expr {double($high) / $dbu}]"
  puts "KLT_MACRO_GAP $index $extent [llength $cells] $fewest $fewest_by_layer"
}
if {[catch {
set_routing_layers -signal Metal2-Metal5
klt_macro_gap_wired 0 0 u_m0/u_macro [list A\[0\] A\[1\] A\[2\] A\[3\] A\[4\] A\[5\] A\[6\] A\[7\] CEN CLK D\[0\] D\[10\] D\[11\] D\[12\] D\[13\] D\[14\] D\[15\] D\[16\] D\[17\] D\[18\] D\[19\] D\[1\] D\[20\] D\[21\] D\[22\] D\[23\] D\[24\] D\[25\] D\[26\] D\[27\] D\[28\] D\[29\] D\[2\] D\[30\] D\[31\] D\[3\] D\[4\] D\[5\] D\[6\] D\[7\] D\[8\] D\[9\] GWEN Q\[0\] Q\[10\] Q\[11\] Q\[12\] Q\[13\] Q\[14\] Q\[15\] Q\[16\] Q\[17\] Q\[18\] Q\[19\] Q\[1\] Q\[20\] Q\[21\] Q\[22\] Q\[23\] Q\[24\] Q\[25\] Q\[26\] Q\[27\] Q\[28\] Q\[29\] Q\[2\] Q\[30\] Q\[31\] Q\[3\] Q\[4\] Q\[5\] Q\[6\] Q\[7\] Q\[8\] Q\[9\] WEN\[0\] WEN\[10\] WEN\[11\] WEN\[12\] WEN\[13\] WEN\[14\] WEN\[15\] WEN\[16\] WEN\[17\] WEN\[18\] WEN\[19\] WEN\[1\] WEN\[20\] WEN\[21\] WEN\[22\] WEN\[23\] WEN\[24\] WEN\[25\] WEN\[26\] WEN\[27\] WEN\[28\] WEN\[29\] WEN\[2\] WEN\[30\] WEN\[31\] WEN\[3\] WEN\[4\] WEN\[5\] WEN\[6\] WEN\[7\] WEN\[8\] WEN\[9\]]
klt_macro_gap_wired 1 0 u_m1/u_macro [list A\[0\] A\[1\] A\[2\] A\[3\] A\[4\] A\[5\] A\[6\] A\[7\] CEN CLK D\[0\] D\[10\] D\[11\] D\[12\] D\[13\] D\[14\] D\[15\] D\[16\] D\[17\] D\[18\] D\[19\] D\[1\] D\[20\] D\[21\] D\[22\] D\[23\] D\[24\] D\[25\] D\[26\] D\[27\] D\[28\] D\[29\] D\[2\] D\[30\] D\[31\] D\[3\] D\[4\] D\[5\] D\[6\] D\[7\] D\[8\] D\[9\] GWEN Q\[0\] Q\[10\] Q\[11\] Q\[12\] Q\[13\] Q\[14\] Q\[15\] Q\[16\] Q\[17\] Q\[18\] Q\[19\] Q\[1\] Q\[20\] Q\[21\] Q\[22\] Q\[23\] Q\[24\] Q\[25\] Q\[26\] Q\[27\] Q\[28\] Q\[29\] Q\[2\] Q\[30\] Q\[31\] Q\[3\] Q\[4\] Q\[5\] Q\[6\] Q\[7\] Q\[8\] Q\[9\] WEN\[0\] WEN\[10\] WEN\[11\] WEN\[12\] WEN\[13\] WEN\[14\] WEN\[15\] WEN\[16\] WEN\[17\] WEN\[18\] WEN\[19\] WEN\[1\] WEN\[20\] WEN\[21\] WEN\[22\] WEN\[23\] WEN\[24\] WEN\[25\] WEN\[26\] WEN\[27\] WEN\[28\] WEN\[29\] WEN\[2\] WEN\[30\] WEN\[31\] WEN\[3\] WEN\[4\] WEN\[5\] WEN\[6\] WEN\[7\] WEN\[8\] WEN\[9\]]
klt_macro_gap_wired 2 0 u_m2/u_macro [list A\[0\] A\[1\] A\[2\] A\[3\] A\[4\] A\[5\] A\[6\] A\[7\] CEN CLK D\[0\] D\[10\] D\[11\] D\[12\] D\[13\] D\[14\] D\[15\] D\[16\] D\[17\] D\[18\] D\[19\] D\[1\] D\[20\] D\[21\] D\[22\] D\[23\] D\[24\] D\[25\] D\[26\] D\[27\] D\[28\] D\[29\] D\[2\] D\[30\] D\[31\] D\[3\] D\[4\] D\[5\] D\[6\] D\[7\] D\[8\] D\[9\] GWEN Q\[0\] Q\[10\] Q\[11\] Q\[12\] Q\[13\] Q\[14\] Q\[15\] Q\[16\] Q\[17\] Q\[18\] Q\[19\] Q\[1\] Q\[20\] Q\[21\] Q\[22\] Q\[23\] Q\[24\] Q\[25\] Q\[26\] Q\[27\] Q\[28\] Q\[29\] Q\[2\] Q\[30\] Q\[31\] Q\[3\] Q\[4\] Q\[5\] Q\[6\] Q\[7\] Q\[8\] Q\[9\] WEN\[0\] WEN\[10\] WEN\[11\] WEN\[12\] WEN\[13\] WEN\[14\] WEN\[15\] WEN\[16\] WEN\[17\] WEN\[18\] WEN\[19\] WEN\[1\] WEN\[20\] WEN\[21\] WEN\[22\] WEN\[23\] WEN\[24\] WEN\[25\] WEN\[26\] WEN\[27\] WEN\[28\] WEN\[29\] WEN\[2\] WEN\[30\] WEN\[31\] WEN\[3\] WEN\[4\] WEN\[5\] WEN\[6\] WEN\[7\] WEN\[8\] WEN\[9\]]
klt_macro_gap_grid
klt_macro_gap_tracks 0 1 die 40.32 26.98 689.87
klt_macro_gap_tracks 1 1 die 40.32 716.9 1379.79
klt_macro_gap_tracks 2 1 die 40.32 1406.82 2069.71
} klt_macro_gap_error]} {
  puts "KLT_MACRO_GAPS_FAILED $klt_macro_gap_error"
}
