`timescale 1ns/1ps
/*
 *  edge_frame_ram.sv -- the edge map as a picture, for view 1.
 *
 *  key_finder computes edges in its own sweep (analysis clock), but the monitor needs them at the
 *  pixel clock's pace. So every edge value the analysis produces is stored at its pixel's address
 *  in a W x H RAM, and the display reads it back like the picture ROM.
 *
 *  Write port (analysis clock): the SAME stream that feeds the column profile (SW5 picks 1-D or
 *  Sobel), with the coordinates that stream carries. Sobel's out_x/out_y are the window centre, so
 *  its one-row, one-column delay is already accounted for and the map lines up with the picture.
 *
 *  Stored as DW = 4 bits: min(15, value >> SHIFT). With SHIFT = 4, any edge of 240 or more (a step
 *  of 60 grey levels or more) is full white, and the faint key gaps of picture 1 (about 200) still
 *  show as light grey. 4 bits keeps the buffer at W*H*4 = 307 kbit (about 30 M10K) instead of 614.
 *
 *  Clock-domain crossing: a true dual-port RAM with one port per clock. Only memory contents cross;
 *  no signal is sampled in the other domain. The stored picture is static, so after the first sweep
 *  every write stores the value already there. The only time the reader can see a mix of old and
 *  new values is the one sweep (1.5 ms) after SW5 or SW4-3 changes: at most one display frame
 *  shows a partly updated edge map. Pixels the selected detector never writes (column 0; for Sobel
 *  also the outer border) keep their last value; they are at the edge of the picture.
 *
 *  Write: one register stage (address y*W + x, scaled value), then the RAM write.
 *  Read:  one clock of latency, like image_rom.
 */
module edge_frame_ram #(
    parameter int W     = 320,
    parameter int H     = 240,
    parameter int VW    = 12,     // edge value width
    parameter int DW    = 4,      // stored width
    parameter int SHIFT = 4       // value >> SHIFT, then saturate to DW bits
) (
    input  logic                    wr_clk,
    input  logic                    wr_en,
    input  logic [$clog2(W)-1:0]    wr_x,
    input  logic [$clog2(H)-1:0]    wr_y,
    input  logic [VW-1:0]           wr_val,
    input  logic                    rd_clk,
    input  logic [$clog2(W*H)-1:0]  rd_addr,
    output logic [DW-1:0]           rd_q
);
    localparam int AW   = $clog2(W*H);
    localparam int MAXV = (1 << DW) - 1;

    logic [DW-1:0] mem [0:W*H-1];

    logic [VW-1:0] scaled;
    assign scaled = wr_val >> SHIFT;

    logic          we1;
    logic [AW-1:0] a1;
    logic [DW-1:0] d1;
    always_ff @(posedge wr_clk) begin
        we1 <= wr_en;
        a1  <= AW'(wr_y) * AW'(W) + AW'(wr_x);
        d1  <= (scaled > VW'(MAXV)) ? DW'(MAXV) : DW'(scaled);
    end
    always_ff @(posedge wr_clk) begin if (we1) mem[a1] <= d1; end     // the RAM write on its own (clean M10K inference)

    always_ff @(posedge rd_clk) begin rd_q <= mem[rd_addr]; end
endmodule
