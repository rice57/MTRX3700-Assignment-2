// seven_seg.sv -- 4-bit BCD to active-low 7-segment decoder, with blanking.
//
// REUSE (brief 2.4): originally `seven_seg` from the Reaction Time Game
// (Ed Lesson 1). Kept the segment map. Two documented changes:
//
//   1. Added the `blank` input. R5 requires an inactive lane's HEX display to
//      be fully dark; the lesson version always drove a digit. `blank` wins
//      over `bcd`, so the caller does not have to invent a "dark" digit code.
//
//   2. Removed the illegal default value on the `blank` port. The version in
//      The group's earlier copy declared `input logic blank = 1'b0`, which
//      SystemVerilog does not allow on a module port (only on task and
//      function arguments) -- Verilator and Quartus both reject it. Every
//      instantiation now connects `blank` explicitly.
//
// Purely combinational: no clock, so a lane's digit changes the instant the
// lane FSM's Moore outputs change, with no display latency.
//
// Segments are ACTIVE LOW on the DE1-SoC: a 0 lights the segment, so
// 7'b1111111 is a dark display. Bit order is {g,f,e,d,c,b,a} with segment a
// in bit 0, matching the DE1-SoC HEXn[0..6] pin assignments in demo.qsf.

module seven_seg (
    input  logic [3:0] bcd,       // digit to show, 0-9 (see `default` for 10-15)
    input  logic       blank,     // 1 = display fully off, overrides `bcd` (R5)
    output logic [6:0] segments   // active low, direct to a HEXn pin group
);

    always_comb begin
        if (blank) begin
            segments = 7'b1111111;      // all segments off (R5)
        end else begin
            case (bcd)
                4'd0:    segments = 7'b1000000;
                4'd1:    segments = 7'b1111001;
                4'd2:    segments = 7'b0100100;
                4'd3:    segments = 7'b0110000;
                4'd4:    segments = 7'b0011001;
                4'd5:    segments = 7'b0010010;
                4'd6:    segments = 7'b0000010;
                4'd7:    segments = 7'b1111000;
                4'd8:    segments = 7'b0000000;
                4'd9:    segments = 7'b0010000;
                // The countdown is 1-9 and the score digits are 0-9, so 10-15
                // is unreachable in a correct design. Blanking rather than
                // showing a hex letter makes a bug visible as a dark display
                // instead of a plausible-looking digit. The explicit default
                // is also what stops Quartus inferring a latch here.
                default: segments = 7'b1111111;
            endcase
        end
    end

endmodule
