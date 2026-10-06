`timescale 1ns/1ps
/*
 *  tb_game_test_io.sv -- self-checking test for game_test_io (the button "voice" of Step 5).
 *  Checks: exactly one vowel_valid pulse per KEY1 press, one clock long, starting at the second
 *  clock edge after the button goes down (2 synchroniser flops), carrying the SW9-8 value; none while the
 *  button is held, none on release, none during reset; four presses with the four vowels.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: game_test_io at the end.
 */
module tb_game_test_io;
    logic clk = 1'b0;
    always #20 clk = ~clk;
    logic reset = 1'b1, key_sing_n = 1'b1;
    logic [1:0] sw_vowel = '0, vowel;
    logic vowel_valid;
    game_test_io dut (.clk, .reset, .sw_vowel, .key_sing_n, .vowel, .vowel_valid);

    int pulses = 0;
    always @(posedge clk) if (vowel_valid) pulses++;

    task automatic press(input logic [1:0] v, input int hold);
        int n_before, edges;
        sw_vowel = v;
        repeat (4) @(negedge clk);
        n_before = pulses;
        key_sing_n = 1'b0;                               // between edges, as a person would
        // expected: low after edge 1, high for exactly one clock after edge 2, low after edge 3
        for (edges = 1; edges <= 3; edges++) begin
            @(negedge clk);
            if (vowel_valid !== (edges == 2))
                $fatal(1, "FAIL: vowel_valid = %b after edge %0d of the press, expected %b", vowel_valid, edges, edges == 2);
            if (edges == 2 && vowel !== v) $fatal(1, "FAIL: pulse carried vowel %0d, expected %0d", vowel, v);
        end
        repeat (hold) @(negedge clk);
        if (pulses != n_before + 1) $fatal(1, "FAIL: %0d pulses while held, expected 1", pulses - n_before);
        key_sing_n = 1'b1;
        repeat (6) @(negedge clk);
        if (pulses != n_before + 1) $fatal(1, "FAIL: a pulse on release");
    endtask

    initial begin
        #1;
        repeat (3) @(negedge clk);
        key_sing_n = 1'b0; repeat (5) @(negedge clk); key_sing_n = 1'b1;   // pressed during reset
        repeat (5) @(negedge clk);
        if (pulses != 0) $fatal(1, "FAIL: a pulse during reset");
        reset = 1'b0;
        repeat (5) @(negedge clk);
        if (pulses != 0) $fatal(1, "FAIL: a pulse after reset with the button up");
        press(2'd0, 20); press(2'd1, 3); press(2'd2, 50); press(2'd3, 1);
        $display("  4 presses, 4 pulses, each with its vowel");
        $display("ALL TESTS PASSED: game_test_io");
        $finish;
    end
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_game_test_io.vcd");
        $dumpvars(0, tb_game_test_io);
    end
endmodule
