`timescale 1ns/1ps
/*
 *  tb_video_pll: the simulation stand-in for the pixel-clock PLL.
 *
 *  On the board video_pll is the altera_pll primitive, which simulators cannot run; under Verilator or
 *  ModelSim the module becomes a behavioural clock. Every pixel-clock testbench relies on that clock
 *  being the real one's frequency, so this checks it: 20 periods of exactly 40 ns (25 MHz), each high
 *  for exactly 20 ns (50 % duty), and `locked` high throughout. (The hardware PLL's frequency is set by
 *  its parameters and checked in the Timing Analyzer, not here.)
 */
module tb_video_pll;
    logic refclk = 0; always #10 refclk = ~refclk;       // 50 MHz
    logic rst = 1'b0;
    wire  outclk_0, locked;

    video_pll dut (.*);

    initial begin
        realtime t_rise, t_fall, t_prev;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        repeat (3) @(posedge outclk_0);
        t_prev = $realtime;
        for (int i = 0; i < 20; i++) begin
            @(negedge outclk_0); t_fall = $realtime;
            @(posedge outclk_0); t_rise = $realtime;
            if (t_rise - t_prev != 40.0) $fatal(1, "FAIL: period %0.3f ns, expected 40 ns (25 MHz)", t_rise - t_prev);
            if (t_fall - t_prev != 20.0) $fatal(1, "FAIL: high for %0.3f ns, expected 20 ns", t_fall - t_prev);
            if (locked !== 1'b1)         $fatal(1, "FAIL: locked = %b", locked);
            t_prev = t_rise;
        end
        $display("ALL TESTS PASSED: tb_video_pll (20 periods of 40 ns, 50 %% duty, locked)");
        $finish;
    end
endmodule
