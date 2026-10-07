`timescale 1ns/1ps
/*
 *  audio_side.sv -- the audio front end behind one port list for the top level.
 *
 *      set_audio_encoder  configures the WM8731 over I2C (mic in, Left-Justified, 16-bit, 48 kHz)   i2c_clk
 *      mic_load           the 16-bit left-channel samples, 48 kHz                                    BCLK
 *      audio_level        level, noise floor, the gate (voice_active), level in dB, LED bar          BCLK
 *      fft_pitch_detect   low-pass + keep 1 in 4 (12 kHz), Hamming window, FIFO (BCLK -> fft_clk),
 *                         1024-point FFT, mag^2, peak bin                                            both
 *      audio_features     24 Mel band energies, log2, minus their mean (Amelia)                      fft_clk
 *      classifier         nearest template + vote, enabled by the gate (provided; templates.svh)      fft_clk
 *
 *  What the top level (Audrey) provides:
 *    fft_clk = 18.432 MHz from adc_pll, with reset_f already synchronised to it; the same clock drives AUD_XCK.
 *    i2c_clk = 20 kHz from i2c_clk_div. The codec pins straight from the board.
 *  What it gets back, all in fft_clk:
 *    peak_k     the peak FFT bin 0..511 (HEX5-3), new value with each peak_valid pulse (one per 85 ms frame)
 *    mag        |X[k]|^2 with mag_valid high for 1024 consecutive clocks per frame, k in bit-reversed order
 *               (for Amelia's band_energy)
 *    voice_active  the gate: 1 while the level is 12 dB above the noise floor (HEX2 blank when 0)
 *    level_db   0..99 (HEX1-0), led_bar (LEDR9-0); both change together, level_updated pulses when they do
 *    result     the voted vowel 0 ee, 1 ah, 2 oo, 3 aw, with confidence and reject, new with each result_valid
 *               pulse (one per frame, ALSO while the gate is closed: then reject = 1). HEX2 shows result only
 *               while voice_active && !reject. For the game, audio_to_game turns this into one event per note.
 *
 *  Clock-domain crossings inside: the samples (dual-clock FIFO in fft_pitch_detect), voice_active (2-flop
 *  synchroniser), {level_db, led_bar} (cdc_latch handshake, so the 17 bits always arrive as one value), and
 *  reset_f into BCLK (2-flop synchroniser). BCLK only runs once the codec is configured, so the BCLK reset is
 *  also held for the first 15 BCLK cycles after power-up: audio_level's floor starts at its reset value even
 *  if nobody presses KEY0.
 */
module audio_side #(
    parameter int W        = 16,
    parameter int NSamples = 1024,
    // Reject if the nearest template is further than DMAX. 65535 is NOT "off": at D = 24 the largest distance
    // is 24 x 65535, so the default is the largest distance there is (2^22 - 1) and only the d1/d2 ratio
    // rejects. Calibrate it from the enrolment recordings.
    parameter int DMAX     = (1 << 22) - 1,
    // SIMULATION ONLY: >= 0 replaces the classifier's decision with this vowel (and reject = !voice_active), one
    // result per frame, so a whole-system test does not depend on templates.svh (a tone is not a vowel, and the
    // real templates come from recordings). Everything else stays real. -1 = the real classifier (the board).
    parameter int TEST_VOWEL = -1
) (
    // clocks and reset from the top level
    input  logic                         fft_clk,        // 18.432 MHz, also AUD_XCK
    input  logic                         reset_f,        // synchronised to fft_clk
    input  logic                         i2c_clk,        // 20 kHz
    input  logic                         i2c_clk_q,      // i2c_clk a quarter period later (drives SCL)
    // WM8731 codec pins
    input  logic                         AUD_BCLK,       // 3.072 MHz from the codec
    input  logic                         AUD_ADCLRCK,
    input  logic                         AUD_ADCDAT,
    output logic                         FPGA_I2C_SCLK,
    inout  wire                          FPGA_I2C_SDAT,
    output logic                         codec_cfg_done,  // debug (i2c_clk): codec set-up finished
    output logic                         codec_cfg_nack,  // debug (i2c_clk): codec refused a transfer
    // results, all in fft_clk
    output logic [$clog2(NSamples)-1:0]  peak_k,
    output logic                         peak_valid,
    output logic [W*2:0]                 mag,
    output logic                         mag_valid,
    output logic                         voice_active,
    output logic [6:0]                   level_db,
    output logic [9:0]                   led_bar,
    output logic                         level_updated,
    output logic [1:0]                   result,
    output logic [7:0]                   confidence,
    output logic                         reject,
    output logic                         result_valid
);
    // ---------------------------------------------------------------- codec setup (i2c_clk)
    set_audio_encoder u_codec_setup (.i2c_clk(i2c_clk), .i2c_clk_q(i2c_clk_q), .I2C_SCLK(FPGA_I2C_SCLK), .I2C_SDAT(FPGA_I2C_SDAT),
                                     .cfg_done(codec_cfg_done), .cfg_nack(codec_cfg_nack));

    // ---------------------------------------------------------------- BCLK reset: synchronised, plus power-up hold
    logic reset_f_b;
    synchroniser u_sync_reset (.clk(AUD_BCLK), .x(reset_f), .y(reset_f_b));
    logic [3:0] por = '0;                                // power-up value (Quartus honours it)
    always_ff @(posedge AUD_BCLK) if (por != '1) por <= por + 1'b1;
    logic reset_b;
    assign reset_b = reset_f_b || (por != '1);

    // ---------------------------------------------------------------- samples (BCLK)
    logic [W-1:0] sample;
    logic         sample_valid;
    mic_load #(.N(W)) u_mic_load (.bclk(AUD_BCLK), .adclrc(AUD_ADCLRCK), .adcdat(AUD_ADCDAT),
                                  .valid(sample_valid), .sample_data(sample));

    // ---------------------------------------------------------------- level, gate, dB (BCLK)
    logic       voice_active_b;
    logic [6:0] level_db_b;
    logic [9:0] led_bar_b;
    audio_level #(.W(W)) u_level (
        .clk(AUD_BCLK), .reset(reset_b), .sample($signed(sample)), .sample_valid(sample_valid),
        .voice_active(voice_active_b), .level_db(level_db_b), .level_db_valid(), .led_bar(led_bar_b));

    // ---------------------------------------------------------------- peak bin and mag^2 (BCLK -> fft_clk)
    fft_pitch_detect #(.W(W), .NSamples(NSamples)) u_pitch (
        .audio_clk(AUD_BCLK), .fft_clk(fft_clk), .reset(reset_f), .audio_reset(reset_b),
        .audio_input_data(sample), .audio_input_valid(sample_valid),
        .pitch_output_data(peak_k), .pitch_output_valid(peak_valid),
        .mag_sq(mag), .mag_valid(mag_valid));

    // ---------------------------------------------------------------- features and vowel (fft_clk)
    logic [23:0][15:0] feature;
    logic              feature_valid;
    audio_features #(.NSamples(NSamples), .W(W*2+1), .NBands(24), .FW(16)) u_features (
        .clk(fft_clk), .reset(reset_f), .mag(mag), .mag_valid(mag_valid),
        .busy(), .feature(feature), .feature_valid(feature_valid));

    generate
    if (TEST_VOWEL >= 0) begin : g_test_classifier
        always_ff @(posedge fft_clk) begin
            result_valid <= feature_valid;
            result       <= 2'(TEST_VOWEL);
            confidence   <= 8'd255;
            reject       <= !voice_active;
        end
        logic unused_features;
        assign unused_features = ^feature;
    end else begin : g_classifier
        classifier #(.D(24), .FW(16), .NCLASS(4), .NT(4), .M(5), .DMAX(DMAX)) u_classifier (
            .clk(fft_clk), .reset(reset_f), .enable(voice_active),
            .feature_valid(feature_valid), .feature(feature),
            .result(result), .confidence(confidence), .reject(reject), .result_valid(result_valid));
    end
    endgenerate

    // ---------------------------------------------------------------- crossings into fft_clk
    synchroniser u_sync_voice (.clk(fft_clk), .x(voice_active_b), .y(voice_active));

    // A new {level_db, led_bar} bundle is offered with every sample; while a transfer is in flight new ones are
    // dropped, so fft_clk always gets a recent, whole value. update_ok = 1: no frame to protect here.
    cdc_latch #(.WIDTH(17)) u_cdc_level (
        .src_clk(AUD_BCLK), .src_valid(sample_valid), .src_data({level_db_b, led_bar_b}), .src_busy(),
        .dst_clk(fft_clk), .dst_reset(reset_f), .update_ok(1'b1),
        .dst_data({level_db, led_bar}), .dst_updated(level_updated));
endmodule
