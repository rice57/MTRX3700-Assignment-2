`timescale 1ns/1ns

// tb_seven_seg.sv -- self-checking testbench for rtl/seven_seg.sv.
//
// seven_seg is purely combinational, so there is no clock and no reset here.
// That also means none of the ModelSim-vs-Verilator X-initialisation rules in
// docs/SIMULATOR_GOTCHAS.md apply: with no flip-flops there is no pre-reset X
// state to trip over. Inputs are driven, `#1` lets the logic settle, outputs
// are checked.
//
// The expected patterns below are deliberately NOT copied from the DUT's case
// statement. They are built from which physical segments should be lit for
// each numeral, then inverted, because segments are active low. If the DUT's
// table and this table were the same text, a wrong table would agree with
// itself and the test would pass while the board showed garbage.
//
// Four tests, in order:
//   1. digits 0-9 produce the correct segment pattern
//   2. blank=1 blanks the display for every digit value (R5)
//   3. blank=1 overrides bcd -- it wins even when bcd is a valid digit
//   4. out-of-range bcd (10-15) hits the defined default, not a latch

module tb_seven_seg;

    logic [3:0] bcd;
    logic       blank;
    logic [6:0] segments;

    seven_seg dut (
        .bcd      (bcd),
        .blank    (blank),
        .segments (segments)
    );

    // Waveform dump only when asked: scripts/simulate.py passes +dump.
    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");  // ModelSim can only write .vcd
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, tb_seven_seg);
        end
    end

    localparam logic [6:0] ALL_OFF = 7'b1111111;

    // Which segments light up for each numeral, as {g,f,e,d,c,b,a} with
    // segment a in bit 0 and a 1 meaning "this segment is lit". This is the
    // human-readable shape of the digit; the active-low pin pattern is its
    // inverse, applied in expected_segments() below.
    //                                        g f e d c b a
    localparam logic [6:0] LIT [0:9] = '{
        7'b0111111,   // 0 : a b c d e f
        7'b0000110,   // 1 :   b c
        7'b1011011,   // 2 : a b   d e   g
        7'b1001111,   // 3 : a b c d     g
        7'b1100110,   // 4 :   b c   f g
        7'b1101101,   // 5 : a   c d f g
        7'b1111101,   // 6 : a   c d e f g
        7'b0000111,   // 7 : a b c
        7'b1111111,   // 8 : a b c d e f g
        7'b1101111    // 9 : a b c d f g
    };

    function automatic logic [6:0] expected_segments(input int digit);
        return ~LIT[digit];     // segments are active low on the DE1-SoC
    endfunction

    int d;

    initial begin : test_cases

        // --- Test 1: digits 0-9 produce the correct segment pattern ---------
        blank = 1'b0;
        for (d = 0; d <= 9; d++) begin
            bcd = d[3:0];
            #1;     // let the combinational logic settle before reading
            // === rather than == so an X output fails instead of comparing
            // as "unknown" and slipping through:
            if (segments !== expected_segments(d))
                $fatal(1, "FAIL test 1: bcd=%0d gave segments=%b, expected %b",
                       d, segments, expected_segments(d));
        end
        $display("PASS test 1: digits 0-9 decode to the correct segments");


        // --- Test 2: blank=1 blanks the display, for every digit value ------
        // R5: an inactive lane's HEX must be fully dark. Sweeping all 16 bcd
        // values proves blanking does not depend on what `bcd` happens to be.
        blank = 1'b1;
        for (d = 0; d <= 15; d++) begin
            bcd = d[3:0];
            #1;
            if (segments !== ALL_OFF)
                $fatal(1, "FAIL test 2: blank=1 with bcd=%0d gave segments=%b, expected %b",
                       d, segments, ALL_OFF);
        end
        $display("PASS test 2: blank=1 turns every segment off (R5)");


        // --- Test 3: blank overrides bcd ------------------------------------
        // Show a real digit, then assert blank without changing bcd. This is
        // the case that matters on the board: the lane FSM leaves `count` at
        // its last value and raises `blank`, and the display must go dark
        // rather than freeze on the stale digit.
        blank = 1'b0;
        bcd   = 4'd8;                    // 8 lights every segment
        #1;
        if (segments !== 7'b0000000)
            $fatal(1, "FAIL test 3: bcd=8 gave segments=%b, expected all segments lit", segments);
        blank = 1'b1;                    // bcd deliberately left at 8
        #1;
        if (segments !== ALL_OFF)
            $fatal(1, "FAIL test 3: blank did not override a stale bcd, segments=%b", segments);
        $display("PASS test 3: blank overrides a stale digit");


        // --- Test 4: out-of-range bcd hits the defined default --------------
        // 10-15 is unreachable in a correct design, but leaving it undefined
        // is how you infer a latch. Checking it here proves the `default` arm
        // exists and holds no state.
        //
        // Each pass first drives bcd=8, which lights every segment. Without
        // that step the check is worthless: the previous test leaves the
        // display blank, so a latch would simply hold ALL_OFF and the test
        // would pass against a broken DUT. Forcing the output to the OPPOSITE
        // pattern first means a latch holds 7'b0000000 and gets caught.
        blank = 1'b0;
        for (d = 10; d <= 15; d++) begin
            bcd = 4'd8;                  // all segments lit -- the anti-pattern
            #1;
            bcd = d[3:0];
            #1;
            if (segments !== ALL_OFF)
                $fatal(1, "FAIL test 4: bcd=%0d gave segments=%b, expected %b (defined default; a latch would hold 0000000)",
                       d, segments, ALL_OFF);
        end
        $display("PASS test 4: out-of-range digits blank rather than latching");


        // The runner scripts search for the exact string "ALL TESTS PASSED".
        // Reaching this line means no $fatal fired, so every check above passed.
        $display("ALL TESTS PASSED: tb_seven_seg");
        $finish;
    end

endmodule
