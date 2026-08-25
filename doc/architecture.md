# Architecture and Verification Notes

Companion to `README.md`. This is the material intended for the
project report: module-by-module description, the timing reasoning
behind the line buffers, resource estimates and the verification
argument.

---

## 1. Clock domains

| Domain | Frequency | Source | Contents |
|---|---|---|---|
| `clk` | 100 MHz | Basys3 oscillator (W5) | MMCM input only |
| `clk25` | 25 MHz | `clk_gen` MMCM (×10 ÷40) | VGA timing, frame-buffer read ports, SCCB config, buttons |
| `ov7670_pclk` | 12.5 MHz | Camera, derived from XCLK | Capture FSM, grayscale, line buffers, Sobel core, frame-buffer write ports |

`XCLK` is driven out of the FPGA through an `ODDR` primitive
(`D1=1, D2=0`) so the clock leaves the global clock network cleanly
instead of being routed through general logic.

`PCLK` comes back in on JC1 (package pin **K17**), the N side of an
MRCC pair. Vivado refuses to source the dedicated clock route from an
N-side pin, so `place_design` fails with `[Place 30-876]` unless the
XDC relaxes it:

```tcl
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets ov7670_pclk_IBUF]
```

The P side (K16) is not routed to a PMOD on the Basys3, so there is no
pin swap that avoids this. The clock still reaches a BUFG — only the
path to that BUFG is general routing rather than the dedicated one,
costing some extra insertion delay and skew. At 12.5 MHz, with no
timed paths leaving the domain, that is not a problem; confirm the
figure in `reports/clock_util.rpt` after implementation.

With `CLKRC = 0x01` (internal clock = XCLK/2) and `COM14` set to
divide PCLK by 2, the camera produces PCLK ≈ 12.5 MHz and two bytes
per pixel, i.e. **6.25 M pixels/s** — comfortably under the 25 MHz the
VGA side consumes, so the display always has a complete frame to read.

Crossings between the domains:

1. **Frame buffers.** Simple dual-port BRAM, write port on `pclk`,
   read port on `clk25`. No control signals cross; worst case the
   display shows a torn frame for one refresh, which is invisible at
   60 Hz.
2. **Reset**, `rst_raw → rstp` and `rst_raw → rst25`: 2-flop
   synchronisers.
3. **Threshold**, `clk25 → pclk`: 2-flop synchroniser. The value only
   changes on a debounced button press, thousands of clocks apart, so
   a multi-bit synchroniser without a handshake is safe here.

The XDC declares the two clock trees as asynchronous groups:

```tcl
set_clock_groups -asynchronous \
    -group [get_clocks -include_generated_clocks sys_clk_pin] \
    -group [get_clocks cam_pclk]
```

---

## 2. The line-buffer window — the critical timing detail

`line_buffer.v` is a BRAM used as a circular delay line:

```verilog
always @(posedge clk) if (we) begin
    dout     <= mem[ptr];      // read the old value first
    mem[ptr] <= din;           // then overwrite it
    ptr      <= (ptr == LINE_LEN-1) ? 0 : ptr + 1;
end
```

Because `dout` is **registered**, the latency from `din` to `dout` is
`LINE_LEN + 1` clocks, not `LINE_LEN`:

```
dout(t) = din(t - LINE_LEN - 1)
```

A 3×3 window needs rows exactly `IMG_W` apart, so `window_3x3.v`
instantiates the buffers with `LINE_LEN = IMG_W - 1`. Getting this
wrong shifts every row of the window by one pixel and produces an
edge map that looks *almost* right — which is exactly why
`tb_window_3x3.v` checks each of the nine taps against the expected
neighbourhood rather than eyeballing the picture.

### Alignment

On the clock edge that consumes `din(t)` (column `c`, row `r`):

```
sr0 <- columns c, c-1, c-2 of row r        (bottom row of the window)
sr1 <- the same columns of row r-1         (centre row)
sr2 <- the same columns of row r-2         (top row)
```

