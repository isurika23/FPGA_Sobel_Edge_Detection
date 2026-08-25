`timescale 1ns / 1ps
//=====================================================================
// ov7670_config.v - Walks the register ROM and pushes every entry to
//                   the camera through the SCCB master.
//
//  * asserts done=1 once the whole table has been sent
//  * inserts a gap between writes (the OV7670 needs settling time,
//    especially after the soft reset)
//=====================================================================
module ov7670_config #(
    parameter integer CLK_HZ    = 25_000_000,
    parameter [7:0]   DEV_ADDR  = 8'h42,
    parameter integer GAP_US    = 300,        // between ordinary writes
    parameter integer RESET_MS  = 3           // after the soft reset
)(
    input  wire clk,
    input  wire rst,
    output wire sioc,
    // open-drain SIOD, split so the top level can instantiate an IOBUF
    output wire siod_o,
    output wire siod_t,
    input  wire siod_i,
    output wire ack_error,
    output reg  done
);
    localparam integer GAP_CYC   = (CLK_HZ/1_000_000)*GAP_US;
    localparam integer RESET_CYC = (CLK_HZ/1000)*RESET_MS;

    localparam S_WAIT = 2'd0,
               S_SEND = 2'd1,
               S_HOLD = 2'd2,
               S_DONE = 2'd3;

    reg  [1:0]  state;
    reg  [7:0]  index;
    reg  [31:0] delay;
    reg         start;
    wire        ready;
    wire [15:0] rom;

    ov7670_registers rom_i (.clk(clk), .index(index), .dout(rom));

    sccb_master #(.CLK_HZ(CLK_HZ)) sccb_i (
        .clk(clk), .rst(rst),
        .start(start),
        .dev_addr(DEV_ADDR),
        .reg_addr(rom[15:8]),
        .data    (rom[7:0]),
        .ready(ready),
        .ack_error(ack_error),
        .sioc(sioc),
        .siod_o(siod_o), .siod_t(siod_t), .siod_i(siod_i)
    );

    always @(posedge clk) begin
        if (rst) begin
            state <= S_WAIT;
            index <= 8'd0;
            delay <= RESET_CYC;      // let the camera power up first
            start <= 1'b0;
            done  <= 1'b0;
        end else begin
            start <= 1'b0;
            case (state)
            //-------------------------------------------------
            S_WAIT: begin
                if (delay != 0) delay <= delay - 1'b1;
                else if (ready) begin
                    if (rom == 16'hFFFF) begin
                        state <= S_DONE;
                    end else if (rom == 16'hFFF0) begin
                        // pure delay entry - skip it, but wait long
                        delay <= RESET_CYC;
                        index <= index + 1'b1;
                    end else begin
                        start <= 1'b1;
                        state <= S_SEND;
                    end
                end
            end
            //-------------------------------------------------
            S_SEND: if (!ready) state <= S_HOLD;   // transfer started
            //-------------------------------------------------
            S_HOLD: if (ready) begin               // transfer finished
                index <= index + 1'b1;
                delay <= GAP_CYC;
                state <= S_WAIT;
            end
            //-------------------------------------------------
            S_DONE: done <= 1'b1;
            endcase
        end
    end
endmodule
