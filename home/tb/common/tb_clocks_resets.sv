`timescale 1ns/1ps
/*
 *  tb_clocks_resets.sv -- self-checking test for clocks_resets (with video_pll's simulation stand-in).
 *
 *  Checks:
 *    1. clk_a is CLOCK_50 itself; clk_p has a 40.0 ns period (25 MHz) and a 50 % duty cycle
 *    2. pll_locked is high
 *    3. while KEY0 is held, reset_a and reset_p are both high, and both rise within 1 ns of a press
 *    4. after KEY0 is released, reset_a falls exactly on the 2nd rising edge of clk_a and reset_p
 *       exactly on the 2nd rising edge of clk_p, for releases at several times
 *    5. view_sel equals SW2-1 as it was two clk_p edges earlier, for all four settings
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: clocks_resets at the end.
 */
module tb_clocks_resets;
    logic clock_50 = 1'b0;
    always #10 clock_50 = ~clock_50;         // 50 MHz

    logic       key0_n = 1'b0;               // power up with KEY0 held
    logic [1:0] sw_view = 2'd0;
    logic       clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;

    clocks_resets dut (.clock_50, .key0_n, .sw_view, .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    // ---- 1 and 2: clocks ----
    task automatic check_clocks();
        realtime t_rise0, t_rise10, t_fall;
        repeat (20) begin
            @(clock_50);
            #0.01 if (clk_a !== clock_50) $fatal(1, "FAIL: clk_a is not CLOCK_50 at %0t", $time);
        end
        @(posedge clk_p); t_rise0 = $realtime;
        @(negedge clk_p); t_fall  = $realtime;
        repeat (10) @(posedge clk_p);
        t_rise10 = $realtime;
        if (t_rise10 - t_rise0 != 400.0)
            $fatal(1, "FAIL: 10 clk_p periods took %0.3f ns, expected 400 ns (25 MHz)", t_rise10 - t_rise0);
        if (t_fall - t_rise0 != 20.0)
            $fatal(1, "FAIL: clk_p high for %0.3f ns, expected 20 ns (50 %% duty)", t_fall - t_rise0);
        if (pll_locked !== 1'b1) $fatal(1, "FAIL: pll_locked = %b, expected 1", pll_locked);
    endtask

    // ---- 3 and 4: one press-and-release ----
    // a reset must stay high through edge 1 of its own clock after release and fall on edge 2
    task automatic watch_release_a();
        for (int edge_n = 1; edge_n <= 3; edge_n++) begin
            @(posedge clk_a); #0.01;
            if (reset_a !== (edge_n < 2))
                $fatal(1, "FAIL: reset_a = %b just after clk_a edge %0d after release, expected %b",
                       reset_a, edge_n, edge_n < 2);
        end
    endtask

    task automatic watch_release_p();
        for (int edge_n = 1; edge_n <= 3; edge_n++) begin
            @(posedge clk_p); #0.01;
            if (reset_p !== (edge_n < 2))
                $fatal(1, "FAIL: reset_p = %b just after clk_p edge %0d after release, expected %b",
                       reset_p, edge_n, edge_n < 2);
        end
    endtask

    task automatic press_and_release(input real press_at, input real hold);
        #(press_at) key0_n = 1'b0;
        #0.5;
        if (reset_a !== 1'b1 || reset_p !== 1'b1)
            $fatal(1, "FAIL: 0.5 ns after KEY0 pressed, reset_a = %b, reset_p = %b, expected 1 1",
                   reset_a, reset_p);
        #(hold - 0.5);
        if (reset_a !== 1'b1 || reset_p !== 1'b1)
            $fatal(1, "FAIL: KEY0 held but reset_a = %b, reset_p = %b", reset_a, reset_p);
        key0_n = 1'b1;
        fork
            watch_release_a();
            watch_release_p();
        join
    endtask

    // ---- 5: view select ----
    task automatic check_view(input logic [1:0] v);
        logic [1:0] prev;
        prev = view_sel;
        @(negedge clk_p) sw_view = v;               // change between edges, as a switch would
        @(posedge clk_p); #0.01;
        if (view_sel !== prev) $fatal(1, "FAIL: view_sel = %0d one edge after SW2-1 = %0d, expected still %0d", view_sel, v, prev);
        @(posedge clk_p); #0.01;
        if (view_sel !== v)    $fatal(1, "FAIL: view_sel = %0d two edges after SW2-1 = %0d", view_sel, v);
    endtask

    initial begin
        #1;
        if (reset_a !== 1'b1 || reset_p !== 1'b1)
            $fatal(1, "FAIL: at power-up with KEY0 held, reset_a = %b, reset_p = %b", reset_a, reset_p);
        check_clocks();

        // release from power-up (5.3 ns after an edge, never on one), then presses of different
        // lengths at different times
        #5.3 key0_n = 1'b1;
        fork
            watch_release_a();
            watch_release_p();
        join
        press_and_release(3.0,   50.0);
        press_and_release(17.3,  7.0);
        press_and_release(31.9,  123.4);
        press_and_release(5.0,   2.0);              // shorter than one clk_a period

        check_view(2'd1);
        check_view(2'd2);
        check_view(2'd3);
        check_view(2'd0);

        $display("ALL TESTS PASSED: clocks_resets");
        $finish;
    end

    initial begin #100us; $fatal(1, "FAIL: timeout"); end

    // waveform for the report: ./run_tests.sh with TRACE=1 writes build/<name>/tb_clocks_resets.vcd
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_clocks_resets.vcd");
        $dumpvars(0, tb_clocks_resets);
    end
endmodule
