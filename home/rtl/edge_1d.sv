`timescale 1ns/1ps
/*
 *  edge_1d.sv -- the 1-D edge detector (R-V0, SW5 = 0): the horizontal difference
 *
 *      out_val = 4 * |p(x, y) - p(x-1, y)|
 *
 *  along each row. Key gaps are vertical lines, so a left-to-right difference is what responds
 *  to them; a top-to-bottom difference would respond to the ends of the keys instead.
 *
 *  Same streaming interface as conv3x3/sobel (valid + pixel + x + y in, valid + value + x + y out),
 *  so SW5 can switch between the two detectors with a plain mux and nothing downstream changes.
 *
 *  Scaling: a step of height d gives |Gx| = 4d from the Sobel table (weights 1+2+1 on each side)
 *  but only d from a plain difference, so the difference is shifted left by SHIFT = 2. Both
 *  detectors then give the same profile height for the same edge and share one threshold.
 *  Width: 8-bit pixels -> |difference| is 0..255 -> x4 is 0..1020, which fits OW = 12 bits.
 *
 *  Delay: one clock. There is no spatial delay: out_x/out_y are the coordinates of p(x, y), the
 *  right-hand pixel of the pair, so an edge between columns x-1 and x is reported at column x.
 *  Column 0 has no left neighbour and is never output.
 */
module edge_1d #(
    parameter int W     = 320,
    parameter int H     = 240,
    parameter int DW    = 8,      // pixel width
    parameter int OW    = 12,     // output width (unsigned)
    parameter int SHIFT = 2       // x4: match the Sobel |Gx| scale
) (
    input  logic                  clk,
    input  logic                  reset,
    input  logic                  in_valid,
    input  logic [DW-1:0]         in_pixel,
    input  logic [$clog2(W)-1:0]  in_x,
    input  logic [$clog2(H)-1:0]  in_y,
    output logic                  out_valid,
    output logic [OW-1:0]         out_val,
    output logic [$clog2(W)-1:0]  out_x,
    output logic [$clog2(H)-1:0]  out_y
);
    logic [DW-1:0] prev;          // the previous valid pixel: p(x-1, y) whenever in_x != 0
    logic [DW-1:0] diff;
    assign diff = (in_pixel >= prev) ? (in_pixel - prev) : (prev - in_pixel);

    always_ff @(posedge clk) begin
        if (in_valid) prev <= in_pixel;              // gaps in in_valid do not disturb the pairing
        out_valid <= in_valid && (in_x != '0) && !reset;
        out_val   <= OW'(diff) << SHIFT;
        out_x     <= in_x;
        out_y     <= in_y;
    end
endmodule
