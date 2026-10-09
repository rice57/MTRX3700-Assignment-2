`timescale 1ns/1ps
/*
 *  video_side.sv -- everything on the image-processing side, behind one port list for the top level.
 *
 *      picture_roms  the three pictures, SW4-3 select (synchronised inside)       both clocks
 *      thr_control   the two thresholds from KEY3-1 / SW0 (debounced, synchronised)    analysis clock
 *      key_finder    edges, profile, normalise, hysteresis picker, lanes; SW5 = detector analysis clock
 *      cdc_latch     carries {lanes, list, thresholds} to the pixel clock in vblank     both clocks
 *      debug_views   view 1 (edge map) and view 2 (normalised profile, both thresholds,  pixel clock
 *                    boundaries, lanes)
 *      key_mask      key_px: is this pixel on a key? (key extents from key_finder's        pixel clock
 *                    key_extent, through a dual-clock RAM) -- the shape of the masks
 *
 *  What the top level (Audrey) provides:
 *    clk_a = CLOCK_50 and clk_p = the 25 MHz pixel clock, each with a reset already synchronised to it;
 *    SW4-3, SW5, SW0 and KEY3-1 straight from the pins; min_gap (a constant, 12); and, from video_out,
 *    the raster position (x, y, x_next, y_next, advance = valid & ready), vblank, and the picture
 *    address addr_b.
 *  What it gets back, all in the pixel clock:
 *    grey (the selected picture at addr_b, one clock later, for view 0), the lanes, the boundary list and
 *    the thresholds they were found with (they change only while vblank is high, so a frame never mixes
 *    two results), the colours of views 1 and 2 for the current pixel, and key_px: 1 when the current
 *    pixel is on a key (the bright run through row YREF of its column). The renderer ANDs key_px with
 *    the lane columns, so each mask has the shape of its key instead of a fixed band of rows.
 *
 *  Threshold controls (R-V3): SW0 picks the threshold (0 low, 1 high), KEY2 raises it, KEY1 lowers it,
 *  KEY3 restores the defaults (DEF_LO 24 = 0.09, DEF_HI 104 = 0.41 of the tallest column).
 *
 *  Clock-domain crossings inside: SW5 and SW0 (2-flop synchronisers into clk_a), KEY3-1 (synchronised
 *  and debounced in clk_a), SW4-3 (2-flop, into both clocks, in picture_roms), the results and the
 *  thresholds (one cdc_latch handshake), the edge map and the profile (dual-clock RAMs in debug_views),
 *  the key extents (a dual-clock RAM in key_mask).
 *  The thresholds are used only in clk_a; the display gets them with each result, so no second copy
 *  has to be synchronised into the pixel clock. min_gap is a constant.
 *
 *  Before the first result arrives, results_valid is 0 and every result output reads 0.
 *  addr_b should be read the way debug_views reads its RAMs (the pixel that is current after this clock
 *  edge: advance ? next : current), so grey always belongs to the current x, y, even during stalls.
 */
module video_side #(
    parameter int    W     = 320,
    parameter int    H     = 240,
    parameter int    H_RES = 640,
    parameter int    V_RES = 480,
    parameter int    NMAX  = 32,
    parameter int    NL    = 4,
    parameter int    K0    = 1,
    parameter int    Y0    = 155,
    parameter int    Y1    = 205,
    parameter int    GAP   = 2048,
    parameter int    DEF_LO   = 24,      // default thresholds, fractions of the tallest column (/255)
    parameter int    DEF_HI   = 104,
    parameter int    STEP     = 4,       // per key press
    parameter int    DEBOUNCE = 2500,    // clocks of clk_a (50 us)
    parameter int    YREF  = 180,        // key shape: the reference row across the white keys
    parameter int    DARK  = 128,        //   and the grey below which a pixel is not a key
    parameter        MIF0  = "images/piano1.mif",  parameter HEX0 = "images/piano1.hex",
    parameter        MIF1  = "images/piano2.mif",  parameter HEX1 = "images/piano2.hex",
    parameter        MIF2  = "images/photo.mif",   parameter HEX2 = "images/photo.hex"
) (
    // clocks and resets (each reset synchronised to its own clock)
    input  logic                           clk_a,          // analysis clock, CLOCK_50
    input  logic                           reset_a,
    input  logic                           clk_p,          // pixel clock, 25 MHz
    input  logic                           reset_p,
    // board switches, straight from the pins
    input  logic [1:0]                     sw_img,         // SW4-3: 0 piano1, 1 piano2, 2 photo
    input  logic                           sw_sobel,       // SW5: 0 1-D difference, 1 Sobel
    // threshold controls, straight from the pins
    input  logic [2:0]                     key_n,          // {KEY3, KEY2, KEY1}, active low
    input  logic                           sw_thr,         // SW0: 0 adjusts the low threshold, 1 the high
    // minimum boundary spacing (a constant)
    input  logic [$clog2(W)-1:0]           min_gap,
    // from video_out, pixel clock
    input  logic [$clog2(H_RES)-1:0]       x,
    input  logic [$clog2(V_RES)-1:0]       y,
    input  logic [$clog2(H_RES)-1:0]       x_next,
    input  logic [$clog2(V_RES)-1:0]       y_next,
    input  logic                           advance,        // valid & ready
    input  logic                           vblank,
    input  logic [$clog2(W*H)-1:0]         addr_b,
    // to the renderer, game and view mux, pixel clock
    output logic [7:0]                     grey,           // picture at addr_b, one clock later (view 0)
    output logic                           results_valid,  // a result has arrived since reset
    output logic                           results_updated,// pulse: the outputs below changed (in vblank)
    output logic                           lanes_valid,
    output logic [NL*$clog2(W)-1:0]        lane_x0,        // picture columns, lane 0 in the low bits
    output logic [NL*$clog2(W)-1:0]        lane_x1,        // lane l covers lane_x0[l] .. lane_x1[l]-1
    output logic [$clog2(NMAX):0]          edge_count,
    output logic [NMAX*$clog2(W)-1:0]      edge_list,
    output logic [7:0]                     thr_lo,         // the thresholds this result was found with
    output logic [7:0]                     thr_hi,
    output logic [23:0]                    rgb_edges,      // view 1
    output logic [23:0]                    rgb_profile,    // view 2
    output logic                           key_px          // the current pixel is on a key (masks)
);
    localparam int XW = $clog2(W), YW = $clog2(H), AW = $clog2(W * H), CW = $clog2(NMAX) + 1;
    localparam int RW = 1 + 2 * NL * XW + CW + NMAX * XW + 16;    // 383 for the defaults

    // ---- SW5 into the analysis clock ----
    logic use_sobel;
    synchroniser u_sync_sobel (.clk(clk_a), .x(sw_sobel), .y(use_sobel));

    // ---- the thresholds (analysis clock) ----
    logic [7:0] lo_a, hi_a;
    thr_control #(.NW(8), .DEF_LO(DEF_LO), .DEF_HI(DEF_HI), .STEP(STEP), .DEBOUNCE(DEBOUNCE)) u_thr (
        .clk(clk_a), .reset(reset_a), .key_n, .sw_sel(sw_thr), .thr_lo(lo_a), .thr_hi(hi_a));

    // ---- the pictures ----
    logic [AW-1:0] addr_a;
    logic [7:0]    q_a;
    picture_roms #(.W(W), .H(H), .MIF0(MIF0), .HEX0(HEX0), .MIF1(MIF1), .HEX1(HEX1), .MIF2(MIF2), .HEX2(HEX2)) u_pics (
        .img_sw(sw_img), .clk_a, .addr_a, .q_a, .clk_b(clk_p), .addr_b, .q_b(grey));

    // ---- key finding (analysis clock) ----
    logic                kf_valid, kf_lv;
    logic [CW-1:0]       kf_count;
    logic [NMAX*XW-1:0]  kf_list;
    logic [NL*XW-1:0]    kf_x0, kf_x1;
    logic [7:0]          kf_lo, kf_hi;
    logic                prof_wr;  logic [XW-1:0] prof_wr_x;  logic [7:0] prof_wr_val;
    logic                edge_valid; logic [11:0] edge_val; logic [XW-1:0] edge_x; logic [YW-1:0] edge_y;
    logic                ext_wr;   logic [XW-1:0] ext_x;  logic [$clog2(H+1)-1:0] ext_top, ext_bot;
    key_finder #(.W(W), .H(H), .NMAX(NMAX), .NL(NL), .K0(K0), .Y0(Y0), .Y1(Y1), .GAP(GAP),
                 .YREF(YREF), .DARK(DARK)) u_kf (
        .clk(clk_a), .reset(reset_a), .rom_addr(addr_a), .rom_q(q_a), .use_sobel,
        .thr_lo(lo_a), .thr_hi(hi_a), .min_gap,
        .result_valid(kf_valid), .edge_count(kf_count), .edge_list(kf_list),
        .lanes_valid(kf_lv), .lane_x0(kf_x0), .lane_x1(kf_x1),
        .res_thr_lo(kf_lo), .res_thr_hi(kf_hi), .prof_max(),
        .prof_wr, .prof_wr_x, .prof_wr_val, .edge_valid, .edge_val, .edge_x, .edge_y,
        .ext_wr, .ext_x, .ext_top, .ext_bot);

    // ---- results to the pixel clock, copied only in vblank ----
    logic [RW-1:0] bundle_a, bundle_p;
    assign bundle_a = {kf_lv, kf_x0, kf_x1, kf_count, kf_list, kf_lo, kf_hi};
    cdc_latch #(.WIDTH(RW)) u_cdc (
        .src_clk(clk_a), .src_valid(kf_valid), .src_data(bundle_a), .src_busy(),
        .dst_clk(clk_p), .dst_reset(reset_p), .update_ok(vblank),
        .dst_data(bundle_p), .dst_updated(results_updated));

    logic                p_lv;
    logic [NL*XW-1:0]    p_x0, p_x1;
    logic [CW-1:0]       p_count;
    logic [NMAX*XW-1:0]  p_list;
    logic [7:0]          p_lo, p_hi;
    assign {p_lv, p_x0, p_x1, p_count, p_list, p_lo, p_hi} = bundle_p;

    // `seen` remembers that a result has arrived; OR-ing in the update pulse makes the outputs switch on
    // the same clock edge as the new data, so they too change only on a clock where vblank was high.
    logic seen;
    always_ff @(posedge clk_p)
        if (reset_p)              seen <= 1'b0;
        else if (results_updated) seen <= 1'b1;
    assign results_valid = seen | results_updated;

    assign lanes_valid = results_valid & p_lv;
    assign lane_x0     = results_valid ? p_x0    : '0;
    assign lane_x1     = results_valid ? p_x1    : '0;
    assign edge_count  = results_valid ? p_count : '0;
    assign edge_list   = results_valid ? p_list  : '0;
    assign thr_lo      = results_valid ? p_lo    : '0;
    assign thr_hi      = results_valid ? p_hi    : '0;

    // ---- views 1 and 2 (pixel clock; edge map and profile written from the analysis clock) ----
    debug_views #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H), .NMAX(NMAX), .NL(NL)) u_views (
        .clk(clk_p), .x, .y, .x_next, .y_next, .advance,
        .wr_clk(clk_a), .edge_valid, .edge_val, .edge_x, .edge_y, .prof_wr, .prof_wr_x, .prof_wr_val,
        .edge_count, .edge_list, .lanes_valid, .lane_x0, .lane_x1, .thr_lo, .thr_hi,
        .rgb_edges, .rgb_profile);

    // ---- the key shape for the masks (pixel clock; extents written from the analysis clock) ----
    key_mask #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H)) u_key_mask (
        .clk(clk_p), .x, .y, .x_next, .y_next, .advance,
        .wr_clk(clk_a), .wr(ext_wr), .wr_x(ext_x), .wr_top(ext_top), .wr_bot(ext_bot),
        .key_px);
endmodule
