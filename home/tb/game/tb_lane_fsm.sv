`timescale 1ns/1ns
/*Eight tests, in order, plus one continuous monitor running throughout:
* 1. reset holds every output at its idle value
* 2. press on an idle lane breaks the streak (miss) without starting a note
* 3. spawn_en starts a note: busy, un-blanked, digit shows spawn_val
* 4. tick decrements the countdown, then enters the S_ZERO hit window
* 5. press inside the perfect sub-window scores "perfect"
* 6. press after the perfect sub-window but before the window closes scores "hit"
* 7. no press at all: the window times out and scores "miss"
* 8. an early press during the countdown forfeits the note ("miss")
* monitor: hit/perfect/miss are never asserted together, once armed after reset
*/
module tb_lane_fsm;

    // Window lengths, in raw clock cycles. Kept small so the tests run in moments
    localparam [25:0] PERFECT_CYCLES = 26'd8;

    logic clk, rst;
    initial clk = 0;

    logic        tick;
    logic        press;
    logic        spawn_en;
    logic [3:0]  spawn_val;
    logic [25:0] perfect_cycles;

    // Driven by the DUT; the testbench only ever reads these:
    logic       busy;
    logic [3:0] digit;
    logic       blank;
    logic       hit;
    logic       perfect;
    logic       miss;

    lane_fsm dut (
        .clk            (clk),
        .rst            (rst),
        .tick           (tick),
        .press          (press),
        .spawn_en       (spawn_en),
        .spawn_val      (spawn_val),
        .perfect_cycles (perfect_cycles),
        .busy           (busy),
        .digit          (digit),
        .blank          (blank),
        .hit            (hit),
        .perfect        (perfect),
        .miss           (miss)
    );

    always #10 clk = ~clk;      // 20 ns period

    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");  // ModelSim can only write .vcd
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, tb_lane_fsm);
        end
    end

    // A continuous monitor - hit, perfect and miss are  -cycle registered
    // pulses, and exactly one of the three explains why a note resolved --
    // never zero, never two at once. Only armed after the first reset, same
    // reason as tb_demo_top's monitor:
    logic armed = 0;
    always @(posedge clk) begin : monitor_pulses_mutually_exclusive
        if (armed && (hit + perfect + miss) > 1)
            $fatal(1, "FAIL monitor: more than one of hit/perfect/miss asserted at once (hit=%b perfect=%b miss=%b)",
                   hit, perfect, miss);
    end

    // Drives `tick` high for exactly one clock period, so it is sampled at
    // exactly one posedge. Mirrors the negedge-drive discipline in
    // docs/WRITING_TESTBENCHES.md: inputs change away from the edge the DUT
    // samples on.
    task automatic pulse_tick();
        @(negedge clk) tick = 1;
        @(negedge clk) tick = 0;
    endtask

    // Drives `press` high for exactly one clock period.
    task automatic pulse_press();
        @(negedge clk) press = 1;
        @(negedge clk) press = 0;
    endtask

    // Drives spawn_en/spawn_val for exactly one clock period, handing the
    // lane a fresh note.
    task automatic spawn_note(input [3:0] val);
        @(negedge clk);
        spawn_en  = 1;
        spawn_val = val;
        @(negedge clk);
        spawn_en  = 0;
    endtask

    // Lets `n` clock edges pass with every input held low/steady -- used to
    // let win_cnt free-run inside S_ZERO without pressing.
    task automatic wait_cycles(input int n);
        repeat (n) @(posedge clk);
    endtask

    initial begin : test_cases
        // --- Test 1: reset holds every output at its idle value ---------------
        rst            = 1;
        tick           = 0;
        press          = 0;
        spawn_en       = 0;
        spawn_val      = 4'd0;
        perfect_cycles = PERFECT_CYCLES;
        repeat (2) @(posedge clk);
        #1;
        if (busy !== 1'b0)    $fatal(1, "FAIL test 1: busy=%b during reset, expected 0", busy);
        if (blank !== 1'b1)   $fatal(1, "FAIL test 1: blank=%b during reset, expected 1", blank);
        if (digit !== 4'd0)   $fatal(1, "FAIL test 1: digit=%0d during reset, expected 0", digit);
        if (hit !== 1'b0 || perfect !== 1'b0 || miss !== 1'b0)
            $fatal(1, "FAIL test 1: a scoring pulse fired during reset (hit=%b perfect=%b miss=%b)",
                   hit, perfect, miss);
        $display("PASS test 1: reset holds every output idle");

        // The design is now in a known state, so the monitor can start:
        armed = 1;

        // Release reset on the negedge, away from the posedge the DUT samples on:
        @(negedge clk) rst = 0;


        // --- Test 2: press on an idle lane breaks the streak, no note starts ---
        pulse_press();
        // Checking immediately after pulse_press() returns is safe: it left
        // press high across the one posedge that sampled it, so the miss it
        // caused has long since settled by the negedge the task ends on.
        if (miss !== 1'b1)
            $fatal(1, "FAIL test 2: press on idle lane gave miss=%b, expected 1", miss);
        if (hit !== 1'b0 || perfect !== 1'b0)
            $fatal(1, "FAIL test 2: press on idle lane also raised hit/perfect");
        if (busy !== 1'b0)
            $fatal(1, "FAIL test 2: press on idle lane started a note (busy=%b)", busy);
        $display("PASS test 2: idle press scores a miss without starting a note");

        @(posedge clk); #1;
        if (miss !== 1'b0 || busy !== 1'b0 || blank !== 1'b1)
            $fatal(1, "FAIL test 2: lane did not stay idle one cycle after the press");
        $display("PASS test 2b: lane stays idle after the pulse clears");


        // --- Test 3: spawn_en starts a note -------------------------------------
        spawn_note(4'd3);
        if (busy !== 1'b1)  $fatal(1, "FAIL test 3: busy=%b after spawn, expected 1", busy);
        if (blank !== 1'b0) $fatal(1, "FAIL test 3: blank=%b after spawn, expected 0", blank);
        if (digit !== 4'd3) $fatal(1, "FAIL test 3: digit=%0d after spawn, expected 3", digit);
        if (hit !== 1'b0 || perfect !== 1'b0 || miss !== 1'b0)
            $fatal(1, "FAIL test 3: a scoring pulse fired on spawn");
        $display("PASS test 3: spawn_en starts a note showing spawn_val");


        // --- Test 4: tick decrements the countdown, then enters S_ZERO ---------
        pulse_tick();
        if (digit !== 4'd2) $fatal(1, "FAIL test 4: digit=%0d after 1st tick, expected 2", digit);
        pulse_tick();
        if (digit !== 4'd1) $fatal(1, "FAIL test 4: digit=%0d after 2nd tick, expected 1", digit);
        pulse_tick();
        if (digit !== 4'd0) $fatal(1, "FAIL test 4: digit=%0d after 3rd tick, expected 0 (S_ZERO)", digit);
        if (busy !== 1'b1 || blank !== 1'b0)
            $fatal(1, "FAIL test 4: lane left the note in flight after entering the hit window (busy=%b blank=%b)",
                   busy, blank);
        $display("PASS test 4: countdown decrements 3,2,1 then holds at 0 in the hit window");


        // --- Test 5: press inside the perfect sub-window scores "perfect" ------
        // Still inside the note started in tests 3/4: we are one cycle into
        // S_ZERO, so win_cnt=0, well inside PERFECT_CYCLES.
        pulse_press();
        if (perfect !== 1'b1)
            $fatal(1, "FAIL test 5: press inside perfect window gave perfect=%b, expected 1", perfect);
        if (hit !== 1'b0 || miss !== 1'b0)
            $fatal(1, "FAIL test 5: press inside perfect window also raised hit/miss");
        if (busy !== 1'b1 || blank !== 1'b1)
            $fatal(1, "FAIL test 5: lane not in the one-cycle resolve state after scoring (busy=%b blank=%b)",
                   busy, blank);
        $display("PASS test 5: press inside the perfect sub-window scores perfect");

        @(posedge clk); #1;
        if (perfect !== 1'b0 || busy !== 1'b0 || blank !== 1'b1)
            $fatal(1, "FAIL test 5: lane did not return to idle one cycle after resolving");
        $display("PASS test 5b: lane returns to idle after resolving");


        // --- Test 6: press after the perfect sub-window, before it closes ------
        spawn_note(4'd1);          // shortest note: one tick reaches S_ZERO
        pulse_tick();
        wait_cycles(PERFECT_CYCLES);  // let win_cnt free-run 0 -> PERFECT_CYCLES
        #1;
        if (busy !== 1'b1 || blank !== 1'b0 || digit !== 4'd0)
            $fatal(1, "FAIL test 6: lane left the hit window early (busy=%b blank=%b digit=%0d)",
                   busy, blank, digit);
        pulse_press();
        if (hit !== 1'b1)
            $fatal(1, "FAIL test 6: press after the perfect sub-window gave hit=%b, expected 1", hit);
        if (perfect !== 1'b0 || miss !== 1'b0)
            $fatal(1, "FAIL test 6: press after the perfect sub-window also raised perfect/miss");
        $display("PASS test 6: press after the perfect sub-window scores hit");

        @(posedge clk); #1;
        if (hit !== 1'b0 || busy !== 1'b0)
            $fatal(1, "FAIL test 6: lane did not return to idle one cycle after resolving");
        $display("PASS test 6b: lane returns to idle after resolving");


        // --- Test 7: no press before the next tick -- the window times out ------
        spawn_note(4'd1);
        pulse_tick();               // enters S_ZERO
        pulse_tick();                // no press this time -- the next tick closes it unhit
        if (miss !== 1'b1)
            $fatal(1, "FAIL test 7: unhit window closing at the next tick gave miss=%b, expected 1", miss);
        if (hit !== 1'b0 || perfect !== 1'b0)
            $fatal(1, "FAIL test 7: window timeout also raised hit/perfect");
        if (busy !== 1'b1 || blank !== 1'b1)
            $fatal(1, "FAIL test 7: lane not in the one-cycle resolve state after timing out (busy=%b blank=%b)",
                busy, blank);
        $display("PASS test 7: an unhit window times out at the next tick and scores miss");

        @(posedge clk); #1;
        if (miss !== 1'b0 || busy !== 1'b0)
            $fatal(1, "FAIL test 7: lane did not return to idle one cycle after resolving");
        $display("PASS test 7b: lane returns to idle after resolving");


        // --- Test 8: an early press during the countdown forfeits the note -----
        spawn_note(4'd5);
        pulse_tick();               // count 5 -> 4, still well before S_ZERO
        if (digit !== 4'd4) $fatal(1, "FAIL test 8: digit=%0d after 1 tick, expected 4", digit);
        pulse_press();
        if (miss !== 1'b1)
            $fatal(1, "FAIL test 8: early press gave miss=%b, expected 1 (forfeited note)", miss);
        if (hit !== 1'b0 || perfect !== 1'b0)
            $fatal(1, "FAIL test 8: early press also raised hit/perfect");
        if (busy !== 1'b1 || blank !== 1'b1)
            $fatal(1, "FAIL test 8: lane not in the one-cycle resolve state after an early press (busy=%b blank=%b)",
                   busy, blank);
        $display("PASS test 8: an early press during the countdown forfeits the note");

        @(posedge clk); #1;
        if (miss !== 1'b0 || busy !== 1'b0 || blank !== 1'b1)
            $fatal(1, "FAIL test 8: lane did not return to idle one cycle after resolving");
        $display("PASS test 8b: lane returns to idle after resolving");


        // point only reached when all tests pass
        $display("ALL TESTS PASSED: tb_lane_fsm");
        $finish;
    end

endmodule
