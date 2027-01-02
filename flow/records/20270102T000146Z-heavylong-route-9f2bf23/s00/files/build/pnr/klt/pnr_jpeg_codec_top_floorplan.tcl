read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_lef /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/techlef/gf180mcu_fd_sc_mcu9t5v0__nom.tlef
read_lef /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lef/gf180mcu_fd_sc_mcu9t5v0.lef
read_lef /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/macros/gf180-sram/sram_256x32.lef
read_verilog /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/netlist-pnr/jpeg_codec_top_pnr.v
link_design jpeg_codec_top
set klt_block [ord::get_db_block]
foreach klt_bterm [$klt_block getBTerms] {
  set klt_port [$klt_bterm getName]
  set klt_net [$klt_bterm getNet]
  if {[$klt_bterm getIoType] ne "OUTPUT" && $klt_net ne "NULL"
      && [$klt_block findNet $klt_port] eq "NULL"} {
    $klt_net rename $klt_port
  }
}
set_cmd_units -time ns -capacitance pF
set klt_root [get_ports -quiet clk]
if {[llength $klt_root] != 1 || ![string equal [get_full_name $klt_root] clk]} {
    error [format {cannot resolve clock port '%s'} clk]
}
create_clock -name clk -period 20.0 $klt_root
initialize_floorplan -utilization 30 -aspect_ratio 1.0 -core_space 2.0 -site GF018hv5v_green_sc9
place_macro -macro_name {u_m0/u_macro} -location {20.16 40.32} -orientation R0 -exact
place_macro -macro_name {u_m1/u_macro} -location {710.08 40.32} -orientation R0 -exact
place_macro -macro_name {u_m2/u_macro} -location {1400.0 40.32} -orientation R0 -exact
create_blockage -region {15.16 35.32 701.6899999999999 656.945}
create_blockage -region {705.08 35.32 1391.6100000000001 656.945}
create_blockage -region {1395.0 35.32 2081.5299999999997 656.945}
make_tracks
tapcell -distance 30 -tapcell_master gf180mcu_fd_sc_mcu9t5v0__filltie -endcap_master gf180mcu_fd_sc_mcu9t5v0__endcap -halo_width_x 4.0
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDD$} -power
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDPE$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDCE$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDP$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDC$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VNW$}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSS$} -ground
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSSE$}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSSC$}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VPW$}
global_connect
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {Metal5}
add_pdn_stripe -grid {grid} -layer {Metal1} -width {0.9} -pitch {5.04} -offset {0.0} -followpins
add_pdn_stripe -grid {grid} -layer {Metal4} -width {4.48} -spacing {0.56} -pitch {44.8} -offset {22.4}
add_pdn_stripe -grid {grid} -layer {Metal5} -width {4.48} -pitch {44.8} -offset {2.24}
add_pdn_connect -grid {grid} -layers {Metal1 Metal4} -max_columns {5} -ongrid {Metal2 Metal3 Metal4}
add_pdn_connect -grid {grid} -layers {Metal4 Metal5}
define_pdn_grid -macro -name {macro_u_m0/u_macro} -voltage_domains {CORE} -instances {^u_m0/u_macro$} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m0/u_macro} -layers {Metal3 Metal4}
define_pdn_grid -macro -name {macro_u_m1/u_macro} -voltage_domains {CORE} -instances {^u_m1/u_macro$} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m1/u_macro} -layers {Metal3 Metal4}
define_pdn_grid -macro -name {macro_u_m2/u_macro} -voltage_domains {CORE} -instances {^u_m2/u_macro$} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m2/u_macro} -layers {Metal3 Metal4}
pdngen
puts "===KLT_UNCONNECTED_SUPPLIES_BEGIN==="
proc klt_unconnected_supplies {klt_limit klt_powers klt_grounds} {
  set klt_open {}
  set klt_crossed {}
  foreach klt_inst [[ord::get_db_block] getInsts] {
    foreach klt_iterm [$klt_inst getITerms] {
      set klt_sig [$klt_iterm getSigType]
      if {$klt_sig ne "POWER" && $klt_sig ne "GROUND"} continue
      set klt_net [$klt_iterm getNet]
      if {$klt_net eq "NULL"} {
        set klt_list klt_open
      } else {
        if {$klt_sig eq "POWER"} {
          set klt_rails $klt_grounds
        } else {
          set klt_rails $klt_powers
        }
        if {[$klt_net getName] ni $klt_rails} continue
        set klt_list klt_crossed
      }
      lappend $klt_list "[$klt_inst getName]/[[$klt_iterm getMTerm] getName]"
    }
  }
  puts "KLT_UNCONNECTED_SUPPLY_COUNT [llength $klt_open]"
  foreach klt_term [lrange $klt_open 0 [expr {$klt_limit - 1}]] {
    puts "KLT_UNCONNECTED_SUPPLY $klt_term"
  }
  puts "KLT_CROSSED_SUPPLY_COUNT [llength $klt_crossed]"
  foreach klt_term [lrange $klt_crossed 0 [expr {$klt_limit - 1}]] {
    puts "KLT_CROSSED_SUPPLY $klt_term"
  }
}
if {[catch {klt_unconnected_supplies 20 [list {VDD}] [list {VSS}]} klt_supply_error]} {
  puts "KLT_UNCONNECTED_SUPPLIES_FAILED $klt_supply_error"
}
puts "===KLT_UNCONNECTED_SUPPLIES_END==="
report_worst_slack_metric -setup
report_tns_metric -setup
report_worst_slack_metric -hold
report_design_area_metrics
set klt_roots [dict create]
foreach clk [all_clocks] {dict set klt_roots [get_name $clk] $clk}
foreach port [list clk] {
    set clk [dict get $klt_roots $port]
    set key [binary encode hex [encoding convertto utf-8 $port]]
    utl::metric_float clock__period_ns__$key [get_property $clk period]
    utl::metric_integer clock__registers__$key [llength [all_registers -clock $clk]]
}
utl::metric_integer timing__unclocked__registers [expr {[llength [all_registers]] - [llength [all_registers -clock [all_clocks]]]}]
write_db /var/tmp/eda-job-rs-20270102T000146Z-9f2bf23-0a96c535bb1ba7b3719acb7658f1e2e9-s00/src/flow/.klt/place-and-route/jpeg_codec_top_floorplan.odb
# Routing tracks and checked terminals of each requested macro (issue #10922).
# Read-only, and called after `make_tracks` (the patterns exist) but before
# the macro pin gap probe, which empties the design.

