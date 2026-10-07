`timescale 1ns/1ps
/*
 *  tb_view_mux.sv -- self-checking test for view_mux.
 *
 *  For 4000 random sets of the four input colours and every view_sel value, checks that data is the
 *  selected input with each 8-bit channel c widened to the 10-bit {c, c[7:6]}, plus the corner
 *  cases 00 -> 000 and FF -> 3FF on every channel. The four inputs always differ, so picking the
 *  wrong one is always seen. Purely combinational, so it checks 1 ns after each change.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: view_mux at the end.
 */
module tb_view_mux;
    logic [1:0]  view_sel;
    logic [23:0] rgb_game, rgb_edges, rgb_profile, rgb_masks;
    logic [29:0] data;
    view_mux dut (.view_sel, .rgb_game, .rgb_edges, .rgb_profile, .rgb_masks, .data);

    function automatic logic [9:0] widen(input logic [7:0] c);
        return {c, c[7:6]};
    endfunction

    task automatic check_all();
        logic [23:0] pick;
        for (int v = 0; v < 4; v++) begin
            view_sel = 2'(v);
            #1;
            case (v)
                0: pick = rgb_game;
                1: pick = rgb_edges;
                2: pick = rgb_profile;
                default: pick = rgb_masks;
            endcase
            if (data !== {widen(pick[23:16]), widen(pick[15:8]), widen(pick[7:0])})
                $fatal(1, "FAIL: view %0d, inputs %06x %06x %06x %06x -> data %08x, expected %06x widened",
                       v, rgb_game, rgb_edges, rgb_profile, rgb_masks, data, pick);
        end
    endtask

    initial begin
        // corners: black and white on each input in turn
        rgb_game = 24'h000000; rgb_edges = 24'hFFFFFF; rgb_profile = 24'hFF0000; rgb_masks = 24'h00FF00;
        check_all();
        if ({data[29:20], data[19:10], data[9:0]} !== {10'h000, 10'h3FF, 10'h000})   // view 3 = 00FF00
            $fatal(1, "FAIL: 00FF00 widened to %08x", data);
        view_sel = 2'd1; #1;
        if (data !== 30'h3FFF_FFFF) $fatal(1, "FAIL: white widened to %08x, expected 3FFFFFFF", data);
        // random, all four inputs different
        repeat (4000) begin
            do begin
                rgb_game  = 24'($urandom); rgb_edges = 24'($urandom);
                rgb_profile = 24'($urandom); rgb_masks = 24'($urandom);
            end while (rgb_game == rgb_edges || rgb_game == rgb_profile || rgb_game == rgb_masks ||
                       rgb_edges == rgb_profile || rgb_edges == rgb_masks || rgb_profile == rgb_masks);
            check_all();
        end
        $display("ALL TESTS PASSED: view_mux");
        $finish;
    end

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_view_mux.vcd");
        $dumpvars(0, tb_view_mux);
    end
endmodule
