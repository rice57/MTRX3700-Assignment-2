`timescale 1ns/1ps
/*
 *  tb_peak_hyst: the two-threshold picker on a 64-column normalised profile (thr_lo 24, thr_hi 104
 *  unless stated). One profile holds every case, each at known columns:
 *     0      a run starting at column 0 (130)                                  -> boundary 0
 *    10..12  twin spikes 200, 60, 220: the dip stays above thr_lo              -> ONE boundary, at 12
 *    20..22  twin spikes 200, 10, 210: the dip falls below thr_lo              -> two runs, 20 and 22
 *    30..32  a bump 50, 90, 60 that never passes thr_hi                         -> dropped
 *    40..41  a plateau 255, 255                                                 -> one boundary, the FIRST: 40
 *    48..50  150, 24, 160: exactly thr_lo is NOT above it                       -> two runs, 48 and 50
 *    55      a lone 104: exactly thr_hi is NOT above it                         -> dropped
 *    62..63  150, 180 running into the last column (closed by the flush)       -> boundary 63
 *  Expected lists are written out by hand for: min_gap 1 (all eight), min_gap 4 (20/22 and 48/50 merge,
 *  keeping the larger: 22 and 50), thr_hi 250 (only the plateau), thr_lo 70 (the 10..12 dip now splits),
 *  and NMAX overflow (12 separate peaks, only the first 8 kept). Then 40 random profiles with random
 *  thresholds and min_gap are checked against a model of the same rules written here. Every walk must
 *  pulse done once and leave busy low.
 */
module tb_peak_hyst;
    localparam int W = 64, NW = 8, NMAX = 8, XW = $clog2(W), CW = $clog2(NMAX) + 1;
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, start = 0;
    logic [NW-1:0] thr_lo, thr_hi;  logic [XW-1:0] min_gap;
    logic [XW-1:0] rd_x;  logic [NW-1:0] rd_val;
    logic busy, done;  logic [CW-1:0] count;  logic [$clog2(NMAX)-1:0] idx = '0;  logic [XW-1:0] pos_of;

    peak_hyst #(.W(W), .NW(NW), .NMAX(NMAX)) dut (.*);

    logic [NW-1:0] prof [W];
    always @(posedge clk) rd_val <= prof[rd_x];          // profile_norm's read port: 1-clock latency

    int dones = 0;
    always @(posedge clk) if (done) dones++;

    // ---- a model of the rules, for the random profiles ----
    int m_n;  int m_list [NMAX];
    task automatic model(input int lo, input int hi, input int gap);
        bit in_run, have; int rmax, rpos, lpos, lval;
        in_run = 0; have = 0; m_n = 0; rmax = 0; rpos = 0; lpos = 0; lval = 0;
        for (int c = 0; c <= W; c++) begin
            bit close;
            close = 0;
            if (c < W && int'(prof[c]) > lo) begin
                if (!in_run) begin in_run = 1; rmax = prof[c]; rpos = c; end
                else if (int'(prof[c]) > rmax) begin rmax = prof[c]; rpos = c; end
            end else if (in_run) begin close = 1; in_run = 0; end
            if (close && rmax > hi) begin
                if (have && (rpos - lpos) < gap) begin
                    if (rmax > lval) begin m_list[m_n - 1] = rpos; lpos = rpos; lval = rmax; end
                end else if (m_n < NMAX) begin
                    m_list[m_n] = rpos; m_n++; lpos = rpos; lval = rmax; have = 1;
                end
            end
        end
    endtask

    // ---- one walk, checked against an expected list ----
    task automatic walk(input string name, input int lo, input int hi, input int gap, input int exp_pos[]);
        int d0;
        thr_lo = NW'(lo); thr_hi = NW'(hi); min_gap = XW'(gap);
        d0 = dones;
        @(negedge clk); start = 1; @(negedge clk); start = 0;
        wait (dones == d0 + 1); @(negedge clk);
        if (busy) $fatal(1, "FAIL: %s: busy after done", name);
        if (int'(count) != exp_pos.size()) $fatal(1, "FAIL: %s: %0d boundaries, expected %0d", name, count, exp_pos.size());
        for (int i = 0; i < exp_pos.size(); i++) begin
            idx = i[$clog2(NMAX)-1:0]; #1;
            if (int'(pos_of) != exp_pos[i]) $fatal(1, "FAIL: %s: boundary %0d at %0d, expected %0d", name, i, pos_of, exp_pos[i]);
        end
        repeat (2) @(negedge clk);
        if (dones != d0 + 1) $fatal(1, "FAIL: %s: %0d done pulses", name, dones - d0);
    endtask

    // a hand-written case: the model must agree with the hand answer, and so must the hardware
    task automatic hand(input string name, input int lo, input int hi, input int gap, input int exp_pos[]);
        model(lo, hi, gap);
        if (m_n != exp_pos.size()) $fatal(1, "FAIL: %s: the bench's own model disagrees with the hand answer", name);
        for (int i = 0; i < m_n; i++) if (m_list[i] != exp_pos[i]) $fatal(1, "FAIL: %s: the bench's own model disagrees at %0d", name, i);
        walk(name, lo, hi, gap, exp_pos);
        $display("%-40s %0d boundaries: %p", name, exp_pos.size(), exp_pos);
    endtask

    initial begin
        int exp_r [];
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(posedge clk); reset = 0;

        for (int i = 0; i < W; i++) prof[i] = '0;
        prof[0]  = 130;
        prof[10] = 200; prof[11] = 60; prof[12] = 220;
        prof[20] = 200; prof[21] = 10; prof[22] = 210;
        prof[30] = 50;  prof[31] = 90; prof[32] = 60;
        prof[40] = 255; prof[41] = 255;
        prof[48] = 150; prof[49] = 24; prof[50] = 160;
        prof[55] = 104;
        prof[62] = 150; prof[63] = 180;

        hand("min_gap 1: every accepted run",     24, 104, 1, '{0, 12, 20, 22, 40, 48, 50, 63});
        hand("min_gap 4: close pairs merge",      24, 104, 4, '{0, 12, 22, 40, 50, 63});
        hand("thr_hi 250: only the plateau",      24, 250, 1, '{40});
        hand("thr_lo 70: the 10..12 dip splits",  70, 104, 1, '{0, 10, 12, 20, 22, 40, 48, 50});

        for (int i = 0; i < W; i++) prof[i] = '0;      // 12 separate peaks, NMAX = 8
        for (int k = 0; k < 12; k++) prof[2 + 5 * k] = NW'(120 + k);
        hand("12 peaks, NMAX 8: first 8 kept",    24, 104, 1, '{2, 7, 12, 17, 22, 27, 32, 37});

        for (int t = 0; t < 40; t++) begin             // random sparse profiles
            int lo, hi, gap;
            for (int i = 0; i < W; i++) prof[i] = ($urandom_range(0, 3) == 0) ? NW'($urandom_range(0, 255)) : NW'($urandom_range(0, 30));
            lo  = $urandom_range(0, 80);
            hi  = $urandom_range(lo, 230);
            gap = $urandom_range(1, 8);
            model(lo, hi, gap);
            exp_r = new[m_n];
            for (int i = 0; i < m_n; i++) exp_r[i] = m_list[i];
            walk("random profile", lo, hi, gap, exp_r);
        end
        $display("ALL TESTS PASSED: tb_peak_hyst (5 hand-written cases, 40 random profiles)");
        $finish;
    end
    initial begin #5_000_000; $fatal(1, "FAIL: timeout"); end
endmodule
