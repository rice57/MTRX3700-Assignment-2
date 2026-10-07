`timescale 1ns/1ps
/*
 *  tb_fft_mag_sq.sv -- self-checking test of fft_mag_sq (Lesson 4, Task 3.2b): mag_sq = real^2 + imag^2.
 *
 *  A reference pipeline in this bench computes the expected 33-bit value with 64-bit integers and delays it by
 *  the same 2 clocks. Every cycle (valid or not) mag_valid must match the delayed valid, and every valid output
 *  must match the delayed value. Inputs: corner cases first (0, +-1, the most negative number, mixed signs),
 *  then random pairs with random gaps in fft_valid.
 */
module tb_fft_mag_sq;
    localparam int W = 16;
    localparam int NRANDOM = 4000;

    logic clk = 0, reset = 1'b1;
    always #10 clk = ~clk;

    logic                 fft_valid = 1'b0;
    logic signed [W-1:0]  fft_real = '0, fft_imag = '0;
    logic        [W*2:0]  mag_sq;
    logic                 mag_valid;

    fft_mag_sq #(.W(W)) dut (.clk(clk), .reset(reset), .fft_valid(fft_valid),
                             .fft_imag(fft_imag), .fft_real(fft_real), .mag_sq(mag_sq), .mag_valid(mag_valid));

    // reference: 2 pipeline stages
    logic [W*2:0] exp_q0, exp_q1;
    logic         v_q0, v_q1;
    always_ff @(posedge clk) begin
        exp_q0 <= (W*2+1)'(longint'(fft_real) * longint'(fft_real) + longint'(fft_imag) * longint'(fft_imag));
        v_q0   <= fft_valid;
        exp_q1 <= exp_q0;
        v_q1   <= v_q0;
    end

    int sent = 0, received = 0;
    always @(negedge clk) begin
        if (!reset) begin
            if (mag_valid !== v_q1)
                $fatal(1, "mag_valid = %b but an input was %s 2 clocks ago", mag_valid, v_q1 ? "valid" : "not valid");
            if (v_q1) begin
                if (mag_sq !== exp_q1)
                    $fatal(1, "output %0d: mag_sq = %0d, expected %0d", received, mag_sq, exp_q1);
                received++;
            end
        end
    end

    task automatic put(input int re, input int im, input logic v);
        @(negedge clk);
        fft_real  = re[W-1:0];
        fft_imag  = im[W-1:0];
        fft_valid = v;
        if (v) sent++;
    endtask

    int corner [0:11][0:1] = '{'{0, 0}, '{1, 0}, '{-1, 0}, '{0, 1}, '{0, -1}, '{32767, 32767}, '{-32768, -32768},
                               '{32767, -32768}, '{-32768, 0}, '{0, -32768}, '{12345, -23456}, '{-1, -1}};

    initial begin
        repeat (4) @(negedge clk);
        reset = 1'b0;
        for (int i = 0; i < 12; i++) put(corner[i][0], corner[i][1], 1'b1);        // contiguous
        put(0, 0, 1'b0);
        for (int i = 0; i < NRANDOM; i++)
            put($signed(16'($urandom)), $signed(16'($urandom)), ($urandom % 4) != 0);   // random, ~75 % valid
        put(0, 0, 1'b0);
        repeat (6) @(negedge clk);
        if (received != sent) $fatal(1, "sent %0d valid inputs but received %0d valid outputs", sent, received);
        $display("ALL TESTS PASSED: fft_mag_sq");
        $finish;
    end
endmodule
