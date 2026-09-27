#=====================================================================
# set_build_mode.tcl - choose between the camera-free and the OV7670
#                      build, setting BOTH the RTL parameter and the
#                      matching constraints in one go.
#
#   set ::SOBEL_MODE nocam       ;# internal test pattern / image ROM
#   set ::SOBEL_MODE camera      ;# live OV7670
#   source tcl/set_build_mode.tcl
#
# Defaults to "nocam" if ::SOBEL_MODE is not set.
#
# Optionally also enable the photograph ROM:
#   set ::SOBEL_IMAGE_ROM 1
#
# The two halves MUST agree.  USE_CAMERA = 1 instantiates a
# BUFGMUX_CTRL on ov7670_pclk, which needs the CLOCK_DEDICATED_ROUTE
# exception in basys3_camera_impl.xdc or place_design fails with
# [Place 30-876].  USE_CAMERA = 0 puts no clock buffer on that pin, so
# the exception must NOT be present or it will report a missing net.
# Setting them together here is what stops the two drifting apart.
#=====================================================================

set proj_dir [file normalize [file dirname [info script]]/..]

set mode "nocam"
if {[info exists ::SOBEL_MODE]} { set mode $::SOBEL_MODE }
if {$mode ne "nocam" && $mode ne "camera"} {
    error "SOBEL_MODE must be 'nocam' or 'camera', got '$mode'"
}

set image_rom 0
if {[info exists ::SOBEL_IMAGE_ROM]} { set image_rom $::SOBEL_IMAGE_ROM }

#--------------------------------------------------------- constraints
# make sure all four files are in the fileset before enabling any
set want {basys3_common.xdc basys3_nocam.xdc
          basys3_camera.xdc basys3_camera_impl.xdc}
foreach x $want {
    if {[llength [get_files -quiet $x]] == 0} {
        add_files -norecurse -fileset constrs_1 $proj_dir/constraints/$x
    }
}

# drop the superseded monolithic file if the project still has it
foreach stale [get_files -quiet basys3_sobel.xdc] {
    remove_files -fileset constrs_1 $stale
    puts "removed superseded basys3_sobel.xdc from the project"
}

proc xdc_enable {name on {synth 1}} {
    set fs [get_files -quiet $name]
    if {[llength $fs] == 0} { return }
    set_property is_enabled $on $fs
    set_property used_in_synthesis      [expr {$on && $synth}] $fs
    set_property used_in_implementation $on $fs
}

xdc_enable basys3_common.xdc      1
if {$mode eq "camera"} {
    xdc_enable basys3_nocam.xdc        0
    xdc_enable basys3_camera.xdc       1
    xdc_enable basys3_camera_impl.xdc  1 0   ;# implementation only
    set use_camera 1
} else {
    xdc_enable basys3_nocam.xdc        1
    xdc_enable basys3_camera.xdc       0
    xdc_enable basys3_camera_impl.xdc  0
    set use_camera 0
}

#------------------------------------------------------- RTL parameters
set generics "USE_CAMERA=$use_camera USE_IMAGE_ROM=$image_rom"
set_property generic $generics [get_filesets sources_1]

# the image ROM needs its .mem file in the project
if {$image_rom} {
    set mem $proj_dir/rtl/test_image_4bit.mem
    if {![file exists $mem]} {
        error "USE_IMAGE_ROM=1 but rtl/test_image_4bit.mem is missing.\n\
               Create it with:\n\
               python scripts/gen_test_image.py --image scripts/photo.jpg \\\n\
                      --width 320 --height 240 --bits 4 --out rtl/test_image_4bit.mem"
    }
    if {[llength [get_files -quiet test_image_4bit.mem]] == 0} {
        add_files -norecurse -fileset sources_1 $mem
    }
    set_property file_type {Memory Initialization Files} \
        [get_files test_image_4bit.mem]
}

update_compile_order -fileset sources_1

#--------------------------------------------------------------- report
puts ""
puts "=============================================================="
puts " BUILD MODE: $mode"
puts "=============================================================="
puts "   generics          : $generics"
puts "   enabled XDC files :"
foreach x $want {
    set fs [get_files -quiet $x]
    if {[llength $fs] == 0} { continue }
    set en  [get_property is_enabled $fs]
    set us  [get_property used_in_synthesis $fs]
    set ui  [get_property used_in_implementation $fs]
    puts [format "      %-24s enabled=%s synth=%s impl=%s" $x $en $us $ui]
}
puts ""
if {$mode eq "nocam"} {
    puts "   No camera required.  SW2 is ignored; the internal test"
    puts "   pattern always drives the pipeline."
    if {$image_rom} {
        puts "   SW3 = 1 shows the photograph from rtl/test_image_4bit.mem."
        puts "   Raise the threshold to ~140 with BTNU - 4-bit storage"
        puts "   makes false contours below that."
    }
} else {
    puts "   OV7670 build.  SW2 = 0 internal pattern, SW2 = 1 camera."
}
puts ""
puts " Next: source tcl/build_all.tcl"
puts "=============================================================="
