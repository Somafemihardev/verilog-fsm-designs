// =============================================================================
// tb_parity_peek.v
// -----------------------------------------------------------------------------
// Checks the transmitter half of the parity exercise (uart_tx with PARITY = 1).
//
// For each byte it watches the tx pin and samples every bit in the middle of
// its bit time, expecting an 8E1 frame:
//
//   start(0)  D0 ... D7 (LSB first)  parity  stop(1)      = 11 bits
//
// where parity = D0 ^ D1 ^ ... ^ D7 (even parity: the 8 data bits plus the
// parity bit always contain an even number of 1s).
//
// Run from the uart/ folder:
//   iverilog -g2005 -o build/peek.vvp rtl/uart_tx.v tb/tb_parity_peek.v
//   vvp -n build/peek.vvp
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_parity_peek;

    localparam integer CLKS_PER_BIT = 16;
    localparam real    BIT_NS       = CLKS_PER_BIT * 10.0;   // 160 ns per bit

    reg        clk      = 1'b0;
    reg        rst_n    = 1'b0;
    reg        tx_start = 1'b0;
    reg  [7:0] tx_data  = 8'h00;
    wire       tx, tx_busy, tx_done;

    always #5 clk = ~clk;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT), .PARITY(1)) dut (
        .clk(clk), .rst_n(rst_n), .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx), .tx_busy(tx_busy), .tx_done(tx_done));

    integer n_frames = 0;
    integer n_bad    = 0;

    // Send one byte and check the frame on the tx pin, bit by bit
    task send_and_check(input [7:0] b);
        integer    i;
        reg [10:0] bits;      // bits[0] = start ... bits[10] = stop
        real       t0, t_end;
        reg        ok;
        begin
            fork
                begin                                   // request the frame
                    @(negedge clk);
                    tx_data  = b;
                    tx_start = 1'b1;
                    @(negedge clk);
                    tx_start = 1'b0;
                end
                begin                                   // sample the pin
                    @(negedge tx);
                    t0 = $realtime;
                    #(BIT_NS / 2);
                    for (i = 0; i < 11; i = i + 1) begin
                        bits[i] = tx;
                        if (i < 10) #(BIT_NS);
                    end
                end
                begin                                   // time the frame
                    @(posedge tx_done);
                    t_end = $realtime;
                end
            join

            ok = (bits[0] === 1'b0)                    // start bit
              && (bits[8:1] === b)                     // data, LSB first
              && (bits[9] === ^b)                      // even parity
              && (bits[10] === 1'b1)                   // stop bit
              && (t_end - t0 > 11.0 * BIT_NS - 15.0)   // 11 bit times long
              && (t_end - t0 < 11.0 * BIT_NS + 15.0);

            n_frames = n_frames + 1;
            if (!ok) n_bad = n_bad + 1;
            $display("%s byte %02h: start=%b data=%b parity=%b (expected %b) stop=%b, frame %0.0f ns (expected %0.0f)",
                     ok ? "PASS" : "FAIL", b, bits[0], bits[8:1], bits[9], ^b, bits[10],
                     t_end - t0, 11.0 * BIT_NS);
        end
    endtask

    integer   k;
    integer   seed = 7;
    reg [7:0] r;

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;
        repeat (3) @(posedge clk);

        // Hand-picked bytes: an even and an odd number of 1s, all 0s, all 1s
        send_and_check(8'hA5);   // 1010_0101: four 1s
        send_and_check(8'h07);   // 0000_0111: three 1s
        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'h01);
        send_and_check(8'h80);
        send_and_check(8'h3C);
        send_and_check(8'h5B);

        for (k = 0; k < 20; k = k + 1) begin
            r = $random(seed);
            send_and_check(r);
        end

        if (n_bad == 0)
            $display("\nALL %0d FRAMES CORRECT", n_frames);
        else
            $display("\n%0d of %0d FRAMES WRONG", n_bad, n_frames);
        $finish;
    end

    initial begin
        #200000;
        $display("TIMEOUT: no frame on the tx pin. Is the parity state reachable?");
        $finish;
    end

endmodule

`default_nettype wire
