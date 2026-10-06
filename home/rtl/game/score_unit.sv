// score_unit.sv -- game score and multiplier (R9, R12).
//
// Takes the four lanes' one-cycle hit/perfect/miss pulses, accumulates a
// score, drives the two score digits for HEX5:HEX4, and runs the x1/x2/x4
// multiplier FSM that rewards sustained accurate play.
//
// ---------------------------------------------------------------------------
// PARAMETER NAMING -- READ THIS BEFORE CHANGING PERFECT_BONUS
// ---------------------------------------------------------------------------
// `hit` and `perfect` are MUTUALLY EXCLUSIVE. lane_fsm's S_ZERO asserts one or
// the other on a press, never both:
//
//     if (win_cnt < perfect_cycles) perfect <= 1'b1;
//     else                          hit     <= 1'b1;
//
// So PERFECT_BONUS is the TOTAL value of a perfect note, not an amount added
// on top of BASE. A perfect note at x1 scores 3, not 4. The name says "bonus"
// because the group's planning document froze the parameter set as an
// interface contract and other modules reference it; the name is kept for
// that reason, not because it describes the arithmetic.
//
// ---------------------------------------------------------------------------
// DESIGN DECISIONS (brief section 2.3 -- be ready to justify these at the demo)
// ---------------------------------------------------------------------------
//  1. OVERFLOW (R9): the score SATURATES at MAX_SCORE and never wraps. Rolling
//     99 -> 00 would read as "you lost your score" on the board, and R9 asks
//     for defined overflow behaviour, not merely for overflow to be possible.
//
//  2. SIMULTANEOUS LANES: all four lanes' contributions are summed in one
//     cycle, so two notes landing together both score. The alternative --
//     arbitrating and dropping one -- would silently punish the player for the
//     scheduler's choices.
//
//  3. HIT AND MISS ON THE SAME CYCLE: the hit still scores, and the multiplier
//     resets to x1. The hit was earned on a different lane, so it pays; the
//     miss costs the streak. The penalty lands once, not twice, and the
//     multiplier reset is already the deterrent R11 asks for.
//     (An early prototype carried a comment claiming "miss takes priority"
//     while its code scored the hit anyway. The code was right.)
//
//  4. STREAK COUNTS NOTES, NOT EVENTS: four lanes hit in one cycle advance the
//     streak by four, because the player really did hit four notes.
//
//  5. MULTIPLIER APPLIES AT THE MOMENT OF THE HIT: `points` uses the CURRENT
//     mult_state, so the hit that triggers a promotion is scored at the old
//     multiplier and the next hit gets the new one. Promotion is a reward for
//     the streak already achieved, not retroactive.
//
// ---------------------------------------------------------------------------
// WHY A BINARY ACCUMULATOR PLUS A LOOKUP TABLE, NOT A BCD COUNTER
// ---------------------------------------------------------------------------
// The score does not increment by 1. A perfect note at x4 adds 12, and four
// lanes can resolve together for up to 48 in a single cycle. Adding an
// arbitrary 0-48 to a BCD number needs add-3 correction on every digit.
// Accumulating in plain binary and converting for display is simpler and
// reuses rtl/bcd_encoder.sv unchanged.
//
// LATENCY: bcd_encoder's read is registered, so score_tens/score_ones follow
// the internal `score` register by ONE clock. Two clocks total from a hit
// pulse to the digits changing. Invisible at 20 ns; testbenches must allow
// for it.

