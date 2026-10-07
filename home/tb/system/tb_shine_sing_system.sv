`timescale 1ns/1ps
/*
 *  tb_shine_sing_system.sv -- whole-system test of shine_sing_top (the A2 top level), through its ports only.
 *
 *  Around the DUT: CLOCK_50, KEY and SW; the WM8731 model (rtl/sim/wm8731_model.sv) as codec and microphone,
 *  wired to the codec pins (it is configured over I2C by the DUT itself, then makes BCLK / ADCLRC / ADCDAT from
 *  the DUT's AUD_XCK); and the VGA pins, read by this bench's own monitor (the controller is rtl/sim/vga_sink_model.sv).
 *  The PLLs are the real adc_pll.v / i2c_pll.v with the ALTPLL model (rtl/sim/altpll.v) and video_pll's stand-in.
 *
 *  What happens (piano1, Sobel, view 0 = the game):
 *    1. The microphone is quiet (+-15 LSB). The video side finds the four keys; the game starts. The bench
 *       watches the key of lane TEST_VOWEL on the VGA pins (a pixel in the middle of the key, row 330) and waits
 *       for it to turn red (its hit window is open). HEX2 must be dark (gate shut).
 *    2. It then "sings": data/test_waveform.hex (984 Hz, about -24 dBFS) looped into the codec. The gate opens,
 *       the audio side sends one vowel event (audio_to_game), and the game must score it: the key turns green
 *       (hit) or gold (perfect). No lane may flash before the singing starts, and no other lane may flash.
 *    3. 450 ms after the singing began, the displays are checked against the tone itself: HEX5-3 = 084
 *       (984 Hz x 1024 / 12000), HEX2 = the vowel, LEDR = the envelope bar and HEX1-0 = the level (both from
 *       the .hex file, as in tb_audio_side).
 *    Throughout: every VGA frame has exactly 640 x 480 active pixels, and at least 5 complete frames are seen.
 *
 *  The classifier's decision is replaced by TEST_VOWEL (audio_side's simulation hook): a tone is not a vowel and
 *  the real templates come from recordings, so whether the real classifier names the right vowel is not tested
 *  here (tb_audio_side checks its enable and its rejections). The game runs fast: a 0.2 s beat, notes that
 *  count down 1 beat, CONFIRM = 1, so one run is about one second of simulated time.
 */
module tb_shine_sing_system;
    import wm8731_pkg::*;

    localparam int TEST_VOWEL = 0;                     // the lane that is "sung": lane 0 = ee
    localparam int NSamples   = 1024;
    localparam int FRAME_PX   = 640 * 480;
    localparam int KEY_Y      = 330;                   // a row inside the keys, above the countdown digit
    localparam realtime SETTLE = 450_000_000.0;        // ns from the start of the singing to the display checks

    // ---------------------------------------------------------------- the board around the DUT
    logic        CLOCK_50 = 1'b0;
    always #10 CLOCK_50 = ~CLOCK_50;
    logic [3:0]  KEY = 4'b1110;                        // KEY0 held (reset), released below
    logic [9:0]  SW  = 10'b00_0010_0000;               // SW5 = Sobel; view 0, picture 0
    logic [9:0]  LEDR;
    logic [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    logic [7:0]  VGA_R, VGA_G, VGA_B;
    logic        VGA_CLK, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N;
    logic        AUD_ADCDAT, AUD_ADCLRCK, AUD_BCLK, AUD_XCK, FPGA_I2C_SCLK;
    wire         FPGA_I2C_SDAT;
    pullup (FPGA_I2C_SDAT);                            // the pull-up resistor on the open-drain I2C bus

    shine_sing_top #(
        .CONFIRM(1), .CLKS_PER_TICK(5_000_000), .CLKS_PER_PULSE(3_000_000), .PERFECT_CYCLES(2_500_000),
        .EASY_MIN(4'd1), .EASY_MAX(4'd1), .TEST_VOWEL(TEST_VOWEL)
    ) dut (.*);

    // ---------------------------------------------------------------- codec + microphone
    logic [15:0] wave [0:NSamples-1];
    initial $readmemh("data/test_waveform.hex", wave);

    logic singing = 1'b0;
    int   idx = 0, tone_i = 0;
    logic frame_start;
    logic signed [23:0] adc_left;

    function automatic logic signed [15:0] quiet(input int n);          // +-15 LSB of noise
        return 16'(((32'(n) * 32'd1103515245 + 32'd12345) >> 16) % 32'd31) - 16'sd15;
    endfunction
    assign adc_left = {singing ? $signed(wave[tone_i]) : quiet(idx), 8'h00};

    always @(posedge frame_start) begin
        @(negedge AUD_BCLK);
        idx <= idx + 1;
        if (singing) tone_i <= (tone_i + 1) % NSamples;
    end

    wm8731_model #(.VERBOSE(0), .MCLK_HZ(18_432_000)) codec (
        .i2c_scl(FPGA_I2C_SCLK), .i2c_sda(FPGA_I2C_SDAT),
        .xck(AUD_XCK), .bclk(AUD_BCLK), .adclrc(AUD_ADCLRCK), .adcdat(AUD_ADCDAT), .daclrc(), .dacdat(1'b0),
        .adc_left(adc_left), .adc_right(24'sd0), .frame_start(frame_start),
        .dac_left(), .dac_right(), .dac_valid());

    // ---------------------------------------------------------------- expected displays, from the .hex file
    real mean_abs, db_true;
    int  e_true;
    initial begin
        #1;
        mean_abs = 0.0;
        for (int i = 0; i < NSamples; i++) mean_abs += ($signed(wave[i]) < 0) ? -$signed(wave[i]) : $signed(wave[i]);
        mean_abs = mean_abs / NSamples;
        db_true  = 20.0 * $log10(mean_abs);
        e_true   = $rtoi($floor($ln(mean_abs) / $ln(2.0)));
    end

    // 7-segment pattern (active low) back to a digit; -1 for dark or anything else
    function automatic int digit_of(input logic [6:0] s);
        case (s)
            7'b1000000: return 0;  7'b1111001: return 1;  7'b0100100: return 2;  7'b0110000: return 3;
            7'b0011001: return 4;  7'b0010010: return 5;  7'b0000010: return 6;  7'b1111000: return 7;
            7'b0000000: return 8;  7'b0010000: return 9;  default:     return -1;
        endcase
    endfunction

    // ---------------------------------------------------------------- the VGA pins: frames and the keys
    // key l is picture columns b[l]..b[l+1]-1 (piano1, Sobel; tb_key_results); the pixel is 12 right of its middle
    int b [0:4] = '{61, 96, 131, 165, 199};
    int key_x [0:3];
    initial for (int l = 0; l < 4; l++) key_x[l] = b[l] + b[l+1] + 12;

    localparam logic [23:0] RED = 24'hFF2020, GREEN = 24'h40FF40, GOLD = 24'hFFD700;   // game_view_model.svh

    int  xs = 0, ys = 0, npix = 0, frames_ok = 0;
    logic vs_q = 1'b1;
    bit  red_seen [0:3], hit_seen [0:3];
    realtime sing_t0 = 0.0;
    initial for (int l = 0; l < 4; l++) begin red_seen[l] = 1'b0; hit_seen[l] = 1'b0; end

    always @(posedge VGA_CLK) begin
        if (VGA_BLANK_N) begin
            if (ys == KEY_Y)
                for (int l = 0; l < 4; l++)
                    if (xs == key_x[l]) begin
                        logic [23:0] c;
                        c = {VGA_R, VGA_G, VGA_B};
                        if (c == RED) begin
                            red_seen[l] = 1'b1;
                            if (l == TEST_VOWEL && !singing) begin
                                if (HEX2 !== 7'b1111111)
                                    $fatal(1, "HEX2 = %b while the microphone is quiet (the gate is shut): must be dark", HEX2);
                                singing = 1'b1;
                                sing_t0 = $realtime;
                            end
                        end
                        if (c == GREEN || c == GOLD) begin
                            if (!singing)
                                $fatal(1, "lane %0d flashed a hit before anything was sung (t = %0t)", l, $time);
                            if (l != TEST_VOWEL)
                                $fatal(1, "lane %0d was hit, but the vowel sent was lane %0d", l, TEST_VOWEL);
                            hit_seen[l] = 1'b1;
                        end
                    end
            xs++; npix++;
        end else if (xs != 0) begin
            xs = 0; ys++;
        end
        if (vs_q && !VGA_VS) begin                         // VS falls: a frame has just been drawn
            if (npix != 0) begin
                if (npix != FRAME_PX) $fatal(1, "VGA frame %0d had %0d active pixels, expected %0d", frames_ok, npix, FRAME_PX);
                frames_ok++;
            end
            npix = 0; ys = 0; xs = 0;
        end
        vs_q = VGA_VS;
    end

    // ---------------------------------------------------------------- run
    initial begin
        repeat (50) @(negedge CLOCK_50);
        KEY[0] = 1'b1;                                     // release the reset

        wait (singing);
        $display("lane %0d's hit window opened at %0t (HEX2 dark); singing from now", TEST_VOWEL, $time);
        wait (hit_seen[TEST_VOWEL]);
        $display("lane %0d hit %0.0f ms after the singing began", TEST_VOWEL, ($realtime - sing_t0) / 1.0e6);

        #(SETTLE - ($realtime - sing_t0));
        begin
            int peak, db;
            peak = 100 * digit_of(HEX5) + 10 * digit_of(HEX4) + digit_of(HEX3);
            db   = 10 * digit_of(HEX1) + digit_of(HEX0);
            $display("while singing: HEX5-3 = %0d, HEX2 = %0d, HEX1-0 = %0d dB (20 log10 mean|x| = %0.2f), LEDR = %b, %0d VGA frames so far",
                     peak, digit_of(HEX2), db, db_true, LEDR, frames_ok);
            if (digit_of(HEX5) < 0 || digit_of(HEX4) < 0 || digit_of(HEX3) < 0 || peak != 84)
                $fatal(1, "HEX5-3 shows %0d, expected the peak bin 84", peak);
            if (digit_of(HEX2) != TEST_VOWEL)
                $fatal(1, "HEX2 shows %0d, expected the vowel %0d", digit_of(HEX2), TEST_VOWEL);
            if (digit_of(HEX1) < 0 || digit_of(HEX0) < 0 || real'(db) > db_true + 1.0 || real'(db) < db_true - 2.23 - 1.0)
                $fatal(1, "HEX1-0 shows %0d dB, expected %0.2f - 2.23 .. %0.2f (+-1)", db, db_true, db_true);
            for (int i = 0; i < 10; i++)
                if (LEDR[i] !== (e_true >= 6 + i)) $fatal(1, "LEDR = %b, expected LEDs 0..%0d lit", LEDR, e_true - 6);
        end
        for (int l = 0; l < 4; l++)
            if (l != TEST_VOWEL && hit_seen[l]) $fatal(1, "lane %0d was hit", l);
        if (frames_ok < 5) $fatal(1, "only %0d complete VGA frames", frames_ok);
        $display("ALL TESTS PASSED: shine_sing_system");
        $finish;
    end

    // Phase timeouts, so a broken design stops after about a second of simulated time, not 2.5 s.
    // The hit window opens at about 0.43 s; the vowel arrives within one 85 ms audio frame of the singing.
    initial begin
        #(64'd900_000_000);
        if (!singing)
            $fatal(1, "lane %0d never turned red within 0.9 s (VGA frames so far: %0d; red seen on lanes %b%b%b%b): the keys were not found, or the game did not start",
                   TEST_VOWEL, frames_ok, red_seen[3], red_seen[2], red_seen[1], red_seen[0]);
    end
    initial begin
        wait (singing);
        #(64'd300_000_000);
        if (!hit_seen[TEST_VOWEL])
            $fatal(1, "lane %0d was not hit within 0.3 s of the singing (its window is 0.2 s): the vowel did not reach the game, or the gate never opened (HEX2 = %0d, HEX1-0 = %0d%0d)",
                   TEST_VOWEL, digit_of(HEX2), digit_of(HEX1), digit_of(HEX0));
    end
    initial begin
        #(64'd2_500_000_000);
        $fatal(1, "timeout: %0d VGA frames, lane %0d red seen = %b, singing = %b, hit = %b",
               frames_ok, TEST_VOWEL, red_seen[TEST_VOWEL], singing, hit_seen[TEST_VOWEL]);
    end
endmodule
