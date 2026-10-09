`timescale 1ns/1ps
/*
 *  tb_key_finder_pictures: key_finder on the two supplied pictures, checked against the Python model.
 *
 *  scripts/key_reference.py computes, bit for bit, the profile and boundaries key_finder should produce
 *  for piano1 and piano2 with each detector (R-V3: normalised profile, two-threshold hysteresis
 *  picker), and writes thr_lo, thr_hi, min_gap and the expected boundary lists to
 *  images/key_expected.hex. (Run it first, and again whenever the pictures, rows, thresholds or min_gap
 *  change.) This bench runs two full-size key_finders side by side, one per picture, with those
 *  settings: results 2 with the 1-D detector, then results 4 with Sobel. Each must match the model
 *  exactly -- boundary count, every position, lanes_valid, all four lanes, and the published thresholds.
 *
 *  This is the "compare the notebook's boundaries with the hardware's" step, made automatic.
 *  About 320,000 clocks; waveforms only with +wave (two 320x240 pipelines make a large file).
 */
module tb_key_finder_pictures;
    localparam int W = 320, H = 240, NMAX = 32, NL = 4, K0 = 1, Y0 = 155, Y1 = 205, GAP = 256;
    localparam int XW = $clog2(W), AW = $clog2(W * H), NEXP = 3 + 4 * (NMAX + 1);

    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, use_sobel = 0;
    logic [19:0] exp_mem [0:NEXP-1];
    logic [7:0] thr_lo = '0, thr_hi = '0; logic [XW-1:0] min_gap = '0;
    logic [7:0] rlo0, rhi0, rlo1, rhi1;           // thresholds published with each pipeline's result

    // ---- two pictures, two pipelines ----
    logic [AW-1:0] addr0, addr1;  logic [7:0] q0, q1;
    logic rv0, rv1, lv0, lv1;
    logic [$clog2(NMAX):0] cnt0, cnt1;
    logic [NMAX*XW-1:0] lst0, lst1;
    logic [NL*XW-1:0] a0_0, a1_0, a0_1, a1_1;      // lane_x0 / lane_x1 of pipeline 0 and 1

    image_rom #(.W(W), .H(H), .MIF_FILE("images/piano1.mif"), .HEX_FILE("images/piano1.hex")) u_rom0 (
        .clk_a(clk), .addr_a(addr0), .q_a(q0), .clk_b(clk), .addr_b('0), .q_b());
    image_rom #(.W(W), .H(H), .MIF_FILE("images/piano2.mif"), .HEX_FILE("images/piano2.hex")) u_rom1 (
        .clk_a(clk), .addr_a(addr1), .q_a(q1), .clk_b(clk), .addr_b('0), .q_b());

    key_finder #(.W(W), .H(H), .NMAX(NMAX), .NL(NL), .K0(K0), .Y0(Y0), .Y1(Y1), .GAP(GAP)) u_kf0 (
        .clk, .reset, .rom_addr(addr0), .rom_q(q0), .use_sobel, .thr_lo, .thr_hi, .min_gap,
        .res_thr_lo(rlo0), .res_thr_hi(rhi0), .prof_max(),
        .result_valid(rv0), .edge_count(cnt0), .edge_list(lst0), .lanes_valid(lv0), .lane_x0(a0_0), .lane_x1(a1_0),
        .prof_wr(), .prof_wr_x(), .prof_wr_val(), .edge_valid(), .edge_val(), .edge_x(), .edge_y(),
        .ext_wr(), .ext_x(), .ext_top(), .ext_bot());
    key_finder #(.W(W), .H(H), .NMAX(NMAX), .NL(NL), .K0(K0), .Y0(Y0), .Y1(Y1), .GAP(GAP)) u_kf1 (
        .clk, .reset, .rom_addr(addr1), .rom_q(q1), .use_sobel, .thr_lo, .thr_hi, .min_gap,
        .res_thr_lo(rlo1), .res_thr_hi(rhi1), .prof_max(),
        .result_valid(rv1), .edge_count(cnt1), .edge_list(lst1), .lanes_valid(lv1), .lane_x0(a0_1), .lane_x1(a1_1),
        .prof_wr(), .prof_wr_x(), .prof_wr_val(), .edge_valid(), .edge_val(), .edge_x(), .edge_y(),
        .ext_wr(), .ext_x(), .ext_top(), .ext_bot());

    int results0 = 0, results1 = 0;
    always @(posedge clk) begin
        if (rv0) results0++;
        if (rv1) results1++;
    end

    // compare one pipeline's published result with the model (combo = picture*2 + detector)
    task automatic check(input string name, input int combo, input logic [$clog2(NMAX):0] cnt,
                         input logic [NMAX*XW-1:0] lst, input logic lv,
                         input logic [NL*XW-1:0] lx0, input logic [NL*XW-1:0] lx1);
        int base, n; logic exp_lv;
        base = 3 + combo * (NMAX + 1);
        n = int'(exp_mem[base]);
        if (int'(cnt) != n) $fatal(1, "FAIL: %s: %0d boundaries, model has %0d", name, cnt, n);
        for (int i = 0; i < n; i++)
            if (lst[i*XW +: XW] != XW'(exp_mem[base + 1 + i]))
                $fatal(1, "FAIL: %s: boundary %0d at %0d, model has %0d", name, i, lst[i*XW +: XW], exp_mem[base + 1 + i]);
        exp_lv = (n >= K0 + NL + 1);
        if (lv != exp_lv) $fatal(1, "FAIL: %s: lanes_valid = %0d, model says %0d", name, lv, exp_lv);
        if (exp_lv)
            for (int l = 0; l < NL; l++) begin
                if (lx0[l*XW +: XW] != XW'(exp_mem[base + 1 + K0 + l]))
                    $fatal(1, "FAIL: %s: lane %0d starts at %0d, model has %0d", name, l, lx0[l*XW +: XW], exp_mem[base + 1 + K0 + l]);
                if (lx1[l*XW +: XW] != XW'(exp_mem[base + 2 + K0 + l]))
                    $fatal(1, "FAIL: %s: lane %0d ends at %0d, model has %0d", name, l, lx1[l*XW +: XW], exp_mem[base + 2 + K0 + l]);
            end
        $write("%s: %0d boundaries:", name, n);
        for (int i = 0; i < n; i++) $write(" %0d", lst[i*XW +: XW]);
        $display("  lanes %s", exp_lv ? "valid" : "NOT valid");
    endtask

    initial begin
        `ifdef VERILATOR
        if ($test$plusargs("wave")) begin $dumpfile("waveform.fst"); $dumpvars(); end
        `else
        if ($test$plusargs("wave")) begin $dumpfile("waveform.vcd"); $dumpvars(); end
        `endif
        // written by scripts/key_reference.py; if this file is missing, run that script first
        $readmemh("images/key_expected.hex", exp_mem);
        thr_lo = 8'(exp_mem[0]); thr_hi = 8'(exp_mem[1]); min_gap = XW'(exp_mem[2]);
        $display("thr_lo = %0d, thr_hi = %0d, min_gap = %0d (from images/key_expected.hex)", thr_lo, thr_hi, min_gap);
        repeat (5) @(posedge clk); reset = 0;

        wait (results0 >= 2 && results1 >= 2); @(negedge clk);
        check("piano1 1-D  ", 0, cnt0, lst0, lv0, a0_0, a1_0);
        check("piano2 1-D  ", 2, cnt1, lst1, lv1, a0_1, a1_1);
        use_sobel = 1;                                  // results 3 and 4 come from whole Sobel sweeps
        wait (results0 >= 4 && results1 >= 4); @(negedge clk);
        check("piano1 Sobel", 1, cnt0, lst0, lv0, a0_0, a1_0);
        check("piano2 Sobel", 3, cnt1, lst1, lv1, a0_1, a1_1);
        if (rlo0 != thr_lo || rhi0 != thr_hi || rlo1 != thr_lo || rhi1 != thr_hi)
            $fatal(1, "FAIL: published thresholds %0d/%0d and %0d/%0d, expected %0d/%0d", rlo0, rhi0, rlo1, rhi1, thr_lo, thr_hi);

        $display("ALL TESTS PASSED: tb_key_finder_pictures");
        $finish;
    end
    initial begin #20_000_000; $fatal(1, "FAIL: timeout (%0d / %0d results)", results0, results1); end
endmodule
