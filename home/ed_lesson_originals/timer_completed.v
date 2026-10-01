/* Copy&paste your timer.v module from Lesson 1 in order to generate your own waveform! */
`timescale 1ns/1ns /* This directive (`) specifies simulation <time unit>/<time precision>. */

module timer #(
    parameter MAX_MS = 2047,            // Maximum millisecond value
    parameter CLKS_PER_MS = 50000 // What is the number of clock cycles in a millisecond?
) (
    input                       clk,
    input                       reset,
    input                       up,
    input  [$clog2(MAX_MS)-1:0] start_value, // What does the $clog2() function do here?
    input                       enable,
    output [$clog2(MAX_MS)-1:0] timer_value
);

    // Your code here!

    reg [15:0] clk_cycles; //16 bits to hold up to 50000
    reg [$clog2(MAX_MS)-1:0] milliseconds;
    reg count_up;

    assign timer_value = milliseconds;
    always @(posedge clk) begin
        if (reset == 1) begin
            clk_cycles <= 0;
        
            if (up ==1) begin
                milliseconds <= 0;
                count_up <= 1'b1;
            end
            else begin
                milliseconds <= start_value;
                count_up <= 1'b0;
            end
        end
        else if (enable == 1) begin
            if (clk_cycles >= CLKS_PER_MS - 1) begin
                clk_cycles <=0;
            if (count_up == 1) begin
                milliseconds <= milliseconds + 1'b1;
            end
            else begin
                milliseconds <= milliseconds - 1'b1;
            end
        end
        else begin
            clk_cycles <= clk_cycles + 1'b1;
        end

    end


    end


endmodule
