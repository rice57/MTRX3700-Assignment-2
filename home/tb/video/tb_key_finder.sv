`timescale 1ns/1ps
/*
 *  tb_key_finder: the whole key-finding pipeline on a synthetic 64x16 "piano": white keys (220)
 *  separated by one-pixel dark gaps (40) at columns 6, 16, 26, 36, 46, 56.
 *
 *  What each detector must report for a one-pixel dark line at column g:
 *    Sobel |Gx| at column c is 4*|p(c+1) - p(c-1)|: 4*180 = 720 at c = g-1 and c = g+1, 0 at g.
 *    1-D 4*|p(c) - p(c-1)|: 720 at c = g and c = g+1 (a plateau).
 *  Summed over rows Y0..Y1 (10 rows) every peak is 7200, which is also the maximum, so after
 *  normalising (R = floor(2^24/7200) = 2330, n = 7200*2330 >> 16 = 255) every peak column is 255 and
 *  every other column 0. With thr_lo 24 / thr_hi 104:
 *    Sobel: g-1 and g+1 are two separate runs (g is 0), both accepted, 2 apart; min_gap 4 keeps the
 *           first (equal values): boundary g-1.
 *    1-D:   g, g+1 is one run, a plateau; the first column is kept: boundary g.
 *  With K0 = 1 lane l is (b[1+l], b[2+l]). The normalised profile tap must show 255 at every boundary
 *  and 0 on a plain key (column 11); prof_max must be 7200 and the published thresholds 24 / 104.
 *  Results 2 and 4 are checked so that each comes from a clean sweep (the first after reset or after
 *  switching detectors may be partial or mixed); a raw profile that never cleared would double the
 *  maximum to 14400.
 *  The key-extent tap (ext_*, key_extent with YREF = 3H/4 = 12) is checked on every column it copies
 *  out: a key column is on a key from row 0 to the bottom (top 0, bottom H); a gap column is dark at
 *  row 12, so it has no key (top = H; bottom = 13, the first dark row below 12). Each copy pass must
 *  give all W columns, in order.
 */
module tb_key_finder;
    localparam int W = 64, H = 16, NMAX = 16, NL = 4, K0 = 1, Y0 = 3, Y1 = 12, GAP = 64;
    localparam int XW = $clog2(W), NG = 6, PEAK = 720 * (Y1 - Y0 + 1);
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, use_sobel = 1;
    logic [$clog2(W*H)-1:0] rom_addr; logic [7:0] rom_q;
    logic [7:0] thr_lo = 8'd24, thr_hi = 8'd104; logic [XW-1:0] min_gap = XW'(4);
    logic [7:0] res_thr_lo, res_thr_hi; logic [19:0] prof_max;
    logic result_valid, lanes_valid, prof_wr;
    logic [$clog2(NMAX):0] edge_count; logic [NMAX*XW-1:0] edge_list;
    logic [NL*XW-1:0] lane_x0, lane_x1; logic [XW-1:0] prof_wr_x; logic [7:0] prof_wr_val;
    logic edge_valid; logic [11:0] edge_val; logic [XW-1:0] edge_x; logic [$clog2(H)-1:0] edge_y;
    logic ext_wr; logic [XW-1:0] ext_x; logic [$clog2(H+1)-1:0] ext_top, ext_bot;
    localparam int YREF = (3 * H) / 4;

    key_finder #(.W(W), .H(H), .NMAX(NMAX), .NL(NL), .K0(K0), .Y0(Y0), .Y1(Y1), .GAP(GAP)) dut (.*);

    // the picture ROM (one clock of read latency, like image_rom)
    function automatic int pix(int x, int y); return ((x % 10) == 6) ? 40 : 220; endfunction
    always @(posedge clk) rom_q <= 8'(pix(int'(rom_addr) % W, int'(rom_addr) / W));

    // results and the profile tap
    int results = 0; int prof [W];
    always @(posedge clk) begin
        if (result_valid) results++;
        if (prof_wr) prof[prof_wr_x] = int'(prof_wr_val);
    end

    // every sample of the exported edge stream must match the selected detector, computed here from
    // the picture (the lines are vertical, so the row does not matter):
    //   Sobel |Gx| at x = 4*|p(x+1) - p(x-1)|,   1-D at x = 4*|p(x) - p(x-1)|
    int edge_samples = 0;
    always @(posedge clk) if (edge_valid) begin : chk_edge
        int a, b, expect_v;
        a = use_sobel ? pix(int'(edge_x) + 1, 0) : pix(int'(edge_x), 0);
        b = pix(int'(edge_x) - 1, 0);
        expect_v = 4 * ((a > b) ? a - b : b - a);
        if (edge_val != expect_v)
            $fatal(1, "FAIL: %s edge stream at (%0d,%0d) = %0d, expected %0d", use_sobel ? "Sobel" : "1-D", edge_x, edge_y, edge_val, expect_v);
        edge_samples++;
    end

    // the key extents: every column, in order, once per pass
    int ext_next = 0, ext_passes = 0;
    always @(posedge clk) if (ext_wr) begin : chk_ext
        int et, eb;
        bit gap;
        gap = (int'(ext_x) % 10) == 6;
        et = gap ? H : 0;
        eb = gap ? YREF + 1 : H;
        if (int'(ext_x) != ext_next)
            $fatal(1, "FAIL: key extents: column %0d copied out, expected column %0d", ext_x, ext_next);
        if (int'(ext_top) != et || int'(ext_bot) != eb)
            $fatal(1, "FAIL: key extents of column %0d = %0d..%0d, expected %0d..%0d", ext_x, ext_top, ext_bot, et, eb);
        ext_next = (ext_next == W - 1) ? 0 : ext_next + 1;
        if (ext_next == 0) ext_passes++;
    end

    task automatic check_result(input bit sob);
        int b [NG];
        string name;
        name = sob ? "Sobel" : "1-D";
        for (int i = 0; i < NG; i++) b[i] = 6 + 10 * i - (sob ? 1 : 0);
        if (edge_count != NG) $fatal(1, "FAIL: %s: %0d boundaries, expected %0d", name, edge_count, NG);
        for (int i = 0; i < NG; i++)
            if (edge_list[i*XW +: XW] != XW'(b[i]))
                $fatal(1, "FAIL: %s: boundary %0d at %0d, expected %0d", name, i, edge_list[i*XW +: XW], b[i]);
        if (!lanes_valid) $fatal(1, "FAIL: %s: lanes not valid", name);
        for (int l = 0; l < NL; l++) begin
            if (lane_x0[l*XW +: XW] != XW'(b[K0+l]))   $fatal(1, "FAIL: %s: lane %0d starts at %0d, expected %0d", name, l, lane_x0[l*XW +: XW], b[K0+l]);
            if (lane_x1[l*XW +: XW] != XW'(b[K0+l+1])) $fatal(1, "FAIL: %s: lane %0d ends at %0d, expected %0d", name, l, lane_x1[l*XW +: XW], b[K0+l+1]);
        end
        for (int i = 0; i < NG; i++)
            if (prof[b[i]] != 255) $fatal(1, "FAIL: %s: normalised profile[%0d] = %0d, expected 255", name, b[i], prof[b[i]]);
        if (prof[11] != 0) $fatal(1, "FAIL: %s: normalised profile[11] = %0d on a plain key, expected 0", name, prof[11]);
        if (prof_max != 20'(PEAK)) $fatal(1, "FAIL: %s: profile maximum %0d, expected %0d", name, prof_max, PEAK);
        if (res_thr_lo != 8'd24 || res_thr_hi != 8'd104)
            $fatal(1, "FAIL: %s: published thresholds %0d / %0d, expected 24 / 104", name, res_thr_lo, res_thr_hi);
        $display("%s: %0d boundaries, lanes %0d..%0d, raw peaks %0d normalised to 255", name, edge_count, lane_x0[XW-1:0], lane_x1[NL*XW-1 -: XW], PEAK);
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (5) @(posedge clk); reset = 0;
        wait (results == 2); @(negedge clk); check_result(1);
        use_sobel = 0;
        wait (results == 4); @(negedge clk); check_result(0);
        if (edge_samples == 0) $fatal(1, "FAIL: the edge stream never produced a sample");
        if (ext_passes < 3) $fatal(1, "FAIL: only %0d key-extent passes in 4 sweeps", ext_passes);
        $display("ALL TESTS PASSED: tb_key_finder (%0d edge samples checked)", edge_samples);
        $finish;
    end
    initial begin #2_000_000; $fatal(1, "FAIL: timeout, only %0d results", results); end
endmodule
