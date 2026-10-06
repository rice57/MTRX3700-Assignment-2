`timescale 1ns/1ps
// Self-checking: three frames through the window. Frame A: all +0x4000 (0.5). Frame B: all -0x4000.
// Frame C: 0x4000 again (the index must have wrapped back to 0). Expected values are computed here
// from the window formula, not read from the ROM file.
module tb_window_function;
    localparam int N = 1024;
    logic clk = 0; always #5 clk = ~clk;
    logic reset = 1, xv = 0, xr, yv;
    logic signed [15:0] xd = 0, yd;
    window_function dut (.clk, .reset, .x_data(xd), .x_valid(xv), .x_ready(xr),
        .y_data(yd), .y_valid(yv), .y_ready(1'b1));

    function automatic int coeff(int n);           // the same rounding as gen_hamming.py
        real w = 0.54 - 0.46 * $cos(2.0 * 3.14159265358979 * n / (N - 1));
        int  c = int'($floor(w * 32768.0 + 0.5));
        return (c > 32767) ? 32767 : c;
    endfunction

    int got [0:N-1];
    int frame_val [3] = '{16'sh4000, -16'sh4000, 16'sh4000};
    int idx = 0, fr = 0;
    always @(posedge clk) if (yv) begin
        automatic int exp_v = (frame_val[fr] * coeff(idx)) >>> 15;
        if (yd !== 16'(exp_v)) $fatal(1, "frame %0d n=%0d: got %0d, expected %0d", fr, idx, yd, exp_v);
        if (fr == 0) got[idx] = yd;
        idx++; if (idx == N) begin idx = 0; fr++; end
    end

    initial begin
        repeat (3) @(posedge clk); reset = 0;
        for (int f = 0; f < 3; f++)
            for (int n = 0; n < N; n++) begin
                @(negedge clk); xd = 16'(frame_val[f]); xv = 1; @(negedge clk); xv = 0;
                repeat (3) @(negedge clk);                   // samples arrive sparsely, as at 12 kHz
            end
        repeat (10) @(posedge clk);
        if (fr != 3) $fatal(1, "expected 3 frames out, got %0d", fr);
        // shape checks that a wrong window or a shifted index would fail
        for (int n = 0; n < N/2; n++) if (got[n] != got[N-1-n]) $fatal(1, "not symmetric at n=%0d", n);
        if (got[0] < 1300 || got[0] > 1320) $fatal(1, "ends should be 0.08 x 0x4000 = 1310, got %0d", got[0]);
        if (got[N/2] < 16380) $fatal(1, "centre should be ~0x4000, got %0d", got[N/2]);
        $display("ALL TESTS PASSED: window_function");
        $finish;
    end
endmodule
