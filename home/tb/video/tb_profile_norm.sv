`timescale 1ns/1ps
/*
 *  tb_profile_norm: normalising a 16-column profile, six cases run back to back.
 *
 *  The bench plays col_profile's read port (1-clock latency) and, for every case, computes here
 *      max = largest P(x);  R = (max < 256) ? 0 : floor(2^24 / max);  n(x) = min(255, (P(x) * R) >> 16)
 *  and checks: max_val, recip, every value on the display tap (each column exactly once, right
 *  value), every value read back through the picker's port after `done`, one `done` pulse, and busy
 *  low again afterwards.
 *    1  mixed values up to the largest real profile (52,020), maximum in the middle
 *    2  the maximum in column 0 AND column W-1 (a tie at both ends of the walk)
 *    3  a maximum of 4096, which divides 2^24: n(max) would be 256, so the cap to 255 must act
 *    4  a maximum of exactly 256, the smallest that is normalised (R = 65,536)
 *    5  a maximum of 255: treated as no edges, every n = 0
 *    6  all zero
 */
module tb_profile_norm;
    localparam int W = 16, AW = 20, NW = 8, RSH = 24, MIN_MAX = 256, XW = $clog2(W);
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, start = 0;
    logic [XW-1:0] rd_x;  logic [AW-1:0] rd_val;
    logic busy, done;  logic [AW-1:0] max_val;  logic [RSH:0] recip;
    logic [XW-1:0] nrd_x = '0;  logic [NW-1:0] nrd_val;
    logic nwr;  logic [XW-1:0] nwr_x;  logic [NW-1:0] nwr_val;

    profile_norm #(.W(W), .AW(AW), .NW(NW), .RSH(RSH), .MIN_MAX(MIN_MAX)) dut (.*);

    // col_profile's read port, as the bench's own RAM
    logic [AW-1:0] P [W];
    always @(posedge clk) rd_val <= P[rd_x];

    // the model
    longint m, r;
    int expect_n [W];
    task automatic model();
        m = 0;
        for (int i = 0; i < W; i++) if (P[i] > m) m = P[i];
        r = (m < MIN_MAX) ? 0 : (longint'(1) << RSH) / m;
        for (int i = 0; i < W; i++) begin
            longint n;
            n = (longint'(P[i]) * r) >> (RSH - NW);
            expect_n[i] = (n > 255) ? 255 : int'(n);
        end
    endtask

    // the display tap: each column once, with the right value
    int tap_seen [W];
    int dones = 0, tap_count = 0;
    always @(posedge clk) begin
        if (done) dones++;
        if (nwr) begin
            if (tap_seen[nwr_x] != 0) $fatal(1, "FAIL: column %0d written twice in one sweep", nwr_x);
            tap_seen[nwr_x] = 1;
            if (int'(nwr_val) != expect_n[nwr_x])
                $fatal(1, "FAIL: tap column %0d = %0d, expected %0d (max %0d, R %0d)", nwr_x, nwr_val, expect_n[nwr_x], m, r);
            tap_count++;
        end
    end

    task automatic run_case(input string name);
        int d0;
        model();
        for (int i = 0; i < W; i++) tap_seen[i] = 0;
        tap_count = 0; d0 = dones;
        @(negedge clk); start = 1; @(negedge clk); start = 0;
        wait (dones == d0 + 1); @(negedge clk);
        if (busy) $fatal(1, "FAIL: %s: still busy after done", name);
        if (longint'(max_val) != m) $fatal(1, "FAIL: %s: max %0d, expected %0d", name, max_val, m);
        if (longint'(recip) != r)   $fatal(1, "FAIL: %s: R %0d, expected %0d", name, recip, r);
        if (tap_count != W) $fatal(1, "FAIL: %s: %0d columns on the tap, expected %0d", name, tap_count, W);
        for (int i = 0; i < W; i++) begin                       // read back through the picker's port
            nrd_x = XW'(i); @(negedge clk);
            if (int'(nrd_val) != expect_n[i]) $fatal(1, "FAIL: %s: read-back column %0d = %0d, expected %0d", name, i, nrd_val, expect_n[i]);
        end
        repeat (3) @(negedge clk);
        if (dones != d0 + 1) $fatal(1, "FAIL: %s: %0d done pulses, expected 1", name, dones - d0);
        $display("%-34s max %6d  R %6d  n = %p", name, m, r, expect_n);
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(posedge clk); reset = 0;
        for (int i = 0; i < W; i++) P[i] = AW'((i * 7919 + 1234) % 40000);
        P[9] = 52020;                                   run_case("1 mixed, max 52020 in the middle");
        for (int i = 0; i < W; i++) P[i] = AW'(i * 300);
        P[0] = 9000; P[W-1] = 9000;                     run_case("2 max at both ends");
        for (int i = 0; i < W; i++) P[i] = AW'(i * 200);
        P[5] = 4096;                                    run_case("3 max 4096: cap at 255");
        for (int i = 0; i < W; i++) P[i] = AW'(i * 16);
        P[3] = 256;                                     run_case("4 max 256: smallest normalised");
        for (int i = 0; i < W; i++) P[i] = AW'(i * 16);
        P[3] = 255;                                     run_case("5 max 255: no edges, all zero");
        for (int i = 0; i < W; i++) P[i] = '0;          run_case("6 all zero");
        $display("ALL TESTS PASSED: tb_profile_norm");
        $finish;
    end
    initial begin #2_000_000; $fatal(1, "FAIL: timeout"); end
endmodule
