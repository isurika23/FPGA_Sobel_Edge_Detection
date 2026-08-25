#=====================================================================
# run_sims.tcl - run the whole testbench suite from the Vivado Tcl
#                console and print a PASS/FAIL summary table.
#
#   cd D:/Projects/HDL_project/sobel_edge_detection
#   source tcl/run_sims.tcl
#
# Simulation is BEHAVIOURAL by default and does not depend on
# synthesis having run - it elaborates the RTL directly.
#
#---------------------------------------------------------------------
# OPTIONS  (set these before sourcing this file)
#
#   set ::SOBEL_TBS {tb_sobel_core tb_window_3x3}
#       run only the named testbenches instead of all of them
#
#   set ::SOBEL_SKIP_SLOW 1
#       skip tb_top_system and tb_top_testpattern, which each simulate
#       several source frames plus whole VGA frames and take a few
#       minutes in xsim
#
#   set ::SOBEL_SIM_MODE post-synthesis
#       run a post-synthesis functional simulation instead of a
#       behavioural one (requires synth_1 to have completed).
#       NOTE: tb_top_system reaches into the DUT hierarchy
#       (dut.clk25, dut.von_d); those nets do not survive synthesis,
#       so that testbench is behavioural-only and is skipped here.
#=====================================================================

set proj_dir  [file normalize [file dirname [info script]]/..]
set proj_name [get_property NAME [current_project]]

#---------------------------------------------------------------------
# Locate the simulator's working directory.
#
# [current_sim] has no DIRECTORY property in Vivado 2018.1, so the
# path is reconstructed from the known layout instead.  Several
# candidates are tried because the "xsim" leaf directory only exists
# in 2017.3 and later, and post-synthesis runs live elsewhere again.
#---------------------------------------------------------------------
proc sim_rundir {proj_dir proj_name mode} {
    set base $proj_dir/$proj_name.sim/sim_1
    if {$mode eq "behavioral"} {
        set cands [list $base/behav/xsim $base/behav]
    } else {
        set cands [list $base/synth/func/xsim $base/synth/func \
                        $base/behav/xsim     $base/behav]
    }
    foreach c $cands {
        if {[file isdirectory $c]} { return $c }
    }
    return ""
}

#------------------------------------------------------- which testbenches
set all_tbs {
    tb_sobel_core
    tb_window_3x3
    tb_ov7670_capture
    tb_sccb_master
    tb_vga_timing
    tb_test_pattern
    tb_image_pipeline
    tb_top_testpattern
    tb_top_system
}

if {[info exists ::SOBEL_TBS]} {
    set tbs $::SOBEL_TBS
} else {
    set tbs $all_tbs
}

set sim_mode "behavioral"
if {[info exists ::SOBEL_SIM_MODE]} { set sim_mode $::SOBEL_SIM_MODE }

if {[info exists ::SOBEL_SKIP_SLOW] && $::SOBEL_SKIP_SLOW} {
    foreach slow {tb_top_system tb_top_testpattern} {
        set tbs [lsearch -all -inline -not -exact $tbs $slow]
    }
}
if {$sim_mode ne "behavioral"} {
    foreach hier {tb_top_system tb_top_testpattern} {
        if {[lsearch -exact $tbs $hier] >= 0} {
            puts "NOTE: skipping $hier - it uses hierarchical"
            puts "      references that do not survive synthesis."
            set tbs [lsearch -all -inline -not -exact $tbs $hier]
        }
    }
}

#--------------------------------------------- test image for tb_image_pipeline
if {[lsearch -exact $tbs tb_image_pipeline] >= 0} {
    if {![file exists $proj_dir/sim/test_image.mem]} {
        puts ""
        puts "WARNING: sim/test_image.mem not found - skipping tb_image_pipeline."
        puts "         Create it first with:"
        puts "           python scripts/gen_test_image.py --width 64 --height 64 \\"
        puts "                  --out sim/test_image.mem"
        puts "           python scripts/sobel_reference.py --input sim/test_image.mem \\"
        puts "                  --width 64 --height 64 --mag-out sim/ref_mag.mem \\"
        puts "                  --edge-out sim/ref_edge.mem"
        puts ""
        set tbs [lsearch -all -inline -not -exact $tbs tb_image_pipeline]
    }
}

