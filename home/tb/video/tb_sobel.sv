`timescale 1ns/1ps
/*
 *  tb_sobel: the full Sobel block (two conv3x3 kernels + absolute values), on two 16x10 frames streamed
 *  back to back.
 *
 *    frame 0: varied grey values (a hash of x and y), so Gx and Gy take both signs and many sizes;
 *             streamed with no gaps.
 *    frame 1: four quadrants (0 / 255), so every edge is a full-scale step in both directions:
 *             |Gx| and |Gy| reach their maximum 4*255 = 1020 from both rising and falling steps,
 *             which exercises the absolute value on negative sums. Streamed with gaps in in_valid,
 *             and straight after frame 0, so stale line-buffer rows would show.
 *
 *  For every output the bench computes, from the same picture,
 *      Gx = (p(x+1,y-1) - p(x-1,y-1)) + 2(p(x+1,y) - p(x-1,y)) + (p(x+1,y+1) - p(x-1,y+1))
 *      Gy = (p(x-1,y+1) + 2p(x,y+1) + p(x+1,y+1)) - (p(x-1,y-1) + 2p(x,y-1) + p(x+1,y-1))
 *  and checks out_gx = |Gx|, out_gy = |Gy|, out_mag = |Gx| + |Gy|. It also checks the delay that
 *  key_finder relies on:
 *    space: outputs arrive in raster order for interior centres only (x 1..W-2, y 1..H-2), and
 *           out_x/out_y are the CENTRE, one row and one column behind the pixel that completes the window;
 *    time:  each result is on the outputs exactly LAT = 4 clocks after that completing pixel (x+1, y+1)
 *           was presented (3 in conv3x3, 1 for the absolute values), with or without gaps.
 *  Finally, exactly (W-2)*(H-2) outputs per frame, and none during reset.
 */
module tb_sobel;
    localparam int W = 16, H = 10, LAT = 4, NF = 2;
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, in_valid = 0;
    logic [7:0] in_pixel = '0;  logic [3:0] in_x = '0;  logic [3:0] in_y = '0;
    logic out_valid;  logic [11:0] out_gx, out_gy;  logic [12:0] out_mag;  logic [3:0] out_x, out_y;

    sobel #(.W(W), .H(H)) dut (.*);

    // the two pictures
    function automatic int pix(int f, int px, int py);
        if (f == 0) return ((px * 73 + py * 151 + px * py * 13) ^ (py << 3)) & 255;
        if (px < 8) return (py < 5) ? 0 : 255;          // quadrants: steps at x = 7|8 and y = 4|5,
        else        return (py < 5) ? 255 : 0;          // rising on one side, falling on the other
    endfunction
    function automatic int iabs(int v); return (v < 0) ? -v : v; endfunction

    int in_cyc [NF][H][W];         // the clock each pixel was presented in
    int cyc = 0, outputs = 0, fr = 0, exp_x = 1, exp_y = 1, maxgx = 0, maxgy = 0;

    always @(posedge clk) begin : chk
        int gx, gy, lat;
        if (out_valid) begin
            if (reset) $fatal(1, "FAIL: out_valid during reset");
            if (fr >= NF) $fatal(1, "FAIL: more outputs than %0d frames produce", NF);
            if (out_x != exp_x || out_y != exp_y)
                $fatal(1, "FAIL: frame %0d output %0d at centre (%0d,%0d), expected (%0d,%0d)", fr, outputs, out_x, out_y, exp_x, exp_y);
            gx = (pix(fr, exp_x + 1, exp_y - 1) - pix(fr, exp_x - 1, exp_y - 1))
               + 2 * (pix(fr, exp_x + 1, exp_y) - pix(fr, exp_x - 1, exp_y))
               + (pix(fr, exp_x + 1, exp_y + 1) - pix(fr, exp_x - 1, exp_y + 1));
            gy = (pix(fr, exp_x - 1, exp_y + 1) + 2 * pix(fr, exp_x, exp_y + 1) + pix(fr, exp_x + 1, exp_y + 1))
               - (pix(fr, exp_x - 1, exp_y - 1) + 2 * pix(fr, exp_x, exp_y - 1) + pix(fr, exp_x + 1, exp_y - 1));
            if (out_gx != iabs(gx))
                $fatal(1, "FAIL: frame %0d (%0d,%0d): |Gx| = %0d, expected %0d (Gx = %0d)", fr, exp_x, exp_y, out_gx, iabs(gx), gx);
            if (out_gy != iabs(gy))
                $fatal(1, "FAIL: frame %0d (%0d,%0d): |Gy| = %0d, expected %0d (Gy = %0d)", fr, exp_x, exp_y, out_gy, iabs(gy), gy);
            if (out_mag != iabs(gx) + iabs(gy))
                $fatal(1, "FAIL: frame %0d (%0d,%0d): |Gx|+|Gy| = %0d, expected %0d", fr, exp_x, exp_y, out_mag, iabs(gx) + iabs(gy));
            lat = cyc - in_cyc[fr][exp_y + 1][exp_x + 1];
            if (lat != LAT)
                $fatal(1, "FAIL: frame %0d centre (%0d,%0d) arrived %0d clocks after pixel (%0d,%0d), expected %0d",
                       fr, exp_x, exp_y, lat, exp_x + 1, exp_y + 1, LAT);
            if (iabs(gx) > maxgx) maxgx = iabs(gx);
            if (iabs(gy) > maxgy) maxgy = iabs(gy);
            outputs++;
            if (exp_x == W - 2) begin
                exp_x = 1;
                if (exp_y == H - 2) begin exp_y = 1; fr++; end else exp_y++;
            end else exp_x++;
        end
        cyc++;
    end

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(posedge clk); reset = 0;
        for (int f = 0; f < NF; f++)
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++) begin
                    @(negedge clk);
                    in_valid = 1; in_pixel = 8'(pix(f, x, y)); in_x = 4'(x); in_y = 4'(y);
                    in_cyc[f][y][x] = cyc;
                    if (f == 1 && (x == 3 || x == W - 1 || (y == 5 && x == 8))) begin   // gaps must not matter
                        @(negedge clk); in_valid = 0;
                    end
                end
        @(negedge clk); in_valid = 0;
        repeat (LAT + 4) @(posedge clk);
        if (outputs != NF * (W - 2) * (H - 2))
            $fatal(1, "FAIL: %0d outputs, expected %0d (%0d per frame)", outputs, NF * (W - 2) * (H - 2), (W - 2) * (H - 2));
        if (maxgx != 1020 || maxgy != 1020)
            $fatal(1, "FAIL: the test pictures only reached |Gx| = %0d, |Gy| = %0d (the full-scale case 1020 was not covered)", maxgx, maxgy);
        $display("ALL TESTS PASSED: tb_sobel (%0d outputs, latency %0d clocks, |Gx| and |Gy| up to %0d)", outputs, LAT, maxgx);
        $finish;
    end
endmodule
