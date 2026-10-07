`timescale 1ns/1ps
/*
 *  tb_image_rom: the dual-port, dual-clock picture ROM, loaded with images/piano1.hex (320x240).
 *
 *  The bench loads the same file into its own array and checks:
 *    * every one of the 76,800 addresses through port A (50 MHz) -- the whole file arrived;
 *    * one clock of latency on each port: just after a new address is applied (before the next
 *      edge of that port's clock) q still holds the old pixel, and after the edge it holds the new one;
 *    * the two ports are independent: random addresses on both at once, on two unrelated clocks,
 *      including both ports reading the same address;
 *    * a held address keeps giving the same pixel clock after clock.
 */
module tb_image_rom;
    localparam int W = 320, H = 240, N = W * H, AW = $clog2(N);
    logic clk_a = 0; always #10 clk_a = ~clk_a;          // 50 MHz
    logic clk_b = 0; always #20 clk_b = ~clk_b;          // 25 MHz
    logic [AW-1:0] addr_a = '0, addr_b = '0;
    logic [7:0] q_a, q_b;

    image_rom #(.W(W), .H(H), .MIF_FILE("images/piano1.mif"), .HEX_FILE("images/piano1.hex")) dut (.*);

    logic [7:0] ref_mem [0:N-1];
    int checks = 0;

    // read address a on port A: the old value must survive until the clock edge
    task automatic read_a(input int a);
        logic [7:0] before;
        @(negedge clk_a); before = q_a; addr_a = AW'(a); #1;
        if (q_a !== before) $fatal(1, "FAIL: port A changed before the clock edge (a combinational path?)");
        @(negedge clk_a);
        if (q_a !== ref_mem[a]) $fatal(1, "FAIL: port A address %0d = %02h, expected %02h", a, q_a, ref_mem[a]);
        checks++;
    endtask
    task automatic read_b(input int a);
        logic [7:0] before;
        @(negedge clk_b); before = q_b; addr_b = AW'(a); #1;
        if (q_b !== before) $fatal(1, "FAIL: port B changed before the clock edge (a combinational path?)");
        @(negedge clk_b);
        if (q_b !== ref_mem[a]) $fatal(1, "FAIL: port B address %0d = %02h, expected %02h", a, q_b, ref_mem[a]);
        checks++;
    endtask

    initial begin
        int same;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        $readmemh("images/piano1.hex", ref_mem);

        // 1. the whole picture through port A, one address per clock
        for (int a = 0; a < N; a++) begin
            @(negedge clk_a); addr_a = AW'(a);
            @(negedge clk_a);
            if (q_a !== ref_mem[a]) $fatal(1, "FAIL: port A address %0d = %02h, expected %02h", a, q_a, ref_mem[a]);
            checks++;
        end

        // 2. latency and independence: both ports at once, random addresses
        fork
            for (int i = 0; i < 400; i++) read_a($urandom_range(0, N - 1));
            for (int i = 0; i < 400; i++) read_b($urandom_range(0, N - 1));
        join

        // 3. both ports on the same address, then held for a while
        same = $urandom_range(0, N - 1);
        fork
            read_a(same);
            read_b(same);
        join
        repeat (10) begin
            @(negedge clk_b);
            if (q_a !== ref_mem[same] || q_b !== ref_mem[same])
                $fatal(1, "FAIL: a held address %0d gave %02h / %02h, expected %02h", same, q_a, q_b, ref_mem[same]);
            checks++;
        end
        $display("ALL TESTS PASSED: tb_image_rom (%0d reads)", checks);
        $finish;
    end
endmodule
