`timescale 1ns / 1ps
//=====================================================================
// window_3x3.v - Streaming 3x3 neighbourhood generator
//
//  Consumes one pixel per clock (whenever din_valid is high, in raster
//  order) and presents the 3x3 window centred on the pixel that
//  entered one row and one column ago:
//
//        p11 p12 p13        (row r-2)
//        p21 p22 p23        (row r-1)   <- p22 is the centre
//        p31 p32 p33        (row r  )
//
//  TIMING NOTE
//  -----------
//  line_buffer has a REGISTERED output, so its latency is LINE_LEN+1
//  clocks.  To obtain a delay of exactly IMG_W (one image row) the
//  buffers are instantiated with LINE_LEN = IMG_W-1.
//
//  On the clock edge that consumes din(t) (column c, row r) the shift
//  registers latch:
//      sr0 <- columns c, c-1, c-2 of row r     (bottom of the window)
//      sr1 <- the same columns of row r-1      (centre row)
//      sr2 <- the same columns of row r-2      (top of the window)
//  so on the following clock the window centre is (row r-1, col c-1),
//  which is exactly what cx/cy report.
//
//  win_valid is asserted only when the whole 3x3 window lies inside
//  the image, i.e. centre coordinates 1..IMG_W-2 / 1..IMG_H-2.
//  Border pixels are never produced; the caller decides how to fill
//  them (this design writes 0 = "no edge").
//
//  Storage cost: 2 rows only (2 x 319 x 8 bit), NOT a whole frame.
//=====================================================================
module window_3x3 #(
    parameter integer DATA_W = 8,
    parameter integer IMG_W  = 320,
    parameter integer IMG_H  = 240
)(
    input  wire              clk,
    input  wire              rst,
    input  wire              frame_start,   // resync the row/col tracker
    input  wire              din_valid,
    input  wire [DATA_W-1:0] din,

    output reg               win_valid,
    output reg  [9:0]        cx,            // centre column
    output reg  [9:0]        cy,            // centre row
    output wire [DATA_W-1:0] p11, p12, p13,
    output wire [DATA_W-1:0] p21, p22, p23,
    output wire [DATA_W-1:0] p31, p32, p33
);
    wire [DATA_W-1:0] row1;   // pixel one row  behind din
    wire [DATA_W-1:0] row2;   // pixel two rows behind din

    // ---- two rows of delay (Block RAM) -------------------------------
    line_buffer #(.DATA_W(DATA_W), .LINE_LEN(IMG_W-1)) lb0 (
        .clk(clk), .rst(rst), .we(din_valid), .din(din),  .dout(row1));

    line_buffer #(.DATA_W(DATA_W), .LINE_LEN(IMG_W-1)) lb1 (
        .clk(clk), .rst(rst), .we(din_valid), .din(row1), .dout(row2));

    // ---- three horizontal shift registers ----------------------------
    // index [2] = leftmost (oldest) column, [0] = rightmost (newest)
    reg [DATA_W-1:0] sr0 [0:2];   // row r    (newest row  -> bottom)
    reg [DATA_W-1:0] sr1 [0:2];   // row r-1  (centre row)
    reg [DATA_W-1:0] sr2 [0:2];   // row r-2  (oldest row -> top)

    assign p11 = sr2[2]; assign p12 = sr2[1]; assign p13 = sr2[0];
    assign p21 = sr1[2]; assign p22 = sr1[1]; assign p23 = sr1[0];
    assign p31 = sr0[2]; assign p32 = sr0[1]; assign p33 = sr0[0];

    // ---- raster position tracking ------------------------------------
    reg [9:0] col, row;

    integer i;
    always @(posedge clk) begin
        if (rst || frame_start) begin
            col       <= 10'd0;
            row       <= 10'd0;
            win_valid <= 1'b0;
            cx        <= 10'd0;
            cy        <= 10'd0;
            for (i = 0; i < 3; i = i + 1) begin
                sr0[i] <= {DATA_W{1'b0}};
                sr1[i] <= {DATA_W{1'b0}};
                sr2[i] <= {DATA_W{1'b0}};
            end
        end else begin
            win_valid <= 1'b0;
            if (din_valid) begin
                sr0[2] <= sr0[1]; sr0[1] <= sr0[0]; sr0[0] <= din;
                sr1[2] <= sr1[1]; sr1[1] <= sr1[0]; sr1[0] <= row1;
                sr2[2] <= sr2[1]; sr2[1] <= sr2[0]; sr2[0] <= row2;

                // centre of the window currently on the outputs
                if (col >= 10'd2 && row >= 10'd2) begin
                    win_valid <= 1'b1;
                    cx        <= col - 10'd1;
                    cy        <= row - 10'd1;
                end

                if (col == IMG_W-1) begin
                    col <= 10'd0;
                    row <= (row == IMG_H-1) ? 10'd0 : row + 1'b1;
                end else begin
                    col <= col + 1'b1;
                end
            end
        end
    end
endmodule
