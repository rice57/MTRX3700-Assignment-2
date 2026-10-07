`timescale 1ns/1ps
/*
 *  tb_cdc_latch: the request/acknowledge crossing that carries key_finder's results to the pixel clock.
 *
 *  Source clock 50 MHz, destination clock 33.3 MHz (unrelated, so every phase relationship occurs).
 *  The source offers a new random 16-bit bundle on about a third of its clocks; update_ok goes high for
 *  5 destination clocks in every 40, like a vertical blank. The bench records every bundle the latch
 *  ACCEPTS (src_valid while src_busy is low) and checks, all the time, that:
 *    * at most one accepted bundle is ever waiting (the source must not take a new one before the old
 *      one has been delivered, or `held` could change while the destination copies it);
 *    * every delivery (dst_updated) happens on a clock where update_ok was high, and delivers exactly
 *      the oldest accepted bundle -- never a torn or dropped one;
 *    * dst_data never changes without dst_updated, and dst_updated is a one-clock pulse.
 *  Then update_ok is held low for 300 destination clocks: nothing may be delivered, the latch must
 *  stay busy with exactly one bundle waiting, and offers meanwhile must be dropped; when update_ok
 *  returns, the waiting bundle must come through. At the end every accepted bundle has been delivered.
 */
module tb_cdc_latch;
    localparam int WIDTH = 16;
    logic src_clk = 0; always #10 src_clk = ~src_clk;    // 50 MHz
    logic dst_clk = 0; always #15 dst_clk = ~dst_clk;    // 33.3 MHz
    logic src_valid = 1'b0; logic [WIDTH-1:0] src_data = '0; logic src_busy;
    logic dst_reset = 1'b1, update_ok = 1'b0; logic [WIDTH-1:0] dst_data; logic dst_updated;

    cdc_latch #(.WIDTH(WIDTH)) dut (.*);

    logic [WIDTH-1:0] waiting [$];                       // accepted, not yet delivered
    int offered = 0, accepted = 0, delivered = 0, dropped = 0;
    bit driving = 0, blank_on = 1;

    // ---- source side ----
    always @(negedge src_clk) begin
        src_valid = driving && ($urandom_range(0, 2) == 0);
        src_data  = WIDTH'($urandom);
    end
    always @(posedge src_clk) if (src_valid) begin
        offered++;
        if (!src_busy) begin
            waiting.push_back(src_data); accepted++;
            if (waiting.size() > 1) $fatal(1, "FAIL: a second bundle was accepted before the first was delivered");
        end else dropped++;
    end

    // ---- destination side ----
    int dcyc = 0;
    always @(negedge dst_clk) begin
        update_ok = blank_on && ((dcyc % 40) < 5);
        dcyc++;
    end
    logic uo_prev = 1'b0, upd_prev = 1'b0;
    logic [WIDTH-1:0] last_data;
    bit have = 0;
    always @(posedge dst_clk) begin
        if (!dst_reset) begin
            if (dst_updated) begin
                if (!uo_prev) $fatal(1, "FAIL: delivered on a clock where update_ok was low");
                if (upd_prev) $fatal(1, "FAIL: dst_updated high for more than one clock");
                if (waiting.size() == 0) $fatal(1, "FAIL: delivered %h, which was never accepted", dst_data);
                if (dst_data !== waiting[0]) $fatal(1, "FAIL: delivered %h, expected %h", dst_data, waiting[0]);
                void'(waiting.pop_front());
                delivered++; have = 1; last_data = dst_data;
            end else if (have && dst_data !== last_data)
                $fatal(1, "FAIL: dst_data changed to %h without dst_updated", dst_data);
        end
        uo_prev  <= update_ok;
        upd_prev <= dst_updated;
    end

    initial begin
        int d0;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (4) @(posedge dst_clk); dst_reset = 1'b0;
        repeat (4) @(posedge src_clk); driving = 1;

        wait (delivered >= 20);                          // 1. normal running

        @(negedge dst_clk); blank_on = 0;                // 2. no blanking for 300 destination clocks
        repeat (2) @(negedge dst_clk);                   // let a delivery already under way finish
        d0 = delivered;
        repeat (300) @(negedge dst_clk);
        if (delivered != d0) $fatal(1, "FAIL: %0d bundles delivered while update_ok was low", delivered - d0);
        if (waiting.size() != 1 || src_busy !== 1'b1)
            $fatal(1, "FAIL: with no blanking the latch should hold exactly one bundle and be busy (waiting %0d, busy %b)", waiting.size(), src_busy);
        @(negedge dst_clk); blank_on = 1;                // 3. blanking returns: the waiting bundle goes
        wait (delivered >= d0 + 3);

        driving = 0;                                     // 4. drain
        repeat (200) @(negedge dst_clk);
        if (waiting.size() != 0) $fatal(1, "FAIL: %0d accepted bundles were never delivered", waiting.size());
        if (delivered != accepted) $fatal(1, "FAIL: %0d accepted but %0d delivered", accepted, delivered);
        if (dropped == 0) $fatal(1, "FAIL: no offer was ever dropped, so the busy case was not exercised");
        $display("ALL TESTS PASSED: tb_cdc_latch (%0d offered, %0d accepted and delivered in order, %0d dropped while busy)",
                 offered, accepted, dropped);
        $finish;
    end
    initial begin #2_000_000; $fatal(1, "FAIL: timeout (%0d delivered)", delivered); end
endmodule
