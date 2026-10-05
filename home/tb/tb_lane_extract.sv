`timescale 1ns/1ps
// tb_lane_extract: lane l must be (list[K0+l], list[K0+l+1]); valid only when at least K0+NL+1
// boundaries were found and every lane has a positive width. Hand-picked cases first (exactly
// enough, one too few, extra boundaries, a zero-width lane), then 200 random sorted lists.
module tb_lane_extract;
    localparam int W = 64, NMAX = 8, NL = 4, K0 = 1;
    localparam int XW = $clog2(W), CW = $clog2(NMAX) + 1;
    logic [CW-1:0] count; logic [NMAX*XW-1:0] edge_list;
    logic valid; logic [NL*XW-1:0] lane_x0, lane_x1;
    lane_extract #(.W(W), .NMAX(NMAX), .NL(NL), .K0(K0)) dut (.*);

    int list [NMAX];
    int checks = 0;
    task automatic check(input int n, input string what);
        logic exp_valid;
        edge_list = '0;
        for (int i = 0; i < NMAX; i++) edge_list[i*XW +: XW] = XW'(list[i]);
        count = CW'(n);
        #1;
        exp_valid = (n >= K0 + NL + 1);
        for (int l = 0; l < NL; l++) if (list[K0+l+1] <= list[K0+l]) exp_valid = 1'b0;
        if (valid !== exp_valid) $fatal(1, "FAIL: %s: valid = %0d, expected %0d", what, valid, exp_valid);
        for (int l = 0; l < NL; l++) begin
            if (lane_x0[l*XW +: XW] !== XW'(list[K0+l]))
                $fatal(1, "FAIL: %s: lane %0d starts at %0d, expected %0d", what, l, lane_x0[l*XW +: XW], list[K0+l]);
            if (lane_x1[l*XW +: XW] !== XW'(list[K0+l+1]))
                $fatal(1, "FAIL: %s: lane %0d ends at %0d, expected %0d", what, l, lane_x1[l*XW +: XW], list[K0+l+1]);
        end
        checks++;
    endtask

    initial begin
        int x;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        list = '{5, 15, 25, 35, 45, 55, 0, 0};   check(6, "exactly K0+NL+1 boundaries");
                                                  check(5, "one boundary too few");
        list = '{3, 10, 17, 24, 31, 38, 45, 52}; check(8, "extra boundaries are ignored");
        list = '{5, 15, 25, 25, 45, 55, 0, 0};   check(6, "a zero-width lane");
        list = '{5, 15, 25, 20, 45, 55, 0, 0};   check(6, "boundaries out of order");
        for (int t = 0; t < 200; t++) begin
            x = $urandom_range(0, 6);
            for (int i = 0; i < NMAX; i++) begin
                list[i] = x;
                x = x + $urandom_range(0, 9); if (x > W-1) x = W-1;
            end
            check($urandom_range(0, NMAX), "random sorted list");
        end
        $display("ALL TESTS PASSED: tb_lane_extract (%0d cases)", checks);
        $finish;
    end
endmodule
