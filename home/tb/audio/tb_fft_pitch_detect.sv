`timescale 1ns/1ps
/*
 *  tb_fft_pitch_detect.sv -- self-checking test of the whole R-A0 chain in fft_pitch_detect:
 *      decimate (low-pass, keep 1 in 4) -> window_function -> fft_input_buffer (FIFO, BCLK -> FFT clock)
 *      -> FFT -> fft_mag_sq -> fft_find_peak
 *
 *  Input: data/test_waveform.hex (1024 samples, 21 cycles, so 984 Hz at 48 kHz) looped, one sample every 64 BCLK
 *  (48 kHz on the 3.072 MHz BCLK; the low-pass filter needs at least 43). After the /4 decimation that is 84 cycles
 *  in a 1024-point frame, so the peak bin must be 84 = round(984 * 1024 / 12000). (numpy model of the whole chain:
 *  84 with the Hamming window and 84 without.)
 *
 *  Checks:
 *    - the first frame's windowed samples equal decimated sample x Hamming coefficient (the window really is in the
 *      path, not a passthrough),
 *    - the FFT input enable is high for exactly 1024 consecutive clocks per frame,
 *    - mag_valid (the stream band_energy will read) is high for exactly 1024 consecutive clocks per frame,
 *    - pitch_output_valid pulses once per frame and pitch_output_data is 84 each time.
 */
module tb_fft_pitch_detect;
    localparam int NSamples = 1024;
    localparam int W        = 16;
    localparam int NFRAMES  = 3;
    localparam int EXPECT_K = 84;
    localparam int BCLK_PER_SAMPLE = 64;
    localparam realtime TXCK = 54.253;               // 18.432 MHz; BCLK = XCK / 6 = 3.072 MHz

    logic fft_clk = 0, bclk = 0, reset = 1'b1;
    always #(TXCK/2) fft_clk = ~fft_clk;
    always #(TXCK*3) bclk    = ~bclk;

    logic [W-1:0] audio_input_data  = '0;
    logic         audio_input_valid = 1'b0;
    logic [$clog2(NSamples)-1:0] pitch_output_data;
    logic         pitch_output_valid;

    fft_pitch_detect #(.NSamples(NSamples), .W(W)) DUT (
        .audio_clk(bclk), .fft_clk(fft_clk), .reset(reset), .audio_reset(reset),
        .audio_input_data(audio_input_data), .audio_input_valid(audio_input_valid),
        .pitch_output_data(pitch_output_data), .pitch_output_valid(pitch_output_valid),
        .mag_sq(), .mag_valid());

    // ---------------------------------------------------------------- input: one sample per 64 BCLK
    logic [W-1:0] input_signal [NSamples];
    initial $readmemh("data/test_waveform.hex", input_signal);

    logic start = 1'b0;
    int   i = 0, cnt = 0;
    always_ff @(posedge bclk) begin
        audio_input_valid <= 1'b0;
        if (start) begin
            if (cnt == BCLK_PER_SAMPLE - 1) begin
                cnt               <= 0;
                audio_input_valid <= 1'b1;
                audio_input_data  <= input_signal[i];
                i                 <= (i == NSamples - 1) ? 0 : i + 1;
            end else begin
                cnt <= cnt + 1;
            end
        end
    end

    // ---------------------------------------------------------------- window really applied (first frame)
    logic signed [W-1:0] dec_q [0:NSamples-1];
    logic signed [W-1:0] win_q [0:NSamples-1];
    int ndec = 0, nwin = 0;
    bit window_checked = 1'b0;
    always @(posedge bclk) begin
        if (DUT.decimated_valid && ndec < NSamples) begin dec_q[ndec] = DUT.decimated_data; ndec++; end
        if (DUT.windowed_valid  && nwin < NSamples) begin win_q[nwin] = DUT.windowed_data;  nwin++; end
        if (nwin == NSamples && !window_checked) begin
            window_checked = 1'b1;
            for (int n = 0; n < NSamples; n++) begin
                longint coef, exp_w;
                coef  = longint'($floor((0.54 - 0.46 * $cos(6.283185307179586 * n / (NSamples - 1))) * 32768.0 + 0.5));
                if (coef > 32767) coef = 32767;
                exp_w = (longint'(dec_q[n]) * coef) >>> 15;
                if (longint'(win_q[n]) !== exp_w)
                    $fatal(1, "window: sample %0d is %0d, expected %0d x %0d >> 15 = %0d (is the window in the path?)", n, win_q[n], dec_q[n], coef, exp_w);
            end
        end
    end

    // ---------------------------------------------------------------- FFT input burst: exactly 1024 contiguous words
    int irun = 0;
    always @(posedge fft_clk) begin
        if (!reset) begin
            if (DUT.di_en) irun++;
            else if (irun != 0) begin
                if (irun != NSamples) $fatal(1, "FFT input burst was %0d clocks long, must be %0d contiguous", irun, NSamples);
                irun = 0;
            end
        end
    end

    // ---------------------------------------------------------------- mag_valid contiguous
    int mrun = 0, mframes = 0;
    always @(posedge fft_clk) begin
        if (!reset) begin
            if (DUT.mag_valid) begin
                mrun++;
                if (mrun > NSamples) $fatal(1, "mag_valid high for more than %0d clocks", NSamples);
            end else if (mrun != 0) begin
                if (mrun != NSamples) $fatal(1, "mag_valid frame %0d was %0d clocks long, must be %0d contiguous", mframes, mrun, NSamples);
                mrun = 0;
                mframes++;
            end
        end
    end

    // ---------------------------------------------------------------- peak bin
    int pframes = 0;
    always @(posedge fft_clk) begin
        if (!reset && pitch_output_valid) begin
            if (pitch_output_data !== EXPECT_K[$clog2(NSamples)-1:0])
                $fatal(1, "frame %0d: peak bin %0d, expected %0d", pframes, pitch_output_data, EXPECT_K);
            pframes++;
        end
    end

    initial begin
        repeat (5) @(posedge fft_clk);
        reset = 1'b0;
        repeat (5) @(posedge fft_clk);
        start = 1'b1;
        wait (pframes == NFRAMES);
        repeat (20) @(posedge fft_clk);
        if (!window_checked)       $fatal(1, "the windowed samples were never checked");
        if (mframes < NFRAMES)     $fatal(1, "only %0d contiguous mag_valid frames", mframes);
        $display("peak bin %0d in all %0d frames, %0d contiguous 1024-clock mag_valid frames", EXPECT_K, pframes, mframes);
        $display("ALL TESTS PASSED: fft_pitch_detect");
        $finish;
    end

    initial begin
        #(64'd700_000_000);
        $fatal(1, "timeout: %0d of %0d frames", pframes, NFRAMES);
    end
endmodule
