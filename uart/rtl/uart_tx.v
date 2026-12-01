// =============================================================================
// uart_tx.v
// -----------------------------------------------------------------------------
// UART transmitter, 8N1 format: 1 start bit (0), 8 data bits sent LSB first,
// 1 stop bit (1). The line idles high.
//
//   CLKS_PER_BIT = clock frequency / baud rate
//                  e.g. 100 MHz / 115200 baud = 868
//
// Pulse tx_start for one clock while tx_busy is low to send tx_data.
// A request made while tx_busy is high is ignored. tx_done pulses for one
// clock when the stop bit has been sent.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module uart_tx #(
    parameter integer CLKS_PER_BIT = 868,
    parameter integer PARITY       = 0      // 0 = none (8N1) , 1 = even (8E1)
) (
    input  wire       clk,
    input  wire       rst_n,      // asynchronous, active-low reset
    input  wire       tx_start,   // request to send tx_data
    input  wire [7:0] tx_data,    // byte to send
    output reg        tx,         // serial output (idles high)
    output wire       tx_busy,    // high while a frame is being sent
    output reg        tx_done     // one-clock pulse at the end of a frame
);

    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_DATA  = 3'd2,
                     S_STOP  = 3'd3,
                     S_PARITY = 3'd4;

    localparam integer CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;

    reg [2:0]    state;
    reg [CW-1:0] clk_cnt;   // clocks spent in the current bit
    reg [2:0]    bit_idx;   // which data bit is on the line
    reg [7:0]    shreg;     // byte being sent; shifts right one bit at a time
    reg par;


    wire bit_end = (clk_cnt == CLKS_PER_BIT - 1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= S_IDLE;
            tx      <= 1'b1;
            clk_cnt <= {CW{1'b0}};
            bit_idx <= 3'd0;
            shreg   <= 8'd0;
            par     <= 1'b0;
            tx_done <= 1'b0;
        end else begin
            tx_done <= 1'b0;

            case (state)
                S_IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= {CW{1'b0}};
                    bit_idx <= 3'd0;
                    if (tx_start) begin
                        shreg <= tx_data;
                        par   <= ^tx_data;
                        tx    <= 1'b0;          // start bit
                        state <= S_START;
                    end
                end

                S_START:
                    if (bit_end) begin
                        clk_cnt <= {CW{1'b0}};
                        tx      <= shreg[0];    // first data bit (LSB)
                        state   <= S_DATA;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;

                S_DATA:
                    if (bit_end) begin
                        clk_cnt <= {CW{1'b0}};
                        if (bit_idx == 3'd7) begin
                            if (PARITY) begin
                                tx    <= par;      // parity bit
                                state <= S_PARITY;
                            end else begin
                            
                                tx      <= 1'b1;
                                state   <= S_STOP;
                            end
                        end else begin
                            bit_idx <= bit_idx + 1'b1;
                            tx      <= shreg[1];
                            shreg   <= shreg >> 1;
                        end 

                    end else
                        clk_cnt <= clk_cnt + 1'b1;

                S_STOP:
                    if (bit_end) begin
                        tx_done <= 1'b1;
                        state   <= S_IDLE;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;
                

                S_PARITY:
                    if (bit_end) begin
                        clk_cnt <= {CW{1'b0}};
                        tx      <= 1'b1;
                        state   <= S_STOP;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;


                default:
                    state <= S_IDLE;
            endcase
        end
    end

    assign tx_busy = (state != S_IDLE);

endmodule

`default_nettype wire
