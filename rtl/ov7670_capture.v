`timescale 1ns / 1ps
//=====================================================================
// ov7670_capture.v - Pixel-capture FSM (PCLK clock domain)
//
//  The OV7670 in RGB565 mode sends two bytes per pixel while HREF is
//  high.  VSYNC (active high by default) marks the start of a frame.
//
//  This module:
//    * re-assembles the 16-bit RGB565 pixel
//    * maintains column / row counters
//    * emits one pixel_valid pulse per complete pixel together with
//      its linear frame-buffer address (row*IMG_W + col)
//
//  Everything here runs on PCLK, which is asynchronous to the FPGA
//  system clock; the frame buffers perform the clock-domain crossing.
//=====================================================================
module ov7670_capture #(
    parameter integer IMG_W = 320,
    parameter integer IMG_H = 240,
    parameter integer AW    = 17           // clog2(320*240) = 17
)(
    input  wire        pclk,
    input  wire        rst,
    // camera side
    input  wire        vsync,
    input  wire        href,
    input  wire [7:0]  d,
    // pixel stream out
    output reg         pixel_valid,
    output reg  [15:0] pixel,             // RGB565
    output reg  [AW-1:0] addr,
    output reg  [9:0]  col,
    output reg  [9:0]  row,
    output reg         frame_start,       // 1-clock pulse at top of frame
    output reg         line_start         // 1-clock pulse at start of a row
);
    reg        byte_sel;
    reg [7:0]  hi_byte;
    reg        vsync_d, href_d;
    reg [9:0]  col_r, row_r;
    reg [AW-1:0] addr_r;

    always @(posedge pclk) begin
        if (rst) begin
            byte_sel    <= 1'b0;
            col_r       <= 10'd0;
            row_r       <= 10'd0;
            addr_r      <= {AW{1'b0}};
            pixel_valid <= 1'b0;
            frame_start <= 1'b0;
            line_start  <= 1'b0;
            vsync_d     <= 1'b0;
            href_d      <= 1'b0;
        end else begin
            vsync_d     <= vsync;
            href_d      <= href;
            pixel_valid <= 1'b0;
            frame_start <= 1'b0;
            line_start  <= 1'b0;

            if (vsync) begin
                // vertical blanking: reset all frame state
                byte_sel <= 1'b0;
                col_r    <= 10'd0;
                row_r    <= 10'd0;
                addr_r   <= {AW{1'b0}};
                if (!vsync_d) frame_start <= 1'b1;
            end else begin
                if (href && !href_d) begin
                    byte_sel   <= 1'b0;
                    col_r      <= 10'd0;
                    line_start <= 1'b1;
                end
                if (!href && href_d) begin
                    // end of a visible line
                    if (row_r != IMG_H-1) row_r <= row_r + 1'b1;
                end
                if (href) begin
                    if (!byte_sel) begin
                        hi_byte  <= d;
                        byte_sel <= 1'b1;
                    end else begin
                        byte_sel <= 1'b0;
                        if (col_r < IMG_W) begin
                            pixel       <= {hi_byte, d};
                            addr        <= addr_r;
                            col         <= col_r;
                            row         <= row_r;
                            pixel_valid <= 1'b1;
                            col_r       <= col_r + 1'b1;
                            addr_r      <= addr_r + 1'b1;
                        end
                    end
                end
            end
        end
    end
endmodule
