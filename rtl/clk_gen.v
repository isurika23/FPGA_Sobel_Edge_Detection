`timescale 1ns / 1ps
//=====================================================================
// clk_gen.v  -  Clock generation for the Basys3 Sobel pipeline
//
//  100 MHz board clock  ->  MMCM  ->  25 MHz
//
//  25 MHz is used for:
//    * VGA pixel clock (640x480 @ 60 Hz)
//    * OV7670 XCLK (master clock into the camera)
//
//  Target: xc7a35tcpg236-1 (Basys3)
//=====================================================================
module clk_gen (
    input  wire clk_100,      // W5 on Basys3
    output wire clk_25,       // pixel clock / camera XCLK (on a BUFG)
    output wire clk_25_raw,   // same clock BEFORE the BUFG
    output wire locked
);

    wire clk_fb;
    wire clk_25_int;

    MMCME2_BASE #(
        .BANDWIDTH        ("OPTIMIZED"),
        .CLKFBOUT_MULT_F  (10.0),   // VCO = 100 MHz * 10 = 1000 MHz
        .CLKFBOUT_PHASE   (0.0),
        .CLKIN1_PERIOD    (10.0),   // 100 MHz
        .CLKOUT0_DIVIDE_F (40.0),   // 1000 / 40 = 25 MHz
        .CLKOUT0_DUTY_CYCLE(0.5),
        .CLKOUT0_PHASE    (0.0),
        .DIVCLK_DIVIDE    (1),
        .REF_JITTER1      (0.0),
        .STARTUP_WAIT     ("FALSE")
    ) mmcm_i (
        .CLKOUT0  (clk_25_int),
        .CLKOUT0B (), .CLKOUT1(), .CLKOUT1B(),
        .CLKOUT2(),  .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(),  .CLKOUT5(),  .CLKOUT6(),
        .CLKFBOUT (clk_fb),
        .CLKFBOUTB(),
        .LOCKED   (locked),
        .CLKIN1   (clk_100),
        .PWRDWN   (1'b0),
        .RST      (1'b0),
        .CLKFBIN  (clk_fb)
    );

    BUFG bufg_25 (.I(clk_25_int), .O(clk_25));

    // Brought out un-buffered so top_sobel can feed it into the
    // BUFGMUX_CTRL that selects the camera-domain clock.  Cascading
    // one global buffer into another is discouraged, so the mux takes
    // the MMCM output directly instead of clk_25.
    assign clk_25_raw = clk_25_int;

endmodule
