read_db /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_cts.odb
read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
set_cmd_units -time ns -capacitance pF
set klt_root [get_ports -quiet clk]
if {[llength $klt_root] != 1 || ![string equal [get_full_name $klt_root] clk]} {
    error [format {cannot resolve clock port '%s'} clk]
}
create_clock -name clk -period 20.0 $klt_root
set_propagated_clock [all_clocks]
set_routing_layers -signal Metal2-Metal5
set klt_pin_nets [open /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_macro_pin_nets.tsv w]
foreach klt_name [list u_m0/u_macro u_m1/u_macro u_m2/u_macro] {
  set klt_inst [[ord::get_db_block] findInst $klt_name]
  if {$klt_inst eq "NULL"} continue
  foreach klt_iterm [$klt_inst getITerms] {
    set klt_net [$klt_iterm getNet]
    if {$klt_net eq "NULL" || [$klt_net isSpecial]} continue
    set klt_pin [[$klt_iterm getMTerm] getName]
    puts $klt_pin_nets "$klt_name\t$klt_pin\t[$klt_net getName]"
  }
}
close $klt_pin_nets
set klt_grt_congestion_report /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_congestion.rpt
puts "KLT_ROUTE_OP_BEGIN global_route t=[clock seconds]"
flush stdout
# The primary run and its optional retry start from the same CTS checkpoint.
proc klt_has_blocked_edge {} {
  set category [[ord::get_db_block] findMarkerCategory "Global route"]
  if {$category eq "NULL"} { return 0 }
  foreach sub [$category getMarkerCategories] {
    if {[$sub getName] ni {"Horizontal congestion" "Vertical congestion"}} continue
    foreach marker [$sub getMarkers] {
      if {[$marker getTechLayer] eq "NULL"
          && [string match "capacity:0 usage:*" [$marker getComment]]} {
        return 1
      }
    }
  }
  return 0
}

proc klt_primary_route {command} {
  set failed [catch {uplevel 1 $command} message options]
  if {!$failed || $message eq "GRT-0116"} {
    # Older engines without marker queries retain the file-based diagnostic.
    if {![catch klt_has_blocked_edge blocked] && $blocked} {
      puts "KLT_RETRY_BLOCKED_GCELL"
      if {!$failed} { error "Global route uses a fully blocked GCell edge" }
    }
  }
  return -options $options $message
}

proc klt_detour {directory args} {
  # An empty incremental bracket builds FastRoute's adjusted capacity grid
  # on the original CTS database without assigning any wires. OpenDB stores
  # lost tracks as usage. Keep this grid while CUGR replaces the active one.
  global_route -start_incremental
  global_route -end_incremental
  write_db [file join $directory capacity.odb]
  klt_route_detour $directory {*}$args
  puts "KLT_CHECKED_GCELL_DETOUR"
}

proc klt_route_detour {directory args} {
  if {[catch {
    set category [[ord::get_db_block] findMarkerCategory "Global route"]
    if {$category ne "NULL"} { odb::dbMarkerCategory_destroy $category }
    utl::teeStringBegin
    try {
      global_route -use_cugr -verbose {*}$args
    } finally {
      set log [utl::teeStringEnd]
    }
    # CUGR prints the overflow columns for any positive overflow, even
    # when the values round to zero and the integer marker report is empty.
    if {![regexp {GRT-0130\] CUGR congestion report:\n([^\n]+)} $log -> header]
        || ![string match "*Usage (%)*" $header]
        || [string match "*Ovf*" $header]} {
      error "CUGR did not report zero fractional overflow"
    }
    klt_check_detour $directory
  } message options]} {
    puts "KLT_REJECTED_GCELL_DETOUR"
    return -options $options $message
  }
}

proc klt_check_detour {directory} {
  # CUGR can exit zero even with unroutable wires. A fresh, empty marker
  # report is necessary. Verify its actual wires against FastRoute as well.
  set category [[ord::get_db_block] findMarkerCategory "Global route"]
  if {$category eq "NULL" || [$category getMarkerCount] != 0} {
    error "CUGR did not produce a congestion-free detour"
  }
  $category writeTR [file join $directory congestion.rpt]
  set path [file join $directory segments]
  write_global_route_segments $path
  set fd [open $path r]
  set reference [odb::dbDatabase_create]
  try {
    odb::read_db $reference [file join $directory capacity.odb]
    set block [[$reference getChip] getBlock]
    set grid [$block getGCellGrid]
    set active_block [ord::get_db_block]
    set active [$active_block getGCellGrid]
    if {[$grid getGridX] ne [$active getGridX] || [$grid getGridY] ne [$active getGridY]} {
      error "The detour uses a different GCell grid"
    }
    klt_check_wires $fd $grid [$block getTech] $active_block
  } finally {
    odb::dbDatabase_destroy $reference
    close $fd
  }
}

