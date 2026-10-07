`timescale 1ns/1ps
/*
 *  tb_reset_sync.sv -- self-checking test for reset_sync, at STAGES = 2 (as used) and 3.
 *
 *  Checks:
 *    1. reset is high within 1 ns of arst_n going low, between clock edges (asynchronous assert)
 *    2. reset is high even when the clock is stopped
 *    3. after arst_n goes high, reset is still high just before the STAGES-th rising edge and low
 *       just after it, for releases at several points inside the clock period (synchronous release)
 *    4. a 2 ns glitch low on arst_n still produces a full reset
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: reset_sync at the end.
 */
module tb_reset_sync;
    localparam real T = 10.0;                // clock period, ns

    logic clk = 1'b0, clk_en = 1'b1;
    always #(T/2) if (clk_en) clk = ~clk;

    logic arst_n = 1'b0;
    logic reset2, reset3;
    reset_sync #(.STAGES(2)) dut2 (.clk, .arst_n, .reset(reset2));
    reset_sync #(.STAGES(3)) dut3 (.clk, .arst_n, .reset(reset3));

    task automatic expect_both(input logic e2, input logic e3, input string what);
        if (reset2 !== e2) $fatal(1, "FAIL %s: STAGES=2 reset = %b, expected %b at %0t", what, reset2, e2, $time);
        if (reset3 !== e3) $fatal(1, "FAIL %s: STAGES=3 reset = %b, expected %b at %0t", what, reset3, e3, $time);
    endtask

    // release arst_n `offset` ns after a rising edge, then count edges until each reset falls
    task automatic check_release(input real offset);
        @(posedge clk); #(offset);
        arst_n = 1'b1;
        #0.1 expect_both(1'b1, 1'b1, $sformatf("still in reset right after release (offset %0.1f)", offset));
        for (int edge_n = 1; edge_n <= 3; edge_n++) begin
            @(posedge clk);
            #0.1;   // just after the edge
            expect_both(edge_n >= 2 ? 1'b0 : 1'b1, edge_n >= 3 ? 1'b0 : 1'b1,
                        $sformatf("after edge %0d of release (offset %0.1f)", edge_n, offset));
            #(T - 0.2); // just before the next edge: nothing may change between edges
            expect_both(edge_n >= 2 ? 1'b0 : 1'b1, edge_n >= 3 ? 1'b0 : 1'b1,
                        $sformatf("between edges %0d and %0d (offset %0.1f)", edge_n, edge_n + 1, offset));
        end
    endtask

    initial begin
        // power-up with the button held
        #1 expect_both(1'b1, 1'b1, "power-up with arst_n low");
        repeat (3) @(posedge clk);

        // 3. synchronous release at 1.0, 2.5, 4.9, 5.1, 7.5 and 9.5 ns into the period,
        //    with 1. asynchronous asserts in between
        check_release(1.0);
        // 1. asynchronous assert, mid-period
        @(posedge clk); #3 arst_n = 1'b0; #1 expect_both(1'b1, 1'b1, "async assert mid-period");
        check_release(2.5);
        @(posedge clk); #6 arst_n = 1'b0; #0.5 expect_both(1'b1, 1'b1, "async assert after falling edge");
        check_release(4.9);
        @(posedge clk); #1 arst_n = 1'b0;
        check_release(5.1);
        @(posedge clk); #1 arst_n = 1'b0;
        check_release(7.5);
        @(posedge clk); #1 arst_n = 1'b0;
        check_release(9.5);

        // 2. assert with the clock stopped
        @(negedge clk); clk_en = 1'b0;
        #20 arst_n = 1'b0;
        #1  expect_both(1'b1, 1'b1, "async assert with clock stopped");
        #20 arst_n = 1'b1;
        #20 expect_both(1'b1, 1'b1, "no release while clock stopped");
        clk_en = 1'b1;
        @(posedge clk); @(posedge clk); #0.1 expect_both(1'b0, 1'b1, "release after clock restarts");
        @(posedge clk); #0.1 expect_both(1'b0, 1'b0, "release after clock restarts (3 stages)");

        // 4. a 2 ns glitch between edges gives a full reset
        @(posedge clk); #3 arst_n = 1'b0; #2 arst_n = 1'b1;
        #0.1 expect_both(1'b1, 1'b1, "glitch caught");
        @(posedge clk); #0.1 expect_both(1'b1, 1'b1, "glitch: edge 1");
        @(posedge clk); #0.1 expect_both(1'b0, 1'b1, "glitch: edge 2");
        @(posedge clk); #0.1 expect_both(1'b0, 1'b0, "glitch: edge 3");

        $display("ALL TESTS PASSED: reset_sync");
        $finish;
    end

    initial begin #100us; $fatal(1, "FAIL: timeout"); end

    // waveform for the report: ./run_tests.sh with TRACE=1 writes build/<name>/tb_reset_sync.vcd
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_reset_sync.vcd");
        $dumpvars(0, tb_reset_sync);
    end
endmodule
