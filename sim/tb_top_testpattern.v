`timescale 1ns / 1ps
//=====================================================================
// tb_top_testpattern.v - Camera-free demo, end to end
//
//  This is the exact configuration a freshly programmed Basys3 comes
//  up in when nothing is plugged into the PMOD headers:
//
//      SW2 = 0   -> internal test pattern drives the pipeline
//      ov7670_*  -> left completely unconnected (PCLK tied low, as the
//                   XDC pull-down makes it on real hardware)
//
//  It grabs a full VGA frame in each display mode and checks that
//  something sensible reaches the monitor.  If this passes, the board
//  will show moving video with no camera attached.
//
//  This is the USE_CAMERA = 0 configuration - the real camera-free
//  build, in which no BUFGMUX_CTRL is instantiated and ov7670_pclk
//  drives no clock buffer at all.
//
//  TEARING
//  The generator and the VGA scan are independent, so while the
//  pattern is running the frame buffers are being rewritten underneath
//  the display and a moving object can straddle a 2x2 output block.
//  That is real, expected behaviour - not a bug - but it makes the
//  strict "every 2x2 block is uniform" check meaningless.  So the
//  grabs are taken with the generator frozen, by forcing its enable
//  low from the testbench.  Writes stop; the buffer contents and the
//  whole VGA read path are untouched.
//
//  NOTE for Icarus/Verilator users: also compile
//  sim/xilinx_stubs_icarus.v.
//=====================================================================
module tb_top_testpattern;

    reg  clk = 0;
    reg  btnC = 1, btnU = 0, btnD = 0;
    reg  [15:0] sw = 16'h0000;
    wire [15:0] led;
    wire [3:0]  vgaRed, vgaGreen, vgaBlue;
    wire        Hsync, Vsync;

    // camera connector left unpopulated
    wire cam_xclk, cam_sioc, cam_pwdn, cam_rst_n;
    wire cam_siod;
    pulldown(cam_siod);

    always #5 clk = ~clk;

    // USE_CAMERA = 0 is the default, stated here for clarity.
    // Short blanking so the generator produces frames quickly in sim.
    top_sobel #(.USE_CAMERA(0), .TP_BLANK_CYCLES(200)) dut (
        .clk(clk), .btnC(btnC), .btnU(btnU), .btnD(btnD),
        .sw(sw), .led(led),
        .vgaRed(vgaRed), .vgaGreen(vgaGreen), .vgaBlue(vgaBlue),
        .Hsync(Hsync), .Vsync(Vsync),
        .ov7670_pclk (1'b0),        // no camera: static low
        .ov7670_href (1'b0),
        .ov7670_vsync(1'b0),
        .ov7670_data (8'h00),
        .ov7670_xclk(cam_xclk), .ov7670_sioc(cam_sioc),
        .ov7670_siod(cam_siod), .ov7670_pwdn(cam_pwdn),
        .ov7670_reset_n(cam_rst_n)
    );

    //-----------------------------------------------------------------
    // VGA frame grabber
    //-----------------------------------------------------------------
    integer errors = 0;
    reg [3:0] line_buf  [0:639];
    reg [3:0] prev_line [0:639];

    task grab_frame;
        output integer n_white;
        output integer n_black;
        output integer n_mid;
        output integer n_active;
        output integer n_blockerr;
        integer x, y;
        begin
            n_white = 0; n_black = 0; n_mid = 0;
            n_active = 0; n_blockerr = 0;
            @(negedge Vsync);
            @(posedge Vsync);
            for (y = 0; y < 480; y = y + 1) begin
                for (x = 0; x < 640; x = x + 1) begin
                    @(posedge dut.clk25);
                    while (!dut.von_d) @(posedge dut.clk25);
                    line_buf[x] = vgaRed;
                    n_active = n_active + 1;
                    if      (vgaRed == 4'hF) n_white = n_white + 1;
                    else if (vgaRed == 4'h0) n_black = n_black + 1;
                    else                     n_mid   = n_mid   + 1;
                    if (x[0] == 1 && line_buf[x] !== line_buf[x-1])
                        n_blockerr = n_blockerr + 1;
                end
                if (y[0] == 1)
                    for (x = 0; x < 640; x = x + 1)
                        if (line_buf[x] !== prev_line[x])
                            n_blockerr = n_blockerr + 1;
                for (x = 0; x < 640; x = x + 1) prev_line[x] = line_buf[x];
            end
        end
    endtask

    integer w, b, m, a, be;

    initial begin
        repeat (20) @(negedge clk);
        btnC = 0;
        repeat (100) @(negedge clk);

        // let the generator fill both frame buffers
        repeat (4) @(posedge dut.tp_i.frame_start);
        repeat (80000) @(negedge clk);

        // freeze the generator so the frame buffers stop changing
        // underneath the VGA scan
        force dut.tp_i.enable = 1'b0;
        repeat (100) @(negedge clk);

        //------------------------------------------- raw grayscale view
        sw[0] = 1'b0;
        grab_frame(w, b, m, a, be);
        $display("--------------------------------------------------");
        $display("RAW view   : active=%0d white=%0d black=%0d mid=%0d blockerr=%0d",
                 a, w, b, m, be);
        if (a != 307200) begin
            $display("FAIL: wrong active pixel count in raw view");
            errors = errors + 1;
        end
        if (m == 0) begin
            $display("FAIL: raw view has no intermediate grey levels -");
            $display("      the grayscale frame buffer is not being filled");
            errors = errors + 1;
        end
        if (be != 0) begin
            $display("FAIL: 2x2 replication misaligned in raw view");
            errors = errors + 1;
        end

        //------------------------------------------- edge view
        sw[0] = 1'b1;
        sw[1] = 1'b0;
        grab_frame(w, b, m, a, be);
        $display("EDGE view  : active=%0d white=%0d black=%0d mid=%0d blockerr=%0d",
                 a, w, b, m, be);
        if (w == 0) begin
            $display("FAIL: no edges detected from the internal pattern");
            errors = errors + 1;
        end
        if (w > a/3) begin
            $display("FAIL: implausibly many edge pixels");
            errors = errors + 1;
        end
        if (m != 0) begin
            $display("FAIL: binary edge view should be pure black/white");
            errors = errors + 1;
        end
        if (be != 0) begin
            $display("FAIL: 2x2 replication misaligned in edge view");
            errors = errors + 1;
        end

        //------------------------------------------- status LED
        if (led[12] !== 1'b1) begin
            $display("FAIL: LED12 should indicate the test pattern is active");
            errors = errors + 1;
        end

        //------------------------------------------- unfreeze
        release dut.tp_i.enable;
        repeat (200) @(negedge clk);

        fork
            begin : watchdog
                repeat (400000) @(negedge clk);
                $display("FAIL: generator did not restart after unfreeze");
                errors = errors + 1;
                disable liveness;
            end
            begin : liveness
                @(posedge dut.tp_i.frame_start);
                $display("generator restarted - frame_start seen");
                disable watchdog;
            end
        join

        $display("--------------------------------------------------");
        if (errors == 0) $display("tb_top_testpattern: ALL TESTS PASSED");
        else             $display("tb_top_testpattern: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end

    initial begin
        #300_000_000;
        $display("tb_top_testpattern: TIMEOUT");
        $finish;
    end
endmodule
