# Real-Time Sobel Edge Detection Pipeline on FPGA

**CS4363 — Hardware Description Languages, University of Moratuwa**
Group I — Waduge S.S. (220673K), Gunasekara T.I.U. (220192J)

A complete camera-to-display Sobel edge-detection pipeline implemented
entirely in hardware on a **Digilent Basys 3** (Xilinx Artix-7
`xc7a35tcpg236-1`), with an **OV7670** camera on the PMOD headers and
live **VGA** output at 640×480 @ 60 Hz.

---

## 1. What it does

```
 OV7670  ──► SCCB config ──► capture FSM ──► RGB565→gray ──┬──► frame buffer (gray)  ──┐
 (QVGA,                        [PCLK domain]               │                           │
  RGB565)                                                  ▼                           ▼
                                            2× BRAM line buffers               VGA controller ──► monitor
                                                          │                       [25 MHz]
                                                          ▼                           ▲
                                                 3×3 window generator                 │
                                                          │                           │
                                                          ▼                           │
                                            pipelined Sobel core (Gx, Gy)             │
                                            |Gx|+|Gy|, threshold                      │
                                                          │                           │
                                                          └──► frame buffer (edge) ───┘
```

The convolution **never waits for a whole frame**. It works from two
BRAM line buffers holding the previous two image rows, so a new output
pixel is produced every clock once the pipeline is full — the parallel
processing advantage the proposal set out to demonstrate.

The two frame buffers exist only to cross from the free-running camera
clock (PCLK) to the free-running VGA pixel clock; they are not part of
the convolution.

## 2. Board controls

| Control | Function |
|---|---|
| `SW0` | `0` = raw grayscale camera feed, `1` = Sobel output |
| `SW1` | with `SW0=1`: `0` = binary edge map, `1` = raw gradient magnitude in grey levels |
| `SW2` | `0` = **internal test pattern** (no camera needed), `1` = live OV7670 |
| `SW3` | with `SW2=0` and the image ROM built in: `1` = photograph instead of the generated card |
| `BTNU` | threshold **+ 4** |
| `BTND` | threshold **− 4** |
| `BTNC` | system reset |
| `LED[7:0]` | current threshold (default 60) |
| `LED12` | internal test pattern is driving the pipeline |
| `LED13` | SCCB acknowledge missing — camera not responding |
| `LED14` | MMCM locked |
| `LED15` | camera configuration finished |

## 3. Running without a camera

**`SW2 = 0` is the power-up default**, so a freshly programmed board
shows moving video on the monitor with nothing plugged into the PMOD
headers at all. You need only the board, the USB cable and a VGA
monitor.

`rtl/test_pattern_gen.v` generates a QVGA test card internally and
feeds it into the pipeline at exactly the point the camera would, so
the frame buffer, line buffers, 3×3 window, Sobel core and VGA output
are all exercised — this is a real end-to-end run, not a bypass.

The card contains one of everything the operator has to handle:

| Feature | What it demonstrates |
|---|---|
| Gentle background gradient | A real gradient that should stay **below** threshold — proves thresholding does something |
| Large bright rectangle | Long clean horizontal and vertical edges |
| Filled circle, moving and bouncing | Curved edges, and proof the picture is **live** rather than a frozen buffer |
| Checkerboard | Dense edges in both directions |
| Diagonal bar | The case where `\|Gx\|+\|Gy\|` over-estimates versus a true magnitude |

What to do:

1. Program the board. With all switches down you should see the
   grayscale test card, with the circle drifting and bouncing.
   `LED12` confirms the internal source is active.
2. Flip `SW0` up — the picture becomes a white-on-black edge map:
   rectangle outline, circle outline, checkerboard, diagonal. The
   background gradient should stay black.
3. Turn the threshold down with `BTND` until the background starts
   breaking up into noise, then back up with `BTNU`. `LED[7:0]` shows
   the value. This is the most convincing thing to demo — it makes the
   threshold's effect immediately visible.
4. Flip `SW1` up (with `SW0` up) to see the raw gradient magnitude as
   grey levels instead of the binary map — useful for telling "the
   gradient is wrong" apart from "the threshold is wrong".

### Putting your own photograph on the screen

The generator can also play out a real image baked into Block RAM at
build time. It is off by default because it costs about 9 BRAM36.

