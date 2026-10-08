`timescale 1ns/1ps
/*
 *  tb_step6_video.sv -- whole-frame test of Step 6: video_out + the partner's video_side + the A1
 *  game + renderer + view_mux, with real VGA timing and both clocks running.
 *
 *  piano1, Sobel, view 0 (the game) for 14 frames. The game runs with a beat of one frame
 *  (420,000 clocks), a 400,000-clock flash and a 100,000-clock perfect window, so a frame shows
 *  one step of the game. A singer in the testbench watches lane_window and sings that lane's vowel
 *  early in one window (perfect), later in the next (hit, timed to land while the raster is inside
 *  the score box), and not at all in the third (miss).
 *  Every pixel of every frame is checked against the testbench's own model of view 0
 *  (game_view_model.svh), using the game state the testbench itself copied while vblank was high
 *  (so a frame must show one game state from top to bottom), and lanes written here as numbers
 *  (61-96-131-165-199, from tb_key_results), not read from the design, and the key shape computed
 *  here from the picture (each column's bright run through row 180, grey < 128 is dark: see
 *  key_extent.sv). Before lanes_valid the whole frame must be the picture plus the score box.
 *  The threshold keys are left alone (KEY3-1 released, SW0 = 0), so the default thresholds are used.
 *  Coverage at the end: frames seen with a lit key, a red key, a green and a gold flash, a score
 *  above 0, and a lit key drawn while another is red.
 *  Every frame is written as frameN.ppm.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: step6_video at the end.
 */
module tb_step6_video;
    localparam int H_RES = 640, V_RES = 480, W = 320, H = 240, H_TOT = 800, V_TOT = 525;
    localparam int TICK = 420_000, PULSE = 400_000, PERFECT = 100_000, FRAMES = 14;

    logic clk_a = 1'b0, clk_p = 1'b0;
    always #10 clk_a = ~clk_a;
    always #20 clk_p = ~clk_p;

    logic reset_a = 1'b1, reset_p = 1'b1;
    logic [1:0] sw_img = 2'd0, view_sel = 2'd0;
    logic sw_sobel = 1'b1;
    logic [29:0] data;
    logic sop, eop, valid, ready, results_valid, lanes_valid, updated_seen;
    logic [5:0] edge_count;
    logic [1:0] vowel = '0;
    logic       vowel_valid = 1'b0;
    logic [15:0] lane_digit;
    logic [3:0]  lane_blank, lane_window, hit_led, perfect_led, score_tens, score_ones;
    logic [1:0]  mult_state;
    logic        tick;

    step6_video #(.CLKS_PER_TICK(TICK), .CLKS_PER_PULSE(PULSE), .PERFECT_CYCLES(PERFECT)) dut (
        .clk_a, .reset_a, .clk_p, .reset_p, .sw_img, .sw_sobel, .key_n(3'b111), .sw_thr(1'b0), .view_sel,
        .data, .sop, .eop, .valid, .ready,
        .results_valid, .lanes_valid, .edge_count, .updated_seen,
        .vowel, .vowel_valid,
        .lane_digit, .lane_blank, .lane_window, .hit_led, .perfect_led,
        .score_tens, .score_ones, .mult_state, .tick);

    `include "game_view_model.svh"

    logic [7:0] p1 [0:W*H-1];
    // the key shape of piano1: in column cx, rows ktop[cx] .. kbot[cx]-1 are on a key
    localparam int YREF = 180, DARK = 128;
    int ktop [0:W-1], kbot [0:W-1];
    initial begin
        $readmemh("images/piano1.hex", p1);       // relative to home/, where the test runner runs
        for (int cx = 0; cx < W; cx++) begin
            ktop[cx] = 0; kbot[cx] = H;
            for (int cy = 0; cy < YREF; cy++)      if (int'(p1[cy * W + cx]) < DARK) ktop[cx] = cy + 1;
            for (int cy = H - 1; cy > YREF; cy--)  if (int'(p1[cy * W + cx]) < DARK) kbot[cx] = cy;
            if (int'(p1[YREF * W + cx]) < DARK) ktop[cx] = H;     // a gap: no key in this column
        end
    end

    // ---- VGA-style sink ----
    int hcnt = 0, vcnt = 0;
    logic sink_locked = 1'b0;
    always_ff @(posedge clk_p) begin
        hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
        if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
        if (reset_p) sink_locked <= 1'b0;
        else if (valid && ready && sop && hcnt == 0 && vcnt == 0) sink_locked <= 1'b1;
    end
    assign ready = (hcnt < H_RES) && (vcnt < V_RES) && (sink_locked || (hcnt == 0 && vcnt == 0));

    function automatic logic [29:0] widen(input logic [23:0] c);
        return {c[23:16], c[23:22], c[15:8], c[15:14], c[7:0], c[7:6]};
    endfunction

    int b1 [0:4] = '{61, 96, 131, 165, 199};     // piano1, Sobel (tb_key_results)

    // ---- the singer: perfect, hit, miss, perfect, hit, miss ... ----
    int win_age = 0, windows = 0;
    logic [1:0] win_lane = 2'd0;
    bit sung = 1'b0;
    always @(negedge clk_p) begin
        vowel_valid = 1'b0;
        if (lane_window != 4'b0000) begin
            if (win_age == 0) begin
                windows++; sung = 1'b0;
                for (int l = 0; l < 4; l++) if (lane_window[l]) win_lane = 2'(l);
            end
            // perfect: early in the window; hit: after the perfect part, at the moment the raster is
            // inside the score box (row 40), so the score changes in the middle of the box's rows and
            // only the vblank copy keeps the digits whole
            if ((windows % 3 == 1 && win_age == PERFECT / 2) ||
                (windows % 3 == 2 && win_age > PERFECT && vcnt == 40 && hcnt == 100 && !sung)) begin
                sung = 1'b1;
                vowel = win_lane; vowel_valid = 1'b1;
            end
            win_age++;
        end else win_age = 0;
    end

    // ---- the game state on screen: the testbench's own copy, taken on every clock with vblank high ----
    int dg [0:3] = '{0, 0, 0, 0};
    bit bl [0:3] = '{1, 1, 1, 1}, wn [0:3] = '{0, 0, 0, 0}, hf [0:3] = '{0, 0, 0, 0}, pf [0:3] = '{0, 0, 0, 0};
    int sh_tens = 0, sh_ones = 0, sh_mult = 0;
    always @(posedge clk_p) begin
        #1;                                  // after the capture below has used the old copy
        if (vb_q)
            for (int l = 0; l < 4; l++) begin
                dg[l] = int'(ld_q[4*l +: 4]);
                bl[l] = lb_q[l]; wn[l] = lw_q[l]; hf[l] = hl_q[l]; pf[l] = pl_q[l];
            end
        if (vb_q) begin sh_tens = int'(st_q); sh_ones = int'(so_q); sh_mult = int'(ms_q); end
    end
    // the game outputs and vblank as they were just before this edge
    logic        vb_q;
    logic [15:0] ld_q;
    logic [3:0]  lb_q, lw_q, hl_q, pl_q, st_q, so_q;
    logic [1:0]  ms_q;
    always @(posedge clk_p) begin
        vb_q = dut.vblank; ld_q = lane_digit; lb_q = lane_blank; lw_q = lane_window;
        hl_q = hit_led; pl_q = perfect_led; st_q = score_tens; so_q = score_ones; ms_q = mult_state;
    end

    // ---- capture: compare and write each accepted pixel ----
    int frame = 0, fd = 0;
    int f_lit = 0, f_red = 0, f_green = 0, f_gold = 0, f_lit_and_red = 0;
    bit s_lit, s_red, s_green, s_gold;
    always @(posedge clk_p) if (valid && ready) begin
        int sx, sy;
        logic [7:0] g;
        logic [29:0] e;
        sx = hcnt; sy = vcnt;
        if (sop) begin
            if (frame > 0) begin
                f_lit += int'(s_lit); f_red += int'(s_red); f_green += int'(s_green); f_gold += int'(s_gold);
                f_lit_and_red += int'(s_lit && s_red);
            end
            s_lit = 0; s_red = 0; s_green = 0; s_gold = 0;
            frame++;
            if (fd != 0) $fclose(fd);
            fd = $fopen($sformatf("frame%0d.ppm", frame), "w");
            $fwrite(fd, "P3\n%0d %0d\n255\n", H_RES, V_RES);
        end
        for (int l = 0; l < 4; l++) begin
            if (lanes_valid && sx == 2 * (b1[l] + b1[l+1]) / 2 + 12 && sy == 330) begin    // a key's state, once per frame
                if (!bl[l] && !wn[l]) s_lit = 1;
                if (wn[l]) s_red = 1;
                if (hf[l] && !pf[l]) s_green = 1;
                if (pf[l]) s_gold = 1;
            end
        end
        g = p1[(sy / 2) * W + sx / 2];
        e = widen(gv_pixel(sx, sy, g, lanes_valid, (sy / 2 >= ktop[sx / 2]) && (sy / 2 < kbot[sx / 2]), b1, dg, bl, wn, hf, pf, sh_tens, sh_ones, sh_mult));
        if (data !== e)
            $fatal(1, "FAIL: frame %0d pixel (%0d, %0d) = %08x, expected %08x", frame, sx, sy, data, e);
        $fwrite(fd, "%0d %0d %0d\n", data[29:22], data[19:12], data[9:2]);
    end

    initial begin
        repeat (5) @(posedge clk_p);
        @(negedge clk_a) reset_a = 1'b0;
        @(negedge clk_p) reset_p = 1'b0;
        wait (frame == FRAMES + 1);
        $display("  %0d frames of view 0 correct pixel for pixel; frames with a lit key %0d, red %0d, green %0d, gold %0d, lit + red %0d",
                 FRAMES, f_lit, f_red, f_green, f_gold, f_lit_and_red);
        $display("  %0d hit windows, score %0d%0d; every frame drawn from one game state", windows, score_tens, score_ones);
        if (f_lit == 0 || f_red == 0 || f_green == 0 || f_gold == 0 || f_lit_and_red == 0
            || {score_tens, score_ones} == 8'h00)
            $fatal(1, "FAIL: weak coverage (see the line above)");
        $display("ALL TESTS PASSED: step6_video");
        $finish;
    end
    initial begin #2s; $fatal(1, "FAIL: timeout"); end

    logic unused_tb;
    assign unused_tb = ^{eop, results_valid, updated_seen, edge_count, tick, sw_img, view_sel, sw_sobel};

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_step6_video.vcd");
        $dumpvars(0, tb_step6_video);
    end
endmodule
