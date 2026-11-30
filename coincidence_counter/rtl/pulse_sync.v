// =============================================================================
// pulse_sync.v
// -----------------------------------------------------------------------------
// Turns an asynchronous detector pulse into exactly one clock-wide "hit".
//
//   din ──► FF ──► FF ──► FF
//               s1     s2     rise = s1 & ~s2
//
// The first two flip-flops synchronize the input to the clock. Comparing s1
// with its delayed copy s2 finds the rising edge, so a pulse that stays high
// for many cycles still counts once. Latency: 2 clock cycles. A new hit needs
// the input to go low for at least one clock first.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module pulse_sync (
    input  wire clk,
    input  wire rst_n,   // asynchronous, active-low reset
    input  wire din,     // asynchronous pulse (e.g. a discriminator output)
    output wire rise     // one-clock pulse on each rising edge of din
);

    reg s0, s1, s2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s0 <= 1'b0;
            s1 <= 1'b0;
            s2 <= 1'b0;
        end else begin
            s0 <= din;
            s1 <= s0;
            s2 <= s1;
        end
    end

    assign rise = s1 & ~s2;

endmodule

`default_nettype wire
