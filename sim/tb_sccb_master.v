`timescale 1ns / 1ps
//=====================================================================
// tb_sccb_master.v - SCCB write transaction check
//
//  A bus monitor samples SIOD on every rising edge of SIOC and
//  reconstructs the 27-bit 3-phase write, then compares it against the
//  values that were requested.  It also checks that START and STOP
//  conditions are generated.
//
//  The open-drain bus is modelled here the same way the hardware
//  builds it: the DUT exposes siod_o / siod_t / siod_i and the
//  testbench closes the loop through a pull-up, exactly as the IOBUF
//  in top_sobel.v does.
//
//  A simple slave model pulls the line low during the three
//  don't-care bits so that the acknowledge-detection logic can be
//  tested from both sides: present (ack_error stays 0) and absent
//  (ack_error latches to 1).
//
//  This is the pre-hardware half of proposal section 5.2 (the other
//  half is a logic-analyser / ILA capture on the real board).
//=====================================================================
module tb_sccb_master;

    reg  clk = 0, rst = 1, start = 0;
    reg  [7:0] dev = 8'h42, reg_a = 8'h12, val = 8'h04;
    wire ready, ack_error, sioc;
    wire siod_o, siod_t;

    // ---- open-drain bus ---------------------------------------------
    wire siod;
    pullup(siod);                          // the SCCB bus pull-up
    assign siod = siod_t ? 1'bz : siod_o;  // master, open drain

    reg  slave_present = 1;
    reg  slave_low     = 0;
    assign siod = slave_low ? 1'b0 : 1'bz; // slave acknowledge

    integer errors = 0;
    integer nbits  = 0;
    integer starts = 0, stops = 0, edges = 0;
    reg [26:0] captured;

    always #20 clk = ~clk;   // 25 MHz

    sccb_master #(.CLK_HZ(25_000_000), .SCCB_HZ(400_000)) dut (
        .clk(clk), .rst(rst), .start(start),
        .dev_addr(dev), .reg_addr(reg_a), .data(val),
        .ready(ready), .ack_error(ack_error), .sioc(sioc),
        .siod_o(siod_o), .siod_t(siod_t), .siod_i(siod)
    );

    // ---- bus monitor -----------------------------------------------
    // NOTE: SIOC also pulses high once more as part of the STOP
    // condition (SCL must be high before SDA is released), so the
    // monitor deliberately stops sampling after the 27 payload bits.
    always @(posedge sioc) begin
        edges = edges + 1;
        if (nbits < 27) begin
            captured = {captured[25:0], siod};
            nbits    = nbits + 1;
        end
    end

    // ---- slave acknowledge model ------------------------------------
    // The slave keeps its OWN bit counter rather than reusing the
    // monitor's, so the two always blocks cannot race on the same
    // clock edge, and so that it stops counting after bit 26 and
    // therefore never holds the line low across the STOP condition.
    //
    // Bits 8, 17 and 26 are the don't-care bits.  The line is driven
    // low just after the rising edge - so the monitor still samples
    // the master's value - and released on the falling edge.
    integer sbit = 0;

    // "&& !slave_low" so the slave does not mistake its OWN acknowledge
    // pull for a new START condition
    always @(negedge siod)
        if (sioc === 1'b1 && !slave_low) sbit = 0;        // START seen

    always @(posedge sioc) begin
        #1;
        if (slave_present && (sbit == 8 || sbit == 17 || sbit == 26))
            slave_low = 1;
        sbit = sbit + 1;
    end

    always @(negedge sioc) slave_low = 0;

    // START = SIOD falls while SIOC high ; STOP = SIOD rises while high.
    // The slave's acknowledge also pulls SIOD low while SIOC is high,
    // so it is excluded here - otherwise every ack would be miscounted
    // as a START.
    always @(negedge siod)
        if (sioc === 1'b1 && !slave_low) starts = starts + 1;
    always @(posedge siod)
        if (sioc === 1'b1 && !slave_low) stops  = stops  + 1;

    task do_write;
        input [7:0] a, b, c;
        begin
            nbits = 0; captured = 0; edges = 0;
            @(negedge clk); dev = a; reg_a = b; val = c; start = 1;
            @(negedge clk); start = 0;
            wait (ready == 1'b0);
            wait (ready == 1'b1);
            @(negedge clk);
            if (nbits !== 27) begin
                $display("FAIL: only %0d payload bits, expected 27", nbits);
                errors = errors + 1;
            end
            if (edges !== 28) begin
                $display("FAIL: %0d SIOC pulses, expected 28 (27 bits + STOP)",
                         edges);
                errors = errors + 1;
            end
            if (captured !== {a, 1'b1, b, 1'b1, c, 1'b1}) begin
                $display("FAIL: bus saw %027b", captured);
                $display("      expected %027b", {a,1'b1,b,1'b1,c,1'b1});
                errors = errors + 1;
            end else begin
                $display("PASS: write %02h -> reg %02h = %02h", a, b, c);
            end
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        repeat (4) @(negedge clk);

        //------------------------------------------- slave responding
        slave_present = 1;
        do_write(8'h42, 8'h12, 8'h80);   // COM7 soft reset
        do_write(8'h42, 8'h40, 8'hD0);   // COM15 RGB565
        do_write(8'h42, 8'h11, 8'h01);   // CLKRC

        if (ack_error !== 1'b0) begin
            $display("FAIL: ack_error set even though the slave acknowledged");
            errors = errors + 1;
        end else begin
            $display("PASS: acknowledge detected on all three bytes");
        end

        //--------------------------------------- slave NOT responding
        // (this is what an unwired or unpowered camera looks like)
        @(negedge clk); rst = 1;
        repeat (4) @(negedge clk); rst = 0;
        repeat (4) @(negedge clk);

        slave_present = 0;
        do_write(8'h42, 8'h12, 8'h04);

        if (ack_error !== 1'b1) begin
            $display("FAIL: missing acknowledge was not reported");
            errors = errors + 1;
        end else begin
            $display("PASS: missing acknowledge reported on ack_error");
        end

        $display("--------------------------------------------------");
        $display("START conditions: %0d   STOP conditions: %0d", starts, stops);
        if (starts < 4) begin
            $display("FAIL: missing START condition(s)");
            errors = errors + 1;
        end
        if (stops < 4) begin
            $display("FAIL: missing STOP condition(s)");
            errors = errors + 1;
        end
        if (errors == 0) $display("tb_sccb_master: ALL TESTS PASSED");
        else             $display("tb_sccb_master: %0d FAILURE(S)", errors);
        $display("--------------------------------------------------");
        $finish;
    end
endmodule
