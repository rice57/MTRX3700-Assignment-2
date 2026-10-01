// level_select.v -- difficulty selection and its hardware indicator (R13).
//
// Priority: SW7 (high) > SW8 (medium) > SW9 (low). Exactly one indicator LED
// may ever be lit.
//
// CHANGED: this module used to take `output [9:0] LEDR` and drive the whole
// LED bus, hard-assigning LEDR[6:0] = 0. That made it impossible for anything
// else to use those LEDs -- but the assignment brief §2.1 FIXES LEDR6:3 as the
// lane hit indicators, and R2 requires them to flash on a scored note. It now
// exports only its own three indicator bits and the top level assembles LEDR,
// so each block owns the LEDs it is responsible for and nothing else.

module level_select (
    input  [9:0] SW,        // full switch bus; only SW9:SW7 are read
    output [2:0] level_led, // {LEDR9, LEDR8, LEDR7} -- one-hot, at most one lit
    output [1:0] level      // 2'b11 High, 2'b10 Medium, 2'b01 Low, 2'b00 None
);

    // Priority LED logic (SW7 > SW8 > SW9)
    assign level_led[0] = SW[7];                    // -> LEDR7, high
    assign level_led[1] = SW[8] & ~SW[7];           // -> LEDR8, medium
    assign level_led[2] = SW[9] & ~SW[8] & ~SW[7];  // -> LEDR9, low

    // Encoded 2-bit 'level' signal for downstream modules
    assign level = SW[7] ? 2'b11 :  // High
                   SW[8] ? 2'b10 :  // Medium
                   SW[9] ? 2'b01 :  // Low
                           2'b00;   // None active

endmodule
