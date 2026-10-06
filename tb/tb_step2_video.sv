`timescale 1ns/1ps
/*
 *  tb_step2_video.sv -- whole-frame test of Step 2: video_out + the real test_card.hex ROM + colour,
 *  driven by a sink with real VGA timing (800 clocks per line, 525 lines, visible 640 x 480).
 *
 *  Four frames are checked pixel by pixel against the testbench's own copies of the pictures:
 *    frame 1  test card (pic_sel 2)        frame 3  piano1 (pic_sel 0)
 *    frame 2  test card + red overlay      frame 4  piano2 (pic_sel 1)
 *  Every pixel must be the picture byte at (x/2, y/2), or red on the overlay lines in frame 2.
 *  The switches change in the gap between frames, as they would on the board. All four frames are
 *  also written as frame1.ppm .. frame4.ppm (open in GIMP or IrfanView) to see the monitor's view.
 *  Then it runs to frame 31 and checks the diagnostics: vblank_ok on, vblank_len = 36,160 clocks
 *  (45 blank lines x 800 + 160 clocks of the last line), frame_blink toggled after 30 frames.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: step2_video at the end.
 */
module tb_step2_video;
    localparam int H_RES = 640, V_RES = 480, W = 320, H = 240, H_TOT = 800, V_TOT = 525;

    logic clk = 1'b0;
    always #20 clk = ~clk;

    logic reset = 1'b1, overlay = 1'b0;
    logic [1:0] pic_sel = 2'd2;
    logic [29:0] data;
    logic sop, eop, valid, ready, vblank, frame_blink, vblank_ok;
    logic [19:0] vblank_len;

    step2_video #(.PIC0("../../piano1.hex"), .PIC1("../../piano2.hex"), .PIC2("../../test_card.hex")) dut (
        .clk, .reset, .overlay, .pic_sel, .data, .sop, .eop, .valid, .ready,
        .vblank, .frame_blink, .vblank_ok, .vblank_len);

    logic [7:0] card [0:W*H-1], p1 [0:W*H-1], p2 [0:W*H-1];
    initial begin
        $readmemh("../../test_card.hex", card);
        $readmemh("../../piano1.hex", p1);
        $readmemh("../../piano2.hex", p2);
    end

    // ---- VGA-style sink: takes a pixel only while the scan is in the visible area ----
    int hcnt = 0, vcnt = 0;
    logic sink_locked = 1'b0;
    always_ff @(posedge clk) begin
        hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
        if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
        if (reset) sink_locked <= 1'b0;
        else if (valid && ready && sop && hcnt == 0 && vcnt == 0) sink_locked <= 1'b1;
    end
    assign ready = (hcnt < H_RES) && (vcnt < V_RES) && (sink_locked || (hcnt == 0 && vcnt == 0));

    // ---- capture: compare and write each accepted pixel ----
    int frame = 0, fd = 0;
    always @(posedge clk) if (valid && ready) begin
        int sx, sy;
        logic [7:0] r, g, b, e;
        bit line;
        sx = hcnt; sy = vcnt;                         // the scan position is the screen position
        if (sop) begin
            frame++;
            if (fd != 0) $fclose(fd);
            fd = 0;
            if (frame <= 4) begin
                fd = $fopen($sformatf("frame%0d.ppm", frame), "w");
                $fwrite(fd, "P3\n%0d %0d\n255\n", H_RES, V_RES);
            end
        end
        if (eop !== (sx == H_RES - 1 && sy == V_RES - 1))
            $fatal(1, "FAIL: eop = %b at screen (%0d, %0d)", eop, sx, sy);
        r = data[29:22]; g = data[19:12]; b = data[9:2];
        if (frame <= 4) begin
            case (frame)
                3:       e = p1  [(sy / 2) * W + sx / 2];
                4:       e = p2  [(sy / 2) * W + sx / 2];
                default: e = card[(sy / 2) * W + sx / 2];
            endcase
            line = ((sx / 2) % 40 == 0) || (sx / 2 == W - 1) || (sy / 2 == 0) || (sy / 2 == H - 1);
            if (frame == 2 && line) begin
                if ({r, g, b} !== 24'hFF0000)
                    $fatal(1, "FAIL: frame 2 pixel (%0d, %0d) = %02x%02x%02x, expected red overlay", sx, sy, r, g, b);
            end else if ({r, g, b} !== {e, e, e})
                $fatal(1, "FAIL: frame %0d pixel (%0d, %0d) = %02x%02x%02x, expected grey %02x from picture pixel (%0d, %0d)",
                       frame, sx, sy, r, g, b, e, sx / 2, sy / 2);
            if (data[21:20] !== 2'b00 || data[11:10] !== 2'b00 || data[1:0] !== 2'b00)
                $fatal(1, "FAIL: low bits of a 10-bit channel are not 00 at (%0d, %0d)", sx, sy);
            $fwrite(fd, "%0d %0d %0d\n", r, g, b);
        end
    end

    initial begin
        logic blink0;
        repeat (4) @(posedge clk);
        @(negedge clk) reset = 1'b0;
        // change the switches in the gap after each frame
        wait (frame == 1); @(posedge clk); wait (vblank); @(negedge clk) overlay = 1'b1;
        wait (frame == 2); @(posedge clk); wait (vblank); @(negedge clk) begin overlay = 1'b0; pic_sel = 2'd0; end
        wait (frame == 3); @(posedge clk); wait (vblank); @(negedge clk) pic_sel = 2'd1;
        wait (frame == 5);
        $display("  frames 1-4 match test_card, test_card + overlay, piano1, piano2 pixel for pixel (frame1-4.ppm)");
        if (vblank_ok !== 1'b1) $fatal(1, "FAIL: vblank_ok = %b after a full frame gap", vblank_ok);
        if (vblank_len !== 20'd36160) $fatal(1, "FAIL: vblank_len = %0d, expected 36160", vblank_len);
        $display("  gap between frames: %0d clocks = %0.2f ms", vblank_len, vblank_len * 40.0e-6);
        blink0 = frame_blink;
        wait (frame == 32);
        if (frame_blink === blink0) $fatal(1, "FAIL: frame_blink did not toggle in 30 frames");
        $display("  frame_blink toggled after 30 frames");
        $display("ALL TESTS PASSED: step2_video");
        $finish;
    end
    initial begin #1s; $fatal(1, "FAIL: timeout"); end
endmodule
