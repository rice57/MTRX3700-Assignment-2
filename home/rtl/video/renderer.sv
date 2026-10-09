`timescale 1ns/1ps
/*
 *  renderer.sv -- the pictures the game side draws: view 0 (the game) and view 3 (the key masks).
 *
 *  ---- View 3 (Step 4): the key masks ----
 *  Each of the four lanes found by the partner's key finder is painted in its own colour over its
 *  key, in the shape of the key; everything else is the picture at a quarter brightness, so you
 *  can see that each mask sits exactly on its key.
 *      lane 0 (ee) pink   lane 1 (ah) blue   lane 2 (oo) green   lane 3 (aw) yellow
 *
 *  ---- View 0 (Step 6): the game ----
 *  The picture, and on each lane's key (the same pixels as its mask) the A1 game's state:
 *      no note           the picture (the key as it is)
 *      counting down     the key is lit in the lane's colour, brighter every beat: the colour is
 *                        mixed into the picture w/8 of the way, w = 8 - count (count 7 -> 1/8,
 *                        count 1 -> 7/8), and the count is drawn on the key in black
 *      hit window        the key turns RED: sing this lane's vowel now
 *      after a hit       the key flashes GREEN (~300 ms), or GOLD for a perfect
 *  and, in a black box at the top right, the score (00-99) in large digits and the multiplier
 *  (x1 grey, x2 yellow, x4 orange). All the digits use A1's seven_seg table, drawn by digit_glyph.
 *  With GAME_VIEW = 0 (Step 4's build) view 0 is the plain picture.
 *
 *  Which pixels belong to lane l:
 *      lane_x0[l] <= x/2 < lane_x1[l]        (picture columns; the end is exclusive)
 *      key_px = 1                            (the pixel is on a key: video_side's key_mask, the
 *                                             bright run through the reference row of that column)
 *  and only while lanes_valid is 1. So a mask covers its whole white key (the narrow part between
 *  the black keys as well as the wide part below them) and stops at the gaps and the black keys.
 *  The lanes come from cdc_latch, which changes them only in
 *  vertical blanking, so a frame never shows half of one result and half of the next.
 *
 *  Timing: purely combinational from x, y, grey, key_px and the game state. grey and key_px already
 *  belong to the current x, y (video_out reads the picture, and key_mask its RAM, one clock ahead),
 *  so the colours need no extra delay
 *  and stay aligned with sop / eop / valid. The game state is in the same (pixel) clock domain.
 */
module renderer #(
    parameter int H_RES   = 640,
    parameter int V_RES   = 480,
    parameter int W       = 320,
    parameter int H       = 240,
    parameter int NL      = 4,
    parameter bit GAME_VIEW = 1'b1,          // 0: view 0 is the plain picture (Step 4)
    // the countdown digit on a lit key: KEY_DW x KEY_DH, top row KEY_DY (screen), centred on the key
    parameter int KEY_DW  = 20,
    parameter int KEY_DH  = 36,
    parameter int KEY_DT  = 4,
    parameter int KEY_DY  = 341,
    // the score box (screen pixels, end exclusive)
    parameter int BOX_X0  = 520,
    parameter int BOX_X1  = 632,
    parameter int BOX_Y0  = 8,
    parameter int BOX_Y1  = 68
) (
    input  logic [$clog2(H_RES)-1:0]   x,
    input  logic [$clog2(V_RES)-1:0]   y,
    input  logic [7:0]                 grey,          // picture at x/2, y/2
    input  logic                       key_px,        // pixel x/2, y/2 is on a key (video_side)
    input  logic                       lanes_valid,
    input  logic [NL*$clog2(W)-1:0]    lane_x0,       // picture columns, lane 0 in the low bits
    input  logic [NL*$clog2(W)-1:0]    lane_x1,       // exclusive end
    // the game (piano_tiles_game, pixel clock); lane l in bit [l] / [4l +: 4]
    input  logic [4*NL-1:0]            lane_digit,    // countdown (0 in the hit window)
    input  logic [NL-1:0]              lane_blank,    // 1 = no note
    input  logic [NL-1:0]              lane_window,   // 1 = hit window open (at most one lane)
    input  logic [NL-1:0]              hit_flash,     // ~300 ms after a hit or a perfect
    input  logic [NL-1:0]              perfect_flash, // ~300 ms after a perfect
    input  logic [3:0]                 score_tens,
    input  logic [3:0]                 score_ones,
    input  logic [1:0]                 mult_state,    // 00 x1, 01 x2, 10 x4
    output logic [23:0]                rgb_game,      // view 0
    output logic [23:0]                rgb_masks,     // view 3
    output logic [NL-1:0]              in_lane        // which lane the current pixel is in (one-hot or 0)
);
    localparam int XW = $clog2(W), SXW = $clog2(H_RES), SYW = $clog2(V_RES);

    // mask colours, {R, G, B} (a case, not an array constant: Quartus 18.1 is unreliable with
    // unpacked-array parameters)
    function automatic logic [23:0] colour(input int l);
        case (l % 4)
            0:       return 24'hF0A0A0;      // pink   (ee)
            1:       return 24'hA0C8F0;      // blue   (ah)
            2:       return 24'hA0E0B0;      // green  (oo)
            default: return 24'hF0DCA0;      // yellow (aw)
        endcase
    endfunction
    // the lit-key colours: the same four hues, saturated so they show on a white key
    function automatic logic [23:0] note_colour(input int l);
        case (l % 4)
            0:       return 24'hFF40C0;      // magenta (ee)
            1:       return 24'h3080FF;      // blue    (ah)
            2:       return 24'h20C040;      // green   (oo)
            default: return 24'hFFA000;      // amber   (aw)
        endcase
    endfunction
    localparam logic [23:0] RED    = 24'hFF2020;   // hit window
    localparam logic [23:0] GREEN  = 24'h40FF40;   // hit flash
    localparam logic [23:0] GOLD   = 24'hFFD700;   // perfect flash
    localparam logic [23:0] WHITE  = 24'hFFFFFF;
    localparam logic [23:0] BORDER = 24'h808080;

    logic [XW-1:0] px;                       // picture column of the current pixel
    assign px = XW'(x >> 1);

    always_comb
        for (int l = 0; l < NL; l++)
            in_lane[l] = lanes_valid && key_px
                      && (px >= lane_x0[l*XW +: XW]) && (px < lane_x1[l*XW +: XW]);

    // ---- view 3: lane colours over the picture at quarter brightness ----
    logic [7:0] dim;
    assign dim = grey >> 2;
    always_comb begin
        rgb_masks = {dim, dim, dim};
        for (int l = 0; l < NL; l++)
            if (in_lane[l]) rgb_masks = colour(l);
    end

    // ======================= view 0: the game =======================

    // ---- the lane this pixel is on, and that lane's state ----
    logic [1:0]  ln;                         // lane index (valid when |in_lane)
    logic [3:0]  cnt;
    logic        blank_l, window_l, hit_l, perf_l;
    logic [10:0] centre;                     // the key's centre column on the screen: x0 + x1
    always_comb begin
        ln = '0;
        for (int l = 0; l < NL; l++)
            if (in_lane[l]) ln = 2'(l);
        cnt      = lane_digit[4*ln +: 4];
        blank_l  = lane_blank[ln];
        window_l = lane_window[ln];
        hit_l    = hit_flash[ln];
        perf_l   = perfect_flash[ln];
        centre   = 11'(lane_x0[ln*XW +: XW]) + 11'(lane_x1[ln*XW +: XW]);
    end

    // ---- brightness: w/8 of the lane colour, w = 8 - count, count 7 or more -> 1 ----
    logic [3:0] w;
    assign w = (cnt >= 4'd7) ? 4'd1 : 4'd8 - cnt;

    function automatic logic [7:0] mix(input logic [7:0] g, input logic [7:0] c, input logic [3:0] wt);
        logic [11:0] s;
        s = 12'(g) * 12'(4'd8 - wt) + 12'(c) * 12'(wt);
        return 8'(s >> 3);                   // / 8 (at most 255 * 8 = 2040: fits in 8 bits after)
    endfunction

    logic [23:0] nc, lit;
    assign nc  = note_colour(int'(ln));
    assign lit = {mix(grey, nc[23:16], w), mix(grey, nc[15:8], w), mix(grey, nc[7:0], w)};

    // ---- the countdown digit on the lit key ----
    logic [6:0] seg_key;
    logic       on_key_digit;
    seven_seg u_seg_key (.bcd(cnt), .blank(1'b0), .segments(seg_key));
    digit_glyph #(.WD(KEY_DW), .HD(KEY_DH), .T(KEY_DT)) u_key_digit (
        .dx(12'(x) - 12'(centre) + 12'(KEY_DW / 2)),
        .dy(12'(y) - 12'(KEY_DY)),
        .seg_n(seg_key), .on(on_key_digit));

    // ---- the score box ----
    localparam int TX = BOX_X0 + 10, OX = BOX_X0 + 40, SY = BOX_Y0 + 8;    // score digits 24 x 44
    localparam int XX = BOX_X0 + 72, XY = BOX_Y0 + 38;                     // the 'x', 10 x 10
    localparam int MX = BOX_X0 + 86, MY = BOX_Y0 + 28;                     // multiplier digit 12 x 20
    logic in_box, on_border;
    assign in_box    = (x >= SXW'(BOX_X0)) && (x < SXW'(BOX_X1)) && (y >= SYW'(BOX_Y0)) && (y < SYW'(BOX_Y1));
    assign on_border = (x < SXW'(BOX_X0 + 2)) || (x >= SXW'(BOX_X1 - 2)) || (y < SYW'(BOX_Y0 + 2)) || (y >= SYW'(BOX_Y1 - 2));

    logic [6:0] seg_tens, seg_ones, seg_mult;
    logic       on_tens, on_ones, on_mult, on_x;
    logic [3:0] mult_digit;
    assign mult_digit = (mult_state == 2'b10) ? 4'd4 : (mult_state == 2'b01) ? 4'd2 : 4'd1;
    seven_seg u_seg_tens (.bcd(score_tens), .blank(1'b0), .segments(seg_tens));
    seven_seg u_seg_ones (.bcd(score_ones), .blank(1'b0), .segments(seg_ones));
    seven_seg u_seg_mult (.bcd(mult_digit), .blank(1'b0), .segments(seg_mult));
    digit_glyph #(.WD(24), .HD(44), .T(4)) u_tens (
        .dx(12'(x) - 12'(TX)), .dy(12'(y) - 12'(SY)), .seg_n(seg_tens), .on(on_tens));
    digit_glyph #(.WD(24), .HD(44), .T(4)) u_ones (
        .dx(12'(x) - 12'(OX)), .dy(12'(y) - 12'(SY)), .seg_n(seg_ones), .on(on_ones));
    digit_glyph #(.WD(12), .HD(20), .T(3)) u_mult (
        .dx(12'(x) - 12'(MX)), .dy(12'(y) - 12'(MY)), .seg_n(seg_mult), .on(on_mult));

    // the 'x': two diagonals, 2 pixels thick, in a 10 x 10 box
    logic signed [11:0] ex, ey, d1, d2;
    assign ex = 12'(x) - 12'(XX);
    assign ey = 12'(y) - 12'(XY);
    assign d1 = ex - ey;
    assign d2 = ex + ey - 12'sd9;
    assign on_x = (ex >= 0) && (ex < 12'sd10) && (ey >= 0) && (ey < 12'sd10)
               && ((d1 >= -12'sd1 && d1 <= 12'sd0) || (d2 >= -12'sd1 && d2 <= 12'sd0));

    logic [23:0] mult_colour;
    assign mult_colour = (mult_state == 2'b10) ? 24'hFF6000 :
                         (mult_state == 2'b01) ? 24'hFFD000 : 24'hA0A0A0;

    // ---- view 0, in priority order ----
    always_comb begin
        rgb_game = {grey, grey, grey};
        if (GAME_VIEW) begin
            if (in_box) begin
                if (on_border)               rgb_game = BORDER;
                else if (on_tens || on_ones) rgb_game = WHITE;
                else if (on_x || on_mult)    rgb_game = mult_colour;
                else                         rgb_game = 24'h000000;
            end else if (|in_lane) begin
                if (perf_l)                  rgb_game = GOLD;
                else if (hit_l)              rgb_game = GREEN;
                else if (window_l)           rgb_game = RED;
                else if (!blank_l)           rgb_game = on_key_digit ? 24'h000000 : lit;
            end
        end
    end
endmodule
