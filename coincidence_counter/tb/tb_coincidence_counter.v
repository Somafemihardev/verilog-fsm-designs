// =============================================================================
// tb_coincidence_counter.v
// -----------------------------------------------------------------------------
// Self-checking testbench for the two-detector coincidence counter.
//
//   T1-T14  : directed tests (window edges, retriggering, long pulses, clear,
//             saturation), each checked against expected counts.
//   T15-T16 : a physics check. Two detectors fire at random and independently,
//             so every coincidence is accidental. The expected number is
//                 N_acc = N_A * N_B * (2w + 1) / T
//             (the discrete form of R_acc = 2 tau R_A R_B), where T is the
//             number of clock cycles and w the window. The measured count must
//             agree within 3 standard deviations (sqrt(N_acc)).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_coincidence_counter;

    localparam integer WIN  = 10;       // window used by most tests (cycles)
    localparam integer NCYC = 200000;   // length of each random run (cycles)

    reg       clk    = 1'b0;
    reg       rst_n  = 1'b0;
    reg       clear  = 1'b0;
    reg       det_a  = 1'b0;
    reg       det_b  = 1'b0;
    reg [7:0] window = WIN;

    always #5 clk = ~clk;   // 100 MHz: one cycle = 10 ns

    // ---- Device under test (32-bit counters) -----------------------------------
    wire [31:0] count_a, count_b, count_ab;
    wire        coinc;

    coincidence_counter #(.WIN_W(8), .COUNT_W(32)) dut (
        .clk(clk), .rst_n(rst_n), .clear(clear), .det_a(det_a), .det_b(det_b),
        .window(window), .count_a(count_a), .count_b(count_b),
        .count_ab(count_ab), .coinc(coinc));

    // ---- Same design with 4-bit counters, to test saturation -------------------
    wire [3:0] sat_a, sat_b, sat_ab;
    wire       sat_coinc;

    coincidence_counter #(.WIN_W(8), .COUNT_W(4)) dut_sat (
        .clk(clk), .rst_n(rst_n), .clear(clear), .det_a(det_a), .det_b(det_b),
        .window(window), .count_a(sat_a), .count_b(sat_b),
        .count_ab(sat_ab), .coinc(sat_coinc));

    // ---- Expected values -----------------------------------------------------------
    integer exp_a = 0, exp_b = 0, exp_ab = 0;   // expected counter values
    integer exp_pulses = 0;                      // expected coinc pulses (never cleared)
    integer n_pulses   = 0;                      // coinc pulses actually seen

    always @(posedge clk) if (coinc) n_pulses = n_pulses + 1;

    // ---- Helpers ---------------------------------------------------------------
    integer checks = 0;
    integer errors = 0;

    task check(input cond, input [8*64-1:0] name);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL  %0s | A=%0d B=%0d AB=%0d pulses=%0d, expected %0d %0d %0d %0d (t=%0t)",
                         name, count_a, count_b, count_ab, n_pulses,
                         exp_a, exp_b, exp_ab, exp_pulses, $time);
            end else
                $display("PASS  %0s", name);
        end
    endtask

    task check_counts(input [8*64-1:0] name);
        check(count_a == exp_a && count_b == exp_b && count_ab == exp_ab &&
              n_pulses == exp_pulses, name);
    endtask

    // A pulse `width` cycles long on detector A or B
    task pulse_a(input integer width);
        begin
            @(negedge clk) det_a = 1'b1;
            repeat (width) @(negedge clk);
            det_a = 1'b0;
        end
    endtask

    task pulse_b(input integer width);
        begin
            @(negedge clk) det_b = 1'b1;
            repeat (width) @(negedge clk);
            det_b = 1'b0;
        end
    endtask

    // One hit in each detector, B arriving `delta` cycles after A (delta < 0: B first)
    task pair(input integer delta, input coincident);
        begin
            fork
                begin
                    if (delta < 0) repeat (-delta) @(negedge clk);
                    pulse_a(2);
                end
                begin
                    if (delta > 0) repeat (delta) @(negedge clk);
                    pulse_b(2);
                end
            join
            exp_a = exp_a + 1;
            exp_b = exp_b + 1;
            if (coincident) begin
                exp_ab     = exp_ab + 1;
                exp_pulses = exp_pulses + 1;
            end
        end
    endtask

    // Let the synchronizers and any open window finish
    task quiet;
        repeat (window + 10) @(posedge clk);
    endtask

    task do_clear;
        begin
            @(negedge clk) clear = 1'b1;
            @(negedge clk) clear = 1'b0;
            exp_a = 0; exp_b = 0; exp_ab = 0;
        end
    endtask

    // ---- Random, independent hits on both detectors for NCYC cycles ------------
    // Each pulse is 3 cycles long and followed by a gap of at least 2 cycles.
    integer seed = 418;

    task random_run;
        integer i, cnt_a, cnt_b;
        begin
            cnt_a = 0;
            cnt_b = 0;
            for (i = 0; i < NCYC; i = i + 1) begin
                @(negedge clk);
                if (cnt_a > 0) begin
                    cnt_a = cnt_a - 1;
                    if (cnt_a == 0) begin det_a = 1'b0; cnt_a = -2; end
                end else if (cnt_a < 0)
                    cnt_a = cnt_a + 1;
                else if (($random(seed) & 1023) < 5) begin
                    det_a = 1'b1; cnt_a = 3;
                end

                if (cnt_b > 0) begin
                    cnt_b = cnt_b - 1;
                    if (cnt_b == 0) begin det_b = 1'b0; cnt_b = -2; end
                end else if (cnt_b < 0)
                    cnt_b = cnt_b + 1;
                else if (($random(seed) & 1023) < 5) begin
                    det_b = 1'b1; cnt_b = 3;
                end
            end
            det_a = 1'b0;
            det_b = 1'b0;
            quiet;
        end
    endtask

    // Compare the measured coincidences with N_A * N_B * (2w + 1) / T
    task check_accidentals(input [8*64-1:0] name);
        real expected, sigma;
        begin
            expected = 1.0 * count_a * count_b * (2 * window + 1) / NCYC;
            sigma    = $sqrt(expected);
            $display("      window %0d cycles: N_A = %0d, N_B = %0d, coincidences = %0d, expected %0.1f +/- %0.1f",
                     window, count_a, count_b, count_ab, expected, sigma);
            check(count_ab > expected - 3.0 * sigma && count_ab < expected + 3.0 * sigma, name);
        end
    endtask

    // ---- Test sequence ------------------------------------------------------------
    integer k;

    initial begin
        $dumpfile("coincidence_counter.vcd");
        $dumpvars(0, tb_coincidence_counter);

        repeat (3) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;
        repeat (5) @(posedge clk);
        check_counts("T1  after reset: all counters 0");

        // Singles
        pulse_a(2); exp_a = exp_a + 1; quiet;
        check_counts("T2  single hit in A: counted, no coincidence");

        pulse_b(40); exp_b = exp_b + 1; quiet;
        check_counts("T3  40-cycle pulse in B counts once");

        // Window edges (window = 10 cycles)
        pair(0, 1);   quiet; check_counts("T4  A and B in the same cycle: coincidence");
        pair(10, 1);  quiet; check_counts("T5  B 10 cycles after A (= window): coincidence");
        pair(11, 0);  quiet; check_counts("T6  B 11 cycles after A: no coincidence");
        pair(-10, 1); quiet; check_counts("T7  A 10 cycles after B: coincidence");
        pair(-11, 0); quiet; check_counts("T8  A 11 cycles after B: no coincidence");

        // Window = 0: only the same clock cycle counts
        window = 0;
        pair(0, 1); quiet; check_counts("T9  window 0: same cycle is a coincidence");
        pair(1, 0); quiet; check_counts("T10 window 0: 1 cycle apart is not");
        window = WIN;

        // A second hit in A restarts A's window:
        // A at 0, A at 6, B at 14 -> 14 after the first A, but only 8 after the second
        fork
            pulse_a(2);
            begin repeat (6) @(negedge clk); pulse_a(2); end
            begin repeat (14) @(negedge clk); pulse_b(2); end
        join
        exp_a = exp_a + 2; exp_b = exp_b + 1; exp_ab = exp_ab + 1; exp_pulses = exp_pulses + 1;
        quiet;
        check_counts("T11 new hit in A restarts its window");

        // Each pair counts once: A at 0, B at 3, B at 6 -> one coincidence
        fork
            pulse_a(2);
            begin repeat (3) @(negedge clk); pulse_b(2); end
            begin repeat (6) @(negedge clk); pulse_b(2); end
        join
        exp_a = exp_a + 1; exp_b = exp_b + 2; exp_ab = exp_ab + 1; exp_pulses = exp_pulses + 1;
        quiet;
        check_counts("T12 A,B,B: second B does not reuse the same A");

        // Clear
        do_clear;
        repeat (2) @(posedge clk);
        check_counts("T13 clear sets all counters to 0");

        // Saturation: 20 coincidences; the 4-bit copy must stop at 15
        for (k = 0; k < 20; k = k + 1) begin
            pair(0, 1);
            quiet;
        end
        check(count_ab == 20 && sat_ab == 4'd15 && sat_a == 4'd15 && sat_b == 4'd15,
              "T14 4-bit counters saturate at 15 (32-bit copy reads 20)");

        // ---- Physics check: accidental coincidences --------------------------
        $dumpoff;   // keep the waveform file small

        do_clear;
        window = 10;
        random_run;
        check_accidentals("T15 accidentals, window 10: measured = N_A N_B (2w+1)/T");

        do_clear;
        window = 2;
        random_run;
        check_accidentals("T16 accidentals, window 2: narrower window, fewer accidentals");

        // ---- Summary --------------------------------------------------------
        if (errors == 0)
            $display("\nALL %0d CHECKS PASSED", checks);
        else
            $display("\nFAILED: %0d of %0d checks", errors, checks);
        $finish;
    end

    initial begin
        #10000000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

endmodule

`default_nettype wire
