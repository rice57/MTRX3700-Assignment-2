`timescale 1ns/1ps
/*
 *  lane_extract.sv -- turn the list of key boundaries into the four game lanes (R-V1).
 *
 *  peak_pick lists the boundaries left to right. Lane l is the white key between boundary
 *  K0+l and boundary K0+l+1:
 *
 *      lane_x0[l] = pos[K0 + l]        lane_x1[l] = pos[K0 + l + 1]        (l = 0..NL-1)
 *
 *  so the lanes are "the four consecutive white keys starting at boundary K0" -- a choice of
 *  WHICH key, stated by the group and fixed for all pictures, never a pixel coordinate. Every
 *  position comes from the picture, so the same setting works for any piano image.
 *
 *  `valid` is 1 only when the list is long enough (count >= K0 + NL + 1) and every lane has a
 *  positive width; otherwise the lane values are stale and must not be used by the game.
 *
 *  Purely combinational: the caller registers the outputs when it publishes a result.
 */
module lane_extract #(
    parameter int W    = 320,
    parameter int NMAX = 32,     // length of the boundary list
    parameter int NL   = 4,      // lanes
    parameter int K0   = 1       // the boundary where lane 0 starts
) (
    input  logic [$clog2(NMAX):0]       count,       // boundaries found
    input  logic [NMAX*$clog2(W)-1:0]   edge_list,   // packed positions, entry 0 in the low bits
    output logic                        valid,
    output logic [NL*$clog2(W)-1:0]     lane_x0,     // packed, lane 0 in the low bits
    output logic [NL*$clog2(W)-1:0]     lane_x1
);
    localparam int XW = $clog2(W);       // requires K0 + NL < NMAX

    always_comb begin
        logic [XW-1:0] a, b;
        valid = (int'(count) >= K0 + NL + 1);
        for (int l = 0; l < NL; l++) begin
            a = edge_list[(K0 + l) * XW +: XW];
            b = edge_list[(K0 + l + 1) * XW +: XW];
            lane_x0[l * XW +: XW] = a;
            lane_x1[l * XW +: XW] = b;
            if (b <= a) valid = 1'b0;              // a lane must have a positive width
        end
    end
endmodule
