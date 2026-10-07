`timescale 1ns/1ps
/*
 *  window_function.sv -- Hamming window on each 1024-sample frame, before the FFT input buffer.
 *
 *      y[n] = x[n] * w[n],   w[n] = 0.54 - 0.46 cos(2 pi n / (N-1))     n = 0 .. N-1, then wraps
 *
 *  x, y: signed W-bit samples (16-bit at 12 kHz). w: unsigned Q1.15 from data/hamming_1024.hex (scripts/gen_hamming.py),
 *  held in a block-RAM ROM (registered read). The product is Q1.15 x Q15.0 -> keep bits [30:15].
 *  n counts accepted samples, so it lines up with the frames only if the input buffer takes every sample
 *  (it does: the FFT drains 1024 words in ~1024 FFT clocks, faster than the 12 kHz input).
 *  Latency 2 clocks; samples arrive thousands of clocks apart, so no back-pressure stage is needed:
 *  x_ready simply follows y_ready.
 */
module window_function #(
    parameter int    W         = 16,
    parameter int    NSamples  = 1024,
    parameter string INIT_FILE = "data/hamming_1024.hex"   // relative to home/, where the test runner and Quartus run
) (
    input  logic                clk,
    input  logic                reset,
    input  logic signed [W-1:0] x_data,
    input  logic                x_valid,
    output logic                x_ready,
    output logic signed [W-1:0] y_data,
    output logic                y_valid,
    input  logic                y_ready
);
    assign x_ready = y_ready;

    logic [15:0] rom [0:NSamples-1];                      // Q1.15 coefficients
    initial $readmemh(INIT_FILE, rom);

    logic [$clog2(NSamples)-1:0] n;                 // position in the frame
    logic [15:0]          w_q;                      // ROM output (registered: M10K)
    logic signed [W-1:0]  x_q;
    logic                 v1;
    /* verilator lint_off UNUSEDSIGNAL */
    logic signed [W+16:0] prod;                     // signed x times unsigned w (as 17-bit signed); top 2 and low 15 bits dropped
    /* verilator lint_on UNUSEDSIGNAL */

    assign prod = x_q * $signed({1'b0, w_q});

    always_ff @(posedge clk) begin
        if (reset) begin
            n <= '0; v1 <= 1'b0; y_valid <= 1'b0;
        end else begin
            v1 <= x_valid & x_ready;                                 // stage 1: read ROM, hold sample
            if (x_valid & x_ready) begin
                w_q <= rom[n];
                x_q <= x_data;
                n   <= (n == $clog2(NSamples)'(NSamples-1)) ? '0 : n + 1'b1;
            end
            y_valid <= v1;                                           // stage 2: multiply, drop 15 fraction bits
            if (v1) y_data <= prod[W+14:15];
        end
    end
endmodule
