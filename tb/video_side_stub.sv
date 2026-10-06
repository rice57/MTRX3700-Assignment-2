`timescale 1ns/1ps
/*
 *  video_side_stub.sv -- SIMULATION ONLY stand-in for the partner's video_side.sv.
 *
 *  Same module name and ports, and it keeps the contract written in video_side's header:
 *    - grey is the selected picture at addr_b, one clock later
 *    - SW4-3 (sw_img) is synchronised inside, raw from the pins
 *    - results change only on a clock where vblank is high; results_updated pulses on that clock;
 *      before the first result, results_valid is 0 and every result output reads 0
 *    - rgb_edges / rgb_profile belong to the current x, y: read at (advance ? next : current)
 *  Instead of real edges and a real profile it returns a code made from the pixel position, so the
 *  testbench can tell exactly which pixel's colour came out, and the lanes are fixed numbers (the
 *  ones key_model.py gives for piano1).
 *
 *  run_tests.sh uses this file only when rtl/video_side.sv is absent; with the partner's real
 *  files in rtl/, the same testbench runs against the real thing.
 */
module video_side #(
    parameter int W     = 320,
    parameter int H     = 240,
    parameter int H_RES = 640,
    parameter int V_RES = 480,
    parameter int NMAX  = 32,
    parameter int NL    = 4,
    parameter int K0    = 1,
    parameter int Y0    = 155,
    parameter int Y1    = 205,
    parameter int GAP   = 2048,
    parameter MIF0 = "", parameter HEX0 = "../../piano1.hex",
    parameter MIF1 = "", parameter HEX1 = "../../piano2.hex",
    parameter MIF2 = "", parameter HEX2 = "../../test_card.hex"
) (
    input  logic                           clk_a,
    input  logic                           reset_a,
    input  logic                           clk_p,
    input  logic                           reset_p,
    input  logic [1:0]                     sw_img,
    input  logic                           sw_sobel,
    input  logic [19:0]                    thr,
    input  logic [$clog2(W)-1:0]           min_gap,
    input  logic [$clog2(H_RES)-1:0]       x,
    input  logic [$clog2(V_RES)-1:0]       y,
    input  logic [$clog2(H_RES)-1:0]       x_next,
    input  logic [$clog2(V_RES)-1:0]       y_next,
    input  logic                           advance,
    input  logic                           vblank,
    input  logic [$clog2(W*H)-1:0]         addr_b,
    output logic [7:0]                     grey,
    output logic                           results_valid,
    output logic                           results_updated,
    output logic                           lanes_valid,
    output logic [NL*$clog2(W)-1:0]        lane_x0,
    output logic [NL*$clog2(W)-1:0]        lane_x1,
    output logic [$clog2(NMAX):0]          edge_count,
    output logic [NMAX*$clog2(W)-1:0]      edge_list,
    output logic [23:0]                    rgb_edges,
    output logic [23:0]                    rgb_profile
);
    localparam int XW = $clog2(W);

    // pictures
    logic [1:0] sel;
    sync_bits #(.WIDTH(2)) u_sync (.clk(clk_p), .d(sw_img), .q(sel));
    logic [7:0] q0, q1, q2;
    picture_rom #(.W(W), .H(H), .PICTURE(HEX0)) u0 (.clk(clk_p), .addr(addr_b), .q(q0));
    picture_rom #(.W(W), .H(H), .PICTURE(HEX1)) u1 (.clk(clk_p), .addr(addr_b), .q(q1));
    picture_rom #(.W(W), .H(H), .PICTURE(HEX2)) u2 (.clk(clk_p), .addr(addr_b), .q(q2));
    assign grey = (sel == 2'd0) ? q0 : (sel == 2'd1) ? q1 : q2;

    // debug views: a code for the pixel, read one clock ahead like a RAM
    logic [$clog2(H_RES)-1:0] xc;
    logic [$clog2(V_RES)-1:0] yc;
    assign xc = advance ? x_next : x;
    assign yc = advance ? y_next : y;
    always_ff @(posedge clk_p) begin
        rgb_edges   <= {xc[7:0], yc[7:0], 8'h11};
        rgb_profile <= {8'h22, xc[7:0], yc[7:0]};
    end

    // results: the first vblank after reset brings a result; another every vblank after that
    logic seen, vb_q;
    always_ff @(posedge clk_p)
        if (reset_p) begin seen <= 1'b0; vb_q <= 1'b0; end
        else begin
            vb_q <= vblank;
            if (results_updated) seen <= 1'b1;
        end
    assign results_updated = !reset_p && vblank && !vb_q;
    assign results_valid   = seen | results_updated;
    assign lanes_valid     = results_valid;
    assign lane_x0    = results_valid ? {XW'(165), XW'(131), XW'(96), XW'(61)}  : '0;
    assign lane_x1    = results_valid ? {XW'(199), XW'(165), XW'(131), XW'(96)} : '0;
    assign edge_count = results_valid ? ($clog2(NMAX)+1)'(9) : '0;
    assign edge_list  = '0;

    logic unused;
    assign unused = ^{clk_a, reset_a, sw_sobel, thr, min_gap};
endmodule
