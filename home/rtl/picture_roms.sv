`timescale 1ns/1ps
/*
 *  picture_roms.sv -- the three pictures and the SW4-3 picture select (R-V0, view 0's source).
 *
 *      SW4-3 = 0: piano1    1: piano2 (the second supplied picture)    2: photo (the tutor's)    3: piano1
 *
 *  Three image_rom instances, one per .mif, so swapping the tutor's photo is a file swap
 *  (images/photo.mif) and one compile. Each ROM has two read ports on two clocks:
 *    port A -> key_finder (analysis clock)       port B -> video_out (pixel clock)
 *  and the select is applied after the ROMs, separately in each clock domain.
 *
 *  The switches are asynchronous, so `img_sw` is synchronised here into BOTH clocks (two flip-flops
 *  per bit per domain, synchroniser.sv). The two bits settle independently, so for one clock after a
 *  change the select can briefly read 00 or 11 (piano1): one wrong pixel on screen, and at worst one
 *  analysis sweep (1.6 ms) mixing two pictures, whose result is replaced by the next sweep's.
 *
 *  Memory: 3 x 320 x 240 x 8 bit = 1.84 Mbit (about 180 M10K blocks of the 397).
 *  Latency: 1 clock on each port (the ROM register); the select is combinational after it.
 */
module picture_roms #(
    parameter int    W    = 320,
    parameter int    H    = 240,
    parameter string MIF0 = "images/piano1.mif",  parameter string HEX0 = "images/piano1.hex",
    parameter string MIF1 = "images/piano2.mif",  parameter string HEX1 = "images/piano2.hex",
    parameter string MIF2 = "images/photo.mif",   parameter string HEX2 = "images/photo.hex"
) (
    input  logic [1:0]               img_sw,     // SW4-3, straight from the switches (asynchronous)
    input  logic                     clk_a,
    input  logic [$clog2(W*H)-1:0]   addr_a,
    output logic [7:0]               q_a,
    input  logic                     clk_b,
    input  logic [$clog2(W*H)-1:0]   addr_b,
    output logic [7:0]               q_b
);
    // ---- the select, synchronised into each clock ----
    logic [1:0] sel_a, sel_b;
    synchroniser u_sa0 (.clk(clk_a), .x(img_sw[0]), .y(sel_a[0]));
    synchroniser u_sa1 (.clk(clk_a), .x(img_sw[1]), .y(sel_a[1]));
    synchroniser u_sb0 (.clk(clk_b), .x(img_sw[0]), .y(sel_b[0]));
    synchroniser u_sb1 (.clk(clk_b), .x(img_sw[1]), .y(sel_b[1]));

    // ---- the three pictures ----
    logic [7:0] qa0, qa1, qa2, qb0, qb1, qb2;
    image_rom #(.W(W), .H(H), .MIF_FILE(MIF0), .HEX_FILE(HEX0)) u_rom0 (
        .clk_a, .addr_a, .q_a(qa0), .clk_b, .addr_b, .q_b(qb0));
    image_rom #(.W(W), .H(H), .MIF_FILE(MIF1), .HEX_FILE(HEX1)) u_rom1 (
        .clk_a, .addr_a, .q_a(qa1), .clk_b, .addr_b, .q_b(qb1));
    image_rom #(.W(W), .H(H), .MIF_FILE(MIF2), .HEX_FILE(HEX2)) u_rom2 (
        .clk_a, .addr_a, .q_a(qa2), .clk_b, .addr_b, .q_b(qb2));

    always_comb begin
        case (sel_a)
            2'd1:    q_a = qa1;
            2'd2:    q_a = qa2;
            default: q_a = qa0;
        endcase
        case (sel_b)
            2'd1:    q_b = qb1;
            2'd2:    q_b = qb2;
            default: q_b = qb0;
        endcase
    end
endmodule
