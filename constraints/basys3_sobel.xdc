##=====================================================================
## basys3_sobel.xdc  -  SUPERSEDED, INTENTIONALLY EMPTY
##
## This single monolithic constraints file has been split so that a
## camera-free build does not inherit the camera's clock constraints:
##
##   basys3_common.xdc        clock, switches, LEDs, buttons, VGA
##   basys3_nocam.xdc         camera pins only      (USE_CAMERA = 0)
##   basys3_camera.xdc        camera pins + clocks  (USE_CAMERA = 1)
##   basys3_camera_impl.xdc   CLOCK_DEDICATED_ROUTE, impl-only
##
## Select the right combination with:
##     set ::SOBEL_MODE nocam      ;# or camera
##     source tcl/set_build_mode.tcl
##
## This file is left in place only so an existing project that still
## references it does not fail to open.  set_build_mode.tcl removes it
## from the constraints fileset; you can then delete it from disk.
##=====================================================================
