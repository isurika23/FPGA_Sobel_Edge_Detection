`timescale 1ns / 1ps
//=====================================================================
//  top_sobel.v
//  Real-Time Sobel Edge Detection Pipeline on FPGA
//  CS4363 - Hardware Description Languages, University of Moratuwa
//  Group I : Waduge S.S. (220673K), Gunasekara T.I.U. (220192J)
//
//  Target board : Digilent Basys 3  (Xilinx Artix-7 xc7a35tcpg236-1)
//  Camera       : OV7670 (no-FIFO variant) on PMOD JB + JC
//  Display      : on-board 12-bit VGA connector, 640x480 @ 60 Hz
//
//  ------------------------------------------------------------------
//  DATA PATH
//  ------------------------------------------------------------------
//   OV7670 --PCLK domain-------------------------------------------+
//     |                                                            |
//     +-> ov7670_capture  -> rgb565_to_gray -> +--> frame_buffer(gray)
//                                              |
//                                              +--> window_3x3
//                                                     |
//                                                     v
//                                                 sobel_core
//                                                     |
//                                                     v
//                                              frame_buffer(edge, 1 bit)
//
//   VGA 25 MHz domain: reads both buffers with 2x pixel replication
//   (320x240 stored -> 640x480 displayed) and selects raw or edge
//   video with SW0.
//
//  The convolution NEVER waits for a whole frame: it works from two
//  BRAM line buffers and produces one output pixel per clock.  The
//  frame buffers exist only to cross from the free-running camera
//  clock to the free-running VGA clock.
//
//  ------------------------------------------------------------------
//  USER CONTROLS
//  ------------------------------------------------------------------
//   SW0    : 0 = raw grayscale video      1 = Sobel edge video
//   SW1    : 1 = show the raw magnitude as grey levels instead of the
//            thresholded binary edge map (only meaningful when SW0=1)
//   SW2    : 0 = INTERNAL TEST PATTERN (no camera needed)
//            1 = live OV7670 camera
//            Power-up default is 0, so a freshly programmed board
//            shows moving video on the monitor with nothing attached.
//            Ignored when the design is built with USE_CAMERA = 0.
//   SW3    : with SW2=0 and USE_IMAGE_ROM=1, 1 = photograph from BRAM
//            instead of the generated test card
//   BTNU   : threshold + 4
//   BTND   : threshold - 4
//   BTNC   : system reset
//   LED7:0 : current threshold
//   LED12  : internal test pattern is driving the pipeline
//   LED13  : SCCB acknowledge missing (check camera wiring / pull-up)
//   LED14  : MMCM locked      LED15 : camera configuration finished
//=====================================================================
module top_sobel #(
    // ------------------------------------------------------------------
    // USE_CAMERA
    //   0 = camera-free build.  The capture domain is clocked directly
    //       from the internal 25 MHz clock and no BUFGMUX_CTRL is
    //       instantiated, so ov7670_pclk drives no clock buffer at all.
    //       This is what makes the design placeable without the
    //       CLOCK_DEDICATED_ROUTE exception - see basys3_nocam.xdc.
    //   1 = OV7670 build.  SW2 selects between the internal clock and
    //       the camera's PCLK through a glitchless BUFGMUX_CTRL.
    //
    //   The constraints must match: nocam -> basys3_nocam.xdc,
    //   camera -> basys3_camera.xdc + basys3_camera_impl.xdc.
    //   tcl/set_build_mode.tcl sets both together; do not set one by
    //   hand without the other.
    // ------------------------------------------------------------------
    parameter integer USE_CAMERA = 0,

    // Set USE_IMAGE_ROM to 1 to bake a photograph into Block RAM as a
    // second test source (SW3 selects it).  Costs ~9 BRAM36; see
    // README section "Running without a camera".
    parameter integer USE_IMAGE_ROM = 0,
    parameter         ROM_FILE      = "test_image_4bit.mem",
    // Vertical blanking of the internal generator, in pipeline clocks.
    //
    // In test mode the generator and the VGA scan both run off the
    // same 25 MHz MMCM output, so making the generator's frame period
    // exactly equal the VGA frame period (800 x 525 = 420 000 clocks)
    // locks the two together: any tear line stays put instead of
    // crawling up the screen.
    //     420 000 - 320*240 = 343 200
    // Testbenches override this to keep simulations short.
    parameter integer TP_BLANK_CYCLES = 343_200
)(
    input  wire        clk,             // 100 MHz, pin W5
    input  wire        btnC, btnU, btnD,
    input  wire [15:0] sw,
    output wire [15:0] led,

    // ---- VGA (Basys3 on-board connector) ----
    output wire [3:0]  vgaRed,
    output wire [3:0]  vgaGreen,
    output wire [3:0]  vgaBlue,
    output wire        Hsync,
    output wire        Vsync,

    // ---- OV7670 camera ----
    input  wire        ov7670_pclk,
    input  wire        ov7670_href,
    input  wire        ov7670_vsync,
    input  wire [7:0]  ov7670_data,
    output wire        ov7670_xclk,
    output wire        ov7670_sioc,
    inout  wire        ov7670_siod,
    output wire        ov7670_pwdn,
    output wire        ov7670_reset_n
);
    localparam integer IMG_W = 320;
    localparam integer IMG_H = 240;
    localparam integer AW    = 17;          // clog2(320*240)

    //=================================================================
    // Clocking and reset
    //=================================================================
    wire clk25, clk25_raw, locked;
    clk_gen clkgen_i (.clk_100(clk), .clk_25(clk25),
                      .clk_25_raw(clk25_raw), .locked(locked));

    // system reset: button OR MMCM not locked, synchronised into clk25
    wire rst_raw = btnC | ~locked;
    reg  [1:0] rst25_sync;
    always @(posedge clk25) rst25_sync <= {rst25_sync[0], rst_raw};
    wire rst25 = rst25_sync[1];

    //-----------------------------------------------------------------
    // Camera-domain clock select
    //
    // With no camera plugged in there is no PCLK, so nothing in the
    // capture domain would ever clock and the screen would stay black.
    // SW2 therefore selects between the camera's PCLK and an internal
    // 25 MHz clock; the internal one is the power-up default.
    //
    // BUFGMUX_CTRL is glitchless: it waits for the currently selected
    // clock to go low before switching.  The XDC pulls PCLK down, so
    // an absent camera reads as a static 0 and switching away from it
    // still completes.
    //
    // Both inputs are 25 MHz and both are declared in the XDC, so
    // cam_clk has a 40 ns period either way.
    //-----------------------------------------------------------------
    reg [1:0] use_cam_sync;
    always @(posedge clk25) use_cam_sync <= {use_cam_sync[0], sw[2]};

    wire cam_clk;
    wire use_camera;

    generate
    if (USE_CAMERA != 0) begin : g_cam_clk
        assign use_camera = use_cam_sync[1];
        BUFGMUX_CTRL cam_clk_mux (
            .O (cam_clk),
            .I0(clk25_raw),      // internal - test pattern mode
            .I1(ov7670_pclk),    // live camera
            .S (use_camera)
        );
    end else begin : g_int_clk
        // Camera-free build: no clock mux, no clock buffer on PCLK.
        // SW2 does nothing; the internal source is always selected.
        assign use_camera = 1'b0;
        assign cam_clk    = clk25;
    end
    endgenerate

    // reset synchronised into the camera domain
    reg [1:0] rstp_sync;
    always @(posedge cam_clk) rstp_sync <= {rstp_sync[0], rst_raw};
    wire rstp = rstp_sync[1];

    // XCLK is a clock leaving the FPGA -> drive it through an ODDR so
    // it comes out of the global clock network cleanly.
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b0), .SRTYPE("SYNC"))
        xclk_oddr (.Q(ov7670_xclk), .C(clk25), .CE(1'b1),
                   .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));

    assign ov7670_pwdn    = 1'b0;   // camera always powered
    assign ov7670_reset_n = 1'b1;   // held out of reset

    //=================================================================
    // Camera register configuration over SCCB (clk25 domain)
    //=================================================================
    // SIOD is an open-drain bidirectional pad.  An explicit IOBUF is
    // instantiated here so that BOTH the input and the output buffer
    // are present - inferring the tri-state from an inout port that is
    // never read back leaves the input side missing and Vivado reports
    // DRC RPBF-3 ("IO port buffering is incomplete").
    wire cfg_done, cfg_ack_err;
    wire siod_o, siod_t, siod_i;

    ov7670_config #(.CLK_HZ(25_000_000)) cfg_i (
        .clk (clk25),
        .rst (rst25),
        .sioc(ov7670_sioc),
        .siod_o(siod_o), .siod_t(siod_t), .siod_i(siod_i),
        .ack_error(cfg_ack_err),
        .done(cfg_done)
    );

    IOBUF siod_iobuf (
        .IO(ov7670_siod),   // the pad
        .I (siod_o),        // always 0 - open drain
        .T (siod_t),        // 1 = release (high-Z), 0 = drive low
        .O (siod_i)         // read back, used to sample the acknowledge
    );

    //=================================================================
    // Threshold control (clk25 domain), crossed into PCLK domain
    //=================================================================
    wire up_tick, dn_tick;
    debounce #(.CLK_HZ(25_000_000)) db_u (
        .clk(clk25), .rst(rst25), .sw(btnU), .level(), .tick(up_tick));
    debounce #(.CLK_HZ(25_000_000)) db_d (
        .clk(clk25), .rst(rst25), .sw(btnD), .level(), .tick(dn_tick));

    reg [7:0] threshold = 8'd60;
    always @(posedge clk25) begin
        if (rst25)                threshold <= 8'd60;
        else if (up_tick)         threshold <= threshold + 8'd4;
        else if (dn_tick)         threshold <= threshold - 8'd4;
    end

    // slow-changing value -> a simple 2-FF synchroniser is sufficient
    reg [7:0] thr_p0, thr_p;
    always @(posedge cam_clk) begin
        thr_p0 <= threshold;
        thr_p  <= thr_p0;
    end

    //=================================================================
    // ---------------- CAMERA / PCLK CLOCK DOMAIN --------------------
    //=================================================================
    wire         cap_valid, cap_fstart;
    wire [15:0]  cap_pixel;
    wire [AW-1:0]cap_addr;

    ov7670_capture #(.IMG_W(IMG_W), .IMG_H(IMG_H), .AW(AW)) cap_i (
        .pclk(cam_clk), .rst(rstp),
        .vsync(ov7670_vsync), .href(ov7670_href), .d(ov7670_data),
        .pixel_valid(cap_valid), .pixel(cap_pixel), .addr(cap_addr),
        .col(), .row(),
        .frame_start(cap_fstart), .line_start()
    );

    // RGB565 -> 8-bit luminance (1 pipeline stage)
    wire       gray_valid;
    wire [7:0] gray;
    rgb565_to_gray g2y_i (
        .clk(cam_clk), .rst(rstp),
        .din_valid(cap_valid), .din(cap_pixel),
        .dout_valid(gray_valid), .dout(gray)
    );

    // delay the address and frame_start by the same single stage
    reg [AW-1:0] gray_addr;
    reg          gray_fstart;
    always @(posedge cam_clk) begin
        gray_addr   <= cap_addr;
        gray_fstart <= cap_fstart;
    end

    //-------- internal test pattern (used when SW2 = 0) ---------------
    wire         tp_valid, tp_fstart;
    wire [7:0]   tp_gray;
    wire [AW-1:0] tp_addr;

    test_pattern_gen #(
        .IMG_W(IMG_W), .IMG_H(IMG_H), .AW(AW),
        .BLANK_CYCLES(TP_BLANK_CYCLES),   // -> ~60 frames/s at 25 MHz
        .USE_IMAGE_ROM(USE_IMAGE_ROM),
        .ROM_FILE(ROM_FILE)
    ) tp_i (
        .clk(cam_clk), .rst(rstp),
        .enable(!use_camera),
        .rom_select(sw[3]),
        .pixel_valid(tp_valid),
        .gray(tp_gray),
        .addr(tp_addr),
        .frame_start(tp_fstart)
    );

    //-------- pixel source select -------------------------------------
    // Everything downstream of this point is identical for the camera
    // and the test pattern, so test mode exercises the whole pipeline.
    wire          src_valid  = use_camera ? gray_valid  : tp_valid;
    wire [7:0]    src_gray   = use_camera ? gray        : tp_gray;
    wire [AW-1:0] src_addr   = use_camera ? gray_addr   : tp_addr;
    wire          src_fstart = use_camera ? gray_fstart : tp_fstart;

    //-------- raw grayscale frame buffer ------------------------------
    wire [7:0] fb_gray_dout;
    wire [AW-1:0] vga_addr;

    frame_buffer #(.DATA_W(8), .DEPTH(IMG_W*IMG_H), .AW(AW)) fb_gray (
        .clk_w(cam_clk), .we(src_valid),
        .addr_w(src_addr),  .din(src_gray),
        .clk_r(clk25), .addr_r(vga_addr), .dout(fb_gray_dout)
    );

    //-------- 3x3 window from two BRAM line buffers -------------------
    wire       win_valid;
    wire [9:0] win_cx, win_cy;
    wire [7:0] w11,w12,w13,w21,w22,w23,w31,w32,w33;

    window_3x3 #(.DATA_W(8), .IMG_W(IMG_W), .IMG_H(IMG_H)) win_i (
        .clk(cam_clk), .rst(rstp),
        .frame_start(src_fstart),
        .din_valid(src_valid), .din(src_gray),
        .win_valid(win_valid), .cx(win_cx), .cy(win_cy),
        .p11(w11), .p12(w12), .p13(w13),
        .p21(w21), .p22(w22), .p23(w23),
        .p31(w31), .p32(w32), .p33(w33)
    );

    //-------- Sobel convolution core ----------------------------------
    wire        sob_valid, sob_edge;
    wire [9:0]  sob_cx, sob_cy;
    wire [10:0] sob_mag;

    sobel_core #(.DATA_W(8)) sob_i (
        .clk(cam_clk), .rst(rstp),
        .din_valid(win_valid),
        .p11(w11), .p12(w12), .p13(w13),
        .p21(w21), .p22(w22), .p23(w23),
        .p31(w31), .p32(w32), .p33(w33),
        .cx_in(win_cx), .cy_in(win_cy),
        .threshold(thr_p),
        .dout_valid(sob_valid), .cx_out(sob_cx), .cy_out(sob_cy),
        .magnitude(sob_mag), .edge_out(sob_edge)
    );

    // linear write address for the edge buffer:  cy*320 + cx
    wire [AW-1:0] sob_addr = sob_cy * IMG_W + sob_cx;

    //-------- edge frame buffer (8 bit: keeps the magnitude too) -------
    // bit 7    = thresholded binary edge
    // bit 6:0  = magnitude >> 4, so the raw gradient can also be shown
    wire [7:0] fb_edge_dout;
    wire [7:0] edge_word = {sob_edge, sob_mag[10:4]};

    frame_buffer #(.DATA_W(8), .DEPTH(IMG_W*IMG_H), .AW(AW)) fb_edge (
        .clk_w(cam_clk), .we(sob_valid),
        .addr_w(sob_addr),   .din(edge_word),
        .clk_r(clk25), .addr_r(vga_addr), .dout(fb_edge_dout)
    );

    //=================================================================
    // ---------------- VGA / 25 MHz CLOCK DOMAIN ---------------------
    //=================================================================
    wire [9:0] hcnt, vcnt;
    wire       hs_t, vs_t, von_t;

    vga_timing vga_i (
        .clk(clk25), .rst(rst25),
        .hcnt(hcnt), .vcnt(vcnt),
        .hsync(hs_t), .vsync(vs_t), .video_on(von_t)
    );

    // 320x240 stored -> 640x480 shown (each pixel drawn 2x2)
    wire [9:0] sx = hcnt[9:1];
    wire [9:0] sy = vcnt[9:1];
    reg  [AW-1:0] rd_addr;
    always @(posedge clk25)
        rd_addr <= sy * IMG_W + sx;                      // sy*320 + sx
    assign vga_addr = rd_addr;

    // frame-buffer read latency is 2 clocks (addr reg + output reg),
    // the timing generator outputs are already 1 clock behind hcnt,
    // so delay them by one more clock to line up with the pixel data.
    reg hs_d, vs_d, von_d;
    always @(posedge clk25) begin
        hs_d  <= hs_t;
        vs_d  <= vs_t;
        von_d <= von_t;
    end

    wire show_edge = sw[0];
    wire show_mag  = sw[1];

    reg [3:0] r_o, g_o, b_o;
    always @(*) begin
        if (!von_d) begin
            r_o = 4'h0; g_o = 4'h0; b_o = 4'h0;
        end else if (!show_edge) begin
            // raw grayscale camera feed
            r_o = fb_gray_dout[7:4];
            g_o = fb_gray_dout[7:4];
            b_o = fb_gray_dout[7:4];
        end else if (show_mag) begin
            // un-thresholded gradient magnitude, as grey levels
            r_o = fb_edge_dout[6:3];
            g_o = fb_edge_dout[6:3];
            b_o = fb_edge_dout[6:3];
        end else begin
            // binary edge map: white edge on black
            r_o = fb_edge_dout[7] ? 4'hF : 4'h0;
            g_o = fb_edge_dout[7] ? 4'hF : 4'h0;
            b_o = fb_edge_dout[7] ? 4'hF : 4'h0;
        end
    end

    assign vgaRed   = r_o;
    assign vgaGreen = g_o;
    assign vgaBlue  = b_o;
    assign Hsync    = hs_d;
    assign Vsync    = vs_d;

    //=================================================================
    // Status LEDs
    //=================================================================
    assign led[7:0]  = threshold;
    assign led[11:8] = 4'd0;
    assign led[12]   = ~use_camera;   // internal test pattern active
    assign led[13]   = cfg_ack_err;   // camera never acknowledged on SCCB
    assign led[14]   = locked;
    assign led[15]   = cfg_done;

endmodule
