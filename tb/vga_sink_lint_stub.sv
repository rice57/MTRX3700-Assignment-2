`timescale 1ns/1ps
/*
 *  vga_sink_lint_stub.sv -- LINT ONLY. Same ports as the vga_sink Platform Designer system, so
 *  Verilator can check the board top levels (step*_top.sv). Quartus uses the real generated system.
 */
module vga_sink (
    input  logic        clk_clk,
    input  logic        reset_reset_n,
    input  logic [29:0] video_in_data,
    input  logic        video_in_startofpacket,
    input  logic        video_in_endofpacket,
    input  logic        video_in_valid,
    output logic        video_in_ready,
    output logic        vga_CLK,
    output logic        vga_HS,
    output logic        vga_VS,
    output logic        vga_BLANK,
    output logic        vga_SYNC,
    output logic [7:0]  vga_R,
    output logic [7:0]  vga_G,
    output logic [7:0]  vga_B
);
    assign video_in_ready = 1'b1;
    assign {vga_CLK, vga_HS, vga_VS, vga_BLANK, vga_SYNC} = '0;
    assign {vga_R, vga_G, vga_B} = '0;
    logic unused;
    assign unused = ^{clk_clk, reset_reset_n, video_in_data, video_in_startofpacket,
                      video_in_endofpacket, video_in_valid};
endmodule
