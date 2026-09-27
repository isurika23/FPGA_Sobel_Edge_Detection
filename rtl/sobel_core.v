`timescale 1ns / 1ps
//=====================================================================
// sobel_core.v - Pipelined 3x3 Sobel convolution + magnitude + threshold
//
//   Gx kernel        Gy kernel
//   -1  0 +1         +1 +2 +1
//   -2  0 +2          0  0  0
//   -1  0 +1         -1 -2 -1
//
//   |G| is approximated as |Gx| + |Gy| (avoids a square root, at the
//   cost of a small over-estimate for diagonal edges).
//
//   edge_out = (|Gx| + |Gy|) > threshold
//
//   Pipeline (throughput = 1 pixel/clock):
//     stage 1 : the six column sums -> Gx, Gy   (adds only, no DSP)
//     stage 2 : absolute values
//     stage 3 : magnitude sum, threshold compare
//
//   LATENCY = 3 clocks.  cx/cy are pushed through matching registers
//   so the caller always gets the coordinate belonging to the result.
//=====================================================================
module sobel_core #(
    parameter integer DATA_W = 8
)(
    input  wire              clk,
    input  wire              rst,
    input  wire              din_valid,
    input  wire [DATA_W-1:0] p11, p12, p13,
    input  wire [DATA_W-1:0] p21, p22, p23,
    input  wire [DATA_W-1:0] p31, p32, p33,
    input  wire [9:0]        cx_in,
    input  wire [9:0]        cy_in,
    input  wire [7:0]        threshold,

    output reg               dout_valid,
    output reg  [9:0]        cx_out,
    output reg  [9:0]        cy_out,
    output reg  [10:0]       magnitude,   // |Gx| + |Gy|, 0..2040
    output reg               edge_out     // 1 = edge pixel
);
    // worst case |Gx| = 4*255 = 1020 -> 12-bit signed is enough
    localparam integer SW = 12;

    //---------------- stage 1 : gradients -----------------------------
    reg signed [SW-1:0] gx_1, gy_1;
    reg                 v_1;
    reg [9:0]           cx_1, cy_1;

    wire signed [SW-1:0] gx_c =
          $signed({1'b0, p13}) + ($signed({1'b0, p23}) <<< 1) + $signed({1'b0, p33})
        - $signed({1'b0, p11}) - ($signed({1'b0, p21}) <<< 1) - $signed({1'b0, p31});

    wire signed [SW-1:0] gy_c =
          $signed({1'b0, p11}) + ($signed({1'b0, p12}) <<< 1) + $signed({1'b0, p13})
        - $signed({1'b0, p31}) - ($signed({1'b0, p32}) <<< 1) - $signed({1'b0, p33});

    //---------------- stage 2 : magnitudes ----------------------------
    reg [SW-1:0] agx_2, agy_2;
    reg          v_2;
    reg [9:0]    cx_2, cy_2;

    //---------------- stage 3 : sum + threshold -----------------------
    always @(posedge clk) begin
        if (rst) begin
            v_1 <= 1'b0; v_2 <= 1'b0; dout_valid <= 1'b0;
            gx_1 <= 0; gy_1 <= 0; agx_2 <= 0; agy_2 <= 0;
            magnitude <= 11'd0; edge_out <= 1'b0;
            cx_1 <= 0; cy_1 <= 0; cx_2 <= 0; cy_2 <= 0;
            cx_out <= 0; cy_out <= 0;
        end else begin
            // stage 1
            v_1  <= din_valid;
            gx_1 <= gx_c;
            gy_1 <= gy_c;
            cx_1 <= cx_in;
            cy_1 <= cy_in;

            // stage 2
            v_2   <= v_1;
            agx_2 <= gx_1[SW-1] ? (~gx_1 + 1'b1) : gx_1;
            agy_2 <= gy_1[SW-1] ? (~gy_1 + 1'b1) : gy_1;
            cx_2  <= cx_1;
            cy_2  <= cy_1;

            // stage 3
            dout_valid <= v_2;
            magnitude  <= agx_2[10:0] + agy_2[10:0];
            cx_out     <= cx_2;
            cy_out     <= cy_2;
            edge_out   <= ((agx_2[10:0] + agy_2[10:0]) > {3'b000, threshold});
        end
    end
endmodule