proc klt_check_wires {fd grid tech block} {
  set wires 0
  set signal_range [list [$block getMinRoutingLayer] [$block getMaxRoutingLayer]]
  set clock_range [list [$block getMinLayerForClock] [$block getMaxLayerForClock]]
  # GlobalRouter uses the signal range for leaf clocks.
  set leaf_clock_nets [dict create]
  if {[lindex $clock_range 0] > 0} {
    foreach pin [all_registers -clock_pins] {
      set term [sta::sta_to_db_pin $pin]
      if {$term ne "NULL" && [$term getNet] ne "NULL"} {
        dict set leaf_clock_nets [[$term getNet] getName] 1
      }
    }
  }
  while {[gets $fd net] >= 0} {
    if {$net eq ""} continue
    if {[gets $fd line] < 0 || $line ne "("} { error "Missing segments for $net" }
    set db_net [$block findNet $net]
    if {$db_net eq "NULL"} { error "Missing detour net $net" }
    set range $signal_range
    if {[lindex $clock_range 0] > 0 && [lindex $clock_range 1] > 0
        && [$db_net getSigType] eq "CLOCK" && ![dict exists $leaf_clock_nets $net]} {
      set range $clock_range
      foreach term [$db_net getITerms] {
        if {[[[$term getInst] getMaster] isPad]} {
          set range $signal_range
          break
        }
      }
    }
    while {[gets $fd line] >= 0 && $line ne ")"} {
      incr wires [klt_check_segment $line $net $grid $tech $range]
    }
    if {$line ne ")"} { error "Incomplete segments for $net" }
  }
  if {!$wires} { error "Missing planar detour segments" }
}

proc klt_check_segment {line net grid tech range} {
  set fields [regexp -all -inline {\S+} $line]
  if {[llength $fields] != 6} { error "Malformed detour segment for $net" }
  lassign $fields x0 y0 name x1 y1 end_layer
  if {$x0 == $x1 && $y0 == $y1} { return 0 }
  if {$name ne $end_layer || ($x0 != $x1 && $y0 != $y1)} {
    error "Non-Manhattan detour segment for $net"
  }
  set layer [$tech findLayer $name]
  lassign $range low high
  if {$layer eq "NULL" || [$layer getRoutingLevel] < $low
      || [$layer getRoutingLevel] > $high} {
    error "Detour for $net uses $name outside its routing layer range"
  }
  set x [$grid getXIdx [expr {min($x0, $x1)}]]
  set y [$grid getYIdx [expr {min($y0, $y1)}]]
  set end_x [$grid getXIdx [expr {max($x0, $x1)}]]
  set end_y [$grid getYIdx [expr {max($y0, $y1)}]]
  set horizontal [expr {$x0 != $x1}]
  set direction [expr {$horizontal ? "HORIZONTAL" : "VERTICAL"}]
  if {[$layer getDirection] ne $direction} {
    error "No directional capacity for detour segment on $name"
  }
  while {$x < $end_x || $y < $end_y} {
    if {[$grid getCapacity $layer $x $y] <= [$grid getUsage $layer $x $y]} {
      error "Detour for $net crosses a blocked $name edge at ($x,$y)"
    }
    if {$horizontal} { incr x } else { incr y }
  }
  return 1
}

