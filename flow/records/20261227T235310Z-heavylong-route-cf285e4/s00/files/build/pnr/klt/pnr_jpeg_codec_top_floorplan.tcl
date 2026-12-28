read_liberty /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_liberty /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
read_lef /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/techlef/gf180mcu_fd_sc_mcu9t5v0__nom.tlef
read_lef /opt/pdk/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lef/gf180mcu_fd_sc_mcu9t5v0.lef
read_lef /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32.lef
read_lef /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32.lef
read_lef /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/macros/gf180-sram/sram_256x32.lef
read_verilog /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/netlist-pnr/jpeg_codec_top_pnr.v
link_design jpeg_codec_top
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
tapcell -distance 30 -tapcell_master gf180mcu_fd_sc_mcu9t5v0__filltie -endcap_master gf180mcu_fd_sc_mcu9t5v0__endcap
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
define_pdn_grid -macro -name {macro_u_m0/u_macro} -voltage_domains {CORE} -instances {u_m0/u_macro} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m0/u_macro} -layers {Metal3 Metal4}
define_pdn_grid -macro -name {macro_u_m1/u_macro} -voltage_domains {CORE} -instances {u_m1/u_macro} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m1/u_macro} -layers {Metal3 Metal4}
define_pdn_grid -macro -name {macro_u_m2/u_macro} -voltage_domains {CORE} -instances {u_m2/u_macro} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_connect -grid {macro_u_m2/u_macro} -layers {Metal3 Metal4}
pdngen
set klt_roots [dict create]
foreach clk [all_clocks] {dict set klt_roots [get_name $clk] $clk}
foreach port [list clk] {
    set clk [dict get $klt_roots $port]
    set key [binary encode hex [encoding convertto utf-8 $port]]
    utl::metric_float clock__period_ns__$key [get_property $clk period]
    utl::metric_integer clock__registers__$key [llength [all_registers -clock $clk]]
}
report_worst_slack_metric -setup
report_tns_metric -setup
report_worst_slack_metric -hold
report_design_area_metrics
write_db /var/tmp/eda-job-rs-20261227T235310Z-cf285e4-s00/src/flow/.klt/place-and-route/jpeg_codec_top_floorplan.odb
