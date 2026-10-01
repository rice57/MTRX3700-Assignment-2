`timescale 1ns/1ns

// tick_gen_tb.sv -- self-checking testbench for rtl/tick_gen.v.
//
// REWRITTEN: the previous version drove the DUT and printed one line at the
// end. It asserted nothing, so it could not fail, and the runner counted it
// as a failure because it never printed the pass string.
//
// tick_gen is the beat reference for the whole game (R6): every lane counts
// down on it, and the song stays in sync only because its period is exact.
// A tick that is one cycle long, one cycle short, or two cycles wide would
// drift the game against the music, so those are the things checked here.
//
// TICK_CYCLES is overridden to 10 so the test runs in moments while the RTL
// under test is identical to the 25,000,000 that goes on the board.
//
// Five tests, in order, plus one continuous monitor:
//   1. reset holds tick low
//   2. the first tick arrives exactly TICK_CYCLES clocks after reset
//   3. the period is exactly TICK_CYCLES, measured over several ticks
//   4. tick is high for exactly ONE clock, never two
//   5. reset mid-count clears tick and restarts the period cleanly
//   * monitor: tick is never X, once armed after the first reset

module tick_gen_tb;

    localparam int TICK_CYCLES = 10;

    logic clk, reset, tick;

    tick_gen #(.TICK_CYCLES(TICK_CYCLES)) dut (
        .clk   (clk),
        .reset (reset),
        .tick  (tick)
    );

    initial clk = 0;
    always #10 clk = ~clk;      // 20 ns period = 50 MHz

    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, tick_gen_tb);
        end
    end

    // Armed after the first reset: before that the DUT's registers are X in
    // ModelSim and 0 under the other simulator, so an X would fail in one
    // tool only. See docs/SIMULATOR_GOTCHAS.md section 2.
    //
    // (Keep the word "verilator" away from the start of a comment -- the tool
    // reads `// verilator ...` as a pragma and errors on an unknown one.)
    logic armed = 0;
    always @(posedge clk) begin : monitor_tick_known
        if (armed && tick !== 1'b0 && tick !== 1'b1)
            $fatal(1, "FAIL monitor: tick is not a known value (%b)", tick);
    end

    int n, k;

    // Counts clock edges until the next rising tick. Samples #1 after the
    // edge so the DUT's non-blocking updates have settled.
    task automatic clocks_to_next_tick(output int count);
        count = 0;
        forever begin
            @(posedge clk);
            #1;
            count++;
            if (tick === 1'b1) return;
            if (count > TICK_CYCLES * 10)
                $fatal(1, "FAIL: no tick after %0d clocks -- generator is stuck", count);
        end
    endtask

    initial begin : test_cases

        // --- Test 1: reset holds tick low -------------------------------
        // Always drive reset before checking anything.
        reset = 1;
        repeat (TICK_CYCLES * 2) @(posedge clk);
        #1;
        if (tick !== 1'b0)
            $fatal(1, "FAIL test 1: tick=%b during reset, expected 0", tick);
        $display("PASS test 1: reset holds tick low");

        armed = 1;


        // --- Test 2: the first tick arrives on schedule ------------------
        // Release reset away from the posedge the DUT samples on.
        @(negedge clk) reset = 0;
        clocks_to_next_tick(n);
        if (n !== TICK_CYCLES)
            $fatal(1, "FAIL test 2: first tick after %0d clocks, expected %0d",
                   n, TICK_CYCLES);
        $display("PASS test 2: first tick arrives exactly %0d clocks after reset", TICK_CYCLES);


        // --- Test 3: the period is stable --------------------------------
        // One correct interval could be luck. Five in a row means it is
        // really counting, which is what keeps the game on the beat for the
        // 15 s R6 requires.
        for (k = 0; k < 5; k++) begin
            clocks_to_next_tick(n);
            if (n !== TICK_CYCLES)
                $fatal(1, "FAIL test 3: interval %0d was %0d clocks, expected %0d",
                       k, n, TICK_CYCLES);
        end
        $display("PASS test 3: five consecutive periods are exactly %0d clocks", TICK_CYCLES);


        // --- Test 4: tick is exactly one clock wide ----------------------
        // A tick held high for two cycles would double-advance every lane
        // countdown. We are standing on a tick right now, so the very next
        // edge must show it low again.
        @(posedge clk);
        #1;
        if (tick !== 1'b0)
            $fatal(1, "FAIL test 4: tick still high one clock later -- pulse is too wide");
        // And confirm it stays low for the rest of the period.
        for (k = 0; k < TICK_CYCLES - 2; k++) begin
            @(posedge clk);
            #1;
            if (tick !== 1'b0)
                $fatal(1, "FAIL test 4: tick went high %0d clocks early", TICK_CYCLES - 1 - k);
        end
        $display("PASS test 4: tick is high for exactly one clock");


        // --- Test 5: reset mid-count restarts the period cleanly ---------
        // R10 clears the game with SW0 at an arbitrary moment. If the
        // counter kept its old value the first beat after a reset would be
        // short, and the song would start out of sync.
        //
        // Reset is asserted while tick is HIGH, deliberately. Asserting it
        // mid-period proves nothing about clearing tick, because tick is
        // already low there -- a DUT that never clears tick on reset would
        // pass. Landing on the one cycle where tick is high is the only
        // stimulus that can tell the two apart.
        clocks_to_next_tick(n);                    // returns with tick high
        if (tick !== 1'b1)
            $fatal(1, "FAIL test 5: setup error, expected to be standing on a tick");
        @(negedge clk) reset = 1;
        @(posedge clk);
        #1;
        if (tick !== 1'b0)
            $fatal(1, "FAIL test 5: tick still high after reset -- reset does not clear it");

        // Hold reset a while: tick must stay low the whole time, not resume.
        for (k = 0; k < TICK_CYCLES * 2; k++) begin
            @(posedge clk);
            #1;
            if (tick !== 1'b0)
                $fatal(1, "FAIL test 5: tick pulsed while reset was held");
        end
        @(negedge clk) reset = 0;
        clocks_to_next_tick(n);
        if (n !== TICK_CYCLES)
            $fatal(1, "FAIL test 5: first tick after mid-count reset took %0d clocks, expected %0d",
                   n, TICK_CYCLES);
        $display("PASS test 5: reset mid-count restarts a full period");


        $display("ALL TESTS PASSED: tick_gen_tb");
        $finish;
    end

endmodule
