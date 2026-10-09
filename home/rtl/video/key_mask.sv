`timescale 1ns/1ps
/*
 *  key_mask.sv -- is the current screen pixel on a key? (pixel clock)
 *
 *  Keeps the display's copy of the key extents found by key_extent (analysis clock): a dual-clock
 *  RAM of W entries {top, bot}, written by key_extent's copy pass after every sweep and read here.
 *  Screen pixel (x, y) shows picture pixel (x/2, y/2), and it is on a key when
 *      top[x/2] <= y/2 < bot[x/2]
 *  The renderer ANDs this with the lane columns, so each lane's mask takes the shape of its key.
 *
 *  Read the same way debug_views reads its RAMs: at the pixel that is current after this clock edge
 *  (advance ? next : current), so the registered extents always belong to the current x, also while
 *  the VGA controller stalls the stream. key_px is combinational from y and that register, so it is
 *  aligned with grey and the other colours.
 *
 *  For a still picture every sweep writes the same values again; a frame can only show a mix of two
 *  pictures for the few microseconds after SW4-3 changes. Until the first copy pass the RAM is empty
 *  (unwritten), but nothing is shown then: lanes_valid is still 0, and it only rises after the
 *  first sweep's extents have been copied (the copy ends long before the key finder publishes).
 */
module key_mask #(
    parameter int H_RES = 640,
    parameter int V_RES = 480,
    parameter int W     = 320,
    parameter int H     = 240
) (
    input  logic                       clk,          // pixel clock
    input  logic [$clog2(H_RES)-1:0]   x,
    input  logic [$clog2(V_RES)-1:0]   y,
    input  logic [$clog2(H_RES)-1:0]   x_next,
    input  logic [$clog2(V_RES)-1:0]   y_next,
    input  logic                       advance,
    // from key_extent, analysis clock
    input  logic                       wr_clk,
    input  logic                       wr,
    input  logic [$clog2(W)-1:0]       wr_x,
    input  logic [$clog2(H+1)-1:0]     wr_top,
    input  logic [$clog2(H+1)-1:0]     wr_bot,
    output logic                       key_px
);
    localparam int XW = $clog2(W), EW = $clog2(H + 1), XRW = $clog2(H_RES);

    logic [2*EW-1:0] ext [0:W-1];
    always_ff @(posedge wr_clk) if (wr) ext[wr_x] <= {wr_top, wr_bot};

    logic [XRW-1:0] rx;
    assign rx = advance ? x_next : x;
    logic [2*EW-1:0] q;
    always_ff @(posedge clk) q <= ext[XW'(rx >> 1)];

    logic [EW-1:0] py;
    assign py = EW'(y >> 1);
    assign key_px = (py >= q[2*EW-1:EW]) && (py < q[EW-1:0]);

    logic unused;
    assign unused = ^{y_next};
endmodule
