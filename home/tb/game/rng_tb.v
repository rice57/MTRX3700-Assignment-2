`timescale 1ns/1ns

// rng_tb.v -- self-checking testbench for rtl/rng.v.

// Four tests, in order:
//   1. every level produces values inside its declared range
//   2. the LFSR is actually running -- values change, no lock-up
//   3. the level input takes effect on the very next sample
//   4. the ranges genuinely differ, so `level` is not being ignored

module rng_tb;

    reg        clk;
    reg  [1:0] level;
    wire [3:0] random_value;

    reg        rst;
    rng #(.SEED(340)) dut (
        .clk          (clk),
        .rst          (rst),
        .level        (level),
        .random_value (random_value)
    );

    initial clk = 0;
    always #10 clk = ~clk;      // 20 ns period = 50 MHz

    initial begin : waveform_dump
        if ($test$plusargs("dump")) begin
`ifdef VERILATOR
            $dumpfile("waveform.fst");
`else
            $dumpfile("waveform.vcd");
`endif
            $dumpvars(0, rng_tb);
        end
    end

    // Expected ranges, transcribed from rng.v's case statement.
    // 2'b00 is not a level level_select ever emits for play; the module
    // documents it as falling through to the easy range.
    function [3:0] lo_for(input [1:0] lvl);
        case (lvl)
            2'b01:   lo_for = 4'd4;   // easy
            2'b10:   lo_for = 4'd3;   // medium
            2'b11:   lo_for = 4'd2;   // hard
            default: lo_for = 4'd4;   // 2'b00, no level selected
        endcase
    endfunction

    function [3:0] hi_for(input [1:0] lvl);
        case (lvl)
            2'b01:   hi_for = 4'd7;   // easy
            2'b10:   hi_for = 4'd5;   // medium
            2'b11:   hi_for = 4'd4;   // hard
            default: hi_for = 4'd7;
        endcase
    endfunction

    function [8*7:1] name_for(input [1:0] lvl);
        case (lvl)
            2'b01:   name_for = "easy   ";
            2'b10:   name_for = "medium ";
            2'b11:   name_for = "hard   ";
            default: name_for = "none   ";
        endcase
    endfunction

    integer i, l;
    reg [3:0] first_val, v;
    reg       saw_change;

    // Records, per level, whether a given value was ever produced. Used by
    // test 4 to show the levels really do occupy different ranges.
    reg [15:0] seen [0:3];

    initial begin : test_cases

        for (l = 0; l < 4; l = l + 1) seen[l] = 16'b0;
        // Load the seed: without a reset the LFSR starts at all zeros, the one state an XOR LFSR
        // never leaves, and every test below would see a constant.
        rst = 1'b1;
        @(posedge clk); @(posedge clk);
        @(negedge clk) rst = 1'b0;

        // --- Test 1: every level stays inside its declared range ----------
        // 400 samples per level is far more than the LFSR's visible cycle at
        // these widths, so this is close to exhaustive over what it can emit.
        for (l = 0; l < 4; l = l + 1) begin
            @(negedge clk) level = l[1:0];
            @(posedge clk);
            for (i = 0; i < 400; i = i + 1) begin
                @(posedge clk);
                #1;
                v = random_value;
                seen[l][v] = 1'b1;
                if (v < lo_for(l[1:0]) || v > hi_for(l[1:0]))
                    $fatal(1, "FAIL test 1: level %b (%0s) produced %0d, outside [%0d,%0d]",
                           l[1:0], name_for(l[1:0]), v, lo_for(l[1:0]), hi_for(l[1:0]));
            end
        end
        $display("PASS test 1: all four levels stay inside their declared ranges");


        // --- Test 2: the LFSR is running, not stuck -----------------------
        // A dead LFSR (all-zero lock-up, or a wrong tap set) would emit one
        // constant value forever and still pass test 1.
        @(negedge clk) level = 2'b01;      // easy
        @(posedge clk); #1;
        first_val  = random_value;
        saw_change = 1'b0;
        for (i = 0; i < 200; i = i + 1) begin
            @(posedge clk);
            #1;
            if (random_value !== first_val) saw_change = 1'b1;
        end
        if (!saw_change)
            $fatal(1, "FAIL test 2: value stuck at %0d for 200 cycles -- LFSR not running",
                   first_val);
        $display("PASS test 2: the LFSR is running (output varies over 200 cycles)");


        // --- Test 3: a level change takes effect immediately --------------
        // random_value is combinational from the level inputs, so switching
        // difficulty must be reflected on the next sample
        @(negedge clk) level = 2'b11;      // hard, range [2,4]
        #1;
        if (random_value < 4'd2 || random_value > 4'd4)
            $fatal(1, "FAIL test 3: immediately after selecting hard, value=%0d outside [2,4]",
                   random_value);
        @(negedge clk) level = 2'b01;      // easy, range [4,7]
        #1;
        if (random_value < 4'd4 || random_value > 4'd7)
            $fatal(1, "FAIL test 3: immediately after selecting easy, value=%0d outside [4,7]",
                   random_value);
        $display("PASS test 3: a level change takes effect on the next sample");


        // --- Test 4: the levels are genuinely different -------------------
        // A module that ignored `level` entirely would pass tests 1-3 if the
        // ranges happened to overlap. Hard can never emit 7 and easy can
        // never emit 2, so requiring those proves `level` is really used.
        if (!seen[2'b01][7])
            $fatal(1, "FAIL test 4: easy never produced 7, so its range is not [4,7]");
        if (seen[2'b11][7])
            $fatal(1, "FAIL test 4: hard produced 7, which is outside [2,4]");
        if (!seen[2'b11][2])
            $fatal(1, "FAIL test 4: hard never produced 2, so its range is not [2,4]");
        if (seen[2'b01][2])
            $fatal(1, "FAIL test 4: easy produced 2, which is outside [4,7]");
        $display("PASS test 4: the level input genuinely changes the output range");


        $display("ALL TESTS PASSED: rng_tb");
        $finish;
    end

endmodule
