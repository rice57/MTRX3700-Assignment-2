`timescale 1ns/1ns

// tb_pulse_stretch.sv -- self-checking testbench for rtl/pulse_stretch.sv.
//
// pulse_stretch is what makes R2 observable: lane_fsm's `hit` is a single
// 20 ns pulse, and R2 requires the indicator LED to "visibly flash for
// roughly 200 ms to 500 ms". The numbers checked here are the ones a marker
// watches for on the board.
//
// LEN_CYCLES is overridden from 15,000,000 (300 ms) down to 12 so the test
// runs in moments against identical RTL.
//
// Six tests, in order, plus one continuous monitor:
//   1. reset holds the output low
//   2. a one-cycle trig produces an output held for exactly LEN_CYCLES
//   3. the output falls on its own, without a second trig
//   4. a retrigger mid-flash RESTARTS the full duration (design decision)
//   5. reset during a flash clears the output immediately (R10)
//   6. back-to-back trigs keep the LED continuously lit, never stuttering
//   7. a perfect hit lights BOTH indicators; an ordinary hit lights only the
//      lane one and clears a stale perfect indicator
//   * monitor: the output never rises without a trig having occurred
//   * monitor: out_perfect is never high while out_lane is low

module tb_pulse_stretch;

    localparam int LEN_CYCLES = 12;

    logic clk, rst, trig_hit, trig_perfect, out_lane, out_perfect;

    // `out` is a readable alias for the lane indicator, which tests 1-6
    // exercise. `trig` is EITHER trigger: both light the lane indicator, so
    // the monitor below must accept a rise caused by either one.
    wire  trig = trig_hit | trig_perfect;
    wire  out  = out_lane;

    pulse_stretch #(.LEN_CYCLES(LEN_CYCLES)) dut (
        .clk          (clk),
        .rst          (rst),
        .trig_hit     (trig_hit),
        .trig_perfect (trig_perfect),
        .out_lane     (out_lane),
        .out_perfect  (out_perfect)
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
            $dumpvars(0, tb_pulse_stretch);
        end
    end

    // The output must never rise on its own. Armed after the first reset:
    // before that the DUT's registers are X in ModelSim and 0 under the other
    // simulator. See docs/SIMULATOR_GOTCHAS.md section 2.
    //
    // (Keep the word "verilator" away from the start of a comment -- the tool
    // reads `// verilator ...` as a pragma and errors on an unknown one.)
    // Note the one-cycle offset: `out` is registered, so it rises on the edge
    // AFTER the one that sampled `trig`. By the time the rise is visible here
    // `trig` is already low again, so the check has to look at the PREVIOUS
    // cycle's trig. Comparing against `trig` directly gives a false failure on
    // every legitimate flash.
    logic armed = 0;
    logic out_q, trig_q;
    always @(posedge clk) begin : monitor_no_spurious_rise
        out_q  <= out;
        trig_q <= trig;
        if (armed && out === 1'b1 && out_q === 1'b0 && trig_q !== 1'b1)
            $fatal(1, "FAIL monitor: output rose with no trig in the previous cycle");
        // The perfect indicator is a qualifier on the lane indicator, so it
        // must never be lit on its own.
        if (armed && out_perfect === 1'b1 && out_lane === 1'b0)
            $fatal(1, "FAIL monitor: out_perfect high while out_lane is low");
    end

    int n, k;

    // One-cycle trigger pulse, exactly like lane_fsm's hit output.
    task automatic fire();
        @(negedge clk) trig_hit = 1'b1;
        @(negedge clk) trig_hit = 1'b0;
    endtask

    // NOTE: `trig` above is the OR of both triggers, so tests 1-6 (which use
    // fire()) and test 7 (which uses fire_perfect()) share the same monitor.

    // The perfect-hit equivalent. lane_fsm asserts hit and perfect mutually
    // exclusively, so these are never driven together.
    task automatic fire_perfect();
        @(negedge clk) trig_perfect = 1'b1;
        @(negedge clk) trig_perfect = 1'b0;
    endtask

    // Counts how many clock periods `out` stays high, sampling #1 after each
    // edge. The increment happens BEFORE the low check so that the edge on
    // which the output falls is counted -- the flash starting at the trig
    // edge, that edge is the LEN_CYCLES'th, and omitting it undercounts by
    // one.
    task automatic clocks_until_low(output int count);
        count = 0;
        forever begin
            @(posedge clk);
            #1;
            count++;
            if (out === 1'b0) return;
            if (count > LEN_CYCLES * 10)
                $fatal(1, "FAIL: output stuck high for %0d clocks", count);
        end
    endtask

    initial begin : test_cases

        trig_hit     = 1'b0;
        trig_perfect = 1'b0;

        // --- Test 1: reset holds the output low --------------------------
        rst = 1;
        repeat (4) @(posedge clk);
        #1;
        if (out !== 1'b0)
            $fatal(1, "FAIL test 1: out=%b during reset, expected 0", out);
        $display("PASS test 1: reset holds the output low");

        armed = 1;
        @(negedge clk) rst = 0;
        repeat (2) @(posedge clk);


        // --- Test 2: the flash lasts exactly LEN_CYCLES ------------------
        // Too short and the LED is invisible; too long and consecutive hits
        // merge. R2's 200-500 ms band is what this parameter encodes.
        fire();
        #1;
        if (out !== 1'b1)
            $fatal(1, "FAIL test 2: output did not go high after trig");
        clocks_until_low(n);
        if (n !== LEN_CYCLES)
            $fatal(1, "FAIL test 2: flash lasted %0d clocks, expected %0d", n, LEN_CYCLES);
        $display("PASS test 2: a one-cycle trig gives a flash of exactly %0d clocks", LEN_CYCLES);


        // --- Test 3: the output falls on its own -------------------------
        // A DUT that latched high and needed clearing would pass test 2 only
        // if something else lowered it. Confirm it stays low unprompted.
        for (k = 0; k < LEN_CYCLES * 3; k++) begin
            @(posedge clk);
            #1;
            if (out !== 1'b0)
                $fatal(1, "FAIL test 3: output went high again with no trig");
        end
        $display("PASS test 3: the output stays low until the next trig");


        // --- Test 4: a retrigger restarts the full duration --------------
        // Design decision: a fresh hit while the LED is lit RESTARTS the
        // flash rather than being ignored, so no scored note is ever
        // visually dropped during a fast run in one lane.
        fire();
        repeat (LEN_CYCLES / 2) @(posedge clk);     // land mid-flash
        #1;
        if (out !== 1'b1)
            $fatal(1, "FAIL test 4: setup error, expected to be mid-flash");
        fire();                                     // retrigger
        clocks_until_low(n);
        if (n !== LEN_CYCLES)
            $fatal(1, "FAIL test 4: after a retrigger the flash lasted %0d clocks, expected a full %0d",
                   n, LEN_CYCLES);
        $display("PASS test 4: a retrigger mid-flash restarts the full duration");


        // --- Test 5: reset during a flash clears it (R10) ----------------
        // SW0 must clear the whole game state, including a lit indicator.
        fire();
        repeat (LEN_CYCLES / 2) @(posedge clk);
        #1;
        if (out !== 1'b1)
            $fatal(1, "FAIL test 5: setup error, expected to be mid-flash");
        @(negedge clk) rst = 1;
        @(posedge clk);
        #1;
        if (out !== 1'b0)
            $fatal(1, "FAIL test 5: reset did not clear a lit indicator");
        @(negedge clk) rst = 0;
        repeat (2) @(posedge clk);
        $display("PASS test 5: reset clears a flash in progress");


        // --- Test 6: back-to-back trigs keep the LED continuously lit ----
        // On a fast run of notes the indicator should read as steadily on,
        // not flicker. Trigger repeatedly inside the window and require the
        // output to never drop.
        fire();
        for (k = 0; k < 5; k++) begin
            repeat (LEN_CYCLES / 3) @(posedge clk);
            #1;
            if (out !== 1'b1)
                $fatal(1, "FAIL test 6: output dropped between rapid trigs");
            fire();
        end
        #1;
        if (out !== 1'b1)
            $fatal(1, "FAIL test 6: output low after the final rapid trig");
        $display("PASS test 6: rapid repeated hits keep the indicator continuously lit");


        // --- Test 7: the perfect indicator (R12) -------------------------
        // out_perfect qualifies out_lane: a perfect note lights both, an
        // ordinary hit lights only the lane indicator. It must also CLEAR a
        // stale perfect indicator, otherwise one perfect note would make
        // every following hit look perfect for the rest of the run.
        @(negedge clk) rst = 1; @(posedge clk); @(negedge clk) rst = 0;
        repeat (2) @(posedge clk); #1;

        fire_perfect();
        #1;
        if (out_lane !== 1'b1 || out_perfect !== 1'b1)
            $fatal(1, "FAIL test 7: a perfect hit gave lane=%b perfect=%b, expected both high",
                   out_lane, out_perfect);

        clocks_until_low(n);
        if (n !== LEN_CYCLES)
            $fatal(1, "FAIL test 7: perfect flash lasted %0d clocks, expected %0d", n, LEN_CYCLES);
        if (out_perfect !== 1'b0)
            $fatal(1, "FAIL test 7: out_perfect still high after the flash ended");

        // An ordinary hit must not light the perfect indicator...
        fire();
        #1;
        if (out_lane !== 1'b1 || out_perfect !== 1'b0)
            $fatal(1, "FAIL test 7: an ordinary hit gave lane=%b perfect=%b, expected 1/0",
                   out_lane, out_perfect);
        clocks_until_low(n);

        // ...and must clear one left over from a preceding perfect note.
        fire_perfect();
        repeat (LEN_CYCLES / 2) @(posedge clk);
        #1;
        if (out_perfect !== 1'b1)
            $fatal(1, "FAIL test 7: setup error, expected a perfect flash in progress");
        fire();                      // ordinary hit retriggers mid-flash
        #1;
        if (out_lane !== 1'b1 || out_perfect !== 1'b0)
            $fatal(1, "FAIL test 7: an ordinary hit did not clear a stale perfect indicator (lane=%b perfect=%b)",
                   out_lane, out_perfect);
        clocks_until_low(n);
        $display("PASS test 7: the perfect indicator tracks perfect hits only");


        // --- Test 8: reset clears BOTH indicators (R10) ------------------
        // out_perfect was previously missing from the reset branch, so a lit
        // perfect LED survived SW0 -- visible on the demo's reset item.
        fire_perfect();
        repeat (LEN_CYCLES / 2) @(posedge clk);
        #1;
        if (out_lane !== 1'b1 || out_perfect !== 1'b1)
            $fatal(1, "FAIL test 8: setup error, expected both indicators lit");
        @(negedge clk) rst = 1;
        @(posedge clk);
        #1;
        if (out_lane !== 1'b0 || out_perfect !== 1'b0)
            $fatal(1, "FAIL test 8: reset left lane=%b perfect=%b, expected both cleared",
                   out_lane, out_perfect);
        @(negedge clk) rst = 0;
        $display("PASS test 8: reset clears both the lane and perfect indicators");


        $display("ALL TESTS PASSED: tb_pulse_stretch");
        $finish;
    end

endmodule