```bash
# paths are relative to where you run the command from, so from the
# project root a photo sitting in scripts/ is scripts/photo.jpg
python scripts/gen_test_image.py --image scripts/photo.jpg \
       --width 320 --height 240 --bits 4 --out rtl/test_image_4bit.mem
```

Then build with the ROM enabled — in the Vivado Tcl console:

```tcl
set ::SOBEL_MODE nocam
set ::SOBEL_IMAGE_ROM 1
source tcl/set_build_mode.tcl
source tcl/build_all.tcl
```

`set_build_mode.tcl` adds the `.mem` to the project with the right
file type and sets the generic; it stops with a clear message if the
file is missing.

`SW3 = 1` then shows the photograph instead of the generated card, and
`SW0` switches between it and its edge map.

**Raise the threshold when using the ROM.** Four bits per pixel means
grey levels are 17 apart, so a smooth gradient crossing one nibble
boundary produces `|Gx| = 4 x 17 = 68` — above the default threshold of
60. The result is false contour lines through skies, skin and other
smooth areas. Measured on `scripts/photo.jpg`:

| Threshold | 8-bit source | 4-bit ROM |
|---|---|---|
| 60 | 33.4 % edge pixels | **50.6 %** |
| 100 | 21.8 % | 32.2 % |
| 140 | 15.0 % | **14.9 %** |
| 200 | 9.3 % | 11.6 % |

By ~140 the quantization contours are gone and the ROM matches the
8-bit result. So press `BTNU` about 20 times from the default, or
change the reset value of `threshold` in `top_sobel.v` to `8'd140`
before building. `doc/edges_thresholds.png` shows the same photo at
thresholds 30, 60, 100 and 160 — the difference is dramatic.

This is a property of the 4-bit storage, not of the Sobel core: the
simulation flow below runs the full 8-bit image through the identical
arithmetic and does not suffer from it.

If you would rather run a full 8-bit photograph through the *exact*
same arithmetic without spending any BRAM, use the simulation flow in
section 7 instead — it is bit-exact against a NumPy model and gives you
a PNG of the result.

### When the camera arrives

Flip `SW2` to 1. A `BUFGMUX_CTRL` switches the pipeline clock from the
internal 25 MHz to the camera's PCLK; the XDC pulls PCLK down so an
absent camera looks like a static low and the switch is glitchless in
both directions. `LED15` lights when the SCCB register table has been
sent, and `LED13` lights if the camera never acknowledged — see
section 4.

## 4. Wiring the OV7670

Camera on **PMOD JB** (data bus) and **PMOD JC** (control/sync).
Full pin assignments are in `constraints/basys3_sobel.xdc`.

| OV7670 pin | Basys3 | Package pin |
|---|---|---|
| D0–D3 | JB1–JB4 | A14, A16, B15, B16 |
| D4–D7 | JB7–JB10 | A15, A17, C15, C16 |
| PCLK | JC1 | K17 |
| HREF | JC2 | M18 |
| VSYNC | JC3 | N17 |
| XCLK | JC4 | P18 |
| SIOC | JC7 | L17 |
| SIOD | JC8 | M19 |
| PWDN | JC9 | P17 |
| RESET | JC10 | R18 |
| 3V3 / GND | PMOD power pins | — |

Notes:
* The OV7670 is a 3.3 V part and the Basys3 PMODs are 3.3 V, so no
  level shifting is needed.
* `SIOD` is open-drain, driven through an explicit `IOBUF` in
  `top_sobel.v`. The XDC enables the FPGA's internal pull-up
  (`set_property PULLUP true`), which is enough for short jumpers; if
  configuration is unreliable, add an external 4.7 kΩ pull-up to 3V3
  on both `SIOD` and `SIOC`. The master reads the line back during the
  acknowledge bits and reports a non-responding camera on `LED13`.
* Keep the jumper wires short — `PCLK` is a 12.5 MHz clock on a
  flying lead.

## 5. Repository layout

