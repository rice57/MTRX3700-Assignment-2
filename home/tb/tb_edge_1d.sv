`timescale 1ns/1ps
// tb_edge_1d: a 16x6 picture of varied grey values, streamed in raster order with gaps in in_valid.
// Every output must be 4*|p(x,y) - p(x-1,y)| computed here from the same picture, outputs must arrive
// in raster order carrying the right coordinates, column 0 must never be output, and there must be
// exactly (W-1)*H outputs.
module tb_edge_1d;
    localparam int W = 16, H = 6;
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1, in_valid = 0; logic [7:0] in_pixel = '0; logic [3:0] in_x = '0; logic [2:0] in_y = '0;
    logic out_valid; logic [11:0] out_val; logic [3:0] out_x; logic [2:0] out_y;
    edge_1d #(.W(W), .H(H)) dut (.*);

    // the picture: rising, falling and equal neighbours all occur
    function automatic int pix(int x, int y); return ((x * 53 + y * 29) ^ (x << 4)) & 255; endfunction

    int outputs = 0, exp_x = 1, exp_y = 0;
    always @(posedge clk) if (out_valid) begin : chk
        int a, b, expect_v;
        if (out_x != exp_x || out_y != exp_y)
            $fatal(1, "FAIL: output %0d at (%0d,%0d), expected (%0d,%0d)", outputs, out_x, out_y, exp_x, exp_y);
        a = pix(exp_x, exp_y); b = pix(exp_x - 1, exp_y);
        expect_v = 4 * ((a > b) ? a - b : b - a);
        if (out_val != expect_v) $fatal(1, "FAIL: (%0d,%0d) got %0d expected %0d", out_x, out_y, out_val, expect_v);
        outputs++;
        if (exp_x == W-1) begin exp_x = 1; exp_y++; end else exp_x++;
    end

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(posedge clk); reset = 0;
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) begin
            @(negedge clk); in_valid = 1; in_pixel = 8'(pix(x, y)); in_x = 4'(x); in_y = 3'(y);
            if (x == 5 || (x == W-1 && y == 2)) begin @(negedge clk); in_valid = 0; end   // gaps must not matter
        end
        @(negedge clk); in_valid = 0; repeat (4) @(posedge clk);
        if (outputs != (W-1)*H) $fatal(1, "FAIL: %0d outputs, expected %0d", outputs, (W-1)*H);
        $display("ALL TESTS PASSED: tb_edge_1d");
        $finish;
    end
endmodule
