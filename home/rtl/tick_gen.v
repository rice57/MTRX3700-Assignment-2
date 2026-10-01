`timescale 1ns/1ns

module tick_gen #(
    parameter TICK_CYCLES = 50_000_000   // 500 ms beat @ 120 BPM, 50 MHz clk
                                          // general case: TICK_CYCLES = 50_000_000 * 30 / BPM
)(
    input      clk,
    input      reset,   // synchronous, active high
    output reg tick      // single-cycle strobe, high for exactly 1 clk every TICK_CYCLES
);

    // $clog2(TICK_CYCLES) gives the minimum register width needed to count
    // up to TICK_CYCLES-1 without wrapping early.
    reg [$clog2(TICK_CYCLES)-1:0] cnt;

    always @(posedge clk)
    begin
        if (reset)
        begin
            cnt  <= 0;
            tick <= 1'b0;
        end
        else if (cnt >= TICK_CYCLES - 1)
        begin
            cnt  <= 0;
            tick <= 1'b1;   // one-cycle pulse marking the beat boundary
        end
        else
        begin
            cnt  <= cnt + 1'b1;
            tick <= 1'b0;
        end
    end

endmodule