```
rtl/                    synthesisable Verilog
  clk_gen.v             100 MHz -> 25 MHz MMCM (pixel clock + camera XCLK)
  sccb_master.v         write-only SCCB (I2C-like) master
  ov7670_registers.v    power-up register table (QVGA, RGB565)
  ov7670_config.v       walks the table, drives the SCCB master
  ov7670_capture.v      VSYNC/HREF/PCLK pixel-capture FSM
  rgb565_to_gray.v      BT.601 luminance conversion
  line_buffer.v         one image row of BRAM delay
  window_3x3.v          2 line buffers + shift regs -> 3x3 window
  sobel_core.v          pipelined Gx/Gy, |Gx|+|Gy|, threshold
  frame_buffer.v        dual-clock simple dual-port BRAM (CDC)
  vga_timing.v          640x480 @ 60 Hz timing generator
  test_pattern_gen.v    internal video source for camera-free demos
  debounce.v            push-button debounce
  top_sobel.v           top level / system integration

sim/                    testbenches (see section 6)
constraints/            split by build mode - see section 6
  basys3_common.xdc     clock, switches, LEDs, buttons, VGA
  basys3_nocam.xdc      camera pins only       (USE_CAMERA = 0)
  basys3_camera.xdc     camera pins + clocks   (USE_CAMERA = 1)
  basys3_camera_impl.xdc  CLOCK_DEDICATED_ROUTE, implementation only
scripts/                Python golden model + test-image tools
tcl/                    Vivado automation
  add_sources.tcl       populate the project with RTL/XDC/testbenches
  set_build_mode.tcl    switch between the camera-free and OV7670 build
  build_all.tcl         synthesis, implementation, bitstream, reports
  program.tcl           download to the board (optionally to SPI flash)
  run_sims.tcl          run the whole testbench suite
doc/                    architecture and verification notes
```

## 6. Building in Vivado

The project `sobel_edge_detection.xpr` targets `xc7a35tcpg236-1`
(Basys3 board part). To populate it:

```tcl
# Vivado Tcl Console, with the project open
cd D:/Projects/HDL_project/sobel_edge_detection
source tcl/add_sources.tcl     ;# add RTL, XDC and testbenches
source tcl/build_all.tcl       ;# synth + impl + bitstream + reports
```

`build_all.tcl` writes the area and timing reports the proposal asks
for into `reports/` and prints whether timing was met.

### Getting it onto the board

Synthesis alone produces nothing you can run — you need implementation
and a bitstream, then a download over USB-JTAG:

```tcl
source tcl/add_sources.tcl   ;# only after adding/removing source files
source tcl/build_all.tcl     ;# synth -> impl -> write_bitstream -> reports
source tcl/program.tcl       ;# download to the board
```

### Build modes

The design builds in one of two configurations, and **the RTL
parameter and the constraints must agree**. `tcl/set_build_mode.tcl`
sets both together, which is the point of it — setting one by hand
without the other is what causes `[Place 30-876]`.

```tcl
set ::SOBEL_MODE nocam      ;# camera-free (the default)
set ::SOBEL_IMAGE_ROM 1     ;# optional: also bake in the photograph
source tcl/set_build_mode.tcl
source tcl/build_all.tcl
```

| | `nocam` (default) | `camera` |
|---|---|---|
| `USE_CAMERA` | 0 | 1 |
| Capture clock | internal 25 MHz, direct | `BUFGMUX_CTRL`, SW2 selects |
| Constraints | `common` + `nocam` | `common` + `camera` + `camera_impl` |
| `ov7670_pclk` | ordinary unused input | drives a clock buffer |
| Camera needed | no | yes |

**Why the split matters.** In `camera` mode PCLK drives a clock
buffer, and because JC1 = pin **K17** is the N side of an MRCC pair,
that needs a `CLOCK_DEDICATED_ROUTE FALSE` exception or placement
fails. In `nocam` mode no `BUFGMUX_CTRL` is instantiated at all, so
PCLK drives nothing, K17 never reaches the clock placer, and the
problem cannot arise — which is why the camera-free build needs *no*
exception, and would emit a "no such net" warning if it had one.

The camera pins are still assigned in `nocam` mode. The ports exist on
the top level either way, and unconstrained ports fail Vivado's
UCIO/NSTD checks at bitstream time. Pinning them to their real final
locations costs nothing and means nothing moves later.

**That exception belongs in an implementation-only file.** The net it
names is created *by* synthesis, so applying it during synthesis gives
`CRITICAL WARNING: [Common 17-55] 'set_property' expects at least one
object`. Guarding it with an `if` is worse — XDC is a restricted Tcl
subset that rejects control flow outright:

