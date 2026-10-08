`timescale 1ns/1ps
/*
 *  step6_video.sv -- Step 6: Step 4 plus the A1 game (piano_tiles_game), drawn in view 0.
 *  Everything except the VGA sink and the vowel source, so it can be simulated.
 *
 *  Compared with Step 4: the game runs here in the pixel clock (lanes_valid starts it; vowel /
 *  vowel_valid are the hit), and the renderer draws its state on the keys of view 0 (lit keys,
 *  red hit window, hit / perfect flash, the count on the key) plus the score box. The screen's copy
 *  of the game state is taken in vertical blanking, so a frame never shows two game states. The game outputs
 *  also come out for the board's LEDs / HEX while testing. The game timings are parameters so a
 *  testbench can run the game fast.
 *
 *  Outputs for the board LEDs: results_valid, lanes_valid, edge_count and a stretched copy of
 *  results_updated (one pulse per frame at most, so a 1-clock pulse would be invisible).
 */
module step6_video #(
    parameter int H_RES = 640,
    parameter int V_RES = 480,
    parameter int W     = 320,
    parameter int H     = 240,
    parameter int NMAX  = 32,
    parameter int NL    = 4,
    parameter int CLKS_PER_TICK  = 21_428_571,     // the beat: 857 ms at 25 MHz
    parameter int CLKS_PER_PULSE = 7_500_000,      // hit flash: 300 ms
    parameter int PERFECT_CYCLES = 6_250_000,      // perfect: the first 250 ms of the window
    parameter logic [3:0] EASY_MIN = 4'd4,         // the countdown a new note starts from, in beats: min..max
    parameter logic [3:0] EASY_MAX = 4'd7          //   (rng's easy range; a testbench can shorten it)
) (
    input  logic        clk_a,               // CLOCK_50
    input  logic        reset_a,
    input  logic        clk_p,               // 25 MHz pixel clock
    input  logic        reset_p,
    input  logic [1:0]  sw_img,              // SW4-3, raw (video_side synchronises)
    input  logic        sw_sobel,            // SW5, raw (video_side synchronises)
    input  logic [2:0]  key_n,               // {KEY3, KEY2, KEY1}, raw: thresholds default / up / down
    input  logic        sw_thr,              // SW0, raw: which threshold the keys adjust (0 low, 1 high)
    input  logic [1:0]  view_sel,            // SW2-1, synchronised to clk_p
    // Avalon-ST to the VGA sink
    output logic [29:0] data,
    output logic        sop,
    output logic        eop,
    output logic        valid,
    input  logic        ready,
    // results, for the LEDs (all clk_p)
    output logic                     results_valid,
    output logic                     lanes_valid,
    output logic [$clog2(NMAX):0]    edge_count,
    output logic                     updated_seen,  // stretched results_updated: ~0.5 s per pulse
    // the game (all clk_p)
    input  logic [1:0]               vowel,         // 0 ee, 1 ah, 2 oo, 3 aw = lane 0..3
    input  logic                     vowel_valid,   // one clock per classification
    output logic [4*NL-1:0]          lane_digit,
    output logic [NL-1:0]            lane_blank,
    output logic [NL-1:0]            lane_window,
    output logic [NL-1:0]            hit_led,
    output logic [NL-1:0]            perfect_led,
    output logic [3:0]               score_tens,
    output logic [3:0]               score_ones,
    output logic [1:0]               mult_state,
    output logic                     tick
);
    localparam int XW = $clog2(H_RES), YW = $clog2(V_RES), AW = $clog2(W * H), PXW = $clog2(W);

    // ---- the raster ----
    logic [XW-1:0] x, x_next;
    logic [YW-1:0] y, y_next;
    logic          advance, vblank;
    logic [AW-1:0] addr_b;
    video_out #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H)) u_video_out (
        .clk(clk_p), .reset(reset_p), .ready, .valid, .sop, .eop,
        .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b);

    // ---- the partner's side ----
    logic [7:0]          grey;
    logic                results_updated;
    logic [NL*PXW-1:0]   lane_x0, lane_x1;
    logic [NMAX*PXW-1:0] edge_list;
    logic [23:0]         rgb_edges, rgb_profile;
    logic                key_px;
    video_side #(.W(W), .H(H), .H_RES(H_RES), .V_RES(V_RES), .NMAX(NMAX), .NL(NL)) u_video_side (
        .clk_a, .reset_a, .clk_p, .reset_p,
        .sw_img, .sw_sobel, .key_n, .sw_thr,
        .min_gap(PXW'(12)),
        .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b,
        .grey, .results_valid, .results_updated, .lanes_valid, .lane_x0, .lane_x1,
        .edge_count, .edge_list, .thr_lo(), .thr_hi(), .rgb_edges, .rgb_profile, .key_px);

    // ---- the A1 game ----
    logic [NL-1:0] hit, perfect, miss;
    piano_tiles_game #(.CLKS_PER_TICK(CLKS_PER_TICK), .CLKS_PER_PULSE(CLKS_PER_PULSE),
                       .PERFECT_CYCLES(PERFECT_CYCLES), .EASY_MIN(EASY_MIN), .EASY_MAX(EASY_MAX)) u_game (
        .clk(clk_p), .reset(reset_p), .lanes_valid, .vowel, .vowel_valid,
        .lane_digit, .lane_blank, .lane_window, .hit_led, .perfect_led,
        .score_tens, .score_ones, .mult_state, .tick, .hit, .perfect, .miss);

    // ---- the game state the screen shows: copied only in vertical blanking ----
    // The game changes state in the middle of a frame (a beat, a press); copied straight to the
    // screen, a key would be drawn half in one state and half in the next for that one frame.
    // Like the lanes (cdc_latch), the screen's copy changes only while vblank is high, so every frame
    // shows one game state. The copy is at most one frame (16.7 ms) old; the game itself (the hit
    // window, the scoring) always works on the live state.
    logic [4*NL-1:0] s_digit;
    logic [NL-1:0]   s_blank, s_window, s_hit, s_perfect;
    logic [3:0]      s_tens, s_ones;
    logic [1:0]      s_mult;
    always_ff @(posedge clk_p)
        if (reset_p) begin
            s_digit <= '0; s_blank <= '1; s_window <= '0; s_hit <= '0; s_perfect <= '0;
            s_tens  <= '0; s_ones  <= '0; s_mult   <= '0;
        end else if (vblank) begin
            s_digit <= lane_digit;  s_blank <= lane_blank;  s_window <= lane_window;
            s_hit   <= hit_led;     s_perfect <= perfect_led;
            s_tens  <= score_tens;  s_ones  <= score_ones;  s_mult   <= mult_state;
        end

    // ---- views 0 and 3: the renderer ----
    logic [23:0]   rgb_game, rgb_masks;
    logic [NL-1:0] in_lane;
    renderer #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H), .NL(NL)) u_renderer (
        .x, .y, .grey, .key_px, .lanes_valid, .lane_x0, .lane_x1,
        .lane_digit(s_digit), .lane_blank(s_blank), .lane_window(s_window),
        .hit_flash(s_hit), .perfect_flash(s_perfect),
        .score_tens(s_tens), .score_ones(s_ones), .mult_state(s_mult),
        .rgb_game, .rgb_masks, .in_lane);

    view_mux u_view_mux (.view_sel, .rgb_game, .rgb_edges, .rgb_profile, .rgb_masks, .data);

    // ---- LED helper: hold each results_updated pulse for 2^23 clocks (~0.34 s) ----
    logic [22:0] stretch;
    always_ff @(posedge clk_p)
        if (reset_p)              stretch <= '0;
        else if (results_updated) stretch <= '1;
        else if (stretch != '0)   stretch <= stretch - 1'b1;
    assign updated_seen = (stretch != '0);

    logic unused_step6;
    assign unused_step6 = ^{in_lane, edge_list, hit, perfect, miss};
endmodule
