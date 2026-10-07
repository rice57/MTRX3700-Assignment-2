`timescale 1ns/1ps
/*
 *  game_test_io.sv -- Step 5 board test: play the game with buttons instead of a voice.
 *
 *    SW9-8  the vowel to "sing": 0 ee, 1 ah, 2 oo, 3 aw (lane 0..3)
 *    KEY1   press = sing it: one vowel_valid pulse per press, as the classifier would give
 *
 *  Both are synchronised into the pixel clock (2 flops); the press is the falling edge of the
 *  synchronised KEY1 (DE1-SoC push buttons are debounced on the board). The vowel switches are held
 *  still while the button is pressed, so the 2-bit value is stable when the pulse samples it.
 *  Step 7 replaces this module with the real crossing from the audio clock.
 */
module game_test_io (
    input  logic       clk,                  // pixel clock
    input  logic       reset,
    input  logic [1:0] sw_vowel,             // SW9-8, raw
    input  logic       key_sing_n,           // KEY1, raw, low while pressed
    output logic [1:0] vowel,
    output logic       vowel_valid           // one clock per press
);
    logic [1:0] sw_s;
    logic       key_s, key_q;
    sync_bits #(.WIDTH(2)) u_sw  (.clk, .d(sw_vowel), .q(sw_s));
    sync_bits              u_key (.clk, .d(key_sing_n), .q(key_s));

    always_ff @(posedge clk)
        if (reset) key_q <= 1'b1;
        else       key_q <= key_s;

    assign vowel       = sw_s;
    assign vowel_valid = !reset && key_q && !key_s;     // 1 -> 0: the button went down
endmodule
