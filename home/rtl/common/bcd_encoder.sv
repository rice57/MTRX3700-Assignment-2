// bcd_encoder.sv -- binary to packed-BCD converter, lookup-table based.
//
// REUSE (brief 2.4): generalised from `bcd_encoder_4` in Ed Lesson 2 section
// 4.3 (BCD Encoder). The original is fixed at four digits and an 11-bit input
// with four hard-coded 2048-entry arrays; see ed_lesson_originals/ for it.
// Documented changes:
//
//   1. NUM_DIGITS and VALUE_WIDTH are parameters, and the four separate
//      lookup arrays collapse into one 2-D array indexed by digit. The score
//      only needs two digits over 0-99 (R9), so the fixed four-digit version
//      would cost 4 x 2048 x 4 = 32,768 memory bits to display a number that
//      never exceeds 99. This version costs 2 x 128 x 4 = 1,024 bits.
//
//   2. Digit outputs are packed into one `digits` bus rather than four named
//      ports, so the width follows NUM_DIGITS.
//
// WHY A LOOKUP TABLE AND NOT A BCD COUNTER. The obvious alternative is to
// keep the score in BCD and increment it, but score_unit does not add 1 -- a
// perfect note at x4 adds 12, and four lanes can resolve in the same cycle.
// Adding an arbitrary 0-48 to a BCD number needs add-3 correction logic on
// every digit. Accumulating in plain binary and converting for display is
// simpler, and the conversion is exactly what the lesson's table does.
//
// WHY NOT `value / 10` AND `value % 10`. A synthesised divider is far more
// logic than a 128-entry ROM, and the ROM's cost is predictable, which is
// what report Q4a asks you to predict.
//
// The `initial` block runs at elaboration, before synthesis: Quartus
// precomputes the table contents and emits them as memory initialisation, so
// none of the / and % below becomes hardware. This is the whole point of the
// lesson section -- see the Q4a discussion of where the memory bits went.
//
// LATENCY: `digits` is REGISTERED, so it reflects `value` one clock later.
// This is what makes Quartus infer a memory block rather than a pile of LUTs
// (a block RAM read is inherently registered). One 20 ns clock of lag on a
// 7-segment display is invisible, but any testbench must account for it.

module bcd_encoder #(
    parameter int NUM_DIGITS  = 2,   // digits produced, least significant first
    parameter int VALUE_WIDTH = 7    // width of `value`; table depth is 2**this
)(
    input  logic                    clk,
    input  logic [VALUE_WIDTH-1:0]  value,
    output logic [4*NUM_DIGITS-1:0] digits  // digit d in digits[4*d +: 4]
);

    localparam int DEPTH = 1 << VALUE_WIDTH;

    // One table per digit position. Address = the binary value, data = that
    // value's decimal digit at this position.
    logic [3:0] bcd_lookup [NUM_DIGITS-1:0][DEPTH-1:0];

    initial begin : bin_to_bcd_rom_init
        for (int d = 0; d < NUM_DIGITS; d++) begin
            for (int i = 0; i < DEPTH; i++) begin
                // Shift the decimal point right by d places, then take the
                // ones digit: d=0 gives ones, d=1 tens, d=2 hundreds, ...
                bcd_lookup[d][i] = 4'((i / (10 ** d)) % 10);
            end
        end
    end

    // Registered read, one port per digit. All NUM_DIGITS reads use the same
    // address, so this is NUM_DIGITS independent single-port memories.
    always_ff @(posedge clk) begin : bcd_rom_read
        for (int d = 0; d < NUM_DIGITS; d++) begin
            digits[4*d +: 4] <= bcd_lookup[d][value];
        end
    end

endmodule
