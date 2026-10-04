`timescale 1ns/1ps
/*
 *  edge_1d.sv - 1-D edge detector -  horizontal difference
 *
 *      out_val = 4 * |p(x, y) - p(x-1, y)|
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
        if (in_valid) begin prev <= in_pixel; end   // gaps in in_valid do not disturb the pairing
        out_valid <= in_valid && (in_x != '0) && !reset;
        out_val   <= OW'(diff) << SHIFT;
        out_x     <= in_x;
        out_y     <= in_y;
    end
endmodule
