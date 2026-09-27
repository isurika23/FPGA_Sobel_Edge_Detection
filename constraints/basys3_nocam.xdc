##=====================================================================
## basys3_nocam.xdc   -   CAMERA-FREE BUILD  (USE_CAMERA = 0)
##
## Use with basys3_common.xdc when running the internal test pattern or
## the image ROM with no OV7670 attached.
##
## The camera package pins are still assigned.  The ports exist on the
## top level whether or not the camera is used, and leaving them
## unconstrained trips Vivado's UCIO/NSTD design-rule checks at
## bitstream time.  Assigning them to their real, final locations costs
## nothing and means nothing moves when the camera arrives.
##
## What this file deliberately does NOT contain - and the whole reason
## it exists as a separate file:
##
##   * no  create_clock on ov7670_pclk
##   * no  set_clock_groups involving it
##   * no  CLOCK_DEDICATED_ROUTE exception
##
## With USE_CAMERA = 0 the top level does not instantiate the
## BUFGMUX_CTRL, so PCLK drives no clock buffer at all.  It is an
## ordinary unused input, K17 never reaches the clock placer, and the
## [Place 30-876] "N side of a differential clock input" error cannot
## occur.  Constraining a non-clock as a clock would instead give a
## clock with no loads and a pile of confusing warnings.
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
