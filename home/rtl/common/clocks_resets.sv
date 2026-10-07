`timescale 1ns/1ps
/*
 *  clocks_resets.sv -- Step 1 of the video side: every clock, reset and switch the rest of the
 *  design needs, in the clock domain where it is used.
 *
 *      clk_a     = CLOCK_50, the analysis clock (passed straight through)
 *      clk_p     = 25 MHz pixel clock from video_pll
 *      reset_a   = KEY0, synchronised to clk_a (active high)
 *      reset_p   = KEY0 or PLL not locked, synchronised to clk_p (active high)
 *      view_sel  = SW2-1, synchronised to clk_p
 *
 *  SW4-3 and SW5 are NOT synchronised here: video_side does that itself, so they go to it raw.
 *  The PLL's own reset is tied low; KEY0 resets the logic, not the clock, so the pixel clock keeps
 *  running while the button is held and the reset can release cleanly on its edges.
 */
module clocks_resets (
    input  logic       clock_50,             // CLOCK_50 pin
    input  logic       key0_n,               // KEY[0] pin, low while pressed
    input  logic [1:0] sw_view,              // SW[2:1] pins, raw
    output logic       clk_a,
    output logic       reset_a,
    output logic       clk_p,
    output logic       reset_p,
    output logic       pll_locked,
    output logic [1:0] view_sel              // SW2-1 in clk_p: 0 game, 1 edges, 2 profile, 3 masks
);
    assign clk_a = clock_50;

    video_pll u_video_pll (
        .refclk  (clock_50),
        .rst     (1'b0),
        .outclk_0(clk_p),
        .locked  (pll_locked)
    );

    reset_sync u_reset_a (.clk(clk_a), .arst_n(key0_n),              .reset(reset_a));
    reset_sync u_reset_p (.clk(clk_p), .arst_n(key0_n & pll_locked), .reset(reset_p));

    sync_bits #(.WIDTH(2)) u_sync_view (.clk(clk_p), .d(sw_view), .q(view_sel));
endmodule
