`timescale 1ns/1ps
/*
 *  tb_key_results.sv -- what the partner's key finder reports for each picture and detector, read
 *  where the game will read it: after cdc_latch, in the pixel clock.
 *
 *  For piano1 and piano2, each with the 1-D detector (SW5 = 0) and Sobel (SW5 = 1), it waits three
 *  frames after the switches change, then prints the boundary list and the four lanes, and checks:
 *    - lanes_valid is 1
 *    - the boundaries are in increasing order and at least min_gap (12) apart
 *    - every lane is a plausible white key: 25..60 picture columns wide
 *    - lane l ends where lane l+1 starts (four neighbouring keys)
 *  Stops with $fatal on the first failure; prints ALL TESTS PASSED: key_results at the end.
 */
module tb_key_results;
    localparam int H_RES = 640, V_RES = 480, H_TOT = 800, V_TOT = 525, XW = 9;

    logic clk_a = 1'b0, clk_p = 1'b0;
    always #10 clk_a = ~clk_a;
    always #20 clk_p = ~clk_p;

    logic reset_a = 1'b1, reset_p = 1'b1;
    logic [1:0] sw_img = 2'd0, view_sel = 2'd0;
    logic sw_sobel = 1'b0;
    logic [29:0] data;
    logic sop, eop, valid, ready, results_valid, lanes_valid, updated_seen;
    logic [5:0] edge_count;

    step3_video dut (
        .clk_a, .reset_a, .clk_p, .reset_p, .sw_img, .sw_sobel, .view_sel,
        .data, .sop, .eop, .valid, .ready,
        .results_valid, .lanes_valid, .edge_count, .updated_seen);

    // VGA-style sink
    int hcnt = 0, vcnt = 0, frame = 0;
    logic sink_locked = 1'b0;
    always_ff @(posedge clk_p) begin
        hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
        if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
        if (reset_p) sink_locked <= 1'b0;
        else if (valid && ready && sop && hcnt == 0 && vcnt == 0) sink_locked <= 1'b1;
        if (valid && ready && sop) frame <= frame + 1;
    end
    assign ready = (hcnt < H_RES) && (vcnt < V_RES) && (sink_locked || (hcnt == 0 && vcnt == 0));

    task automatic report(input string name);
        logic [32*XW-1:0] list;
        logic [4*XW-1:0]  x0, x1;
        string s;
        int prev, b, a0, a1;
        list = dut.u_video_side.edge_list;
        x0   = dut.u_video_side.lane_x0;
        x1   = dut.u_video_side.lane_x1;
        s = "";
        prev = -1000;
        for (int i = 0; i < edge_count; i++) begin
            b = int'(list[i*XW +: XW]);
            s = {s, $sformatf("%0d ", b)};
            if (b <= prev || b - prev < 12)
                $fatal(1, "FAIL %s: boundary %0d at %0d is not at least 12 after %0d", name, i, b, prev);
            prev = b;
        end
        $display("  %-16s %0d boundaries: %s", name, edge_count, s);
        if (lanes_valid !== 1'b1) $fatal(1, "FAIL %s: lanes_valid = %b", name, lanes_valid);
        s = "";
        for (int l = 0; l < 4; l++) begin
            a0 = int'(x0[l*XW +: XW]); a1 = int'(x1[l*XW +: XW]);
            s = {s, $sformatf("%0d-%0d  ", a0, a1)};
            if (a1 - a0 < 25 || a1 - a0 > 60)
                $fatal(1, "FAIL %s: lane %0d is %0d-%0d, %0d columns wide", name, l, a0, a1, a1 - a0);
            if (l < 3 && a1 !== int'(x0[(l+1)*XW +: XW]))
                $fatal(1, "FAIL %s: lane %0d ends at %0d but lane %0d starts elsewhere", name, l, a1, l + 1);
        end
        $display("  %-16s lanes 0-3 (picture columns): %s(screen x = 2 x)", "", s);
    endtask

    task automatic settle();
        int f;
        f = frame;
        wait (frame == f + 3);
    endtask

    initial begin
        repeat (5) @(posedge clk_p);
        @(negedge clk_a) reset_a = 1'b0;
        @(negedge clk_p) reset_p = 1'b0;
        sw_img = 2'd0; sw_sobel = 1'b0; settle(); report("piano1, 1-D");
        sw_img = 2'd0; sw_sobel = 1'b1; settle(); report("piano1, Sobel");
        sw_img = 2'd1; sw_sobel = 1'b0; settle(); report("piano2, 1-D");
        sw_img = 2'd1; sw_sobel = 1'b1; settle(); report("piano2, Sobel");
        $display("ALL TESTS PASSED: key_results");
        $finish;
    end
    initial begin #2s; $fatal(1, "FAIL: timeout"); end

    logic unused_tb;                         // the rest of the stream is checked by tb_step3_video
    assign unused_tb = ^{data, eop, results_valid, updated_seen, view_sel};
endmodule