module score_unit #(
    parameter int BASE          = 1,    // points for a hit inside the window
    parameter int PERFECT_BONUS = 3,    // TOTAL points for a perfect note (see above)
    parameter int MAX_SCORE     = 99,   // saturation point; must fit two digits
    parameter int STREAK_TO_M2  = 4,    // notes in a row to reach x2
    parameter int STREAK_TO_M4  = 8     // notes in a row to reach x4
)(
    input  logic clk,
    input  logic rst,                   // synchronous, active high (SW0, R10)
    input  logic [3:0] hit,             // one bit per lane, 1-cycle pulses
    input  logic [3:0] perfect,         // one bit per lane, exclusive with hit
    input  logic [3:0] miss,            // one bit per lane
    output logic [3:0] score_tens,      // -> HEX5
    output logic [3:0] score_ones,      // -> HEX4
    output logic [1:0] mult_state       // 00 = x1, 01 = x2, 10 = x4 (R12 indicator)
);

    localparam logic [1:0] M1 = 2'b00, M2 = 2'b01, M4 = 2'b10;

    // Width follows MAX_SCORE so that changing the saturation point -- a
    // plausible Demo Part B request -- stays a one-line edit and the counter,
    // the adder and the lookup table all resize with it.
    localparam int SCORE_W = $clog2(MAX_SCORE + 1);

    // The streak never needs to count past the x4 threshold, so size it to
    // that and saturate there. Derived rather than fixed so that raising
    // STREAK_TO_M4 -- a plausible Demo Part B request -- cannot silently
    // overflow the counter back through the promotion thresholds.
    localparam int STREAK_W = $clog2(STREAK_TO_M4 + 1);

    logic [SCORE_W-1:0]  score;
    logic [STREAK_W-1:0] streak;

    // ---- How many lanes scored, and how many missed, this cycle ----
    // A plain bit count. `hit` and `perfect` never overlap on a lane, so
    // n_scored is at most 4.
    logic [2:0] n_hit, n_perfect;
    logic [3:0] n_scored;
    assign n_hit     = 3'(hit[0])     + 3'(hit[1])     + 3'(hit[2])     + 3'(hit[3]);
    assign n_perfect = 3'(perfect[0]) + 3'(perfect[1]) + 3'(perfect[2]) + 3'(perfect[3]);
    assign n_scored  = 4'(n_hit) + 4'(n_perfect);

    // ---- Points earned this cycle ----
    logic [2:0] mult_val;
    assign mult_val = (mult_state == M4) ? 3'd4 :
                      (mult_state == M2) ? 3'd2 : 3'd1;

    // Worst case: 4 lanes all perfect (4 x 3 = 12) at x4 = 48. 8 bits is
    // comfortable headroom even if BASE/PERFECT_BONUS are raised.
    logic [7:0] points;
    assign points = 8'((int'(n_hit) * BASE + int'(n_perfect) * PERFECT_BONUS)
                       * int'(mult_val));

    // ---- Saturating add ----
    // Wide enough for the largest score plus the largest single-cycle award,
    // so the sum itself can never overflow before it is compared.
    localparam int SUM_W = SCORE_W + 8;
    logic [SUM_W-1:0] sum;
    assign sum = SUM_W'(score) + SUM_W'(points);

    // ---- Streak and multiplier (R12) ----
    // Comparisons are done in the int domain rather than against sized
    // literals: the thresholds are int parameters, and a sized comparison
    // would silently truncate them if someone raised one past the counter's
    // width.
    logic [STREAK_W-1:0] streak_next;
    logic [1:0]          mult_next;

    always_comb begin
        automatic int raw = int'(streak) + int'(n_scored);
        // Saturate at the x4 threshold: counting higher buys nothing.
        streak_next = (raw >= STREAK_TO_M4) ? STREAK_W'(STREAK_TO_M4)
                                            : STREAK_W'(raw);

        if      (int'(streak_next) >= STREAK_TO_M4) mult_next = M4;
        else if (int'(streak_next) >= STREAK_TO_M2) mult_next = M2;
        else                                        mult_next = M1;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            score      <= '0;
            streak     <= '0;
            mult_state <= M1;
        end else begin
            // Multiplier: any miss breaks the streak outright. Checked before
            // the scoring branch, so a hit and a miss in the same cycle still
            // resets it -- decision 3 above.
            if (|miss) begin
                streak     <= '0;
                mult_state <= M1;
            end else if (n_scored != 4'd0) begin
                streak     <= streak_next;
                mult_state <= mult_next;
            end

            // Score: a separate, unconditional branch, which is what makes a
            // hit still pay on a cycle that also carries a miss.
            if (points != 8'd0) begin
                score <= (int'(sum) >= MAX_SCORE) ? SCORE_W'(MAX_SCORE)
                                                  : sum[SCORE_W-1:0];
            end
        end
    end

    // ---- Display digits ----
    // Reuses rtl/bcd_encoder.sv, the generalised Ed Lesson 2 section 4.3
    // lookup-table encoder. Two digits over SCORE_W bits, so the table is
    // 2 x 2**SCORE_W x 4 bits -- 1,024 for the default MAX_SCORE = 99.
    logic [7:0] digits;
    bcd_encoder #(
        .NUM_DIGITS  (2),
        .VALUE_WIDTH (SCORE_W)
    ) u_score_bcd (
        .clk    (clk),
        .value  (score),
        .digits (digits)
    );

    assign score_ones = digits[3:0];
    assign score_tens = digits[7:4];

endmodule
