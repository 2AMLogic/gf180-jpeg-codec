# Parasitic annotation of the estimate, with the database connectivity of each
# unannotated driver: a driver that is alone on its net, or has no net, has no
# load for the estimate to annotate.
set annotation [file join $klt_out parasitic_annotation.rpt]
report_parasitic_annotation -report_unannotated > $annotation
