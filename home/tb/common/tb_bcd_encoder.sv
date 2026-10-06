`timescale 1ns/1ns

// tb_bcd_encoder.sv -- self-checking testbench for rtl/bcd_encoder.sv.
//
// Two DUT instances run side by side:
//   score_dut : NUM_DIGITS=2, VALUE_WIDTH=7  -- the configuration score_unit
//               actually uses for the 0-99 score (R9)
//   wide_dut  : NUM_DIGITS=4, VALUE_WIDTH=11 -- the Ed Lesson 2 section 4.3
//               configuration, proving the generalisation still matches the
//               module it was derived from
//
// The expected digits are computed in the testbench with / and % on an int.
// That is not circular: the DUT's arithmetic happens once at elaboration to
// fill a ROM, and what is under test is whether the ROM is addressed and read
// back correctly. A table filled correctly but indexed wrongly -- the classic
// off-by-one -- fails here.
//
// Five tests, in order, plus one continuous monitor:
//   1. every value 0-99 decodes correctly (2-digit config)
//   2. the output is registered, with exactly one clock of latency
//   3. the full 0-2047 range decodes correctly (4-digit config)
//   4. decimal carry boundaries land on the right digit
//   5. back-to-back changing values decode without stale data
//   * monitor: no digit is ever greater than 9, once armed after the first read

module tb_bcd_encoder;

    logic clk;
    initial clk = 0;
    always #10 clk = ~clk;      // 20 ns period, like the DE1-SoC's 50 MHz

    // --- 2-digit configuration: what score_unit uses ---
    logic [6:0] score_value;
    logic [7:0] score_digits;
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) score_dut (
        .clk    (clk),
        .value  (score_value),
        .digits (score_digits)
    );
    // Readable aliases, matching score_unit's port names:
    wire [3:0] score_ones = score_digits[3:0];
    wire [3:0] score_tens = score_digits[7:4];

    // --- 4-digit configuration: the Ed Lesson 2 section 4.3 shape ---
    logic [10:0] wide_value;
    logic [15:0] wide_digits;
    bcd_encoder #(.NUM_DIGITS(4), .VALUE_WIDTH(11)) wide_dut (
        .clk    (clk),
        .value  (wide_value),
        .digits (wide_digits)
    );

    // Waveform dump only when asked: scripts/simulate.py passes +dump.
    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");  // ModelSim can only write .vcd
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, tb_bcd_encoder);
        end
    end

    // A continuous monitor: a BCD digit is by definition 0-9. Nothing in the
    // tests below looks for this specifically, but it must hold at every
    // instant, so it is checked on every edge instead.
    //
    // `armed` is set only after the first value has been clocked through --
    // before that the DUT's output register powers up as X in ModelSim but 0
    // under Verilator, so an X here would fail in one simulator only.
    // See docs/SIMULATOR_GOTCHAS.md section 2.
    //
    // (Keep the word "verilator" away from the start of a comment: the tool
    // reads `// verilator ...` as a pragma and errors on an unknown one.)
    logic armed = 0;
    always @(posedge clk) begin : monitor_valid_bcd
        if (armed) begin
            if (score_ones > 4'd9 || score_tens > 4'd9)
                $fatal(1, "FAIL monitor: score digits not valid BCD: tens=%0d ones=%0d",
                       score_tens, score_ones);
            for (int d = 0; d < 4; d++)
                if (wide_digits[4*d +: 4] > 4'd9)
                    $fatal(1, "FAIL monitor: wide digit %0d = %0d, not valid BCD",
                           d, wide_digits[4*d +: 4]);
        end
    end

    int v, expect_tens, expect_ones;

    // Drives a value and waits the DUT's one clock of read latency, leaving
    // the caller sampled #1 after the edge on which `digits` updated.
    task automatic apply_score(input int value);
        @(negedge clk) score_value = value[6:0];    // drive away from the posedge
        @(posedge clk);                             // the ROM read happens here
        #1;                                         // let the <= update settle
    endtask

    initial begin : test_cases

        score_value = 7'd0;
        wide_value  = 11'd0;

        // Clock a known value through before arming the monitor, so the
        // output register holds real data rather than its power-up state:
        apply_score(0);
        armed = 1;


        // --- Test 1: every value 0-99 decodes correctly ---------------------
        // The score saturates at 99 (R9), so this is the entire reachable
        // input space of the score display -- exhaustive, not sampled.
        for (v = 0; v <= 99; v++) begin
            apply_score(v);
            expect_tens = (v / 10) % 10;
            expect_ones =  v % 10;
            if (score_tens !== expect_tens[3:0] || score_ones !== expect_ones[3:0])
                $fatal(1, "FAIL test 1: value=%0d gave %0d%0d, expected %0d%0d",
                       v, score_tens, score_ones, expect_tens, expect_ones);
        end
        $display("PASS test 1: all 100 score values 0-99 decode correctly");


        // --- Test 2: the output is registered, one clock of latency ---------
        // This pins down the timing contract score_unit depends on. If someone
        // "optimises" the always_ff into an always_comb, the display would go
        // combinational, Quartus would stop inferring memory, and Q4a's BRAM
        // prediction would silently become wrong. Catch that here.
        apply_score(0);
        if (score_tens !== 4'd0 || score_ones !== 4'd0)
            $fatal(1, "FAIL test 2: setup failed, expected 00, got %0d%0d",
                   score_tens, score_ones);

        @(negedge clk) score_value = 7'd42;
        #1;
        // Same simulation time as the drive, before any posedge: the output
        // must still show the OLD value. A combinational DUT fails here.
        if (score_tens !== 4'd0 || score_ones !== 4'd0)
            $fatal(1, "FAIL test 2: output changed without a clock edge (combinational?), got %0d%0d",
                   score_tens, score_ones);

        @(posedge clk);
        #1;
        // Exactly one edge later, the new value must be present:
        if (score_tens !== 4'd4 || score_ones !== 4'd2)
            $fatal(1, "FAIL test 2: after one clock expected 42, got %0d%0d",
                   score_tens, score_ones);
        $display("PASS test 2: output is registered with exactly one clock of latency");


        // --- Test 3: the full 0-2047 range in the 4-digit configuration -----
        // Proves the parameterised version reproduces the Ed Lesson 2 module
        // it was generalised from, across that module's whole input range.
        for (v = 0; v < 2048; v++) begin
            @(negedge clk) wide_value = v[10:0];
            @(posedge clk);
            #1;
            if (wide_digits[3:0]   !== 4'((v        ) % 10) ||
                wide_digits[7:4]   !== 4'((v / 10   ) % 10) ||
                wide_digits[11:8]  !== 4'((v / 100  ) % 10) ||
                wide_digits[15:12] !== 4'((v / 1000 ) % 10))
                $fatal(1, "FAIL test 3: value=%0d gave %0d%0d%0d%0d",
                       v, wide_digits[15:12], wide_digits[11:8],
                       wide_digits[7:4], wide_digits[3:0]);
        end
        $display("PASS test 3: 4-digit config decodes all 2048 values (matches bcd_encoder_4)");


        // --- Test 4: decimal carry boundaries ---------------------------------
        // The values either side of a carry are where an off-by-one in the
        // table addressing shows up. 9->10 is the one score_unit crosses on
        // the board, and 99 is its saturation point (R9).
        apply_score(9);
        if (score_tens !== 4'd0 || score_ones !== 4'd9)
            $fatal(1, "FAIL test 4: 9 gave %0d%0d, expected 09", score_tens, score_ones);
        apply_score(10);
        if (score_tens !== 4'd1 || score_ones !== 4'd0)
            $fatal(1, "FAIL test 4: 10 gave %0d%0d, expected 10", score_tens, score_ones);
        apply_score(99);
        if (score_tens !== 4'd9 || score_ones !== 4'd9)
            $fatal(1, "FAIL test 4: 99 gave %0d%0d, expected 99", score_tens, score_ones);
        $display("PASS test 4: decimal carry boundaries 9/10 and saturation at 99 are correct");


        // --- Test 5: back-to-back changing values, no stale data ------------
        // On the board the score jumps by up to 12 in one cycle when several
        // lanes resolve together. Change the input on consecutive clocks and
        // check each result, so a DUT that needs a settling cycle is caught.
        begin
            int seq [6];
            seq = '{7, 19, 20, 87, 3, 99};
            foreach (seq[i]) begin
                apply_score(seq[i]);
                expect_tens = (seq[i] / 10) % 10;
                expect_ones =  seq[i] % 10;
                if (score_tens !== expect_tens[3:0] || score_ones !== expect_ones[3:0])
                    $fatal(1, "FAIL test 5: value=%0d gave %0d%0d, expected %0d%0d",
                           seq[i], score_tens, score_ones, expect_tens, expect_ones);
            end
        end
        $display("PASS test 5: consecutive changing values decode without stale data");


        // The runner scripts search for the exact string "ALL TESTS PASSED".
        // Reaching this line means no $fatal fired, so every check above passed.
        $display("ALL TESTS PASSED: tb_bcd_encoder");
        $finish;
    end

endmodule
