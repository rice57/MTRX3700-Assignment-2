`timescale 1ns/1ps
/*
 *  step2_top.sv -- board test for Step 2: video_out driving the VGA monitor with a test picture.
 *
 *  Controls:   KEY0  reset          SW0  red alignment overlay on/off
 *              SW4-3 picture: 0 piano1, 1 piano2, 2 or 3 test card
 *  LEDs:       LEDR9 PLL locked     LEDR8 pixel reset
 *              LEDR0 blinks once a second (one toggle every 30 frames: proves 60 frames/s)
 *              LEDR1 on = the gap between frames is at least 1024 clocks (cdc_latch has time)
 *              LEDR7-2 the gap length in units of 4096 clocks (expect about 8 = 001000)
 *
 *  The VGA sink is vga_sink.qsys: the University Program VGA Controller from the Lesson 3 vga.qsys
 *  (same settings), on its own, with its Avalon-ST input exported as video_in. The Lesson 3 system
 *  also held the vga_face image source and two resamplers; video_out replaces all three. Port
 *  names below are the ones Platform Designer generates for vga_sink.qsys (check them against
 *  Generate > Show Instantiation Template).
 */
module step2_top (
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
    // ---- Step 1: clocks and resets ----
    logic clk_a, reset_a, clk_p, reset_p, pll_locked;
    logic [1:0] view_sel;
    clocks_resets u_clocks (
        .clock_50(CLOCK_50), .key0_n(KEY[0]), .sw_view(SW[2:1]),
        .clk_a, .reset_a, .clk_p, .reset_p, .pll_locked, .view_sel);

    logic overlay;
    logic [1:0] pic_sel;
    sync_bits u_sync_overlay (.clk(clk_p), .d(SW[0]), .q(overlay));
    sync_bits #(.WIDTH(2)) u_sync_pic (.clk(clk_p), .d(SW[4:3]), .q(pic_sel));

    // ---- Step 2: the raster and the test picture ----
    logic [29:0] data;
    logic        sop, eop, valid, ready, vblank, frame_blink, vblank_ok;
    logic [19:0] vblank_len;
    step2_video #(.PIC0("piano1.hex"), .PIC1("piano2.hex"), .PIC2("test_card.hex")) u_video (
        .clk(clk_p), .reset(reset_p), .overlay, .pic_sel,
        .data, .sop, .eop, .valid, .ready,
        .vblank, .frame_blink, .vblank_ok, .vblank_len);

    // ---- the VGA sink (vga_sink.qsys) ----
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
    assign LEDR = {pll_locked, reset_p, vblank_len[17:12], vblank_ok, frame_blink};

    logic unused;
    assign unused = ^{KEY[3:1], SW[9:5], view_sel, clk_a, reset_a, vblank, vblank_len[19:18], vblank_len[11:0]};
endmodule
