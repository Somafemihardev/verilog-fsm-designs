// =============================================================================
// uart_rx.v
// -----------------------------------------------------------------------------
// UART receiver, 8N1 format (see uart_tx.v).
//
//   * The rx line is asynchronous, so it first passes through a
//     two-flip-flop synchronizer.
//   * A falling edge starts a frame. Half a bit later the line is checked
//     again: if it is high, the edge was a glitch and the frame is dropped.
//   * Each data bit is then sampled in the middle of its bit period, which
//     tolerates a few percent of baud-rate mismatch between the two ends.
//   * If the stop bit is 1, rx_data is updated and rx_valid pulses for one
//     clock. If the stop bit is 0, rx_error pulses (framing error) and the
//     receiver waits for the line to return high before listening again.
//
//   CLKS_PER_BIT = clock frequency / baud rate (must match the transmitter)
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module uart_rx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input  wire       clk,
    input  wire       rst_n,      // asynchronous, active-low reset
    input  wire       rx,         // serial input (idles high)
    output reg  [7:0] rx_data,    // last byte received correctly
    output reg        rx_valid,   // one-clock pulse: new byte in rx_data
    output reg        rx_error    // one-clock pulse: stop bit was 0
);

    localparam [2:0] S_IDLE  = 3'd0,
                     S_START = 3'd1,
                     S_DATA  = 3'd2,
                     S_STOP  = 3'd3,
                     S_WAIT  = 3'd4;   // after a framing error: wait for idle line

    localparam integer CW   = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam integer HALF = (CLKS_PER_BIT - 1) / 2;

    reg          rx_meta, rx_s;  // synchronizer (reset to the idle level, 1)
    reg [2:0]    state;
    reg [CW-1:0] clk_cnt;
    reg [2:0]    bit_idx;
    reg [7:0]    shreg;          // bits arrive LSB first and shift in from the left

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta  <= 1'b1;
            rx_s     <= 1'b1;
            state    <= S_IDLE;
            clk_cnt  <= {CW{1'b0}};
            bit_idx  <= 3'd0;
            shreg    <= 8'd0;
            rx_data  <= 8'd0;
            rx_valid <= 1'b0;
            rx_error <= 1'b0;
        end else begin
            rx_meta  <= rx;
            rx_s     <= rx_meta;
            rx_valid <= 1'b0;
            rx_error <= 1'b0;

            case (state)
                S_IDLE: begin
                    clk_cnt <= {CW{1'b0}};
                    bit_idx <= 3'd0;
                    if (!rx_s)
                        state <= S_START;       // falling edge: possible start bit
                end

                S_START:                         // re-check in the middle of the start bit
                    if (clk_cnt == HALF) begin
                        clk_cnt <= {CW{1'b0}};
                        state   <= rx_s ? S_IDLE : S_DATA;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;

                S_DATA:                          // one sample per bit, mid-bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= {CW{1'b0}};
                        shreg   <= {rx_s, shreg[7:1]};
                        if (bit_idx == 3'd7)
                            state <= S_STOP;
                        else
                            bit_idx <= bit_idx + 1'b1;
                    end else
                        clk_cnt <= clk_cnt + 1'b1;

                S_STOP:
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= {CW{1'b0}};
                        if (rx_s) begin
                            rx_data  <= shreg;
                            rx_valid <= 1'b1;
                            state    <= S_IDLE;
                        end else begin
                            rx_error <= 1'b1;
                            state    <= S_WAIT;
                        end
                    end else
                        clk_cnt <= clk_cnt + 1'b1;

                S_WAIT:
                    if (rx_s)
                        state <= S_IDLE;

                default:
                    state <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
