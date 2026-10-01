`timescale 1us/1ns

module system_tb;

    reg         CLOCK_50;               // DE2-115's 50MHz clock
    reg  [3:0]  KEY;                    // The 4 push buttons
    wire [9:0]  LEDR;                   // 10 red LEDs
    wire [6:0]  HEX0, HEX1, HEX2, HEX3; // Four 7-segment displays
    /* DO NOT MODIFY THE ABOVE */

    top_level DUT (
        .CLOCK_50(CLOCK_50),
        .KEY(KEY),
        .LEDR(LEDR),
        .HEX0(HEX0),
        .HEX1(HEX1),
        .HEX2(HEX2),
        .HEX3(HEX3)
    );

    // Your testbench code here!

endmodule
