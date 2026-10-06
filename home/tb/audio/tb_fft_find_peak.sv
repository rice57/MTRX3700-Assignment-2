`timescale 1ns/1ps
/*
 *  tb_fft_find_peak.sv -- self-checking test of fft_find_peak (Lesson 4, Task 3.2c).
 *
 *  The FFT delivers mag^2 for bins 0..1023 in bit-reversed order, so the i-th word is bin k = bitrev10(i).
 *  The peak is the largest value among bins k < 512 (the positive frequencies; k >= 512 are the mirror image).
 *  The reference here finds it the other way round: it computes k for every word and compares k < 512.
 *
 *  Frames: random, all zeros, a lone spike at bin 38 (440 Hz at 12 kHz / 1024 points), a larger value hiding in
 *  the negative half, then a frame cut short by mag_valid dropping (that partial frame must produce nothing).
 *  peak_valid must pulse for one clock per complete frame.
 */
module tb_fft_find_peak;
    localparam int NSamples = 1024;
    localparam int W        = 33;
    localparam int NBits    = 10;
    localparam int MAXF     = 16;

    logic clk = 0, reset = 1'b1;
    always #10 clk = ~clk;

    logic [W-1:0]     mag = '0;
    logic             mag_valid = 1'b0;
    logic [W-1:0]     peak;
    logic [NBits-1:0] peak_k;
    logic             peak_valid;

    fft_find_peak #(.NSamples(NSamples), .W(W), .NBits(NBits)) dut (
        .clk(clk), .reset(reset), .mag(mag), .mag_valid(mag_valid),
        .peak(peak), .peak_k(peak_k), .peak_valid(peak_valid));

    function automatic int bitrev10(input int i);
        int r = 0;
        for (int b = 0; b < NBits; b++) r |= ((i >> b) & 1) << (NBits - 1 - b);
        return r;
    endfunction

    logic [W-1:0] frame [0:NSamples-1];
    logic [W-1:0] exp_peak [0:MAXF-1];
    int           exp_k    [0:MAXF-1];
    int nexp = 0, npulses = 0;
    logic prev_valid = 1'b0;

    // ---------------------------------------------------------------- checker
    always @(negedge clk) begin
        if (!reset) begin
            if (peak_valid && prev_valid) $fatal(1, "peak_valid was high for more than one clock");
            if (peak_valid) begin
                if (npulses >= nexp)
                    $fatal(1, "peak_valid pulse %0d, but only %0d complete frames were sent", npulses, nexp);
                if (peak_k !== exp_k[npulses][NBits-1:0])
                    $fatal(1, "frame %0d: peak_k = %0d, expected %0d", npulses, peak_k, exp_k[npulses]);
                if (peak !== exp_peak[npulses])
                    $fatal(1, "frame %0d: peak = %0d, expected %0d", npulses, peak, exp_peak[npulses]);
                npulses++;
            end
            prev_valid = peak_valid;
        end
    end

    // ---------------------------------------------------------------- stimulus
    task automatic send(input int nwords, input bit complete);
        for (int i = 0; i < nwords; i++) begin
            @(negedge clk);
            mag       = frame[i];
            mag_valid = 1'b1;
        end
        if (complete) begin
            exp_peak[nexp] = '0;
            exp_k[nexp]    = 0;
            for (int i = 0; i < NSamples; i++) begin
                int k = bitrev10(i);
                if (k < NSamples/2 && frame[i] > exp_peak[nexp]) begin
                    exp_peak[nexp] = frame[i];
                    exp_k[nexp]    = k;
                end
            end
            nexp++;
        end
    endtask

    task automatic gap(input int cycles);
        repeat (cycles) begin
            @(negedge clk);
            mag_valid = 1'b0;
        end
    endtask

    task automatic fill_random(input int bits);
        for (int i = 0; i < NSamples; i++) frame[i] = W'({$urandom, $urandom}) >> (W - bits);
    endtask

    initial begin
        repeat (4) @(negedge clk);
        reset = 1'b0;

        fill_random(W);  send(NSamples, 1);                                      // two random frames back to back
        fill_random(W);  send(NSamples, 1);

        for (int i = 0; i < NSamples; i++) frame[i] = '0;                       // all zeros
        send(NSamples, 1);

        for (int i = 0; i < NSamples; i++) frame[i] = W'(i % 7);                // lone spike at k = 38
        frame[bitrev10(38)] = 33'd1000;
        send(NSamples, 1);
        gap(5);

        fill_random(20);                                                         // larger value in the negative half
        frame[bitrev10(300)]  = 33'd5000000;                                     // k = 300  (positive, wins)
        frame[bitrev10(700)]  = 33'h1_0000_0000;                                 // k = 700  (negative half, must be ignored)
        send(NSamples, 1);
        gap(3);

        fill_random(W);                                                          // interrupted frame: huge values, cut short
        for (int i = 0; i < 300; i++) frame[i] = {1'b1, 32'hFFFF_FFFF} - W'(i);
        send(300, 0);
        gap(3);                                                                  // mag_valid drops: counters restart
        fill_random(20);                                                         // a complete frame after it
        send(NSamples, 1);
        gap(10);

        if (npulses != nexp) $fatal(1, "sent %0d complete frames but saw %0d peak_valid pulses", nexp, npulses);
        $display("ALL TESTS PASSED: fft_find_peak");
        $finish;
    end

    initial begin
        #(20 * NSamples * 20);
        $fatal(1, "timeout");
    end
endmodule
