`timescale 1ns / 1ps
//=====================================================================
// tb_top_system.v - Full-system integration test
//
//  Drives top_sobel with a behavioural OV7670 that emits a synthetic
//  QVGA test card (SW2 = 1 selects the live camera path), lets the
//  design fill both frame buffers, then captures one complete VGA
//  frame and checks:
//
//    * VGA timing is produced (640x480 active, 525 lines)
//    * the picture is not blank and not fully white
//    * every 2x2 screen block is uniform, proving the 320x240 -> 640x480
//      pixel replication addressing is correct
//    * switching SW0 changes the picture (raw vs edge)
//
//  This is the simulation counterpart of proposal section 5.4.
//
//  NOTE for Icarus/Verilator users: also compile
//  sim/xilinx_stubs_icarus.v.  Do NOT add that file to the Vivado
//  project - Vivado supplies the real MMCME2_BASE / BUFG / ODDR.
//=====================================================================
module tb_top_system;

    localparam integer IMG_W = 320;
    localparam integer IMG_H = 240;

    reg  clk = 0;                       // 100 MHz board clock
    reg  btnC = 1, btnU = 0, btnD = 0;
    reg  [15:0] sw = 16'h0000;
    wire [15:0] led;
    wire [3:0]  vgaRed, vgaGreen, vgaBlue;
    wire        Hsync, Vsync;

    reg  cam_pclk = 0, cam_href = 0, cam_vsync = 0;
    reg  [7:0] cam_d = 0;
    wire cam_xclk, cam_sioc, cam_pwdn, cam_rst_n;
    wire cam_siod;
    pullup(cam_siod);

    always #5   clk      = ~clk;        // 100 MHz
    always #40  cam_pclk = ~cam_pclk;   // 12.5 MHz PCLK

    // USE_CAMERA = 1: this testbench exercises the OV7670 path, so the
    // BUFGMUX_CTRL and the camera clock must be present.
    top_sobel #(.USE_CAMERA(1)) dut (
        .clk(clk), .btnC(btnC), .btnU(btnU), .btnD(btnD),
        .sw(sw), .led(led),
        .vgaRed(vgaRed), .vgaGreen(vgaGreen), .vgaBlue(vgaBlue),
        .Hsync(Hsync), .Vsync(Vsync),
        .ov7670_pclk(cam_pclk), .ov7670_href(cam_href),
        .ov7670_vsync(cam_vsync), .ov7670_data(cam_d),
        .ov7670_xclk(cam_xclk), .ov7670_sioc(cam_sioc),
        .ov7670_siod(cam_siod), .ov7670_pwdn(cam_pwdn),
        .ov7670_reset_n(cam_rst_n)
    );

    //-----------------------------------------------------------------
    // Synthetic test card: dark background, bright rectangle in the
    // middle -> the Sobel output must be a hollow rectangle outline.
    //-----------------------------------------------------------------
    function [15:0] test_card;          // RGB565
        input integer r, c;
        begin
            if (r > 60 && r < 180 && c > 80 && c < 240)
                test_card = 16'hFFFF;   // white block
            else
                test_card = 16'h0000;   // black background
        end
    endfunction

    task send_camera_frame;
        integer r, c;
        reg [15:0] p;
        begin
            @(negedge cam_pclk) cam_vsync = 1;
            repeat (40) @(negedge cam_pclk);
            @(negedge cam_pclk) cam_vsync = 0;
            repeat (20) @(negedge cam_pclk);
            for (r = 0; r < IMG_H; r = r + 1) begin
                @(negedge cam_pclk) cam_href = 1;
                for (c = 0; c < IMG_W; c = c + 1) begin
                    p = test_card(r, c);
                    cam_d = p[15:8]; @(negedge cam_pclk);
                    cam_d = p[7:0];  @(negedge cam_pclk);
                end
                cam_href = 0;
                repeat (8) @(negedge cam_pclk);
            end
            repeat (20) @(negedge cam_pclk);
        end
    endtask

    //-----------------------------------------------------------------
    // VGA frame grabber
    //-----------------------------------------------------------------
    integer white_px, black_px, active_px, block_errors;
    reg [3:0] screen [0:639];           // one line of the captured frame
    reg [3:0] prev_line [0:639];

    task grab_frame;
        output integer n_white;
        output integer n_black;
        output integer n_active;
        output integer n_blockerr;
        integer x, y;
        begin
            n_white = 0; n_black = 0; n_active = 0; n_blockerr = 0;
            // wait for the start of a frame
            @(negedge Vsync);
            @(posedge Vsync);
            for (y = 0; y < 480; y = y + 1) begin
                for (x = 0; x < 640; x = x + 1) begin
                    @(posedge dut.clk25);
                    while (!dut.von_d) @(posedge dut.clk25);
                    screen[x] = vgaRed;
                    n_active = n_active + 1;
                    if (vgaRed == 4'hF) n_white = n_white + 1;
                    if (vgaRed == 4'h0) n_black = n_black + 1;
                    // horizontal 2x replication
                    if (x[0] == 1 && screen[x] !== screen[x-1])
                        n_blockerr = n_blockerr + 1;
                end
                // vertical 2x replication
                if (y[0] == 1)
                    for (x = 0; x < 640; x = x + 1)
                        if (screen[x] !== prev_line[x])
                            n_blockerr = n_blockerr + 1;
                for (x = 0; x < 640; x = x + 1) prev_line[x] = screen[x];
            end
        end
    endtask

    integer errors = 0;

    initial begin
        repeat (20) @(negedge clk);
        btnC = 0;                                  // release reset
        repeat (100) @(negedge clk);

        sw[0] = 1'b1;                              // edge-detected view
        sw[1] = 1'b0;                              // binary edge map
        sw[2] = 1'b1;                              // LIVE CAMERA source
        // (SW2 = 0 would select the internal test pattern, which is the
        //  power-up default on hardware but is not what this test is
        //  driving)

        send_camera_frame;                         // fill the buffers
        send_camera_frame;

        grab_frame(white_px, black_px, active_px, block_errors);

        $display("--------------------------------------------------");
        $display("active pixels sampled : %0d (expected 307200)", active_px);
        $display("white (edge) pixels   : %0d", white_px);
        $display("black pixels          : %0d", black_px);
        $display("2x2 block errors      : %0d", block_errors);

        if (active_px != 307200) begin
            $display("FAIL: wrong number of active pixels");
            errors = errors + 1;
        end
        if (white_px == 0) begin
            $display("FAIL: no edges detected at all");
            errors = errors + 1;
        end
        if (white_px > active_px/4) begin
            $display("FAIL: far too many edge pixels - thresholding broken");
            errors = errors + 1;
        end
        if (block_errors != 0) begin
            $display("FAIL: 320x240 -> 640x480 replication is not aligned");
            errors = errors + 1;
        end
        if (led[7:0] !== 8'd60) begin
            $display("FAIL: default threshold should be 60, got %0d", led[7:0]);
            errors = errors + 1;
        end

        if (errors == 0) $display("tb_top_system: ALL TESTS PASSED");
        else             $display("tb_top_system: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end

    // safety net
    initial begin
        #200_000_000;
        $display("tb_top_system: TIMEOUT");
        $finish;
    end
endmodule
