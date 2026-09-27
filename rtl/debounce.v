`timescale 1ns / 1ps
//=====================================================================
// debounce.v - Debounce a mechanical push-button and emit a one-clock
//              tick on each clean 0->1 transition.
//              (adapted from debounce_explicit.v of the reference design)
//=====================================================================
module debounce #(
    parameter integer CLK_HZ  = 25_000_000,
    parameter integer MS      = 10                 // debounce window
)(
    input  wire clk,
    input  wire rst,
    input  wire sw,          // raw, asynchronous button
    output reg  level,       // debounced level
    output reg  tick         // 1-clock pulse on rising edge
);
    localparam integer LIMIT = (CLK_HZ/1000)*MS;

    reg  sync0, sync1;
    reg [$clog2(LIMIT+1)-1:0] cnt;

    // 2-FF synchroniser (button is asynchronous to clk)
    always @(posedge clk) begin
        sync0 <= sw;
        sync1 <= sync0;
    end

    always @(posedge clk) begin
        tick <= 1'b0;
        if (rst) begin
            cnt   <= 0;
            level <= 1'b0;
        end else if (sync1 != level) begin
            if (cnt == LIMIT) begin
                cnt   <= 0;
                level <= sync1;
                tick  <= sync1;          // pulse only on 0->1
            end else begin
                cnt <= cnt + 1'b1;
            end
        end else begin
            cnt <= 0;
        end
    end
endmodule
