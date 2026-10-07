`timescale 1ns/1ps
/*
 *  audio_top.sv -- audio-only board top for bring-up (Task 6). Not the A2 top level (that is Audrey's).
 *
 *      adc_pll     CLOCK_50 -> 18.432 MHz fft_clk, also AUD_XCK (the codec then makes BCLK = XCK / 6)
 *      i2c_pll     CLOCK_50 -> 20 kHz i2c_clk for the codec set-up
 *      audio_side  everything audio; all its outputs are in fft_clk
 *
 *  Board:
 *    KEY0     reset (held in reset until adc_pll locks); synchronised into fft_clk here
 *    HEX5-3   peak FFT bin 0..511       HEX1-0  level in dB 0..99
 *    HEX2     the vowel 0 ee, 1 ah, 2 oo, 3 aw; dark unless voice_active && !reject (a shut gate does not
 *             clear the classifier's result, so blank on the gate and reject, never on result alone)
 *    LEDR9-0  envelope bar, 6 dB per LED
 *  The displays are driven from fft_clk registers (bcd_encoder reads are registered).
 */
module audio_top (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    output logic [9:0] LEDR,
    input  logic       AUD_ADCDAT,
    input  logic       AUD_ADCLRCK,
    input  logic       AUD_BCLK,
    output logic       AUD_XCK,
    output logic       FPGA_I2C_SCLK,
    inout  wire        FPGA_I2C_SDAT
);
    // ---------------------------------------------------------------- clocks (instance names match audio_top.sdc)
    logic fft_clk, fft_locked, i2c_clk;
    adc_pll adc_pll_u (.areset(1'b0), .inclk0(CLOCK_50), .c0(fft_clk), .locked(fft_locked));
    i2c_pll i2c_pll_u (.areset(1'b0), .inclk0(CLOCK_50), .c0(i2c_clk), .locked());
    assign AUD_XCK = fft_clk;

    // ---------------------------------------------------------------- reset: KEY0 (active low) or PLL not locked
    logic reset_f;
    synchroniser u_sync_reset (.clk(fft_clk), .x(~KEY[0] | ~fft_locked), .y(reset_f));

    // ---------------------------------------------------------------- audio
    logic [9:0]  peak_k;
    logic        voice_active;
    logic [6:0]  level_db;
    logic [9:0]  led_bar;
    logic [1:0]  result;
    logic        reject;
    audio_side #(.W(16), .NSamples(1024)) u_audio (
        .fft_clk(fft_clk), .reset_f(reset_f), .i2c_clk(i2c_clk),
        .AUD_BCLK(AUD_BCLK), .AUD_ADCLRCK(AUD_ADCLRCK), .AUD_ADCDAT(AUD_ADCDAT),
        .FPGA_I2C_SCLK(FPGA_I2C_SCLK), .FPGA_I2C_SDAT(FPGA_I2C_SDAT),
        .peak_k(peak_k), .peak_valid(), .mag(), .mag_valid(),
        .voice_active(voice_active), .level_db(level_db), .led_bar(led_bar), .level_updated(),
        .result(result), .confidence(), .reject(reject), .result_valid());

    // ---------------------------------------------------------------- displays
    // peak_k is always < 512 (fft_find_peak ignores the mirrored half), so 9 bits address the BCD table:
    // 3 digits x 512 entries x 4 bits = 6,144 memory bits.
    logic [11:0] peak_bcd;
    logic [7:0]  db_bcd;
    bcd_encoder #(.NUM_DIGITS(3), .VALUE_WIDTH(9)) u_bcd_peak (.clk(fft_clk), .value(peak_k[8:0]), .digits(peak_bcd));
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_db   (.clk(fft_clk), .value(level_db),    .digits(db_bcd));

    seven_seg u_hex5 (.bcd(peak_bcd[11:8]), .blank(1'b0), .segments(HEX5));
    seven_seg u_hex4 (.bcd(peak_bcd[7:4]),  .blank(1'b0), .segments(HEX4));
    seven_seg u_hex3 (.bcd(peak_bcd[3:0]),  .blank(1'b0), .segments(HEX3));
    seven_seg u_hex1 (.bcd(db_bcd[7:4]),    .blank(1'b0), .segments(HEX1));
    seven_seg u_hex0 (.bcd(db_bcd[3:0]),    .blank(1'b0), .segments(HEX0));

    seven_seg u_hex2 (.bcd({2'b00, result}), .blank(!voice_active || reject), .segments(HEX2));

    always_ff @(posedge fft_clk) LEDR <= led_bar;
endmodule
