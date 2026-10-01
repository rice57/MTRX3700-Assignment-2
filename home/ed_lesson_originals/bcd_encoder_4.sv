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
    reg [/*Fill-in*/:0] bcd_lookup_digit0 [/*Fill-in*/];
    reg [/*Fill-in*/:0] bcd_lookup_digit1 [/*Fill-in*/];
    reg [/*Fill-in*/:0] bcd_lookup_digit2 [/*Fill-in*/];
    reg [/*Fill-in*/:0] bcd_lookup_digit3 [/*Fill-in*/];

    /* 2. Initialise the values in the Binary-to-BCD RAMs */
    initial begin : bin_to_bcd_rom_init
        for (int i=0; i < /*Fill-in*/; i=i+1) // Initialise values at every address.
        begin
            // The address i is the binary value.
            // Below, 4'(i ...) casts the int data type down to 4 bits.
            // The data is the corresponding BCD value for that digit.
            bcd_lookup_digit0[i] = 4'(i % 10);  // digit0 is the ones digit
            bcd_lookup_digit1[i] = /*Fill-in*/; // digit1 is the tens digit
            bcd_lookup_digit2[i] = /*Fill-in*/; // digit2 is the hundreds digit
            bcd_lookup_digit3[i] = /*Fill-in*/; // digit3 is the thousands digit
            // The above values will be precomputed before logic synthesis as this is an `initial` block.
            // Feel free to use modulo (%) and divide (/) as required!
        end
    end

    // 3. Data Output (BRAM inferrence):
    // Use an always @(posedge clk) block to read each digit from its respective RAM.
    // Use `value` as the read address.

endmodule
