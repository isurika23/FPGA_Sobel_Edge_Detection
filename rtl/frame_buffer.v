`timescale 1ns / 1ps
//=====================================================================
// frame_buffer.v - Dual-clock simple dual-port Block RAM
//
//  Port A : write only, camera PCLK domain
//  Port B : read  only, VGA pixel-clock domain
//
//  This is the ONLY place where the camera and display clock domains
//  meet.  It is not used by the convolution itself (that works from
//  the line buffers) - it exists purely to decouple the free-running
//  camera from the free-running VGA scan.
//
//  Read latency: 1 clock (registered output).
//=====================================================================
module frame_buffer #(
    parameter integer DATA_W = 8,
    parameter integer DEPTH  = 76800,        // 320 x 240
    parameter integer AW     = 17
)(
    // write port
    input  wire              clk_w,
    input  wire              we,
    input  wire [AW-1:0]     addr_w,
    input  wire [DATA_W-1:0] din,
    // read port
    input  wire              clk_r,
    input  wire [AW-1:0]     addr_r,
    output reg  [DATA_W-1:0] dout
);
    (* ram_style = "block" *)
    reg [DATA_W-1:0] mem [0:DEPTH-1];

    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) mem[i] = {DATA_W{1'b0}};
        dout = {DATA_W{1'b0}};
    end

    always @(posedge clk_w) begin
        if (we && addr_w < DEPTH) mem[addr_w] <= din;
    end

    always @(posedge clk_r) begin
        dout <= mem[addr_r];
    end
endmodule
