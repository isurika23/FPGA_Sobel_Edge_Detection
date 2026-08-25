`timescale 1ns / 1ps
//=====================================================================
// tb_ov7670_capture.v - Capture FSM checked against a behavioural
//                       OV7670 model
//
//  The model reproduces the timing described in the OV7670 datasheet
//  for RGB565 output: VSYNC high during the frame gap, HREF high for
//  each visible line, two PCLK-aligned bytes per pixel.
//
//  The test confirms:
//    * exactly IMG_W*IMG_H pixel_valid pulses per frame
//    * addresses increment 0,1,2,... across the frame
//    * the re-assembled 16-bit pixel matches the transmitted bytes
//    * frame_start fires exactly once per frame
//=====================================================================
module tb_ov7670_capture;

    localparam integer IMG_W = 16;
    localparam integer IMG_H =  8;
    localparam integer AW    = 17;

    reg pclk = 0, rst = 1;
    reg vsync = 0, href = 0;
    reg [7:0] d = 0;

    wire        pixel_valid, frame_start, line_start;
    wire [15:0] pixel;
    wire [AW-1:0] addr;
    wire [9:0]  col, row;

    integer errors = 0, count = 0, frames = 0;
    integer r, c;
    reg [15:0] expect_pixel;

    always #10 pclk = ~pclk;   // 25 MHz-ish

    ov7670_capture #(.IMG_W(IMG_W), .IMG_H(IMG_H), .AW(AW)) dut (
        .pclk(pclk), .rst(rst),
        .vsync(vsync), .href(href), .d(d),
        .pixel_valid(pixel_valid), .pixel(pixel), .addr(addr),
        .col(col), .row(row),
        .frame_start(frame_start), .line_start(line_start)
    );

    function [15:0] pat;      // synthetic RGB565 pattern
        input integer rr, cc;
        begin
            pat = {rr[4:0], cc[5:0], rr[4:0]};
        end
    endfunction

    always @(posedge pclk) if (!rst && frame_start) frames = frames + 1;

    always @(posedge pclk) begin
        if (!rst && pixel_valid) begin
            expect_pixel = pat(count / IMG_W, count % IMG_W);
            if (addr !== count[AW-1:0]) begin
                $display("FAIL: pixel %0d has addr %0d", count, addr);
                errors = errors + 1;
            end
            if (pixel !== expect_pixel) begin
                $display("FAIL: pixel %0d = %04h, expected %04h",
                         count, pixel, expect_pixel);
                errors = errors + 1;
            end
            count = count + 1;
        end
    end

    // ---- OV7670 behavioural model ----------------------------------
    task send_frame;
        integer rr, cc;
        reg [15:0] p;
        begin
            // vertical sync pulse
            @(negedge pclk) vsync = 1;
            repeat (20) @(negedge pclk);
            @(negedge pclk) vsync = 0;
            repeat (10) @(negedge pclk);

            for (rr = 0; rr < IMG_H; rr = rr + 1) begin
                @(negedge pclk) href = 1;
                for (cc = 0; cc < IMG_W; cc = cc + 1) begin
                    p = pat(rr, cc);
                    d = p[15:8];  @(negedge pclk);
                    d = p[7:0];   @(negedge pclk);
                end
                href = 0;
                repeat (6) @(negedge pclk);      // horizontal blanking
            end
            repeat (10) @(negedge pclk);
        end
    endtask

    initial begin
        repeat (4) @(negedge pclk);
        rst = 0;

        send_frame;

        $display("--------------------------------------------------");
        $display("pixels captured : %0d (expected %0d)", count, IMG_W*IMG_H);
        $display("frame_start pulses : %0d (expected 1)", frames);
        if (count != IMG_W*IMG_H) errors = errors + 1;
        if (frames != 1)          errors = errors + 1;
        if (errors == 0) $display("tb_ov7670_capture: ALL TESTS PASSED");
        else             $display("tb_ov7670_capture: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
