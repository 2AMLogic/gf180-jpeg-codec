read_lef <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/techlef/gf180mcu_fd_sc_mcu9t5v0__nom.tlef
read_lef <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lef/gf180mcu_fd_sc_mcu9t5v0.lef
read_lef <repo>/flow/macros/gf180-sram/sram_256x32.lef
read_def <repo>/flow/.klt/orcx/jpeg_codec_top.def
read_liberty <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty <repo>/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
create_clock -name clk -period 20.0 [get_ports clk]
set_propagated_clock [get_clocks clk]
read_spef <repo>/flow/.klt/orcx/out/jpeg_codec_top.nom.spef
report_parasitic_annotation
write_sdf -divider . -include_typ <repo>/flow/.klt/orcx/jpeg_codec_top_route.sdf
puts "== setup"
report_worst_slack -max
report_tns -max
report_worst_slack -min
report_tns -min
puts "failing_endpoints [llength [find_timing_paths -path_delay max -slack_max 0 -group_path_count 100000 -endpoint_path_count 1]]"
report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout}
report_clock_min_period
exit
