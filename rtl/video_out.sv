`timescale 1ns/1ps
/*
 *  video_out.sv -- the raster: which pixel is being sent, where its picture byte lives, and when
 *  the screen is between frames. Adapted from Mini-Project 2's display.sv; the colour logic that
 *  display.sv also held now lives in the renderer and the view mux, so this module only counts.
 *
 *  Avalon-ST source, one pixel per beat, 640 x 480, raster order:
 *    valid      high whenever not in reset (a pixel is always ready to go)
 *    advance    valid & ready: the sink takes the current pixel on this clock edge
 *    x, y       the pixel being offered now; they move to x_next, y_next only on advance
 *    sop / eop  high while the first / last pixel of a frame is being offered
 *
 *  Picture address (to the picture ROM, read latency one clock):
 *    addr_b is the 320 x 240 picture address of the pixel that will be current AFTER this clock
 *    edge: (advance ? next : current). The ROM registers it on the edge, so on the following clock
 *    grey belongs to the current x, y, including during stalls (ready low). The 640 x 480 screen
 *    shows each picture pixel as a 2 x 2 block, so the picture pixel is (x/2, y/2).
 *    Changed from display.sv: it always addressed the next pixel, so after a stall grey showed the
 *    pixel after the one being sent.
 *
 *  vblank is high from the moment the last pixel of a frame is accepted until the first pixel of the
 *  next frame is accepted (and during reset). The VGA sink holds ready low through the vertical
 *  blanking interval, so the source waits at pixel (0, 0) for about 45 lines (~36,000 clocks):
 *  that wait is the window in which cdc_latch may change the lanes. Changed from display.sv: its
 *  vblank was only the first 8 pixels of row 0.
 */
module video_out #(
    parameter int H_RES = 640,
    parameter int V_RES = 480,
    parameter int W     = 320,               // stored picture; H_RES = 2 W and V_RES = 2 H
    parameter int H     = 240
) (
    input  logic                       clk,           // pixel clock, 25 MHz
    input  logic                       reset,         // synchronous to clk, active high
    // Avalon-ST handshake (the data itself comes from the view mux)
    input  logic                       ready,
    output logic                       valid,
    output logic                       sop,
    output logic                       eop,
    // raster position, for the renderer, debug_views and the view mux
    output logic [$clog2(H_RES)-1:0]   x,
    output logic [$clog2(V_RES)-1:0]   y,
    output logic [$clog2(H_RES)-1:0]   x_next,
    output logic [$clog2(V_RES)-1:0]   y_next,
    output logic                       advance,
    output logic                       vblank,        // to video_side: results may change while high
    // picture address, for picture_roms port B
    output logic [$clog2(W*H)-1:0]     addr_b
);
    localparam int XW = $clog2(H_RES), YW = $clog2(V_RES), AW = $clog2(W * H);
    localparam logic [XW-1:0] X_LAST = XW'(H_RES - 1);
    localparam logic [YW-1:0] Y_LAST = YW'(V_RES - 1);

    // ---- handshake ----
    assign valid   = ~reset;
    assign advance = valid & ready;

    // ---- the pixel after the current one, wrapping at the end of a line and of the frame ----
    logic end_of_line, last_pixel;
    assign end_of_line = (x == X_LAST);
    assign last_pixel  = end_of_line && (y == Y_LAST);

    always_comb begin
        if (last_pixel)       begin x_next = '0;        y_next = '0;        end
        else if (end_of_line) begin x_next = '0;        y_next = y + 1'b1;  end
        else                  begin x_next = x + 1'b1;  y_next = y;         end
    end

    // ---- counters: move only when the sink takes the pixel ----
    always_ff @(posedge clk)
        if (reset)        begin x <= '0;     y <= '0;     end
        else if (advance) begin x <= x_next; y <= y_next; end

    assign sop = (x == '0) && (y == '0);
    assign eop = last_pixel;

    // ---- between frames: waiting to send pixel (0, 0) ----
    // After eop is accepted the counters wrap to (0, 0); they stay there until the sink takes the
    // first pixel of the next frame. So "current pixel is (0, 0)" is exactly the gap between frames.
    // In reset nothing is being shown, so that counts too (from the first clock of reset, before
    // the counters have cleared).
    assign vblank = reset | sop;

    // ---- picture address of the pixel current after this edge ----
    logic [XW-1:0] xc;
    logic [YW-1:0] yc;
    assign xc = advance ? x_next : x;
    assign yc = advance ? y_next : y;
    assign addr_b = AW'(yc >> 1) * AW'(W) + AW'(xc >> 1);
endmodule
