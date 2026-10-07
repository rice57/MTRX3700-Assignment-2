/* verilator lint_off WIDTHEXPAND */  // A2: lint comments only (the scaled value is deliberately 4 bits)
/* verilator lint_off WIDTHTRUNC */
/*
rng.v
This module modifies the 10-bit linear feedback shift register (LFSR) from lesson 2 
to generate a random value based on the selected level of difficulty.
*/

module rng #(
    parameter SEED = 10'b1111101111, // Random number seed
    parameter [3:0] EASY_MIN = 4'd4, parameter [3:0] EASY_MAX = 4'd7,
    parameter [3:0] MED_MIN  = 4'd3, parameter [3:0] MED_MAX  = 4'd5,
    parameter [3:0] HARD_MIN = 4'd2, parameter [3:0] HARD_MAX = 4'd4
) (
    input clk,
    input rst,                      // synchronous, active high
    input [1:0] level,                    
    output [3:0] random_value      // value loaded into the countdown       
);
    reg [10:1] lfsr; 

    // 10-bit linear feedback shift register (LFSR)
    wire feedback;
    assign feedback = lfsr[7] ^ lfsr[10]; 

    // Shift the LFSR and insert feedback into the least significant bit
    always @(posedge clk) begin
        if (rst)
            lfsr <= SEED;
        else begin
            lfsr <= (lfsr << 1);
            lfsr[1] <= feedback;
        end
    end

    // picks range of possible values based on level
    reg [3:0] min_val, max_val;
    always @(*) begin
        case (level)
            2'b01:   begin min_val = EASY_MIN; max_val = EASY_MAX; end // easy
            2'b10:   begin min_val = MED_MIN;  max_val = MED_MAX;  end // medium
            2'b11:   begin min_val = HARD_MIN; max_val = HARD_MAX; end // hard
            default: begin min_val = EASY_MIN; max_val = EASY_MAX; end // default to easy range
        endcase
    end

    wire [3:0] range = max_val - min_val + 1'b1; 
    assign random_value = min_val + (lfsr % range); // scale the random value based on range
endmodule
/* verilator lint_on WIDTHEXPAND */
/* verilator lint_on WIDTHTRUNC */
