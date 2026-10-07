`timescale 1ns/1ns
// Self-checking testbench for normalise_log.sv (log2 bands minus mean log2).
// Small by default: short gaps, fewer random frames, and NO waveform file unless you compile with +define+WAVES.
module tb_normalise_log #(
    parameter int NBands = 8,
    parameter int BAND_W = 39,
    parameter int FW = 16,
    parameter int LOG_FRAC = 8,
    parameter int TOL = 1,
    parameter int GAP = 200,          // idle clocks after each frame (the module needs ~2*NBands+5)
    parameter int RANDOM_FRAMES = 30  // T1 length
);
    logic clk = 0, reset;
    logic [NBands-1:0][BAND_W-1:0] band_sum;
    logic band_valid;
    logic [NBands-1:0][FW-1:0] feature;
    logic feature_valid;
    logic busy;

    normalise_log #(.NBands(NBands), .BAND_W(BAND_W), .FW(FW), .LOG_FRAC(LOG_FRAC)) dut (.*);

    always #10 clk = ~clk;

    typedef logic [NBands-1:0][FW-1:0] feat_t;
    feat_t exp_q[$];
    feat_t last_feature;
    int npushed = 0, nchecked = 0;

    function automatic longint ref_log(input logic [BAND_W-1:0] value);
        int position;
        bit found;
        longint remainder, fraction;
        if (value == 0) return 0;
        position = 0;
        found = 0;
        for (int bit_pos = BAND_W-1; bit_pos >= 0; bit_pos--)
            if (!found && value[bit_pos]) begin
                position = bit_pos;
                found = 1;
            end
        remainder = longint'(value) - (64'd1 << position);
        if (position >= LOG_FRAC)
            fraction = remainder >> (position - LOG_FRAC);
        else
            fraction = remainder << (LOG_FRAC - position);
        return (longint'(position) << LOG_FRAC) | fraction;
    endfunction

    function automatic logic [BAND_W-1:0] rnd_mag();
        logic [63:0] random_value;
        random_value = {$urandom(), $urandom()};
        return BAND_W'(random_value >> ($urandom() % (BAND_W + 1)));
    endfunction

    task automatic fill_random();
        for (int band = 0; band < NBands; band++) band_sum[band] = rnd_mag();
    endtask

    task automatic push_expected();
        feat_t expected;
        longint logs[NBands];
        longint log_sum, mean_log, offset_feature;
        expected = '0;
        log_sum = 0;
        for (int band = 0; band < NBands; band++) begin
            logs[band] = ref_log(band_sum[band]);
            log_sum += logs[band];
        end
        mean_log = log_sum / longint'(NBands);
        for (int band = 0; band < NBands; band++) begin
            offset_feature = logs[band] - mean_log + (1 << (FW-1));
            if (offset_feature < 0) offset_feature = 0;
            if (offset_feature > (1 << FW) - 1) offset_feature = (1 << FW) - 1;
            expected[band] = FW'(offset_feature);
        end
        exp_q.push_back(expected);
        npushed++;
    endtask

    always @(posedge clk) begin
        feat_t expected;
        int difference;
        if (!reset && feature_valid) begin
            if (exp_q.size() == 0) $fatal(1, "feature_valid pulsed but no frame was expected");
            expected = exp_q.pop_front();
            for (int band = 0; band < NBands; band++) begin
                difference = int'(feature[band]) - int'(expected[band]);
                if (difference > TOL || difference < -TOL) begin
                    $display("ERROR frame %0d band %0d: expected %0d, got %0d", nchecked, band, expected[band], feature[band]);
                    $fatal(1, "normalise_log mismatch");
                end
            end
            last_feature = feature;
            nchecked++;
        end
    end

    task automatic send();
        push_expected();
        band_valid = 1;
        @(negedge clk);
        band_valid = 0;
        if (!busy) $fatal(1, "busy should be high while the frame is being processed");
        for (int band = 0; band < NBands; band++) band_sum[band] = rnd_mag();
        repeat (GAP) @(negedge clk);
        if (busy) $fatal(1, "busy should be low once feature_valid has pulsed (GAP too short?)");
    endtask

    logic [NBands-1:0][BAND_W-1:0] saved_bands;
    feat_t reference_feature;

    initial begin
`ifdef WAVES
        $dumpfile("tb_normalise_log.vcd");
        $dumpvars(0, tb_normalise_log);
`endif
        reset = 1;
        band_valid = 0;
        band_sum = '0;
        repeat (3) @(negedge clk);
        reset = 0;
        @(negedge clk);

        $display("T1: %0d random frames", RANDOM_FRAMES);
        repeat (RANDOM_FRAMES) begin fill_random(); send(); end

        $display("T2: all bands zero (silence)");
        band_sum = '0;
        send();

        $display("T3: one band holds everything");
        for (int band = 0; band < NBands; band++) begin
            band_sum = '0;
            band_sum[band] = (BAND_W'(1) << (BAND_W-1)) + 12345;
            send();
        end

        $display("T4: all bands at maximum");
        for (int band = 0; band < NBands; band++) band_sum[band] = '1;
        send();

        $display("T5: tiny values mixed with large ones, then tiny values only");
        for (int band = 0; band < NBands; band++)
            band_sum[band] = (band % 3 == 0) ? BAND_W'(band % 4) : rnd_mag();
        send();
        for (int band = 0; band < NBands; band++) band_sum[band] = BAND_W'(band % 4);
        send();

        $display("T6: all bands equal");
        for (int band = 0; band < NBands; band++) band_sum[band] = BAND_W'(1000000);
        send();

        $display("T7: twice as loud / four times as loud gives the same features");
        for (int repeat_index = 0; repeat_index < 10; repeat_index++) begin
            for (int band = 0; band < NBands; band++) band_sum[band] = rnd_mag() >> 3;
            saved_bands = band_sum;
            send();
            reference_feature = last_feature;
            for (int band = 0; band < NBands; band++) band_sum[band] = saved_bands[band] << 1;
            send();
            for (int band = 0; band < NBands; band++)
                if (int'(last_feature[band]) - int'(reference_feature[band]) > TOL ||
                    int'(reference_feature[band]) - int'(last_feature[band]) > TOL)
                    $fatal(1, "x2 loudness changed band %0d: %0d -> %0d", band, reference_feature[band], last_feature[band]);
            for (int band = 0; band < NBands; band++) band_sum[band] = saved_bands[band] << 2;
            send();
            for (int band = 0; band < NBands; band++)
                if (int'(last_feature[band]) - int'(reference_feature[band]) > TOL ||
                    int'(reference_feature[band]) - int'(last_feature[band]) > TOL)
                    $fatal(1, "x4 loudness changed band %0d: %0d -> %0d", band, reference_feature[band], last_feature[band]);
        end

        $display("T8: reset in the middle of a frame, then recover");
        fill_random();
        band_valid = 1;
        @(negedge clk);
        band_valid = 0;
        repeat (4) @(negedge clk);
        reset = 1;
        repeat (2) @(negedge clk);
        reset = 0;
        repeat (GAP) @(negedge clk);
        fill_random();
        send();

        if (nchecked != npushed || exp_q.size() != 0)
            $fatal(1, "saw %0d of %0d expected frames", nchecked, npushed);
        $display("ALL TESTS PASSED: normalise_log NBands=%0d (%0d frames)", NBands, nchecked);
        $finish;
    end

    initial begin
        #500_000_000;
        $fatal(1, "timeout");
    end
endmodule