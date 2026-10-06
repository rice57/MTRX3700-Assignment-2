`timescale 1ns/1ps
/*
 *  tb_step3_video.sv -- whole-frame test of Step 3: video_out + video_side + view_mux, driven by a
 *  sink with real VGA timing (800 clocks per line, 525 lines), CLOCK_50 and the pixel clock both
 *  running.
 *
 *  Five frames, the switches changing in the gap between frames as on the board:
 *    frame 1  view 0, piano1     every pixel = piano1 byte at (x/2, y/2), grey, widened to 10 bits
 *    frame 2  view 1 (edges)     every pixel = video_side's rgb_edges for that pixel
 *    frame 3  view 2 (profile)   every pixel = video_side's rgb_profile for that pixel
 *    frame 4  view 3             black
 *    frame 5  view 0, piano2     every pixel = piano2 byte
 *  With the stand-in video_side (VIDEO_SIDE_STUB), views 1 and 2 return a code made from the pixel
 *  position, so a colour from the wrong pixel or one clock late is caught. With the partner's real
 *  video_side, views 1 and 2 are only written out (frame2.ppm, frame3.ppm) for you to look at.
 *  Also checks: results_valid and lanes_valid rise, edge_count is 9 for piano1 (stand-in), and
 *  results only ever change in vblank.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: step3_video at the end.
 */
module tb_step3_video;
    localparam int H_RES = 640, V_RES = 480, W = 320, H = 240, H_TOT = 800, V_TOT = 525;

    logic clk_a = 1'b0, clk_p = 1'b0;
    always #10 clk_a = ~clk_a;               // 50 MHz
    always #20 clk_p = ~clk_p;               // 25 MHz

    logic reset_a = 1'b1, reset_p = 1'b1;
    logic [1:0] sw_img = 2'd0, view_sel = 2'd0;
    logic sw_sobel = 1'b1;
    logic [29:0] data;
    logic sop, eop, valid, ready, results_valid, lanes_valid, updated_seen;
    logic [5:0] edge_count;

    step3_video dut (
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

    // ---- results may only change in vblank ----
    logic [35:0] lanes_q = '0;
    always @(posedge clk_p) begin
        if (!reset_p && dut.u_video_side.lane_x0 !== lanes_q && !dut.vblank)
            $fatal(1, "FAIL: lane_x0 changed outside vblank");
        lanes_q <= dut.u_video_side.lane_x0;
    end

    // ---- capture: compare and write each accepted pixel ----
    int frame = 0, fd = 0;
    always @(posedge clk_p) if (valid && ready) begin
        int sx, sy;
        logic [29:0] e;
        bit check;
        sx = hcnt; sy = vcnt;
        if (sop) begin
            frame++;
            if (fd != 0) $fclose(fd);
            fd = 0;
            if (frame <= 5) begin
                fd = $fopen($sformatf("frame%0d.ppm", frame), "w");
                $fwrite(fd, "P3\n%0d %0d\n255\n", H_RES, V_RES);
            end
        end
        if (eop !== (sx == H_RES - 1 && sy == V_RES - 1))
            $fatal(1, "FAIL: eop = %b at screen (%0d, %0d)", eop, sx, sy);
        check = 1'b1;
        case (frame)
            1: e = widen({3{p1[(sy / 2) * W + sx / 2]}});
            5: e = widen({3{p2[(sy / 2) * W + sx / 2]}});
`ifdef VIDEO_SIDE_STUB
            2: e = widen({8'(sx), 8'(sy), 8'h11});
            3: e = widen({8'h22, 8'(sx), 8'(sy)});
`else
            2, 3: begin e = '0; check = 1'b0; end
`endif
            4: e = '0;
            default: begin e = '0; check = 1'b0; end
        endcase
        if (frame >= 1 && frame <= 5 && check && data !== e)
            $fatal(1, "FAIL: frame %0d pixel (%0d, %0d) = %08x, expected %08x", frame, sx, sy, data, e);
        if (fd != 0) $fwrite(fd, "%0d %0d %0d\n", data[29:22], data[19:12], data[9:2]);
    end

    // change switches in the gap after frame n
    task automatic in_gap_after(input int n);
        wait (frame == n); @(posedge clk_p); wait (dut.vblank); @(negedge clk_p);
    endtask

    initial begin
        repeat (5) @(posedge clk_p);
        @(negedge clk_a) reset_a = 1'b0;
        @(negedge clk_p) reset_p = 1'b0;
        in_gap_after(1); view_sel = 2'd1;
        in_gap_after(2); view_sel = 2'd2;
        in_gap_after(3); view_sel = 2'd3;
        in_gap_after(4); begin view_sel = 2'd0; sw_img = 2'd1; end
        wait (frame == 6);
        if (results_valid !== 1'b1 || lanes_valid !== 1'b1)
            $fatal(1, "FAIL: after 5 frames results_valid = %b, lanes_valid = %b", results_valid, lanes_valid);
        if (updated_seen !== 1'b1) $fatal(1, "FAIL: updated_seen not lit while results arrive every frame");
`ifdef VIDEO_SIDE_STUB
        if (edge_count !== 6'd9) $fatal(1, "FAIL: edge_count = %0d, expected 9 from the stand-in", edge_count);
        $display("  (stand-in video_side) views 0-3 correct pixel for pixel, piano1 and piano2");
`else
        $display("  (partner's video_side) views 0 and 3 correct pixel for pixel; edge_count = %0d, lanes_valid = %b",
                 edge_count, lanes_valid);
        $display("  look at frame2.ppm (edges) and frame3.ppm (profile)");
`endif
        $display("ALL TESTS PASSED: step3_video");
        $finish;
    end
    initial begin #1s; $fatal(1, "FAIL: timeout"); end

    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_step3_video.vcd");
        $dumpvars(0, tb_step3_video);
    end
endmodule
