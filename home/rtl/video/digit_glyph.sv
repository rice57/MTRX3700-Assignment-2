`timescale 1ns/1ps
/*
 *  digit_glyph.sv -- is this pixel part of a 7-segment digit drawn on the screen?
 *
 *  The digit is a WD x HD box of seven bars, each T pixels thick, laid out like a HEX display:
 *
 *        aaaa          a: rows 0 .. T-1                    (top)
 *       f    b         g: rows (HD-T)/2 .. (HD-T)/2 + T-1   (middle)
 *       f    b         d: rows HD-T .. HD-1                (bottom)
 *        gggg          f, e: columns 0 .. T-1, upper / lower half
 *       e    c         b, c: columns WD-T .. WD-1, upper / lower half
 *       e    c
 *        dddd
 *
 *  Which bars are lit comes straight from A1's seven_seg (active low, {g,f,e,d,c,b,a}), so the
 *  on-screen digits use exactly the same segment table as the HEX displays did.
 *
 *  dx, dy: the pixel's position relative to the digit's top-left corner (may be negative or past
 *  the box: then the pixel is not part of the digit). Purely combinational.
 */
module digit_glyph #(
    parameter int WD = 24,                   // width, pixels
    parameter int HD = 44,                   // height, pixels
    parameter int T  = 4                     // bar thickness, pixels
) (
    input  logic signed [11:0] dx,
    input  logic signed [11:0] dy,
    input  logic [6:0]         seg_n,        // from seven_seg: 0 = segment lit
    output logic               on
);
    // every limit as a signed 12-bit constant, so each comparison is signed
    localparam logic signed [11:0] S_WD  = 12'(WD),        S_HD  = 12'(HD),     S_T  = 12'(T);
    localparam logic signed [11:0] S_GY0 = 12'((HD - T) / 2), S_GY1 = 12'((HD - T) / 2 + T);
    localparam logic signed [11:0] S_BOT = 12'(HD - T),    S_RGT = 12'(WD - T), S_MID = 12'(HD / 2);
    logic in_box, top, mid, bot, left, right, upper;
    assign in_box = (dx >= 12'sd0) && (dx < S_WD) && (dy >= 12'sd0) && (dy < S_HD);
    assign top    = dy < S_T;
    assign mid    = (dy >= S_GY0) && (dy < S_GY1);
    assign bot    = dy >= S_BOT;
    assign left   = dx < S_T;
    assign right  = dx >= S_RGT;
    assign upper  = dy < S_MID;

    assign on = in_box && (
        (!seg_n[0] && top)              ||   // a
        (!seg_n[1] && right && upper)   ||   // b
        (!seg_n[2] && right && !upper)  ||   // c
        (!seg_n[3] && bot)              ||   // d
        (!seg_n[4] && left && !upper)   ||   // e
        (!seg_n[5] && left && upper)    ||   // f
        (!seg_n[6] && mid));                 // g
endmodule