proc klt_pin_track_grid {} {
  set block [ord::get_db_block]
  set tech [ord::get_db_tech]
  puts "KLT_PIN_TRACKS UNITS [$block getDbUnitsPerMicron] [$tech getManufacturingGrid]"
  foreach layer [$tech getLayers] {
    # The router imports neither the tracks nor the pin figures of a
    # LEF58_BACKSIDE layer (`setTracks`, `setMasters`, io.cpp). A build
    # without `isBackside` has no such notion.
    if {![catch {$layer isBackside} backside] && $backside} continue
    set grid [$block findTrackGrid $layer]
    if {$grid eq "NULL" || $grid eq ""} continue
    set unidirectional [expr {[$layer getNumMasks] > 1 || [$layer isRectOnly]}]
    puts "KLT_PIN_TRACKS LAYER [$layer getName] [$layer getDirection] $unidirectional"
    for {set i 0} {$i < [$grid getNumGridPatternsX]} {incr i} {
      lassign [$grid getGridPatternX $i] origin count step
      puts "KLT_PIN_TRACKS PATTERN [$layer getName] X $origin $count $step"
    }
    for {set i 0} {$i < [$grid getNumGridPatternsY]} {incr i} {
      lassign [$grid getGridPatternY $i] origin count step
      puts "KLT_PIN_TRACKS PATTERN [$layer getName] Y $origin $count $step"
    }
  }
}

# The router expands a tech via to the bounding box on each of its layers
# at the via's origin (io.cpp, readLib). All coordinates stay in master DBU.
proc klt_pin_track_via {box} {
  lassign [$box getViaXY] x y
  set bounds {}
  foreach part [[$box getTechVia] getBoxes] {
    set layer [[$part getTechLayer] getName]
    set rect [list [expr {$x + [$part xMin]}] [expr {$y + [$part yMin]}] \
                   [expr {$x + [$part xMax]}] [expr {$y + [$part yMax]}]]
    if {[dict exists $bounds $layer]} {
      lassign [dict get $bounds $layer] xl yl xh yh
      lassign $rect a b c d
      set rect [list [expr {min($xl,$a)}] [expr {min($yl,$b)}] \
                     [expr {max($xh,$c)}] [expr {max($yh,$d)}]]
    }
    dict set bounds $layer $rect
  }
  set figures {}
  dict for {layer rect} $bounds { lappend figures $layer {*}$rect }
  return $figures
}

proc klt_pin_track_figures {mterm} {
  set figures {}
  foreach mpin [$mterm getMPins] {
    # getGeometry includes OpenDB's decomposed polygons and imported paths.
    foreach box [$mpin getGeometry] {
      if {[$box isVia]} {
        lappend figures {*}[klt_pin_track_via $box]
      } else {
        lappend figures [[$box getTechLayer] getName] \
          [$box xMin] [$box yMin] [$box xMax] [$box yMax]
      }
    }
  }
  return $figures
}

# The detailed router checks a terminal only when its master is a BLOCK and
# its net is not special (`checkPins`, io_parser_helper.cpp). OpenDB is asked
# for both, so the report's population is the router's own.
proc klt_pin_track_terms {instances} {
  set block [ord::get_db_block]
  foreach instance $instances {
    set inst [$block findInst $instance]
    if {$inst eq "NULL" || $inst eq ""} {
      puts "KLT_PIN_TRACKS MISSING $instance"
      continue
    }
    set master [$inst getMaster]
    # getLocation is the placed footprint's lower left. getOrigin is the
    # translation of master-local geometry after orientation, including LEF ORIGIN.
    puts "KLT_PIN_TRACKS INSTANCE $instance [$master getName] [$master getType] [$master isBlock] [$inst getLocation] [$inst getOrient] [$inst getOrigin]"
    if {![$master isBlock]} continue
    foreach iterm [$inst getITerms] {
      set net [$iterm getNet]
      if {$net eq "NULL" || $net eq "" || [$net isSpecial]} continue
      set mterm [$iterm getMTerm]
      set name [$mterm getName]
      if {[catch {klt_pin_track_figures $mterm} figures]} {
        puts "KLT_PIN_TRACKS UNREAD $instance $name"
      } else {
        # Joined, not as a list: Tcl braces a list element holding `[`, `]`
        # or `$`, so layer `M[4]` would print as `{M[4]}` on this line and as
        # `M[4]` on LAYER, and read as a layer without tracks (issue #11350).
        puts "KLT_PIN_TRACKS PIN $instance $name [join $figures]"
      }
    }
  }
}
if {[catch {
  klt_pin_track_grid
  klt_pin_track_terms [list u_m0/u_macro u_m1/u_macro u_m2/u_macro]
} klt_pin_track_error]} {
  puts "KLT_PIN_TRACKS FAILED $klt_pin_track_error"
}
