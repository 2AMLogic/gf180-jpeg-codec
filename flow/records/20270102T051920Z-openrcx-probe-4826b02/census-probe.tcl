read_lef <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/techlef/gf180mcu_fd_sc_mcu9t5v0__nom.tlef
read_lef <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lef/gf180mcu_fd_sc_mcu9t5v0.lef
read_lef <repo>/flow/macros/gf180-sram/sram_256x32.lef
read_def <repo>/flow/.klt/orcx/jpeg_codec_top.def
read_liberty <PDK_ROOT>/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu9t5v0/lib/gf180mcu_fd_sc_mcu9t5v0__tt_025C_3v30.lib
read_liberty <repo>/flow/macros/gf180-sram/sram_256x32__tt_025C_3v30.lib
create_clock -name clk -period 20.0 [get_ports clk]
set_propagated_clock [get_clocks clk]
read_spef <repo>/flow/.klt/orcx/out/jpeg_codec_top.nom.spef
report_check_types -min_pulse_width -max_count 1
puts "pulse rows timing"
foreach n {500 1000 2000 4000} {
  set t0 [clock milliseconds]
  sta::redirect_string_begin
  report_check_types -min_pulse_width -max_count $n -no_line_splits -digits 5
  set r [sta::redirect_string_end]
  puts "PROBE max_count=$n ms=[expr {[clock milliseconds]-$t0}] lines=[llength [split $r \n]]"
}
set t0 [clock milliseconds]
set p [get_pins -hierarchical *]; puts "PROBE pins=[llength $p] ms=[expr {[clock milliseconds]-$t0}]"
set t0 [clock milliseconds]; set k 0
foreach x $p { if {[llength [get_property $x clocks]] || [get_property $x is_register_clock]} {incr k} }
puts "PROBE clock_pins=$k ms=[expr {[clock milliseconds]-$t0}]"
exit
