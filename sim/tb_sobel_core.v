`timescale 1ns / 1ps
//=====================================================================
// tb_sobel_core.v - Directed test of the Sobel convolution core
//
//  Checks the arithmetic against hand-computed values for a set of
//  classic 3x3 patterns: flat field, vertical edge, horizontal edge,
//  diagonal edge and an impulse.
//
//  Run:  xsim / Vivado "Run Simulation > Run Behavioral Simulation"
//        with tb_sobel_core set as the simulation top.
//=====================================================================
module tb_sobel_core;

    reg         clk = 0, rst = 1;
    reg         din_valid = 0;
    reg  [7:0]  p11,p12,p13,p21,p22,p23,p31,p32,p33;
    reg  [9:0]  cx_in = 0, cy_in = 0;
    reg  [7:0]  threshold = 8'd60;

    wire        dout_valid, edge_out;
    wire [9:0]  cx_out, cy_out;
    wire [10:0] magnitude;

    integer errors = 0;

    always #10 clk = ~clk;      // 50 MHz

    sobel_core #(.DATA_W(8)) dut (
        .clk(clk), .rst(rst), .din_valid(din_valid),
        .p11(p11), .p12(p12), .p13(p13),
        .p21(p21), .p22(p22), .p23(p23),
        .p31(p31), .p32(p32), .p33(p33),
        .cx_in(cx_in), .cy_in(cy_in), .threshold(threshold),
        .dout_valid(dout_valid), .cx_out(cx_out), .cy_out(cy_out),
        .magnitude(magnitude), .edge_out(edge_out)
    );

    //-----------------------------------------------------------------
    // Apply one window and check the result 3 clocks later
    //-----------------------------------------------------------------
    task apply_and_check;
        input [7:0] a,b,c,d,e,f,g,h,i;
        input [10:0] expect_mag;
        input [8*32-1:0] name;
        begin
            @(negedge clk);
            p11=a; p12=b; p13=c;
            p21=d; p22=e; p23=f;
            p31=g; p32=h; p33=i;
            cx_in = cx_in + 1;
            din_valid = 1;
            @(negedge clk);
            din_valid = 0;
            // LATENCY = 3
            @(negedge clk); @(negedge clk); @(negedge clk);
            if (magnitude !== expect_mag) begin
                $display("FAIL %0s : magnitude = %0d, expected %0d",
                         name, magnitude, expect_mag);
                errors = errors + 1;
            end else begin
                $display("PASS %0s : |Gx|+|Gy| = %0d  edge=%0b",
                         name, magnitude, edge_out);
            end
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);

        // ---- flat field: no gradient at all -------------------------
        //  Gx = 0, Gy = 0
        apply_and_check(8'd100,8'd100,8'd100,
                        8'd100,8'd100,8'd100,
                        8'd100,8'd100,8'd100, 11'd0, "flat field");

        // ---- ideal vertical edge (dark left, bright right) ----------
        //  Gx = (255+510+255) - (0+0+0) = 1020 ; Gy = 0
        apply_and_check(8'd0,8'd0,8'd255,
                        8'd0,8'd0,8'd255,
                        8'd0,8'd0,8'd255, 11'd1020, "vertical edge");

        // ---- ideal horizontal edge (bright top, dark bottom) --------
        //  Gy = (255+510+255) - 0 = 1020 ; Gx = 0
        apply_and_check(8'd255,8'd255,8'd255,
                        8'd0,  8'd0,  8'd0,
                        8'd0,  8'd0,  8'd0, 11'd1020, "horizontal edge");

        // ---- 45 degree diagonal ------------------------------------
        //  Gx = (255 + 2*255 + 255) - (0 + 2*0 + 255)   =  765
        //  Gy = (0 + 2*0 + 255) - (255 + 2*255 + 255)   = -765 -> 765
        //  |Gx| + |Gy| = 1530
        apply_and_check(8'd0,  8'd0,  8'd255,
                        8'd0,  8'd255,8'd255,
                        8'd255,8'd255,8'd255, 11'd1530, "diagonal edge");

        // ---- single bright impulse in the centre --------------------
        //  the centre weight is 0 in both kernels -> magnitude 0
        apply_and_check(8'd0,8'd0,8'd0,
                        8'd0,8'd255,8'd0,
                        8'd0,8'd0,8'd0, 11'd0, "centre impulse");

        // ---- gentle ramp, below and above threshold -----------------
        //  Gx = (10+2*10+10) - (0+0+0) = 40, Gy = 0
        threshold = 8'd60;
        apply_and_check(8'd0,8'd5,8'd10,
                        8'd0,8'd5,8'd10,
                        8'd0,8'd5,8'd10, 11'd40, "ramp (below thr)");
        if (edge_out !== 1'b0) begin
            $display("FAIL ramp: edge_out should be 0 at threshold 60");
            errors = errors + 1;
        end

        threshold = 8'd20;
        apply_and_check(8'd0,8'd5,8'd10,
                        8'd0,8'd5,8'd10,
                        8'd0,8'd5,8'd10, 11'd40, "ramp (above thr)");
        if (edge_out !== 1'b1) begin
            $display("FAIL ramp: edge_out should be 1 at threshold 20");
            errors = errors + 1;
        end

        $display("--------------------------------------------------");
        if (errors == 0) $display("tb_sobel_core: ALL TESTS PASSED");
        else             $display("tb_sobel_core: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
