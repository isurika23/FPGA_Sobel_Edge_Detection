`timescale 1ns / 1ps
//=====================================================================
// vga_timing.v - 640 x 480 @ 60 Hz VGA timing generator
//
//   pixel clock = 25.175 MHz (25.000 MHz from the MMCM is well within
//   the tolerance every monitor accepts)
//
//   horizontal : 640 visible + 16 front + 96 sync + 48 back = 800
//   vertical   : 480 visible + 10 front +  2 sync + 33 back = 525
//   both sync pulses are ACTIVE LOW
//=====================================================================
module vga_timing (
    input  wire       clk,        // 25 MHz
    input  wire       rst,
    output reg  [9:0] hcnt,
    output reg  [9:0] vcnt,
    output reg        hsync,
    output reg        vsync,
    output reg        video_on
);
    localparam H_VIS = 640, H_FP = 16, H_SY = 96, H_BP = 48;
    localparam V_VIS = 480, V_FP = 10, V_SY = 2,  V_BP = 33;
    localparam H_TOT = H_VIS + H_FP + H_SY + H_BP;   // 800
    localparam V_TOT = V_VIS + V_FP + V_SY + V_BP;   // 525

    always @(posedge clk) begin
        if (rst) begin
            hcnt <= 10'd0;
            vcnt <= 10'd0;
        end else begin
            if (hcnt == H_TOT-1) begin
                hcnt <= 10'd0;
                vcnt <= (vcnt == V_TOT-1) ? 10'd0 : vcnt + 1'b1;
            end else begin
                hcnt <= hcnt + 1'b1;
            end
        end
    end

    always @(posedge clk) begin
        hsync    <= ~((hcnt >= H_VIS + H_FP) && (hcnt < H_VIS + H_FP + H_SY));
        vsync    <= ~((vcnt >= V_VIS + V_FP) && (vcnt < V_VIS + V_FP + V_SY));
        video_on <= (hcnt < H_VIS) && (vcnt < V_VIS);
    end
endmodule
