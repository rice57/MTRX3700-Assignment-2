`timescale 1ns/1ps
/*
 *  tb_video_side: the whole image-processing side on the real pictures, both clocks, every pixel.
 *
 *  The bench plays video_out: a 640x480 raster at 25 MHz that stalls on a random eighth of the clocks
 *  (the controller's back-pressure) and has a vertical blank after each frame, with addr_b read the
 *  same way debug_views reads (advance ? next : current). It runs four settings in turn:
 *      piano1 1-D,  piano1 Sobel,  piano2 Sobel,  piano2 1-D      (SW4-3 and SW5 flipped like switches)
 *  After each switch it waits for three result updates, so the results come from sweeps that started
 *  after the switch, then checks one whole frame, every clock, against values computed here from the
 *  pictures themselves:
 *    grey    (view 0 source) = the selected picture at (x/2, y/2)
 *    view 1  = min(15, edge >> 4) with the 1-D or Sobel edge computed here (Sobel leaves picture rows 0
 *              and 239 unwritten, so after a switch to Sobel they keep old values and are not checked)
 *    view 2  = the debug_views drawing rules applied to a profile computed and normalised here
 *              (R = floor(2^24/max), n = min(255, P*R >> 16)), both thresholds, and the boundary
 *              list and lanes from images/key_expected.hex
 *    key_px  = the key shape computed here from the picture: column x/2's bright run through row YREF
 *              (the last dark row above YREF + 1 .. the first dark row below YREF; dark = grey < DARK;
 *              none if the pixel at YREF is dark), i.e. what the key-shaped masks will cover
 *  and then the results themselves (boundary count and list, lanes_valid, lanes) against key_expected.hex.
 *  Throughout, the result outputs may change only on a clock where vblank was high.
 *
 *  Needs images/key_expected.hex from scripts/key_reference.py. About 16 frames: the longest test here.
 */
module tb_video_side;
    localparam int W = 320, H = 240, H_RES = 640, V_RES = 480, NMAX = 32, NL = 4, K0 = 1, Y0 = 155, Y1 = 205;
    localparam int N = W * H, XW = $clog2(W), AW = $clog2(N), XRW = $clog2(H_RES), YRW = $clog2(V_RES);
    localparam int NEXP = 3 + 4 * (NMAX + 1), VBL = 200, ESHIFT = 4, DEF_LO = 24, DEF_HI = 104;
    localparam int YREF = 180, DARK = 128;

    logic clk_a = 0; always #10 clk_a = ~clk_a;       // 50 MHz
    logic clk_p = 0; always #20 clk_p = ~clk_p;       // 25 MHz
    logic reset_a = 1, reset_p = 1;
    logic [1:0] sw_img = 2'd0;  logic sw_sobel = 1'b0;
    logic [2:0] key_n = 3'b111; logic sw_thr = 1'b0;     // threshold keys idle: the defaults stay
    logic [7:0] thr_lo, thr_hi;  logic [XW-1:0] min_gap = '0;
    int t_lo = 0, t_hi = 0;                                // the thresholds in key_expected.hex
    logic [XRW-1:0] x = '0, x_next;  logic [YRW-1:0] y = '0, y_next;
    logic advance = 1'b0, vblank = 1'b0;
    logic [AW-1:0] addr_b;
    logic [7:0] grey;
    logic results_valid, results_updated, lanes_valid;
    logic [NL*XW-1:0] lane_x0, lane_x1;
    logic [$clog2(NMAX):0] edge_count;  logic [NMAX*XW-1:0] edge_list;
    logic [23:0] rgb_edges, rgb_profile;
    logic key_px;

    video_side #(.W(W), .H(H), .H_RES(H_RES), .V_RES(V_RES), .NMAX(NMAX), .NL(NL), .K0(K0), .Y0(Y0), .Y1(Y1),
                 .DEF_LO(DEF_LO), .DEF_HI(DEF_HI), .YREF(YREF), .DARK(DARK)) dut (.*);

    // ---- the pictures, the model's results, and profiles computed here ----
    logic [7:0]  p0 [0:N-1];
    logic [7:0]  p1 [0:N-1];
    logic [19:0] exp_mem [0:NEXP-1];
    int prof [2][2][W];                                 // [picture][detector][column], raw
    int nprof [2][2][W];                                // normalised, 0..255
    int ktop [2][W], kbot [2][W];                       // key shape: rows ktop .. kbot-1 of each column

    function automatic int pixv(int pic, int px, int py);
        return pic ? int'(p1[py * W + px]) : int'(p0[py * W + px]);
    endfunction
    function automatic int edge_v(int pic, int det, int px, int py);
        int g;
        if (px < 1 || px > W - 2) return 0;             // key_finder writes columns 1..W-2 only
        if (det == 0) begin
            g = pixv(pic, px, py) - pixv(pic, px - 1, py);
            return 4 * ((g < 0) ? -g : g);
        end
        if (py < 1 || py > H - 2) return 0;
        g = (pixv(pic, px + 1, py - 1) - pixv(pic, px - 1, py - 1))
          + 2 * (pixv(pic, px + 1, py) - pixv(pic, px - 1, py))
          + (pixv(pic, px + 1, py + 1) - pixv(pic, px - 1, py + 1));
        return (g < 0) ? -g : g;
    endfunction

    function automatic logic [23:0] exp_edges(int pic, int det, int sx, int sy);
        int v; logic [3:0] e;
        v = edge_v(pic, det, sx / 2, sy / 2) >> ESHIFT;
        e = (v > 15) ? 4'd15 : 4'(v);
        return {e, e, e, e, e, e};
    endfunction
    function automatic logic [23:0] exp_profile(int pic, int det, int sx, int sy);
        int base, n, cx, up, bh, th, tl; bit bnd, lane, odd; logic [23:0] c;
        base = 3 + (pic * 2 + det) * (NMAX + 1);
        n = int'(exp_mem[base]);
        cx = sx / 2; up = V_RES - 1 - sy;
        bh = nprof[pic][det][cx] + (nprof[pic][det][cx] >> 1);
        th = t_hi + (t_hi >> 1);  tl = t_lo + (t_lo >> 1);
        bnd = 0; lane = 0; odd = 0;
        for (int i = 0; i < n; i++) if (int'(exp_mem[base + 1 + i]) == cx) bnd = 1;
        if (n >= K0 + NL + 1)
            for (int l = 0; l < NL; l++)
                if (cx >= int'(exp_mem[base + 1 + K0 + l]) && cx < int'(exp_mem[base + 2 + K0 + l])) begin
                    lane = 1; odd = (l % 2 == 1);
                end
        c = 24'h101010;
        if (lane)    c = odd ? 24'h183058 : 24'h102040;
        if (bnd)     c = 24'h00C000;
        if (up < bh) c = bnd ? 24'h60FF60 : 24'hFFD020;
        if (up == tl || up == tl + 1) c = 24'hFF9A20;
        if (up == th || up == th + 1) c = 24'hFF2020;
        return c;
    endfunction

    // ---- the raster (what video_out does) ----
    always_comb begin
        if (x == XRW'(H_RES - 1)) begin
            x_next = '0;
            y_next = (y == YRW'(V_RES - 1)) ? '0 : y + 1'b1;
        end else begin
            x_next = x + 1'b1; y_next = y;
        end
    end
    logic [XRW-1:0] rx;  logic [YRW-1:0] ry;
    assign rx = advance ? x_next : x;
    assign ry = advance ? y_next : y;
    assign addr_b = AW'(ry >> 1) * AW'(W) + AW'(rx >> 1);
    always @(posedge clk_p) if (advance) begin x <= x_next; y <= y_next; end

    int blank = 0, want_check = 0, checked_frames = 0, pixels = 0, cur_pic = 0, cur_det = 0;
    bit checking = 0;

    task automatic check_pixel();
        int sx, sy; logic [7:0] g; logic [23:0] e1, e2;
        sx = int'(x); sy = int'(y);
        g = 8'(pixv(cur_pic, sx / 2, sy / 2));
        if (grey !== g)
            $fatal(1, "FAIL: pic %0d: grey at (%0d,%0d) = %02h, expected %02h", cur_pic, sx, sy, grey, g);
        if (!(cur_det == 1 && (sy / 2 == 0 || sy / 2 == H - 1))) begin
            e1 = exp_edges(cur_pic, cur_det, sx, sy);
            if (rgb_edges !== e1)
                $fatal(1, "FAIL: pic %0d det %0d: view 1 at (%0d,%0d) = %06h, expected %06h", cur_pic, cur_det, sx, sy, rgb_edges, e1);
        end
        if (key_px !== ((sy / 2 >= ktop[cur_pic][sx / 2]) && (sy / 2 < kbot[cur_pic][sx / 2])))
            $fatal(1, "FAIL: pic %0d: key_px at (%0d,%0d) = %b, expected rows %0d..%0d of column %0d", cur_pic, sx, sy,
                   key_px, ktop[cur_pic][sx / 2], kbot[cur_pic][sx / 2] - 1, sx / 2);
        e2 = exp_profile(cur_pic, cur_det, sx, sy);
        if (rgb_profile !== e2)
            $fatal(1, "FAIL: pic %0d det %0d: view 2 at (%0d,%0d) = %06h, expected %06h", cur_pic, cur_det, sx, sy, rgb_profile, e2);
        pixels++;
    endtask

    always @(negedge clk_p) begin
        if (reset_p) begin
            advance = 1'b0; vblank = 1'b0;
        end else if (blank > 0) begin                       // vertical blank: stalled at (0,0)
            blank = blank - 1; advance = 1'b0; vblank = (blank != 0);
            if (blank == 0 && want_check != 0) begin checking = 1; want_check = 0; end
        end else begin
            if (checking) check_pixel();
            vblank = 1'b0;
            advance = ($urandom_range(0, 7) != 0);          // stall on about one clock in eight
            if (advance && x == XRW'(H_RES - 1) && y == YRW'(V_RES - 1)) begin
                blank = VBL;
                if (checking) begin checking = 0; checked_frames++; end
            end
        end
    end

    // ---- results: count updates, and they may only change on a clock where vblank was high ----
    int updates = 0;
    logic [NL*XW-1:0] q_x0, q_x1; logic [$clog2(NMAX):0] q_cnt; logic [NMAX*XW-1:0] q_list; logic q_lv, q_vb = 0;
    always @(posedge clk_p) begin
        if (results_updated) updates++;
        if (!reset_p && !q_vb &&
            (lane_x0 !== q_x0 || lane_x1 !== q_x1 || edge_count !== q_cnt || edge_list !== q_list || lanes_valid !== q_lv))
            $fatal(1, "FAIL: the results changed outside vertical blanking (at x=%0d y=%0d)", x, y);
        q_x0 <= lane_x0; q_x1 <= lane_x1; q_cnt <= edge_count; q_list <= edge_list; q_lv <= lanes_valid;
        q_vb <= vblank | reset_p;
    end

    task automatic check_results(input int pic, input int det);
        int base, n; bit exp_lv;
        base = 3 + (pic * 2 + det) * (NMAX + 1);
        if (int'(thr_lo) != t_lo || int'(thr_hi) != t_hi)
            $fatal(1, "FAIL: pic %0d det %0d: thresholds out %0d / %0d, expected %0d / %0d", pic, det, thr_lo, thr_hi, t_lo, t_hi);
        n = int'(exp_mem[base]);
        if (int'(edge_count) != n) $fatal(1, "FAIL: pic %0d det %0d: %0d boundaries, model has %0d", pic, det, edge_count, n);
        for (int i = 0; i < n; i++)
            if (edge_list[i*XW +: XW] != XW'(exp_mem[base + 1 + i]))
                $fatal(1, "FAIL: pic %0d det %0d: boundary %0d at %0d, model has %0d", pic, det, i, edge_list[i*XW +: XW], exp_mem[base + 1 + i]);
        exp_lv = (n >= K0 + NL + 1);
        if (lanes_valid != exp_lv) $fatal(1, "FAIL: pic %0d det %0d: lanes_valid = %0d, expected %0d", pic, det, lanes_valid, exp_lv);
        if (exp_lv)
            for (int l = 0; l < NL; l++)
                if (lane_x0[l*XW +: XW] != XW'(exp_mem[base + 1 + K0 + l]) || lane_x1[l*XW +: XW] != XW'(exp_mem[base + 2 + K0 + l]))
                    $fatal(1, "FAIL: pic %0d det %0d: lane %0d = %0d..%0d, model has %0d..%0d", pic, det, l,
                           lane_x0[l*XW +: XW], lane_x1[l*XW +: XW], exp_mem[base + 1 + K0 + l], exp_mem[base + 2 + K0 + l]);
        $display("pic %0d %s: %0d boundaries, lanes %0d..%0d, one whole frame of views matched", pic + 1,
                 det ? "Sobel" : "1-D  ", n, lane_x0[XW-1:0], lane_x1[NL*XW-1 -: XW]);
    endtask

    task automatic run_setting(input int pic, input int det);
        int start, target;
        sw_img = 2'(pic); sw_sobel = 1'(det);
        cur_pic = pic; cur_det = det;
        start = updates;
        wait (updates >= start + 3);                    // results from sweeps that began after the switch
        target = checked_frames + 1;
        want_check = 1;
        wait (checked_frames == target);
        check_results(pic, det);
    endtask

    initial begin
        `ifdef VERILATOR
        if ($test$plusargs("wave")) begin $dumpfile("waveform.fst"); $dumpvars(); end
        `else
        if ($test$plusargs("wave")) begin $dumpfile("waveform.vcd"); $dumpvars(); end
        `endif
        $readmemh("images/piano1.hex", p0);
        $readmemh("images/piano2.hex", p1);
        $readmemh("images/key_expected.hex", exp_mem);  // from scripts/key_reference.py
        t_lo = int'(exp_mem[0]); t_hi = int'(exp_mem[1]); min_gap = XW'(exp_mem[2]);
        if (t_lo != DEF_LO || t_hi != DEF_HI)
            $fatal(1, "FAIL: images/key_expected.hex was made with thresholds %0d / %0d, but video_side starts at %0d / %0d: rerun scripts/key_reference.py with the defaults",
                   t_lo, t_hi, DEF_LO, DEF_HI);
        for (int pic = 0; pic < 2; pic++)
            for (int det = 0; det < 2; det++)
                for (int cx = 0; cx < W; cx++) begin
                    prof[pic][det][cx] = 0;
                    for (int cy = Y0; cy <= Y1; cy++) prof[pic][det][cx] += edge_v(pic, det, cx, cy);
                end
        for (int pic = 0; pic < 2; pic++)                  // normalise exactly as profile_norm does
            for (int det = 0; det < 2; det++) begin
                longint m, r, v;
                m = 0;
                for (int cx = 0; cx < W; cx++) if (prof[pic][det][cx] > m) m = prof[pic][det][cx];
                r = (m < 256) ? 0 : (longint'(1) << 24) / m;
                for (int cx = 0; cx < W; cx++) begin
                    v = (longint'(prof[pic][det][cx]) * r) >> 16;
                    nprof[pic][det][cx] = (v > 255) ? 255 : int'(v);
                end
            end
        for (int pic = 0; pic < 2; pic++)                  // the key shape, as key_extent finds it
            for (int cx = 0; cx < W; cx++) begin
                ktop[pic][cx] = 0; kbot[pic][cx] = H;
                for (int cy = 0; cy < YREF; cy++)     if (pixv(pic, cx, cy) < DARK) ktop[pic][cx] = cy + 1;
                for (int cy = H - 1; cy > YREF; cy--) if (pixv(pic, cx, cy) < DARK) kbot[pic][cx] = cy;
                if (pixv(pic, cx, YREF) < DARK) ktop[pic][cx] = H;          // a gap: no key here
            end
        repeat (5) @(posedge clk_a); reset_a = 0;
        @(posedge clk_p); reset_p = 0;

        run_setting(0, 0);      // piano1, 1-D
        run_setting(0, 1);      // piano1, Sobel
        run_setting(1, 1);      // piano2, Sobel
        run_setting(1, 0);      // piano2, 1-D
        $display("ALL TESTS PASSED: tb_video_side (%0d frames, %0d pixel-clocks checked)", checked_frames, pixels);
        $finish;
    end
    initial begin #800_000_000; $fatal(1, "FAIL: timeout (%0d updates, %0d frames checked)", updates, checked_frames); end
endmodule
