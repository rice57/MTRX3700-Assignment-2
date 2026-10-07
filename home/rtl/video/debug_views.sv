`timescale 1ns/1ps
/*
 *  debug_views.sv -- views 1 and 2 (SW2-1 = 1 and 2), in the pixel clock domain.
 *
 *    View 1, edge map: brightness = edge strength at that pixel, from edge_frame_ram. It shows
 *      whichever detector SW5 selects, because the RAM is written from the stream the profile sums.
 *    View 2, normalised column profile (R-V3): one bar per picture column (2 screen pixels wide),
 *      height n + n/2 lines from the bottom, where n = profile / maximum as 0..255 (so the tallest
 *      column is always 382 lines, whichever picture); the HIGH threshold as a red line and the LOW
 *      threshold as an orange line, at the same scale; the boundaries the picker found in green (the
 *      bar turns green at those columns); the four lanes shaded blue.
 *
 *  Scaling: each stored pixel is a 2x2 block on screen (H_RES = 2W, V_RES = 2H), so picture column
 *  cx = x >> 1.
 *
 *  Raster interface (from the Avalon-ST source that owns x/y): x, y is the pixel being presented now;
 *  x_next, y_next the one after it; `advance` is 1 on a clock edge where x, y move on (valid & ready).
 *  Every RAM here is read at the pixel that will be current AFTER this edge (advance ? next : current),
 *  so its registered output always belongs to the current x, y -- also when the VGA controller stalls
 *  the stream in the middle of a line, not only in blanking. Outputs are combinational from x, y and
 *  registered RAM outputs: the caller presents them on `data` as it does the picture.
 *
 *  Inputs from the analysis clock:
 *    edge stream  -> edge_frame_ram (dual-clock RAM)
 *    profile tap  -> prof[] (dual-clock RAM, W x 8 bits, the normalised profile); rewritten every sweep
 *                    with the same values for a static picture, so a frame can only show a mix right
 *                    after SW4-3/SW5 change.
 *  The boundary list, lanes and both thresholds must already be in this clock domain: they come
 *  through cdc_latch with each result, which updates them only in vertical blanking, so one frame
 *  never mixes two results and the lines drawn are the thresholds that produced those boundaries.
 */
module debug_views #(
    parameter int H_RES  = 640,
    parameter int V_RES  = 480,
    parameter int W      = 320,      // stored picture, shown as 2x2 blocks
    parameter int H      = 240,
    parameter int NMAX   = 32,
    parameter int NL     = 4,
    parameter int ESHIFT = 4         // edge value -> 4-bit grey (see edge_frame_ram)
) (
    input  logic                          clk,           // pixel clock
    // raster position
    input  logic [$clog2(H_RES)-1:0]      x,
    input  logic [$clog2(V_RES)-1:0]      y,
    input  logic [$clog2(H_RES)-1:0]      x_next,
    input  logic [$clog2(V_RES)-1:0]      y_next,
    input  logic                          advance,
    // from key_finder, in the analysis clock
    input  logic                          wr_clk,
    input  logic                          edge_valid,
    input  logic [11:0]                   edge_val,
    input  logic [$clog2(W)-1:0]          edge_x,
    input  logic [$clog2(H)-1:0]          edge_y,
    input  logic                          prof_wr,
    input  logic [$clog2(W)-1:0]          prof_wr_x,
    input  logic [7:0]                    prof_wr_val,
    // results, already in this clock domain (via cdc_latch)
    input  logic [$clog2(NMAX):0]         edge_count,
    input  logic [NMAX*$clog2(W)-1:0]     edge_list,
    input  logic                          lanes_valid,
    input  logic [NL*$clog2(W)-1:0]       lane_x0,
    input  logic [NL*$clog2(W)-1:0]       lane_x1,
    input  logic [7:0]                    thr_lo,
    input  logic [7:0]                    thr_hi,
    // colours, 8 bits per channel {r, g, b}
    output logic [23:0]                   rgb_edges,     // view 1
    output logic [23:0]                   rgb_profile    // view 2
);
    localparam int XW  = $clog2(W),     YW  = $clog2(H),     AW = $clog2(W*H);
    localparam int XRW = $clog2(H_RES), YRW = $clog2(V_RES);

    // ---- the pixel being read this clock: the one that is current after this edge ----
    logic [XRW-1:0] rx;   logic [YRW-1:0] ry;
    assign rx = advance ? x_next : x;
    assign ry = advance ? y_next : y;
    logic [XW-1:0] rcx;   logic [YW-1:0] rcy;
    assign rcx = XW'(rx >> 1);
    assign rcy = YW'(ry >> 1);

    // ---- view 1: edge map ----
    logic [AW-1:0] e_addr;
    assign e_addr = AW'(rcy) * AW'(W) + AW'(rcx);
    logic [3:0] e_q;
    edge_frame_ram #(.W(W), .H(H), .VW(12), .DW(4), .SHIFT(ESHIFT)) u_edges (
        .wr_clk, .wr_en(edge_valid), .wr_x(edge_x), .wr_y(edge_y), .wr_val(edge_val),
        .rd_clk(clk), .rd_addr(e_addr), .rd_q(e_q));
    assign rgb_edges = {e_q, e_q, e_q, e_q, e_q, e_q};      // 4-bit grey repeated to 8 bits per channel

    // ---- view 2: profile copy (written by the analysis clock, read here) ----
    logic [7:0] prof [0:W-1];
    always_ff @(posedge wr_clk) if (prof_wr) prof[prof_wr_x] <= prof_wr_val;
    logic [7:0] p_q;
    always_ff @(posedge clk) p_q <= prof[rcx];

    // ---- view 2: what is at the current pixel ----
    logic [XW-1:0]  cx;   assign cx = XW'(x >> 1);
    logic [YRW-1:0] up;   assign up = YRW'(V_RES - 1) - y;           // lines above the bottom line
    // heights in screen lines: v + v/2, so 255 -> 382 lines
    logic [9:0] bar_h, hi_h, lo_h;
    assign bar_h = 10'(p_q)    + 10'(p_q    >> 1);
    assign hi_h  = 10'(thr_hi) + 10'(thr_hi >> 1);
    assign lo_h  = 10'(thr_lo) + 10'(thr_lo >> 1);
    logic on_bar, on_hi, on_lo;
    assign on_bar = 10'(up) < bar_h;
    assign on_hi  = (10'(up) == hi_h) || (10'(up) == hi_h + 10'd1);     // two lines thick
    assign on_lo  = (10'(up) == lo_h) || (10'(up) == lo_h + 10'd1);

    logic on_bnd, in_lane, lane_odd;
    always_comb begin
        on_bnd = 1'b0; in_lane = 1'b0; lane_odd = 1'b0;
        for (int i = 0; i < NMAX; i++)
            if (i < edge_count && edge_list[i*XW +: XW] == cx) on_bnd = 1'b1;
        if (lanes_valid)
            for (int l = 0; l < NL; l++)
                if (cx >= lane_x0[l*XW +: XW] && cx < lane_x1[l*XW +: XW]) begin
                    in_lane = 1'b1; lane_odd = (l % 2 == 1);
                end
    end

    always_comb begin                                                  // later rules draw on top
        rgb_profile = 24'h101010;                                      // background
        if (in_lane) rgb_profile = lane_odd ? 24'h183058 : 24'h102040; // the four lanes, alternating
        if (on_bnd)  rgb_profile = 24'h00C000;                         // a boundary the picker found
        if (on_bar)  rgb_profile = on_bnd ? 24'h60FF60 : 24'hFFD020;   // profile bar (green if picked)
        if (on_lo)   rgb_profile = 24'hFF9A20;                         // low threshold (keeps a run)
        if (on_hi)   rgb_profile = 24'hFF2020;                         // high threshold (accepts it)
    end
endmodule
