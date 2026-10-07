`timescale 1ns/1ps
/*
 *  audio_to_game.sv -- turns the classifier's per-frame results into one "sung" event per note, in the game's
 *  clock. A drop-in replacement for game_test_io: same outputs (vowel, vowel_valid in the game clock).
 *
 *  Why: the classifier gives a result every 85 ms frame, and also while the gate is closed (then reject = 1).
 *  piano_tiles_game treats every vowel_valid as a button press, and under A1's rules a press while a lane is
 *  counting down forfeits the note and a press on an empty lane breaks the multiplier. So a held vowel must
 *  give exactly one press.
 *
 *  Rule (FFT clock): while the gate is open (voice_active), count the results that are not rejected. The
 *  CONFIRM-th one sends its result to the game; then nothing more until the gate has closed. Closing the gate
 *  re-arms and clears the count. The classifier forgets its vote while the gate is closed, so the result sent
 *  is a vote over this note's frames only.
 *  Latency from the start of a note: about (CONFIRM + 1) frames = 0.34 s at CONFIRM = 3, inside the game's
 *  857 ms hit window if the singer starts when the key turns red.
 *
 *  Crossing: {vowel} goes to the game clock through cdc_latch (request/acknowledge handshake); its
 *  dst_updated is a one-clock pulse in the game clock, which is vowel_valid. One event per note is far slower
 *  than the handshake, so none is ever dropped.
 */
module audio_to_game #(
    parameter int CONFIRM = 3                      // results that are not rejected before the note counts
) (
    // FFT clock: the classifier's outputs and the gate
    input  logic       clk_a,
    input  logic       reset_a,
    input  logic       voice_active,
    input  logic       result_valid,
    input  logic       reject,
    input  logic [1:0] result,
    // game clock
    input  logic       clk_g,
    input  logic       reset_g,
    output logic [1:0] vowel,
    output logic       vowel_valid
);
    logic                         armed;
    logic [$clog2(CONFIRM+1)-1:0] good;            // results that were not rejected, this note
    logic                         send;

    assign send = armed && voice_active && result_valid && !reject && (good == ($clog2(CONFIRM+1))'(CONFIRM - 1));

    always_ff @(posedge clk_a) begin
        if (reset_a || !voice_active) begin
            armed <= 1'b1;
            good  <= '0;
        end else if (armed && result_valid && !reject) begin
            if (send) armed <= 1'b0;
            else      good  <= good + 1'b1;
        end
    end

    cdc_latch #(.WIDTH(2)) u_cdc (
        .src_clk(clk_a), .src_valid(send), .src_data(result), .src_busy(),
        .dst_clk(clk_g), .dst_reset(reset_g), .update_ok(1'b1),
        .dst_data(vowel), .dst_updated(vowel_valid));
endmodule
