`timescale 1ns/1ps
/*
 *  tb_audio_side.sv -- system test of the audio front end through its own ports only.
 *
 *  The WM8731 model (rtl/sim/wm8731_model.sv) plays the microphone: fed with XCK = fft_clk it makes BCLK, ADCLRC
 *  and ADCDAT exactly as the codec does (Left-Justified, 16-bit, 48 kHz). The left channel carries
 *      0.2 s of quiet noise (+-15 LSB), then 0.5 s of data/test_waveform.hex looped (984 Hz, about -24 dBFS).
 *  i2c_clk is held low: codec setup over I2C is not part of this test.
 *
 *  Checks, all on audio_side's outputs (fft_clk):
 *    - voice_active stays 0 in the quiet part, goes to 1 within 10 ms of the tone, and stays 1 to the end,
 *    - peak_k is 84 for every frame reported once whole frames are tone (984 Hz * 1024 / 12000 = 84),
 *    - mag_valid is high for exactly 1024 consecutive clocks per frame (the stream band_energy reads),
 *    - level_db reads low in the quiet part, and in the tone part is within the recipe's error of
 *      20 log10(mean |x|) (it reads 0 to 2.23 dB low; 1 dB more is allowed for the level's ripple),
 *    - led_bar lights LED i when floor(log2(mean |x|)) >= 6 + i,
 *    - the classifier's enable is voice_active on every clock, it gives one result per FFT frame, and every
 *      result while the gate is shut is rejected.
 *      Which vowel it names depends on templates.svh, so that is not checked here (the tone is not a vowel).
 *  Expected values come from the .hex file itself, not from the design.
 */
module tb_audio_side;
    import wm8731_pkg::*;

    localparam int N        = 16;
    localparam int NSamples = 1024;
    localparam int QUIET    = 9600;                    // 0.2 s at 48 kHz
    localparam int TONE     = 24000;                   // 0.5 s
    localparam int EXPECT_K = 84;
    localparam realtime TXCK = 54.253;                 // 18.432 MHz

    logic fft_clk = 1'b0, reset_f = 1'b1;
    always #(TXCK/2) fft_clk = ~fft_clk;

    // ---------------------------------------------------------------- the codec model as the microphone
    logic [8:0] codec_regs [0:9] = '{9'h0FF, 9'h0FF, 9'h0FD, 9'h0FD, 9'h03D, 9'h000, 9'h000, 9'h041, 9'h002, 9'h001};
    logic bclk, adclrc, adcdat, frame_start;
    logic signed [23:0] adc_left;
    wm8731_dai #(.MCLK_HZ(18_432_000)) codec (
        .xck(fft_clk), .regs(codec_regs),
        .bclk(bclk), .adclrc(adclrc), .adcdat(adcdat), .daclrc(), .dacdat(1'b0),
        .adc_left(adc_left), .adc_right(24'sd0), .frame_start(frame_start),
        .dac_left(), .dac_right(), .dac_valid());

    logic [N-1:0] wave [0:NSamples-1];
    initial $readmemh("data/test_waveform.hex", wave);

    function automatic logic signed [N-1:0] mic(input int idx);
        if (idx < QUIET) return N'(((32'(idx) * 32'd1103515245 + 32'd12345) >> 16) % 32'd31) - 16'sd15;   // quiet: -15 .. 15
        return wave[(idx - QUIET) % NSamples];
    endfunction

    int idx = 0;                                       // the sample the model latches at the next frame start
    assign adc_left = {mic(idx), 8'h00};
    always @(posedge frame_start) begin
        @(negedge bclk);
        idx <= idx + 1;
    end

    // ---------------------------------------------------------------- DUT
    logic [9:0]  peak_k;
    logic        peak_valid;
    logic [32:0] mag;
    logic        mag_valid;
    logic        voice_active;
    logic [6:0]  level_db;
    logic [9:0]  led_bar;
    logic        level_updated;
    logic [1:0]  result;
    logic [7:0]  confidence;
    logic        reject, result_valid;
    wire         i2c_sdat;

    audio_side #(.W(N), .NSamples(NSamples)) dut (
        .fft_clk(fft_clk), .reset_f(reset_f), .i2c_clk(1'b0), .i2c_clk_q(1'b0),
        .AUD_BCLK(bclk), .AUD_ADCLRCK(adclrc), .AUD_ADCDAT(adcdat),
        .FPGA_I2C_SCLK(), .FPGA_I2C_SDAT(i2c_sdat),
        .peak_k(peak_k), .peak_valid(peak_valid), .mag(mag), .mag_valid(mag_valid),
        .voice_active(voice_active), .level_db(level_db), .led_bar(led_bar), .level_updated(level_updated),
        .result(result), .confidence(confidence), .reject(reject), .result_valid(result_valid));

    // ---------------------------------------------------------------- expected values from the .hex
    real    mean_abs, db_true;
    int     e_true;
    initial begin
        #1;
        mean_abs = 0.0;
        for (int i = 0; i < NSamples; i++) mean_abs += ($signed(wave[i]) < 0) ? -$signed(wave[i]) : $signed(wave[i]);
        mean_abs = mean_abs / NSamples;
        db_true  = 20.0 * $log10(mean_abs);
        e_true   = $rtoi($floor($ln(mean_abs) / $ln(2.0)));
    end

    // ---------------------------------------------------------------- checks
    int  peaks_checked = 0, mframes = 0, mrun = 0, updates = 0, results = 0, results_shut = 0;
    int  opened_at = -1;
    always @(posedge fft_clk) begin
        if (!reset_f) begin
            if (level_updated) updates++;
            // the gate drives the classifier (checked directly: whether a shut-gate frame would have been
            // rejected anyway depends on the templates)
            if (dut.g_classifier.u_classifier.enable !== voice_active)
                $fatal(1, "classifier enable = %b but voice_active = %b", dut.g_classifier.u_classifier.enable, voice_active);
            // classifier: one result per frame; while the gate is shut every result is rejected
            if (result_valid) begin
                results++;
                if (idx < QUIET) begin
                    results_shut++;
                    if (!reject) $fatal(1, "result %0d (vowel %0d) not rejected while the gate is shut (sample %0d)", results, result, idx);
                end
            end
            // gate
            if (idx < QUIET && voice_active)
                $fatal(1, "voice_active opened in the quiet part (sample %0d)", idx);
            if (idx >= QUIET && voice_active && opened_at < 0) opened_at = idx;
            if (idx >= QUIET + 480 && !voice_active)
                $fatal(1, "voice_active is 0 at sample %0d, %0d samples into the tone", idx, idx - QUIET);
            // peak bin, once whole frames are tone (a frame is 4096 samples at 48 kHz)
            if (peak_valid && idx >= QUIET + 2 * 4 * NSamples) begin
                if (peak_k !== 10'(EXPECT_K)) $fatal(1, "peak_k = %0d at sample %0d, expected %0d", peak_k, idx, EXPECT_K);
                peaks_checked++;
            end
            // mag stream
            if (mag_valid) mrun++;
            else if (mrun != 0) begin
                if (mrun != NSamples) $fatal(1, "mag_valid frame %0d was %0d clocks, must be %0d contiguous", mframes, mrun, NSamples);
                mrun = 0;
                mframes++;
            end
        end
    end

    initial begin
        repeat (10) @(posedge fft_clk);
        reset_f = 1'b0;

        wait (idx == QUIET);
        $display("end of quiet part: level_db = %0d, led_bar = %b, voice_active = %b", level_db, led_bar, voice_active);
        if (level_db == 0 || level_db >= 30) $fatal(1, "quiet part reads %0d dB, expected a low non-zero level", level_db);

        wait (idx == QUIET + TONE);
        $display("end of tone: level_db = %0d (20 log10 mean|x| = %0.2f), led_bar = %b, gate opened %0d samples into the tone",
                 level_db, db_true, led_bar, opened_at - QUIET);
        $display("%0d frames with peak_k = %0d, %0d contiguous mag_valid frames, %0d level updates", peaks_checked, EXPECT_K, mframes, updates);
        if (real'(level_db) > db_true + 1.0 || real'(level_db) < db_true - 2.23 - 1.0)
            $fatal(1, "level_db = %0d, expected %0.2f - 2.23 .. %0.2f (+-1)", level_db, db_true, db_true);
        for (int i = 0; i < 10; i++)
            if (led_bar[i] !== (e_true >= 6 + i)) $fatal(1, "led_bar = %b, expected LEDs 0..%0d lit", led_bar, e_true - 6);
        if (peaks_checked < 2) $fatal(1, "only %0d peak frames checked", peaks_checked);
        if (mframes < 5)       $fatal(1, "only %0d mag_valid frames", mframes);
        if (updates < 3)       $fatal(1, "only %0d level updates crossed to fft_clk", updates);
        if (results < mframes - 1 || results > mframes)
            $fatal(1, "%0d classifier results for %0d FFT frames, expected one per frame", results, mframes);
        if (results_shut < 1)  $fatal(1, "no classifier result arrived while the gate was shut");
        $display("%0d classifier results (%0d while the gate was shut, all rejected)", results, results_shut);
        $display("ALL TESTS PASSED: audio_side");
        $finish;
    end

    initial begin
        #(64'd900_000_000);
        $fatal(1, "timeout at sample %0d", idx);
    end
endmodule