so on the *following* clock the window centre is `(r-1, c-1)`, which is
what `cx`/`cy` report. `win_valid` is gated on `col >= 2 && row >= 2`,
giving exactly `(IMG_W-2) × (IMG_H-2)` windows per frame — 75 684 for
320×240, which `tb_image_pipeline.v` asserts.

---

## 3. Sobel core pipeline

```
        stage 1                stage 2            stage 3
  ┌────────────────┐      ┌──────────────┐   ┌──────────────────┐
  │ Gx = (p13+2p23 │      │ |Gx|         │   │ mag = |Gx|+|Gy|  │
  │      +p33)     │ ───► │ |Gy|         │──►│ edge = mag > thr │
  │    - (p11+2p21 │      │              │   │                  │
  │      +p31)     │      └──────────────┘   └──────────────────┘
  │ Gy = ...       │
  └────────────────┘
```

* Latency **3 clocks**, throughput **1 pixel/clock**.
* The ×2 weights are wired shifts, so the whole core is adders — no
  DSP48 slices are used.
* Worst case `|Gx| = 4 × 255 = 1020`, so `|Gx| + |Gy| ≤ 2040` and an
  11-bit magnitude is sufficient; internal sums are 12-bit signed.
* `cx`/`cy` are pushed through matching pipeline registers so a
  result is always paired with the coordinate it belongs to. That is
  what makes the edge frame-buffer write address correct without any
  additional bookkeeping in the top level.

The edge frame buffer stores an 8-bit word per pixel:

| bits | meaning |
|---|---|
| `[7]` | thresholded binary edge |
| `[6:0]` | `magnitude >> 4`, so the raw gradient can be displayed too (`SW1`) |

---

## 4. Resource usage and timing (measured)

Post-implementation results for `xc7a35tcpg236-1`, camera-free build
(`USE_CAMERA = 0`, `USE_IMAGE_ROM = 0`), Vivado 2018.1 defaults.
Regenerate with `tcl/build_all.tcl`; raw reports in `reports/`.

| Resource | Used | Available | Util. |
|---|---|---|---|
| Slice LUTs | 658 | 20 800 | 3.2 % |
| Slice registers | 599 | 41 600 | 1.4 % |
| Block RAM tiles | 28.5 (27 × RAMB36 + 3 × RAMB18) | 50 | **57 %** |
| DSP48E1 | 3 | 90 | 3.3 % |
| MMCM | 1 | 5 | 20 % |
| BUFGCTRL | 1 | 32 | 3.1 % |

### Where it goes

| Block | LUT | FF | BRAM |
|---|---|---|---|
| `fb_edge` (edge frame buffer) | 21 | 1 | **15 × RAMB36** |
| `fb_gray` (grayscale frame buffer) | 16 | 2 | **12 × RAMB36** |
| `win_i` (3×3 window + 2 line buffers) | 132 | 123 | **2 × RAMB18** |
| `sob_i` (Sobel core) | 53 | 94 | 0 — **and 0 DSP** |
| `tp_i` (test pattern generator) | 208 | 170 | 0 (2 DSP) |
| `cfg_i` (SCCB configuration) | 153 | 99 | 0 |

The headline number for the report: **the convolution's entire working
memory is 2 RAMB18 tiles.** The 27 RAMB36 are the two frame buffers,
which exist only to cross clock domains — they are not part of the
algorithm. A design that streamed straight to the display, or used
external memory as the ULX3S reference does, would keep the
convolution and drop almost all of the memory cost.

The Sobel core came in at 53 LUT / 94 FF and, as intended, **zero
DSP48 slices** — the ×2 kernel weights are wired shifts. The three
DSPs that are used belong to the grayscale conversion (one) and the
test card's moving circle (two).

### Timing

| | |
|---|---|
| Worst negative slack (setup) | **+26.909 ns** |
| Worst hold slack | +0.091 ns |
| Critical path delay | 13.091 ns |
| Fmax of the 25 MHz domain | **≈ 76 MHz** |

