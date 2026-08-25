#=====================================================================
# add_sources.tcl
#
# Populates the (empty) Vivado project "sobel_edge_detection" with all
# RTL, constraints and simulation sources.
#
# HOW TO RUN
#   1. Open sobel_edge_detection.xpr in Vivado 2018.1 (or newer)
#   2. Tcl Console:
#        cd D:/Projects/HDL_project/sobel_edge_detection
#        source tcl/add_sources.tcl
#
# Safe to re-run: existing files are simply re-added, not duplicated.
#=====================================================================

set proj_dir [file normalize [file dirname [info script]]/..]
puts "Project directory: $proj_dir"

#---------------------------------------------------------------- RTL
set rtl_files [list \
    $proj_dir/rtl/clk_gen.v          \
    $proj_dir/rtl/debounce.v         \
    $proj_dir/rtl/sccb_master.v      \
    $proj_dir/rtl/ov7670_registers.v \
    $proj_dir/rtl/ov7670_config.v    \
    $proj_dir/rtl/ov7670_capture.v   \
    $proj_dir/rtl/rgb565_to_gray.v   \
    $proj_dir/rtl/line_buffer.v      \
    $proj_dir/rtl/window_3x3.v       \
    $proj_dir/rtl/sobel_core.v       \
    $proj_dir/rtl/frame_buffer.v     \
    $proj_dir/rtl/vga_timing.v       \
    $proj_dir/rtl/test_pattern_gen.v \
    $proj_dir/rtl/top_sobel.v        \
]
add_files -norecurse -fileset sources_1 $rtl_files
set_property top top_sobel [get_filesets sources_1]
update_compile_order -fileset sources_1

#-------------------------------------------------------- constraints
# Four files; which ones are active depends on the build mode and is
# decided by tcl/set_build_mode.tcl, sourced at the end of this script.
foreach x {basys3_common.xdc basys3_nocam.xdc
           basys3_camera.xdc basys3_camera_impl.xdc} {
    if {[llength [get_files -quiet $x]] == 0} {
        add_files -norecurse -fileset constrs_1 $proj_dir/constraints/$x
    }
}
set_property target_constrs_file $proj_dir/constraints/basys3_common.xdc \
    [current_fileset -constrset]

#--------------------------------------------------------- simulation
# NOTE: sim/xilinx_stubs_icarus.v is deliberately NOT added - Vivado
# provides the real MMCME2_BASE / BUFG / ODDR primitives.
set sim_files [list \
    $proj_dir/sim/tb_sobel_core.v     \
    $proj_dir/sim/tb_window_3x3.v     \
    $proj_dir/sim/tb_image_pipeline.v \
    $proj_dir/sim/tb_ov7670_capture.v \
    $proj_dir/sim/tb_sccb_master.v    \
    $proj_dir/sim/tb_vga_timing.v     \
    $proj_dir/sim/tb_test_pattern.v   \
    $proj_dir/sim/tb_top_system.v     \
    $proj_dir/sim/tb_top_testpattern.v \
]
add_files -norecurse -fileset sim_1 $sim_files

# memory-initialisation files: sim/*.mem for tb_image_pipeline, and
# rtl/*.mem for the optional image ROM in test_pattern_gen.v
# (both created by scripts/gen_test_image.py) - added if they exist
foreach mem [concat [glob -nocomplain $proj_dir/sim/*.mem] \
                    [glob -nocomplain $proj_dir/rtl/*.mem]] {
    add_files -norecurse -fileset sim_1 $mem
    set_property file_type {Memory Initialization Files} [get_files $mem]
}

set_property top tb_sobel_core [get_filesets sim_1]
update_compile_order -fileset sim_1

#------------------------------------------------------------ part
set_property part xc7a35tcpg236-1 [current_project]

#------------------------------------------------------------ build mode
# Defaults to the camera-free build so a fresh checkout implements and
# programs successfully with nothing attached to the PMOD headers.
# Override before sourcing this file:  set ::SOBEL_MODE camera
source $proj_dir/tcl/set_build_mode.tcl

puts ""
puts "=============================================================="
puts " Sources added."
puts "   synthesis top : top_sobel"
puts "   simulation top: tb_sobel_core  (change in Sources > Simulation)"
puts ""
puts " Next: source tcl/build_all.tcl   to synthesise + implement"
puts "=============================================================="
