`timescale 1ns/1ps
/*
 *  tb_raster_source: the picture sweep on an 8x4 picture with GAP = 5, through a ROM model with the
 *  same 1-clock read latency as image_rom.
 *
 *  For every sweep it checks:
 *    * pixels come out in raster order (x fastest), one per clock with no gaps, x and y travelling with
 *      the pixel they were fetched for, and each pixel's value is the ROM's value at that (x, y);
 *    * exactly W*H pixels per sweep;
 *    * frame_start is one clock wide, never inside a sweep, and comes LEAD = 2 clocks before the first
 *      pixel (one clock for the address, one for the ROM, so col_profile flips its frame tag in time);
 *    * consecutive frame_starts are W*H + GAP + 1 clocks apart (W*H addresses, then GAP+1 idle clocks);
 *    * a reset in the middle of a sweep stops the stream within two clocks, and the next sweep starts
 *      cleanly from (0, 0).
 */
module tb_raster_source;
    localparam int W = 8, H = 4, GAP = 5, N = W * H, AW = $clog2(N);
    localparam int PERIOD = N + GAP + 1, LEAD = 2;
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1;
    logic [AW-1:0] rom_addr;  logic [7:0] rom_q;
    logic frame_start, out_valid;  logic [7:0] out_pixel;
    logic [$clog2(W)-1:0] out_x;  logic [$clog2(H)-1:0] out_y;

    raster_source #(.W(W), .H(H), .GAP(GAP)) dut (.*);

    // the picture ROM: 1-clock read latency, like image_rom
    function automatic int pix(int x, int y); return (x * 29 + y * 71 + 5) & 255; endfunction
    always @(posedge clk) rom_q <= 8'(pix(int'(rom_addr) % W, int'(rom_addr) / W));

    int cyc = 0, fs_cyc = -1, last_fs = -1, last_px = -1, sweeps = 0, pixels = 0, exp_x = 0, exp_y = 0, rst_clocks = 0;
    bit in_sweep = 0;
    always @(posedge clk) begin
        if (reset) begin
            rst_clocks++;
            if (rst_clocks > 2 && (out_valid || frame_start))
                $fatal(1, "FAIL: output still active %0d clocks into reset", rst_clocks);
            in_sweep = 0; exp_x = 0; exp_y = 0; fs_cyc = -1; last_fs = -1;
        end else begin
            rst_clocks = 0;
            if (frame_start) begin
                if (in_sweep) $fatal(1, "FAIL: frame_start in the middle of a sweep (at x=%0d y=%0d)", exp_x, exp_y);
                if (fs_cyc >= 0) $fatal(1, "FAIL: two frame_starts without a sweep between them");
                if (last_fs >= 0 && cyc - last_fs != PERIOD)
                    $fatal(1, "FAIL: frame_starts %0d clocks apart, expected %0d", cyc - last_fs, PERIOD);
                fs_cyc = cyc; last_fs = cyc;
            end
            if (out_valid) begin
                if (exp_x == 0 && exp_y == 0) begin                        // first pixel of a sweep
                    if (fs_cyc < 0) $fatal(1, "FAIL: a sweep began without frame_start");
                    if (cyc - fs_cyc != LEAD)
                        $fatal(1, "FAIL: first pixel %0d clocks after frame_start, expected %0d", cyc - fs_cyc, LEAD);
                    in_sweep = 1;
                end else if (cyc != last_px + 1)
                    $fatal(1, "FAIL: a gap inside the sweep before (%0d,%0d)", exp_x, exp_y);
                if (out_x != exp_x || out_y != exp_y)
                    $fatal(1, "FAIL: pixel %0d at (%0d,%0d), expected (%0d,%0d)", pixels, out_x, out_y, exp_x, exp_y);
                if (out_pixel != 8'(pix(exp_x, exp_y)))
                    $fatal(1, "FAIL: pixel (%0d,%0d) = %0d, expected %0d", exp_x, exp_y, out_pixel, pix(exp_x, exp_y));
                last_px = cyc; pixels++;
                if (exp_x == W - 1) begin
                    exp_x = 0;
                    if (exp_y == H - 1) begin exp_y = 0; in_sweep = 0; sweeps++; fs_cyc = -1; end
                    else exp_y++;
                end else exp_x++;
            end else if (in_sweep)
                $fatal(1, "FAIL: out_valid dropped inside a sweep before (%0d,%0d)", exp_x, exp_y);
        end
        cyc++;
    end

    initial begin
        int s0;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(negedge clk); reset = 0;
        wait (sweeps == 2);
        wait (exp_y == 2);                                   // in the middle of the third sweep
        @(negedge clk); reset = 1; repeat (4) @(negedge clk); reset = 0;
        s0 = sweeps;
        wait (sweeps == s0 + 2);
        repeat (PERIOD) @(negedge clk);
        $display("ALL TESTS PASSED: tb_raster_source (%0d whole sweeps, %0d pixels, reset mid-sweep recovered)", sweeps, pixels);
        $finish;
    end
    initial begin #200_000; $fatal(1, "FAIL: timeout (%0d sweeps)", sweeps); end
endmodule
