// =============================================================================
// tb_uart.v
// -----------------------------------------------------------------------------
// Self-checking testbench for uart_tx and uart_rx.
//
//   * The transmitter's wire-level output is checked on its own, against the
//     8N1 format (so a bug shared by TX and RX cannot hide in a loopback).
//   * TX is then looped back into RX and every received byte is compared
//     with what was sent (scoreboard).
//   * Finally the testbench drives the line itself to test the receiver
//     alone: baud-rate mismatch, framing errors and glitches.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_uart;

    localparam integer CLKS_PER_BIT = 16;                     // short, for speed
    localparam real    CLK_NS       = 10.0;                   // 100 MHz clock
    localparam real    BIT_NS       = CLKS_PER_BIT * CLK_NS;  // 160 ns per bit

    reg clk   = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    // ---- Transmitter --------------------------------------------------------
    reg        tx_start = 1'b0;
    reg  [7:0] tx_data  = 8'h00;
    wire       tx, tx_busy, tx_done;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst_n(rst_n), .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx), .tx_busy(tx_busy), .tx_done(tx_done));

    // ---- The line: looped back from TX, or driven directly by the testbench --
    reg  use_tx   = 1'b1;
    reg  line_drv = 1'b1;
    wire line     = use_tx ? tx : line_drv;

    // ---- Receiver -----------------------------------------------------------
    wire [7:0] rx_data;
    wire       rx_valid, rx_error;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst_n(rst_n), .rx(line),
        .rx_data(rx_data), .rx_valid(rx_valid), .rx_error(rx_error));

    // ---- Scoreboard: every received byte must be the next expected one -------
    reg [7:0] expected [0:255];
    integer   exp_wr      = 0;   // bytes we expect to receive, in order
    integer   n_rx        = 0;   // bytes actually received
    integer   n_bad       = 0;   // received bytes that did not match
    integer   n_frame_err = 0;   // framing errors reported by RX

    always @(posedge clk) begin
        if (rx_valid) begin
            if (n_rx >= exp_wr) begin
                n_bad = n_bad + 1;
                $display("      unexpected extra byte %02h (t=%0t)", rx_data, $time);
            end else if (rx_data !== expected[n_rx]) begin
                n_bad = n_bad + 1;
                $display("      got %02h, expected %02h (t=%0t)", rx_data, expected[n_rx], $time);
            end
            n_rx = n_rx + 1;
        end
        if (rx_error)
            n_frame_err = n_frame_err + 1;
    end

    // ---- Helpers --------------------------------------------------------------
    integer checks = 0;
    integer errors = 0;

    task check(input cond, input [8*64-1:0] name);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL  %0s (t=%0t)", name, $time);
            end else
                $display("PASS  %0s", name);
        end
    endtask

    task expect_byte(input [7:0] b);
        begin
            expected[exp_wr] = b;
            exp_wr = exp_wr + 1;
        end
    endtask

    // Send one byte through uart_tx and wait for the end of the frame
    task send_byte(input [7:0] b);
        begin
            expect_byte(b);
            @(negedge clk);
            tx_data  = b;
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;
            @(posedge tx_done);
        end
    endtask

    // Give the receiver time to finish the last frame
    task settle;
        repeat (2 * CLKS_PER_BIT) @(posedge clk);
    endtask

    // Drive one frame onto the line directly, with any bit time and stop bit
    task drive_frame(input [7:0] b, input stop_bit, input real bit_ns);
        integer i;
        begin
            line_drv = 1'b0;                       // start bit
            #(bit_ns);
            for (i = 0; i < 8; i = i + 1) begin    // data, LSB first
                line_drv = b[i];
                #(bit_ns);
            end
            line_drv = stop_bit;                   // stop bit
            #(bit_ns);
            line_drv = 1'b1;                       // back to idle
        end
    endtask

    // Watch the TX pin and check one frame bit by bit, in the middle of each bit
    task check_tx_frame(input [7:0] b);
        integer i;
        reg     ok;
        begin
            ok = 1'b1;
            @(negedge tx);                         // start bit begins
            #(BIT_NS / 2);
            if (tx !== 1'b0) ok = 1'b0;
            for (i = 0; i < 8; i = i + 1) begin
                #(BIT_NS);
                if (tx !== b[i]) ok = 1'b0;
            end
            #(BIT_NS);
            if (tx !== 1'b1) ok = 1'b0;            // stop bit
            check(ok, "T2  TX pin: start bit, LSB-first data, stop bit");
        end
    endtask

    // Measure how long tx_busy stays high for one frame
    real t_busy;
    task measure_busy;
        real t0;
        begin
            @(posedge tx_busy);
            t0 = $realtime;
            @(negedge tx_busy);
            t_busy = $realtime - t0;
        end
    endtask

    // ---- Test sequence --------------------------------------------------------------
    integer   i;
    integer   seed = 2026;
    integer   e0;
    reg [7:0] b;

    initial begin
        $dumpfile("uart.vcd");
        $dumpvars(0, tb_uart);

        repeat (3) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;
        repeat (5) @(posedge clk);

        // T1: after reset the line idles high
        check(tx === 1'b1 && tx_busy === 1'b0 && rx_valid === 1'b0,
              "T1  after reset: line idles high, TX not busy");

        // T2-T4: one frame, checked on the wire and through the receiver
        fork
            send_byte(8'hA5);
            check_tx_frame(8'hA5);
            measure_busy;
        join
        check(t_busy > 10.0 * BIT_NS - 0.5 && t_busy < 10.0 * BIT_NS + 0.5,
              "T3  TX frame lasts exactly 10 bit times");
        settle;
        check(n_rx == exp_wr && n_bad == 0, "T4  loopback: 0xA5 received");

        // T5: bit patterns that catch stuck or swapped bits
        send_byte(8'h00); send_byte(8'hFF); send_byte(8'h55);
        send_byte(8'hAA); send_byte(8'h01); send_byte(8'h80);
        settle;
        check(n_rx == exp_wr && n_bad == 0 && n_frame_err == 0,
              "T5  loopback: 00 FF 55 AA 01 80 received");

        // T6: 64 random bytes, back to back
        for (i = 0; i < 64; i = i + 1) begin
            b = $random(seed);
            send_byte(b);
        end
        settle;
        check(n_rx == exp_wr && n_bad == 0 && n_frame_err == 0,
              "T6  loopback: 64 random bytes back to back");

        // T7: a second request in the middle of a frame is ignored
        fork
            send_byte(8'h3C);
            begin
                repeat (5 * CLKS_PER_BIT) @(negedge clk);
                tx_data  = 8'hC3;
                tx_start = 1'b1;
                @(negedge clk);
                tx_start = 1'b0;
            end
        join
        repeat (12 * CLKS_PER_BIT) @(posedge clk);
        check(n_rx == exp_wr && n_bad == 0 && tx_busy === 1'b0,
              "T7  request while busy ignored, first byte intact");

        // T8-T10: receiver alone, line driven by the testbench
        use_tx = 1'b0;

        expect_byte(8'h96);
        drive_frame(8'h96, 1'b1, BIT_NS);
        settle;
        check(n_rx == exp_wr && n_bad == 0, "T8  RX alone: 0x96 at the nominal baud rate");

        expect_byte(8'h5A);
        drive_frame(8'h5A, 1'b1, BIT_NS * 1.03);
        settle;
        check(n_rx == exp_wr && n_bad == 0, "T9  RX: sender 3% slower");

        expect_byte(8'hA3);
        drive_frame(8'hA3, 1'b1, BIT_NS * 0.97);
        settle;
        check(n_rx == exp_wr && n_bad == 0, "T10 RX: sender 3% faster");

        // T11: stop bit 0 -> framing error, byte discarded
        e0 = n_frame_err;
        drive_frame(8'h42, 1'b0, BIT_NS);
        settle;
        check(n_frame_err == e0 + 1 && n_rx == exp_wr,
              "T11 RX: framing error reported, byte dropped");

        // T12: the receiver recovers for the next good frame
        expect_byte(8'h7E);
        drive_frame(8'h7E, 1'b1, BIT_NS);
        settle;
        check(n_rx == exp_wr && n_bad == 0, "T12 RX: recovers after the framing error");

        // T13: a 30 ns glitch on the idle line is not a start bit
        e0 = n_frame_err;
        line_drv = 1'b0;
        #(3 * CLK_NS);
        line_drv = 1'b1;
        repeat (12 * CLKS_PER_BIT) @(posedge clk);
        check(n_rx == exp_wr && n_frame_err == e0, "T13 RX: 30 ns glitch ignored");

        // ---- Summary --------------------------------------------------------
        if (errors == 0)
            $display("\nALL %0d CHECKS PASSED", checks);
        else
            $display("\nFAILED: %0d of %0d checks", errors, checks);
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

endmodule

`default_nettype wire