proc klt_finish_detour {directory recheck} {
  if {[catch {
    if {$recheck} { klt_check_detour $directory }
    if {![design_is_routed -verbose]} { error "Detour left an unrouted net" }
  } message options]} {
    puts "KLT_REJECTED_GCELL_DETOUR"
    return -options $options $message
  }
  puts "KLT_VERIFIED_GCELL_DETOUR"
}
if {[info exists klt_detour_dir]} {
  set klt_detour_flags [list]
  klt_detour $klt_detour_dir {*}$klt_detour_flags
} else {
klt_primary_route {
global_route -verbose -congestion_report_file $klt_grt_congestion_report
}
}
puts "KLT_ROUTE_OP_END global_route t=[clock seconds]"
flush stdout
proc klt_route_checkpoint {pass path} {
  write_db $path.tmp
  file rename -force $path.tmp $path
  puts "KLT_ROUTE_CHECKPOINT pass=$pass $path"
  flush stdout
}
file delete -force /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0_drc.rpt /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0_maze.log /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0.odb /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0.odb.tmp
utl::push_metrics_stage "route_pass:0__{}"
puts "KLT_ROUTE_OP_BEGIN detailed_route:0 t=[clock seconds]"
flush stdout
detailed_route -output_drc /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0_drc.rpt -output_maze /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0_maze.log -or_seed 1
puts "KLT_ROUTE_OP_END detailed_route:0 t=[clock seconds]"
flush stdout
klt_route_checkpoint 0 /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_0.odb
puts "===KLT_ANTENNA_CANDIDATES_BEGIN==="
puts "KLT_ANTENNA_REPAIR_PASS pass=1 of 1"
if {[catch {
check_antennas -verbose
} klt_antenna_count]} {
  puts "klt: antenna candidate check failed: $klt_antenna_count"
  set klt_antenna_count unknown
}
puts "===KLT_ANTENNA_CANDIDATES_END==="
utl::pop_metrics_stage
set klt_antenna_clean [expr {$klt_antenna_count eq "0"}]
if {$klt_antenna_clean} {
  utl::metric_integer klt__antenna_repair__clean_pass 0
}
if {!$klt_antenna_clean} {
puts "KLT_ROUTE_OP_BEGIN repair_antennas:1 t=[clock seconds]"
flush stdout
repair_antennas gf180mcu_fd_sc_mcu9t5v0__antenna
puts "KLT_ROUTE_OP_END repair_antennas:1 t=[clock seconds]"
flush stdout
if {[info exists klt_detour_dir]} {
  klt_route_detour $klt_detour_dir {*}$klt_detour_flags
}
file delete -force /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_drc.rpt /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_maze.log /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_1.odb /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_1.odb.tmp
puts "KLT_ROUTE_OP_BEGIN detailed_route:1 t=[clock seconds]"
flush stdout
detailed_route -output_drc /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_drc.rpt -output_maze /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_maze.log -or_seed 1
puts "KLT_ROUTE_OP_END detailed_route:1 t=[clock seconds]"
flush stdout
klt_route_checkpoint 1 /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_pass_1.odb
}
if {[info exists klt_detour_dir]} {
  klt_finish_detour $klt_detour_dir 1
}
write_guides /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route.guide
file delete -force /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_antenna.rpt
puts "===KLT_ANTENNA_VIOLATIONS_BEGIN==="
check_antennas -report_file /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route_antenna.rpt
puts "===KLT_ANTENNA_VIOLATIONS_END==="
puts "===KLT_ROUTING_COMPLETENESS_BEGIN==="
set klt_block [ord::get_db_block]
set klt_total 0
set klt_unrouted 0
set klt_error {}
proc klt_placed_rect {xf x1 y1 x2 y2} {
  set p [odb::Point new $x1 $y1]
  $xf apply $p
  set ax [$p getX]
  set ay [$p getY]
  catch {$p -delete}
  set p [odb::Point new $x2 $y2]
  $xf apply $p
  set bx [$p getX]
  set by [$p getY]
  catch {$p -delete}
  return [list [expr {min($ax, $bx)}] [expr {min($ay, $by)}] \
    [expr {max($ax, $bx)}] [expr {max($ay, $by)}]]
}
proc klt_routing_shapes {boxes xf} {
  set shapes {}
  foreach box $boxes {
    set layer [$box getTechLayer]
    if {$layer eq "NULL" || [$layer getType] ne "ROUTING"} continue
    if {$xf eq {}} {
      set rect [list [$box xMin] [$box yMin] [$box xMax] [$box yMax]]
    } else {
      set rect [klt_placed_rect $xf [$box xMin] [$box yMin] [$box xMax] [$box yMax]]
    }
    lappend shapes [$layer getName] {*}$rect
  }
  return $shapes
}
proc klt_wireless_shapes {net} {
  puts "KLT_WIRELESS_NET [$net getId] [$net getName]"
  foreach iterm [$net getITerms] {
    set boxes {}
    foreach mpin [[$iterm getMTerm] getMPins] { lappend boxes {*}[$mpin getGeometry] }
    set shapes [klt_routing_shapes $boxes [[$iterm getInst] getTransform]]
    puts "KLT_WIRELESS_TERMINAL [$net getId] I[$iterm getId] $shapes"
  }
  foreach bterm [$net getBTerms] {
    set boxes {}
    foreach bpin [$bterm getBPins] { lappend boxes {*}[$bpin getBoxes] }
    set shapes [klt_routing_shapes $boxes {}]
    puts "KLT_WIRELESS_TERMINAL [$net getId] B[$bterm getId] $shapes"
  }
}
foreach klt_net [$klt_block getNets] {
  if {[$klt_net getSigType] ne "SIGNAL"} continue
  set klt_pins [expr {[llength [$klt_net getITerms]] + [llength [$klt_net getBTerms]]}]
  if {$klt_pins < 2} continue
  incr klt_total
  if {[$klt_net getWire] ne "NULL"} continue
  incr klt_unrouted
  if {$klt_error ne {}} continue
  if {[catch {klt_wireless_shapes $klt_net} klt_msg]} {
    set klt_error $klt_msg
    set klt_msg [string range [string map [list "\n" " " "\r" ""] $klt_msg] 0 299]
    puts "KLT_PIN_SHAPES_UNAVAILABLE $klt_msg"
  }
}
puts "KLT_ROUTING_COMPLETENESS signal_nets=$klt_total unrouted=$klt_unrouted"
puts "===KLT_ROUTING_COMPLETENESS_END==="
set klt_block [ord::get_db_block]
set klt_dropped {}
foreach klt_rect {{15.16 35.32 701.6899999999999 656.945} {705.08 35.32 1391.6100000000001 656.945} {1395.0 35.32 2081.5299999999997 656.945}} {
  set klt_dbu {}
  foreach klt_v $klt_rect { lappend klt_dbu [$klt_block micronsToDbu $klt_v] }
  lappend klt_dropped $klt_dbu
}
foreach klt_blk [$klt_block getBlockages] {
  set klt_bb [odb::dbBlockage_getBBox $klt_blk]
  set klt_rect [list [$klt_bb xMin] [$klt_bb yMin] [$klt_bb xMax] [$klt_bb yMax]]
  if {[lsearch -exact $klt_dropped $klt_rect] < 0} continue
  if {[odb::dbBlockage_isSoft $klt_blk]} continue
  if {[odb::dbBlockage_getMaxDensity $klt_blk] != 0} continue
  if {[odb::dbBlockage_getInstance $klt_blk] ne "NULL"} continue
  odb::dbBlockage_destroy $klt_blk
}
filler_placement {gf180mcu_fd_sc_mcu9t5v0__fill_64 gf180mcu_fd_sc_mcu9t5v0__fill_32 gf180mcu_fd_sc_mcu9t5v0__fill_16 gf180mcu_fd_sc_mcu9t5v0__fill_8 gf180mcu_fd_sc_mcu9t5v0__fill_4 gf180mcu_fd_sc_mcu9t5v0__fill_2 gf180mcu_fd_sc_mcu9t5v0__fill_1}
global_connect
create_blockage -region {15.16 35.32 701.6899999999999 656.945}
create_blockage -region {705.08 35.32 1391.6100000000001 656.945}
create_blockage -region {1395.0 35.32 2081.5299999999997 656.945}
estimate_parasitics -global_routing
report_worst_slack_metric -setup
report_tns_metric -setup
report_worst_slack_metric -hold
report_design_area_metrics
report_fmax_metric
report_power_metric
report_clock_skew_metric -setup
set klt_roots [dict create]
foreach clk [all_clocks] {dict set klt_roots [get_name $clk] $clk}
foreach port [list clk] {
    set clk [dict get $klt_roots $port]
    set key [binary encode hex [encoding convertto utf-8 $port]]
    utl::metric_float clock__period_ns__$key [get_property $clk period]
    utl::metric_integer clock__registers__$key [llength [all_registers -clock $clk]]
}
utl::metric_integer timing__unclocked__registers [expr {[llength [all_registers]] - [llength [all_registers -clock [all_clocks]]]}]
puts "===KLT_SETUP_VIOLATIONS_BEGIN==="
report_check_types -max_delay -recovery -clock_gating_setup -violators -format end
puts "===KLT_SETUP_VIOLATIONS_END==="
puts "===KLT_HOLD_VIOLATIONS_BEGIN==="
report_check_types -min_delay -removal -clock_gating_hold -violators -format end
puts "===KLT_HOLD_VIOLATIONS_END==="
write_def /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top.def
write_verilog /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top.v -remove_cells {gf180mcu_fd_sc_mcu9t5v0__filltie gf180mcu_fd_sc_mcu9t5v0__endcap gf180mcu_fd_sc_mcu9t5v0__fill_64 gf180mcu_fd_sc_mcu9t5v0__fill_32 gf180mcu_fd_sc_mcu9t5v0__fill_16 gf180mcu_fd_sc_mcu9t5v0__fill_8 gf180mcu_fd_sc_mcu9t5v0__fill_4 gf180mcu_fd_sc_mcu9t5v0__fill_2 gf180mcu_fd_sc_mcu9t5v0__fill_1}
write_db /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route.odb
