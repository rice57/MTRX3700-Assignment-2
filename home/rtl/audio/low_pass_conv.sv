`timescale 1ns/1ns
module low_pass_conv #(parameter W = 32, W_FRAC = 16) (
    input clk,
    input  logic x_valid,
    output logic x_ready,
    input  logic [W-1:0] x_data,
    output logic y_valid,
    input  logic y_ready,
    output logic [W-1:0] y_data
);
    assign x_ready = y_ready;
    localparam int N  = 41;
    localparam int XW = W - W_FRAC;
    localparam int CW = 18;
    localparam logic [W-1:0] h [0:N-1] = '{32'h00000000, 32'h00000014, 32'h0000003f, 32'h00000050, 32'h00000000, 32'hffffff0b, 32'hfffffd56, 32'hfffffb08, 32'hfffff8a1, 32'hfffff6ee, 32'hfffff6f3, 32'hfffff9b5, 32'h00000000, 32'h00000a2d, 32'h000017f4, 32'h00002860, 32'h000039e3, 32'h00004a8b, 32'h0000584b, 32'h0000615d, 32'h00006488, 32'h0000615d, 32'h0000584b, 32'h00004a8b, 32'h000039e3, 32'h00002860, 32'h000017f4, 32'h00000a2d, 32'h00000000, 32'hfffff9b5, 32'hfffff6f3, 32'hfffff6ee, 32'hfffff8a1, 32'hfffffb08, 32'hfffffd56, 32'hffffff0b, 32'h00000000, 32'h00000050, 32'h0000003f, 32'h00000014, 32'h00000000};
    logic signed [XW-1:0] shift_reg [0:N-1];
    always_ff @(posedge clk) if (x_valid & x_ready) begin
        shift_reg[0] <= signed'(x_data[W-1 -: XW]);
        for (int i = 1; i < N; i++) shift_reg[i] <= shift_reg[i-1];
    end
    logic [$clog2(N)-1:0] tap = '0, tap_q = '0;
    logic running = 1'b0, prod_valid = 1'b0, done = 1'b0;
    logic signed [XW+CW-1:0] prod;
    logic signed [XW+CW+$clog2(N)-1:0] acc;
    // synthesis translate_off
    always_ff @(posedge clk)
        if (x_valid & x_ready & running) $error("low_pass_conv: a sample arrived before the last one was filtered (need %0d clocks between samples)", N + 2);
    // synthesis translate_on
    always_ff @(posedge clk) begin
        if (x_valid & x_ready) begin running <= 1'b1; tap <= '0; end
        else if (running) begin
            if (tap == N-1) running <= 1'b0; else tap <= tap + 1'b1;
        end
        prod       <= shift_reg[tap] * signed'(h[tap][CW-1:0]);
        prod_valid <= running;
        tap_q      <= tap;
        if (prod_valid) acc <= (tap_q == 0) ? prod : acc + prod;
        done       <= prod_valid && (tap_q == N-1);
    end
    always_ff @(posedge clk) begin
        if (y_ready) y_valid <= 1'b0;
        // Headroom: the 41 taps sum to 3.149 (sum of |taps| = 3.78), so a loud input wraps the 32-bit output.
        // acc has 16 fraction bits, so acc[31:16] is x1. Shifting right by 2 makes the gain 0.79 (worst case 0.945)
        // and a full-scale input can no longer wrap. Cost: the 2 LSBs of the 12 kHz path.
        if (done) begin y_data <= W'(acc >>> 2); y_valid <= 1'b1; end
    end
endmodule