```
CRITICAL WARNING: [Designutils 20-1307] Command 'if' is not supported
in the xdc constraint file
```

and the whole block is silently discarded, so the placer error comes
straight back. `basys3_camera_impl.xdc` carries it with
`used_in_synthesis false` instead, which is the correct mechanism.

Or from the GUI: **Generate Bitstream**, then **Open Hardware Manager
→ Open Target → Auto Connect → Program Device**, selecting
`sobel_edge_detection.runs/impl_1/top_sobel.bit`.

Before plugging in: board powered on, USB cable in the **PROG** port,
and jumper **JP1 on JTAG**.

#### Windows 11: "A driver cannot load on this device" (ftdibus.sys)

Vivado 2018.1 ships an FTDI driver that predates Windows 11's
**Memory Integrity** (Core Isolation / HVCI), which refuses to load
drivers that are not HVCI-compatible. The board powers up normally,
Windows never enumerates it, and `program.tcl` reports
`hw servers: localhost:3121` with `hw targets: (none)`.

The POWER LED being lit proves nothing here — it only shows the cable
carries 5 V. Enumeration needs the data lines *and* a loadable driver.

Either install a modern driver — **Digilent Adept 2 Runtime**, or the
current FTDI CDM package from ftdichip.com — which lets you keep
Memory Integrity on; or turn Memory Integrity off:

> Windows Security → Device security → Core isolation details →
> Memory integrity → **Off** → reboot

If an old FTDI driver is already installed, remove it first in Device
Manager (right-click the device → *Uninstall device* → tick *Delete
the driver software for this device*), then unplug and replug.

Anything that changes the hardware — editing RTL, editing the XDC,
regenerating `rtl/test_image_4bit.mem`, or flipping `USE_IMAGE_ROM` —
means running `build_all.tcl` and `program.tcl` again. Changing a
*switch* does not; those are read live by the running design.

Programming this way is volatile: the design is lost at power-off. To
have it reload automatically, move **JP1 to SPI** and run:

```tcl
set ::SOBEL_FLASH 1
source tcl/program.tcl
```

## 7. Verification

The testbenches map one-to-one onto the proposal's testing plan.

| Testbench | Proposal section | What it proves |
|---|---|---|
| `tb_sobel_core.v` | 5.1 | Kernel arithmetic against hand-computed values: flat field, vertical/horizontal/diagonal edges, impulse, threshold behaviour |
| `tb_image_pipeline.v` | 5.1 | Whole image streamed through line buffers + core, compared **pixel-by-pixel** with a NumPy golden model |
| `tb_sccb_master.v` | 5.2 | A bus monitor reconstructs the 27-bit 3-phase SCCB write and checks START/STOP conditions |
| `tb_ov7670_capture.v` | 5.2 | Capture FSM against a behavioural OV7670 model: pixel count, addresses, byte re-assembly |
| `tb_window_3x3.v` | 5.3 | Every emitted 3×3 window matches the expected neighbourhood; border handling produces exactly (W−2)(H−2) windows |
| `tb_vga_timing.v` | 5.4 | 800×525 raster, 96-clock hsync, 307 200 active pixels, 59.52 Hz |
| `tb_test_pattern.v` | — | Internal video source: one frame_start per frame, correct pixel count and addresses, and that the picture actually *changes* between frames |
| `tb_top_system.v` | 5.4 | Full system, camera path (`SW2=1`): camera model → VGA frame grab, checks edges appear, 2×2 pixel replication is aligned, threshold default |
| `tb_top_testpattern.v` | 5.4 | Full system, camera-free path (`SW2=0`): the exact configuration a freshly programmed board comes up in, checked in both display modes |
| `tcl/build_all.tcl` | 5.5 | Area / timing / power reports |

### Running everything

**In the Vivado Tcl console.** Simulation is *behavioural* — it
elaborates the RTL directly and does not require synthesis to have run.

```tcl
cd D:/Projects/HDL_project/sobel_edge_detection

# one-off: generate the test image tb_image_pipeline reads
exec python scripts/gen_test_image.py  --width 64 --height 64 --out sim/test_image.mem
exec python scripts/sobel_reference.py --input sim/test_image.mem --width 64 --height 64 \
     --mag-out sim/ref_mag.mem --edge-out sim/ref_edge.mem

source tcl/run_sims.tcl
```

