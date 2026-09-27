`timescale 1ns / 1ps
//=====================================================================
// line_buffer.v - One image row of delay, implemented in Block RAM
//
//  This is a simple synchronous FIFO-style delay line: a pixel written
//  now appears on dout exactly LINE_LEN valid writes later.  Chaining
//  two of these gives access to rows r, r-1 and r-2 simultaneously,
//  which is what the 3x3 convolution window needs.
//
//  Only LINE_LEN bytes of storage are used per row, so the whole
//  windowing structure costs 2 x 320 x 8 bit = 5 kbit of BRAM instead
//  of a full frame.
//
//  Vivado infers a single-port distributed/block RAM with read-first
//  behaviour from this description.
//=====================================================================
module line_buffer #(
    parameter integer DATA_W   = 8,
    parameter integer LINE_LEN = 320
)(
    input  wire                clk,
    input  wire                rst,
    input  wire                we,      // advance the delay line
    input  wire [DATA_W-1:0]   din,
    output reg  [DATA_W-1:0]   dout
);
    localparam integer AW = (LINE_LEN <= 1) ? 1 : $clog2(LINE_LEN);

    (* ram_style = "block" *)
    reg [DATA_W-1:0] mem [0:LINE_LEN-1];
    reg [AW-1:0]     ptr;

    integer i;
    initial begin
        for (i = 0; i < LINE_LEN; i = i + 1) mem[i] = {DATA_W{1'b0}};
        ptr  = {AW{1'b0}};
        dout = {DATA_W{1'b0}};
    end

    always @(posedge clk) begin
        if (rst) begin
            ptr <= {AW{1'b0}};
        end else if (we) begin
            dout     <= mem[ptr];              // read old value first
            mem[ptr] <= din;                   // then overwrite
            ptr      <= (ptr == LINE_LEN-1) ? {AW{1'b0}} : ptr + 1'b1;
        end
    end
endmodule
