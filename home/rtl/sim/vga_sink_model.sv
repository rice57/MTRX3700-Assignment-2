`timescale 1ns/1ps
/*
 *  vga_sink_model.sv -- SIMULATION ONLY stand-in for the Platform Designer system vga_sink
 *  (the University Program VGA controller, quartus/vga_sink.qsys). Same module name and ports; Quartus uses the
 *  generated system, this file is not in any .qsf.
 *
 *  VGA 640x480 timing on the pixel clock, 800 clocks per line and 525 lines, as the real controller:
 *      active  x 0..639, y 0..479        HS low x 656..751        VS low y 490..491
 *  The raster source sees `ready` only inside the active area, and the controller locks to the stream's
 *  start-of-packet at (0, 0) first (the same sink Audrey's tb_step6_video uses). Each accepted pixel comes out on
 *  vga_R/G/B (the top 8 of its 10 bits) one clock later with vga_BLANK high; vga_BLANK is low everywhere else
 *  and until the sink has locked, so a testbench can count and read pixels from the VGA pins alone.
 *  (Active-high BLANK here is the DAC's "not blanked", as on the DE1-SoC's VGA_BLANK_N.)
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
    localparam int H_RES = 640, V_RES = 480, H_TOT = 800, V_TOT = 525;

    int  hcnt, vcnt;
    logic locked;
    always_ff @(posedge clk_clk) begin
        if (!reset_reset_n) begin
            hcnt <= 0; vcnt <= 0; locked <= 1'b0;
        end else begin
            hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
            if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
            if (video_in_valid && video_in_ready && video_in_startofpacket && hcnt == 0 && vcnt == 0) locked <= 1'b1;
        end
    end

    assign video_in_ready = (hcnt < H_RES) && (vcnt < V_RES) && (locked || (hcnt == 0 && vcnt == 0));

    logic accepted;
    assign accepted = video_in_valid && video_in_ready;

    always_ff @(posedge clk_clk) begin
        vga_HS    <= !(hcnt >= 656 && hcnt < 752);
        vga_VS    <= !(vcnt >= 490 && vcnt < 492);
        vga_BLANK <= accepted;
        vga_R     <= accepted ? video_in_data[29:22] : 8'h00;
        vga_G     <= accepted ? video_in_data[19:12] : 8'h00;
        vga_B     <= accepted ? video_in_data[9:2]   : 8'h00;
    end
    assign vga_CLK  = clk_clk;
    assign vga_SYNC = 1'b0;

    logic unused;
    assign unused = ^{video_in_endofpacket};
endmodule
