// =============================================================================
// tb_fluid_level_controller.v
// -----------------------------------------------------------------------------
// Self-checking testbench. Each test drives the probes like a real tank would,
// waits for the debounce filters, and compares pump_on / alarm / state /
// fault_code with the expected values. The run ends with a PASS/FAIL summary.
//
// Short DEBOUNCE and TIMEOUT values keep the simulation fast; the logic is
// identical for the (much larger) values used in hardware.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_fluid_level_controller;

    localparam integer DEBOUNCE = 4;              // debounce window (cycles)
    localparam integer TIMEOUT  = 200;            // fill timeout (cycles)
    localparam integer SETTLE   = DEBOUNCE + 8;   // wait after a probe change

    // Encodings (must match the RTL)
    localparam [1:0] S_IDLE = 2'd0, S_FILL = 2'd1, S_HOLD = 2'd2, S_FAULT = 2'd3;
    localparam [1:0] F_NONE = 2'd0, F_OVERFLOW = 2'd1, F_SENSOR = 2'd2, F_TIMEOUT = 2'd3;

    // ---- DUT signals ----------------------------------------------------------
    reg        clk = 1'b0;
    reg        rst_n = 1'b0;
    reg        enable = 1'b0;
    reg        fault_clear = 1'b0;
    reg        sensor_low = 1'b0;
    reg        sensor_high = 1'b0;
    reg        sensor_overflow = 1'b0;
    wire       pump_on, alarm;
    wire [1:0] state, fault_code;

    fluid_level_controller #(
        .DEBOUNCE_CYCLES(DEBOUNCE),
        .FILL_TIMEOUT   (TIMEOUT)
    ) dut (
        .clk            (clk),
        .rst_n          (rst_n),
        .enable         (enable),
        .fault_clear    (fault_clear),
        .sensor_low     (sensor_low),
        .sensor_high    (sensor_high),
        .sensor_overflow(sensor_overflow),
        .pump_on        (pump_on),
        .alarm          (alarm),
        .state          (state),
        .fault_code     (fault_code)
    );

    always #5 clk = ~clk;   // 100 MHz clock

    // ---- Bookkeeping ----------------------------------------------------------
    integer checks = 0;
    integer errors = 0;

    // Records whether the pump turned on at any time (used for the power-up test)
    reg pump_seen = 1'b0;
    always @(posedge clk) if (pump_on) pump_seen <= 1'b1;

    // ---- Helper tasks ----------------------------------------------------------
    task tick(input integer n);
        repeat (n) @(posedge clk);
    endtask

    // Change the probes on the falling edge, away from the active clock edge
    task set_level(input low, input high, input ovf);
        begin
            @(negedge clk);
            sensor_low      = low;
            sensor_high     = high;
            sensor_overflow = ovf;
        end
    endtask

    task press_fault_clear;
        begin
            @(negedge clk) fault_clear = 1'b1;
            @(negedge clk) fault_clear = 1'b0;
        end
    endtask

    task check(input       exp_pump,
               input       exp_alarm,
               input [1:0] exp_state,
               input [1:0] exp_fault,
               input [8*56-1:0] name);
        begin
            checks = checks + 1;
            if (pump_on    !== exp_pump  || alarm      !== exp_alarm ||
                state      !== exp_state || fault_code !== exp_fault) begin
                errors = errors + 1;
                $display("FAIL  %0s | got pump=%b alarm=%b state=%0d fault=%0d, expected %b %b %0d %0d (t=%0t)",
                         name, pump_on, alarm, state, fault_code,
                         exp_pump, exp_alarm, exp_state, exp_fault, $time);
            end else begin
                $display("PASS  %0s", name);
            end
        end
    endtask

    task check_true(input cond, input [8*56-1:0] name);
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL  %0s (t=%0t)", name, $time);
            end else begin
                $display("PASS  %0s", name);
            end
        end
    endtask

    // ---- Test sequence ----------------------------------------------------------
    initial begin
        $dumpfile("fluid_level_controller.vcd");
        $dumpvars(0, tb_fluid_level_controller);

        // T1: reset, tank empty, system disabled
        tick(3);
        @(negedge clk) rst_n = 1'b1;
        tick(SETTLE + 4);
        check(0, 0, S_IDLE, F_NONE, "T1  reset: idle, pump off");

        // T2: disabled system ignores an empty tank
        tick(20);
        check(0, 0, S_IDLE, F_NONE, "T2  disabled: stays idle when empty");

        // T3: enable with an empty tank -> fill
        @(negedge clk) enable = 1'b1;
        tick(3);
        check(1, 0, S_FILL, F_NONE, "T3  enabled + empty: pump on");

        // T4: liquid passes the LOW probe -> keep filling
        set_level(1, 0, 0); tick(SETTLE);
        check(1, 0, S_FILL, F_NONE, "T4  above LOW: still filling");

        // T5: a 2-cycle splash on the HIGH probe is filtered out
        @(negedge clk) sensor_high = 1'b1;
        tick(2);
        @(negedge clk) sensor_high = 1'b0;
        tick(SETTLE);
        check(1, 0, S_FILL, F_NONE, "T5  2-cycle splash on HIGH ignored");

        // T6: liquid reaches HIGH -> stop
        set_level(1, 1, 0); tick(SETTLE);
        check(0, 0, S_HOLD, F_NONE, "T6  HIGH reached: pump off");

        // T7: level falls below HIGH -> pump stays off (hysteresis)
        set_level(1, 0, 0); tick(SETTLE);
        check(0, 0, S_HOLD, F_NONE, "T7  between probes: pump stays off");

        // T8: level falls below LOW -> refill
        set_level(0, 0, 0); tick(SETTLE);
        check(1, 0, S_FILL, F_NONE, "T8  below LOW: pump on again");

        // T9: refill to HIGH
        set_level(1, 0, 0); tick(SETTLE);
        set_level(1, 1, 0); tick(SETTLE);
        check(0, 0, S_HOLD, F_NONE, "T9  refilled to HIGH");

        // T10: OVERFLOW probe wet -> overflow fault
        set_level(1, 1, 1); tick(SETTLE);
        check(0, 1, S_FAULT, F_OVERFLOW, "T10 overflow: alarm on, pump off");

        // T11: fault_clear is refused while the overflow persists
        press_fault_clear; tick(4);
        check(0, 1, S_FAULT, F_OVERFLOW, "T11 clear refused while overflowing");

        // T12: overflow drains, operator clears -> back to normal (HOLD)
        set_level(1, 1, 0); tick(SETTLE);
        press_fault_clear; tick(4);
        check(0, 0, S_HOLD, F_NONE, "T12 cleared: resumes in HOLD");

        // T13: HIGH wet while LOW dry -> sensor fault
        set_level(0, 1, 0); tick(SETTLE);
        check(0, 1, S_FAULT, F_SENSOR, "T13 HIGH wet, LOW dry: sensor fault");

        // T14: probes consistent again (empty tank), clear -> refill
        set_level(0, 0, 0); tick(SETTLE);
        press_fault_clear; tick(4);
        check(1, 0, S_FILL, F_NONE, "T14 cleared: refilling");

        // T15: inlet blocked, level never reaches LOW/HIGH -> timeout fault
        tick(TIMEOUT - 20);
        check(1, 0, S_FILL, F_NONE, "T15a still filling before timeout");
        tick(30);
        check(0, 1, S_FAULT, F_TIMEOUT, "T15b fill timeout: alarm on");

        // T16: clear after timeout -> refill; then disable while filling
        press_fault_clear; tick(4);
        check(1, 0, S_FILL, F_NONE, "T16 cleared after timeout: refilling");
        @(negedge clk) enable = 1'b0;
        tick(3);
        check(0, 0, S_IDLE, F_NONE, "T17 disabled while filling: pump off");

        // T18: overflow is still detected when the system is disabled
        set_level(1, 1, 1); tick(SETTLE);
        check(0, 1, S_FAULT, F_OVERFLOW, "T18 overflow detected while disabled");

        // T19: asynchronous reset clears the fault immediately
        @(negedge clk) rst_n = 1'b0;
        #2;
        check(0, 0, S_IDLE, F_NONE, "T19 async reset clears the fault");

        // T20: power-up with a full tank and the system enabled:
        //      the pump must never pulse while the probe filters settle
        set_level(1, 1, 0);
        @(negedge clk) enable = 1'b1;
        @(negedge clk) begin
            pump_seen = 1'b0;
            rst_n     = 1'b1;
        end
        tick(SETTLE + 6);
        check(0, 0, S_HOLD, F_NONE, "T20 power-up full: goes straight to HOLD");
        check_true(!pump_seen,      "T21 power-up full: pump never pulsed");

        // ---- Summary --------------------------------------------------------
        if (errors == 0)
            $display("\nALL %0d CHECKS PASSED", checks);
        else
            $display("\nFAILED: %0d of %0d checks", errors, checks);
        $finish;
    end

    // Safety net in case the sequence ever hangs
    initial begin
        #200000;
        $display("TIMEOUT: simulation did not finish");
        $finish;
    end

endmodule

`default_nettype wire
