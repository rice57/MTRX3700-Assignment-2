`timescale 1ns/1ps
/*
 *  normalise_log.sv -- log2 of each band, minus the mean of the logs (R-A4).
 *  The resulting signed range is offset by 2^(FW-1) to make an unsigned feature.
 *
 *  Handshake: pulse band_valid with band_sum. The sums are copied, so band_sum may change afterwards.
 *             busy is high while the module works; a band_valid that arrives while busy is ignored.
 *             feature_valid pulses once, when all NBands features are ready. busy goes low in the same
 *             clock. Read `feature` only on that pulse: it changes while the module is working.
 */
module normalise_log #(
    parameter int NBands   = 24,
    parameter int BAND_W   = 40,
    parameter int FW       = 16,
    parameter int LOG_FRAC = 8
) (
    input  logic                          clk,
    input  logic                          reset,
    input  logic [NBands-1:0][BAND_W-1:0] band_sum,
    input  logic                          band_valid,
    output logic                          busy,
    output logic [NBands-1:0][FW-1:0]     feature,
    output logic                          feature_valid
);
    localparam int BAND_IDX_W = $clog2(NBands);
    localparam int LOG_INT_W  = $clog2(BAND_W);
    localparam int LOG_W      = LOG_INT_W + LOG_FRAC;
    localparam int LOG_SUM_W  = LOG_W + $clog2(NBands) + 1;
    localparam int RECIP_SHIFT = 20; // number of bits to shift the reciprocal of NBands, to get a fixed-point multiplier
    localparam int RECIP_MULT = ((1 << RECIP_SHIFT) + NBands/2) / NBands; // fixed-point multiplier for 1/NBands, rounded

    function automatic logic [LOG_W-1:0] log2_approx(input logic [BAND_W-1:0] value);
        logic [LOG_INT_W-1:0] msb;
        logic [BAND_W-1:0] aligned;
        logic [LOG_FRAC-1:0] fraction;
        msb = '0;
        for (int bit_pos = 0; bit_pos < BAND_W; bit_pos++)
            if (value[bit_pos]) msb = LOG_INT_W'(bit_pos);
        aligned = value << (BAND_W - 1 - int'(msb));
        fraction = aligned[BAND_W-2 -: LOG_FRAC];
        return {msb, fraction};
    endfunction

    typedef enum logic [2:0] {
        IDLE,
        ACCUMULATE,
        MEAN_OF_LOGS,
        WRITE_LOG_FEATURE,
        FINISH
    } state_t;
    state_t state;
    assign busy = (state != IDLE);

    logic [BAND_IDX_W-1:0] band_index;
    logic [NBands-1:0][BAND_W-1:0] band_latched;
    logic [NBands-1:0][LOG_W-1:0] log2_band;
    logic [LOG_SUM_W-1:0] log_sum;
    logic [LOG_W-1:0] log_mean;
    logic [LOG_W-1:0] log2_current;
    logic [LOG_SUM_W+RECIP_SHIFT:0] log_sum_times_recip;
    int feature_offset;

    assign log2_current = log2_approx(band_latched[band_index]);
    assign log_sum_times_recip = log_sum * (LOG_SUM_W+RECIP_SHIFT+1)'(RECIP_MULT); 
    assign feature_offset = int'(log2_band[band_index]) - int'(log_mean) + (1 << (FW-1));

    always_ff @(posedge clk) begin
        feature_valid <= 1'b0;
        if (reset) begin
            state <= IDLE;
            band_index <= '0;
        end else begin
            case (state)
                IDLE: if (band_valid) begin
                    band_latched <= band_sum;
                    band_index <= '0;
                    log_sum <= '0;
                    state <= ACCUMULATE;
                end

                ACCUMULATE: begin
                    log2_band[band_index] <= log2_current;
                    log_sum <= log_sum + LOG_SUM_W'(log2_current);
                    if (band_index == BAND_IDX_W'(NBands-1)) begin
                        band_index <= '0;
                        state <= MEAN_OF_LOGS;
                    end else begin
                        band_index <= band_index + 1'b1;
                    end
                end

                MEAN_OF_LOGS: begin
                    log_mean <= log_sum_times_recip[RECIP_SHIFT +: LOG_W];
                    band_index <= '0;
                    state <= WRITE_LOG_FEATURE;
                end

                WRITE_LOG_FEATURE: begin
                    feature[band_index] <= (feature_offset < 0)             ? '0
                                         : (feature_offset > (1 << FW) - 1) ? '1
                                         : FW'(feature_offset);
                    if (band_index == BAND_IDX_W'(NBands-1)) begin
                        state <= FINISH;
                    end else begin
                        band_index <= band_index + 1'b1;
                    end
                end

                FINISH: begin
                    feature_valid <= 1'b1;
                    state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
