// audio_level: loudness, noise floor, voice gate, dB readout and LED bar for one 48 kHz audio stream.
// One update per sample_valid (any clock; sample_valid high for one clock per sample).
//   s   += (|x|  - s ) >>> 8                         level, tau = 256 samples (5.3 ms)
//   nf  += (s - nf) >>> 11   if s < nf               floor falls fast  (43 ms)
//          (s - nf) >>> 19   else if voice_active    rises very slowly while someone sings (10.9 s)
//          (s - nf) >>> 15   otherwise               rises slowly in a quiet room (0.68 s)
//   voice_active = (s >> 2) > nf                     open when level is 4x (12 dB) above the floor
//   level_db = ((8*e + next 3 bits) * 3) >> 2        e = position of s's leading one; held 2^13 samples (171 ms)
module audio_level #(
  parameter int W   = 16,             // sample width
  parameter int FB  = 16,             // fraction bits on s and nf
  parameter int K_S = 8, K_DN = 11, K_UP = 15, HOLD_SH = 4,
  parameter int DB_SH = 13,           // display refresh every 2^DB_SH samples
  parameter logic [W-1:0] NF_RESET = 16'd4096
)(
  input  logic                clk, reset,
  input  logic signed [W-1:0] sample,
  input  logic                sample_valid,
  output logic                voice_active,
  output logic [6:0]          level_db,        // 0..99, for HEX1-0
  output logic                level_db_valid,  // one-clock pulse when level_db changes
  output logic [9:0]          led_bar          // LEDR9-0: one LED per 6 dB above 32 LSB
);
  localparam int SW = W + FB;                  // s and nf are unsigned SW-bit
  logic [SW-1:0] s, nf;
  logic [W-1:0]  ax;
  logic signed [SW:0] ds, dn;                  // one extra bit for the sign
  logic [DB_SH-1:0] cnt;

  // |x|, with -32768 saturated to 32767
  always_comb begin
    if (sample == {1'b1, {(W-1){1'b0}}}) ax = {1'b0, {(W-1){1'b1}}};
    else ax = sample[W-1] ? W'(-sample) : W'(sample);
  end

  logic [SW-1:0] s_next, nf_next;
  assign ds     = $signed({1'b0, ax, {FB{1'b0}}}) - $signed({1'b0, s});
  assign s_next = SW'($signed({1'b0, s}) + (ds >>> K_S));
  assign dn     = $signed({1'b0, s_next}) - $signed({1'b0, nf});     // floor chases the NEW level
  always_comb begin
    if (s_next < nf)       nf_next = SW'($signed({1'b0, nf}) + (dn >>> K_DN));
    else if (voice_active) nf_next = SW'($signed({1'b0, nf}) + (dn >>> (K_UP + HOLD_SH)));
    else                   nf_next = SW'($signed({1'b0, nf}) + (dn >>> K_UP));
  end

  // leading-one position of a level, the 3 bits after it, and the dB value
  function automatic logic [$clog2(SW)-1:0] lead1(input logic [SW-1:0] v);
    lead1 = '0;
    for (int i = 0; i < SW; i++) if (v[i]) lead1 = i[$clog2(SW)-1:0];
  endfunction
  function automatic logic [6:0] to_db(input logic [SW-1:0] v);
    logic [$clog2(SW)-1:0] p; logic [2:0] three; int d;
    p = lead1(v);
    three = 3'((v >> (p - 3)) & 7);              // p >= FB >= 3 whenever it is used
    d = (((int'(p) - FB) * 8 + int'(three)) * 3) >> 2;
    if (v < (SW'(1) << FB)) to_db = 7'd0;        // below 1 LSB: 0 dB
    else if (d > 99)        to_db = 7'd99;
    else                    to_db = 7'(d);
  endfunction

  always_ff @(posedge clk) begin
    level_db_valid <= 1'b0;
    if (reset) begin
      s <= '0; nf <= SW'(NF_RESET) << FB; voice_active <= 1'b0; cnt <= '0; level_db <= '0;
    end else if (sample_valid) begin
      s  <= s_next;
      nf <= nf_next;
      voice_active <= (s_next >> 2) > nf_next;     // used by the NEXT sample's floor update
      cnt <= cnt + 1'b1;
      if (cnt == '1) begin level_db <= to_db(s_next); level_db_valid <= 1'b1; end
    end
  end

  // LED bar: e = p - FB; e = 5 (32..63 LSB, a quiet room) lights none, each extra 6 dB lights one more
  always_comb begin
    int e; e = int'(lead1(s)) - FB;
    led_bar = '0;
    if (s >= (SW'(1) << FB))
      for (int i = 0; i < 10; i++) if (e >= 6 + i) led_bar[i] = 1'b1;
  end
endmodule
