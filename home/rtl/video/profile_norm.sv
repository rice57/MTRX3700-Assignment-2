`timescale 1ns/1ps
/*
 *  profile_norm.sv -- divide the column profile by its maximum (R-V3).
 *
 *      n(x) = P(x) / max(P)     as an NW-bit fraction: 0..255 stands for 0..1
 *
 *  After normalising, the tallest column is 255 in every picture, so the two thresholds are fractions
 *  of the strongest key gap rather than raw sums: one setting works for a bright, sharp picture and a
 *  dim, soft one alike.
 *
 *  Fixed point: one division per sweep, then one multiply per column (a DSP block):
 *      R    = floor(2^RSH / max)                    RSH = 24; R <= 2^16 because max >= MIN_MAX = 256
 *      n(x) = min(255, (P(x) * R) >> (RSH - NW))    i.e. P(x)/max with 16 fraction bits dropped
 *  (P(x) * R <= 2^24, so n <= 256; the cap only bites when max divides 2^24 exactly.)
 *  A profile whose maximum is below MIN_MAX has no real edges: R = 0 and every n is 0, so a blank or
 *  featureless picture gives no boundaries instead of normalised noise.
 *
 *  Sequence, started by col_profile's `done` (about 680 clocks, well inside the rows after Y1):
 *    FINDMAX  read P(0..W-1) through col_profile's read port (1-clock latency), keep the largest
 *    DIVIDE   restoring division, one quotient bit per clock (RSH + 1 clocks)
 *    SCALE    read P(0..W-1) again, multiply by R, write n(x) into a W x NW RAM
 *  then `done` pulses. The picker reads that RAM (nrd_x -> nrd_val, 1-clock latency, like
 *  col_profile), and every value is also presented once on nwr/nwr_x/nwr_val so the display can keep
 *  its own copy for view 2. All W entries are rewritten every sweep, so nothing stale survives.
 */
module profile_norm #(
    parameter int W       = 320,
    parameter int AW      = 20,     // raw profile width
    parameter int NW      = 8,      // normalised width
    parameter int RSH     = 24,     // R = floor(2^RSH / max)
    parameter int MIN_MAX = 256     // below this maximum the profile counts as empty
) (
    input  logic                  clk,
    input  logic                  reset,
    input  logic                  start,       // col_profile.done
    // the raw profile: col_profile's read port
    output logic [$clog2(W)-1:0]  rd_x,
    input  logic [AW-1:0]         rd_val,
    // status
    output logic                  busy,
    output logic                  done,        // pulse: the normalised profile is complete
    output logic [AW-1:0]         max_val,     // this sweep's maximum (held until the next start)
    output logic [RSH:0]          recip,       // R (held)
    // the normalised profile, for the picker (1-clock read latency)
    input  logic [$clog2(W)-1:0]  nrd_x,
    output logic [NW-1:0]         nrd_val,
    // each normalised value as it is written, for the display's copy
    output logic                  nwr,
    output logic [$clog2(W)-1:0]  nwr_x,
    output logic [NW-1:0]         nwr_val
);
    localparam int XW    = $clog2(W);
    localparam int NTOP  = (1 << NW) - 1;
    localparam int PW    = AW + RSH + 1;          // product width
    localparam int BW    = $clog2(RSH + 1);       // quotient bit index width
    localparam int CW    = XW + 2;                // column counter width (counts to W+2)

    typedef enum logic [2:0] {IDLE, FINDMAX, DIVSET, DIVIDE, SCALE, FIN} st_t;
    st_t st;
    logic [CW-1:0] cnt;                           // column being addressed (0..W+2)
    logic [BW-1:0] bit_i;                         // quotient bit being decided
    logic [AW:0]   rem, rem_sh;
    logic          v1, v2;                        // read pipeline: value of x1 arrives, product of x2 ready
    logic [XW-1:0] x1, x2;
    logic [PW-1:0] prod, scaled;
    logic [NW-1:0] nval;

    assign busy   = (st != IDLE);
    assign rd_x   = XW'(cnt);

    // one restoring-division step on the numerator 2^RSH (only its bit RSH is 1)
    assign rem_sh = {rem[AW-1:0], (bit_i == BW'(RSH))};

    // the product, scaled back to NW bits and saturated
    assign scaled = prod >> (RSH - NW);
    assign nval   = (scaled > PW'(NTOP)) ? NW'(NTOP) : NW'(scaled);

    // the normalised profile
    logic [NW-1:0] nram [0:W-1];
    always_ff @(posedge clk) nrd_val <= nram[nrd_x];

    always_ff @(posedge clk) begin
        done <= 1'b0;
        nwr  <= 1'b0;
        // read pipeline, used by both passes
        v1   <= ((st == FINDMAX) || (st == SCALE)) && (cnt < CW'(W));
        x1   <= XW'(cnt);
        v2   <= v1 && (st == SCALE);
        x2   <= x1;
        prod <= PW'(rd_val) * PW'(recip);
        if (v2) begin
            nram[x2] <= nval;
            nwr <= 1'b1;  nwr_x <= x2;  nwr_val <= nval;
        end

        if (reset) begin
            st <= IDLE;  v1 <= 1'b0;  v2 <= 1'b0;  max_val <= '0;  recip <= '0;
        end else case (st)
            IDLE: if (start) begin
                cnt <= '0;  max_val <= '0;  st <= FINDMAX;
            end
            FINDMAX: begin                         // rd_val belongs to column cnt-1 when v1
                if (v1 && rd_val > max_val) max_val <= rd_val;
                if (cnt == CW'(W)) st <= DIVSET; else cnt <= cnt + 1'b1;
            end
            DIVSET: begin
                rem <= '0;  recip <= '0;  bit_i <= BW'(RSH);  cnt <= '0;
                st  <= (max_val < AW'(MIN_MAX)) ? SCALE : DIVIDE;    // R stays 0: every n is 0
            end
            DIVIDE: begin
                if (rem_sh >= {1'b0, max_val}) begin
                    rem <= rem_sh - {1'b0, max_val};
                    recip[bit_i] <= 1'b1;
                end else
                    rem <= rem_sh;
                if (bit_i == '0) st <= SCALE; else bit_i <= bit_i - 1'b1;
            end
            SCALE: begin                           // addresses 0..W-1, then 2 clocks to drain
                if (cnt == CW'(W + 2)) st <= FIN; else cnt <= cnt + 1'b1;
            end
            FIN: begin done <= 1'b1;  st <= IDLE; end
            default: st <= IDLE;
        endcase
    end
endmodule
