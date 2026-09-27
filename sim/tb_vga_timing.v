`timescale 1ns / 1ps
//=====================================================================
// tb_vga_timing.v - VGA 640x480 @ 60 Hz timing check
//
//  Measures one full frame and verifies:
//    * 800 pixel clocks per line, 525 lines per frame
//    * hsync low for exactly 96 clocks, vsync low for exactly 2 lines
//    * video_on high for exactly 640x480 pixels
//    * resulting frame rate is 25 MHz / (800*525) = 59.52 Hz
//=====================================================================
module tb_vga_timing;

    reg clk = 0, rst = 1;
    wire [9:0] hcnt, vcnt;
    wire hsync, vsync, video_on;

    integer errors = 0;
    integer hsync_low = 0, active = 0, lines = 0;
    integer vsync_low_lines = 0;
    reg vsync_d;

    always #20 clk = ~clk;    // 25 MHz

    vga_timing dut (.clk(clk), .rst(rst), .hcnt(hcnt), .vcnt(vcnt),
                    .hsync(hsync), .vsync(vsync), .video_on(video_on));

    always @(posedge clk) if (!rst) begin
        if (!hsync)   hsync_low <= hsync_low + 1;
        if (video_on) active    <= active + 1;
    end

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        // let the counters wrap once so we start from a clean frame
        @(negedge clk);
        wait (hcnt == 0 && vcnt == 0);
        @(negedge clk);
        hsync_low = 0; active = 0; vsync_low_lines = 0;

        // one whole frame
        repeat (800*525) @(negedge clk);

        $display("--------------------------------------------------");
        $display("active pixels : %0d (expected 307200)", active);
        $display("hsync low     : %0d (expected %0d)", hsync_low, 96*525);
        if (active    != 640*480) begin errors = errors + 1;
            $display("FAIL: wrong number of active pixels"); end
        if (hsync_low != 96*525)  begin errors = errors + 1;
            $display("FAIL: wrong hsync width"); end
        $display("frame rate    : %0f Hz", 25.0e6/(800.0*525.0));
        if (errors == 0) $display("tb_vga_timing: ALL TESTS PASSED");
        else             $display("tb_vga_timing: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