It runs each testbench in turn and prints a summary table:

```
 SIMULATION SUMMARY  (behavioral)
==============================================================
   tb_sobel_core        PASS
   tb_window_3x3        PASS
   ...
```

Options — set these *before* sourcing the script:

```tcl
set ::SOBEL_TBS {tb_sobel_core tb_window_3x3}  ;# run only these
set ::SOBEL_SKIP_SLOW 1                        ;# skip tb_top_system
set ::SOBEL_SIM_MODE post-synthesis            ;# post-synth functional sim
```

Three details the script handles that catch people out:

* `$readmemh` resolves a bare filename against the **simulator's**
  working directory (`sobel_edge_detection.sim/sim_1/behav/xsim`), not
  the project directory. `tb_image_pipeline` therefore takes its file
  names from plusargs — `+image=`, `+mag=`, `+edge=` — which the
  script sets to absolute paths, so the working directory stops
  mattering. It also copies `sim/*.mem` into the run directory as a
  fallback.
* `launch_simulation` normally auto-runs for 1000 ns, which would be
  *before* those files arrive. The script sets `xsim.simulate.runtime`
  to `0ns` for the duration and restores it at the end.
* `[current_sim]` has **no `DIRECTORY` property** in Vivado 2018.1, so
  the run directory is reconstructed from the known project layout
  instead (needed to read each run's `simulate.log` for the verdict).

To run a single testbench by hand instead:

```tcl
set_property top tb_sobel_core [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation
run all
close_sim
```

Or from the GUI: **Sources → Simulation Sources**, right-click a
testbench → *Set as Top*, then **Run Simulation → Run Behavioral
Simulation**.

Finally, check the image-pipeline result against the golden model:

```bash
python scripts/compare_output.py --width 64 --height 64 \
       --sim sim/sobel_mag.mem  --ref sim/ref_mag.mem \
       --sim-edge sim/sobel_edge.mem --ref-edge sim/ref_edge.mem
```

**With open-source tools** (Icarus Verilog + Python/NumPy, no licence
needed) the whole suite including that comparison is one command:

```bash
bash scripts/run_icarus.sh
```

Post-implementation results (camera-free build, Vivado 2018.1):

| | |
|---|---|
| Slice LUTs | 658 / 20 800 (3.2 %) |
| Slice registers | 599 / 41 600 (1.4 %) |
| Block RAM | 28.5 / 50 tiles (57 %) |
| DSP48E1 | 3 / 90 (3.3 %) |
| Worst negative slack | **+26.909 ns — timing met** |
| Fmax of the 25 MHz domain | ≈ 76 MHz |

The Sobel core itself is 53 LUT / 94 FF and **zero DSP**; the two line
buffers that feed it are **2 RAMB18 tiles**. Almost all the Block RAM
is the two frame buffers, which exist only for clock-domain crossing.
See `doc/architecture.md` section 4 for the full breakdown.

Current status of the suite:

```
tb_sobel_core     : ALL TESTS PASSED
tb_window_3x3     : ALL TESTS PASSED   (140/140 windows on a 16x12 frame)
tb_ov7670_capture : ALL TESTS PASSED
tb_sccb_master    : ALL TESTS PASSED
tb_vga_timing     : ALL TESTS PASSED   (59.52 Hz, 307200 active pixels)
tb_test_pattern   : ALL TESTS PASSED
image pipeline    : 76800/76800 pixels match the NumPy model at 320x240
tb_top_system     : ALL TESTS PASSED
tb_top_testpattern: ALL TESTS PASSED   (17876 edge pixels from the test card)
```

### The golden model

`scripts/sobel_reference.py` reproduces `sobel_core.v` **bit-exactly**
— same integer arithmetic, same `|Gx| + |Gy|` approximation, same
zeroed border — so the comparison is exact rather than approximate.

```bash
python scripts/gen_test_image.py  --width 320 --height 240 --out test_image.mem
python scripts/sobel_reference.py --input test_image.mem --width 320 --height 240
# ... run tb_image_pipeline ...
python scripts/compare_output.py  --width 320 --height 240
```

`gen_test_image.py` can also convert a real photo:

```bash
python scripts/gen_test_image.py --image photo.jpg --width 320 --height 240
```

## 8. Design notes

**Resolution.** The camera runs at QVGA (320×240) and each stored pixel
is drawn as a 2×2 block to fill the 640×480 VGA raster. This keeps both
frame buffers comfortably inside the XC7A35T's 1 800 Kb of BRAM
(8-bit gray ≈ 614 kbit, 8-bit edge/magnitude word ≈ 614 kbit) while
still using the full screen.

**Line-buffer latency.** `line_buffer.v` has a registered output, so its
latency is `LINE_LEN + 1` clocks. `window_3x3.v` therefore instantiates
the buffers with `LINE_LEN = IMG_W - 1` to obtain a delay of exactly one
image row. This is the single easiest thing to get wrong in the whole
design and is checked directly by `tb_window_3x3.v`.

**Gradient magnitude.** `|Gx| + |Gy|` is used instead of
`sqrt(Gx² + Gy²)`, as the proposal specifies. It over-estimates
diagonal edges by up to ~41 % but costs three adders instead of a
multiplier and a square root, and the threshold absorbs the difference.

**Clock domain crossing.** The only crossings are the two frame-buffer
BRAMs (structurally safe: independent read and write ports on separate
clocks) and two 2-flop synchronisers for reset and the threshold value.
The XDC declares `sys_clk_pin` and `cam_pclk` as asynchronous clock
groups so the tools do not try to time paths between them.

**Borders.** The 3×3 window is undefined on the first and last row and
column, so the hardware never writes those pixels and they stay black.
The golden model masks them identically.

**PCLK routing.** `PCLK` arrives on JC1 = package pin **K17**, which is
the N side of a differential clock-capable (MRCC) pair. Vivado will not
drive its dedicated clock route from an N-side pin and `place_design`
fails with `[Place 30-876]`. The P side of that pair (K16) is not
brought out to a PMOD on the Basys3, so the XDC contains

```tcl
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets ov7670_pclk_IBUF]
```

which lets the clock reach its BUFG over general routing. That is safe
here — PCLK is only 12.5 MHz and everything it clocks sits in one
domain, with no timed paths to any other clock (see the
`set_clock_groups` in the XDC). **Do not remove this constraint**; the
design will not place without it.

## 9. Relationship to the reference design

The starting point was Angelo Jacobo's
[`ULX3S_FPGA_Sobel_Edge_Detection_OV7670`](https://github.com/AngeloJacobo/ULX3S_FPGA_Sobel_Edge_Detection_OV7670)
(Lattice ECP5, HDMI output, external SDRAM frame store, Icestudio /
Yosys toolchain). It shares the overall idea and the OV7670 register
approach, but this project is a re-implementation for a different
architecture rather than a port:

| | Reference (ULX3S) | This project (Basys 3) |
|---|---|---|
| FPGA | Lattice ECP5 | Xilinx Artix-7 `xc7a35t` |
| Toolchain | Yosys/nextpnr/Icestudio | Vivado 2018.1 |
| Display | HDMI (TMDS encoder + PLL) | On-board 12-bit VGA |
| Frame store | External SDRAM + controller | On-chip BRAM only |
| Buffering | Both raw and Sobel frames through SDRAM | Two BRAM **line** buffers feed the convolution |
| Convolution | Six dual-port RAMs, split-kernel FSM, async FIFO | Single streaming 3-stage pipeline, 1 pixel/clock |
| Grayscale | Shift-and-add approximation | BT.601 weights |
| Verification | Visual / hardware only | 7 testbenches + bit-exact NumPy golden model |

The SDRAM controller, HDMI/TMDS encoder, PLL wrappers and asynchronous
FIFOs from the reference are not needed here and have no counterpart.

## 10. References

1. A. Jacobo, *FPGA Real-Time and Static Sobel Edge Detection* — https://github.com/AngeloJacobo/FPGA_RealTime_and_Static_Sobel_Edge_Detection
2. T. Chitipolu, *Sobel Edge Detector in Verilog* — https://github.com/tharunchitipolu/sobel-edge-detector
3. *Basys 3 FPGA OV7670 Camera*, FPGA4student.com
4. Digilent Inc., *Basys 3 FPGA Board Reference Manual*
5. OmniVision, *OV7670/OV7171 CMOS VGA CameraChip Implementation Guide*
