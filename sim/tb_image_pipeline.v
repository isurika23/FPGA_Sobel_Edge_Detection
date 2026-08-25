`timescale 1ns / 1ps
//=====================================================================
// tb_image_pipeline.v - Whole-image verification of the convolution
//                       datapath (line buffers + Sobel core)
//
//  Reads a grayscale image from a hex memory file, streams it through
//  window_3x3 -> sobel_core exactly as the hardware does, and writes
//  two result files:
//
//      sobel_mag.mem   : |Gx| + |Gy| per pixel, 3 hex digits
//      sobel_edge.mem  : 0 / 1 thresholded edge map
//
//  scripts/compare_output.py then checks these against a NumPy
//  reference computed on the host (proposal, section 5.1).
//
//  Border pixels are never produced by the hardware, so they are
//  written as 0 here - the reference script masks them the same way.
//
//  Override the parameters from the command line if you want a
//  different image, e.g.
//      iverilog -Ptb_image_pipeline.IMG_W=320 ... (Icarus)
//  and override the file names at run time with the plusargs
//      +image=<path>  +mag=<path>  +edge=<path>
//=====================================================================
module tb_image_pipeline;

    parameter integer IMG_W     = 64;
    parameter integer IMG_H     = 64;
    parameter [7:0]   THRESHOLD = 8'd60;
    parameter         IN_FILE   = "test_image.mem";
    parameter         MAG_FILE  = "sobel_mag.mem";
    parameter         EDGE_FILE = "sobel_edge.mem";

    reg        clk = 0, rst = 1;
    reg        frame_start = 0;
    reg        din_valid = 0;
    reg  [7:0] din = 0;

    wire       win_valid;
    wire [9:0] cx, cy;
    wire [7:0] p11,p12,p13,p21,p22,p23,p31,p32,p33;

    wire        sob_valid, sob_edge;
    wire [9:0]  sob_cx, sob_cy;
    wire [10:0] sob_mag;

    // File names.  These default to the parameters above but can be
    // overridden with absolute paths from the simulator command line:
    //     +image=<path>  +mag=<path>  +edge=<path>
    // That removes any dependence on the simulator's working
    // directory, which differs between Vivado and Icarus.
    reg [8*512-1:0] f_in, f_mag, f_edge;

    reg  [7:0]  image [0:IMG_W*IMG_H-1];
    reg  [10:0] mag_out  [0:IMG_W*IMG_H-1];
    reg         edge_out_a[0:IMG_W*IMG_H-1];

    integer r, c, i, fh, produced = 0;

    always #5 clk = ~clk;

    window_3x3 #(.DATA_W(8), .IMG_W(IMG_W), .IMG_H(IMG_H)) win_i (
        .clk(clk), .rst(rst), .frame_start(frame_start),
        .din_valid(din_valid), .din(din),
        .win_valid(win_valid), .cx(cx), .cy(cy),
        .p11(p11), .p12(p12), .p13(p13),
        .p21(p21), .p22(p22), .p23(p23),
        .p31(p31), .p32(p32), .p33(p33)
    );

    sobel_core #(.DATA_W(8)) sob_i (
        .clk(clk), .rst(rst), .din_valid(win_valid),
        .p11(p11), .p12(p12), .p13(p13),
        .p21(p21), .p22(p22), .p23(p23),
        .p31(p31), .p32(p32), .p33(p33),
        .cx_in(cx), .cy_in(cy), .threshold(THRESHOLD),
        .dout_valid(sob_valid), .cx_out(sob_cx), .cy_out(sob_cy),
        .magnitude(sob_mag), .edge_out(sob_edge)
    );

    // collect results into the output arrays
    always @(posedge clk) begin
        if (!rst && sob_valid) begin
            mag_out   [sob_cy*IMG_W + sob_cx] <= sob_mag;
            edge_out_a[sob_cy*IMG_W + sob_cx] <= sob_edge;
            produced = produced + 1;
        end
    end

    integer fcheck;

    initial begin
        for (i = 0; i < IMG_W*IMG_H; i = i + 1) begin
            mag_out[i]    = 11'd0;
            edge_out_a[i] = 1'b0;
        end

        // resolve the file names (plusarg overrides the parameter)
        f_in   = IN_FILE;
        f_mag  = MAG_FILE;
        f_edge = EDGE_FILE;
        if ($value$plusargs("image=%s", f_in))
            $display("input  file from +image= plusarg");
        if ($value$plusargs("mag=%s", f_mag))
            $display("output file from +mag= plusarg");
        if ($value$plusargs("edge=%s", f_edge))
            $display("output file from +edge= plusarg");

        // $readmemh resolves a bare filename relative to the SIMULATOR'S
        // working directory, not the project directory - a very common
        // way to lose an afternoon.  Check it explicitly and say so.
        fcheck = $fopen(f_in, "r");
        if (fcheck == 0) begin
            $display("--------------------------------------------------");
            $display("ERROR: cannot open \"%0s\"", f_in);
            $display("  Generate it first:");
            $display("    python scripts/gen_test_image.py --width %0d --height %0d",
                     IMG_W, IMG_H);
            $display("  then pass an absolute path with +image=<path>, or");
            $display("  put the file in the simulator's working directory.");
            $display("  tcl/run_sims.tcl does both for you.");
            $display("--------------------------------------------------");
            $finish;
        end
        $fclose(fcheck);
        $readmemh(f_in, image);

        repeat (4) @(negedge clk);
        rst = 0;
        @(negedge clk);
        frame_start = 1; @(negedge clk); frame_start = 0;

        for (r = 0; r < IMG_H; r = r + 1)
            for (c = 0; c < IMG_W; c = c + 1) begin
                @(negedge clk);
                din       = image[r*IMG_W + c];
                din_valid = 1'b1;
            end
        @(negedge clk); din_valid = 1'b0;
        repeat (8) @(negedge clk);

        //------------------------------------------------ write results
        fh = $fopen(f_mag, "w");
        for (i = 0; i < IMG_W*IMG_H; i = i + 1) $fdisplay(fh, "%03h", mag_out[i]);
        $fclose(fh);

        fh = $fopen(f_edge, "w");
        for (i = 0; i < IMG_W*IMG_H; i = i + 1) $fdisplay(fh, "%01h", edge_out_a[i]);
        $fclose(fh);

        $display("--------------------------------------------------");
        $display("tb_image_pipeline: %0dx%0d image processed", IMG_W, IMG_H);
        $display("  output pixels produced : %0d (expected %0d)",
                 produced, (IMG_W-2)*(IMG_H-2));
        $display("  wrote %0s", f_mag);
        $display("  wrote %0s", f_edge);
        if (produced != (IMG_W-2)*(IMG_H-2))
            $display("  ** WARNING: unexpected pixel count **");
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
