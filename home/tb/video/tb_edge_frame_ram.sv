`timescale 1ns/1ps
/*
 *  tb_edge_frame_ram: the view-1 edge buffer on a 16x8 picture, written at 50 MHz and read at 25 MHz.
 *
 *  The bench keeps its own copy of what the RAM should hold, stored = min(15, value >> 4), and checks
 *  by reading every address through the read port (1-clock latency):
 *    1  a full picture written with values from 0 to 1099 (so most of the 4-bit range and saturation)
 *    2  a second full pass with wr_en LOW and different data: nothing may change
 *    3  every third pixel overwritten, plus the edge cases of the scaling at known addresses:
 *         15 -> 0,  16 -> 1,  239 -> 14,  240 -> 15 (first saturated value),  255 -> 15,  4095 -> 15
 *    4  the write pipeline: a value written now is readable two write-clock edges later
 *  and that a held read address keeps returning the same value.
 */
module tb_edge_frame_ram;
    localparam int W = 16, H = 8, VW = 12, DW = 4, SHIFT = 4, N = W * H, AW = $clog2(N);
    localparam int XW = $clog2(W), YW = $clog2(H);
    logic wr_clk = 0; always #10 wr_clk = ~wr_clk;       // analysis clock, 50 MHz
    logic rd_clk = 0; always #20 rd_clk = ~rd_clk;       // pixel clock, 25 MHz
    logic wr_en = 0; logic [XW-1:0] wr_x = '0; logic [YW-1:0] wr_y = '0; logic [VW-1:0] wr_val = '0;
    logic [AW-1:0] rd_addr = '0; logic [DW-1:0] rd_q;

    edge_frame_ram #(.W(W), .H(H), .VW(VW), .DW(DW), .SHIFT(SHIFT)) dut (.*);

    int model [N];
    function automatic int stored(int v); return ((v >> SHIFT) > 15) ? 15 : (v >> SHIFT); endfunction

    task automatic write_px(input int x, input int y, input int v, input bit en);
        @(negedge wr_clk);
        wr_en = en; wr_x = XW'(x); wr_y = YW'(y); wr_val = VW'(v);
        if (en) model[y * W + x] = stored(v);
    endtask
    task automatic settle();
        @(negedge wr_clk); wr_en = 0;
        repeat (3) @(negedge wr_clk);                    // register stage + RAM write, plus margin
    endtask
    int checks = 0;
    task automatic check_all(input string what);
        for (int a = 0; a < N; a++) begin
            @(negedge rd_clk); rd_addr = AW'(a);
            @(negedge rd_clk);
            if (int'(rd_q) != model[a])
                $fatal(1, "FAIL: %s: address %0d (x=%0d y=%0d) = %0d, expected %0d", what, a, a % W, a / W, rd_q, model[a]);
            checks++;
        end
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (2) @(negedge wr_clk);

        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) write_px(x, y, (x * 37 + y * 91 + 3) % 1100, 1);
        settle(); check_all("1 full write");

        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) write_px(x, y, 4095 - x, 0);
        settle(); check_all("2 wr_en low");

        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if ((x + y) % 3 == 0) write_px(x, y, 1023 - 7 * x - y, 1);
        write_px(1, 1, 15, 1);   write_px(2, 1, 16, 1);  write_px(3, 1, 239, 1);
        write_px(4, 1, 240, 1);  write_px(5, 1, 255, 1); write_px(6, 1, 4095, 1);
        settle(); check_all("3 overwrite and scaling edges");
        if (model[W + 1] != 0 || model[W + 2] != 1 || model[W + 3] != 14 || model[W + 4] != 15 || model[W + 6] != 15)
            $fatal(1, "FAIL: the bench's own scaling model is wrong");

        // 4. write-to-read timing: write at one edge, readable after the next edge
        @(negedge rd_clk); rd_addr = AW'(5 * W + 9);
        write_px(9, 5, 200, 1);                          // stored 12
        @(negedge wr_clk); wr_en = 0;                    // edge 1: registered; edge 2: in the RAM
        @(negedge wr_clk);
        @(negedge rd_clk); @(negedge rd_clk);
        if (int'(rd_q) != 12) $fatal(1, "FAIL: 4 a fresh write read back as %0d, expected 12", rd_q);
        repeat (5) begin                                 // held address keeps its value
            @(negedge rd_clk);
            if (int'(rd_q) != 12) $fatal(1, "FAIL: a held read address changed to %0d", rd_q);
        end
        $display("ALL TESTS PASSED: tb_edge_frame_ram (%0d reads)", checks);
        $finish;
    end
endmodule
