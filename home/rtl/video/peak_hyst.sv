`timescale 1ns/1ps
/*
 *  peak_hyst.sv -- boundaries from the normalised profile with non-maximum suppression and two
 *  thresholds (hysteresis), R-V3. Replaces peak_pick's single threshold.
 *
 *  Walk the normalised profile n(0..W-1) once. A RUN is a stretch of consecutive columns with
 *  n > thr_lo (the low threshold keeps the columns beside a peak together). When a run ends:
 *    * if its largest value is above thr_hi (the high threshold accepts the peak), the run gives ONE
 *      boundary, at its largest column: that column is the run's local maximum, every other column of
 *      the run is suppressed (non-maximum suppression);
 *    * otherwise the whole run is dropped (a bump that never reached thr_hi).
 *  So a gap that makes two spikes with a dip between them (Sobel puts one spike on each side of a
 *  one-pixel gap) stays one run, and one boundary, as long as the dip stays above thr_lo: one
 *  boundary is not split in two. On a plateau the FIRST column of the largest value is kept (the
 *  update needs strictly greater), so a two-column plateau from the 1-D detector gives exactly one.
 *
 *  As a last safety net, a boundary closer than min_gap to the previous one replaces it only if it is
 *  larger (as in peak_pick). At most NMAX boundaries are kept.
 *
 *  Interface as peak_pick, so key_finder copies the list the same way: `start` begins the walk over
 *  x = 0..W-1 through rd_x/rd_val (1-clock read latency, profile_norm's RAM); `done` pulses after
 *  about W + 3 clocks with `count` valid; pos_of = position idx of the list.
 */
module peak_hyst #(
    parameter int W    = 320,
    parameter int NW   = 8,
    parameter int NMAX = 32
) (
    input  logic                    clk,
    input  logic                    reset,
    input  logic                    start,
    input  logic [NW-1:0]           thr_lo,      // keeps a run going
    input  logic [NW-1:0]           thr_hi,      // accepts a run
    input  logic [$clog2(W)-1:0]    min_gap,
    output logic [$clog2(W)-1:0]    rd_x,
    input  logic [NW-1:0]           rd_val,
    output logic                    busy,
    output logic                    done,
    output logic [$clog2(NMAX):0]   count,
    input  logic [$clog2(NMAX)-1:0] idx,
    output logic [$clog2(W)-1:0]    pos_of
);
    localparam int XW = $clog2(W), XC = XW + 1, CW = $clog2(NMAX) + 1;
    logic [XW-1:0] pos [0:NMAX-1];
    assign pos_of = pos[idx];

    typedef enum logic [1:0] {IDLE, WALK, FLUSH, FIN} st_t;
    st_t st;
    logic [XC-1:0] x;                          // address being read; rd_val is column x-1
    logic          in_run;
    logic [NW-1:0] run_max;
    logic [XW-1:0] run_pos;
    logic          have_last;
    logic [XW-1:0] last_pos;
    logic [NW-1:0] last_val;

    assign rd_x = x[XW-1:0];
    assign busy = (st == WALK) || (st == FLUSH);

    // ---- this clock's column and what it does to the run ----
    logic          proc, above, close, accept;
    logic [XW-1:0] c;
    always_comb begin
        proc   = (st == WALK) && (x != '0);              // rd_val holds column c = x-1
        c      = XW'(x - 1'b1);
        above  = rd_val > thr_lo;
        close  = (proc && in_run && !above)               // the run ends at this column
               || (st == FLUSH && in_run);                // or at the end of the profile
        accept = close && (run_max > thr_hi);
    end

    always_ff @(posedge clk) begin
        done <= 1'b0;
        if (reset) begin
            st <= IDLE;  count <= '0;  x <= '0;  in_run <= 1'b0;  have_last <= 1'b0;
        end else begin
            case (st)
                IDLE: if (start) begin
                    x <= '0;  count <= '0;  in_run <= 1'b0;  have_last <= 1'b0;  st <= WALK;
                end
                WALK: begin
                    x <= x + 1'b1;
                    if (proc) begin
                        if (above) begin
                            if (!in_run) begin
                                in_run <= 1'b1;  run_max <= rd_val;  run_pos <= c;      // a run starts
                            end else if (rd_val > run_max) begin
                                run_max <= rd_val;  run_pos <= c;                       // new run maximum
                            end
                        end else
                            in_run <= 1'b0;
                    end
                    if (x == XC'(W)) st <= FLUSH;                            // column W-1 processed
                end
                FLUSH: begin in_run <= 1'b0;  st <= FIN; end
                FIN:   begin done <= 1'b1;   st <= IDLE; end
                default: st <= IDLE;
            endcase

            // an accepted run becomes a boundary (never in the same clock as a run starting)
            if (accept) begin
                if (have_last && (run_pos - last_pos) < min_gap) begin
                    if (run_max > last_val) begin                                // closer than min_gap:
                        pos[count - 1'b1] <= run_pos;                            // keep the larger
                        last_pos <= run_pos;  last_val <= run_max;
                    end
                end else if (count < CW'(NMAX)) begin
                    pos[count[$clog2(NMAX)-1:0]] <= run_pos;
                    count <= count + 1'b1;
                    last_pos <= run_pos;  last_val <= run_max;  have_last <= 1'b1;
                end
            end
        end
    end
endmodule
