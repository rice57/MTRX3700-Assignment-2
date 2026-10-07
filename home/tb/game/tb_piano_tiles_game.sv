`timescale 1ns/1ps
/*
 *  tb_piano_tiles_game.sv -- self-checking test for the A1 game inside A2 (piano_tiles_game), with
 *  short timings: beat (tick) every 24 clocks, perfect window 6 clocks, flash 8 clocks.
 *
 *  Vowels are "sung" (mostly the right lane at a random point in its window, plus random
 *  noise vowels) for 200,000 clocks (about 8,000 beats), and every clock
 *  the testbench checks:
 *    A2 rule  at most one lane is in its hit window
 *             no two lanes that are counting down show the same count (so they can never reach 0
 *             together)
 *             a note only appears 3 clocks after a tick (the scheduler spawns on the clock after
 *             a tick; the lane loads one clock later) and only one note appears per beat
 *             a lane only enters its window on the clock after a tick
 *    A1 rules (through the vowel input; lane i = vowel i), from the lane states the testbench sees:
 *             right vowel in the window       -> perfect if within PERFECT clocks of the window
 *                                                opening, else hit; on that lane only
 *             right vowel while counting down -> miss on that lane (the note is forfeited)
 *             right vowel on an idle lane     -> miss
 *             window ends with no right vowel -> miss on the tick that closes it
 *             and the score shown on score_tens/ones is the testbench's own running total with
 *             A1's multiplier (x2 after 4 notes in a row, x4 after 8, any miss back to x1),
 *             saturating at 99, two clocks behind the scoring pulse.
 *  Then lanes_valid drops: every lane goes blank and the score clears.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: piano_tiles_game at the end.
 */
module tb_piano_tiles_game;
    localparam int TICK = 24, PERFECT = 6, PULSE = 8, CYCLES = 200_000;

    logic clk = 1'b0;
    always #20 clk = ~clk;

    logic reset = 1'b1, lanes_valid = 1'b1, vowel_valid = 1'b0;
    logic [1:0] vowel = '0;
    logic [15:0] lane_digit;
    logic [3:0]  lane_blank, lane_window, hit_led, perfect_led, hit, perfect, miss;
    logic [3:0]  score_tens, score_ones;
    logic [1:0]  mult_state;
    logic        tick;

    piano_tiles_game #(.CLKS_PER_TICK(TICK), .CLKS_PER_PULSE(PULSE), .PERFECT_CYCLES(PERFECT)) dut (
        .clk, .reset, .lanes_valid, .vowel, .vowel_valid,
        .lane_digit, .lane_blank, .lane_window, .hit_led, .perfect_led,
        .score_tens, .score_ones, .mult_state, .tick, .hit, .perfect, .miss);

    function automatic int digit(input int l);
        return int'(lane_digit[4*l +: 4]);
    endfunction

    // ---- the testbench's own record of the last few clocks ----
    bit  tick_h [0:3];                    // tick_h[k]: tick was high k clocks ago (0 = this clock)
    int  win_age [0:3];                   // clocks each lane has been in its window
    bit  blank_q [0:3], window_q [0:3];
    int  m_score = 0, streak = 0, mult = 1;
    int  score_h [0:2];                   // the model's score, now and 1, 2 clocks ago
    // expected scoring pulse per lane next clock: -1 none, 0 hit, 1 perfect, 2 miss
    int  exp_kind [0:3];
    int  saw_x4 = 0, saw_99 = 0, mult_q = 1;
    int  notes = 0, hits = 0, perfects = 0, misses = 0, ticks = 0, spawned_this_beat = 0;

    // one clock of scoring pulses (A1 score_unit rules: all lanes summed at the current multiplier;
    // any miss that clock resets the streak, but a hit on another lane still pays)
    task automatic score_clock(input int n_hit, input int n_perf, input bit any_miss);
        int pts;
        pts = (n_hit * 1 + n_perf * 3) * mult;
        if (pts != 0) m_score = (m_score + pts > 99) ? 99 : m_score + pts;
        if (any_miss) begin streak = 0; mult = 1; end
        else if (n_hit + n_perf != 0) begin
            streak = (streak + n_hit + n_perf > 8) ? 8 : streak + n_hit + n_perf;
            mult = (streak >= 8) ? 4 : (streak >= 4) ? 2 : 1;
        end
    endtask

    always @(negedge clk) if (!reset && lanes_valid) begin
        int n_win;
        // -------- history --------
        for (int k = 3; k > 0; k--) tick_h[k] = tick_h[k-1];
        tick_h[0] = tick;
        if (tick) begin ticks++; spawned_this_beat = 0; end

        // -------- A2: one window at a time; counting lanes all different --------
        n_win = 0;
        for (int l = 0; l < 4; l++) n_win += int'(lane_window[l]);
        if (n_win > 1) $fatal(1, "FAIL: %0d lanes in their hit window together (window %b)", n_win, lane_window);
        for (int a = 0; a < 4; a++)
            for (int b = a + 1; b < 4; b++)
                if (!lane_blank[a] && !lane_blank[b] && digit(a) != 0 && digit(a) == digit(b))
                    $fatal(1, "FAIL: lanes %0d and %0d both counting at %0d", a, b, digit(a));

        // -------- spawn and arrival timing --------
        for (int l = 0; l < 4; l++) begin
            if (blank_q[l] && !lane_blank[l] && !lane_window[l]) begin            // a note appeared
                if (!tick_h[3]) $fatal(1, "FAIL: note on lane %0d appeared, but not 3 clocks after a tick", l);
                spawned_this_beat++; notes++;
                if (spawned_this_beat > 1) $fatal(1, "FAIL: two notes appeared in one beat");
            end
            if (!window_q[l] && lane_window[l] && !tick_h[1])
                $fatal(1, "FAIL: lane %0d entered its window not on a tick", l);
            win_age[l] = lane_window[l] ? (window_q[l] ? win_age[l] + 1 : 0) : 0;
        end

        // -------- the scoring pulse expected from last clock's press --------
        mult_q = mult;                    // score_unit's mult_state is one clock behind the pulses
        begin
            int nh, np; bit am;
            nh = 0; np = 0; am = 0;
            for (int l = 0; l < 4; l++) begin
                bit e_hit, e_perf, e_miss;
                e_hit  = exp_kind[l] == 0;
                e_perf = exp_kind[l] == 1;
                e_miss = exp_kind[l] == 2;
                if (hit[l] !== e_hit || perfect[l] !== e_perf || miss[l] !== e_miss)
                    $fatal(1, "FAIL: lane %0d pulses hit %b perfect %b miss %b, expected %b %b %b",
                           l, hit[l], perfect[l], miss[l], e_hit, e_perf, e_miss);
                nh += int'(e_hit); np += int'(e_perf); am |= e_miss;
                hits += int'(e_hit); perfects += int'(e_perf); misses += int'(e_miss);
            end
            score_clock(nh, np, am);
        end

        if (mult_state == 2'b10) saw_x4++;
        if (score_tens == 4'd9 && score_ones == 4'd9) saw_99++;
        if (mult_state != ((mult_q == 4) ? 2'b10 : (mult_q == 2) ? 2'b01 : 2'b00))
            $fatal(1, "FAIL: multiplier shows %b, expected x%0d", mult_state, mult_q);
        // -------- score on the display: two clocks behind --------
        score_h[2] = score_h[1]; score_h[1] = score_h[0]; score_h[0] = m_score;
        if (int'(score_tens) * 10 + int'(score_ones) != score_h[2])
            $fatal(1, "FAIL: score shows %0d%0d, expected %0d", score_tens, score_ones, score_h[2]);

        // -------- drive this clock's press (sampled at the next edge) and predict its result --------
        // a mostly good singer: sings the lane in its window (at a random moment in it), plus
        // occasional random vowels that land early, late or on empty lanes
        vowel_valid = ($urandom % 40) == 0;
        vowel = 2'($urandom);
        for (int l = 0; l < 4; l++)
            if (lane_window[l] && ($urandom % 5) == 0) begin vowel_valid = 1'b1; vowel = 2'(l); end
        for (int l = 0; l < 4; l++) begin
            exp_kind[l] = -1;
            if (vowel_valid && int'(vowel) == l) begin
                if (lane_window[l])                              // S_ZERO: the hit window
                    exp_kind[l] = (win_age[l] < PERFECT) ? 1 : 0;
                else if (!lane_blank[l])                         // S_COUNT: early, note forfeited
                    exp_kind[l] = 2;
                else if (dut.lane_busy[l])                       // S_RESOLVE: one clock, ignored
                    exp_kind[l] = -1;
                else if (dut.spawn_enable[l])                    // S_IDLE, spawning now: spawn wins
                    exp_kind[l] = -1;
                else                                             // S_IDLE: press on a blank lane
                    exp_kind[l] = 2;
            end else if (lane_window[l] && tick)                 // window closes unplayed: miss
                exp_kind[l] = 2;
        end
        for (int l = 0; l < 4; l++) begin blank_q[l] = lane_blank[l]; window_q[l] = lane_window[l]; end
    end

    initial begin
        for (int l = 0; l < 4; l++) begin blank_q[l] = 1; window_q[l] = 0; win_age[l] = 0; tick_h[l] = 0; exp_kind[l] = -1; end
        score_h = '{0, 0, 0};
        #1;
        repeat (3) @(negedge clk);
        reset = 1'b0;
        repeat (CYCLES) @(negedge clk);
        if (notes < ticks / 3) $fatal(1, "FAIL: only %0d notes in %0d beats", notes, ticks);
        if (perfects < 100 || hits < 100 || misses < 100 || saw_x4 == 0 || saw_99 == 0)
            $fatal(1, "FAIL: weak coverage: perfect %0d hit %0d miss %0d, x4 seen %0d, 99 seen %0d",
                   perfects, hits, misses, saw_x4, saw_99);
        $display("  %0d beats, %0d notes, %0d perfect, %0d hit, %0d miss; never two lanes in the window",
                 ticks, notes, perfects, hits, misses);
        // lanes lost: the game clears
        @(negedge clk) begin lanes_valid = 1'b0; vowel_valid = 1'b0; end
        repeat (4) @(negedge clk);
        if (lane_blank !== 4'b1111 || score_tens !== 4'd0 || score_ones !== 4'd0)
            $fatal(1, "FAIL: with no lanes, blank %b score %0d%0d", lane_blank, score_tens, score_ones);
        $display("ALL TESTS PASSED: piano_tiles_game");
        $finish;
    end
    initial begin #100ms; $fatal(1, "FAIL: timeout"); end

    logic unused_tb;
    assign unused_tb = ^{hit_led, perfect_led, mult_state};

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_piano_tiles_game.vcd");
        $dumpvars(0, tb_piano_tiles_game);
    end
endmodule
