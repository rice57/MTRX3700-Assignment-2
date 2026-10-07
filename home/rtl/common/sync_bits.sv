`timescale 1ns/1ps
/*
 *  sync_bits.sv -- 2-flop synchroniser for slow, independent signals such as switches.
 *
 *  The first flop may go metastable when the input changes near a clock edge; it has a whole clock
 *  period to settle before the second flop samples it. Output = input delayed by 2 rising edges.
 *
 *  Each bit is synchronised on its own, so on the clock where a multi-bit input changes, the bits
 *  may arrive one clock apart. That is harmless for SW2-1 (the view is wrong for at most one 40 ns
 *  pixel) but NOT acceptable for data such as the vowel, which needs a handshake instead.
 *
 *  Named sync_bits so it cannot clash with the `synchroniser` module in video_side.
 */
module sync_bits #(
    parameter int WIDTH = 1
) (
    input  logic             clk,
    input  logic [WIDTH-1:0] d,              // asynchronous input, e.g. straight from the pins
    output logic [WIDTH-1:0] q               // d, two clk edges later, safe to use in clk's domain
);
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    logic [WIDTH-1:0] meta;

    always_ff @(posedge clk) begin
        meta <= d;
        q    <= meta;
    end
endmodule
