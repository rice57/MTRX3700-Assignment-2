`timescale 1ns/1ps
/*
 *  step1_top.sv -- bring-up top level for Step 1 (clocks, resets, view switch) on the DE1-SoC.
 *
 *  Port names match the standard DE1-SoC pin names, so the pin assignments in the Lesson 3 .qsf
 *  apply unchanged. Set this module as the top-level entity just for the bring-up test; the real
 *  top level reuses clocks_resets exactly as it is instantiated here.
 *
 *  What the LEDs show:
 *    LEDR0  blinks at 1 Hz, counting CLOCK_50       (count to 25,000,000 per half period)
 *    LEDR1  blinks at 1 Hz, counting the pixel clock (count to 12,500,000 per half period)
 *           -> LEDR0 and LEDR1 blink together only if the pixel clock really is 25 MHz
 *    LEDR3-2 the synchronised view select, SW2-1
 *    LEDR8  reset_p, LEDR7 reset_a  (lit while KEY0 is held)
 *    LEDR9  PLL locked
 *  Holding KEY0 stops both blinkers; releasing it restarts them in step.
 */
module step1_top #(
    parameter int HALF_A = 25_000_000,       // CLOCK_50 cycles per half second
    parameter int HALF_P = 12_500_000        // pixel-clock cycles per half second
) (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    input  logic [9:0] SW,
    output logic [9:0] LEDR
);
    logic clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;

    clocks_resets u_clocks (
        .clock_50(CLOCK_50), .key0_n(KEY[0]), .sw_view(SW[2:1]),
        .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    // one blinker per clock domain, each reset by its own synchronised reset
    logic [$clog2(HALF_A)-1:0] cnt_a;
    logic [$clog2(HALF_P)-1:0] cnt_p;
    logic                      blink_a, blink_p;
    localparam logic [$clog2(HALF_A)-1:0] LAST_A = ($clog2(HALF_A))'(HALF_A - 1);   // last count before toggling
    localparam logic [$clog2(HALF_P)-1:0] LAST_P = ($clog2(HALF_P))'(HALF_P - 1);

    always_ff @(posedge clk_a)
        if (reset_a)                       begin cnt_a <= '0; blink_a <= 1'b0;     end
        else if (cnt_a == LAST_A) begin cnt_a <= '0; blink_a <= ~blink_a; end
        else                                    cnt_a <= cnt_a + 1'b1;

    always_ff @(posedge clk_p)
        if (reset_p)                       begin cnt_p <= '0; blink_p <= 1'b0;     end
        else if (cnt_p == LAST_P) begin cnt_p <= '0; blink_p <= ~blink_p; end
        else                                    cnt_p <= cnt_p + 1'b1;

    assign LEDR = {pll_locked, reset_p, reset_a, 3'b000, view_sel, blink_p, blink_a};

    // KEY3-1 and SW0, SW3-9 are not used in this bring-up
    logic unused;
    assign unused = ^{KEY[3:1], SW[9:3], SW[0]};
endmodule
