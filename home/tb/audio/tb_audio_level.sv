// Self-checking bench for audio_level: 0.6 s room noise, 1.5 s sung tone, 1.0 s room noise, at 48 kHz.
// An independent integer model (64-bit, >>> as floor) predicts s, nf and voice_active every sample.
`timescale 1ns/1ps
module tb_audio_level;
  localparam int FS = 48000, FB = 16;
  localparam int N_Q1 = 28800, N_TONE = 72000, N_Q2 = 48000, N = N_Q1 + N_TONE + N_Q2;
  logic clk = 0, reset = 1, sample_valid = 0;
  logic signed [15:0] sample = 0;
  logic voice_active, level_db_valid; logic [6:0] level_db; logic [9:0] led_bar;
  audio_level dut (.*);
  always #5 clk = ~clk;

  int n_db = 0;
  longint ms, mnf; bit mva; int mcnt;
  int open_at = -1, close_at = -1, opens_in_q1 = 0, opens_in_q2 = 0, closes_in_tone = 0;
  int unsigned lfsr = 32'hACE1_2345;

  function automatic int model_db(longint v);
    int p, three, d;
    if (v < (64'd1 << FB)) return 0;
    p = 0; for (int i = 0; i < 40; i++) if (v[i]) p = i;
    three = int'((v >> (p - 3)) & 7);
    d = (((p - FB) * 8 + three) * 3) >> 2;
    return d > 99 ? 99 : d;
  endfunction

  task automatic check(bit c, string what);
    if (!c) $fatal(1, "FAIL: %s", what);           // stop on the first mismatch
  endtask

  initial begin
    real ph; int x, ax; longint d;
    ms = 0; mnf = longint'(4096) << FB; mva = 0; mcnt = 0; ph = 0;
    repeat (4) @(posedge clk); @(negedge clk); reset = 0;
    for (int n = 0; n < N; n++) begin
      // stimulus: uniform noise in [-100, 100], plus a 220 Hz tone with 3 harmonics peaking near 9000
      lfsr = lfsr * 1103515245 + 12345;
      x = int'((lfsr >> 16) % 201) - 100;
      if (n >= N_Q1 && n < N_Q1 + N_TONE) begin
        ph = 2.0 * 3.14159265358979 * 220.0 * real'(n) / FS;
        x += int'(5000.0 * $sin(ph) + 2500.0 * $sin(2.0 * ph + 1.0) + 1500.0 * $sin(3.0 * ph + 2.0));
      end
      if (n == 1000) x = -32768;                               // saturating |x| corner
      @(negedge clk); sample = 16'(x); sample_valid = 1;
      @(posedge clk);
      // model, same order as the Python recipe
      ax = (x == -32768) ? 32767 : (x < 0 ? -x : x);
      ms  = ms + (((longint'(ax) << FB) - ms) >>> 8);
      d   = ms - mnf;
      if (ms < mnf)  mnf = mnf + (d >>> 11);
      else if (mva)  mnf = mnf + (d >>> 19);
      else           mnf = mnf + (d >>> 15);
      mva = (ms >>> 2) > mnf;
      mcnt++;
      @(negedge clk); sample_valid = 0;
      check(longint'(dut.s) == ms,  $sformatf("s  at n=%0d: dut %0d model %0d", n, dut.s, ms));
      check(longint'(dut.nf) == mnf, $sformatf("nf at n=%0d: dut %0d model %0d", n, dut.nf, mnf));
      check(voice_active == mva,     $sformatf("voice_active at n=%0d", n));
      if (mcnt % 8192 == 0) begin
        real exact; n_db++;
        check(level_db_valid == 1, "level_db_valid pulse");
        check(int'(level_db) == model_db(ms), $sformatf("level_db at n=%0d: dut %0d model %0d", n, level_db, model_db(ms)));
        exact = 20.0 * $log10(real'(ms) / real'(longint'(1) << FB));
        if (exact > 1.0 && exact < 98.0)
          check(exact - real'(level_db) >= -0.01 && exact - real'(level_db) <= 2.3,
                $sformatf("level_db %0d vs exact %f", level_db, exact));
      end else check(level_db_valid == 0, "level_db_valid only every 2^13 samples");
      begin int e; e = -1; for (int i = 0; i < 40; i++) if (ms[i]) e = i - FB;
        for (int i = 0; i < 10; i++) check(led_bar[i] == (ms >= (64'd1 << FB) && e >= 6 + i), $sformatf("led_bar[%0d] at n=%0d", i, n)); end
      // behaviour
      if (n > 4800 && n < N_Q1 && voice_active) opens_in_q1++;
      if (n >= N_Q1 && open_at < 0 && voice_active) open_at = n - N_Q1;
      if (n >= N_Q1 + 960 && n < N_Q1 + N_TONE && !voice_active) closes_in_tone++;
      if (n >= N_Q1 + N_TONE && close_at < 0 && !voice_active) close_at = n - N_Q1 - N_TONE;
      if (n > N_Q1 + N_TONE + 4800 && voice_active) opens_in_q2++;
    end
    check(opens_in_q1 == 0,          $sformatf("gate opened in room noise (%0d samples)", opens_in_q1));
    check(open_at >= 0 && open_at < 960, $sformatf("gate opened %0d samples after the tone (want < 20 ms = 960)", open_at));
    check(closes_in_tone == 0,       $sformatf("gate dropped %0d samples during a 1.5 s tone", closes_in_tone));
    check(close_at >= 0 && close_at < 4800, $sformatf("gate closed %0d samples after the tone (want < 100 ms)", close_at));
    check(opens_in_q2 == 0,          "gate reopened in the room noise after the tone");
    check(n_db == N / 8192,          "number of dB updates");
    $display("opened %.1f ms after the tone, closed %.1f ms after it ended, %0d dB updates",
             open_at * 1000.0 / FS, close_at * 1000.0 / FS, n_db);
    $display("ALL TESTS PASSED: audio_level");
    $finish;
  end
endmodule
