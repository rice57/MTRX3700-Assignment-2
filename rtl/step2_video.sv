`timescale 1ns/1ps
/*
 *  step2_video.sv -- everything Step 2 puts on the screen, minus the VGA sink, so it can be
 *  simulated: video_out, three picture ROMs, and the colour of each pixel.
 *
 *    pic_sel (SW4-3, as in the final design)  0 piano1   1 piano2   2, 3 test card
 *
 *    overlay = 0   the picture, grey
 *    overlay = 1   the picture with red lines drawn from the counters at every 40th picture column
 *                  and round the edge. The test card has white lines at exactly those places, so
 *                  on screen the lines are pure red only if the picture byte and the raster
 *                  position agree. A white sliver beside a red line = picture one pixel off.
 *
 *  Diagnostics for the LEDs, all in the pixel clock:
 *    frame_blink   toggles every 30 frames: blinks once a second at 60 frames per second
 *    vblank_ok     the last gap between frames lasted at least 1024 clocks (enough for cdc_latch)
 *    vblank_len    length of the last gap between frames, in clocks
 */
module step2_video #(
    parameter int    H_RES   = 640,
    parameter int    V_RES   = 480,
    parameter int    W       = 320,
    parameter int    H       = 240,
    parameter PIC0           = "piano1.hex",
    parameter PIC1           = "piano2.hex",
    parameter PIC2           = "test_card.hex"
) (
    input  logic        clk,                 // pixel clock
    input  logic        reset,
    input  logic        overlay,             // already synchronised to clk
    input  logic [1:0]  pic_sel,             // already synchronised to clk
    // Avalon-ST to the VGA sink
    output logic [29:0] data,
    output logic        sop,
    output logic        eop,
    output logic        valid,
    input  logic        ready,
    // diagnostics
    output logic        vblank,
    output logic        frame_blink,
    output logic        vblank_ok,
    output logic [19:0] vblank_len
);
    localparam int XW = $clog2(H_RES), YW = $clog2(V_RES), AW = $clog2(W * H), PXW = $clog2(W), PYW = $clog2(H);

    logic [XW-1:0] x, x_next;
    logic [YW-1:0] y, y_next;
    logic          advance;
    logic [AW-1:0] addr_b;
    logic [7:0]    grey;

    video_out #(.H_RES(H_RES), .V_RES(V_RES), .W(W), .H(H)) u_video_out (
        .clk, .reset, .ready, .valid, .sop, .eop,
        .x, .y, .x_next, .y_next, .advance, .vblank, .addr_b);

    logic unused_next;                       // x_next, y_next are for debug_views later
    assign unused_next = ^{x_next, y_next};

    // three pictures, all read at the same address; pic_sel picks which byte is shown
    logic [7:0] q0, q1, q2;
    picture_rom #(.W(W), .H(H), .PICTURE(PIC0)) u_rom0 (.clk, .addr(addr_b), .q(q0));
    picture_rom #(.W(W), .H(H), .PICTURE(PIC1)) u_rom1 (.clk, .addr(addr_b), .q(q1));
    picture_rom #(.W(W), .H(H), .PICTURE(PIC2)) u_rom2 (.clk, .addr(addr_b), .q(q2));
    always_comb
        case (pic_sel)
            2'd0:    grey = q0;
            2'd1:    grey = q1;
            default: grey = q2;
        endcase

    // ---- colour of the current pixel ----
    logic [PXW-1:0] px;                      // picture column and row of the current pixel
    logic [PYW-1:0] py;
    assign px = PXW'(x >> 1);
    assign py = PYW'(y >> 1);

    logic on_line;
    assign on_line = (px % 40 == 0) || (px == PXW'(W - 1)) || (py == '0) || (py == PYW'(H - 1));

    logic [7:0] r, g, b;
    always_comb begin
        {r, g, b} = {grey, grey, grey};
        if (overlay && on_line) {r, g, b} = {8'hFF, 8'h00, 8'h00};
    end
    assign data = {r, 2'b00, g, 2'b00, b, 2'b00};

    // ---- diagnostics ----
    logic [19:0] gap;                        // clocks spent in the current gap between frames
    logic [4:0]  frames;
    always_ff @(posedge clk)
        if (reset) begin
            gap <= '0; vblank_len <= '0; vblank_ok <= 1'b0; frames <= '0; frame_blink <= 1'b0;
        end else begin
            if (vblank && !advance)  gap <= (gap == '1) ? gap : gap + 1'b1;
            if (vblank && advance) begin                  // first pixel of a frame taken: gap over
                vblank_len <= gap;
                vblank_ok  <= (gap >= 20'd1024);
                gap        <= '0;
            end
            if (eop && advance) begin
                if (frames == 5'd29) begin frames <= '0; frame_blink <= ~frame_blink; end
                else                       frames <= frames + 1'b1;
            end
        end
endmodule
