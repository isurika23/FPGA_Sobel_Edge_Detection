`timescale 1ns / 1ps
//=====================================================================
// tb_window_3x3.v - Line-buffer / window generator verification
//
//  Streams a small synthetic image whose pixel value equals its own
//  linear index (row*IMG_W + col) mod 256, then checks that every
//  window the DUT emits contains exactly the nine expected neighbours
//  of the reported centre coordinate.
//
//  This is the test called for in section 5.3 of the proposal
//  ("simulate the line buffer in isolation ... confirm the correct
//   3x3 window is presented at each cycle, including border handling").
//=====================================================================
module tb_window_3x3;

    localparam integer IMG_W = 16;
    localparam integer IMG_H = 12;

    reg        clk = 0, rst = 1;
    reg        frame_start = 0;
    reg        din_valid = 0;
    reg  [7:0] din = 0;

    wire        win_valid;
    wire [9:0]  cx, cy;
    wire [7:0]  p11,p12,p13,p21,p22,p23,p31,p32,p33;

    integer errors  = 0;
    integer windows = 0;
    integer r, c;

    always #5 clk = ~clk;

    window_3x3 #(.DATA_W(8), .IMG_W(IMG_W), .IMG_H(IMG_H)) dut (
        .clk(clk), .rst(rst), .frame_start(frame_start),
        .din_valid(din_valid), .din(din),
        .win_valid(win_valid), .cx(cx), .cy(cy),
        .p11(p11), .p12(p12), .p13(p13),
        .p21(p21), .p22(p22), .p23(p23),
        .p31(p31), .p32(p32), .p33(p33)
    );

    // reference image
    function [7:0] pix;
        input integer rr, cc;
        begin
            pix = (rr*IMG_W + cc) % 256;
        end
    endfunction

    task check_window;
        integer x, y;
        begin
            x = cx; y = cy;
            windows = windows + 1;
            if (x < 1 || x > IMG_W-2 || y < 1 || y > IMG_H-2) begin
                $display("FAIL: window centre (%0d,%0d) is outside the valid region", x, y);
                errors = errors + 1;
            end
            if (p11 !== pix(y-1,x-1) || p12 !== pix(y-1,x) || p13 !== pix(y-1,x+1) ||
                p21 !== pix(y,  x-1) || p22 !== pix(y,  x) || p23 !== pix(y,  x+1) ||
                p31 !== pix(y+1,x-1) || p32 !== pix(y+1,x) || p33 !== pix(y+1,x+1)) begin
                $display("FAIL at centre (%0d,%0d)", x, y);
                $display("   got      %3d %3d %3d / %3d %3d %3d / %3d %3d %3d",
                         p11,p12,p13,p21,p22,p23,p31,p32,p33);
                $display("   expected %3d %3d %3d / %3d %3d %3d / %3d %3d %3d",
                         pix(y-1,x-1),pix(y-1,x),pix(y-1,x+1),
                         pix(y,  x-1),pix(y,  x),pix(y,  x+1),
                         pix(y+1,x-1),pix(y+1,x),pix(y+1,x+1));
                errors = errors + 1;
            end
        end
    endtask

    // continuously check whenever a window is presented
    always @(posedge clk) if (!rst && win_valid) check_window;

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        @(negedge clk);
        frame_start = 1; @(negedge clk); frame_start = 0;

        // stream the whole frame, one pixel per clock
        for (r = 0; r < IMG_H; r = r + 1)
            for (c = 0; c < IMG_W; c = c + 1) begin
                @(negedge clk);
                din       = pix(r, c);
                din_valid = 1;
            end
        @(negedge clk); din_valid = 0;
        repeat (10) @(negedge clk);

        $display("--------------------------------------------------");
        $display("windows checked : %0d  (expected %0d)",
                 windows, (IMG_W-2)*(IMG_H-2));
        if (errors == 0 && windows == (IMG_W-2)*(IMG_H-2))
             $display("tb_window_3x3: ALL TESTS PASSED");
        else $display("tb_window_3x3: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
