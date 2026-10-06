module piano_tiles_top #(
    // Shared beat tick (R6). 42,857,143 cycles @ 50 MHz = 857.14 ms, which is
    // exactly TWO BEATS at 140 BPM -- the tempo of the demo song. Notes appear,
    // count down and land only on multiples of this, so play stays on the beat.
    //
    //   CLKS_PER_TICK = 50_000_000 * 60 / BPM * beats_per_tick
    //
    // 140 does not divide 50 MHz evenly (exact value 42,857,142.857), so the
    // rounding costs 0.14 cycles per tick = 2.9 ns. Over the 15 s R6 cares
    // about that totals ~50 ns, against a budget of half a beat (214 ms).
    // Sync is limited by the human cue on reset release, not by this.
    parameter CLKS_PER_TICK   = 42_857_143,
    parameter CLKS_PER_PULSE  = 15_000_000, // ~300 ms flash (R2)
    parameter PERFECT_CYCLES  = 12_500_000, // 250 ms perfect-hit window, ~avg human reaction
                                             // time. Fixed in real time, independent of tempo --
                                             // faster songs should NOT get a stricter window.
    parameter DEBOUNCE_COUNTS = 2500,       // 50 us @ 50 MHz, from debounce.sv
    parameter BASE            = 1,
    parameter PERFECT_BONUS   = 3,
    parameter MAX_SCORE       = 99,

    parameter [3:0] EASY_MIN = 4'd4, EASY_MAX = 4'd7,
    parameter [3:0] MED_MIN  = 4'd3, MED_MAX  = 4'd5,
    parameter [3:0] HARD_MIN = 4'd2, HARD_MAX = 4'd4
) (
    input  logic CLOCK_50,
    input  logic [9:0] SW,
    input  logic [3:0] KEY,          // active-low
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    output logic [9:0] LEDR
);

    // ---- Reset: SW0, synchronised into the clock domain ----
    logic rst;
    synchroniser reset_sync (.clk(CLOCK_50), .x(SW[0]), .y(rst));

    // ---- Level select (R13) ----
    // level_select exports only its own three indicator bits; this module
    // assembles the full LEDR bus at the bottom of the file, so the lane hit
    // indicators fixed by spec 2.1 are available to drive.
    logic [1:0] level;
    logic [2:0] level_led;
    level_select level_select_inst (
        .SW(SW),
        .level_led(level_led),
        .level(level)
    );

    // Full-beat boundary is enforced by lane_fsm directly off `tick`
    // (no hold_cycles port on lane_fsm).

    // ---- Shared beat tick (R6) ----
    logic tick;
    tick_gen #(.TICK_CYCLES(CLKS_PER_TICK)) beat_timer (
        .clk(CLOCK_50), .reset(rst), .tick(tick)
    );

    // ---- Randomness: rng, level-scaled internally ----
    logic [3:0] random_value;
    rng #(
        .SEED(10'b1111101111),
        .EASY_MIN(EASY_MIN), .EASY_MAX(EASY_MAX),
        .MED_MIN(MED_MIN),   .MED_MAX(MED_MAX),
        .HARD_MIN(HARD_MIN), .HARD_MAX(HARD_MAX)
    ) spawn_rng (
        .clk(CLOCK_50),
        .rst(rst),
        .level(level),
        .random_value(random_value)
    );

    // ---- Scheduler ----
    logic [3:0] lane_busy;
    logic [3:0] spawn_enable;
    logic [3:0] spawn_value;
    note_scheduler #(.NUM_LANES(4)) scheduler_inst (
        .clk(CLOCK_50), .rst(rst),
        .lane_busy(lane_busy),
        .random_value(random_value),
        .spawn_enable(spawn_enable),
        .spawn_value(spawn_value)
    );

    // ---- Per-lane wiring ----
    logic [3:0] digit [0:3];
    logic [3:0] blank_l;
    logic [3:0] hit, perfect, miss;
    logic [3:0] hit_led;
	 logic [3:0] perfect_led;

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : lanes
            // debounce's button_edge_press does the edge detection directly.
            // KEY is active-low, so ~KEY[i] is "pressed=1".
            logic pressed;
            debounce #(.DELAY_COUNTS(DEBOUNCE_COUNTS)) db (
                .clk(CLOCK_50), .rst(rst), .button(~KEY[i]),
                .button_pressed(), .button_edge_press(pressed)
            );

            lane_fsm lane_inst (
                .clk(CLOCK_50), .rst(rst), .tick(tick), .press(pressed),
                .spawn_en(spawn_enable[i]), .spawn_val(spawn_value),
                .perfect_cycles(PERFECT_CYCLES),
                .busy(lane_busy[i]), .digit(digit[i]), .blank(blank_l[i]),
                .hit(hit[i]), .perfect(perfect[i]), .miss(miss[i])
            );

            // R2: stretch the one-clock scoring pulse into a ~300 ms flash,
            // otherwise the LED is lit for 20 ns and nobody sees it. Both a
            // normal hit and a perfect hit light the indicator.
            pulse_stretch #(.LEN_CYCLES(CLKS_PER_PULSE)) hit_flash (
                .clk(CLOCK_50), .rst(rst),
                .trig_hit(hit[i]),
                .trig_perfect(perfect[i]),
                .out_lane(hit_led[i]), 
                .out_perfect(perfect_led[i])
            );
        end
    endgenerate

    // ---- Score + multiplier ----
    logic [3:0] score_tens, score_ones;
    logic [1:0] mult_state;
    score_unit #(.BASE(BASE), .PERFECT_BONUS(PERFECT_BONUS), .MAX_SCORE(MAX_SCORE)) score_inst (
        .clk(CLOCK_50), .rst(rst),
        .hit(hit), .perfect(perfect), .miss(miss),
        .score_tens(score_tens), .score_ones(score_ones),
        .mult_state(mult_state)
    );

    // ---- Displays ----
    seven_seg hex0 (.bcd(digit[0]), .blank(blank_l[0]), .segments(HEX0));
    seven_seg hex1 (.bcd(digit[1]), .blank(blank_l[1]), .segments(HEX1));
    seven_seg hex2 (.bcd(digit[2]), .blank(blank_l[2]), .segments(HEX2));
    seven_seg hex3 (.bcd(digit[3]), .blank(blank_l[3]), .segments(HEX3));
    seven_seg hex4 (.bcd(score_ones), .blank(1'b0), .segments(HEX4));
    seven_seg hex5 (.bcd(score_tens), .blank(1'b0), .segments(HEX5));

    // ---- LEDs ----
    // Assembled here rather than inside any one block, so ownership of each
    // bit is visible in one place. Every bit is assigned, including spares.
    //
    // Spec 2.1 FIXES LEDR6:3 as the lane hit indicators (lane i -> LEDR i+3);
    // that mapping is not ours to change. LEDR2:0 and LEDR9:7 are explicitly
    // free for our own use.
    assign LEDR[9:7] = level_led;   // R13: selected difficulty, one-hot
    assign LEDR[6:3] = hit_led;     // R2: lane hit indicators, ~300 ms flash
    assign LEDR[2:1] = mult_state;  // R12: 00 = x1, 01 = x2, 10 = x4
    assign LEDR[0]   = (|perfect_led);       // spare, held low rather than left floating

endmodule