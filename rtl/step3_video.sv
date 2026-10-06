`timescale 1ns/1ps
/*
 *  step3_video.sv -- Step 3: the partner's video_side driven by video_out, through the view mux.
 *  Everything except the VGA sink, so it can be simulated.
 *
 *  Compared with Step 2:
 *    - the pictures now come from video_side's picture_roms (port B), selected by SW4-3 inside it;
 *      step2's own picture_rom copies and the alignment overlay are gone
 *    - video_out's vblank goes to video_side, so cdc_latch can bring the lanes across
 *    - views 1 and 2 are the partner's edge map and profile; the view mux picks with SW2-1
 *    - view 0 is still the plain picture and view 3 is black: the renderer (Step 4, masks;
 *      Step 6, lit keys and score) fills those in later
 *
 *  Outputs for the board LEDs: results_valid, lanes_valid, edge_count and a stretched copy of
 *  results_updated (one pulse per frame at most, so a 1-clock pulse would be invisible).
 */
module step3_video #(
    parameter int H_RES = 640,
    parameter int V_RES = 480,
    parameter int W     = 320,
    parameter int H     = 240,
    parameter int NMAX  = 32,
    parameter int NL    = 4
) (
    input  logic        clk_a,               // CLOCK_50
    input  logic        reset_a,
    input  logic        clk_p,               // 25 MHz pixel clock
    input  logic        reset_p,
    input  logic [1:0]  sw_img,              // SW4-3, raw (video_side synchronises)
    input  logic        sw_sobel,            // SW5, raw (video_side synchronises)
    input  logic [1:0]  view_sel,            // SW2-1, synchronised to clk_p
    // Avalon-ST to the VGA sink
    output logic [29:0] data,
    output logic        sop,
    output logic        eop,
    output logic        valid,
    input  logic        ready,
    // results, for the LEDs (all clk_p)
    output logic                     results_valid,
    output logic                     lanes_valid,
    output logic [$clog2(NMAX):0]    edge_count,
    output logic                     updated_seen   // stretched results_updated: ~0.5 s per pulse
);
    localparam int XW = $clog2(H_RES), YW = $clog2(V_RES), AW = $clog2(W * H), PXW = $clog2(W);

    // ---- the raster ----
    logic [XW-1:0] x, x_next;
    logic [YW-1:0] y, y_next;
    logic          advance, vblank;
    logic [AW-1:0] addr_b;
    video_out #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H)) u_video_out (
        .clk(clk_p), .reset(reset_p), .ready, .valid, .sop, .eop,
        .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b);

    // ---- the partner's side ----
    logic [7:0]          grey;
    logic                results_updated;
    logic [NL*PXW-1:0]   lane_x0, lane_x1;
    logic [NMAX*PXW-1:0] edge_list;
    logic [23:0]         rgb_edges, rgb_profile;
    video_side #(.W(W), .H(H), .H_RES(H_RES), .V_RES(V_RES), .NMAX(NMAX), .NL(NL)) u_video_side (
        .clk_a, .reset_a, .clk_p, .reset_p,
        .sw_img, .sw_sobel,
        .thr(20'd14304), .min_gap(PXW'(12)),
        .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b,
        .grey, .results_valid, .results_updated, .lanes_valid, .lane_x0, .lane_x1,
        .edge_count, .edge_list, .rgb_edges, .rgb_profile);

    // ---- views 0 and 3 until the renderer exists ----
    logic [23:0] rgb_game, rgb_masks;
    assign rgb_game  = {grey, grey, grey};
    assign rgb_masks = 24'h000000;

    view_mux u_view_mux (.view_sel, .rgb_game, .rgb_edges, .rgb_profile, .rgb_masks, .data);

    // ---- LED helper: hold each results_updated pulse for 2^23 clocks (~0.34 s) ----
    logic [22:0] stretch;
    always_ff @(posedge clk_p)
        if (reset_p)              stretch <= '0;
        else if (results_updated) stretch <= '1;
        else if (stretch != '0)   stretch <= stretch - 1'b1;
    assign updated_seen = (stretch != '0);

    logic unused_step3;                      // used by the renderer in Step 4
    assign unused_step3 = ^{lane_x0, lane_x1, edge_list};
endmodule
