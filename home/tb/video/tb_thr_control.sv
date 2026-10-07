`timescale 1ns/1ps
/*
 *  tb_thr_control: the threshold keys, with the debounce shortened to 8 clocks.
 *
 *  Every press bounces first (three 2-clock blips, shorter than the debounce) and is then held for
 *  32 clocks, so each press must count exactly once. After every press the bench applies the same
 *  rule to its own copy of the two thresholds and compares:
 *    reset           -> 24 / 104
 *    SW0=0, KEY2 x3, KEY1 x1                       thr_lo 24 -> 36 -> 32
 *    SW0=1, KEY2 x40                               thr_hi climbs and saturates at 255
 *    SW0=1, KEY1 x80                               thr_hi falls and stops at thr_lo
 *    SW0=0, KEY2 x5                                thr_lo cannot pass thr_hi
 *    SW0=0, KEY1 x20                               thr_lo stops at 0
 *    KEY3                                          both back to 24 / 104
 *    a lone 3-clock blip on KEY2                   no change
 *    KEY2 held for 400 clocks                      exactly one step
 */
module tb_thr_control;
    localparam int NW = 8, DEF_LO = 24, DEF_HI = 104, STEP = 4, DEB = 8, TOP = 255;
    logic clk = 0; always #10 clk = ~clk;
    logic reset = 1;
    logic [2:0] key_n = 3'b111;          // {KEY3, KEY2, KEY1}, active low
    logic sw_sel = 1'b0;
    logic [NW-1:0] thr_lo, thr_hi;

    thr_control #(.NW(NW), .DEF_LO(DEF_LO), .DEF_HI(DEF_HI), .STEP(STEP), .DEBOUNCE(DEB)) dut (.*);

    int lo = DEF_LO, hi = DEF_HI, presses = 0;
    localparam int KEY1 = 0, KEY2 = 1, KEY3 = 2;

    task automatic check(input string what);
        if (int'(thr_lo) != lo || int'(thr_hi) != hi)
            $fatal(1, "FAIL: %s: thresholds %0d / %0d, expected %0d / %0d", what, thr_lo, thr_hi, lo, hi);
    endtask

    // press key k (with bounce), update the model, check
    task automatic press(input int k);
        repeat (3) begin key_n[k] = 1'b0; repeat (2) @(negedge clk); key_n[k] = 1'b1; repeat (2) @(negedge clk); end
        key_n[k] = 1'b0; repeat (4 * DEB) @(negedge clk);
        key_n[k] = 1'b1; repeat (4 * DEB) @(negedge clk);
        if (k == KEY3) begin lo = DEF_LO; hi = DEF_HI; end
        else if (k == KEY2) begin
            if (sw_sel) hi = (hi + STEP > TOP) ? TOP : hi + STEP;
            else        lo = (lo + STEP > hi)  ? hi  : lo + STEP;
        end else begin
            if (sw_sel) hi = (hi - STEP < lo) ? lo : hi - STEP;
            else        lo = (lo - STEP < 0)  ? 0  : lo - STEP;
        end
        presses++;
        check($sformatf("press %0d (KEY%0d, SW0=%0d)", presses, k + 1, sw_sel));
    endtask

    task automatic select(input bit s);
        sw_sel = s; repeat (4) @(negedge clk);
    endtask

    initial begin
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (4) @(negedge clk); reset = 0;
        repeat (4 * DEB) @(negedge clk);
        check("after reset");

        select(0); repeat (3) press(KEY2); press(KEY1);
        if (lo != 32) $fatal(1, "FAIL: the bench's own model went wrong (thr_lo %0d, expected 32)", lo);
        select(1); repeat (40) press(KEY2);
        if (hi != TOP) $fatal(1, "FAIL: thr_hi did not reach the 255 limit in the model");
        repeat (80) press(KEY1);
        if (hi != lo) $fatal(1, "FAIL: thr_hi did not stop at thr_lo in the model");
        select(0); repeat (5) press(KEY2);
        repeat (20) press(KEY1);
        if (lo != 0) $fatal(1, "FAIL: thr_lo did not stop at 0 in the model");
        press(KEY3);

        // a lone blip shorter than the debounce: nothing may change
        key_n[KEY2] = 1'b0; repeat (3) @(negedge clk); key_n[KEY2] = 1'b1;
        repeat (4 * DEB) @(negedge clk);
        check("a 3-clock blip");

        // a long hold counts once
        select(1);
        key_n[KEY2] = 1'b0; repeat (400) @(negedge clk); key_n[KEY2] = 1'b1; repeat (4 * DEB) @(negedge clk);
        hi = hi + STEP;
        check("KEY2 held for 400 clocks");

        $display("ALL TESTS PASSED: tb_thr_control (%0d presses)", presses + 1);
        $finish;
    end
endmodule
