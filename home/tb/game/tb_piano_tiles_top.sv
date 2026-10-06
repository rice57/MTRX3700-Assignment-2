`timescale 1ns/1ps
// -----------------------------------------------------------------------
// top_level_tb.sv
//
// Integration testbench for the full dispatch + lane lifecycle chain:
//   tick_gen -> rng -> note_scheduler -> lane_fsm (x4)
//
// Unlike the earlier tb_beat_dispatch version, lane_busy is NOT stubbed by
// this testbench -- it comes straight from four real lane_fsm instances
// reacting to note_scheduler's grants. This lets us verify the actual
// closed loop: scheduler sees an idle lane -> grants it -> lane_fsm
// registers the note -> busy goes high -> scheduler stops granting that
// lane -- exactly the flow that can't be observed with lane_busy stubbed.
//
// score_unit is still NOT instantiated; scoring correctness is out of
// scope here, only lane state machine + dispatch interaction.
//
// Self-checking: FAIL_* prints on any violation, PASS summary at the end.
// -----------------------------------------------------------------------

module tb_piano_tiles_top;

    localparam int NUM_LANES = 4;

    // Overrides so beats and the perfect window are fast in sim.
    localparam int TICK_CYCLES_SIM = 20;
    localparam logic [25:0] PERFECT_CYCLES_SIM = 26'd5;

    localparam time CLK_PERIOD = 20ns; // 50 MHz

    logic clk = 0;
    logic rst;

    logic tick;
    logic [1:0] level;
    logic [3:0] random_value;

    logic [NUM_LANES-1:0] lane_busy;
    logic [NUM_LANES-1:0] spawn_enable;
    logic [3:0]           spawn_value;

    logic [NUM_LANES-1:0] press;
    logic [3:0]           digit   [0:NUM_LANES-1];
    logic [NUM_LANES-1:0] blank_l;
    logic [NUM_LANES-1:0] hit, perfect, miss;

    int errors = 0;
    int checks = 0;

    // ---- clock ----
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---- DUTs: beat + rng + scheduler ----
    tick_gen #(.TICK_CYCLES(TICK_CYCLES_SIM)) dut_tick (
        .clk(clk), .reset(rst), .tick(tick)
    );

    rng #(.SEED(10'b1001101000)) dut_rng (
        .clk(clk), .level(level), .random_value(random_value)
    );

    note_scheduler #(.NUM_LANES(NUM_LANES)) dut_sched (
        .clk(clk), .rst(rst),
        .lane_busy(lane_busy),
        .random_value(random_value),
        .spawn_enable(spawn_enable),
        .spawn_value(spawn_value)
    );

    // ---- DUTs: 4 real lane_fsm instances -- replaces the old lane_busy stub ----
    genvar g;
    generate
        for (g = 0; g < NUM_LANES; g++) begin : lanes
            lane_fsm dut_lane (
                .clk(clk), .rst(rst), .tick(tick),
                .press(press[g]),
                .spawn_en(spawn_enable[g]), .spawn_val(spawn_value),
                .perfect_cycles(PERFECT_CYCLES_SIM),
                .busy(lane_busy[g]), .digit(digit[g]), .blank(blank_l[g]),
                .hit(hit[g]), .perfect(perfect[g]), .miss(miss[g])
            );
        end
    endgenerate

    // -------------------------------------------------------------
    // Check 1: tick is a single-cycle strobe with period TICK_CYCLES_SIM
    // -------------------------------------------------------------
    int cycles_since_tick = 0;
    logic saw_first_tick = 0;

    always @(posedge clk) begin
        if (rst) begin
            cycles_since_tick <= 0;
            saw_first_tick    <= 0;
        end else begin
            cycles_since_tick <= cycles_since_tick + 1;
            if (tick) begin
                checks++;
                if (saw_first_tick && cycles_since_tick != TICK_CYCLES_SIM - 1) begin
                    errors++;
                    $display("FAIL_TICK_PERIOD @%0t: expected period %0d, got %0d",
                              $time, TICK_CYCLES_SIM, cycles_since_tick + 1);
                end
                saw_first_tick    <= 1;
                cycles_since_tick <= 0;
            end
        end
    end

    // -------------------------------------------------------------
    // Check 2: spawn_enable is at most one-hot
    // -------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst && $countones(spawn_enable) > 1) begin
            errors++;
            $display("FAIL_ONE_HOT @%0t: spawn_enable=%b has %0d bits set",
                      $time, spawn_enable, $countones(spawn_enable));
        end
    end

    // -------------------------------------------------------------
    // Check 3: scheduler never spawns into a lane that is (already) busy
    // -------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst && (spawn_enable & lane_busy) != '0) begin
            errors++;
            $display("FAIL_BUSY_SPAWN @%0t: spawn_enable=%b lane_busy=%b overlap",
                      $time, spawn_enable, lane_busy);
        end
    end

    // -------------------------------------------------------------
    // Check 4: closed-loop grant latency -- exactly 1 cycle after
    // spawn_enable[i] goes high, lane_busy[i] must be high. This is the
    // scheduler -> lane_fsm handoff your expected-behaviour description
    // was about; it can only be checked now that real lane_fsm is wired in.
    // -------------------------------------------------------------
    logic [NUM_LANES-1:0] spawn_enable_d;
    always @(posedge clk) spawn_enable_d <= spawn_enable;

    always @(posedge clk) begin
        if (!rst) begin
            for (int i = 0; i < NUM_LANES; i++) begin
                if (spawn_enable_d[i] && !lane_busy[i]) begin
                    errors++;
                    $display("FAIL_GRANT_LATENCY @%0t: lane %0d granted last cycle but busy=0 this cycle",
                              $time, i);
                end
            end
        end
    end

    // -------------------------------------------------------------
    // Check 5: spawn_enable must be a true single-cycle pulse per lane --
    // regression check for the note_scheduler re-grant bug we just fixed.
    // -------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst && (spawn_enable & spawn_enable_d) != '0) begin
            errors++;
            $display("FAIL_DOUBLE_GRANT @%0t: spawn_enable=%b held high 2 cycles running (bits %b)",
                      $time, spawn_enable, spawn_enable & spawn_enable_d);
        end
    end

    // -------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------
    initial begin
        rst   = 1;
        level = 2'b01;
        press = '0;
        repeat (5) @(posedge clk);
        rst = 0;

        // Phase 1: let all 4 lanes fill up naturally from idle, no presses.
        // Exercises the full grant -> busy closed loop for every lane, and
        // confirms the scheduler stops granting once all 4 are occupied.
        wait (lane_busy == '1);
        checks++;
        $display("INFO @%0t: all 4 lanes filled naturally via scheduler grants", $time);

             // Phase 2: lane 0 was granted first (fixed priority, lowest index).
        // Wait for it to reach S_ZERO (digit==0, not blank) -- the valid
        // hit/perfect window -- then press it and confirm the lane resolves
        // and clears busy.
        wait (!blank_l[0] && digit[0] == 4'd0);
        // Drive on the NEGEDGE, away from the edge the DUT samples on. Setting
        // `press` straight after @(posedge clk) races with lane_fsm's own
        // always_ff at that same edge: the FSM can see the press a full clock
        // early, pulse hit, pass through S_RESOLVE and be back in S_IDLE
        // before the check below runs. See docs/WRITING_TESTBENCHES.md step 5.
        @(negedge clk);
        press[0] = 1'b1;
        @(negedge clk);
        press[0] = 1'b0;
        #1; // let lane_fsm's NBA updates (hit/perfect are registered, one clock
            // after the triggering edge) settle before we read them
 
        checks++;
        if (!hit[0] && !perfect[0]) begin
            errors++;
            $display("FAIL_NO_SCORE @%0t: pressed lane 0 in its window but neither hit nor perfect pulsed",
                      $time);
        end

        // S_RESOLVE is exactly 1 cycle, so busy should clear almost immediately.
        repeat (3) @(posedge clk);
        checks++;
        if (lane_busy[0]) begin
            errors++;
            $display("FAIL_STUCK_BUSY @%0t: lane 0 still busy after resolving", $time);
        end

        // Phase 3: confirm the scheduler re-grants lane 0 now that it's idle
        // again -- proves the loop isn't a one-shot, it actually cycles.
        fork
            begin : wait_regrant
                wait (spawn_enable[0]);
                checks++;
                $display("INFO @%0t: lane 0 re-granted after resolving, loop confirmed", $time);
            end
            begin : regrant_timeout
                repeat (TICK_CYCLES_SIM * 4) @(posedge clk);
                errors++;
                $display("FAIL_NO_REGRANT @%0t: lane 0 never got re-granted after going idle", $time);
            end
        join_any
        disable fork;

        $display("--------------------------------------------------");
        // The runner greps for the exact string "ALL TESTS PASSED" and treats
        // its absence as a failure, so a bench that only prints its verdict
        // always counts as failing. $fatal on any error; print the pass string
        // only when the run was genuinely clean.
        if (errors != 0)
            $fatal(1, "FAIL: %0d errors found across %0d checks", errors, checks);
        if (checks == 0)
            $fatal(1, "FAIL: no checks ran -- the stimulus never reached the checkers");

        $display("PASS: %0d checks run, 0 errors", checks);
        $display("--------------------------------------------------");
        $display("ALL TESTS PASSED: top_level_tb");
        $finish;
    end

    // Safety timeout
    initial begin
        #(CLK_PERIOD * TICK_CYCLES_SIM * 60);
        $display("FAIL_TIMEOUT: simulation did not finish in time");
        $finish;
    end

endmodule