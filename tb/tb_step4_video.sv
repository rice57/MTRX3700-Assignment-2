`timescale 1ns/1ps
/*
 *  tb_step4_video.sv -- whole-frame test of Step 4: video_out + the partner's video_side + renderer
 *  + view_mux, with real VGA timing and both clocks running.
 *
 *  Sobel on (SW5 = 1). The switches change in the gap between frames, as on the board:
 *    frame 1  view 0, piano1   every pixel = piano1 byte (grey)
 *    frame 2  view 3, piano1   masks at the lanes the key finder gives for piano1:
 *                              61-96 pink, 96-131 blue, 131-165 green, 165-199 yellow
 *    frames 3, 4  view 0, piano2   (switching picture: the lanes for the new picture cross in a
 *                              later vblank; up to two frames, so the masks are not checked here)
 *    frame 5  view 3, piano2   masks at 61-99, 99-137, 137-173, 173-211
 *  In the mask frames every pixel is checked against the testbench's own rule (lane colour where
 *  lane_x0 <= x/2 < lane_x1 and 148 <= y/2 <= 210, else the picture at quarter brightness), with
 *  the lane positions written here as numbers, not read from the design. The masks are written out
 *  as frame2.ppm and frame5.ppm.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: step4_video at the end.
 */
module tb_step4_video;
    localparam int H_RES = 640, V_RES = 480, W = 320, H = 240, H_TOT = 800, V_TOT = 525;

    logic clk_a = 1'b0, clk_p = 1'b0;
    always #10 clk_a = ~clk_a;
    always #20 clk_p = ~clk_p;

    logic reset_a = 1'b1, reset_p = 1'b1;
    logic [1:0] sw_img = 2'd0, view_sel = 2'd0;
    logic sw_sobel = 1'b1;
    logic [29:0] data;
    logic sop, eop, valid, ready, results_valid, lanes_valid, updated_seen;
    logic [5:0] edge_count;

    step4_video dut (
        .clk_a, .reset_a, .clk_p, .reset_p, .sw_img, .sw_sobel, .view_sel,
        .data, .sop, .eop, .valid, .ready,
        .results_valid, .lanes_valid, .edge_count, .updated_seen);

    logic [7:0] p1 [0:W*H-1], p2 [0:W*H-1];
    initial begin
        $readmemh("../../piano1.hex", p1);
        $readmemh("../../piano2.hex", p2);
    end

    // ---- VGA-style sink ----
    int hcnt = 0, vcnt = 0;
    logic sink_locked = 1'b0;
    always_ff @(posedge clk_p) begin
        hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
        if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
        if (reset_p) sink_locked <= 1'b0;
        else if (valid && ready && sop && hcnt == 0 && vcnt == 0) sink_locked <= 1'b1;
    end
    assign ready = (hcnt < H_RES) && (vcnt < V_RES) && (sink_locked || (hcnt == 0 && vcnt == 0));

    function automatic logic [29:0] widen(input logic [23:0] c);
        return {c[23:16], c[23:22], c[15:8], c[15:14], c[7:0], c[7:6]};
    endfunction

    function automatic logic [23:0] colour(input int l);
        case (l)
            0: return 24'hF0A0A0;  1: return 24'hA0C8F0;  2: return 24'hA0E0B0;  default: return 24'hF0DCA0;
        endcase
    endfunction

    // expected view 3 at screen (sx, sy) for a picture byte g and boundaries b[0..4]
    function automatic logic [23:0] mask_pixel(input int sx, sy, input logic [7:0] g, input int b [0:4]);
        int px, py;
        px = sx / 2; py = sy / 2;
        if (py >= 148 && py <= 210)
            for (int l = 0; l < 4; l++)
                if (px >= b[l] && px < b[l+1]) return colour(l);
        return {g >> 2, g >> 2, g >> 2};
    endfunction

    int b1 [0:4] = '{61, 96, 131, 165, 199};     // piano1, Sobel (tb_key_results)
    int b2 [0:4] = '{61, 99, 137, 173, 211};     // piano2, Sobel

    // ---- capture: compare and write each accepted pixel ----
    int frame = 0, fd = 0;
    always @(posedge clk_p) if (valid && ready) begin
        int sx, sy;
        logic [7:0] g1, g2;
        logic [29:0] e;
        bit check;
        sx = hcnt; sy = vcnt;
        if (sop) begin
            frame++;
            if (fd != 0) $fclose(fd);
            fd = 0;
            if (frame == 2 || frame == 5) begin
                fd = $fopen($sformatf("frame%0d.ppm", frame), "w");
                $fwrite(fd, "P3\n%0d %0d\n255\n", H_RES, V_RES);
            end
        end
        g1 = p1[(sy / 2) * W + sx / 2];
        g2 = p2[(sy / 2) * W + sx / 2];
        check = 1'b1;
        case (frame)
            1:       e = widen({3{g1}});
            2:       e = widen(mask_pixel(sx, sy, g1, b1));
            3, 4:    e = widen({3{g2}});
`ifdef VIDEO_SIDE_STUB
            5:       begin e = '0; check = 1'b0; end     // the stand-in has only piano1's lanes
`else
            5:       e = widen(mask_pixel(sx, sy, g2, b2));
`endif
            default: begin e = '0; check = 1'b0; end
        endcase
        if (check && data !== e)
            $fatal(1, "FAIL: frame %0d pixel (%0d, %0d) = %08x, expected %08x", frame, sx, sy, data, e);
        if (fd != 0) $fwrite(fd, "%0d %0d %0d\n", data[29:22], data[19:12], data[9:2]);
    end

    task automatic in_gap_after(input int n);
        wait (frame == n); @(posedge clk_p); wait (dut.vblank); @(negedge clk_p);
    endtask

    initial begin
        repeat (5) @(posedge clk_p);
        @(negedge clk_a) reset_a = 1'b0;
        @(negedge clk_p) reset_p = 1'b0;
        in_gap_after(1); view_sel = 2'd3;
        in_gap_after(2); begin view_sel = 2'd0; sw_img = 2'd1; end
        in_gap_after(4); view_sel = 2'd3;
        wait (frame == 6);
        $display("  views 0 and 3 correct pixel for pixel: piano1 and piano2, masks at the key finder's lanes");
        $display("  masks written as frame2.ppm (piano1) and frame5.ppm (piano2)");
        $display("ALL TESTS PASSED: step4_video");
        $finish;
    end
    initial begin #1s; $fatal(1, "FAIL: timeout"); end

    logic unused_tb;
    assign unused_tb = ^{eop, results_valid, lanes_valid, updated_seen, edge_count};

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_step4_video.vcd");
        $dumpvars(0, tb_step4_video);
    end
endmodule
