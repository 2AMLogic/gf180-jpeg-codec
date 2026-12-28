read_db /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/.klt/place-and-route/jpeg_codec_top_place.odb
read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
set_cmd_units -time ns -capacitance pF
set klt_root [get_ports -quiet clk]
if {[llength $klt_root] != 1 || ![string equal [get_full_name $klt_root] clk]} {
    error [format {cannot resolve clock port '%s'} clk]
}
create_clock -name clk -period 20.0 $klt_root
set_wire_rc -layer Metal4
estimate_parasitics -placement
set klt_cts_nets {}
foreach clk [all_clocks] {
    if {[llength [all_registers -clock $clk]] > 0} {
        set term [[ord::get_db_block] findBTerm [get_name $clk]]
        lappend klt_cts_nets [[$term getNet] getName]
    }
}
if {[llength $klt_cts_nets] > 0} {
clock_tree_synthesis -root_buf gf180mcu_fd_sc_mcu9t5v0__buf_4 -buf_list gf180mcu_fd_sc_mcu9t5v0__buf_4 -sink_clustering_enable -obstruction_aware
estimate_parasitics -placement
repair_timing -hold
} else {
puts "klt place-and-route: declared clocks have no sequential (registered) fanout -- skipping clock_tree_synthesis (see issue #1506)"
}
detailed_placement
write_def /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/.klt/place-and-route/jpeg_codec_top.cts.def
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
puts "===KLT_SETUP_VIOLATIONS_BEGIN==="
report_check_types -max_delay -recovery -clock_gating_setup -violators -format end
puts "===KLT_SETUP_VIOLATIONS_END==="
puts "===KLT_HOLD_VIOLATIONS_BEGIN==="
report_check_types -min_delay -removal -clock_gating_hold -violators -format end
puts "===KLT_HOLD_VIOLATIONS_END==="
write_db /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/.klt/place-and-route/jpeg_codec_top_cts.odb
