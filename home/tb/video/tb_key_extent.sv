`timescale 1ns/1ps
/*
 *  tb_key_extent: the key shape (key_extent) on small made-up pictures, W = 24 x H = 20, YREF = 12.
 *
 *  The bench plays raster_source: it streams a picture in raster order with random idle clocks
 *  between pixels, then pauses (at least W + 2 clocks, as the real GAP of 2048 does) while the copy
 *  pass runs, then streams the next picture. Every sweep uses a new picture, so values left over from
 *  the previous sweep would be caught. Each column of each picture is one of:
 *      x % 8 = 0   all bright                                   -> rows 0 .. H-1
 *              1   dark at YREF (a gap between keys)             -> no key (top = H)
 *              2   dark just above and just below YREF           -> row YREF only
 *              3   dark at row 0 and row H-1                      -> rows 1 .. H-2
 *              4   dark rows 0..5 (a black key) and row 15        -> rows 6 .. 14
 *          5..7   random: each pixel dark with probability 1/3 (YREF left bright)
 *  "dark" is grey < 128; the pixels next to the threshold are 127 (dark) and 128 (bright), so the
 *  comparison is checked at its edge.
 *  For each sweep the copy pass must give every column exactly once, in order 0..W-1, with
 *      top = H                                   if the pixel at YREF is dark, else
 *            (last dark row above YREF) + 1      or 0 if there is none
 *      bot = first dark row below YREF           or H if there is none
 *  and out_wr must stay low while a picture is being streamed.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: tb_key_extent at the end.
 */
module tb_key_extent;
    localparam int W = 24, H = 20, YREF = 12, DARK = 128, SWEEPS = 8;
    localparam int XW = $clog2(W), YW = $clog2(H), EW = $clog2(H + 1);

    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1;
    logic          in_valid = 0;
    logic [7:0]    in_pixel = '0;
    logic [XW-1:0] in_x = '0;
    logic [YW-1:0] in_y = '0;
    logic          out_wr;
    logic [XW-1:0] out_x;
    logic [EW-1:0] out_top, out_bot;

    key_extent #(.W(W), .H(H), .YREF(YREF), .DARK(DARK)) dut (.*);

    // ---- the picture of the current sweep ----
    int pic [H][W];
    function automatic int bright(); return $urandom_range(0, 3) == 0 ? DARK : $urandom_range(DARK, 255); endfunction
    function automatic int dark();   return $urandom_range(0, 3) == 0 ? DARK - 1 : $urandom_range(0, DARK - 1); endfunction
    task automatic make_picture();
        for (int x = 0; x < W; x++) begin
            for (int y = 0; y < H; y++) pic[y][x] = bright();
            case (x % 8)
                0: ;
                1: pic[YREF][x] = dark();
                2: begin pic[YREF - 1][x] = dark(); pic[YREF + 1][x] = dark(); end
                3: begin pic[0][x] = dark(); pic[H - 1][x] = dark(); end
                4: begin for (int y = 0; y <= 5; y++) pic[y][x] = dark(); pic[15][x] = dark(); end
                default:
                    for (int y = 0; y < H; y++)
                        if (y != YREF && $urandom_range(0, 2) == 0) pic[y][x] = dark();
            endcase
        end
    endtask

    // the expected extents of the picture just streamed
    int etop [W], ebot [W];
    task automatic model();
        for (int x = 0; x < W; x++) begin
            etop[x] = 0; ebot[x] = H;
            for (int y = 0; y < YREF; y++)      if (pic[y][x] < DARK) etop[x] = y + 1;
            for (int y = H - 1; y > YREF; y--)  if (pic[y][x] < DARK) ebot[x] = y;
            if (pic[YREF][x] < DARK) etop[x] = H;
        end
    endtask

    // ---- the copy pass ----
    bit streaming = 0;
    int next_col = 0, cols_seen = 0;
    always @(posedge clk) if (out_wr) begin
        if (streaming) $fatal(1, "FAIL: out_wr while a picture is being streamed (column %0d)", out_x);
        if (int'(out_x) != next_col) $fatal(1, "FAIL: column %0d copied out, expected column %0d", out_x, next_col);
        if (int'(out_top) != etop[next_col] || int'(out_bot) != ebot[next_col])
            $fatal(1, "FAIL: column %0d: extents %0d..%0d, expected %0d..%0d (top..bot)",
                   out_x, out_top, out_bot, etop[next_col], ebot[next_col]);
        next_col++; cols_seen++;
    end

    // ---- one sweep, raster order, with random idle clocks ----
    task automatic sweep();
        streaming = 1;
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++) begin
                @(negedge clk);
                while ($urandom_range(0, 3) == 0) begin in_valid = 0; @(negedge clk); end
                in_valid = 1; in_x = XW'(x); in_y = YW'(y); in_pixel = 8'(pic[y][x]);
            end
        @(negedge clk); in_valid = 0;
        streaming = 0;
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(negedge clk); reset = 0;
        for (int s = 0; s < SWEEPS; s++) begin
            make_picture();
            model();
            next_col = 0;
            sweep();
            repeat (W + 2 + $urandom_range(0, 20)) @(negedge clk);
            if (next_col != W) $fatal(1, "FAIL: sweep %0d: %0d columns copied out, expected %0d", s, next_col, W);
            $display("  sweep %0d: all %0d columns correct", s, W);
        end
        $display("ALL TESTS PASSED: tb_key_extent (%0d sweeps, %0d columns checked)", SWEEPS, cols_seen);
        $finish;
    end
    initial begin #1_000_000; $fatal(1, "FAIL: timeout"); end
endmodule
