#=====================================================================
# build_all.tcl - synthesis, implementation, bitstream and the
#                 area / timing reports required by the proposal
#                 (section 5.5).
#
#   Vivado Tcl Console:  source tcl/build_all.tcl
#
# Produces, in reports/:
#   utilization.rpt          LUT / FF / BRAM / DSP usage
#   utilization_hier.rpt     the same, broken down per module
#   timing_summary.rpt       post-route timing, WNS/WHS
#   clock_util.rpt           clocking resources
#   power.rpt                estimated power
#=====================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
file mkdir $proj_dir/reports

puts ">>> Synthesis"
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthesis failed - see the messages above"
}

puts ">>> Implementation + bitstream"
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation failed - see the messages above"
}

puts ">>> Reports"
open_run impl_1

report_utilization           -file $proj_dir/reports/utilization.rpt
report_utilization -hierarchical \
                             -file $proj_dir/reports/utilization_hier.rpt
report_timing_summary -delay_type min_max -max_paths 10 -input_pins \
                             -file $proj_dir/reports/timing_summary.rpt
report_clock_utilization     -file $proj_dir/reports/clock_util.rpt
report_power                 -file $proj_dir/reports/power.rpt

#---------------------------------------------------------------------
# Proposal objective 5: "characterize ... the maximum achievable pixel
# clock frequency".
#
# The overall WNS is not that number.  The test-pattern generator is
# demo-only logic (its moving circle needs a multiply and a compare in
# one cycle) and it owns the critical path, so the whole-design figure
# understates what the processing pipeline can do.  This extra report
# times only the convolution datapath - line buffers, 3x3 window,
# Sobel core and the frame buffers - which is the number to quote.
#---------------------------------------------------------------------
set pipe [get_cells -quiet -hier -filter {NAME =~ "*win_i*" || NAME =~ "*sob_i*" ||
                                          NAME =~ "*fb_gray*" || NAME =~ "*fb_edge*" ||
                                          NAME =~ "*g2y_i*"}]
if {[llength $pipe] > 0} {
    report_timing -from $pipe -to $pipe -nworst 10 -path_type summary \
        -file $proj_dir/reports/timing_pipeline.rpt
    puts "   pipeline-only timing -> reports/timing_pipeline.rpt"
}

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]

# Fmax of the slowest clock domain, from its period and slack
set per 40.0
set fmax [expr {1000.0 / ($per - $wns)}]

puts ""
puts "=============================================================="
puts " BUILD COMPLETE"
puts "   worst negative slack (setup) : $wns ns"
puts "   worst hold slack             : $whs ns"
puts [format "   critical path delay          : %.3f ns" [expr {$per - $wns}]]
puts [format "   -> Fmax of the 25 MHz domain : %.1f MHz" $fmax]
if {$wns >= 0 && $whs >= 0} {
    puts "   TIMING MET"
} else {
    puts "   *** TIMING NOT MET - see reports/timing_summary.rpt ***"
}
puts "   bitstream: [glob -nocomplain $proj_dir/*.runs/impl_1/*.bit]"
puts "   reports  : $proj_dir/reports/"
puts ""
puts " Next: source tcl/program.tcl   to download it to the board"
puts "=============================================================="
