`timescale 1ns/1ps
/*
 *  key_extent.sv -- the shape of the keys, for the key-shaped masks (views 3 and 0).
 *
 *  For every picture column x it finds the bright run that passes through the reference row YREF
 *  (a row across the white keys, below the black keys):
 *      top[x] = (the last dark row above YREF) + 1, or 0 if there is none
 *      bot[x] =  the first dark row below YREF,     or H if there is none
 *  "dark" is grey < DARK. A pixel (x, y) is on a key when top[x] <= y < bot[x]. If the pixel at YREF
 *  is itself dark (a gap between two keys), the run is empty: top = H, bot = H.
 *  So a column through a white key that has a black key above it gives the lower part of the key
 *  (from the bottom of the black key down to the bottom of the piano), and a column between two black
 *  keys gives the whole height of the key: the mask follows the T / L shape of each white key.
 *
 *  It watches the picture stream (raster order: x fastest, then y; the same stream the edge detectors
 *  see) and needs no frame_start: each column is rewritten from the stream itself.
 *      rows 0..YREF-1   top: row 0 writes 1 if dark else 0; any later dark row writes y + 1
 *      row  YREF        bot = H and found = 0; if the pixel is dark, top = H (empty)
 *      rows YREF+1..    the first dark row writes bot = y and sets found
 *  top and bot are only written, never read, while the sweep runs (two simple RAMs, W x EW bits each);
 *  found is W flip-flops. The values are only final at the end of the sweep (top keeps moving down
 *  while rows above YREF arrive), so nothing is shown while they are being built: after the last
 *  pixel of the sweep a copy pass reads the columns out one per clock (W clocks, inside the gap
 *  between sweeps) on out_wr / out_x / out_top / out_bot. The display keeps its own copy of that
 *  (key_mask.sv); for a still picture every pass writes the same values again, so it never flickers.
 */
module key_extent #(
    parameter int W    = 320,
    parameter int H    = 240,
    parameter int YREF = 180,      // reference row: across the white keys, below the black keys
    parameter int DARK = 128       // grey below this is "not key"
) (
    input  logic                       clk,
    input  logic                       reset,
    // the picture, in raster order (raster_source)
    input  logic                       in_valid,
    input  logic [7:0]                 in_pixel,
    input  logic [$clog2(W)-1:0]       in_x,
    input  logic [$clog2(H)-1:0]       in_y,
    // after each sweep: one column per clock
    output logic                       out_wr,
    output logic [$clog2(W)-1:0]       out_x,
    output logic [$clog2(H+1)-1:0]     out_top,
    output logic [$clog2(H+1)-1:0]     out_bot
);
    localparam int XW = $clog2(W), YW = $clog2(H), EW = $clog2(H + 1);

    logic dark, above, at_ref, below;
    assign dark   = in_pixel < 8'(DARK);
    assign above  = in_y <  YW'(YREF);
    assign at_ref = in_y == YW'(YREF);
    assign below  = in_y >  YW'(YREF);

    // ---- building the extents during the sweep ----
    logic [EW-1:0] top_m [0:W-1];
    logic [EW-1:0] bot_m [0:W-1];
    logic [W-1:0]  found;

    logic          top_we, bot_we;
    logic [EW-1:0] top_wd, bot_wd;
    always_comb begin
        top_we = in_valid && ((above && (dark || in_y == '0)) || (at_ref && dark));
        top_wd = at_ref ? EW'(H) : dark ? EW'(in_y) + 1'b1 : '0;
        bot_we = in_valid && (at_ref || (below && dark && !found[in_x]));
        bot_wd = at_ref ? EW'(H) : EW'(in_y);
    end
    always_ff @(posedge clk) if (top_we) top_m[in_x] <= top_wd;
    always_ff @(posedge clk) if (bot_we) bot_m[in_x] <= bot_wd;
    always_ff @(posedge clk)
        if (in_valid) begin
            if (at_ref)              found[in_x] <= 1'b0;
            else if (below && dark)  found[in_x] <= 1'b1;
        end

    // ---- after the last pixel: copy every column out ----
    logic          copying;
    logic [XW-1:0] ci;
    logic          last_px;
    assign last_px = in_valid && in_x == XW'(W - 1) && in_y == YW'(H - 1);
    always_ff @(posedge clk) begin
        if (reset) begin
            copying <= 1'b0; ci <= '0;
        end else if (last_px) begin
            copying <= 1'b1; ci <= '0;
        end else if (copying) begin
            if (ci == XW'(W - 1)) copying <= 1'b0;
            else                  ci <= ci + 1'b1;
        end
    end
    // one clock of RAM read latency; the column number and the strobe travel with it
    always_ff @(posedge clk) begin
        out_top <= top_m[ci];
        out_bot <= bot_m[ci];
        out_x   <= ci;
        out_wr  <= copying & ~reset;
    end
endmodule
