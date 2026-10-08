`timescale 1ns/1ps
/*
 *  step6_top.sv -- board test for Step 6: the game drawn on the screen (view 0), played with buttons.
 *
 *  View 0 (SW2-1 = 0) is the game: notes light their keys and brighten every beat, the key turns
 *  red in its hit window, flashes green on a hit (gold on a perfect), and the score and multiplier
 *  are in the box at the top right. Views 1-3 as before.
 *  The HEX / LEDs still show A1's layout so the screen can be checked against them (test use only:
 *  in the final design HEX and LEDR belong to the audio side):
 *      HEX3-0   lane 3..0 countdown (blank = no note; 0 = hit window, at most one lane at a time)
 *      HEX5-4   score 00-99                     LEDR6-3  lane 3..0 hit flash (~300 ms)
 *      LEDR2-1  multiplier 00 x1, 01 x2, 10 x4  LEDR0    perfect flash
 *      LEDR9    lanes found (the game runs)     LEDR8    beat (flashes on each tick)
 *      LEDR7    a hit window is open
 *
 *  Controls:   KEY0   reset          SW2-1 view       SW4-3 picture      SW5 detector
 *              SW9-8  vowel to sing (0 ee, 1 ah, 2 oo, 3 aw) = lane 0..3     KEY1  sing it
 */
module step6_top (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    input  logic [9:0] SW,
    output logic [9:0] LEDR,
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    output logic [7:0] VGA_R,
    output logic [7:0] VGA_G,
    output logic [7:0] VGA_B,
    output logic       VGA_CLK,
    output logic       VGA_HS,
    output logic       VGA_VS,
    output logic       VGA_BLANK_N,
    output logic       VGA_SYNC_N
);
    // ---- Step 1: clocks, resets, view switch ----
    logic clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;
    clocks_resets u_clocks (
        .clock_50(CLOCK_50), .key0_n(KEY[0]), .sw_view(SW[2:1]),
        .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    // ---- the vowel (buttons for now; Step 7 brings it from the audio side) ----
    logic [1:0] vowel;
    logic       vowel_valid;
    game_test_io u_io (.clk(clk_p), .reset(reset_p), .sw_vowel(SW[9:8]), .key_sing_n(KEY[1]),
                       .vowel, .vowel_valid);

    // ---- Steps 2 to 6: the video and the game ----
    logic [29:0] data;
    logic        sop, eop, valid, ready;
    logic        results_valid, lanes_valid, updated_seen;
    logic [5:0]  edge_count;
    logic [15:0] lane_digit;
    logic [3:0]  lane_blank, lane_window, hit_led, perfect_led;
    logic [3:0]  score_tens, score_ones;
    logic [1:0]  mult_state;
    logic        tick;
    step6_video u_video (
        .clk_a, .reset_a, .clk_p, .reset_p,
        .sw_img(SW[4:3]), .sw_sobel(SW[5]), .key_n(3'b111), .sw_thr(1'b0), .view_sel,   // KEY1 sings here: thresholds stay at the defaults
        .data, .sop, .eop, .valid, .ready,
        .results_valid, .lanes_valid, .edge_count, .updated_seen,
        .vowel, .vowel_valid,
        .lane_digit, .lane_blank, .lane_window, .hit_led, .perfect_led,
        .score_tens, .score_ones, .mult_state, .tick);

    vga_sink u_vga (
        .clk_clk                     (clk_p),
        .reset_reset_n               (~reset_p),
        .video_in_data               (data),
        .video_in_startofpacket      (sop),
        .video_in_endofpacket        (eop),
        .video_in_valid              (valid),
        .video_in_ready              (ready),
        .vga_CLK                     (VGA_CLK),
        .vga_HS                      (VGA_HS),
        .vga_VS                      (VGA_VS),
        .vga_BLANK                   (VGA_BLANK_N),
        .vga_SYNC                    (VGA_SYNC_N),
        .vga_R                       (VGA_R),
        .vga_G                       (VGA_G),
        .vga_B                       (VGA_B)
    );

    // ---- A1's displays ----
    seven_seg hex0 (.bcd(lane_digit[3:0]),   .blank(lane_blank[0]), .segments(HEX0));
    seven_seg hex1 (.bcd(lane_digit[7:4]),   .blank(lane_blank[1]), .segments(HEX1));
    seven_seg hex2 (.bcd(lane_digit[11:8]),  .blank(lane_blank[2]), .segments(HEX2));
    seven_seg hex3 (.bcd(lane_digit[15:12]), .blank(lane_blank[3]), .segments(HEX3));
    seven_seg hex4 (.bcd(score_ones), .blank(1'b0), .segments(HEX4));
    seven_seg hex5 (.bcd(score_tens), .blank(1'b0), .segments(HEX5));

    // the beat, held for 0.1 s so it can be seen
    logic [21:0] beat_t;
    always_ff @(posedge clk_p)
        if (reset_p)          beat_t <= '0;
        else if (tick)        beat_t <= 22'd2_500_000;
        else if (beat_t != 0) beat_t <= beat_t - 1'b1;

    assign LEDR = {lanes_valid, (beat_t != 0), (|lane_window), hit_led, mult_state, (|perfect_led)};

    logic unused;
    assign unused = ^{KEY[3:2], SW[7:6], SW[0], results_valid, updated_seen, edge_count, pll_locked};
endmodule
