`timescale 1ns/1ps
/*
 *  tb_decimate.sv -- self-checking test of decimate (low-pass filter, then keep 1 filter output in 4).
 *
 *  decimate contains the filter, so the output is NOT the input ramp. For every filter output the bench checks:
 *    1. y_valid is high on exactly every 4th filter output (the 1st, 5th, 9th ...) and at no other time
 *       (catches "keeps 1 in 3" and any other wrong factor),
 *    2. a kept value equals that filter output (conv_output_data[31:16]),
 *    3. a kept value equals the true filtered value / 4, computed here with 64-bit integers from the 41 taps
 *       (low_pass_conv scales by 1/4, so the output cannot wrap).
 *  Stimulus: a full-scale 1 kHz sine at 48 kHz (a plain 3.1x gain would wrap it), then the input that gives the
 *  filter its largest possible output (every sample = full scale with the sign of the tap it meets).
 *  Samples are 64 clocks apart, as at 48 kHz on the 3.072 MHz BCLK; the filter needs at least 43.
 */
module tb_decimate;
    localparam int N     = 41;                       // taps
    localparam int NS    = 600;                      // input samples
    localparam int PEAKN = 520;                      // filter output index that gets the worst-case input

    // The filter's 41 taps as integers (the hex table in low_pass_conv.sv); gain = sum / 65536 = 3.149.
    localparam longint H [0:N-1] = '{0, 20, 63, 80, 0, -245, -682, -1272, -1887, -2322, -2317, -1611, 0, 2605, 6132,
                                     10336, 14819, 19083, 22603, 24925, 25736, 24925, 22603, 19083, 14819, 10336,
                                     6132, 2605, 0, -1611, -2317, -2322, -1887, -1272, -682, -245, 0, 80, 63, 20, 0};

    logic clk = 0;
    always #5 clk = ~clk;

    logic                x_valid = 1'b0;
    logic signed [15:0]  x_data  = '0;
    logic                x_ready;
    logic                y_valid;
    logic signed [15:0]  y_data;

    decimate #(.W(16), .DECIMATE_FACTOR(4)) dut (
        .clk(clk), .x_valid(x_valid), .x_ready(x_ready), .x_data(x_data),
        .y_valid(y_valid), .y_ready(1'b1), .y_data(y_data));

    int     nfilt = 0, nkept = 0;
    longint acc, exp_y, worst_exp = 0, max_abs = 0;

    // ---------------------------------------------------------------- stimulus
    longint xs [0:NS-1];
    initial begin
        for (int n = 0; n < NS; n++) xs[n] = 0;
        for (int n = 0; n < 400; n++) xs[n] = $rtoi(32767.0 * $sin(6.283185307179586 * 1000.0 * n / 48000.0));
        for (int k = 0; k < N; k++)                                    // worst case at filter output PEAKN
            xs[PEAKN - k] = (H[k] > 0) ? 32767 : (H[k] < 0) ? -32767 : 0;

        repeat (3) @(negedge clk);
        for (int n = 0; n < NS; n++) begin
            x_data = xs[n][15:0]; x_valid = 1'b1;
            @(negedge clk);
            x_valid = 1'b0;
            repeat (63) @(negedge clk);
        end
        repeat (60) @(negedge clk);
        if (nfilt != NS)       $fatal(1, "%0d samples in but %0d filter outputs", NS, nfilt);
        if (nkept != NS / 4)   $fatal(1, "%0d filter outputs but %0d kept (expected %0d)", nfilt, nkept, NS / 4);
        $display("worst-case output %0d (largest |y| seen %0d, int16 max 32767)", worst_exp, max_abs);
        if (worst_exp < 30000) $fatal(1, "the worst-case input did not reach the expected output level");
        $display("ALL TESTS PASSED: decimate");
        $finish;
    end

    // ---------------------------------------------------------------- checker
    always @(posedge clk) begin
        if (!dut.conv_output_valid && y_valid)
            $fatal(1, "y_valid high without a filter output");
        if (dut.conv_output_valid) begin
            if (y_valid !== ((nfilt % 4) == 0))
                $fatal(1, "filter output %0d: y_valid = %b, expected %b (one in every 4)", nfilt, y_valid, (nfilt % 4) == 0);
            if (y_valid) begin
                nkept++;
                if (y_data !== dut.conv_output_data[31:16])
                    $fatal(1, "filter output %0d: kept value %0d is not the filter output %0d", nfilt, y_data, $signed(dut.conv_output_data[31:16]));
                max_abs = ($signed(y_data) < 0 ? -$signed(y_data) : $signed(y_data)) > max_abs
                          ? ($signed(y_data) < 0 ? -$signed(y_data) : $signed(y_data)) : max_abs;
            end
            if (nfilt >= N) begin                                      // after the filter's memory is full of real samples
                acc = 0;
                for (int k = 0; k < N; k++) acc += H[k] * xs[nfilt - k];
                exp_y = acc >>> 18;                                    // 16 fraction bits, and the 1/4
                if (nfilt == PEAKN) worst_exp = exp_y;
                if (y_valid && y_data !== exp_y[15:0])
                    $fatal(1, "filter output %0d: y_data = %0d, true filtered value = %0d (wrapped?)", nfilt, y_data, exp_y);
            end
            nfilt++;
        end
    end

    initial begin
        #(10 * 64 * (NS + 10));
        $fatal(1, "timeout");
    end
endmodule
