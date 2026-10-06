`timescale 1ns/1ps
/*
 *  tb_picture_roms: the three pictures and the SW4-3 select, on both ports at once.
 *
 *  The testbench loads the same .hex files into its own arrays. For each switch setting 0..3 it waits
 *  for the synchronisers, then reads 500 random addresses on port A (50 MHz) and 500 on port B
 *  (25 MHz) at the same time, and checks every pixel one clock after its address against the picture
 *  that setting should select (0: piano1, 1: piano2, 2: photo, 3: piano1). Random addresses land
 *  where piano1 and piano2 differ, so a select stuck on one picture fails. (photo is a copy of piano1
 *  until the tutor's file arrives, so settings 0 and 2 cannot be told apart yet.)
 */
module tb_picture_roms;
    localparam int W = 320, H = 240, N = W * H, AW = $clog2(N), READS = 500;
    logic clk_a = 0; always #10 clk_a = ~clk_a;      // analysis clock, 50 MHz
    logic clk_b = 0; always #20 clk_b = ~clk_b;      // pixel clock, 25 MHz
    logic [1:0] img_sw = 2'd0;
    logic [AW-1:0] addr_a = '0, addr_b = '0;
    logic [7:0] q_a, q_b;

    picture_roms #(.W(W), .H(H)) dut (.*);

    logic [7:0] p0 [0:N-1];
    logic [7:0] p1 [0:N-1];
    logic [7:0] p2 [0:N-1];
    function automatic logic [7:0] expect_px(int sel, int a);
        case (sel)
            1:       return p1[a];
            2:       return p2[a];
            default: return p0[a];
        endcase
    endfunction

    int checks = 0;
    task automatic read_port_a(input int sel);
        int a;
        for (int i = 0; i < READS; i++) begin
            a = $urandom_range(0, N - 1);
            @(negedge clk_a); addr_a = AW'(a);
            @(negedge clk_a);
            if (q_a !== expect_px(sel, a))
                $fatal(1, "FAIL: SW4-3 = %0d, port A address %0d: got %02h, expected %02h", sel, a, q_a, expect_px(sel, a));
            checks++;
        end
    endtask
    task automatic read_port_b(input int sel);
        int a;
        for (int i = 0; i < READS; i++) begin
            a = $urandom_range(0, N - 1);
            @(negedge clk_b); addr_b = AW'(a);
            @(negedge clk_b);
            if (q_b !== expect_px(sel, a))
                $fatal(1, "FAIL: SW4-3 = %0d, port B address %0d: got %02h, expected %02h", sel, a, q_b, expect_px(sel, a));
            checks++;
        end
    endtask

    initial begin
        int differ;
        `ifdef VERILATOR $dumpfile("waveform.fst"); `else $dumpfile("waveform.vcd"); `endif
        $dumpvars();
        $readmemh("images/piano1.hex", p0);
        $readmemh("images/piano2.hex", p1);
        $readmemh("images/photo.hex",  p2);
        differ = 0;
        for (int a = 0; a < N; a++) if (p0[a] != p1[a]) differ++;
        if (differ < N / 10) $fatal(1, "FAIL: piano1 and piano2 differ in only %0d pixels: the select could not be tested", differ);
        for (int sel = 0; sel < 4; sel++) begin
            img_sw = 2'(sel);
            repeat (4) @(posedge clk_b);                 // two flip-flops in the slower clock, plus margin
            fork
                read_port_a(sel);
                read_port_b(sel);
            join
        end
        $display("ALL TESTS PASSED: tb_picture_roms (%0d reads)", checks);
        $finish;
    end
endmodule
