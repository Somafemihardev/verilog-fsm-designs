// =============================================================================
// coincidence_counter.v
// -----------------------------------------------------------------------------
// Two-detector coincidence counter, the basic trigger of many particle-physics
// experiments. A cosmic-ray muon crossing two stacked scintillators makes both
// fire within a few nanoseconds; random noise in one detector does not. Counting
// only hits that arrive together picks out real particles.
//
//   * count_a, count_b : every hit in detector A or B ("singles")
//   * count_ab         : pairs of hits no more than `window` clock cycles apart
//   * coinc            : one-clock pulse per coincidence (e.g. to trigger readout)
//
// How the window works
//   A hit in A opens a window of `window` cycles for B, and a hit in B opens
//   one for A. A hit that arrives while the other detector's window is open
//   (or in the same cycle as the other hit) is a coincidence:
//       |t_B - t_A| <= window      (window = 0: same clock cycle only)
//   A new hit in the same detector restarts its window. After a coincidence
//   both windows close, so each pair of hits counts once.
//
// Counters saturate at their maximum value instead of wrapping to zero.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module coincidence_counter #(
    parameter integer WIN_W   = 8,    // width of the window setting
    parameter integer COUNT_W = 32    // width of each counter
) (
    input  wire               clk,
    input  wire               rst_n,     // asynchronous, active-low reset
    input  wire               clear,     // synchronous: set all counters to 0
    input  wire               det_a,     // detector A pulse (asynchronous)
    input  wire               det_b,     // detector B pulse (asynchronous)
    input  wire [WIN_W-1:0]   window,    // coincidence window, in clock cycles
    output reg  [COUNT_W-1:0] count_a,   // singles in A
    output reg  [COUNT_W-1:0] count_b,   // singles in B
    output reg  [COUNT_W-1:0] count_ab,  // coincidences
    output reg                coinc      // one-clock pulse per coincidence
);

    localparam [COUNT_W-1:0] MAX = {COUNT_W{1'b1}};

    // ---- 1. One clean, one-cycle hit per detector pulse -----------------------
    wire hit_a, hit_b;

    pulse_sync u_sync_a (.clk(clk), .rst_n(rst_n), .din(det_a), .rise(hit_a));
    pulse_sync u_sync_b (.clk(clk), .rst_n(rst_n), .din(det_b), .rise(hit_b));

    // ---- 2. Coincidence windows ---------------------------------------------
    // timer_x > 0 means detector x was hit recently and its window is open.
    reg [WIN_W-1:0] timer_a, timer_b;

    wire open_a = (timer_a != {WIN_W{1'b0}});
    wire open_b = (timer_b != {WIN_W{1'b0}});

    wire coinc_now = (hit_a & hit_b)     // same clock cycle
                   | (hit_a & open_b)    // A arrives after B
                   | (hit_b & open_a);   // B arrives after A

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            timer_a <= {WIN_W{1'b0}};
            timer_b <= {WIN_W{1'b0}};
            coinc   <= 1'b0;
        end else begin
            coinc <= coinc_now;
            if (coinc_now) begin
                timer_a <= {WIN_W{1'b0}};   // this pair is used up
                timer_b <= {WIN_W{1'b0}};
            end else begin
                timer_a <= hit_a ? window : (open_a ? timer_a - 1'b1 : timer_a);
                timer_b <= hit_b ? window : (open_b ? timer_b - 1'b1 : timer_b);
            end
        end
    end

    // ---- 3. Saturating counters ----------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count_a  <= {COUNT_W{1'b0}};
            count_b  <= {COUNT_W{1'b0}};
            count_ab <= {COUNT_W{1'b0}};
        end else if (clear) begin
            count_a  <= {COUNT_W{1'b0}};
            count_b  <= {COUNT_W{1'b0}};
            count_ab <= {COUNT_W{1'b0}};
        end else begin
            if (hit_a     && count_a  != MAX) count_a  <= count_a  + 1'b1;
            if (hit_b     && count_b  != MAX) count_b  <= count_b  + 1'b1;
            if (coinc_now && count_ab != MAX) count_ab <= count_ab + 1'b1;
        end
    end

endmodule

`default_nettype wire
