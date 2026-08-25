`timescale 1ns / 1ps
//=====================================================================
// tb_test_pattern.v - Internal video source check
//
//  Verifies that test_pattern_gen produces exactly the stream shape
//  the rest of the pipeline expects, because if it does not, the
//  camera-free demo shows garbage and it is not obvious why:
//
//    * frame_start fires once per frame, before the first pixel and
//      never at the same time as a valid pixel
//    * exactly IMG_W*IMG_H pixels per frame
//    * addresses run 0,1,2,... with no gaps or repeats
//    * the picture actually changes between frames (the moving circle
//      is what proves the display is live rather than frozen)
//    * the frame contains a real spread of grey levels, not a
//      constant field
//=====================================================================
module tb_test_pattern;

    localparam integer IMG_W = 64;
    localparam integer IMG_H = 48;
    localparam integer AW    = 17;
    localparam integer BLANK = 40;

    reg  clk = 0, rst = 1, enable = 1;
    wire pixel_valid, frame_start;
    wire [7:0] gray;
    wire [AW-1:0] addr;

    integer errors = 0;
    integer count = 0, frames = 0;
    integer expect_addr = 0;
    integer f1_sum = 0, f2_sum = 0;
    integer minv = 255, maxv = 0;
    integer valid_and_fstart = 0;

    always #5 clk = ~clk;

    test_pattern_gen #(
        .IMG_W(IMG_W), .IMG_H(IMG_H), .AW(AW),
        .BLANK_CYCLES(BLANK), .USE_IMAGE_ROM(0)
    ) dut (
        .clk(clk), .rst(rst), .enable(enable), .rom_select(1'b0),
        .pixel_valid(pixel_valid), .gray(gray), .addr(addr),
        .frame_start(frame_start)
    );

    always @(posedge clk) if (!rst) begin
        if (frame_start) begin
            if (pixel_valid) valid_and_fstart = valid_and_fstart + 1;
            frames      = frames + 1;
            expect_addr = 0;
            if (frames > 1 && count != IMG_W*IMG_H) begin
                $display("FAIL: frame %0d delivered %0d pixels, expected %0d",
                         frames-1, count, IMG_W*IMG_H);
                errors = errors + 1;
            end
            count = 0;
        end
        if (pixel_valid) begin
            if (addr !== expect_addr[AW-1:0]) begin
                $display("FAIL: pixel %0d of frame %0d has addr %0d, expected %0d",
                         count, frames, addr, expect_addr);
                errors = errors + 1;
            end
            expect_addr = expect_addr + 1;
            count       = count + 1;
            if (gray < minv) minv = gray;
            if (gray > maxv) maxv = gray;
            if (frames == 1) f1_sum = f1_sum + gray;
            if (frames == 2) f2_sum = f2_sum + gray;
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;

        // three complete frames
        wait (frames == 4);
        @(negedge clk);

        $display("--------------------------------------------------");
        $display("frames seen        : %0d", frames);
        $display("grey range         : %0d .. %0d", minv, maxv);
        $display("frame 1 pixel sum  : %0d", f1_sum);
        $display("frame 2 pixel sum  : %0d", f2_sum);

        if (valid_and_fstart != 0) begin
            $display("FAIL: frame_start overlapped a valid pixel %0d time(s)",
                     valid_and_fstart);
            errors = errors + 1;
        end
        if (maxv - minv < 100) begin
            $display("FAIL: picture is too flat to be a useful test card");
            errors = errors + 1;
        end
        if (f1_sum == f2_sum) begin
            $display("FAIL: consecutive frames are identical - the moving");
            $display("      element is not moving, so a frozen display");
            $display("      would be indistinguishable from a live one");
            errors = errors + 1;
        end

        if (errors == 0) $display("tb_test_pattern: ALL TESTS PASSED");
        else             $display("tb_test_pattern: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end

    initial begin
        #10_000_000;
        $display("tb_test_pattern: TIMEOUT");
        $finish;
    end
endmodule
