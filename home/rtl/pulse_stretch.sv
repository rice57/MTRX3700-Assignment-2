// pulse_stretch.sv -- turns a one-cycle event into a visible LED flash (R2).
//
// lane_fsm's `hit` and `perfect` outputs are single-clock pulses: 20 ns at
// 50 MHz. An LED driven directly from one would be on for 20 ns, which no
// human eye can see. R2 requires the hit indicator to "visibly flash for
// roughly 200 ms to 500 ms", so the pulse has to be stretched.
//
// Default LEN_CYCLES = 15,000,000 = 300 ms at 50 MHz, comfortably inside
// that band. Parameterised, so "make the flash 500 ms" is a one-line change
// -- a plausible Demo Part B request.
//
// RETRIGGER BEHAVIOUR (design decision): a fresh `trig` while the LED is
// already lit RESTARTS the flash rather than extending or ignoring it. On a
// fast run of notes in one lane this reads as a steadily lit LED rather than
// a stutter, and no hit is ever visually dropped.

module pulse_stretch #(
    parameter int LEN_CYCLES = 15_000_000   // ~300 ms @ 50 MHz
)(
    input  logic clk,
    input  logic rst,      // synchronous, active high
    input  logic trig_hit,     // one-cycle event
    input  logic trig_perfect,
    output logic out_lane,       // held high for LEN_CYCLES after each trig
    output logic out_perfect // held high for len_cycles 
);

    // +1 so the width is never zero if someone overrides LEN_CYCLES to 1.
    localparam int CW = $clog2(LEN_CYCLES + 1);

    logic [CW-1:0] cnt;

    always_ff @(posedge clk) begin
        if (rst) begin
            // R10: reset must clear BOTH indicators. out_perfect was
            // previously left out here, so a lit perfect LED survived SW0.
            out_lane    <= 1'b0;
            out_perfect <= 1'b0;
            cnt         <= '0;
        end else if (trig_hit || trig_perfect) begin
            // lane_fsm asserts hit and perfect mutually exclusively, so this
            // one branch covers both: the lane indicator lights either way,
            // and the perfect indicator only for a perfect note. Driving
            // out_perfect from trig_perfect also clears it when a later
            // ordinary hit restarts the flash.
            out_lane    <= 1'b1;
            out_perfect <= trig_perfect;
            cnt         <= '0;
        end else if (out_lane) begin
            if (cnt == CW'(LEN_CYCLES - 1)) begin
                out_lane    <= 1'b0;
                out_perfect <= 1'b0;
            end else begin
                cnt <= cnt + 1'b1;
            end
        end
    end

endmodule
