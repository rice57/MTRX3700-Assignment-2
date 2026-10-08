`timescale 1ns/1ps
/*
 *  tb_renderer.sv -- self-checking test for renderer (view 3 masks, view 0 the game).
 *
 *  For each lane set below, every one of the 640 x 480 screen pixels is checked (with a picture
 *  value that changes from pixel to pixel) against the testbench's own rule:
 *      in lane l  <=>  lanes_valid  and  x0[l] <= x/2 < x1[l]  and  key_px
 *  key_px (the key shape, from video_side) is driven here from a made-up piano, every 12 picture
 *  columns: a gap column (no key at all), 3 columns below a black key (key rows 148..210 only), 4
 *  columns between black keys (rows 20..210), 4 more below a black key. So the masks must follow
 *  key_px, not a fixed band of rows, and stop at the gap columns.
 *      rgb_masks  =  lane l's colour, or {grey/4 x3} outside every lane
 *      rgb_game   =  view 0 as described in game_view_model.svh (the testbench's own model): the
 *                    picture, lit keys mixed w/8 toward the lane colour with the count drawn on
 *                    the key, red window, green / gold flash, the score box with the score and the
 *                    multiplier
 *      in_lane    =  one-hot of the lane (or 0)
 *  Lane sets: piano1 Sobel (61-96-131-165-199), piano2 Sobel (61-99-137-173-211), narrow lanes one
 *  and two columns wide at both picture edges (0-1, 1-3, 317-318, 318-319), and lanes_valid = 0.
 *  The edges of every mask are therefore checked at x0 - 1, x0, x1 - 1 and x1, in both screen
 *  columns of each picture column, and in the rows just outside and inside the key shape.
 *  Game states swept (each over the whole screen), so every branch of view 0 is checked:
 *      idle            no notes, score 00 x1 (also used for all the mask sweeps above)
 *      counting        counts 7, 5, 3, 1 on lanes 0-3 (every brightness step used; digits 7 5 3 1),
 *                      score 42 x2
 *      window + flash  lane 0 count 4, lane 1 green flash, lane 2 red window, lane 3 gold flash,
 *                      score 99 x4
 *      counts 9, 8, 6, 2 (brightness clamps at 1/8 for 7 and above), score 10, multiplier code 11
 *      every digit 0-9 in the score box (5 sweeps of the box only)
 *      narrow lanes counting (the count must be clipped to the key's own columns)
 *  Purely combinational: each check is 1 ns after the inputs change.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: renderer at the end.
 */
module tb_renderer;
    localparam int H_RES = 640, V_RES = 480, NL = 4, XW = 9;

    logic [9:0]  x;
    logic [8:0]  y;
    logic [7:0]  grey;
    logic        key_px;
    logic        lanes_valid;
    logic [NL*XW-1:0] lane_x0, lane_x1;
    logic [23:0] rgb_game, rgb_masks;
    logic [NL-1:0] in_lane;

    logic [15:0] lane_digit;
    logic [3:0]  lane_blank, lane_window, hit_flash, perfect_flash, score_tens, score_ones;
    logic [1:0]  mult_state;

    renderer dut (.x, .y, .grey, .key_px, .lanes_valid, .lane_x0, .lane_x1,
                  .lane_digit, .lane_blank, .lane_window, .hit_flash, .perfect_flash,
                  .score_tens, .score_ones, .mult_state,
                  .rgb_game, .rgb_masks, .in_lane);

    `include "game_view_model.svh"

    // the key shape (what video_side's key_mask would say), picture column px, row py
    function automatic bit kp_of(input int px, py);
        int c;
        c = px % 12;
        if (c == 0)           return 1'b0;                        // a gap between two keys
        if (c >= 4 && c <= 7) return (py >= 20) && (py <= 210);   // between two black keys: tall
        return (py >= 148) && (py <= 210);                        // below a black key
    endfunction
    assign key_px = kp_of(int'(x) / 2, int'(y) / 2);

    // the game state under test
    int g_digit [0:3];
    bit g_blank [0:3], g_window [0:3], g_hit [0:3], g_perf [0:3];
    int g_tens = 0, g_ones = 0, g_mult = 0;
    always_comb
        for (int l = 0; l < 4; l++) begin
            lane_digit[4*l +: 4] = 4'(g_digit[l]);
            lane_blank[l]    = g_blank[l];
            lane_window[l]   = g_window[l];
            hit_flash[l]     = g_hit[l];
            perfect_flash[l] = g_perf[l];
        end
    assign score_tens = 4'(g_tens);
    assign score_ones = 4'(g_ones);
    assign mult_state = 2'(g_mult);

    task automatic set_game(input int d0, d1, d2, d3, input bit [3:0] blank, window, hitf, perff,
                            input int tens, ones, mult);
        g_digit = '{d0, d1, d2, d3};
        for (int l = 0; l < 4; l++) begin
            g_blank[l] = blank[l]; g_window[l] = window[l]; g_hit[l] = hitf[l]; g_perf[l] = perff[l];
        end
        g_tens = tens; g_ones = ones; g_mult = mult;
    endtask

    function automatic logic [23:0] colour(input int l);
        case (l)
            0: return 24'hF0A0A0;  1: return 24'hA0C8F0;  2: return 24'hA0E0B0;  default: return 24'hF0DCA0;
        endcase
    endfunction

    // the lane set under test, driven onto the renderer's inputs by continuous assignments
    int  bnd [0:4];
    bit  valid_now;
    assign lanes_valid = valid_now;
    assign lane_x0 = {XW'(bnd[3]), XW'(bnd[2]), XW'(bnd[1]), XW'(bnd[0])};
    assign lane_x1 = {XW'(bnd[4]), XW'(bnd[3]), XW'(bnd[2]), XW'(bnd[1])};

    task automatic sweep(input string name, input bit valid, input int b0, b1, b2, b3, b4,
                         input int y_from = 0, input int y_to = V_RES, input int x_from = 0);
        int checked;
        bnd = '{b0, b1, b2, b3, b4};
        valid_now = valid;
        #1;   // let the new lanes settle (and keep the first sweep clear of time-0 initialisation)
        checked = 0;
        for (int sy = y_from; sy < y_to; sy++)
            for (int sx = x_from; sx < H_RES; sx++) begin
                int px, py, lane;
                logic [23:0] e;
                x = 10'(sx); y = 9'(sy);
                grey = 8'((sx * 7 + sy * 13) ^ (sx >> 3));
                #1;
                px = sx / 2; py = sy / 2;
                lane = -1;
                if (valid && kp_of(px, py))
                    for (int l = 0; l < NL; l++)
                        if (px >= bnd[l] && px < bnd[l+1]) lane = l;
                e = (lane >= 0) ? colour(lane) : {grey >> 2, grey >> 2, grey >> 2};
                if (rgb_masks !== e)
                    $fatal(1, "FAIL %s: masks at screen (%0d, %0d) = %06x, expected %06x (lane %0d)",
                           name, sx, sy, rgb_masks, e, lane);
                if (in_lane !== ((lane >= 0) ? NL'(1 << lane) : '0))
                    $fatal(1, "FAIL %s: in_lane at (%0d, %0d) = %b, expected lane %0d", name, sx, sy, in_lane, lane);
                e = gv_pixel(sx, sy, grey, valid, kp_of(px, py), bnd, g_digit, g_blank, g_window, g_hit, g_perf,
                             g_tens, g_ones, g_mult);
                if (rgb_game !== e)
                    $fatal(1, "FAIL %s: game view at (%0d, %0d) = %06x, expected %06x (lane %0d, grey %02x)",
                           name, sx, sy, rgb_game, e, lane, grey);
                checked++;
            end
        $display("  %-26s %0d pixels checked", name, checked);
    endtask

    initial begin
        #1;   // never drive inputs at time 0: Verilator initialises variables then, and can overwrite them
        set_game(0, 0, 0, 0, 4'b1111, 4'b0000, 4'b0000, 4'b0000, 0, 0, 0);       // idle, 00 x1
        sweep("piano1, Sobel lanes", 1'b1, 61, 96, 131, 165, 199);
        sweep("piano2, Sobel lanes", 1'b1, 61, 99, 137, 173, 211);
        sweep("narrow lanes at the edges", 1'b1, 0, 1, 3, 317, 318);
        sweep("last column lane", 1'b1, 300, 310, 317, 318, 319);
        sweep("lanes_valid = 0", 1'b0, 61, 96, 131, 165, 199);
        set_game(7, 5, 3, 1, 4'b0000, 4'b0000, 4'b0000, 4'b0000, 4, 2, 1);
        sweep("game: counting 7 5 3 1", 1'b1, 61, 96, 131, 165, 199);
        set_game(4, 0, 0, 0, 4'b1010, 4'b0100, 4'b1010, 4'b1000, 9, 9, 2);
        sweep("game: window and flashes", 1'b1, 61, 96, 131, 165, 199);
        set_game(9, 8, 6, 2, 4'b0000, 4'b0000, 4'b0000, 4'b0000, 1, 0, 3);
        sweep("game: counting 9 8 6 2", 1'b1, 61, 99, 137, 173, 211);
        for (int d = 0; d < 10; d += 2) begin
            set_game(0, 0, 0, 0, 4'b1111, 4'b0000, 4'b0000, 4'b0000, d, d + 1, d % 3);
            sweep($sformatf("score box %0d%0d", d, d + 1), 1'b1, 61, 96, 131, 165, 199, 0, 70, 510);
        end
        set_game(3, 2, 1, 4, 4'b0000, 4'b0000, 4'b0000, 4'b0000, 0, 0, 0);
        sweep("game: narrow lanes counting", 1'b1, 0, 1, 3, 317, 318);
        sweep("game: lanes_valid = 0, notes", 1'b0, 61, 96, 131, 165, 199);
        $display("ALL TESTS PASSED: renderer");
        $finish;
    end

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_renderer.vcd");
        $dumpvars(0, tb_renderer);
    end
endmodule
