# One independent search per launch hierarchy. Keeping the worst path to
# each endpoint within each launch set is enough to recover every pair's
# worst path, including paths masked by another launch set's global winner.
set launch_sets {}
foreach pin [all_registers -clock_pins] {
    set name [get_full_name $pin]
    set parts [split $name /]
    set key [expr {[llength $parts] > 2 ? [lindex $parts 0] : "TOP_REGISTERS"}]
    dict lappend launch_sets $key $pin
}
foreach index {0 1 2} {
    set key u_m$index
    set macro_clock [get_pins $key/u_macro/CLK]
    if {[llength $macro_clock] != 1} { error "Missing SRAM clock pin for $key" }
    # Keep wrapper registers in their own collection if any are present.
    set wrapper {}
    if {[dict exists $launch_sets $key]} {
        foreach pin [dict get $launch_sets $key] {
            if {[get_full_name $pin] ne "$key/u_macro/CLK"} { lappend wrapper $pin }
        }
    }
    dict set launch_sets $key $macro_clock
    if {[llength $wrapper]} { dict set launch_sets ${key}_wrapper $wrapper }
}
foreach port [all_inputs -no_clocks] {
    dict set launch_sets "PORT:[get_full_name $port]" [list $port]
}
foreach {kind delay} {setup max hold min} {
    set report [file join $klt_out launch_$kind.rpt]
    set stream [open $report w]
    puts $stream "Launch manifest: [lsort [dict keys $launch_sets]]"
    close $stream
    foreach key [lsort [dict keys $launch_sets]] {
        set pins [dict get $launch_sets $key]
        set stream [open $report a]
        puts $stream "Launch set: $key ([llength $pins] pins)"
        close $stream
        report_checks -from $pins -path_delay $delay -slack_max 0 \
            -endpoint_path_count 1 -group_path_count 1000000 -format full \
            -fields {capacitance slew fanout input_pins net} -no_line_splits -digits 4 >> $report
        # A separate query states how many paths the block above must hold.
        set found [find_timing_paths -from $pins -path_delay $delay -slack_max 0 \
            -endpoint_path_count 1 -group_path_count 1000000]
        set stream [open $report a]
        puts $stream "Launch end: $key paths=[llength $found]"
        close $stream
    }
}
