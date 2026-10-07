`timescale 1ns/1ps
/*
 *  tb_sync_bits.sv -- self-checking test for sync_bits at WIDTH = 2 (the SW2-1 view select).
 *
 *  The input changes to random values at random times (between clock edges, as a switch would),
 *  held for 1 to 4 clocks. The testbench records the input it sees at every rising edge k and checks
 *  that, just after edge k + 1, q equals it: the first flop captures d at edge k, the second passes it
 *  to q at edge k + 1, so a change appears on q at the second rising edge after it happens.
 *  It also checks the output never changes between edges.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: sync_bits at the end.
 */
module tb_sync_bits;
    localparam real T = 40.0;                // 25 MHz, as for the pixel clock

    logic clk = 1'b0;
    always #(T/2) clk = ~clk;

    logic [1:0] d = 2'b00, q;
    sync_bits #(.WIDTH(2)) dut (.clk, .d, .q);

    logic [1:0] seen [$];                    // input value at each rising edge
    int n_edges;                             // 2-state, starts at 0
    logic [1:0] q_after;

    always @(posedge clk) begin
        seen.push_back(d);
        n_edges <= n_edges + 1;              // read after #1 below, so already updated
    end

    // drive: random value, applied at a random time inside the period, held 1..4 clocks
    initial begin
        @(posedge clk);                       // every change lands 1..37 ns after an edge,
        repeat (400) begin                    // never on one (edges are 40 ns apart)
            automatic int hold = 1 + int'($urandom % 4);
            #(1.0 + ($urandom % 37));
            d = 2'($urandom);
            repeat (hold) @(posedge clk);
        end
    end

    // check just after every edge, and once just before the next edge
    initial begin
        @(posedge clk); @(posedge clk);       // q is undefined until two edges have passed
        repeat (1500) begin
            @(posedge clk);
            #1;
            if (q !== seen[n_edges - 2])
                $fatal(1, "FAIL: after edge %0d q = %b, expected input sampled at the edge before = %b",
                       n_edges, q, seen[n_edges - 2]);
            q_after = q;
            #(T - 2);
            if (q !== q_after)
                $fatal(1, "FAIL: q changed between edges (%b -> %b) at %0t", q_after, q, $time);
        end
        $display("ALL TESTS PASSED: sync_bits");
        $finish;
    end

    // waveform for the report: ./run_tests.sh with TRACE=1 writes build/<name>/tb_sync_bits.vcd
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_sync_bits.vcd");
        $dumpvars(0, tb_sync_bits);
    end
endmodule
