`timescale 1ns/1ps
/*
 *  tb_mic_load.sv -- self-checking testbench for mic_load (Lesson 3, Task 2.2: Left-Justified receiver).
 *  Lesson testbench, kept as is, plus: any wrong sample, a missing sample or a timeout stops with $fatal,
 *  and a clean run prints ALL TESTS PASSED: mic_load.
 *
 *  The stimulus is the audio-interface half of the WM8731 simulation model
 *  (wm8731_dai in wm8731_model.sv), configured with the same register values
 *  that Task 2.1 writes into the chip: Left-Justified, 16-bit, master mode,
 *  384fs. Fed with an 18.432 MHz XCK it produces exactly what the chip on the
 *  DE1-SoC produces:
 *
 *      BCLK   = XCK / 6 = 3.072 MHz
 *      ADCLRC = 48 kHz, high = left channel, toggling on BCLK falling edges
 *      ADCDAT = MSB first, changing on BCLK falling edges, MSB on the first
 *               rising BCLK edge after ADCLRC changes, then 16 bits, then 0s
 *               (32 BCLK cycles per channel)
 *
 *  Your mic_load must catch the 16 left-channel bits and pulse `valid` once.
 *
 *  The testbench tells the model what the "microphone hears" (a short sine
 *  plus some edge cases), then compares what your module delivered with what
 *  was sent. When they differ it does not just say "mismatch": it looks at HOW
 *  they differ (shifted by one bit? bit-reversed? right channel? one sample
 *  late?) because each of those has one specific cause in the code.
 *
 *  It also prints an edge-by-edge table of the first frame so you can line up
 *  what the chip put on ADCDAT at each BCLK rising edge with the bit your
 *  module should be capturing there. Compare it with the waveform.
 */
module tb_mic_load;
    import wm8731_pkg::*;

    localparam int N = 16;
    localparam realtime XCK_T = 54.253ns;      // 18.432 MHz master clock -> BCLK = 3.072 MHz

    logic xck;
    initial xck = 1'b0;
    always #(XCK_T / 2) xck = ~xck;

    // The codec's registers as Task 2.1 leaves them (R0..R9). Only R6..R9 matter here:
    // R7 = 0x041: Left-Justified, 16-bit, MASTER.  R8 = 0x002: normal mode, 384fs.  R9 = 1: active.
    logic [8:0] codec_regs [0:9] = '{9'h0FF, 9'h0FF, 9'h0FD, 9'h0FD, 9'h03D, 9'h000, 9'h000, 9'h041, 9'h002, 9'h001};

    logic bclk, adclrc, adcdat, frame_start;
    logic signed [23:0] adc_left, adc_right;
    wm8731_dai #(.MCLK_HZ(18_432_000)) codec (
        .xck(xck), .regs(codec_regs),
        .bclk(bclk), .adclrc(adclrc), .adcdat(adcdat), .daclrc(), .dacdat(1'b0),
        .adc_left(adc_left), .adc_right(adc_right), .frame_start(frame_start),
        .dac_left(), .dac_right(), .dac_valid()
    );

    logic valid;
    logic [N-1:0] sample_data;
    mic_load #(.N(N)) DUT (.bclk(bclk), .adclrc(adclrc), .adcdat(adcdat), .valid(valid), .sample_data(sample_data));

    // ---------------------------------------------------------------- stimulus
    localparam int LEN = 8;
    // First 4 values of a sine, then edge cases: max positive, +1, -1, 0.
    logic [N-1:0] audio_left  [0:LEN-1] = '{16'h8000, 16'h8c8b, 16'h98f8, 16'ha527, 16'h7fff, 16'h0001, 16'hffff, 16'h0000};
    logic [N-1:0] audio_right [0:LEN-1] = '{16'h1234, 16'h5678, 16'h9abc, 16'hdef0, 16'h0f0f, 16'hf0f0, 16'h3333, 16'hcccc};
    int frame = 0;                              // index of the sample the model will latch at the next frame start
    int on_wire = 0;                            // index of the sample currently on the wire

    assign adc_left  = {audio_left[frame],  8'h00};   // the model wants 24-bit samples; ours are the top 16 bits
    assign adc_right = {audio_right[frame], 8'h00};

    // ---------------------------------------------------------------- edge table for the first frame
    int edge_no = 0;
    logic table_on = 1'b1;
    always @(posedge bclk) begin
        if (table_on) begin
            if (adclrc && edge_no == 0) $display("\nBCLK rising edges of the first LEFT half-frame (what is on ADCDAT at each edge; sample it there):");
            if (adclrc) begin
                edge_no++;
                if (edge_no <= 18)
                    $display("  edge %2d: adclrc=%b adcdat=%b  <- %s", edge_no, adclrc, adcdat,
                             edge_no <= N ? $sformatf("bit %0d of the left sample (temp_rx_data[%0d])", N - edge_no, N - edge_no)
                                          : "after the LSB: ignore");
                if (edge_no == 18) begin
                    $display("  ... (32 edges per channel in total; then ADCLRC falls and the RIGHT sample starts)");
                    table_on = 1'b0;
                end
            end
        end
    end

    // ---------------------------------------------------------------- diagnosis of a wrong sample
    function automatic string diagnose(input logic [N-1:0] got, input logic [N-1:0] exp,
                                       input logic [N-1:0] exp_right, input logic [N-1:0] exp_prev);
        logic [N-1:0] rev;
        for (int i = 0; i < N; i++) rev[i] = exp[N-1-i];
        if (got == exp)                       return "";
        if (got == (exp >> 1))                return "the expected value shifted RIGHT by one bit: sampling started one BCLK edge too late. The MSB is on the FIRST rising edge after ADCLRC rises (the edge where redge_adclrc is 1).";
        if (got[N-1:1] == exp[N-2:0])         return "the expected value shifted LEFT by one bit: the MSB was captured twice (or sampling started one edge early), so every bit landed one position too high.";
        if (got == rev)                       return "the bits are in reverse order (LSB first). The first bit on the wire is the MSB: store it in temp_rx_data[N-1] and count downwards.";
        if (got == exp_right)                 return "this is the RIGHT channel's sample. Only capture while ADCLRC is high (left), and do not restart the bit counter on the falling edge of ADCLRC.";
        if (got == exp_prev)                  return "this is the PREVIOUS frame's sample: valid pulsed one frame late, or sample_data was updated one frame after it was assembled.";
        if (got == (exp & ~(16'h1 << (N-1)))) return "only the MSB is missing: the MSB arrives on the very edge where ADCLRC has just risen (redge_adclrc), so it must be captured on that edge, before the bit counter starts.";
        if (got[N-1:1] == exp[N-1:1])         return "only the LSB is wrong: the last bit arrives on the same edge that finishes the word, so it must be taken straight from adcdat on that edge (registered temp bits are one edge behind).";
        if (got == ~exp)                      return "every bit inverted.";
        if (got == '0)                        return "all zeros: nothing was captured (is temp_rx_data written? is the bit index in range?).";
        return "no simple pattern; compare the edge table above with your bit index in the waveform.";
    endfunction

    // ---------------------------------------------------------------- scoreboard
    int received = 0, wrong = 0;
    int valid_len = 0;
    int edges_since_lrc = 0;         // BCLK rising edges since ADCLRC last rose
    logic prev_adclrc = 1'b0;
    logic [N-1:0] exp_prev = '0;

    always @(posedge bclk) begin
        prev_adclrc <= adclrc;
        if (adclrc && !prev_adclrc) edges_since_lrc <= 1; else edges_since_lrc <= edges_since_lrc + 1;

        if (valid) begin
            valid_len++;
            if (valid_len == 1 && received < LEN) begin
                automatic logic [N-1:0] exp = audio_left[on_wire];
                automatic string why = diagnose(sample_data, exp, audio_right[on_wire], exp_prev);
                received++;
                if (why == "")
                    $display("sample %0d: got 0x%04h, expected 0x%04h  OK   (valid seen %0d BCLK edges after ADCLRC rose)", received, sample_data, exp, edges_since_lrc);
                else begin
                    wrong++;
                    $display("sample %0d: got 0x%04h, expected 0x%04h  WRONG (valid seen %0d BCLK edges after ADCLRC rose)", received, sample_data, exp, edges_since_lrc);
                    $display("           -> %s", why);
                end
                if (edges_since_lrc < N || edges_since_lrc > N + 2)
                    $display("           note: valid should appear on the edge after the LSB (edge %0d) or the one after; it appeared after edge %0d.", N + 1, edges_since_lrc);
                exp_prev = exp;
            end
            if (valid_len == 2) begin
                wrong++;
                $display("           -> valid is still high on the next BCLK edge. It must be a single-cycle pulse: assert it on one edge and clear it on the next (the testbench counts one sample per pulse).");
            end
        end else begin
            valid_len = 0;
        end
    end

    // The model latches adc_left/adc_right at the start of each frame (frame_start
    // pulses). Remember which sample is now on the wire, then offer the next one.
    always @(posedge frame_start) begin
        on_wire <= frame;
        @(negedge bclk);
        if (frame < LEN - 1) frame <= frame + 1;
    end

    // ---------------------------------------------------------------- run
    initial begin
        `ifdef VERILATOR
        $dumpfile("waveform.fst");   // FST waveform (compact; GTKWave opens it). NB: a comment must not start with the word "verilator": that is a pragma.
        `else
        $dumpfile("waveform.vcd");   // ModelSim can only write VCD (open it in its Wave window or in GTKWave)
        `endif
        $dumpvars();
        $timeformat(-9, 0, " ns", 8);    // print times in ns
        $display("Codec model: %s, %0d-bit, master mode. BCLK = XCK/6 = 3.072 MHz, 64 BCLK per frame.", format_name(codec_regs[7][1:0]), iwl_bits(codec_regs[7][3:2]));
        // wait for LEN frames plus a bit
        repeat (LEN + 1) @(posedge frame_start);
        repeat (40) @(posedge bclk);
        $display("\n%0d of %0d samples received, %0d wrong.", received, LEN, wrong);
        if (received < LEN) $display("valid pulsed fewer times than there were left-channel samples. Is valid asserted once per ADCLRC period, after the %0dth bit?", N);
        if (wrong != 0 || received != LEN) $fatal(1, "mic_load: %0d of %0d samples received, %0d wrong", received, LEN, wrong);
        $display("All samples correct. Compare the waveform against the edge table: the MSB sits on the first rising BCLK after ADCLRC rises.");
        $display("ALL TESTS PASSED: mic_load");
        $finish();
    end

    initial begin
        #(XCK_T * 384 * (LEN + 4));   // (LEN+4) frames worth of time
        $fatal(1, "Taking too long! Did you assert valid at all?");
    end

endmodule

