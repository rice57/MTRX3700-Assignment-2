`timescale 1ns/1ps
/*
 *  tb_digit_glyph.sv -- self-checking test for digit_glyph driven by A1's seven_seg.
 *
 *  For the three sizes used on the screen (24 x 44 x 4 score, 20 x 36 x 4 key count, 12 x 20 x 3
 *  multiplier), every digit 0-9 and blank, every (dx, dy) from 6 pixels before to 6 pixels past
 *  the box is compared with the testbench's own description of each digit (the lit bars spelled as
 *  letters, in game_view_model.svh). Also prints the 8 and the 4 as text, so the shape can be seen.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: digit_glyph at the end.
 */
module tb_digit_glyph;
    `include "game_view_model.svh"

    logic [3:0] bcd;
    logic       blank;
    logic [6:0] seg;
    logic signed [11:0] dx, dy;
    logic on_big, on_key, on_small;

    seven_seg u_seg (.bcd, .blank, .segments(seg));
    digit_glyph #(.WD(24), .HD(44), .T(4)) u_big   (.dx, .dy, .seg_n(seg), .on(on_big));
    digit_glyph #(.WD(20), .HD(36), .T(4)) u_key   (.dx, .dy, .seg_n(seg), .on(on_key));
    digit_glyph #(.WD(12), .HD(20), .T(3)) u_small (.dx, .dy, .seg_n(seg), .on(on_small));

    initial begin
        int checked;
        checked = 0;
        #1;
        for (int d = 0; d <= 10; d++) begin          // 10 = blank
            bcd = 4'(d % 10); blank = (d == 10);
            for (int j = -6; j < 50; j++)
                for (int i = -6; i < 30; i++) begin
                    bit e_big, e_key, e_small;
                    dx = 12'(i); dy = 12'(j);
                    #1;
                    e_big   = (d < 10) && gv_digit_on(i, j, 24, 44, 4, d);
                    e_key   = (d < 10) && gv_digit_on(i, j, 20, 36, 4, d);
                    e_small = (d < 10) && gv_digit_on(i, j, 12, 20, 3, d);
                    if (on_big !== e_big || on_key !== e_key || on_small !== e_small)
                        $fatal(1, "FAIL: digit %0d at (%0d, %0d): on %b %b %b, expected %b %b %b",
                               d, i, j, on_big, on_key, on_small, e_big, e_key, e_small);
                    checked++;
                end
        end
        $display("  %0d pixel positions x 3 sizes checked (digits 0-9 and blank)", checked);
        // show two digits at the small size
        for (int d = 8; d >= 4; d -= 4) begin
            bcd = 4'(d); blank = 1'b0;
            $display("  %0d at 12 x 20:", d);
            for (int j = 0; j < 20; j++) begin
                string row;
                row = "    ";
                for (int i = 0; i < 12; i++) begin
                    dx = 12'(i); dy = 12'(j);
                    #1;
                    row = {row, on_small ? "#" : "."};
                end
                $display("%s", row);
            end
        end
        $display("ALL TESTS PASSED: digit_glyph");
        $finish;
    end
endmodule
