// ============================================================================
// note_scheduler_tb
//
// Self-checking testbench for note_scheduler. A small reference model runs
// alongside the DUT (same intended behavior, written independently) and an
// automatic checker compares DUT outputs against it every cycle. This catches
// typos / off-by-ones / missing branches that eyeballing a waveform would miss.
// ============================================================================

`timescale 1ns/1ps

module note_scheduler_tb;

  localparam int NUM_LANES  = 4;
  localparam int CLK_PERIOD = 10;

  logic                 clk;
  logic                 rst;
  logic [NUM_LANES-1:0] lane_busy;      // 0 = idle/ready, 1 = busy
  logic [3:0]           random_number;
  logic [NUM_LANES-1:0] spawn_enable;
  logic [3:0]           spawn_value;

  int errors = 0;
  int checks = 0;

  // --------------------------------------------------------------------
  // DUT
  // --------------------------------------------------------------------
  note_scheduler #(
    .NUM_LANES (NUM_LANES)
  ) dut (
    .clk           (clk),
    .rst           (rst),
    .lane_busy     (lane_busy),
    // The module's port is `random_value`; `random_number` is this bench's
    // local signal name. These disagreed, which made the bench fail to
    // elaborate at all (PINNOTFOUND).
    .random_value  (random_number),
    .spawn_enable  (spawn_enable),
    .spawn_value   (spawn_value)
  );

  // --------------------------------------------------------------------
  // Clock: free-running, toggles every half period, forever
  // --------------------------------------------------------------------
  initial clk = 0;
  always #(CLK_PERIOD/2) clk = ~clk;

  // --------------------------------------------------------------------
  // Reference model -- mirrors the DUT's intended behavior independently.
  // Lowest-index-idle-lane wins; registered one cycle later, same as DUT.
  // --------------------------------------------------------------------
  logic [NUM_LANES-1:0] exp_onehot;
  logic [NUM_LANES-1:0] exp_grant_q;
  logic [3:0]            exp_countdown_q;

  // A lane that was granted on the previous cycle is skipped: lane_busy is a
  // registered view, so a just-granted lane still reads idle and would
  // otherwise be granted twice. The arbiter moves on to the next idle lane
  // rather than idling, which is why the mask is inside the priority scan and
  // not applied to the result.
  always_comb begin
    exp_onehot = '0;
    for (int i = 0; i < NUM_LANES; i++) begin
      if (!lane_busy[i] && !exp_grant_q[i] && exp_onehot == '0)
        exp_onehot[i] = 1'b1;
    end
  end

  always_ff @(posedge clk or posedge rst) begin
    if (rst) begin
      exp_grant_q     <= '0;
      exp_countdown_q <= '0;
    end else if (lane_busy != '1) begin
      exp_grant_q     <= exp_onehot;
      exp_countdown_q <= random_number;
    end else begin
      exp_grant_q     <= '0;
      exp_countdown_q <= '0;
    end
  end

  // --------------------------------------------------------------------
  // Checker -- runs every cycle once out of reset, compares DUT vs model
  // --------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (!rst) begin
      checks++;

      if (spawn_enable !== exp_grant_q) begin
        $error("[%0t] spawn_enable mismatch: dut=%b exp=%b", $time, spawn_enable, exp_grant_q);
        errors++;
      end

      if (spawn_value !== exp_countdown_q) begin
        $error("[%0t] spawn_value mismatch: dut=%b exp=%b", $time, spawn_value, exp_countdown_q);
        errors++;
      end

      // structural sanity check: grant must never have more than 1 bit set
      if ($countones(spawn_enable) > 1) begin
        $error("[%0t] spawn_enable is not one-hot: %b", $time, spawn_enable);
        errors++;
      end
    end
  end

  // --------------------------------------------------------------------
  // Stimulus
  // --------------------------------------------------------------------
  initial begin
    rst           = 1;
    lane_busy     = '1;   // all busy / not ready until stimulus says otherwise
    random_number = 4'h0;

    repeat (3) @(negedge clk);
    rst = 0;

    // Test 1: no lanes ready -> grant/countdown should stay 0
    lane_busy     = 4'b1111;   // all busy, none idle
    random_number = 4'hA;
    repeat (3) @(negedge clk);

    // Test 2: single lane ready (lane 2)
    lane_busy     = 4'b1011;   // only bit 2 idle (0)
    random_number = 4'h5;
    @(negedge clk);
    lane_busy = 4'b1111;
    repeat (2) @(negedge clk);

    // Test 3: two lanes ready at once -> lowest index (lane 1) should win
    lane_busy     = 4'b0101;   // lanes 1 and 3 idle (0)
    random_number = 4'hC;
    @(negedge clk);
    lane_busy = 4'b1111;
    repeat (2) @(negedge clk);

    // Test 4: all lanes ready, random_number changes every cycle
    lane_busy = 4'b0000;
    for (int i = 0; i < 6; i++) begin
      random_number = i[3:0];
      @(negedge clk);
    end
    lane_busy = 4'b1111;
    repeat (2) @(negedge clk);

    // Test 5: randomized stimulus -- widest coverage, relies on the
    // reference model rather than hand-picked expected values
    for (int i = 0; i < 50; i++) begin
      lane_busy     = $urandom_range(0, (1 << NUM_LANES) - 1);
      random_number = $urandom_range(0, 15);
      @(negedge clk);
    end

    repeat (3) @(negedge clk);

    // A bench that only prints its result cannot fail the runner, which greps
    // for the exact string below and treats its absence as a failure. $fatal
    // on error, and print the pass string only when nothing went wrong.
    if (errors != 0)
      $fatal(1, "FAIL: %0d error(s) out of %0d checks", errors, checks);

    if (checks == 0)
      $fatal(1, "FAIL: the checker never ran -- no checks were performed");

    $display("PASS: %0d checks, 0 errors", checks);
    $display("ALL TESTS PASSED: note_scheduler_tb");
    $finish;
  end

  // Waveform dump for viewing in gtkwave / your simulator's viewer
  initial begin
    $dumpfile("note_scheduler_tb.vcd");
    $dumpvars(0, note_scheduler_tb);
  end

endmodule