#--------------------------------------------------------------- run them
# launch_simulation normally auto-runs for xsim.simulate.runtime (1000 ns
# by default).  Set it to 0 so nothing executes until the memory files
# are in place - $readmemh happens at time 0 and would otherwise miss
# them.
set old_runtime {}
catch {set old_runtime [get_property xsim.simulate.runtime [get_filesets sim_1]]}
set_property -name {xsim.simulate.runtime} -value {0ns} -objects [get_filesets sim_1]

set results [list]

foreach tb $tbs {
    puts ""
    puts "=============================================================="
    puts " Running $tb  ($sim_mode)"
    puts "=============================================================="

    set_property top $tb [get_filesets sim_1]
    set_property top_lib xil_defaultlib [get_filesets sim_1]

    # tb_image_pipeline takes its file names from plusargs, so it does
    # not matter what the simulator's working directory turns out to
    # be.  Forward slashes: xsim does not like backslashes here.
    if {$tb eq "tb_image_pipeline"} {
        set d [string map {\\ /} $proj_dir]
        set_property -name {xsim.simulate.xsim.more_options} \
            -value "-testplusarg image=$d/sim/test_image.mem \
                    -testplusarg mag=$d/sim/sobel_mag.mem \
                    -testplusarg edge=$d/sim/sobel_edge.mem" \
            -objects [get_filesets sim_1]
    } else {
        catch {set_property -name {xsim.simulate.xsim.more_options} \
                   -value {} -objects [get_filesets sim_1]}
    }

    update_compile_order -fileset sim_1

    set verdict "ERROR"

    if {[catch {
        if {$sim_mode eq "behavioral"} {
            launch_simulation
        } else {
            launch_simulation -mode $sim_mode -type functional
        }

        # belt and braces: also drop the memory files into the run
        # directory, in case the plusargs are not picked up
        set rundir [sim_rundir $proj_dir $proj_name $sim_mode]
        if {$rundir ne ""} {
            foreach m [glob -nocomplain $proj_dir/sim/*.mem] {
                catch {file copy -force $m $rundir}
            }
        }

        run all
    } msg]} {
        puts "ERROR while running $tb: $msg"
    }

    catch {close_sim}

    # read the verdict out of the simulator log
    set rundir [sim_rundir $proj_dir $proj_name $sim_mode]
    if {$rundir ne "" && [file exists $rundir/simulate.log]} {
        set fh [open $rundir/simulate.log r]
        set log [read $fh]
        close $fh
        if {[string match "*ALL TESTS PASSED*" $log]} {
            set verdict "PASS"
        } elseif {[string match "*FAILURE*" $log]} {
            set verdict "FAIL"
        } elseif {[string match "*image processed*" $log]} {
            set verdict "RAN"     ;# tb_image_pipeline just dumps results
        }
        # anything the testbench wrote into the run directory
        foreach out {sobel_mag.mem sobel_edge.mem} {
            if {[file exists $rundir/$out]} {
                catch {file copy -force $rundir/$out $proj_dir/sim/$out}
            }
        }
    } else {
        puts "NOTE: could not locate simulate.log under"
        puts "      $proj_dir/$proj_name.sim/sim_1/ - verdict unknown."
    }
    lappend results [list $tb $verdict]
}

# restore the original settings
if {$old_runtime ne {}} {
    catch {set_property -name {xsim.simulate.runtime} -value $old_runtime \
            -objects [get_filesets sim_1]}
}
catch {set_property -name {xsim.simulate.xsim.more_options} -value {} \
        -objects [get_filesets sim_1]}

#--------------------------------------------------------------- summary
puts ""
puts "=============================================================="
puts " SIMULATION SUMMARY  ($sim_mode)"
puts "=============================================================="
set failed 0
foreach r $results {
    set tb [lindex $r 0]
    set v  [lindex $r 1]
    puts [format "   %-20s %s" $tb $v]
    if {$v ne "PASS" && $v ne "RAN"} { incr failed }
}
puts "=============================================================="
if {$failed == 0} {
    puts " All testbenches reported success."
} else {
    puts " $failed testbench(es) did not pass - scroll up for details."
}

if {[lsearch -exact $tbs tb_image_pipeline] >= 0} {
    puts ""
    puts " tb_image_pipeline wrote its results into sim/.  Compare them"
    puts " against the NumPy golden model with:"
    puts "   python scripts/compare_output.py --width 64 --height 64 \\"
    puts "          --sim sim/sobel_mag.mem  --ref sim/ref_mag.mem \\"
    puts "          --sim-edge sim/sobel_edge.mem --ref-edge sim/ref_edge.mem"
}
puts "=============================================================="
