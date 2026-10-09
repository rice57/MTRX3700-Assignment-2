`timescale 1ns/1ps
/*
 *  tb_debug_views: views 1 and 2 on a small 64x48 screen (a 32x24 stored picture shown as 2x2 blocks).
 *
 *  The analysis clock (50 MHz) writes a known edge map and a known profile; the boundary list, lanes
 *  and both thresholds are set directly (in the real design they arrive through cdc_latch). Then the pixel
 *  clock (25 MHz) walks two whole frames with `advance` low on a random quarter of the clocks, so the
 *  stream stalls in the middle of lines and on block boundaries, not only in blanking. At every clock,
 *  both views' colours for the current pixel are checked against values computed here:
 *    view 1: grey = min(15, edge >> 4) of picture pixel (x/2, y/2), repeated to 8 bits per channel
 *    view 2: background, lane shading, boundary columns, normalised profile bar (n + n/2 lines; one
 *            column is 255, taller than the screen), the low threshold line (orange) and the high one
 *            (red), each two lines thick -- in that drawing order.
 *  Frame 2 turns lanes_valid off: no lane may be shaded.
 */
module tb_debug_views;
    localparam int H_RES = 64, V_RES = 48, W = 32, H = 24, NMAX = 8, NL = 4, ESHIFT = 4;
    localparam int XRW = $clog2(H_RES), YRW = $clog2(V_RES), XW = $clog2(W), YW = $clog2(H);

    logic clk = 0;    always #20 clk = ~clk;          // pixel clock, 25 MHz
    logic wr_clk = 0; always #10 wr_clk = ~wr_clk;    // analysis clock, 50 MHz

    logic [XRW-1:0] x = '0, x_next;  logic [YRW-1:0] y = '0, y_next;  logic advance = 1'b0;
    logic edge_valid = 1'b0; logic [11:0] edge_val = '0; logic [XW-1:0] edge_x = '0; logic [YW-1:0] edge_y = '0;
    logic prof_wr = 1'b0; logic [XW-1:0] prof_wr_x = '0; logic [7:0] prof_wr_val = '0;
    logic [$clog2(NMAX):0] edge_count; logic [NMAX*XW-1:0] edge_list;
    logic lanes_valid; logic [NL*XW-1:0] lane_x0, lane_x1; logic [7:0] thr_lo, thr_hi;
    logic [23:0] rgb_edges, rgb_profile;

    debug_views #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H), .NMAX(NMAX), .NL(NL),
                  .ESHIFT(ESHIFT)) dut (.*);

    // ---- the raster (what the Avalon-ST source does) ----
    always_comb begin
        if (x == XRW'(H_RES - 1)) begin
            x_next = '0;
            y_next = (y == YRW'(V_RES - 1)) ? '0 : y + 1'b1;
        end else begin
            x_next = x + 1'b1; y_next = y;
        end
    end
    always @(posedge clk) if (advance) begin x <= x_next; y <= y_next; end

    // ---- test data ----
    function automatic int edge_at(int cx, int cy); return (cx * 37 + cy * 23) % 400; endfunction  // below, in and above the 4-bit range
    function automatic int prof_at(int cx); return (cx == 20) ? 255 : cx; endfunction             // normalised; column 20 is taller than the screen
    int BND [5] = '{3, 9, 15, 21, 27};      // boundaries; lane l = (BND[l], BND[l+1])
    int lo_v = 10, hi_v = 20;                // lines at 10*1.5 = 15 (and 16) and 20*1.5 = 30 (and 31) lines up
    bit lanes_on;

    // ---- the expected colours ----
    function automatic logic [23:0] exp_edges(int px, int py);
        int v; logic [3:0] e;
        v = edge_at(px / 2, py / 2) >> ESHIFT;
        e = (v > 15) ? 4'd15 : 4'(v);
        return {e, e, e, e, e, e};
    endfunction
    function automatic logic [23:0] exp_profile(int px, int py);
        int cx, up, bh, th, tl; bit bnd, lane, odd; logic [23:0] c;
        cx = px / 2; up = V_RES - 1 - py; bh = prof_at(cx) + (prof_at(cx) >> 1);
        th = hi_v + (hi_v >> 1); tl = lo_v + (lo_v >> 1);
        bnd = 0; lane = 0; odd = 0;
        for (int i = 0; i < 5; i++) if (BND[i] == cx) bnd = 1;
        if (lanes_on) for (int l = 0; l < NL; l++) if (cx >= BND[l] && cx < BND[l+1]) begin lane = 1; odd = (l % 2 == 1); end
        c = 24'h101010;
        if (lane) c = odd ? 24'h183058 : 24'h102040;
        if (bnd)  c = 24'h00C000;
        if (up < bh) c = bnd ? 24'h60FF60 : 24'hFFD020;
        if (up == tl || up == tl + 1) c = 24'hFF9A20;
        if (up == th || up == th + 1) c = 24'hFF2020;
        return c;
    endfunction

    // ---- one frame, with random stalls, checking every clock ----
    int checked = 0;
    task automatic run_frame(input string what);
        int n;
        n = 0;
        while (n < H_RES * V_RES) begin
            @(negedge clk);
            if (rgb_edges !== exp_edges(x, y))
                $fatal(1, "FAIL: %s: view 1 at (%0d,%0d) = %06h, expected %06h", what, x, y, rgb_edges, exp_edges(x, y));
            if (rgb_profile !== exp_profile(x, y))
                $fatal(1, "FAIL: %s: view 2 at (%0d,%0d) = %06h, expected %06h", what, x, y, rgb_profile, exp_profile(x, y));
            checked++;
            advance = ($urandom_range(0, 3) != 0);       // stall on about a quarter of the clocks
            if (advance) n++;
        end
        @(negedge clk); advance = 1'b0;                  // back at (0,0)
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        // results, as cdc_latch would deliver them
        edge_list = '0;
        for (int i = 0; i < 5; i++) edge_list[i*XW +: XW] = XW'(BND[i]);
        edge_count = 5;                                  // entries 5..7 are 0: column 0 must NOT be a boundary
        for (int l = 0; l < NL; l++) begin
            lane_x0[l*XW +: XW] = XW'(BND[l]);
            lane_x1[l*XW +: XW] = XW'(BND[l+1]);
        end
        lanes_valid = 1'b1; lanes_on = 1'b1;
        thr_lo = 8'(lo_v); thr_hi = 8'(hi_v);
        // the analysis clock writes the edge map and the profile
        for (int cy = 0; cy < H; cy++) for (int cx = 0; cx < W; cx++) begin
            @(negedge wr_clk); edge_valid = 1'b1; edge_val = 12'(edge_at(cx, cy)); edge_x = XW'(cx); edge_y = YW'(cy);
        end
        @(negedge wr_clk); edge_valid = 1'b0;
        for (int cx = 0; cx < W; cx++) begin
            @(negedge wr_clk); prof_wr = 1'b1; prof_wr_x = XW'(cx); prof_wr_val = 8'(prof_at(cx));
        end
        @(negedge wr_clk); prof_wr = 1'b0;
        repeat (4) @(posedge clk);                       // let the last writes land
        run_frame("lanes on");
        lanes_valid = 1'b0; lanes_on = 1'b0;
        run_frame("lanes off");
        $display("ALL TESTS PASSED: tb_debug_views (%0d pixel-clocks checked)", checked);
        $finish;
    end
    initial begin #5_000_000; $fatal(1, "FAIL: timeout"); end
endmodule
