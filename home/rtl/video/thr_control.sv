`timescale 1ns/1ps
/*
 *  thr_control.sv -- the two hysteresis thresholds, adjustable from the board (R-V3).
 *
 *      SW0   which threshold the keys adjust: 0 = thr_lo (keeps a run going), 1 = thr_hi (accepts it)
 *      KEY2  raise it by STEP        KEY1  lower it by STEP        KEY3  both back to the defaults
 *
 *  Thresholds are fractions of the tallest column of the normalised profile: 0..255 stands for 0..1,
 *  and STEP = 4 is about 1.6 %. Values saturate at 0 and 255, and thr_lo can never pass thr_hi
 *  (raising thr_lo stops at thr_hi; lowering thr_hi stops at thr_lo). Reset gives the defaults
 *  DEF_LO = 24 (0.09) and DEF_HI = 104 (0.41), chosen with scripts/key_reference.py so that one
 *  setting reads both supplied pictures with both detectors.
 *
 *  The keys are asynchronous and bounce: each goes through debounce.sv (A1), which synchronises it
 *  with two flip-flops, waits DEBOUNCE clocks of a steady level (50 us at 50 MHz), and gives one pulse
 *  per press however long the key is held. SW0 goes through a 2-flop synchroniser. Everything here
 *  runs in the analysis clock, where key_finder uses the thresholds; the display gets them with each
 *  result through cdc_latch, so view 2 always draws the thresholds that produced the boundaries it shows.
 */
module thr_control #(
    parameter int NW       = 8,
    parameter int DEF_LO   = 24,
    parameter int DEF_HI   = 104,
    parameter int STEP     = 4,
    parameter int DEBOUNCE = 2500       // clocks of steady level (debounce.sv counts with 12 bits)
) (
    input  logic          clk,
    input  logic          reset,
    input  logic [2:0]    key_n,        // {KEY3, KEY2, KEY1} straight from the pins, active low
    input  logic          sw_sel,       // SW0 straight from the pin
    output logic [NW-1:0] thr_lo,
    output logic [NW-1:0] thr_hi
);
    localparam int TOP = (1 << NW) - 1;

    logic p_down, p_up, p_def;          // one clock per press
    debounce #(.DELAY_COUNTS(DEBOUNCE)) u_key1 (.clk, .rst(reset), .button(~key_n[0]), .button_pressed(), .button_edge_press(p_down));
    debounce #(.DELAY_COUNTS(DEBOUNCE)) u_key2 (.clk, .rst(reset), .button(~key_n[1]), .button_pressed(), .button_edge_press(p_up));
    debounce #(.DELAY_COUNTS(DEBOUNCE)) u_key3 (.clk, .rst(reset), .button(~key_n[2]), .button_pressed(), .button_edge_press(p_def));
    logic sel_hi;
    synchroniser u_sync_sw0 (.clk, .x(sw_sel), .y(sel_hi));

    function automatic logic [NW-1:0] step_up(input logic [NW-1:0] v, input logic [NW-1:0] limit);
        return (int'(v) + STEP > int'(limit)) ? limit : NW'(int'(v) + STEP);
    endfunction
    function automatic logic [NW-1:0] step_down(input logic [NW-1:0] v, input logic [NW-1:0] limit);
        return (int'(v) - STEP < int'(limit)) ? limit : NW'(int'(v) - STEP);
    endfunction

    always_ff @(posedge clk) begin
        if (reset || p_def) begin
            thr_lo <= NW'(DEF_LO);
            thr_hi <= NW'(DEF_HI);
        end else if (p_up) begin
            if (sel_hi) thr_hi <= step_up(thr_hi, NW'(TOP));
            else        thr_lo <= step_up(thr_lo, thr_hi);          // never above thr_hi
        end else if (p_down) begin
            if (sel_hi) thr_hi <= step_down(thr_hi, thr_lo);        // never below thr_lo
            else        thr_lo <= step_down(thr_lo, NW'(0));
        end
    end
endmodule
