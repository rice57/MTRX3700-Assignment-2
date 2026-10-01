module display (
    input         clk,
    input  [10:0] value,
    output [6:0]  display0,
    output [6:0]  display1,
    output [6:0]  display2,
    output [6:0]  display3
);

    logic [3:0] digit0, digit1, digit2, digit3;

    //// Seven-Segment Displays (see seven_seg.v)
    seven_seg u_digit0 (.bcd(digit0), .segments(display0));
    seven_seg u_digit1 (.bcd(digit1), .segments(display1));
    seven_seg u_digit2 (.bcd(digit2), .segments(display2));
    seven_seg u_digit3 (.bcd(digit3), .segments(display3));

    // Implement the code for this module in bcd_encoder_4.sv:
    bcd_encoder_4 u_bcd_encoder_4 (
        .clk(clk),
        .value(value),
        .digit0(digit0),
        .digit1(digit1),
        .digit2(digit2),
        .digit3(digit3)
    );

endmodule

