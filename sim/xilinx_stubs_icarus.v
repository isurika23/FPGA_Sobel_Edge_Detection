`timescale 1ns / 1ps
//=====================================================================
// xilinx_stubs_icarus.v
//
//  Behavioural stand-ins for the four Xilinx primitives used by
//  clk_gen.v and top_sobel.v, so the design can also be simulated with
//  open-source tools (Icarus Verilog, Verilator).
//
//  *** DO NOT ADD THIS FILE TO THE VIVADO PROJECT ***
//  Vivado supplies the real MMCME2_BASE / BUFG / ODDR / IOBUF from
//  UNISIM and will report a duplicate-module error if this file is
//  included.
//
//  The stub MMCM passes CLKIN1 straight through, so an Icarus run of
//  tb_top_system uses a 100 MHz "pixel clock".  That does not change
//  any functional behaviour, only the simulated wall-clock timing.
//=====================================================================
module MMCME2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter CLKFBOUT_MULT_F = 5.0,
    parameter CLKFBOUT_PHASE = 0.0,
    parameter CLKIN1_PERIOD = 0.0,
    parameter CLKOUT0_DIVIDE_F = 1.0,
    parameter CLKOUT0_DUTY_CYCLE = 0.5,
    parameter CLKOUT0_PHASE = 0.0,
    parameter DIVCLK_DIVIDE = 1,
    parameter REF_JITTER1 = 0.0,
    parameter STARTUP_WAIT = "FALSE"
)(
    output CLKOUT0, CLKOUT0B, CLKOUT1, CLKOUT1B,
    output CLKOUT2, CLKOUT2B, CLKOUT3, CLKOUT3B,
    output CLKOUT4, CLKOUT5, CLKOUT6,
    output CLKFBOUT, CLKFBOUTB,
    output LOCKED,
    input  CLKIN1, PWRDWN, RST, CLKFBIN
);
    assign CLKOUT0  = CLKIN1;
    assign CLKFBOUT = CLKIN1;
    assign LOCKED   = 1'b1;
endmodule

module BUFG (input I, output O);
    assign O = I;
endmodule

module ODDR #(
    parameter DDR_CLK_EDGE = "OPPOSITE_EDGE",
    parameter INIT = 1'b0,
    parameter SRTYPE = "SYNC"
)(
    output Q, input C, CE, D1, D2, R, S
);
    assign Q = C;      // D1=1, D2=0 in this design -> Q follows C
endmodule

module IOBUF #(
    parameter DRIVE = 12,
    parameter IOSTANDARD = "DEFAULT",
    parameter SLEW = "SLOW"
)(
    output O,          // read back from the pad
    inout  IO,         // the pad
    input  I,          // value to drive
    input  T           // 1 = high-Z, 0 = drive
);
    assign IO = T ? 1'bz : I;
    assign O  = IO;
endmodule

module BUFGMUX_CTRL (
    output O,
    input  I0, I1, S
);
    // The real primitive is glitchless (it waits for the currently
    // selected clock to go low).  For simulation a plain mux is
    // sufficient because the testbenches do not switch mid-run.
    assign O = S ? I1 : I0;
endmodule
