`timescale 1ns/1ps
/*
 *  tb_set_audio_encoder.sv -- self-checking testbench for set_audio_encoder + i2c_master (Lesson 3, Task 2.1).
 *  Lesson testbench, kept as is, plus these checks (any failure stops with $fatal):
 *    - every command is acknowledged once: the codec accepts exactly INIT_CMDS_N writes, with no protocol error
 *      and no refused byte (a retry would mean a write was refused),
 *    - the codec's registers end up equal to EXPECT below (the course's microphone set-up, written out here
 *      independently of the ROM in set_audio_encoder), and Active (R9) is written last,
 *    - once active, the codec runs at fs = 48 kHz with 64 BCLK per frame.
 *  A clean run prints ALL TESTS PASSED: set_audio_encoder.
 *
 *  What is being simulated:
 *
 *      set_audio_encoder                              wm8731_model
 *     +------------------------------+             +--------------------+
 *     | ROM of 11 register writes    |  I2C_SCLK   | I2C slave (0x34)   |
 *     |  -> i2c_master (YOUR FSM)    |------------>| register file      |
 *     |                              |  I2C_SDAT   | audio interface -> | BCLK, ADCLRC, ADCDAT
 *     +------------------------------+<==========>+--------------------+
 *                                        (open-drain, pull-up resistor)
 *
 *  set_audio_encoder feeds your i2c_master the initialisation sequence for the
 *  WM8731 audio codec. On the other end of the two wires sits a *simulation
 *  model* of the codec (wm8731_model.sv, read its header comment). It decodes
 *  every transaction exactly as the datasheet says the chip does and prints
 *  what it understood:
 *
 *    [WM8731 @...] START
 *    [WM8731 @...] addressed: 0x34 (7-bit address 0x1a, write) -> ACK
 *    [WM8731 @...] WRITE R7  Digital Audio Interface Format <= 9'b001000001 (0x041): format=Left-Justified, ...
 *
 *  Unlike the old testbench, the model really acknowledges (pulls SDA low on
 *  the 9th clock) and really refuses wrong addresses. If your master does not
 *  release SDA during the ACK bit, or sends a wrong address, the model says so,
 *  the `error` output of your master goes high, and set_audio_encoder retries
 *  forever - exactly what would happen on the board (with less explanation).
 *
 *  When the last write (R9 Active=1) lands, the model's audio interface starts
 *  producing BCLK/ADCLRC from the 18.432 MHz XCK, the same clocks your Task 2.2
 *  receiver will consume. The testbench measures them.
 */
module tb_set_audio_encoder;
    import wm8731_pkg::*;

    localparam CLK_PERIOD = 50_000;          // 50 us -> 20 kHz I2C bit clock
    localparam CLK_HALF   = CLK_PERIOD / 2;
    localparam realtime XCK_PERIOD = 54.253; // 18.432 MHz master clock for the codec

    logic i2c_clk;
    initial i2c_clk = 1'b0;
    always #(CLK_HALF) i2c_clk = ~i2c_clk;
    logic i2c_clk_q;                         // SCL phase: high from each falling edge of i2c_clk until 100 ns before the rising one
    initial begin i2c_clk_q = 1'b0; #(CLK_PERIOD); forever begin i2c_clk_q = 1'b1; #(CLK_HALF - 100); i2c_clk_q = 1'b0; #(CLK_HALF + 100); end end

    logic xck;
    initial xck = 1'b0;
    always #(XCK_PERIOD / 2) xck = ~xck;

    logic I2C_SCLK;
    wire  I2C_SDAT;
    pullup (I2C_SDAT);                       // the 2 kOhm pull-up resistor on the DE1-SoC (open-drain bus)

    logic cfg_done, cfg_nack;    // debug outputs (board bring-up), not checked here
    set_audio_encoder DUT (.*);

    // ---- the chip on the other end of the bus --------------------------------------
    logic bclk, adclrc, adcdat, daclrc;
    logic frame_start;
    wm8731_model #(.MCLK_HZ(18_432_000)) codec (
        .i2c_scl(I2C_SCLK), .i2c_sda(I2C_SDAT),
        .xck(xck), .bclk(bclk), .adclrc(adclrc), .adcdat(adcdat), .daclrc(daclrc), .dacdat(1'b0),
        .adc_left(24'sd0), .adc_right(24'sd0), .frame_start(frame_start),
        .dac_left(), .dac_right(), .dac_valid()
    );

    // ---- what set_audio_encoder is trying to send ------------------------------------
    always_ff @(posedge i2c_clk) begin
        if (DUT.valid & DUT.ready)
            $display("\n[set_audio_encoder @%0t] sending: register %0d (%b) <= %b   (%s)",
                     $time, DUT.reg_and_data[15:9], DUT.reg_and_data[15:9], DUT.reg_and_data[8:0],
                     reg_name(DUT.reg_and_data[15:9]));
    end

    // ---- measure the audio clocks the codec produces once it is active ---------------
    // The register values the course's microphone set-up needs (datasheet register map), R0..R9.
    localparam logic [8:0] EXPECT [0:9] = '{9'h0FF, 9'h0FF, 9'h0FD, 9'h0FD, 9'h03D, 9'h000, 9'h000, 9'h041, 9'h002, 9'h001};
    real fs_measured;
    int  bclks_measured;

    task automatic measure_audio_clocks();
        realtime t0, t1;
        int bclks_per_frame = 0;
        @(posedge adclrc); t0 = $time;
        @(posedge adclrc); t1 = $time;
        // count BCLK rising edges in one ADCLRC period
        fork
            begin @(posedge adclrc); end
            begin forever begin @(posedge bclk); bclks_per_frame++; end end
        join_any
        disable fork;
        fs_measured    = 1.0e9 / (t1 - t0);
        bclks_measured = bclks_per_frame;
        $display("Measured: ADCLRC period = %0.2f us (fs = %0.0f Hz), %0d BCLK cycles per frame (%0d per channel).",
                 (t1 - t0) / 1000.0, 1.0e9 / (t1 - t0), bclks_per_frame, bclks_per_frame / 2);
    endtask

    initial begin
        `ifdef VERILATOR
        $dumpfile("waveform.fst");   // FST waveform (compact; GTKWave opens it). NB: a comment must not start with the word "verilator": that is a pragma.
        `else
        $dumpfile("waveform.vcd");   // ModelSim can only write VCD (open it in its Wave window or in GTKWave)
        `endif
        $dumpvars();
        $timeformat(-6, 1, " us", 10);   // print times in microseconds
        $display("I2C bit clock: %0d kHz. Codec address 0x1A (write byte 0x34). Watch the [WM8731] lines: they are the chip's view of your transactions.",
                 1_000_000 / CLK_PERIOD);
        @(posedge DUT.done);
        #(CLK_PERIOD * 10);
        $display("\n==== set_audio_encoder finished (all %0d commands sent). The codec's view: ====", DUT.INIT_CMDS_N);
        codec.print_summary();
        if (codec.check_mic_input_config() == 0 && codec.error_count == 0 && codec.nack_count == 0)
            $display("The WM8731 would now be streaming 16-bit left-justified microphone samples. Next: Task 2.2 receives them.");
        else
            $display("The configuration did not go through cleanly - see the [WM8731] messages above.");
        if (codec.regs[9][0] && codec.regs[7][6]) measure_audio_clocks();

        if (codec.error_count != 0 || codec.nack_count != 0)
            $fatal(1, "%0d protocol error(s), %0d refused byte(s)", codec.error_count, codec.nack_count);
        if (codec.write_count != DUT.INIT_CMDS_N)
            $fatal(1, "codec accepted %0d writes, expected %0d (one per command)", codec.write_count, DUT.INIT_CMDS_N);
        for (int r = 0; r < 10; r++)
            if (codec.regs[r] !== EXPECT[r])
                $fatal(1, "%s = 0x%03h, expected 0x%03h", reg_name(7'(r)), codec.regs[r], EXPECT[r]);
        if (codec.check_mic_input_config() != 0) $fatal(1, "codec not configured for 16-bit LJ microphone input at 48 kHz");
        if (fs_measured < 47950.0 || fs_measured > 48050.0 || bclks_measured != 64)
            $fatal(1, "audio clocks: fs = %0.0f Hz, %0d BCLK per frame (expected 48000, 64)", fs_measured, bclks_measured);
        $display("ALL TESTS PASSED: set_audio_encoder");
        $finish();
    end

    initial begin
        #(CLK_PERIOD * 40 * DUT.INIT_CMDS_N * 3);   // ~3x the time the sequence should take
        $display("\nTIMEOUT: set_audio_encoder never asserted `done` (%0d of %0d commands accepted by the codec).",
                 codec.write_count, DUT.INIT_CMDS_N);
        if (codec.nack_count > 0)
            $display("The codec refused %0d byte(s) (no ACK). When a transfer is not acknowledged, `error` goes high and set_audio_encoder retries the same command forever. Read the [WM8731] messages above for the reason.", codec.nack_count);
        else if (codec.write_count == 0)
            $display("The codec never saw a complete transaction. Check the START condition (SDA pulled low while SCL is idle high), then the 7 address bits, R/W bit and an ACK clock.");
        else
            $display("Some transactions completed but the sequence stalled. Is write_ready asserted again in INIT after STOP2, so the handshake with set_audio_encoder can happen?");
        codec.print_summary();
        $fatal(1, "timeout");
    end

endmodule

