`timescale 1ns/1ns

// level_select_tb.v -- self-checking testbench for rtl/level_select.v.
//
// REWRITTEN: the previous version drove the eight priority combinations and
// then 15 random patterns, printing every result. It asserted nothing, so it
// could not fail, and it never printed the pass string the runner looks for.
// The stimulus was sound -- the same combinations are kept below -- but each
// one now has an expected value derived independently of the DUT.
//
// level_select owns TWO things (R13): the encoded difficulty for the rest of
// the design, and the three indicator bits that show the selected level on
// the hardware, which the demo scoresheet checks. Priority is SW7 > SW8 >
// SW9, so exactly one indicator LED may ever be lit.
//
// It used to drive the whole 10-bit LEDR bus and hold LEDR[6:0] at zero. It
// now exports only `level_led` and piano_tiles_top assembles LEDR, because
// spec 2.1 fixes LEDR6:3 as the lane hit indicators (R2).
//
// Purely combinational, so there is no clock and no reset here -- and hence
// none of the X-initialisation concerns in docs/SIMULATOR_GOTCHAS.md apply.
//
// Five tests, in order:
//   1. no switch set -> level 00, no indicator lit
//   2. each switch alone -> its own level and its own LED
//   3. priority: SW7 beats SW8 beats SW9, exhaustively over SW9:SW7
//   4. at most one indicator LED is ever lit
//   5. the unrelated switches SW6:SW0 never affect the outputs

module level_select_tb;

    reg  [9:0] SW;
    wire [2:0] level_led;   // {LEDR9, LEDR8, LEDR7}
    wire [1:0] level;

    level_select DUT (
        .SW        (SW),
        .level_led (level_led),
        .level     (level)
    );

    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, level_select_tb);
        end
    end

    // Expected outputs, written from the requirement rather than copied from
    // the DUT: highest priority wins, SW7 first.
    function [1:0] expect_level(input sw7, input sw8, input sw9);
        if (sw7)      expect_level = 2'b11;   // high
        else if (sw8) expect_level = 2'b10;   // medium
        else if (sw9) expect_level = 2'b01;   // low
        else          expect_level = 2'b00;   // none selected
    endfunction

    function [2:0] expect_leds(input sw7, input sw8, input sw9);
        // {LEDR9, LEDR8, LEDR7}
        if (sw7)      expect_leds = 3'b001;
        else if (sw8) expect_leds = 3'b010;
        else if (sw9) expect_leds = 3'b100;
        else          expect_leds = 3'b000;
    endfunction

    integer c, k;
    reg sw7, sw8, sw9;
    reg [2:0] got_leds;

    // Applies one SW9:SW7 combination and checks both outputs.
    task check_combo(input [2:0] sel, input [6:0] others, input [80*8:1] label);
        begin
            SW = {sel, others};      // SW[9:7] = sel, SW[6:0] = others
            #5;
            sw9 = sel[2]; sw8 = sel[1]; sw7 = sel[0];
            got_leds = {level_led[2], level_led[1], level_led[0]};

            if (level !== expect_level(sw7, sw8, sw9))
                $fatal(1, "FAIL %0s: SW9:SW7=%b gave level=%b, expected %b",
                       label, sel, level, expect_level(sw7, sw8, sw9));

            if (got_leds !== expect_leds(sw7, sw8, sw9))
                $fatal(1, "FAIL %0s: SW9:SW7=%b gave level_led=%b, expected %b",
                       label, sel, got_leds, expect_leds(sw7, sw8, sw9));

            // At most one indicator may be lit, whatever the input.
            if (got_leds !== 3'b000 &&
                got_leds !== 3'b001 && got_leds !== 3'b010 && got_leds !== 3'b100)
                $fatal(1, "FAIL %0s: more than one level LED lit (%b)", label, got_leds);
        end
    endtask

    initial begin : test_cases

        // --- Test 1: nothing selected -----------------------------------
        check_combo(3'b000, 7'b0, "test 1");
        $display("PASS test 1: no switch set gives level 00 and no LED");


        // --- Test 2: each switch on its own ------------------------------
        check_combo(3'b001, 7'b0, "test 2 (SW7 high)");
        check_combo(3'b010, 7'b0, "test 2 (SW8 medium)");
        check_combo(3'b100, 7'b0, "test 2 (SW9 low)");
        $display("PASS test 2: each switch alone selects its own level and LED");


        // --- Test 3: priority, exhaustively over SW9:SW7 -----------------
        // Only 8 combinations, so check all of them rather than sampling.
        // This covers the overlaps (SW7+SW8, SW7+SW9, SW8+SW9, all three)
        // that the priority chain exists to resolve.
        for (c = 0; c < 8; c = c + 1)
            check_combo(c[2:0], 7'b0, "test 3");
        $display("PASS test 3: SW7 > SW8 > SW9 priority holds for all 8 combinations");


        // --- Test 4: at most one indicator lit, ever ---------------------
        // The module no longer drives the whole LEDR bus -- it exports three
        // bits and piano_tiles_top assembles LEDR, so that LEDR6:3 are free
        // for the lane hit indicators spec 2.1 fixes there. What still has to
        // hold is that these three are one-hot: two level LEDs lit at once
        // would make the demo's "selected level clearly indicated" ambiguous.
        for (c = 0; c < 8; c = c + 1) begin
            SW = {c[2:0], 7'b0};
            #5;
            if (level_led !== 3'b000 && level_led !== 3'b001 &&
                level_led !== 3'b010 && level_led !== 3'b100)
                $fatal(1, "FAIL test 4: SW9:SW7=%b lit %b -- more than one level LED",
                       c[2:0], level_led);
        end
        $display("PASS test 4: at most one level indicator is ever lit");


        // --- Test 5: the other switches are ignored ----------------------
        // SW6:SW0 are used by other parts of the design (SW0 is the game
        // reset). Changing them must not disturb the level or its LEDs.
        for (c = 0; c < 8; c = c + 1) begin
            for (k = 0; k < 8; k = k + 1) begin
                // A different SW6:SW0 pattern each pass, including SW0 set.
                check_combo(c[2:0], k[6:0] ^ 7'b1010101, "test 5");
            end
        end
        $display("PASS test 5: SW6:SW0 do not affect the level or its LEDs");


        $display("ALL TESTS PASSED: level_select_tb");
        $finish;
    end

endmodule
