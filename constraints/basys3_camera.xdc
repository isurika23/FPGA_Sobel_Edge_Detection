##=====================================================================
## basys3_camera.xdc   -   CAMERA BUILD  (USE_CAMERA = 1)
##
## Use with basys3_common.xdc AND basys3_camera_impl.xdc when an
## OV7670 is attached.  Do not enable this at the same time as
## basys3_nocam.xdc - they assign the same package pins.
##=====================================================================

##------------------------------------------------- OV7670 data bus (PMOD JB)
##   JB1 D0   JB2 D1   JB3 D2   JB4 D3   JB7 D4  JB8 D5  JB9 D6  JB10 D7
set_property -dict {PACKAGE_PIN A14 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[0]}]
set_property -dict {PACKAGE_PIN A16 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[1]}]
set_property -dict {PACKAGE_PIN B15 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[2]}]
set_property -dict {PACKAGE_PIN B16 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[3]}]
set_property -dict {PACKAGE_PIN A15 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[4]}]
set_property -dict {PACKAGE_PIN A17 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[5]}]
set_property -dict {PACKAGE_PIN C15 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[6]}]
set_property -dict {PACKAGE_PIN C16 IOSTANDARD LVCMOS33} [get_ports {ov7670_data[7]}]

##------------------------------------------------- OV7670 control (PMOD JC)
set_property -dict {PACKAGE_PIN K17 IOSTANDARD LVCMOS33} [get_ports ov7670_pclk]
set_property -dict {PACKAGE_PIN M18 IOSTANDARD LVCMOS33} [get_ports ov7670_href]
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports ov7670_vsync]
set_property -dict {PACKAGE_PIN P18 IOSTANDARD LVCMOS33} [get_ports ov7670_xclk]
set_property -dict {PACKAGE_PIN L17 IOSTANDARD LVCMOS33} [get_ports ov7670_sioc]
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports ov7670_siod]
set_property -dict {PACKAGE_PIN P17 IOSTANDARD LVCMOS33} [get_ports ov7670_pwdn]
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports ov7670_reset_n]

##------------------------------------------------- pin electricals
## SIOD is an open-drain SCCB line; the breakout usually has no
## external pull-up populated, so use the FPGA's internal one.
set_property PULLUP true [get_ports ov7670_siod]

## With no camera plugged in the inputs would float.  Pull them down so
## an absent camera reads as a clean static 0.
set_property PULLDOWN true [get_ports ov7670_pclk]
set_property PULLDOWN true [get_ports ov7670_href]
set_property PULLDOWN true [get_ports ov7670_vsync]
set_property PULLDOWN true [get_ports {ov7670_data[*]}]

##---------------------------------------------------------------------
## Camera pixel clock
##
## PCLK is 12.5 MHz for a 25 MHz XCLK with CLKRC = 0x01 and COM14
## dividing PCLK by 2.  It is constrained at 25 MHz (40 ns) to match
## the internal clock the BUFGMUX_CTRL selects between, so the capture
## domain is analysed at the same period either way, and so the design
## still closes if CLKRC is changed later.
##---------------------------------------------------------------------
create_clock -period 40.000 -name cam_pclk -waveform {0.000 20.000} [get_ports ov7670_pclk]

## PCLK is asynchronous to the 100 MHz oscillator and the MMCM outputs.
## The only structures that cross are the frame-buffer BRAMs (separate
## read and write ports on separate clocks - safe by construction) and
## the 2-flop synchronisers for reset and the threshold value.
set_clock_groups -asynchronous \
    -group [get_clocks -include_generated_clocks sys_clk_pin] \
    -group [get_clocks cam_pclk]
