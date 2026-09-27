`timescale 1ns / 1ps
//=====================================================================
// sccb_master.v - Write-only SCCB (Serial Camera Control Bus) master
//
//  SCCB is I2C-like.  A "3-phase write" transmits:
//      START | ID_ADDR(8) + Don't-care(1) | SUB_ADDR(8) + DC(1) |
//            | DATA(8) + DC(1) | STOP
//
//  BUS INTERFACE
//  -------------
//  SIOD is open-drain and is brought out as three separate signals
//  rather than an inout, so the top level can instantiate an explicit
//  IOBUF:
//
//      siod_o  always 0    - the only value ever driven
//      siod_t  1 = release the line (high-Z, pull-up wins)
//                0 = drive it low
//      siod_i  the value read back from the pad
//
//  Splitting it this way keeps both the input and the output buffer
//  present, which is what Vivado's DRC RPBF-3 asks for.
//
//  siod_i is sampled during the three don't-care bits: the OV7670
//  pulls the line low there to acknowledge, so a high sample means the
//  camera did not respond.  This is reported on ack_error as a
//  bring-up aid - SCCB does not strictly require the acknowledge, so
//  the FSM never acts on it.
//
//  Bit rate is derived from CLK_HZ; the OV7670 accepts up to 400 kHz,
//  100 kHz is used here for margin on long PMOD jumper wires.
//=====================================================================
module sccb_master #(
    parameter integer CLK_HZ   = 25_000_000,
    parameter integer SCCB_HZ  = 100_000
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       start,        // 1-clock pulse: begin a write
    input  wire [7:0] dev_addr,     // 0x42 for the OV7670 (write)
    input  wire [7:0] reg_addr,
    input  wire [7:0] data,
    output reg        ready,        // high when idle / able to accept start
    output reg        ack_error,    // sticky: a slave never acknowledged
    output reg        sioc,         // SCCB clock  (push-pull, master only)
    // open-drain SIOD, split for an explicit IOBUF in the top level
    output wire       siod_o,
    output reg        siod_t,
    input  wire       siod_i
);

    // four phases per SCCB bit
    localparam integer DIV = CLK_HZ / (SCCB_HZ * 4);

    localparam S_IDLE  = 3'd0,
               S_START = 3'd1,
               S_BITS  = 3'd2,
               S_STOP  = 3'd3;

    reg [15:0] divcnt;
    wire       tick = (divcnt == DIV-1);

    reg [2:0]  state;
    reg [1:0]  phase;
    reg [4:0]  bitidx;
    reg [26:0] shreg;

    // the master only ever drives a hard zero; a "1" is a release
    assign siod_o = 1'b0;

    // bits 8, 17 and 26 are the don't-care / acknowledge bits
    wire ack_bit = (bitidx == 5'd8) || (bitidx == 5'd17) || (bitidx == 5'd26);

    always @(posedge clk) begin
        if (rst) divcnt <= 16'd0;
        else     divcnt <= tick ? 16'd0 : divcnt + 1'b1;
    end

    always @(posedge clk) begin
        if (rst) begin
            state     <= S_IDLE;
            phase     <= 2'd0;
            bitidx    <= 5'd0;
            sioc      <= 1'b1;
            siod_t    <= 1'b1;         // released
            ready     <= 1'b1;
            ack_error <= 1'b0;
            shreg     <= 27'h7FFFFFF;
        end else begin
            case (state)
            //-----------------------------------------------------
            S_IDLE: begin
                sioc   <= 1'b1;
                siod_t <= 1'b1;
                ready  <= 1'b1;
                phase  <= 2'd0;
                if (start) begin
                    // {ID, dc, SUB, dc, DATA, dc}
                    shreg  <= {dev_addr, 1'b1, reg_addr, 1'b1, data, 1'b1};
                    ready  <= 1'b0;
                    state  <= S_START;
                end
            end
            //-----------------------------------------------------
            // START condition: SIOD falls while SIOC is high
            S_START: if (tick) begin
                phase <= phase + 1'b1;
                case (phase)
                    2'd0: siod_t <= 1'b0;         // drive low
                    2'd1: ;                       // hold
                    2'd2: sioc   <= 1'b0;
                    2'd3: begin
                              bitidx <= 5'd0;
                              state  <= S_BITS;
                          end
                endcase
            end
            //-----------------------------------------------------
            // 27 bits, MSB first.  Data changes while SIOC is low.
            S_BITS: if (tick) begin
                phase <= phase + 1'b1;
                case (phase)
                    2'd0: begin sioc <= 1'b0; siod_t <= shreg[26]; end
                    2'd1: sioc <= 1'b1;
                    2'd2: begin
                              // sample the acknowledge while SIOC is high
                              if (ack_bit && siod_i) ack_error <= 1'b1;
                          end
                    2'd3: begin
                              sioc  <= 1'b0;
                              shreg <= {shreg[25:0], 1'b1};
                              if (bitidx == 5'd26) state <= S_STOP;
                              else                 bitidx <= bitidx + 1'b1;
                          end
                endcase
            end
            //-----------------------------------------------------
            // STOP condition: SIOD rises while SIOC is high
            S_STOP: if (tick) begin
                phase <= phase + 1'b1;
                case (phase)
                    2'd0: begin sioc <= 1'b0; siod_t <= 1'b0; end
                    2'd1: sioc   <= 1'b1;
                    2'd2: siod_t <= 1'b1;         // release
                    2'd3: state  <= S_IDLE;
                endcase
            end
            //-----------------------------------------------------
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
