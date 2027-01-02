read_db /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/.klt/place-and-route/jpeg_codec_top_route.odb
if {[llength [info commands define_corners]]} {
    define_corners ff_n40C_1v98
    read_liberty -corner ff_n40C_1v98 /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__ff_n40C_1v98.lib
    read_liberty -corner ff_n40C_1v98 /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
    read_liberty -corner ff_n40C_1v98 /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
    read_liberty -corner ff_n40C_1v98 /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
} else {
    read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__ff_n40C_1v98.lib
    read_liberty /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
    define_scene ff_n40C_1v98 -liberty [list /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__ff_n40C_1v98.lib /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib /var/tmp/eda-job-rs-20270102T081221Z-fe7d174-2074a895df8848b3dca8987678f8917e-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib]
}
set_cmd_units -time ns -capacitance pF
set klt_root [get_ports -quiet clk]
if {[llength $klt_root] != 1 || ![string equal [get_full_name $klt_root] clk]} {
    error [format {cannot resolve clock port '%s'} clk]
}
create_clock -name clk -period 20.0 $klt_root
set_propagated_clock [all_clocks]
set_wire_rc -layer Metal4
estimate_parasitics -global_routing
puts "===KLT_MAX_TRANSITION_LIBRARY_VIOLATIONS_BEGIN==="
report_check_types -max_slew -violators
puts "===KLT_MAX_TRANSITION_LIBRARY_VIOLATIONS_END==="
puts "===KLT_MAX_CAPACITANCE_LIBRARY_VIOLATIONS_BEGIN==="
report_check_types -max_capacitance -violators
puts "===KLT_MAX_CAPACITANCE_LIBRARY_VIOLATIONS_END==="
report_worst_slack_metric -setup
report_worst_slack_metric -hold
report_tns_metric -setup
report_tns_metric -hold
puts "===KLT_MAX_TRANSITION_VIOLATIONS_BEGIN==="
report_check_types -max_slew -violators
puts "===KLT_MAX_TRANSITION_VIOLATIONS_END==="
puts "===KLT_MAX_CAPACITANCE_VIOLATIONS_BEGIN==="
report_check_types -max_capacitance -violators
puts "===KLT_MAX_CAPACITANCE_VIOLATIONS_END==="
