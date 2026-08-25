`timescale 1ns / 1ps
//=====================================================================
// rgb565_to_gray.v - Luminance conversion, ITU-R BT.601 weights
//
//     Y = 0.299 R + 0.587 G + 0.114 B
//       ~ (77*R + 150*G + 29*B) >> 8
//
//  The 5/6/5 channels are first expanded to a full 8-bit range by
//  replicating the most-significant bits (so 5'b11111 -> 8'hFF).
//  One pipeline register: dout is valid one clock after din_valid.
//=====================================================================
module rgb565_to_gray (
    input  wire        clk,
    input  wire        rst,
    input  wire        din_valid,
    input  wire [15:0] din,            // RGB565
    output reg         dout_valid,
    output reg  [7:0]  dout            // 8-bit luminance
);
    wire [7:0] r = {din[15:11], din[15:13]};
    wire [7:0] g = {din[10:5],  din[10:9]};
    wire [7:0] b = {din[4:0],   din[4:2]};

    wire [17:0] sum = r*8'd77 + g*8'd150 + b*8'd29;

    always @(posedge clk) begin
        if (rst) begin
            dout_valid <= 1'b0;
            dout       <= 8'd0;
        end else begin
            dout_valid <= din_valid;
            dout       <= sum[15:8];
        end
    end
endmodule
