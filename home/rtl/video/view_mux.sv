`timescale 1ns/1ps
/*
 *  view_mux.sv -- SW2-1 picks which picture goes to the monitor, and widens it for the VGA sink.
 *
 *      view_sel 0  game view    (renderer: picture, lit keys, score)
 *      view_sel 1  edge map     (debug_views, partner)
 *      view_sel 2  profile      (debug_views, partner)
 *      view_sel 3  key masks    (renderer)
 *
 *  All four inputs belong to the current x, y (each source already allows for its own memory
 *  latency), so the mux is purely combinational and adds no delay: data stays aligned with
 *  sop / eop / valid from video_out.
 *
 *  The VGA Controller takes 30-bit colour (10 bits per channel). Each 8-bit channel is widened by
 *  repeating its top two bits, {c, c[7:6]}, so 8'hFF becomes 10'h3FF (full white) and 8'h00 stays 0.
 */
module view_mux (
    input  logic [1:0]  view_sel,            // synchronised SW2-1
    input  logic [23:0] rgb_game,            // {R, G, B}, 8 bits each
    input  logic [23:0] rgb_edges,
    input  logic [23:0] rgb_profile,
    input  logic [23:0] rgb_masks,
    output logic [29:0] data                 // {R, G, B}, 10 bits each, to the VGA sink
);
    logic [23:0] rgb;
    always_comb
        case (view_sel)
            2'd0:    rgb = rgb_game;
            2'd1:    rgb = rgb_edges;
            2'd2:    rgb = rgb_profile;
            default: rgb = rgb_masks;
        endcase

    logic [7:0] r, g, b;
    assign {r, g, b} = rgb;
    assign data = {r, r[7:6], g, g[7:6], b, b[7:6]};
endmodule
