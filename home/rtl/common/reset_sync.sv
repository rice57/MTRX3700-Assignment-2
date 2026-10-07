`timescale 1ns/1ps
/*
 *  reset_sync.sv -- turn an active-low push button into an active-high reset for one clock.
 *
 *  Starts in reset at power-up (configuration). Asserts at once (asynchronously) when arst_n goes low, so a reset is never missed even if the
 *  clock is stopped. Releases synchronously: after arst_n returns high, reset stays high for
 *  STAGES more rising edges of clk, then falls on a clock edge. Releasing on an edge matters because
 *  every flip-flop the reset feeds must see it fall in the same clock cycle; a release that lands
 *  near an edge could let half the design start one cycle before the other half.
 *
 *  One instance per clock domain: reset_a for CLOCK_50, reset_p for the 25 MHz pixel clock.
 *  arst_n = KEY[0] for reset_a; arst_n = KEY[0] & pll_locked for reset_p.
 */
module reset_sync #(
    parameter int STAGES = 2                 // edges of clk between release and reset falling
) (
    input  logic clk,
    input  logic arst_n,                     // asynchronous, active low (KEY0 is low when pressed)
    output logic reset                       // synchronous release, active high
);
    // Power-up value all ones: the FPGA loads it at configuration, so the design starts in reset
    // even if KEY0 is never pressed, then releases cleanly once the clock runs.
    logic [STAGES-1:0] chain = '1;

    always_ff @(posedge clk or negedge arst_n)
        if (!arst_n) chain <= '1;                          // assert immediately
        else         chain <= {chain[STAGES-2:0], 1'b0};   // shift zeros in, one per edge

    assign reset = chain[STAGES-1];
endmodule
