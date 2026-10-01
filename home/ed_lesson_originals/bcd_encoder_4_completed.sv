// bcd_encoder_4_completed.sv
//
// The Ed Lesson 2 section 4.3 exercise, filled in. This is the LESSON answer,
// kept here for reference and attribution. It is deliberately NOT in demo.qsf
// and NOT in rtl/: at four digits over an 11-bit input it costs
// 4 x 2048 x 4 = 32,768 memory bits, and the game's score never exceeds 99.
// The assignment uses rtl/bcd_encoder.sv, which is this same technique with
// NUM_DIGITS and VALUE_WIDTH as parameters.
//
// HOW IT WORKS. Each digit position gets its own memory, addressed by the
// binary value and holding that value's decimal digit at that position. The
// `initial` block runs at ELABORATION -- before synthesis -- so Quartus
// evaluates every / and % once, at compile time, and emits the results as the
// memory's initial contents. None of that arithmetic becomes hardware. What
// is left on the chip is a read port: address in, digit out.
//
// The read must be inside an `always @(posedge clk)` block with a non-blocking
// assignment. That registered read is what makes the pattern recognisable to
// Quartus as a block RAM; an `always @(*)` read would instead synthesise as a
// large pile of LUTs, which is the point Lesson 2 section 4.1 is making.

// This module is marked. DO NOT CHANGE.
module bcd_encoder_4 (
    input             clk,
    input      [10:0] value,
    output reg [3:0]  digit0,
    output reg [3:0]  digit1,
    output reg [3:0]  digit2,
    output reg [3:0]  digit3
);
// DO NOT CHANGE ABOVE

    // 1. Define the RAM arrays (BRAM inferrence):
    // `value` is 11 bits, so the address space is 2**11 = 2048 entries, and
    // each entry is one BCD digit, which needs 4 bits.
    reg [3:0] bcd_lookup_digit0 [2047:0];
    reg [3:0] bcd_lookup_digit1 [2047:0];
    reg [3:0] bcd_lookup_digit2 [2047:0];
    reg [3:0] bcd_lookup_digit3 [2047:0];

    /* 2. Initialise the values in the Binary-to-BCD RAMs */
    initial begin : bin_to_bcd_rom_init
        for (int i=0; i < 2048; i=i+1) // Initialise values at every address.
        begin
            // The address i is the binary value.
            // Below, 4'(i ...) casts the int data type down to 4 bits.
            // The data is the corresponding BCD value for that digit.
            //
            // Divide to shift the decimal point right, then take the ones
            // digit with % 10. For i = 1438: 1438/1 % 10 = 8, 1438/10 % 10 = 3,
            // 1438/100 % 10 = 4, 1438/1000 % 10 = 1  ->  digits 1,4,3,8.
            bcd_lookup_digit0[i] = 4'(i % 10);         // digit0 is the ones digit
            bcd_lookup_digit1[i] = 4'((i / 10) % 10);  // digit1 is the tens digit
            bcd_lookup_digit2[i] = 4'((i / 100) % 10); // digit2 is the hundreds digit
            bcd_lookup_digit3[i] = 4'((i / 1000) % 10);// digit3 is the thousands digit
            // The above values will be precomputed before logic synthesis as this is an `initial` block.
            // Feel free to use modulo (%) and divide (/) as required!
        end
    end

    // 3. Data Output (BRAM inferrence):
    // Use an always @(posedge clk) block to read each digit from its respective RAM.
    // Use `value` as the read address.
    //
    // The `<=` and the clock edge are load-bearing: this is the shape Quartus
    // matches when it decides to use an M10K block instead of logic.
    always @(posedge clk) begin : bcd_rom_read
        digit0 <= bcd_lookup_digit0[value];
        digit1 <= bcd_lookup_digit1[value];
        digit2 <= bcd_lookup_digit2[value];
        digit3 <= bcd_lookup_digit3[value];
    end

endmodule
