`timescale 1ns/1ps
/*
 *  i2c_clk_div.sv -- 50 MHz in, 20 kHz out: the WM8731 set-up clock (i2c_clk), made by a counter.
 *
 *  Replaces Lesson 3's i2c_pll.v. That wizard file was generated for Cyclone IV E; on the DE1-SoC's Cyclone V
 *  the slowest a PLL output can go is about 1.17 MHz, and Quartus silently built that instead of 20 kHz
 *  (Fitter report, PLL Usage Summary). The codec accepts I2C up to 400 kHz, so it was never configured.
 *
 *      clk_out  20 kHz, 50 % duty. i2c_master's state (and so SDA) changes on its rising edge.
 *      clk_q    the SCL phase: high for the second half of each bit, falling 5 CLOCK_50 cycles (100 ns) BEFORE
 *               clk_out rises. So SCL rises in the middle of the bit (data long settled) and falls just before
 *               SDA changes: SDA never moves while SCL is high, and the master lets go of SDA ~100 ns after SCL
 *               falls, well inside the codec's 900 ns hold window, so it is free to drive the ACK.
 *
 *  Both are registers on clk_in, so their phase is exact. clk_out is constrained in the .sdc as a generated
 *  clock (CLOCK_50 / 2500); clk_q is only data (it goes to the SCL pin).
 */
module i2c_clk_div #(
    parameter int PERIOD = 2500                 // CLOCK_50 cycles per i2c_clk period: 50 MHz / 2500 = 20 kHz
) (
    input  logic clk_in,                        // CLOCK_50
    output logic clk_out,                       // 20 kHz
    output logic clk_q                          // SCL phase (see above)
);
    logic [$clog2(PERIOD)-1:0] count = '0;
    initial begin clk_out = 1'b0; clk_q = 1'b0; end
    always_ff @(posedge clk_in) begin
        count   <= (count == PERIOD - 1) ? '0 : count + 1'b1;
        clk_out <= (count <  PERIOD / 2);                               // high for the first half
        clk_q   <= (count >= PERIOD / 2) && (count < PERIOD - 5);      // high for the second half, minus 100 ns
    end
endmodule
