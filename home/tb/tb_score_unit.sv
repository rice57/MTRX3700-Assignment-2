`timescale 1ns/1ns

// tb_score_unit.sv -- self-checking testbench for rtl/score_unit.sv.
//
// Covers R9 (score display and defined overflow) and R12 (perfect bonus and
// multiplier), plus the design decisions recorded in the DUT's header.
//
// TIMING. Two clocks separate a stimulus pulse from the digits changing: the
// `score` register updates on the posedge that samples the pulse, and
// bcd_encoder's registered ROM read publishes it one posedge later. The
// apply() task below absorbs both, so every check after it reads settled
// digits. That latency is deliberate -- it is what makes Quartus infer memory
// rather than LUTs -- and tb_bcd_encoder.sv tests it directly.
//
// Nine tests, in order, plus one continuous monitor:
//   1. reset clears the score and the multiplier
//   2. one hit scores BASE; one perfect scores PERFECT_BONUS (not BASE+bonus)
//   3. two lanes resolving on the same cycle both score
//   4. the BCD carry 9 -> 10 lands on the right digit
//   5. the score saturates at 99 and never wraps           <-- R9
//   6. the multiplier promotes x1 -> x2 -> x4 on a clean streak  <-- R12
//   7. any miss resets the multiplier to x1
//   8. a miss alone never moves or underflows the score
//   9. hit and miss together: the hit scores, the multiplier still resets
//   * monitor: neither digit is ever greater than 9 (a BCD invariant)

module tb_score_unit;

    // Match the DUT defaults explicitly, so the expected values below are
    // computed from the same numbers the DUT is parameterised with rather
    // than from magic constants buried in the checks.
    localparam int BASE          = 1;
    localparam int PERFECT_BONUS = 3;
    localparam int MAX_SCORE     = 99;
    localparam int STREAK_TO_M2  = 4;
    localparam int STREAK_TO_M4  = 8;

    localparam logic [1:0] M1 = 2'b00, M2 = 2'b01, M4 = 2'b10;

    logic clk;
    initial clk = 0;
    always #10 clk = ~clk;      // 20 ns period, like the DE1-SoC's 50 MHz

    logic       rst;
    logic [3:0] hit, perfect, miss;
    logic [3:0] score_tens, score_ones;
    logic [1:0] mult_state;

    score_unit #(
        .BASE          (BASE),
        .PERFECT_BONUS (PERFECT_BONUS),
        .MAX_SCORE     (MAX_SCORE),
        .STREAK_TO_M2  (STREAK_TO_M2),
        .STREAK_TO_M4  (STREAK_TO_M4)
    ) dut (
        .clk        (clk),
        .rst        (rst),
        .hit        (hit),
        .perfect    (perfect),
        .miss       (miss),
        .score_tens (score_tens),
        .score_ones (score_ones),
        .mult_state (mult_state)
    );

    // A second instance on the SAME stimulus, parameterised differently:
    // thresholds set beyond any streak these tests reach, so it never
    // promotes and its score rises linearly, and a different MAX_SCORE.
    //
    // Two things this buys. First, the carry and saturation checks below can
    // be written against a predictable running total instead of one that
    // changes rate whenever the multiplier promotes. Second, and worth more,
    // it proves MAX_SCORE and the thresholds are genuinely parameterised
    // rather than hard-coded somewhere inside -- which is exactly the kind of
    // claim Demo Part B asks you to demonstrate with a one-line edit.
    localparam int ALT_MAX_SCORE = 50;

    logic [3:0] alt_tens, alt_ones;
    logic [1:0] alt_mult;

    score_unit #(
        .BASE          (BASE),
        .PERFECT_BONUS (PERFECT_BONUS),
        .MAX_SCORE     (ALT_MAX_SCORE),
        .STREAK_TO_M2  (1000),
        .STREAK_TO_M4  (2000)
    ) dut_alt (
        .clk        (clk),
        .rst        (rst),
        .hit        (hit),
        .perfect    (perfect),
        .miss       (miss),
        .score_tens (alt_tens),
        .score_ones (alt_ones),
        .mult_state (alt_mult)
    );

    // Waveform dump only when asked: scripts/simulate.py passes +dump.
    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");  // ModelSim can only write .vcd
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, tb_score_unit);
        end
    end

    // A continuous monitor. Nothing below checks this specifically, but a
    // score display showing "8C" or "1F" is broken no matter how it got there.
    // Armed only after the first reset has propagated through the encoder:
    // before that the output register powers up as X in ModelSim but 0 under
    // the other simulator, so an X here would fail in one of them only.
    // See docs/SIMULATOR_GOTCHAS.md section 2.
    //
    // (Keep the word "verilator" away from the start of a comment: the tool
    // reads `// verilator ...` as a pragma and errors on an unknown one.)
    logic armed = 0;
    always @(posedge clk) begin : monitor_valid_bcd
        if (armed) begin
            if (score_tens > 4'd9 || score_ones > 4'd9)
                $fatal(1, "FAIL monitor: score digits are not valid BCD: %0d%0d",
                       score_tens, score_ones);
            if (alt_tens > 4'd9 || alt_ones > 4'd9)
                $fatal(1, "FAIL monitor: alt score digits are not valid BCD: %0d%0d",
                       alt_tens, alt_ones);
        end
    end

    // ---------------- helpers ----------------

    // Drives one cycle of lane events, then waits out both pipeline stages so
    // score_tens/score_ones are settled when this returns.
    task automatic apply(input logic [3:0] h, input logic [3:0] p, input logic [3:0] m);
        @(negedge clk);                 // drive away from the edge the DUT samples
        hit = h; perfect = p; miss = m;
        @(negedge clk);                 // pulses are exactly one clock wide
        hit = '0; perfect = '0; miss = '0;
        @(posedge clk);                 // bcd_encoder publishes the new score here
        #1;                             // let the <= updates settle
    endtask

    task automatic do_reset();
        @(negedge clk) rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;
        @(posedge clk);                 // flush the encoder's pipeline stage
        #1;
    endtask

    function automatic int score_now();
        return int'(score_tens) * 10 + int'(score_ones);
    endfunction

    function automatic int alt_score_now();
        return int'(alt_tens) * 10 + int'(alt_ones);
    endfunction

    task automatic check_score(input int expected, input string label);
        if (score_now() !== expected)
            $fatal(1, "FAIL %s: score reads %0d%0d (=%0d), expected %0d",
                   label, score_tens, score_ones, score_now(), expected);
    endtask

    task automatic check_alt_score(input int expected, input string label);
        if (alt_score_now() !== expected)
            $fatal(1, "FAIL %s: alt score reads %0d%0d (=%0d), expected %0d",
                   label, alt_tens, alt_ones, alt_score_now(), expected);
    endtask

    task automatic check_mult(input logic [1:0] expected, input string label);
        if (mult_state !== expected)
            $fatal(1, "FAIL %s: mult_state=%b, expected %b", label, mult_state, expected);
    endtask

    int k, held;

    initial begin : test_cases

        hit = '0; perfect = '0; miss = '0;

        // --- Test 1: reset clears the score and the multiplier --------------
        // Always drive reset before checking anything.
        do_reset();
        check_score(0, "test 1");
        check_mult(M1, "test 1");
        $display("PASS test 1: reset clears the score to 00 and the multiplier to x1");

        // The design is in a known state, so the BCD monitor can start:
        armed = 1;


        // --- Test 2: a hit scores BASE, a perfect scores PERFECT_BONUS ------
        // The second half is the one that matters: `hit` and `perfect` are
        // mutually exclusive in lane_fsm, so a perfect note is worth
        // PERFECT_BONUS on its own. A DUT that read the parameter name
        // literally and added BASE + PERFECT_BONUS would score 4 here.
        apply(4'b0001, 4'b0000, 4'b0000);
        check_score(BASE, "test 2 (hit)");

        do_reset();
        apply(4'b0000, 4'b0001, 4'b0000);
        check_score(PERFECT_BONUS, "test 2 (perfect)");
        $display("PASS test 2: hit scores %0d, perfect scores %0d (total, not BASE+bonus)",
                 BASE, PERFECT_BONUS);


        // --- Test 3: two lanes resolving on the same cycle both score -------
        // Design decision 2: simultaneous lanes are summed, not arbitrated.
        do_reset();
        apply(4'b0101, 4'b0000, 4'b0000);          // lanes 0 and 2 hit together
        check_score(2 * BASE, "test 3 (two hits)");

        do_reset();
        apply(4'b1000, 4'b0001, 4'b0000);          // lane 3 hit, lane 0 perfect
        check_score(BASE + PERFECT_BONUS, "test 3 (hit + perfect)");
        $display("PASS test 3: two lanes resolving together both score");


        // --- Test 4: the BCD carry 9 -> 10 ----------------------------------
        // The digit boundary the score actually crosses on the board. Checked
        // on dut_alt, whose multiplier never promotes, so the score rises by
        // exactly BASE per hit and every intermediate value is predictable.
        // (On `dut` the multiplier promotes at the 4th note and the score
        // steps straight from 8 to 10, never landing on 9 -- correct
        // behaviour, but it would not test the carry.)
        do_reset();
        for (k = 1; k <= 9; k++) begin
            apply(4'b0001, 4'b0000, 4'b0000);
            check_alt_score(k * BASE, "test 4 (running total)");
        end
        if (alt_tens !== 4'd0 || alt_ones !== 4'd9)
            $fatal(1, "FAIL test 4: expected 09, got %0d%0d", alt_tens, alt_ones);
        apply(4'b0001, 4'b0000, 4'b0000);
        if (alt_tens !== 4'd1 || alt_ones !== 4'd0)
            $fatal(1, "FAIL test 4: expected 10, got %0d%0d", alt_tens, alt_ones);
        $display("PASS test 4: the score carries 09 -> 10 onto the tens digit");


        // --- Test 5: saturation, no wrap (R9) -------------------------------
        // Drive far past the limit with all four lanes perfect, the largest
        // single-cycle award the design can produce. A DUT that wraps rolls
        // through 00 and fails on the very next check; a DUT that saturates
        // sits at its ceiling forever.
        //
        // Both instances are checked, at their two different MAX_SCORE
        // values, which is what proves the ceiling is a parameter and not a
        // hard-coded 99 hiding in the RTL.
        do_reset();
        for (k = 0; k < 60; k++) begin
            apply(4'b0000, 4'b1111, 4'b0000);
            if (score_now() > MAX_SCORE)
                $fatal(1, "FAIL test 5: score %0d exceeded MAX_SCORE %0d",
                       score_now(), MAX_SCORE);
            if (alt_score_now() > ALT_MAX_SCORE)
                $fatal(1, "FAIL test 5: alt score %0d exceeded MAX_SCORE %0d",
                       alt_score_now(), ALT_MAX_SCORE);
        end
        check_score(MAX_SCORE, "test 5 (saturated)");
        check_alt_score(ALT_MAX_SCORE, "test 5 (alt saturated)");
        // Keep hammering it: saturation must hold, not merely be reached once.
        for (k = 0; k < 20; k++) begin
            apply(4'b1111, 4'b0000, 4'b0000);
            check_score(MAX_SCORE, "test 5 (held at max)");
            check_alt_score(ALT_MAX_SCORE, "test 5 (alt held at max)");
        end
        $display("PASS test 5: score saturates at %0d (and at %0d when parameterised) and never wraps (R9)",
                 MAX_SCORE, ALT_MAX_SCORE);


        // --- Test 6: the multiplier promotes x1 -> x2 -> x4 (R12) -----------
        // Scored one lane at a time so the streak is unambiguous. Note the
        // promoting hit is itself scored at the OLD multiplier (design
        // decision 5), which is what makes these running totals what they are.
        do_reset();
        for (k = 0; k < STREAK_TO_M2 - 1; k++) begin
            apply(4'b0001, 4'b0000, 4'b0000);
            check_mult(M1, "test 6 (below x2 threshold)");
        end
        check_score((STREAK_TO_M2 - 1) * BASE, "test 6 (pre-promotion score)");

        apply(4'b0001, 4'b0000, 4'b0000);          // streak reaches STREAK_TO_M2
        check_mult(M2, "test 6 (promoted to x2)");
        check_score(STREAK_TO_M2 * BASE, "test 6 (promoting hit scored at x1)");

        for (k = STREAK_TO_M2; k < STREAK_TO_M4 - 1; k++)
            apply(4'b0001, 4'b0000, 4'b0000);
        check_mult(M2, "test 6 (still x2)");

        apply(4'b0001, 4'b0000, 4'b0000);          // streak reaches STREAK_TO_M4
        check_mult(M4, "test 6 (promoted to x4)");

        // Same stimulus, thresholds set out of reach: dut_alt must still be at
        // x1. If the thresholds were hard-coded rather than parameterised,
        // this instance would have promoted in lockstep with the one above.
        if (alt_mult !== M1)
            $fatal(1, "FAIL test 6: alt instance promoted to %b despite thresholds of 1000/2000",
                   alt_mult);

        held = score_now();
        apply(4'b0001, 4'b0000, 4'b0000);          // first hit actually paid at x4
        check_score(held + 4 * BASE, "test 6 (hit scored at x4)");
        $display("PASS test 6: multiplier promotes at %0d and %0d notes, applied from the next hit",
                 STREAK_TO_M2, STREAK_TO_M4);


        // --- Test 7: any miss resets the multiplier to x1 -------------------
        // This is the mathematical reason mashing loses (R11): a masher sits
        // permanently at x1 while skilled play compounds.
        check_mult(M4, "test 7 (setup: still x4)");
        apply(4'b0000, 4'b0000, 4'b0010);          // lane 1 misses
        check_mult(M1, "test 7 (miss resets)");

        held = score_now();
        apply(4'b0001, 4'b0000, 4'b0000);
        check_score(held + BASE, "test 7 (back to x1 rate)");
        $display("PASS test 7: a miss drops the multiplier straight back to x1");


        // --- Test 8: a miss alone never moves the score ---------------------
        // In particular it must not underflow below zero and wrap to 99.
        do_reset();
        for (k = 0; k < 10; k++) begin
            apply(4'b0000, 4'b0000, 4'b1111);
            check_score(0, "test 8 (misses from zero)");
        end
        apply(4'b0001, 4'b0000, 4'b0000);
        held = score_now();
        apply(4'b0000, 4'b0000, 4'b1111);
        check_score(held, "test 8 (miss does not deduct)");
        $display("PASS test 8: misses never move the score or underflow it");


        // --- Test 9: hit and miss on the same cycle -------------------------
        // Design decision 3. An early prototype's comment and its code
        // disagreed about this; the code was right and is what we kept. The
        // hit was earned on a different lane, so it pays; the miss costs the
        // streak.
        do_reset();
        for (k = 0; k < STREAK_TO_M2; k++) apply(4'b0001, 4'b0000, 4'b0000);
        check_mult(M2, "test 9 (setup: at x2)");

        held = score_now();
        apply(4'b0001, 4'b0000, 4'b0010);          // lane 0 hits, lane 1 misses
        check_score(held + 2 * BASE, "test 9 (hit still scores, at the x2 in force)");
        check_mult(M1, "test 9 (multiplier still reset)");
        $display("PASS test 9: a hit alongside a miss scores, but the streak still dies");


        // The runner scripts search for the exact string "ALL TESTS PASSED".
        // Reaching this line means no $fatal fired, so every check above passed.
        $display("ALL TESTS PASSED: tb_score_unit");
        $finish;
    end

endmodule
