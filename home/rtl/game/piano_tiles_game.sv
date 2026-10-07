`timescale 1ns/1ps
/*
 *  piano_tiles_game.sv -- the Assignment 1 game, as used in Assignment 2.
 *
 *  This is A1's piano_tiles_top with the board-specific parts taken out, so the same game modules
 *  run unchanged inside the A2 design:
 *      tick_gen, rng, lane_fsm (x4), pulse_stretch (x4), score_unit (+ bcd_encoder)   unchanged
 *      note_scheduler                                                                  changed (see its header):
 *                                                              at most one lane in its hit window
 *  Removed from A1's top: debounce (the hit is now a vowel, not a button), level_select (the level
 *  is a parameter; A2 has no level switches), the HEX/LED wiring (A2 draws the game on the screen).
 *
 *  Clock: the 25 MHz pixel clock (A1 ran at 50 MHz), so every cycle count is half of A1's for the
 *  same time. Defaults:
 *      CLKS_PER_TICK  21,428,571 = 857 ms = two beats at 140 BPM (A1's tempo)
 *      CLKS_PER_PULSE  7,500,000 = 300 ms hit flash
 *      PERFECT_CYCLES  6,250,000 = 250 ms perfect window (at the start of the hit window)
 *  A lane's hit window is S_ZERO: from the tick its count reaches 0 until the next tick (857 ms).
 *  It must be longer than the classifier's decision time; CLKS_PER_TICK sets it.
 *
 *  The hit: lane i is "pressed" when the classifier names vowel i (0 ee, 1 ah, 2 oo, 3 aw):
 *      press[i] = vowel_valid && vowel == i
 *  and lane_fsm applies A1's rules unchanged: right vowel in the window scores (perfect if inside
 *  the first PERFECT_CYCLES), a press while counting down forfeits the note (A1 R11), a press on a
 *  blank lane breaks the multiplier.
 *
 *  The game is held in reset while lanes_valid is 0 (no lanes found yet, or after KEY0), so notes
 *  only ever appear on keys the image side has found.
 */
module piano_tiles_game #(
    parameter int        CLKS_PER_TICK  = 21_428_571,
    parameter int        CLKS_PER_PULSE = 7_500_000,
    parameter int        PERFECT_CYCLES = 6_250_000,
    parameter int        BASE           = 1,
    parameter int        PERFECT_BONUS  = 3,
    parameter int        MAX_SCORE      = 99,
    parameter logic [1:0] LEVEL         = 2'b01,       // A1 rng: 01 easy (4-7), 10 medium (3-5), 11 hard (2-4)
    parameter logic [3:0] EASY_MIN = 4'd4, EASY_MAX = 4'd7,
    parameter logic [3:0] MED_MIN  = 4'd3, MED_MAX  = 4'd5,
    parameter logic [3:0] HARD_MIN = 4'd2, HARD_MAX = 4'd4
) (
    input  logic        clk,                 // pixel clock
    input  logic        reset,
    input  logic        lanes_valid,         // from video_side
    input  logic [1:0]  vowel,               // classifier result, pixel clock
    input  logic        vowel_valid,         // one clock per classification
    // per lane, lane i in bits [i] / [4i +: 4]: lane_fsm's own outputs
    output logic [15:0] lane_digit,          // countdown digit (0 in the hit window)
    output logic [3:0]  lane_blank,          // 1 = no note on the lane
    output logic [3:0]  lane_window,         // 1 = the lane is in its hit window (at most one bit set)
    output logic [3:0]  hit_led,             // pulse_stretch: ~300 ms after a hit or perfect on the lane
    output logic [3:0]  perfect_led,         // ... after a perfect
    // score
    output logic [3:0]  score_tens,
    output logic [3:0]  score_ones,
    output logic [1:0]  mult_state,          // 00 x1, 01 x2, 10 x4
    output logic        tick,                // the beat (for testbenches and LEDs)
    output logic [3:0]  hit, perfect, miss   // lane_fsm's one-clock scoring pulses
);
    logic rst;
    assign rst = reset | ~lanes_valid;

    // ---- Shared beat tick (R6) ----
    tick_gen #(.TICK_CYCLES(CLKS_PER_TICK)) beat_timer (.clk, .reset(rst), .tick);

    // ---- Randomness: rng, level-scaled internally ----
    logic [3:0] random_value;
    rng #(
        .SEED(10'b1111101111),
        .EASY_MIN(EASY_MIN), .EASY_MAX(EASY_MAX),
        .MED_MIN(MED_MIN),   .MED_MAX(MED_MAX),
        .HARD_MIN(HARD_MIN), .HARD_MAX(HARD_MAX)
    ) spawn_rng (.clk, .rst, .level(LEVEL), .random_value);

    // ---- Scheduler (changed for A2: one lane in its hit window at a time) ----
    logic [3:0] lane_busy, spawn_enable, spawn_value;
    note_scheduler #(.NUM_LANES(4)) scheduler_inst (
        .clk, .rst, .tick,
        .lane_busy, .lane_blank, .lane_digit,
        .random_value, .spawn_enable, .spawn_value);

    // ---- The four lanes ----
    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : lanes
            logic press;
            assign press = vowel_valid && (vowel == 2'(i));

            lane_fsm lane_inst (
                .clk, .rst, .tick, .press,
                .spawn_en(spawn_enable[i]), .spawn_val(spawn_value),
                .perfect_cycles(26'(PERFECT_CYCLES)),
                .busy(lane_busy[i]), .digit(lane_digit[4*i +: 4]), .blank(lane_blank[i]),
                .hit(hit[i]), .perfect(perfect[i]), .miss(miss[i]));

            pulse_stretch #(.LEN_CYCLES(CLKS_PER_PULSE)) hit_flash (
                .clk, .rst,
                .trig_hit(hit[i]), .trig_perfect(perfect[i]),
                .out_lane(hit_led[i]), .out_perfect(perfect_led[i]));

            assign lane_window[i] = !lane_blank[i] && (lane_digit[4*i +: 4] == 4'd0);
        end
    endgenerate

    // ---- Score + multiplier ----
    score_unit #(.BASE(BASE), .PERFECT_BONUS(PERFECT_BONUS), .MAX_SCORE(MAX_SCORE)) score_inst (
        .clk, .rst, .hit, .perfect, .miss, .score_tens, .score_ones, .mult_state);
endmodule
