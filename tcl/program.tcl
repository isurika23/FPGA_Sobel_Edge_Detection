#=====================================================================
# program.tcl - download the bitstream to the Basys 3 over USB-JTAG
#
#   Vivado Tcl Console:  source tcl/program.tcl
#
# Assumes implementation has finished and produced a .bit file - run
# tcl/build_all.tcl first if it has not.
#
# VERSION NOTE
# The hardware-manager commands were renamed in Vivado 2019.1:
#     2018.x and earlier : open_hw   / close_hw
#     2019.1 and later   : open_hw_manager / close_hw_manager
# This script detects which set exists rather than assuming, so it
# works on both.
#
# This programs the FPGA's volatile configuration memory: the design is
# lost at power-off.  To make it survive a power cycle see the SPI
# flash section at the end of this file.
#=====================================================================

set proj_dir  [file normalize [file dirname [info script]]/..]
set proj_name [get_property NAME [current_project]]

#------------------------------------------------------- find the bitstream
set bit [glob -nocomplain $proj_dir/$proj_name.runs/impl_1/*.bit]
if {[llength $bit] == 0} {
    error "No .bit file in $proj_name.runs/impl_1/ - run 'source tcl/build_all.tcl' first."
}
set bit [lindex $bit 0]
puts "Bitstream: $bit"
puts "Built    : [clock format [file mtime $bit] -format {%Y-%m-%d %H:%M:%S}]"

#------------------------------------------------------- version shims
proc hw_open {} {
    if {[llength [info commands open_hw_manager]] > 0} {
        open_hw_manager
    } else {
        open_hw
    }
}
proc hw_close {} {
    if {[llength [info commands close_hw_manager]] > 0} {
        catch {close_hw_manager}
    } else {
        catch {close_hw}
    }
}

#------------------------------------------------------- connect
# Opening an already-open manager, or connecting an already-connected
# server, is an error rather than a no-op - hence the catches.
catch {hw_open}

set server_ok 1
if {[catch {connect_hw_server} msg]} {
    if {[string match "*already*" $msg]} {
        puts "hw_server: already connected"
    } else {
        set server_ok 0
        puts "connect_hw_server FAILED: $msg"
    }
}

set targets [get_hw_targets -quiet]

if {[llength $targets] == 0} {
    puts ""
    puts "=============================================================="
    puts " NO JTAG TARGET FOUND"
    puts "=============================================================="
    puts "  hw_server connected : [expr {$server_ok ? {yes} : {NO}}]"
    puts "  hw servers          : [get_hw_servers -quiet]"
    puts "  hw targets          : (none)"
    puts ""
    puts " The board being powered (POWER LED lit) only proves the USB"
    puts " cable carries 5 V.  A JTAG target additionally needs the USB"
    puts " DATA lines and a driver, so the usual causes are, in order:"
    puts ""
    puts " 1. CHARGE-ONLY USB CABLE.  Very common - many micro-USB"
    puts "    cables sold with phones/power banks have power wires only."
    puts "    The board powers up and looks fine but never enumerates."
    puts "    Swap in a cable you have used for DATA before."
    puts ""
    puts " 2. WRONG PORT.  The programming port is the micro-USB J4"
    puts "    marked PROG, next to the power switch.  The full-size"
    puts "    USB-A socket (J2) is a HOST port for keyboards/mice and"
    puts "    cannot program the board."
    puts ""
    puts " 3. CABLE DRIVERS NOT INSTALLED.  Vivado only installs them"
    puts "    if that box was ticked.  Run, as Administrator:"
    puts "      D:/Installations/vivado/Vivado/2018.1/data/xicom/\\"
    puts "        cable_drivers/nt64/digilent/install_digilent.exe"
    puts "    then unplug and replug the board."
    puts ""
    puts " 4. SOMETHING ELSE HOLDS THE CABLE.  Close any other Vivado,"
    puts "    Vivado Lab, Digilent Adept or serial-terminal window."
    puts ""
    puts " Windows check: Device Manager should show a 'Digilent USB"
    puts " Device' (or two FTDI 'USB Serial Converter A/B' entries)."
    puts " If nothing appears or disappears when you unplug the board,"
    puts " it is cause 1 or 3 above - not a Vivado problem."
    puts "=============================================================="
    hw_close
    return
}

puts "JTAG targets found: $targets"

current_hw_target [lindex [get_hw_targets] 0]
if {[catch {open_hw_target} msg]} {
    if {![string match "*already opened*" $msg]} { error $msg }
}

set dev [lindex [get_hw_devices -quiet xc7a35t*] 0]
if {$dev eq ""} {
    puts "Devices on the chain: [get_hw_devices]"
    hw_close
    error "No xc7a35t on the JTAG chain - is this actually a Basys 3?"
}
current_hw_device $dev
refresh_hw_device -update_hw_probes false $dev

#------------------------------------------------------- program
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
refresh_hw_device $dev

puts ""
puts "=============================================================="
puts " DONE - the FPGA is configured."
puts ""
puts " With all switches DOWN you should now see the internal test"
puts " card on the monitor, with a circle drifting and bouncing."
puts "   SW0 up    -> edge map"
puts "   SW1 up    -> gradient magnitude in grey (with SW0 up)"
puts "   BTNU/BTND -> threshold, shown on LED\[7:0\]"
puts "   LED12 lit  = internal test pattern is driving the pipeline"
puts "   LED14 lit  = MMCM locked"
puts ""
puts " In a camera-free build (USE_CAMERA = 0) SW2 does nothing."
puts "=============================================================="

#---------------------------------------------------------------------
# OPTIONAL: write the bitstream into the board's SPI flash so it
# reloads on power-up.
#
#   set ::SOBEL_FLASH 1
#   source tcl/program.tcl
#
# Move jumper JP1 to "SPI" first, and back to "JTAG" afterwards for
# normal development.  The Basys 3 carries a Spansion S25FL032P:
# 32 Mbit = 4 MByte, hence -size 4.
#
# This path is less travelled than the JTAG one above - if it errors,
# the JTAG programming that already ran is unaffected.
#---------------------------------------------------------------------
if {[info exists ::SOBEL_FLASH] && $::SOBEL_FLASH} {
    puts ">>> Writing SPI flash (takes a minute or two)"
    set mcs $proj_dir/$proj_name.runs/impl_1/[file rootname [file tail $bit]].mcs

    write_cfgmem -force -format MCS -size 4 -interface SPIx4 \
        -loadbit "up 0x00000000 $bit" -file $mcs

    set part [lindex [get_cfgmem_parts {s25fl032p-spi-x1_x2_x4}] 0]
    if {$part eq ""} {
        error "cfgmem part s25fl032p-spi-x1_x2_x4 not found in this Vivado install"
    }
    create_hw_cfgmem -hw_device $dev $part
    set cfgmem [get_property PROGRAM.HW_CFGMEM $dev]
    set_property PROGRAM.BLANK_CHECK  0 $cfgmem
    set_property PROGRAM.ERASE        1 $cfgmem
    set_property PROGRAM.CFG_PROGRAM  1 $cfgmem
    set_property PROGRAM.VERIFY       1 $cfgmem
    set_property PROGRAM.FILES [list $mcs] $cfgmem
    set_property PROGRAM.PRM_FILE {} $cfgmem
    create_hw_bitstream -hw_device $dev [get_property PROGRAM.HW_CFGMEM_BITFILE $dev]
    program_hw_devices $dev
    program_hw_cfgmem -hw_cfgmem $cfgmem
    puts ">>> Flash written - power-cycle the board to load from it."
    puts ">>> Remember to move JP1 back to JTAG for normal development."
}