Timing is met with an enormous margin — the design runs at 25 MHz and
could close at roughly three times that.

**Read the Fmax figure carefully.** Every one of the ten worst setup
paths lies inside `tp_i`, the test-pattern generator: its moving
circle computes `dx² + dy² < r²` and compares in a single cycle. That
is demo-only logic. The convolution pipeline never appears in the
top-ten list at all, so 76 MHz *understates* what the processing chain
itself can do.

`tcl/build_all.tcl` therefore also writes `reports/timing_pipeline.rpt`,
which times only the line buffers, window, Sobel core and frame
buffers. That is the number to quote for the proposal's objective 5
("maximum achievable pixel clock frequency"). If you want the
whole-design figure to reflect the pipeline too, add a pipeline stage
to the circle test in `test_pattern_gen.v` — it has no functional
consequence at 25 MHz.

Adding the optional photograph ROM (`USE_IMAGE_ROM = 1`) costs roughly
9 more RAMB36, taking Block RAM to about 75 %.

## 5. Verification argument

The design is verified bottom-up, so that a failure at any level points
at one module rather than "the picture looks wrong".

1. **Arithmetic** — `tb_sobel_core.v` uses windows whose Gx/Gy can be
   computed by hand (flat field → 0; ideal vertical step → 1020; a
   centre impulse → 0, because the centre weight of both kernels is
   zero). Threshold behaviour is checked from both sides.

2. **Windowing** — `tb_window_3x3.v` streams an image whose pixel value
   *is* its own linear index, so every tap can be checked against a
   closed-form expectation. It also asserts the total window count,
   which catches both missing and spurious border windows.

3. **Whole image** — `tb_image_pipeline.v` streams a real test card
   through the line buffers and the core and dumps the result;
   `scripts/sobel_reference.py` computes the same thing in NumPy with
   identical integer arithmetic; `scripts/compare_output.py` compares
   them pixel by pixel. Result at 320×240: **76 800 / 76 800 exact
   matches** for both the magnitude and the edge map.

4. **Camera protocol** — `tb_sccb_master.v` reconstructs the 27-bit
   3-phase write from the bus itself (rather than from internal
   signals) and verifies START/STOP conditions. A slave model drives
   the acknowledge bits, so the `ack_error` diagnostic is tested both
   with a camera responding and with one absent.
   `tb_ov7670_capture.v` drives the capture FSM from a behavioural
   OV7670 with datasheet-shaped VSYNC/HREF/PCLK timing.

5. **Display** — `tb_vga_timing.v` counts a whole frame: 307 200 active
   pixels, 96-clock hsync, 59.52 Hz.

6. **Integration** — `tb_top_system.v` drives the real top level with a
   camera model showing a bright rectangle and grabs a full VGA frame.
   It checks that edges appear, that the count is plausible (a hollow
   rectangle outline, ~4 400 white pixels), and that **every 2×2 screen
   block is uniform**, which proves the 320×240 → 640×480 address
   scaling is aligned in both axes.

7. **Timing / area** — `tcl/build_all.tcl` fails loudly if WNS or WHS
   is negative and writes the reports.

### On-hardware bring-up order

1. Program the board with no camera attached. `LED14` (MMCM locked)
   should light immediately; the monitor should sync and show black.
2. Attach the camera. `LED15` lights once the register table has been
   sent. `LED13` lights if the camera never acknowledged on the SCCB
   bus — that means it is unpowered, miswired, or `SIOD` has no
   working pull-up. `LED15` on with `LED13` off is a clean
   configuration.
3. `SW0 = 0` — you should see live grayscale video. If the image is
   torn or rolls, the window/scaling registers in
   `ov7670_registers.v` are the place to look.
4. `SW0 = 1` — edges. Use `BTNU` / `BTND` to find a threshold that
   suits the lighting; `LED[7:0]` shows the value. `SW1 = 1` shows the
   un-thresholded magnitude, which makes it obvious whether the
   gradient itself or only the threshold is wrong.
