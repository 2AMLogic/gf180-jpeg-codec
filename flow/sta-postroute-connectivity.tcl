# Database connectivity of each unannotated driver in the per-view parasitic
# annotation reports. A driver that is alone on its net, or has no net, has no
# load to annotate. The caller sets klt_def, klt_lefs and klt_dirs (one `main`
# report directory per view).
foreach lef $klt_lefs { read_lef $lef }
read_def $klt_def
set block [ord::get_db_block]
foreach dir $klt_dirs {
    set report [file join $dir parasitic_annotation.rpt]
    if {[file exists $report]} {
        set stream [open $report r]
    } else {
        set stream [open "|gzip -dc $report.gz" r]
    }
    set alone 0; set no_net 0; set loaded 0; set unresolved 0
    set section ""
    while {[gets $stream line] >= 0} {
        if {[regexp {^Found \d+ (partially )?unannotated drivers} $line -> partial]} {
            set section [expr {$partial eq "" ? "unannotated" : "partial"}]
            continue
        }
        if {$section ne "unannotated" || [string trim $line] eq ""} continue
        set name [string trim $line]
        set pin [$block findITerm $name]
        if {$pin eq "NULL"} { set pin [$block findBTerm $name] }
        if {$pin eq "NULL"} { incr unresolved; continue }
        set net [$pin getNet]
        if {$net eq "NULL"} {
            incr no_net
        } elseif {[llength [$net getITerms]] + [llength [$net getBTerms]] == 1} {
            incr alone
        } else {
            incr loaded
        }
    }
    close $stream
    set out [open [file join $dir parasitic_connectivity.txt] w]
    puts $out "alone_on_net $alone\nno_net $no_net\nloaded $loaded\nunresolved $unresolved"
    close $out
}
