##=====================================================================
## basys3_camera_impl.xdc   -   IMPLEMENTATION ONLY
##
## This file MUST have used_in_synthesis = false.
## tcl/set_build_mode.tcl sets that for you.
##
## WHY IT IS A SEPARATE FILE
## -------------------------
## PCLK arrives on JC1 = package pin K17, which is the N side of a
## differential clock-capable (MRCC) pair.  Vivado will not drive its
## dedicated clock route from an N-side pin, so place_design fails:
##
##   ERROR: [Place 30-876] Port 'ov7670_pclk' is assigned to
##   PACKAGE_PIN 'K17' which can only be used as the N side of a
##   differential clock input.
##
## The P side of that pair (K16) is not brought out to a PMOD on the
## Basys3, so no pin swap avoids it.  The exception below lets the
## clock reach its BUFGMUX_CTRL over general routing instead.
##
## That is safe here: PCLK is 12.5 MHz and everything it clocks sits in
## one domain with no timed paths leaving it (see the set_clock_groups
## in basys3_camera.xdc).  Check the skew in reports/clock_util.rpt.
##
## The net does not exist while SYNTHESIS reads constraints - synthesis
## is what creates it - so applying this during synthesis gives
##   CRITICAL WARNING: [Common 17-55] 'set_property' expects at least
##   one object
## and guarding it with an "if" is worse, because XDC is a restricted
## Tcl subset that rejects control flow outright:
##   CRITICAL WARNING: [Designutils 20-1307] Command 'if' is not
##   supported in the xdc constraint file
## ...which silently discards the constraint and the placer error comes
## straight back.  Marking the file implementation-only is the correct
## mechanism: it is simply never read during synthesis.
##=====================================================================

set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets ov7670_pclk_IBUF]
