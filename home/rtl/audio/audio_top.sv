`timescale 1ns/1ps
/*
 *  audio_top.sv -- audio-only board top for bring-up (Task 6). Not the A2 top level (that is Audrey's).
 *
 *      adc_pll     CLOCK_50 -> 18.432 MHz fft_clk, also AUD_XCK (the codec then makes BCLK = XCK / 6)
 *      i2c divider CLOCK_50 / 2500 -> 20 kHz i2c_clk for the codec set-up (a counter: i2c_pll cannot reach 20 kHz)
 *      audio_side  everything audio; all its outputs are in fft_clk
 *
 *  Board:
 *    KEY0     reset (held in reset until adc_pll locks); synchronised into fft_clk here
 *    HEX5-3   peak FFT bin 0..511       HEX1-0  level in dB 0..99
 *    HEX2     the vowel 0 ee, 1 ah, 2 oo, 3 aw; dark unless voice_active && !reject (a shut gate does not
 *             clear the classifier's result, so blank on the gate and reject, never on result alone)
 *    LEDR9-0  envelope bar, 6 dB per LED
 *  The displays are driven from fft_clk registers (bcd_encoder reads are registered).
 */
module audio_top (
    input  logic       CLOCK_50,
    input  logic [3:0] KEY,
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    output logic [9:0] LEDR,
    input  logic       AUD_ADCDAT,
    input  logic       AUD_ADCLRCK,
    input  logic       AUD_BCLK,
    output logic       AUD_XCK,
    output logic       FPGA_I2C_SCLK,
    inout  wire        FPGA_I2C_SDAT
);
    // ---------------------------------------------------------------- clocks (instance names match audio_top.sdc)
    logic fft_clk, fft_locked, i2c_clk;
    adc_pll adc_pll_u (.areset(1'b0), .inclk0(CLOCK_50), .c0(fft_clk), .locked(fft_locked));
    // i2c_pll cannot make 20 kHz on Cyclone V (the fitter builds 1.17 MHz, above the WM8731's 526 kHz I2C limit).
    // Divide CLOCK_50 instead: toggle every 1250 cycles -> 50 MHz / 2500 = 20 kHz.
    logic [10:0] i2c_div   = '0;
    logic        i2c_clk_r = 1'b0;
    always_ff @(posedge CLOCK_50) begin
        if (i2c_div == 11'd1249) begin i2c_div <= '0; i2c_clk_r <= ~i2c_clk_r; end
        else                           i2c_div <= i2c_div + 1'b1;
    end
    assign i2c_clk = i2c_clk_r;
    assign AUD_XCK = fft_clk;

    // ---------------------------------------------------------------- reset: KEY0 (active low) or PLL not locked
    logic reset_f;
    synchroniser u_sync_reset (.clk(fft_clk), .x(~KEY[0] | ~fft_locked), .y(reset_f));

    // ---------------------------------------------------------------- audio
    logic [9:0]  peak_k;
    logic        voice_active;
    logic [6:0]  level_db;
    logic [9:0]  led_bar;
    logic [1:0]  result;
    logic        reject;
    audio_side #(.W(16), .NSamples(1024)) u_audio (
        .fft_clk(fft_clk), .reset_f(reset_f), .i2c_clk(i2c_clk),
        .AUD_BCLK(AUD_BCLK), .AUD_ADCLRCK(AUD_ADCLRCK), .AUD_ADCDAT(AUD_ADCDAT),
        .FPGA_I2C_SCLK(FPGA_I2C_SCLK), .FPGA_I2C_SDAT(FPGA_I2C_SDAT),
        .peak_k(peak_k), .peak_valid(), .mag(), .mag_valid(),
        .voice_active(voice_active), .level_db(level_db), .led_bar(led_bar), .level_updated(),
        .result(result), .confidence(), .reject(reject), .result_valid());

    // ---------------------------------------------------------------- displays
    // peak_k is always < 512 (fft_find_peak ignores the mirrored half), so 9 bits address the BCD table:
    // 3 digits x 512 entries x 4 bits = 6,144 memory bits.
    logic [11:0] peak_bcd;
    logic [7:0]  db_bcd;
    bcd_encoder #(.NUM_DIGITS(3), .VALUE_WIDTH(9)) u_bcd_peak (.clk(fft_clk), .value(peak_k[8:0]), .digits(peak_bcd));
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_db   (.clk(fft_clk), .value(level_db),    .digits(db_bcd));

    // DEBUG (temporary): while KEY1 is held the HEX show the I2C monitor counts (see the monitor below):
    //   HEX5-4 START conditions seen    HEX3-2 complete writes (data byte ACKed)    HEX1-0 NACKed bytes
    logic [7:0] dbg_starts_bcd, dbg_wr_bcd, dbg_nacks_bcd;
    seven_seg u_hex5 (.bcd(KEY[1] ? peak_bcd[11:8] : dbg_starts_bcd[7:4]), .blank(1'b0), .segments(HEX5));
    seven_seg u_hex4 (.bcd(KEY[1] ? peak_bcd[7:4]  : dbg_starts_bcd[3:0]), .blank(1'b0), .segments(HEX4));
    seven_seg u_hex3 (.bcd(KEY[1] ? peak_bcd[3:0]  : dbg_wr_bcd[7:4]),     .blank(1'b0), .segments(HEX3));
    seven_seg u_hex1 (.bcd(KEY[1] ? db_bcd[7:4]    : dbg_nacks_bcd[7:4]),  .blank(1'b0), .segments(HEX1));
    seven_seg u_hex0 (.bcd(KEY[1] ? db_bcd[3:0]    : dbg_nacks_bcd[3:0]),  .blank(1'b0), .segments(HEX0));

    seven_seg u_hex2 (.bcd(KEY[1] ? {2'b00, result} : dbg_wr_bcd[3:0]),
                      .blank(KEY[1] ? (!voice_active || reject) : 1'b0), .segments(HEX2));

    // ---------------------------------------------------------------- DEBUG (temporary): hold KEY1 to see what is alive
    //   LEDR9 blinks    AUD_BCLK running        (codec configured, in master mode)
    //   LEDR8 blinks    AUD_ADCLRCK frames      (48 kHz)
    //   LEDR7 flickers  AUD_ADCDAT carries data
    //   LEDR6 on        adc_pll locked
    //   LEDR5 blinks    i2c_clk running         (codec set-up clock)
    //   LEDR4 on        fft_clk domain held in reset
    logic [21:0] dbg_bclk_cnt = '0;
    logic [15:0] dbg_lrck_cnt = '0;
    logic        dbg_lrck_q = 1'b0, dbg_dat_q = 1'b0;
    always_ff @(posedge AUD_BCLK) begin
        dbg_bclk_cnt <= dbg_bclk_cnt + 1'b1;
        dbg_lrck_q   <= AUD_ADCLRCK;
        dbg_dat_q    <= AUD_ADCDAT;
        if (AUD_ADCLRCK && !dbg_lrck_q) dbg_lrck_cnt <= dbg_lrck_cnt + 1'b1;
    end
    logic [14:0] dbg_i2c_cnt = '0;
    always_ff @(posedge i2c_clk) dbg_i2c_cnt <= dbg_i2c_cnt + 1'b1;

    // I2C monitor (CLOCK_50): watches the codec bus at the pins
    //   LEDR3 on  bus still busy (SCL toggled in the last 0.3 s; set-up should finish in ~20 ms)
    //   LEDR2 on  the codec acknowledged at least one byte
    //   LEDR1 on  the codec refused (NACKed) at least one byte
    //   LEDR0 on  11 or more complete, acknowledged register writes
    logic [2:0]  dbg_scl_s = '1, dbg_sda_s = '1;
    logic [23:0] dbg_scl_quiet = '0;
    logic [4:0]  dbg_bitn = '0;
    logic [3:0]  dbg_writes = '0;
    logic        dbg_ack_seen = 1'b0, dbg_nack_seen = 1'b0;
    logic [6:0]  dbg_starts = '0, dbg_wr_cnt = '0, dbg_nacks = '0;
    always_ff @(posedge CLOCK_50) begin
        dbg_scl_s <= {dbg_scl_s[1:0], FPGA_I2C_SCLK};
        dbg_sda_s <= {dbg_sda_s[1:0], FPGA_I2C_SDAT};
        if (!dbg_scl_s[1])            dbg_scl_quiet <= '0;
        else if (dbg_scl_quiet != '1) dbg_scl_quiet <= dbg_scl_quiet + 1'b1;
        if (dbg_scl_s[1] && dbg_scl_s[2] && !dbg_sda_s[1] && dbg_sda_s[2])       // START: SDA falls while SCL high
        begin
            dbg_bitn <= '0;
            if (dbg_starts != 7'd99) dbg_starts <= dbg_starts + 1'b1;
        end
        else if (dbg_scl_s[1] && !dbg_scl_s[2]) begin                           // SCL rising edge: one bit
            dbg_bitn <= dbg_bitn + 1'b1;
            if (dbg_bitn == 5'd8 || dbg_bitn == 5'd17 || dbg_bitn == 5'd26) begin // the three ACK clocks
                if (dbg_sda_s[1]) begin
                    dbg_nack_seen <= 1'b1;
                    if (dbg_nacks != 7'd99) dbg_nacks <= dbg_nacks + 1'b1;
                end else begin
                    dbg_ack_seen <= 1'b1;
                    if (dbg_bitn == 5'd26 && dbg_writes != '1) dbg_writes <= dbg_writes + 1'b1;
                    if (dbg_bitn == 5'd26 && dbg_wr_cnt != 7'd99) dbg_wr_cnt <= dbg_wr_cnt + 1'b1;
                end
            end
        end
    end

    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_dbg_s (.clk(CLOCK_50), .value(dbg_starts), .digits(dbg_starts_bcd));
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_dbg_w (.clk(CLOCK_50), .value(dbg_wr_cnt), .digits(dbg_wr_bcd));
    bcd_encoder #(.NUM_DIGITS(2), .VALUE_WIDTH(7)) u_bcd_dbg_n (.clk(CLOCK_50), .value(dbg_nacks),  .digits(dbg_nacks_bcd));

    logic [9:0] led_bar_q;
    always_ff @(posedge fft_clk) led_bar_q <= led_bar;
    assign LEDR = KEY[1] ? led_bar_q
                         : {dbg_bclk_cnt[21], dbg_lrck_cnt[15], dbg_dat_q, fft_locked, dbg_i2c_cnt[14], reset_f,
                            dbg_scl_quiet != '1, dbg_ack_seen, dbg_nack_seen, dbg_writes >= 4'd11};
endmodule
