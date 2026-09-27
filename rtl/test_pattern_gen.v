`timescale 1ns / 1ps
//=====================================================================
// test_pattern_gen.v - Internal video source, for running the pipeline
//                      with no camera attached.
//
//  Emits exactly the same stream shape the camera path produces
//  (frame_start, then IMG_W*IMG_H grayscale pixels in raster order
//  with their linear addresses), so everything downstream - frame
//  buffer, line buffers, 3x3 window, Sobel core, VGA output - is
//  exercised identically.
//
//  Two sources, selected by rom_select (only meaningful when the
//  module is built with USE_IMAGE_ROM = 1):
//
//    0 : a procedurally generated test card, described below.
//        Costs no memory at all.
//
//    1 : a real photograph baked into Block RAM at build time from a
//        .mem file produced by scripts/gen_test_image.py --bits 4.
//        4 bits per pixel to keep the BRAM cost reasonable
//        (320x240x4 = 307 200 bit ~ 9 x BRAM36).
//
//  The procedural card deliberately contains one of everything the
//  operator has to cope with:
//
//    * a gentle horizontal background gradient - a real gradient that
//      should stay BELOW a sensible threshold, so it proves the
//      threshold is doing something
//    * a large bright rectangle - long, clean horizontal and vertical
//      edges
//    * a filled circle that MOVES and bounces - curved edges, and
//      proof the picture is live rather than a frozen buffer
//    * a checkerboard - dense edges in both directions
//    * a diagonal bar - the case where |Gx|+|Gy| over-estimates
//
//  FRAME RATE
//  The generator runs at the pipeline clock (25 MHz in test mode) and
//  inserts BLANK_CYCLES of vertical blanking so the frame rate lands
//  near 60 Hz, roughly matching the VGA refresh and keeping tearing
//  to a minimum.  Total = IMG_W*IMG_H + BLANK_CYCLES cycles.
//    25e6 / 60 = 416 667 ;  416 667 - 76 800 = 339 867
//=====================================================================
module test_pattern_gen #(
    parameter integer IMG_W          = 320,
    parameter integer IMG_H          = 240,
    parameter integer AW             = 17,
    parameter integer BLANK_CYCLES   = 339_867,
    parameter integer USE_IMAGE_ROM  = 0,
    parameter         ROM_FILE       = "test_image_4bit.mem"
)(
    input  wire          clk,
    input  wire          rst,
    input  wire          enable,      // hold low to stop the generator
    input  wire          rom_select,  // 1 = photo from BRAM, 0 = test card
    output reg           pixel_valid,
    output reg  [7:0]    gray,
    output reg  [AW-1:0] addr,
    output reg           frame_start
);

    //=================================================================
    // Stage 1 - raster scan
    //=================================================================
    reg [9:0]  col, row;
    reg [AW-1:0] addr_ctr;
    reg        active;
    reg [19:0] blank_cnt;
    reg [9:0]  frame;

    reg          s1_valid, s1_fstart;
    reg  [9:0]   s1_col, s1_row;
    reg  [AW-1:0] s1_addr;

    always @(posedge clk) begin
        s1_valid  <= 1'b0;
        s1_fstart <= 1'b0;

        if (rst || !enable) begin
            col       <= 10'd0;
            row       <= 10'd0;
            addr_ctr  <= {AW{1'b0}};
            active    <= 1'b0;
            blank_cnt <= BLANK_CYCLES[19:0];
            frame     <= 10'd0;
        end else if (active) begin
            s1_valid <= 1'b1;
            s1_col   <= col;
            s1_row   <= row;
            s1_addr  <= addr_ctr;
            addr_ctr <= addr_ctr + 1'b1;

            if (col == IMG_W-1) begin
                col <= 10'd0;
                if (row == IMG_H-1) begin
                    row       <= 10'd0;
                    active    <= 1'b0;
                    blank_cnt <= BLANK_CYCLES[19:0];
                    frame     <= frame + 1'b1;
                end else begin
                    row <= row + 1'b1;
                end
            end else begin
                col <= col + 1'b1;
            end
        end else begin
            if (blank_cnt == 0) begin
                active    <= 1'b1;
                col       <= 10'd0;
                row       <= 10'd0;
                addr_ctr  <= {AW{1'b0}};
                s1_fstart <= 1'b1;      // one cycle before the first pixel
            end else begin
                blank_cnt <= blank_cnt - 1'b1;
            end
        end
    end

    //=================================================================
    // Feature geometry
    //
    // Everything is expressed as a fraction of IMG_W / IMG_H so the
    // module produces a sensible card at any size - the testbench runs
    // it at 64x48, the hardware at 320x240.
    //=================================================================
    localparam integer RADIUS = ((IMG_W < IMG_H) ? IMG_W : IMG_H) / 6;
    localparam integer R2     = RADIUS*RADIUS;

    localparam integer XMIN   = RADIUS + 1;
    localparam integer XMAX   = IMG_W - RADIUS - 2;
    localparam integer YMIN   = RADIUS + 1;
    localparam integer YMAX   = IMG_H - RADIUS - 2;

    localparam integer RECT_X0 = IMG_W/8,      RECT_X1 = (IMG_W*45)/100;
    localparam integer RECT_Y0 = IMG_H/8,      RECT_Y1 = IMG_H/2;
    localparam integer CHK_X1  = IMG_W/4;
    localparam integer CHK_Y0  = (IMG_H*70)/100, CHK_Y1 = (IMG_H*97)/100;
    localparam integer DIAG_X0 = IMG_W/2,      DIAG_Y1 = (IMG_H*45)/100;
    localparam integer DIAG_OR = (IMG_W*60)/100;   // diagonal origin

    //=================================================================
    // Moving circle - position updated once per frame, bouncing
    //
    // The position is ALWAYS updated and clamped into [MIN,MAX].  An
    // earlier version only flipped the velocity at the boundary and
    // left the position alone, which deadlocked whenever the start
    // position fell outside the range - the circle then never moved,
    // and a frozen display would have been indistinguishable from a
    // live one.  tb_test_pattern.v checks for exactly that.
    //=================================================================
    reg  signed [11:0] ccx, ccy;
    reg  signed [3:0]  vx, vy;
    reg  [9:0]         frame_d;

    wire signed [11:0] nx = ccx + vx;
    wire signed [11:0] ny = ccy + vy;

    always @(posedge clk) begin
        if (rst) begin
            ccx     <= XMIN + (XMAX-XMIN)/4;
            ccy     <= YMIN + (YMAX-YMIN)/2;
            vx      <= 4'sd2;
            vy      <= 4'sd1;
            frame_d <= 10'd0;
        end else begin
            frame_d <= frame;
            if (frame != frame_d) begin          // once per frame
                if (nx <= XMIN) begin
                    ccx <= XMIN[11:0];  vx <= 4'sd2;
                end else if (nx >= XMAX) begin
                    ccx <= XMAX[11:0];  vx <= -4'sd2;
                end else begin
                    ccx <= nx;
                end

                if (ny <= YMIN) begin
                    ccy <= YMIN[11:0];  vy <= 4'sd1;
                end else if (ny >= YMAX) begin
                    ccy <= YMAX[11:0];  vy <= -4'sd1;
                end else begin
                    ccy <= ny;
                end
            end
        end
    end

    //=================================================================
    // Stage 2 - pixel value for (s1_col, s1_row)
    //=================================================================
    wire signed [11:0] x  = {2'b00, s1_col};
    wire signed [11:0] y  = {2'b00, s1_row};
    wire signed [11:0] dx = x - ccx;
    wire signed [11:0] dy = y - ccy;
    wire        [23:0] d2 = dx*dx + dy*dy;

    wire in_circle = (d2 < R2);

    wire in_rect   = (s1_col > RECT_X0) && (s1_col < RECT_X1) &&
                     (s1_row > RECT_Y0) && (s1_row < RECT_Y1);

    wire in_check  = (s1_col < CHK_X1)  &&
                     (s1_row > CHK_Y0)  && (s1_row < CHK_Y1);
    wire check_hi  = (s1_col[3] ^ s1_row[3]);

    // diagonal bar across the top right
    wire signed [11:0] diag = (x - DIAG_OR) - y;
    wire in_diag   = (s1_col > DIAG_X0) && (s1_row < DIAG_Y1) &&
                     (diag > -12'sd6)   && (diag < 12'sd6);

    // background: a real but gentle gradient (~1 grey level per 8 px),
    // which a threshold of 60 should reject
    wire [7:0] background = 8'd32 + {2'b00, s1_col[8:3]};

    reg [7:0] card;
    always @(*) begin
        if      (in_circle) card = 8'd245;
        else if (in_rect)   card = 8'd200;
        else if (in_diag)   card = 8'd255;
        else if (in_check)  card = check_hi ? 8'd255 : 8'd10;
        else                card = background;
    end

    //=================================================================
    // Optional photograph in Block RAM
    //=================================================================
    wire [7:0] rom_gray;

    generate
    if (USE_IMAGE_ROM != 0) begin : g_rom
        (* rom_style = "block" *)
        reg [3:0] rom [0:IMG_W*IMG_H-1];
        reg [3:0] rom_q;
        initial $readmemh(ROM_FILE, rom);
        always @(posedge clk) rom_q <= rom[s1_addr];
        assign rom_gray = {rom_q, rom_q};       // 4-bit -> 8-bit
    end else begin : g_norom
        assign rom_gray = 8'd0;
    end
    endgenerate

    //=================================================================
    // Stage 2 registers - both sources have identical latency
    //=================================================================
    always @(posedge clk) begin
        if (rst) begin
            pixel_valid <= 1'b0;
            frame_start <= 1'b0;
            gray        <= 8'd0;
            addr        <= {AW{1'b0}};
        end else begin
            pixel_valid <= s1_valid;
            frame_start <= s1_fstart;
            addr        <= s1_addr;
            gray        <= (USE_IMAGE_ROM != 0 && rom_select) ? rom_gray : card;
        end
    end
endmodule
