`timescale 1ns/1ps
/*
 *  shine_sing_top.sv -- the A2 top level (Step 7): Audrey's step6_top with the vowel coming from the audio side
 *  instead of the buttons.
 *
 *      clocks_resets    CLOCK_50 = clk_a; video_pll -> 25 MHz clk_p; KEY0 resets, SW2-1 view       (Audrey)
 *      adc_pll          CLOCK_50 -> 18.432 MHz fft_clk, also AUD_XCK (the codec then makes BCLK)
 *      i2c divider      CLOCK_50 / 2500 -> 20 kHz for the codec set-up (a counter: i2c_pll cannot reach 20 kHz)
 *      audio_side       codec, gate, dB, peak bin, features, classifier                  BCLK / fft_clk (Shiyao, Amelia)
 *      audio_to_game    one vowel_valid per sung note, fft_clk -> clk_p                            (Shiyao)
 *      step6_video      video_side + game + renderer + view mux, Avalon-ST out             clk_a / clk_p (Josh, Audrey)
 *      vga_sink         Platform Designer system: VGA controller (quartus/vga_sink.qsys)
 *
 *  Board:   KEY0 reset and re-run key detection    SW2-1 view (0 game, 1 edges, 2 profile, 3 key masks)
 *           SW4-3 picture    SW5 Sobel             HEX5-3 peak bin    HEX2 vowel (dark unless voice && !reject)
 *           HEX1-0 level in dB                     LEDR9-0 envelope bar
 *  The score and multiplier are on the screen (renderer). The HEX / LED drivers run in fft_clk.
 *
 *  Clock-domain crossings at this level: KEY0 into each clock (reset_sync), the vowel event (cdc_latch inside
 *  audio_to_game). The rest are inside the blocks (see their headers).
 */
module shine_sing_top #(
    // The board values. The whole-system testbench overrides them (it cannot wait minutes for a note).
    parameter int CONFIRM        = 3,              // audio_to_game: non-rejected results before a note counts
    parameter int CLKS_PER_TICK  = 21_428_571,     // game timing, pixel clock cycles (step6_video)
    parameter int CLKS_PER_PULSE = 7_500_000,
    parameter int PERFECT_CYCLES = 6_250_000,
    parameter logic [3:0] EASY_MIN = 4'd4,
    parameter logic [3:0] EASY_MAX = 4'd7,
    parameter int TEST_VOWEL     = -1              // audio_side: -1 = the real classifier (simulation hook, see there)
) (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    input  logic [9:0] SW,
    output logic [9:0] LEDR,
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    // VGA
    output logic [7:0] VGA_R,
    output logic [7:0] VGA_G,
    output logic [7:0] VGA_B,
    output logic       VGA_CLK,
    output logic       VGA_HS,
    output logic       VGA_VS,
    output logic       VGA_BLANK_N,
    output logic       VGA_SYNC_N,
    // WM8731 codec
    input  logic       AUD_ADCDAT,
    input  logic       AUD_ADCLRCK,
    input  logic       AUD_BCLK,
    output logic       AUD_XCK,
    output logic       FPGA_I2C_SCLK,
    inout  wire        FPGA_I2C_SDAT
);
    // ---------------------------------------------------------------- clocks and resets
    logic clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;
    clocks_resets u_clocks (
        .clock_50(CLOCK_50), .key0_n(KEY[0]), .sw_view(SW[2:1]),
        .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    // audio clocks (instance names match shine_sing.sdc)
    logic fft_clk, fft_locked, i2c_clk, reset_f;
    adc_pll adc_pll_u (.areset(1'b0), .inclk0(CLOCK_50), .c0(fft_clk), .locked(fft_locked));
    // i2c_pll cannot make 20 kHz on Cyclone V (the fitter builds 1.17 MHz, above the WM8731's 526 kHz I2C limit).
    // Divide CLOCK_50 instead: toggle every 1250 cycles -> 50 MHz / 2500 = 20 kHz.
    logic [10:0] i2c_div   = '0;
    logic        i2c_clk_r = 1'b0;
    always_ff @(posedge CLOCK_50) begin
        if (i2c_div == 11'd1249) begin i2c_div <= '0; i2c_clk_r <= ~i2c_clk_r; end
        else                           i2c_div <= i2c_div + 1'b1;
    end
    assign i2c_clk = i2c_clk_r;
    assign AUD_XCK = fft_clk;
    reset_sync u_reset_f (.clk(fft_clk), .arst_n(KEY[0] & fft_locked), .reset(reset_f));

    // ---------------------------------------------------------------- audio
    logic [9:0] peak_k;
    logic       voice_active, reject, result_valid;
    logic [6:0] level_db;
    logic [9:0] led_bar;
    logic [1:0] result;
    audio_side #(.W(16), .NSamples(1024), .TEST_VOWEL(TEST_VOWEL)) u_audio (
        .fft_clk(fft_clk), .reset_f(reset_f), .i2c_clk(i2c_clk),
        .AUD_BCLK(AUD_BCLK), .AUD_ADCLRCK(AUD_ADCLRCK), .AUD_ADCDAT(AUD_ADCDAT),
        .FPGA_I2C_SCLK(FPGA_I2C_SCLK), .FPGA_I2C_SDAT(FPGA_I2C_SDAT),
        .peak_k(peak_k), .peak_valid(), .mag(), .mag_valid(),
        .voice_active(voice_active), .level_db(level_db), .led_bar(led_bar), .level_updated(),
        .result(result), .confidence(), .reject(reject), .result_valid(result_valid));

    // ---------------------------------------------------------------- the vowel, into the game's clock
    logic [1:0] vowel;
    logic       vowel_valid;
    audio_to_game #(.CONFIRM(CONFIRM)) u_audio_to_game (
        .clk_a(fft_clk), .reset_a(reset_f),
        .voice_active(voice_active), .result_valid(result_valid), .reject(reject), .result(result),
        .clk_g(clk_p), .reset_g(reset_p),
        .vowel(vowel), .vowel_valid(vowel_valid));

    // ---------------------------------------------------------------- video and game
    logic [29:0] data;
    logic        sop, eop, valid, ready;
    step6_video #(.CLKS_PER_TICK(CLKS_PER_TICK), .CLKS_PER_PULSE(CLKS_PER_PULSE), .PERFECT_CYCLES(PERFECT_CYCLES),
                  .EASY_MIN(EASY_MIN), .EASY_MAX(EASY_MAX)) u_video (
        .clk_a, .reset_a, .clk_p, .reset_p,
        .sw_img(SW[4:3]), .sw_sobel(SW[5]), .view_sel,
        .data, .sop, .eop, .valid, .ready,
        .results_valid(), .lanes_valid(), .edge_count(), .updated_seen(),
        .vowel, .vowel_valid,
        .lane_digit(), .lane_blank(), .lane_window(), .hit_led(), .perfect_led(),
        .score_tens(), .score_ones(), .mult_state(), .tick());

    vga_sink u_vga (
        .clk_clk                (clk_p),
        .reset_reset_n          (~reset_p),
        .video_in_data          (data),
        .video_in_startofpacket (sop),
        .video_in_endofpacket   (eop),
        .video_in_valid         (valid),
        .video_in_ready         (ready),
        .vga_CLK                (VGA_CLK),
        .vga_HS                 (VGA_HS),
        .vga_VS                 (VGA_VS),
        .vga_BLANK              (VGA_BLANK_N),
        .vga_SYNC               (VGA_SYNC_N),
        .vga_R                  (VGA_R),
        .vga_G                  (VGA_G),
        .vga_B                  (VGA_B));

    // ---------------------------------------------------------------- audio displays (fft_clk)
    // peak_k < 512 always (fft_find_peak ignores the mirrored half), so 9 bits address the BCD table.
    logic [11:0] peak_bcd;
    logic [7:0]  db_bcd;
    bcd_encoder #(.NUM_DIGITS(3), .VALUE_WIDTH(9)) u_bcd_peak (.clk(fft_clk), .value(peak_k[8:0]), .digits(peak_bcd));
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_db   (.clk(fft_clk), .value(level_db),    .digits(db_bcd));
    seven_seg u_hex5 (.bcd(peak_bcd[11:8]), .blank(1'b0), .segments(HEX5));
    seven_seg u_hex4 (.bcd(peak_bcd[7:4]),  .blank(1'b0), .segments(HEX4));
    seven_seg u_hex3 (.bcd(peak_bcd[3:0]),  .blank(1'b0), .segments(HEX3));
    seven_seg u_hex2 (.bcd({2'b00, result}), .blank(!voice_active || reject), .segments(HEX2));
    seven_seg u_hex1 (.bcd(db_bcd[7:4]),    .blank(1'b0), .segments(HEX1));
    seven_seg u_hex0 (.bcd(db_bcd[3:0]),    .blank(1'b0), .segments(HEX0));
    always_ff @(posedge fft_clk) LEDR <= led_bar;

    logic unused;
    assign unused = ^{KEY[3:1], SW[9:6], SW[0], pll_locked, peak_k[9]};
endmodule
