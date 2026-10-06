`timescale 1ns/1ps
/*
 *  step3_top.sv -- board test for Step 3: video_out + the partner's video_side + the view mux.
 *
 *  Controls:   KEY0   reset (also re-runs key finding)
 *              SW2-1  view: 0 picture, 1 edge map, 2 column profile, 3 black (masks come in Step 4)
 *              SW4-3  picture: 0 piano1, 1 piano2, 2 photo (whatever images/photo.mif holds)
 *              SW5    edge detector: 0 1-D difference, 1 Sobel
 *  LEDs:       LEDR9    PLL locked
 *              LEDR8    results_valid: a result has crossed from the analysis clock since reset
 *              LEDR7    lanes_valid: four lanes found
 *              LEDR6    on while new results keep arriving (one per frame)
 *              LEDR5-0  edge_count, binary: number of key boundaries found
 *                       (expected from key_model.py: piano1 9 = 001001, piano2 8 = 001000)
 */
module step3_top (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    input  logic [9:0] SW,
    output logic [9:0] LEDR,
    output logic [7:0] VGA_R,
    output logic [7:0] VGA_G,
    output logic [7:0] VGA_B,
    output logic       VGA_CLK,
    output logic       VGA_HS,
    output logic       VGA_VS,
    output logic       VGA_BLANK_N,
    output logic       VGA_SYNC_N
);
    // ---- Step 1: clocks, resets, view switch ----
    logic clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;
    clocks_resets u_clocks (
        .clock_50(CLOCK_50), .key0_n(KEY[0]), .sw_view(SW[2:1]),
        .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    // ---- Steps 2 and 3: raster, partner's side, view mux ----
    logic [29:0] data;
    logic        sop, eop, valid, ready;
    logic        results_valid, lanes_valid, updated_seen;
    logic [5:0]  edge_count;
    step3_video u_video (
        .clk_a, .reset_a, .clk_p, .reset_p,
        .sw_img(SW[4:3]), .sw_sobel(SW[5]), .view_sel,
        .data, .sop, .eop, .valid, .ready,
        .results_valid, .lanes_valid, .edge_count, .updated_seen);

    // ---- the VGA sink (vga_sink.qsys, unchanged from Step 2) ----
    vga_sink u_vga (
        .clk_clk                     (clk_p),
        .reset_reset_n               (~reset_p),
        .video_in_data               (data),
        .video_in_startofpacket      (sop),
        .video_in_endofpacket        (eop),
        .video_in_valid              (valid),
        .video_in_ready              (ready),
        .vga_CLK                     (VGA_CLK),
        .vga_HS                      (VGA_HS),
        .vga_VS                      (VGA_VS),
        .vga_BLANK                   (VGA_BLANK_N),
        .vga_SYNC                    (VGA_SYNC_N),
        .vga_R                       (VGA_R),
        .vga_G                       (VGA_G),
        .vga_B                       (VGA_B)
    );

    // ---- LEDs ----
    assign LEDR = {pll_locked, results_valid, lanes_valid, updated_seen, edge_count};

    logic unused;
    assign unused = ^{KEY[3:1], SW[9:6], SW[0]};
endmodule
