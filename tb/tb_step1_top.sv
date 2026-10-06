`timescale 1ns/1ps
/*
 *  tb_step1_top.sv -- self-checking test for the Step 1 bring-up top level.
 *
 *  The half-second counts are overridden to 10 (CLOCK_50) and 5 (pixel clock), so each blinker
 *  should toggle every 200 ns if, and only if, the pixel clock runs at half of CLOCK_50.
 *  Checks: LEDR9 (locked) is on; LEDR8-7 show the resets; LEDR3-2 follow SW2-1; both blinkers stay
 *  off while KEY0 is held; after release each blinker toggles exactly every 200 ns.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: step1_top at the end.
 */
module tb_step1_top;
    logic CLOCK_50 = 1'b0;
    always #10 CLOCK_50 = ~CLOCK_50;

    logic [3:0] KEY = 4'b1110;               // KEY0 held at power-up
    logic [9:0] SW  = '0;
    logic [9:0] LEDR;

    step1_top #(.HALF_A(10), .HALF_P(5)) dut (.CLOCK_50, .KEY, .SW, .LEDR);

    // time between consecutive toggles of one LED must be exactly 200 ns
    task automatic check_blinker(input logic [3:0] bit_n, input string name);
        realtime t0, t1;
        @(LEDR[bit_n]); t0 = $realtime;
        repeat (4) begin
            @(LEDR[bit_n]); t1 = $realtime;
            if (t1 - t0 != 200.0)
                $fatal(1, "FAIL: %s toggled %0.1f ns after its last toggle, expected 200 ns", name, t1 - t0);
            t0 = t1;
        end
    endtask

    initial begin
        #1;
        if (LEDR[9] !== 1'b1)         $fatal(1, "FAIL: LEDR9 (PLL locked) is off");
        if (LEDR[8:7] !== 2'b11)      $fatal(1, "FAIL: LEDR8-7 = %b with KEY0 held, expected 11", LEDR[8:7]);
        #1000;
        if (LEDR[1:0] !== 2'b00)      $fatal(1, "FAIL: blinkers = %b with KEY0 held, expected 00", LEDR[1:0]);

        KEY[0] = 1'b1;
        #200;
        if (LEDR[8:7] !== 2'b00)      $fatal(1, "FAIL: LEDR8-7 = %b after release, expected 00", LEDR[8:7]);
        fork
            check_blinker(0, "LEDR0 (CLOCK_50 blinker)");
            check_blinker(1, "LEDR1 (pixel-clock blinker)");
        join

        SW[2:1] = 2'd2;
        #200;
        if (LEDR[3:2] !== 2'd2)       $fatal(1, "FAIL: LEDR3-2 = %0d, expected SW2-1 = 2", LEDR[3:2]);

        KEY[0] = 1'b0;
        #1000;
        if (LEDR[1:0] !== 2'b00)      $fatal(1, "FAIL: blinkers = %b after pressing KEY0 again", LEDR[1:0]);

        $display("ALL TESTS PASSED: step1_top");
        $finish;
    end

    initial begin #100us; $fatal(1, "FAIL: timeout"); end

    // waveform for the report: ./run_tests.sh with TRACE=1 writes build/<name>/tb_step1_top.vcd
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_step1_top.vcd");
        $dumpvars(0, tb_step1_top);
    end
endmodule
