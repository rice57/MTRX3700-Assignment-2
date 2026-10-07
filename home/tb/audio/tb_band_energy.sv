`timescale 1ns/1ns
// Self-checking bench for band_energy.sv. Reads the same mel_map.svh as the module, so it tests whichever
// table you generated (24 Mel, rectangular Mel, 8 equal bands). See run_band_energy.sh.
// The reference sums the bins in natural order k = 0..511; the DUT sees them bit-reversed in time.
module tb_band_energy;
  localparam int NSamples = 1024, W = 33, NBits = $clog2(NSamples);
  `include "mel_map.svh"
  localparam int NBands = MEL_NBANDS;
  localparam int BAND_W   = W + MEL_ACC_EXTRA;
  localparam int GAP    = 10;

  logic clk = 0, reset;
  logic [W-1:0] mag;
  logic mag_valid, band_valid;
  logic [NBands-1:0][BAND_W-1:0] band_sum;

  band_energy #(.NSamples(NSamples), .W(W), .NBands(NBands), .BAND_W(BAND_W)) dut (.*);

  always #10 clk = ~clk;

  typedef logic [NBands-1:0][63:0] sums_t;
  sums_t        exp_q [$];
  logic [W-1:0] frame_data [NSamples];            // in the order the FFT delivers them
  int frames_pushed = 0, frames_checked = 0;

  function automatic logic [NBits-1:0] bitrev(input logic [NBits-1:0] x);
    logic [NBits-1:0] r;
    for (int j = 0; j < NBits; j++) r[j] = x[NBits-1-j];
    return r;
  endfunction

  task automatic push_expected();
    logic [W-1:0] spec [512];
    sums_t        e;
    logic [MEL_ENTRY_W-1:0] entry;
    logic [63:0]  rise, fall;
    int           seg;
    logic [NBits-1:0] kk;
    e = '0;
    for (int i = 0; i < NSamples; i++) begin
      kk = bitrev(NBits'(i));
      if (!kk[NBits-1]) spec[kk[NBits-2:0]] = frame_data[i];
    end
    for (int k = 0; k < 512; k++) begin               // natural order
      entry = MEL_ROM[k];
      if (entry[MEL_ENTRY_W-1]) begin
        seg  = int'(entry[MEL_WBITS +: MEL_SEG_W]);
        rise = (64'(spec[k]) * 64'(entry[MEL_WBITS-1:0])) >> MEL_WBITS;
        fall = 64'(spec[k]) - rise;
        if (seg < NBands) e[seg]   += rise;
        if (seg > 0)      e[seg-1] += fall;
      end
    end
    exp_q.push_back(e);
    frames_pushed++;
  endtask

  // ---------------- stimulus ----------------
  function automatic logic [W-1:0] rnd();
    logic [63:0] r; r = {$urandom(), $urandom()};
    return r[W-1:0];
  endfunction
  task automatic fill_random();     for (int i = 0; i < NSamples; i++) frame_data[i] = rnd(); endtask
  task automatic fill_max();        for (int i = 0; i < NSamples; i++) frame_data[i] = '1; endtask
  task automatic fill_one_bin(input int k0, input logic [W-1:0] v);
    for (int i = 0; i < NSamples; i++) frame_data[i] = (int'(bitrev(NBits'(i))) == k0) ? v : '0;
  endtask
  task automatic fill_mirror_only();
    logic [NBits-1:0] kk;
    for (int i = 0; i < NSamples; i++) begin
      kk = bitrev(NBits'(i));
      frame_data[i] = kk[NBits-1] ? rnd() : '0;
    end
  endtask
  task automatic drive_values(input int n);
    mag_valid = 1;
    for (int i = 0; i < n; i++) begin mag = frame_data[i]; @(negedge clk); end
  endtask
  task automatic idle(input int cycles); mag_valid = 0; mag = 0; repeat (cycles) @(negedge clk); endtask
  task automatic frame();  push_expected(); drive_values(NSamples); idle(GAP); endtask

  // ---------------- monitor ----------------
  always @(posedge clk) begin
    sums_t e; bit bad;
    if (!reset && band_valid) begin
      if (exp_q.size() == 0) $fatal(1, "band_valid pulsed but no frame was expected (t=%0t)", $time);
      e = exp_q.pop_front(); bad = 0;
      for (int b = 0; b < NBands; b++)
        if (64'(band_sum[b]) !== e[b]) begin
          $display("ERROR frame %0d band %0d: expected %0d, got %0d", frames_checked, b, e[b], band_sum[b]);
          bad = 1;
        end
      if (bad) $fatal(1, "band_energy mismatch in frame %0d", frames_checked);
      frames_checked++;
    end
  end

  // ---------------- tests ----------------
  initial begin
    reset = 1; mag = 0; mag_valid = 0;
    repeat (3) @(negedge clk); reset = 0; @(negedge clk);

    $display("T1: five random frames back to back");
    repeat (5) begin fill_random(); push_expected(); drive_values(NSamples); end
    idle(GAP);

    $display("T2: frames separated by idle gaps");
    repeat (3) begin fill_random(); push_expected(); drive_values(NSamples); idle(50); end

    $display("T3: one non-zero bin at a time, every bin 0..511 (random value, so rounding is exercised)");
    for (int k = 0; k < 512; k++) begin fill_one_bin(k, rnd()); frame(); end

    $display("T4: energy only in the mirror half (must be ignored)");
    fill_mirror_only(); frame();

    $display("T5: every value at maximum (overflow check)");
    fill_max(); frame();

    $display("T6: mag_valid drops mid-frame; next frame must be unaffected");
    fill_random(); drive_values(500); idle(GAP);
    fill_random(); frame();

    $display("T7: reset mid-frame");
    fill_random(); drive_values(300);
    mag_valid = 0; reset = 1; repeat (2) @(negedge clk); reset = 0; @(negedge clk);
    fill_random(); frame();

    if (frames_checked != frames_pushed || exp_q.size() != 0)
      $fatal(1, "only %0d of %0d expected frames were seen", frames_checked, frames_pushed);
    $display("ALL TESTS PASSED: band_energy NBands=%0d (%0d frames checked)", NBands, frames_checked);
    $finish;
  end

  initial begin #200_000_000; $fatal(1, "timeout"); end
endmodule