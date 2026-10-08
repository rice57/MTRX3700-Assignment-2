// game_view_model.svh -- the testbenches' own description of view 0 (the game), written from the
// Step 6 rules, not from the RTL. Included by tb_renderer.sv and tb_step6_video.sv.
//
//   gv_digit_on   is screen pixel (dx, dy) of a WD x HD x T seven-segment digit lit? The lit bars
//                 of each digit are spelled out as letters (a top, b top right, c bottom right,
//                 d bottom, e bottom left, f top left, g middle), like a HEX display.
//   gv_pixel      the expected colour of view 0 at screen (sx, sy). kp says whether that pixel is on a
//                 key (the renderer's key_px input, which comes from the key shape); a pixel belongs to
//                 lane l when kp is 1 and its picture column is in bnd[l] .. bnd[l+1]-1.

function automatic string gv_segments(input int d);
    case (d)
        0: return "abcdef";   1: return "bc";      2: return "abdeg";   3: return "abcdg";
        4: return "bcfg";     5: return "acdfg";   6: return "acdefg";  7: return "abc";
        8: return "abcdefg";  9: return "abcdfg";  default: return "";
    endcase
endfunction

function automatic bit gv_digit_on(input int dx, dy, wd, hd, t, d);
    string s;
    bit on;
    if (dx < 0 || dy < 0 || dx >= wd || dy >= hd) return 0;
    s = gv_segments(d);
    on = 0;
    for (int i = 0; i < s.len(); i++)
        case (s[i])
            "a": on |= dy < t;
            "b": on |= dx >= wd - t && dy < hd / 2;
            "c": on |= dx >= wd - t && dy >= hd / 2;
            "d": on |= dy >= hd - t;
            "e": on |= dx < t && dy >= hd / 2;
            "f": on |= dx < t && dy < hd / 2;
            "g": on |= dy >= (hd - t) / 2 && dy < (hd - t) / 2 + t;
            default: ;
        endcase
    return on;
endfunction

function automatic logic [7:0] gv_mix(input int g, c, w);
    return 8'((g * (8 - w) + c * w) / 8);
endfunction

function automatic logic [23:0] gv_note_colour(input int l);
    case (l)
        0: return 24'hFF40C0;  1: return 24'h3080FF;  2: return 24'h20C040;  default: return 24'hFFA000;
    endcase
endfunction

// bnd[0..4]: lane l is picture columns bnd[l] .. bnd[l+1]-1; digit[l] / blank / window / flashes per lane
function automatic logic [23:0] gv_pixel(input int sx, sy, input logic [7:0] g, input bit lanes_ok, input bit kp,
                                         input int bnd [0:4], input int digit [0:3],
                                         input bit blank [0:3], input bit window [0:3],
                                         input bit hitf [0:3], input bit perff [0:3],
                                         input int tens, ones, mcode);
    int px, lane, mult, w;
    logic [23:0] nc, mc;
    // ---- the score box: x 520..631, y 8..67, 2-pixel grey border ----
    if (sx >= 520 && sx < 632 && sy >= 8 && sy < 68) begin
        if (sx < 522 || sx >= 630 || sy < 10 || sy >= 66) return 24'h808080;
        if (gv_digit_on(sx - 530, sy - 16, 24, 44, 4, tens)) return 24'hFFFFFF;
        if (gv_digit_on(sx - 560, sy - 16, 24, 44, 4, ones)) return 24'hFFFFFF;
        mult = (mcode == 2) ? 4 : (mcode == 1) ? 2 : 1;
        mc   = (mult == 4) ? 24'hFF6000 : (mult == 2) ? 24'hFFD000 : 24'hA0A0A0;
        // the 'x': 10 x 10 at (592, 46), the two diagonals 2 pixels thick
        if (sx >= 592 && sx < 602 && sy >= 46 && sy < 56) begin
            int ex, ey;
            ex = sx - 592; ey = sy - 46;
            if ((ex - ey == 0) || (ex - ey == -1) || (ex + ey == 9) || (ex + ey == 8)) return mc;
        end
        if (gv_digit_on(sx - 606, sy - 36, 12, 20, 3, mult)) return mc;
        return 24'h000000;
    end
    // ---- the keys ----
    px = sx / 2;
    lane = -1;
    if (lanes_ok && kp)
        for (int l = 0; l < 4; l++)
            if (px >= bnd[l] && px < bnd[l+1]) lane = l;
    if (lane < 0 || blank[lane] && !hitf[lane] && !perff[lane]) return {g, g, g};
    if (perff[lane])  return 24'hFFD700;                        // gold
    if (hitf[lane])   return 24'h40FF40;                        // green
    if (window[lane]) return 24'hFF2020;                        // red
    // counting down: the count in black, centred on the key, rows 341..376
    if (gv_digit_on(sx - (bnd[lane] + bnd[lane+1]) + 10, sy - 341, 20, 36, 4, digit[lane])) return 24'h000000;
    w  = (digit[lane] >= 7) ? 1 : 8 - digit[lane];
    nc = gv_note_colour(lane);
    return {gv_mix(int'(g), int'(nc[23:16]), w), gv_mix(int'(g), int'(nc[15:8]), w), gv_mix(int'(g), int'(nc[7:0]), w)};
endfunction
