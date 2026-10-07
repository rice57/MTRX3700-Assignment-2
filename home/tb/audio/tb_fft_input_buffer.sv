`timescale 1ns/1ps
/*
 *  tb_fft_input_buffer.sv -- self-checking test of the audio FIFO + 1024-word burst reader (Lesson 4, Task 3.2a).
 *
 *  Writes a known sample stream into the audio clock side, sparsely (one sample every GAP audio clocks, so the
 *  FFT side keeps draining while new samples arrive, as at 12 kHz), and checks on the FFT clock side that
 *    - every frame is exactly NSamples consecutive valid cycles (the FFT needs them contiguous),
 *    - the words come out in the order they went in (no loss, no repeat, no reordering),
 *    - a frame only starts once NSamples words have been written.
 *  Checks NFRAMES frames, then prints ALL TESTS PASSED.
 */
module tb_fft_input_buffer;
    localparam int NSamples = 1024;
    localparam int W        = 16;
    localparam int NFRAMES  = 3;
    localparam int GAP      = 16;              // audio clocks between samples
    localparam realtime TXCK = 54.253;         // 18.432 MHz FFT clock; audio clock (BCLK) = XCK / 6

    logic clk = 0, audio_clk = 0, reset = 1'b1;
    always #(TXCK/2) clk       = ~clk;
    always #(TXCK*3) audio_clk = ~audio_clk;

    logic         audio_input_valid = 1'b0;
    logic         audio_input_ready;
    logic [W-1:0] audio_input_data  = '0;
    logic [W-1:0] di_re;
    logic         di_en;

    fft_input_buffer #(.W(W), .NSamples(NSamples)) dut (
        .clk(clk), .reset(reset), .audio_clk(audio_clk),
        .audio_input_valid(audio_input_valid), .audio_input_ready(audio_input_ready),
        .audio_input_data(audio_input_data),
        .fft_input(di_re), .fft_input_valid(di_en)
    );

    // The n-th sample written. Any fixed pattern that differs from word to word and frame to frame will do.
    function automatic logic [W-1:0] sample(input int n);
        return W'((n * 7919 + (n >> 3) * 31) ^ (n << 5));
    endfunction

    // ---------------------------------------------------------------- writer (audio clock)
    logic start = 1'b0;
    int wr_count = 0, gap_count = 0;
    always_ff @(posedge audio_clk) begin
        audio_input_valid <= 1'b0;
        if (start) begin
            if (gap_count == GAP-1) begin
                gap_count         <= 0;
                audio_input_valid <= 1'b1;
                audio_input_data  <= sample(wr_count);
                wr_count          <= wr_count + 1;
            end else begin
                gap_count <= gap_count + 1;
            end
        end
    end

    // ---------------------------------------------------------------- checker (FFT clock)
    int words = 0, run = 0, frames = 0;
    always @(posedge clk) begin
        if (!reset) begin
            if (di_en) begin
                if (run == 0 && wr_count < (frames + 1) * NSamples)
                    $fatal(1, "frame %0d started after only %0d words were written (need %0d)", frames, wr_count, (frames + 1) * NSamples);
                if (di_re !== sample(words))
                    $fatal(1, "word %0d (frame %0d, position %0d): got %h, expected %h", words, frames, run, di_re, sample(words));
                words++;
                run++;
                if (run > NSamples)
                    $fatal(1, "fft_input_valid high for more than %0d cycles", NSamples);
            end else if (run != 0) begin
                if (run != NSamples)
                    $fatal(1, "frame %0d: fft_input_valid was high for %0d cycles, must be %0d consecutive", frames, run, NSamples);
                run = 0;
                frames++;
                if (frames == NFRAMES) begin
                    $display("ALL TESTS PASSED: fft_input_buffer");
                    $finish;
                end
            end
        end
    end

    initial begin
        repeat (5) @(posedge clk);
        reset = 1'b0;
        repeat (5) @(posedge clk);
        start = 1'b1;
    end

    initial begin
        #(TXCK * 6 * GAP * NSamples * (NFRAMES + 2));
        $fatal(1, "timeout: only %0d of %0d frames came out", frames, NFRAMES);
    end
endmodule
