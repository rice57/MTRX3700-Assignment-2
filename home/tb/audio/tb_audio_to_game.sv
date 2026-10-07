`timescale 1ns/1ps
/*
 *  tb_audio_to_game.sv -- self-checking test of audio_to_game: classifier results (FFT clock) in, one
 *  vowel_valid pulse per sung note (game clock) out.
 *
 *  The classifier gives a result every frame, also while the gate is closed (then with reject = 1). The game
 *  treats every vowel_valid as a press, so audio_to_game must give exactly one per note. The bench plays
 *  "frames" (one result_valid pulse every FRAME clocks) and expects:
 *    - nothing while the gate is closed, even for results that are not rejected,
 *    - nothing for rejected results,
 *    - one pulse once CONFIRM results that are not rejected have arrived since the gate opened, carrying the
 *      result of that frame, and nothing more until the gate has closed again,
 *    - a gate that closes before CONFIRM results starts the count again.
 *  Each expected pulse is queued when the confirming frame is sent; the monitor (game clock) checks every
 *  pulse against the queue, that it lasts one clock, and that it arrives within 20 game clocks.
 *  A second copy with CONFIRM = 1 checks the case where a single good result sends at once.
 */
module tb_audio_to_game;
    localparam int CONFIRM = 3;
    localparam int FRAME   = 200;                     // FFT clocks between results (85 ms on the board)

    logic clk_a = 1'b0, clk_g = 1'b0;
    always #27.1265 clk_a = ~clk_a;                    // 18.432 MHz
    always #20      clk_g = ~clk_g;                    // 25 MHz
    logic reset_a = 1'b1, reset_g = 1'b1;

    logic       voice_active = 1'b0, result_valid = 1'b0, reject = 1'b0;
    logic [1:0] result = '0;
    logic [1:0] vowel;
    logic       vowel_valid;

    audio_to_game #(.CONFIRM(CONFIRM)) dut (
        .clk_a(clk_a), .reset_a(reset_a),
        .voice_active(voice_active), .result_valid(result_valid), .reject(reject), .result(result),
        .clk_g(clk_g), .reset_g(reset_g),
        .vowel(vowel), .vowel_valid(vowel_valid));

    // A second copy with CONFIRM = 1: there the first good result sends at once, so only the voice_active
    // term stops a result that arrives while the gate is closed. It must give one pulse per note that has at
    // least one good frame: 6 in the sequence below (two in step 5, before and after the reset).
    logic [1:0] vowel1;
    logic       vowel_valid1;
    int         ngot1 = 0;
    audio_to_game #(.CONFIRM(1)) dut1 (
        .clk_a(clk_a), .reset_a(reset_a),
        .voice_active(voice_active), .result_valid(result_valid), .reject(reject), .result(result),
        .clk_g(clk_g), .reset_g(reset_g),
        .vowel(vowel1), .vowel_valid(vowel_valid1));
    always @(posedge clk_g) if (!reset_g && vowel_valid1) ngot1++;

    // ---------------------------------------------------------------- expected pulses
    logic [1:0] exp_vowel [0:15];
    realtime    exp_time  [0:15];
    int nexp = 0, ngot = 0;

    task automatic frame(input logic [1:0] r, input logic rej, input logic expect_pulse);
        @(negedge clk_a);
        result = r; reject = rej; result_valid = 1'b1;
        if (expect_pulse) begin exp_vowel[nexp] = r; exp_time[nexp] = $realtime; nexp++; end
        @(negedge clk_a);
        result_valid = 1'b0;
        repeat (FRAME - 1) @(negedge clk_a);
    endtask

    task automatic gate(input logic open);
        @(negedge clk_a);
        voice_active = open;
        repeat (FRAME / 2) @(negedge clk_a);
    endtask

    // ---------------------------------------------------------------- monitor (game clock)
    logic prev = 1'b0;
    always @(posedge clk_g) begin
        if (!reset_g) begin
            if (vowel_valid && prev) $fatal(1, "vowel_valid high for more than one game clock");
            if (vowel_valid) begin
                if (ngot >= nexp)
                    $fatal(1, "unexpected vowel_valid (vowel %0d) at %0t: %0d pulse(s) expected so far", vowel, $time, nexp);
                if (vowel !== exp_vowel[ngot])
                    $fatal(1, "pulse %0d: vowel = %0d, expected %0d", ngot, vowel, exp_vowel[ngot]);
                if ($realtime - exp_time[ngot] > 20 * 40.0)
                    $fatal(1, "pulse %0d arrived %0.0f ns after its frame (limit 800 ns)", ngot, $realtime - exp_time[ngot]);
                ngot++;
            end
            prev = vowel_valid;
        end
    end

    initial begin
        repeat (5) @(negedge clk_a);
        reset_a = 1'b0;
        @(negedge clk_g) reset_g = 1'b0;
        repeat (5) @(negedge clk_a);

        // 1. gate closed: nothing, even for results that are not rejected
        repeat (4) frame(2'd3, 1'b0, 1'b0);
        repeat (2) frame(2'd3, 1'b1, 1'b0);

        // 2. a note on lane 2: rejected frames do not count; the 3rd good frame sends it; then nothing more
        gate(1'b1);
        frame(2'd2, 1'b1, 1'b0);
        frame(2'd2, 1'b0, 1'b0);
        frame(2'd2, 1'b1, 1'b0);
        frame(2'd2, 1'b0, 1'b0);
        frame(2'd2, 1'b0, 1'b1);                               // 3rd good frame: one pulse, vowel 2
        frame(2'd2, 1'b0, 1'b0);
        frame(2'd1, 1'b0, 1'b0);                               // the vowel changes while held: still nothing
        frame(2'd1, 1'b0, 1'b0);
        gate(1'b0);
        repeat (2) frame(2'd0, 1'b1, 1'b0);

        // 3. the next note, lane 1
        gate(1'b1);
        frame(2'd1, 1'b0, 1'b0);
        frame(2'd1, 1'b0, 1'b0);
        frame(2'd1, 1'b0, 1'b1);
        gate(1'b0);

        // 4. a note too short to count, then a real one: the count starts again
        gate(1'b1);
        frame(2'd3, 1'b0, 1'b0);
        frame(2'd3, 1'b0, 1'b0);
        gate(1'b0);
        frame(2'd3, 1'b1, 1'b0);
        gate(1'b1);
        frame(2'd0, 1'b0, 1'b0);
        frame(2'd0, 1'b0, 1'b0);
        frame(2'd0, 1'b0, 1'b1);                               // vowel 0 (the result of this frame)
        frame(2'd0, 1'b0, 1'b0);
        gate(1'b0);

        // 5. a reset in the middle of a note re-arms it
        gate(1'b1);
        frame(2'd3, 1'b0, 1'b0);
        @(negedge clk_a) reset_a = 1'b1;
        repeat (3) @(negedge clk_a);
        reset_a = 1'b0;
        frame(2'd3, 1'b0, 1'b0);
        frame(2'd3, 1'b0, 1'b0);
        frame(2'd3, 1'b0, 1'b1);
        gate(1'b0);

        repeat (50) @(negedge clk_g);
        if (ngot != nexp) $fatal(1, "%0d vowel_valid pulses, expected %0d", ngot, nexp);
        if (ngot1 != 6)   $fatal(1, "CONFIRM = 1 copy: %0d pulses, expected 6 (one per note with a good frame)", ngot1);
        $display("%0d notes, %0d pulses, vowels %0d %0d %0d %0d", nexp, ngot, exp_vowel[0], exp_vowel[1], exp_vowel[2], exp_vowel[3]);
        $display("ALL TESTS PASSED: audio_to_game");
        $finish;
    end

    initial begin
        #(64'd20_000_000);
        $fatal(1, "timeout");
    end
endmodule
