`timescale 1ns/1ps
/*
 *  tb_video_out.sv -- self-checking test for video_out.
 *
 *  Three copies run side by side, each with its own model of the sink:
 *    small_random   8 x 6 screen (4 x 3 picture), ready random (about 1 in 3 clocks low),
 *                   6 frames, plus a reset in the middle of a frame
 *    small_vga      8 x 6 screen, ready only in the visible part of a scan with blanking
 *                   (12 clocks per line, 9 lines per frame), like the VGA controller
 *    full_vga       640 x 480, real VGA timing (800 clocks per line, 525 lines), 2 frames
 *
 *  Every clock, each copy checks against values the testbench works out itself from the pixels
 *  it has seen accepted:
 *    - valid is low in reset and high otherwise; advance = valid & ready
 *    - x, y are the pixel the model expects next; x_next, y_next are the pixel after it
 *    - x, y do not move unless a pixel was accepted
 *    - sop only on (0, 0), eop only on the last pixel
 *    - vblank is high exactly between the last pixel of one frame being accepted and the first
 *      of the next (and in reset)
 *    - the byte from a model picture ROM (byte = its own address, one clock latency) is the
 *      byte of picture pixel (x/2, y/2) on every clock valid is high, stalls included
 *  The VGA-style sinks also check that sop arrives at the first visible pixel and eop at the last,
 *  and that the gap between frames (vblank) is at least the blanking time.
 *  Stops with $fatal on the first mismatch; prints ALL TESTS PASSED: video_out at the end.
 */

// one DUT, its model ROM, a sink, and the checks
module video_out_check #(
    parameter string NAME   = "",
    parameter int    H_RES  = 8,
    parameter int    V_RES  = 6,
    parameter int    MODE   = 0,             // 0 random ready, 1 VGA-style ready
    parameter int    H_TOT  = 12,            // VGA mode: clocks per line, lines per frame
    parameter int    V_TOT  = 9,
    parameter int    FRAMES = 4
) (
    input  logic clk,
    output logic done
);
    localparam int W = H_RES / 2, H = V_RES / 2;
    localparam int XW = $clog2(H_RES), YW = $clog2(V_RES), AW = $clog2(W * H);

    logic reset = 1'b1, ready, ready_rand = 1'b0, ready_vga;
    logic valid, sop, eop, advance, vblank;
    logic [XW-1:0] x, x_next;
    logic [YW-1:0] y, y_next;
    logic [AW-1:0] addr_b;

    video_out #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H)) dut (
        .clk, .reset, .ready, .valid, .sop, .eop, .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b);

    // model ROM: the byte stored at each address is the address itself, read latency one clock
    logic [AW-1:0] rom_q;
    always_ff @(posedge clk) rom_q <= addr_b;

    // ---- the testbench's own idea of where the raster is ----
    int ex = 0, ey = 0;                      // pixel expected to be offered
    bit between = 1'b1;                      // expected vblank
    int frames_done = 0, gap = 0, min_gap = 1 << 30;

    // ---- sink models ----
    int hcnt = 0, vcnt = 0;                  // VGA mode: position of the scan, free running
    always_ff @(posedge clk) begin
        if (MODE == 0) ready_rand <= ($urandom % 3) != 0;
        else begin
            hcnt <= (hcnt == H_TOT - 1) ? 0 : hcnt + 1;
            if (hcnt == H_TOT - 1) vcnt <= (vcnt == V_TOT - 1) ? 0 : vcnt + 1;
        end
    end
    // VGA mode: ready during the visible part of the scan only (combinational, like a sink that
    // takes the pixel exactly when it is drawn). Until it has started a frame with sop at the top
    // left of the scan, it only offers to take a pixel there, so the frames line up with the scan.
    logic vis, sink_locked = 1'b0;
    assign vis = (hcnt < H_RES) && (vcnt < V_RES);
    assign ready_vga = vis && (sink_locked || (hcnt == 0 && vcnt == 0));
    assign ready     = (MODE == 0) ? ready_rand : ready_vga;
    always_ff @(posedge clk)
        if (reset)                                             sink_locked <= 1'b0;
        else if (valid && ready && sop && hcnt == 0 && vcnt == 0) sink_locked <= 1'b1;

    // ---- checks, sampled just before each rising edge ----
    always @(negedge clk) begin
        #1;  // let combinational outputs settle after the testbench's own changes
        if (reset) begin
            if (valid !== 1'b0)  $fatal(1, "FAIL %s: valid = %b in reset", NAME, valid);
            if (vblank !== 1'b1) $fatal(1, "FAIL %s: vblank = %b in reset", NAME, vblank);
        end else begin
            if (valid !== 1'b1)  $fatal(1, "FAIL %s: valid low out of reset", NAME);
            if (advance !== (valid & ready)) $fatal(1, "FAIL %s: advance = %b, valid & ready = %b", NAME, advance, valid & ready);
            if (x !== XW'(ex) || y !== YW'(ey))
                $fatal(1, "FAIL %s: offering (%0d, %0d), expected (%0d, %0d)", NAME, x, y, ex, ey);
            begin
                int nx, ny;
                nx = (ex == H_RES - 1) ? 0 : ex + 1;
                ny = (ex == H_RES - 1) ? ((ey == V_RES - 1) ? 0 : ey + 1) : ey;
                if (x_next !== XW'(nx) || y_next !== YW'(ny))
                    $fatal(1, "FAIL %s: next = (%0d, %0d) at (%0d, %0d), expected (%0d, %0d)", NAME, x_next, y_next, ex, ey, nx, ny);
            end
            if (sop !== (ex == 0 && ey == 0)) $fatal(1, "FAIL %s: sop = %b at (%0d, %0d)", NAME, sop, ex, ey);
            if (eop !== (ex == H_RES - 1 && ey == V_RES - 1)) $fatal(1, "FAIL %s: eop = %b at (%0d, %0d)", NAME, eop, ex, ey);
            if (vblank !== between) $fatal(1, "FAIL %s: vblank = %b at (%0d, %0d), expected %b", NAME, vblank, ex, ey, between);
            if (rom_q !== AW'((ey / 2) * W + ex / 2))
                $fatal(1, "FAIL %s: picture byte %0d at (%0d, %0d), expected picture pixel (%0d, %0d) = %0d",
                       NAME, rom_q, ex, ey, ex / 2, ey / 2, (ey / 2) * W + ex / 2);
            if (MODE == 1) begin
                if (advance && vis && hcnt == 0 && vcnt == 0 && !sop)
                    $fatal(1, "FAIL %s: first visible pixel of the scan is not sop", NAME);
                if (advance && hcnt == H_RES - 1 && vcnt == V_RES - 1 && !eop)
                    $fatal(1, "FAIL %s: last visible pixel of the scan is not eop", NAME);
            end
        end
    end

    // update the model on each rising edge, from what the DUT showed just before it
    always @(posedge clk) begin
        if (reset) begin
            ex = 0; ey = 0; between = 1'b1; gap = 0;
        end else if (valid && ready) begin
            if (ex == 0 && ey == 0) begin                    // first pixel of a frame taken
                between = 1'b0;
                if (frames_done > 0 && gap < min_gap) min_gap = gap;
                gap = 0;
            end
            if (ex == H_RES - 1 && ey == V_RES - 1) begin    // last pixel taken
                between = 1'b1; frames_done++;
            end
            if (ex == H_RES - 1) begin ex = 0; ey = (ey == V_RES - 1) ? 0 : ey + 1; end
            else ex++;
        end else if (between) gap++;
    end

    // ---- run ----
    initial begin
        done = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk) reset = 1'b0;
        if (MODE == 0) begin
            // part-way through the second frame, reset; everything must restart from (0, 0)
            wait (frames_done == 1 && ey == V_RES / 2);
            @(negedge clk) reset = 1'b1;
            repeat (2) @(posedge clk);
            @(negedge clk) reset = 1'b0;
            frames_done = 0;
        end
        wait (frames_done == FRAMES);
        if (MODE == 1) begin
            // the gap between frames must last the whole vertical blanking time
            int expect_gap;
            expect_gap = (V_TOT - V_RES) * H_TOT + (H_TOT - H_RES);
            if (min_gap < expect_gap)
                $fatal(1, "FAIL %s: shortest gap between frames %0d clocks, expected at least %0d", NAME, min_gap, expect_gap);
            $display("  %s: %0d frames, gap between frames %0d clocks", NAME, FRAMES, min_gap);
        end else
            $display("  %s: %0d frames with random stalls and a mid-frame reset", NAME, FRAMES);
        done = 1'b1;
    end
endmodule

module tb_video_out;
    logic clk = 1'b0;
    always #20 clk = ~clk;                   // 25 MHz

    logic d0, d1, d2;
    video_out_check #(.NAME("small_random"), .MODE(0), .FRAMES(6))                     c0 (.clk, .done(d0));
    video_out_check #(.NAME("small_vga"),    .MODE(1), .FRAMES(6))                     c1 (.clk, .done(d1));
    video_out_check #(.NAME("full_vga"),     .H_RES(640), .V_RES(480), .MODE(1),
                      .H_TOT(800), .V_TOT(525), .FRAMES(2))                            c2 (.clk, .done(d2));

    initial begin
        wait (d0 && d1 && d2);
        $display("ALL TESTS PASSED: video_out");
        $finish;
    end
    initial begin #100ms; $fatal(1, "FAIL: timeout"); end

    // waveform for the report: ./run_tests.sh with TRACE=1 writes build/<name>/tb_video_out.vcd
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("tb_video_out.vcd");
        $dumpvars(0, tb_video_out);
    end
endmodule
