# MTRX3700 Assignment 1 — Piano Tiles: 7-Day Delivery Plan

**Group of 4 · Demo Thu 3 Sep · Report due Mon 7 Sep 23:59 · 9 marks (4 demo + 5 report)**

Planning date: Thu 27 Aug. Seven days from kickoff to demo, four more to report submission.

---

## 0. Executive summary

| Item | Decision |
|---|---|
| Musical time unit | **Half-beat @ 120 BPM = 250 ms** → `TICK_CYCLES = 12_500_000` @ 50 MHz |
| Countdown | One decrement per tick, initial value from level-dependent range |
| Hit window | The **whole tick the lane displays `0`** (250 ms) |
| Perfect window | First `PERFECT_CYCLES` of that tick (40/80/120 ms by level) |
| Early press | Note **forfeited**, multiplier reset (satisfies R11) |
| Hold | Only rising edges of a debounced key count; key must be released before it can fire again |
| Spawning | LFSR-driven, with a **landing-slot booking table** so no two notes land on the same tick |
| Score | 2-digit BCD, **saturates at 99** |
| Levels | SW2:SW1 → Easy / Medium / Hard, shown on LEDR2:LEDR0 |
| Reset | SW0 high, synchronous, clears score + all lanes |

Because this is a **group of 4**, R12 (perfect bonus + multiplier) and R13 (three levels) are mandatory, not optional. They are baked into the module set below from day one — retrofitting them on day 5 is the most common way groups lose the Demo A mark.

---

## 1. Requirement → module traceability

Print this. It is also the checklist the tutor walks in Demo Part A.

| Req | What it demands | Owned by module | Owner |
|---|---|---|---|
| R0 | Reuse all Reaction Time Game modules | `tick_gen`, `key_conditioner`, `lfsr`, `seg7_decoder`, `game_fsm`→`lane_fsm` | all |
| R1 | 4 independent lanes counting on HEX3–HEX0 | `lane_fsm[4]` + `seg7_decoder` | B |
| R2 | Press at `0` scores + LED flash 200–500 ms | `lane_fsm`, `pulse_stretch` | B |
| R3 | Mistimed press scores nothing | `lane_fsm` | B |
| R4 | Varying initial values in 1–9 | `note_scheduler` + `lfsr` | D |
| R5 | Inactive lane blank | `seg7_decoder` (`blank` input) | C |
| R6 | Quantised, musically meaningful tick | `tick_gen` | A |
| R7 | ≥0.5 notes/s averaged over 15 s | `note_scheduler` (`MAX_GAP` forced spawn) | D |
| R8 | Playable — hit every note for 15 s | `note_scheduler` landing-slot booking | D |
| R9 | Score on HEX5–HEX4 with defined overflow | `score_unit` (saturating) | C |
| R10 | SW0 restores initial state | `top` synchronous reset tree | D |
| R11 | Mashing/holding must not win | `key_conditioner` edge-only + forfeit-on-early | A + B |
| R12 | Perfect bonus + multiplier | `lane_fsm.perfect`, `score_unit` streak logic | C |
| R13 | ≥3 levels, indicated on hardware | `level_select` | A |

---

## 2. System architecture

```mermaid
flowchart TB
    subgraph IN["Inputs"]
        CLK["CLOCK_50"]
        SW["SW0 reset<br>SW2:SW1 level"]
        KEY["KEY3:KEY0<br>active-low"]
    end

    subgraph TIMING["Timing and entropy"]
        TG["tick_gen<br>param TICK_CYCLES<br>out: tick"]
        LFSR["lfsr<br>16-bit Fibonacci<br>out: rnd[15:0]"]
        LVL["level_select<br>out: cnt_lo, cnt_hi,<br>min_gap, perfect_cycles"]
    end

    subgraph INPUTC["Input conditioning x4"]
        KC["key_conditioner<br>debounce + rising edge<br>out: press, held"]
    end

    subgraph CORE["Game core"]
        NS["note_scheduler<br>landing-slot booking<br>out: spawn_lane, spawn_val, spawn_en"]
        L0["lane_fsm 0"]
        L1["lane_fsm 1"]
        L2["lane_fsm 2"]
        L3["lane_fsm 3"]
        SU["score_unit<br>saturating BCD<br>+ multiplier FSM"]
    end

    subgraph OUT["Outputs"]
        PS["pulse_stretch x4<br>300 ms"]
        SEG["seg7_decoder x6<br>with blank"]
        HEX["HEX5:HEX0"]
        LED["LEDR6:LEDR3 hits<br>LEDR2:LEDR0 level"]
    end

    CLK --> TG
    CLK --> LFSR
    SW --> LVL
    KEY --> KC
    TG -- tick --> NS
    TG -- tick --> L0
    TG -- tick --> L1
    TG -- tick --> L2
    TG -- tick --> L3
    LFSR -- rnd --> NS
    LVL -- "cnt_lo, cnt_hi, min_gap" --> NS
    LVL -- perfect_cycles --> L0
    NS -- "spawn_en, spawn_val" --> L0
    NS -- "spawn_en, spawn_val" --> L1
    NS -- "spawn_en, spawn_val" --> L2
    NS -- "spawn_en, spawn_val" --> L3
    L0 -- lane_busy --> NS
    KC -- press --> L0
    KC -- press --> L1
    KC -- press --> L2
    KC -- press --> L3
    L0 -- "hit, perfect, miss" --> SU
    L1 -- "hit, perfect, miss" --> SU
    L2 -- "hit, perfect, miss" --> SU
    L3 -- "hit, perfect, miss" --> SU
    L0 -- "digit, blank" --> SEG
    L0 -- hit --> PS
    SU -- "score_bcd" --> SEG
    SEG --> HEX
    PS --> LED
    LVL --> LED
```

**Modularisation rationale (report Q1 material).** The design is a single clock domain at 50 MHz with one global `tick` strobe. Everything above `tick_gen` is tick-synchronous logic; everything below it is cycle-synchronous. The four lanes are four *identical instances* of one parameterised `lane_fsm` — this is what makes R1 "independent lanes" free, and it means the Post-Technology Map screenshots for Q4b only need one instance. The scheduler is deliberately the *only* module that knows about randomness and difficulty, so Demo Part B change requests about spawn rate, note range or playability are a one-line edit in one file.

---

## 3. The lane FSM (report Q2 material)

Four states, **one-hot encoded**. One-hot costs 4 flip-flops instead of 2 but makes the next-state logic a single AND-OR term per state, which is what you want when explaining LUTs in Q4c.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> COUNT : spawn_en and count_in nonzero
    COUNT --> COUNT : tick and count above 1
    COUNT --> ZERO : tick and count equals 1
    COUNT --> IDLE : press - early, note forfeited
    ZERO --> RESOLVE : press - hit
    ZERO --> RESOLVE : tick - window expired, miss
    RESOLVE --> IDLE : always, 1 cycle
    IDLE --> IDLE : press - inactive lane, streak broken
```

| State | Encoding | `digit` | `blank` | Notes |
|---|---|---|---|---|
| `IDLE` | `4'b0001` | `x` | `1` | HEX off (R5) |
| `COUNT` | `4'b0010` | `count` | `0` | Decrements once per `tick` |
| `ZERO` | `4'b0100` | `0` | `0` | Hit window open for exactly one tick |
| `RESOLVE` | `4'b1000` | `x` | `1` | Single-cycle output state |

**Moore vs Mealy — say this in the report.** The *display* outputs (`digit`, `blank`) are **Moore**: they are a pure function of the state register, so the 7-segment digits are glitch-free and hold steady for the whole tick. The *event* outputs (`hit`, `perfect`, `miss`) are **Mealy**: they assert combinationally on the press edge inside `ZERO`, so scoring latency is one clock cycle (20 ns) rather than one tick (250 ms). This deliberate mix is exactly the kind of justified design decision the rubric rewards over "we used Moore because it is safer".

**Perfect timing (R12).** A small `win_cnt` counts clock cycles since entry to `ZERO`. `perfect = press && (win_cnt < PERFECT_CYCLES)`. Everything else in the window is a normal hit.

### Multiplier FSM (inside `score_unit`)

```mermaid
stateDiagram-v2
    [*] --> M1
    M1 --> M2 : streak reaches 4
    M2 --> M4 : streak reaches 8
    M4 --> M4 : hit
    M1 --> M1 : hit
    M2 --> M2 : hit
    M4 --> M1 : any miss / early / dead-lane press
    M2 --> M1 : any miss / early / dead-lane press
```

Base hit = 1 point, perfect hit = 3 points, then multiplied by 1x / 2x / 4x. Any miss, early press, or press on a blank lane resets to 1x — this is the *mathematical* reason mashing loses (R11): a masher sits permanently at 1x and forfeits notes, while skilled play compounds.

---

## 4. Timing: one note's life

```mermaid
sequenceDiagram
    participant SCH as note_scheduler
    participant LANE as lane_fsm 2
    participant KEYC as key_conditioner 2
    participant SCORE as score_unit
    SCH->>LANE: tick 10 - spawn_en, count=4
    Note over LANE: HEX2 shows 4
    SCH->>LANE: tick 11 - decrement
    Note over LANE: HEX2 shows 3
    SCH->>LANE: tick 12,13 - decrement
    Note over LANE: HEX2 shows 2, then 1
    SCH->>LANE: tick 14 - enters ZERO
    Note over LANE: HEX2 shows 0, window open 250 ms
    KEYC->>LANE: press at +60 ms
    LANE->>SCORE: hit=1, perfect=1
    SCORE-->>SCORE: +3 x multiplier, streak++
    LANE->>LANE: RESOLVE then IDLE, HEX2 blanks
```

**Synchronisation (R6).** 12,500,000 cycles off a 50 MHz crystal is exact — there is zero accumulated quantisation error, so drift over the first 15 s comes only from the human alignment of song start to reset release. Rehearse the cue: one member holds SW0 up, the song is scrubbed to a downbeat and paused, then reset is released on the audible count-in. Budget 15 minutes of the Wed rehearsal for this alone.

---

## 5. Module specifications

Every timing constant is a `parameter`. This is not optional style — §2.5 of the brief requires it, Demo Part B is marked on it, and simulation is intractable without it.

### 5.1 `tick_gen` (reused, generalised from the reaction-time timer) — Owner A

```systemverilog
module tick_gen #(
    parameter int TICK_CYCLES = 12_500_000  // 250 ms @ 50 MHz = half-beat @ 120 BPM
)(
    input  logic clk,
    input  logic rst,        // synchronous, active high
    output logic tick        // single-cycle strobe
);
    localparam int W = $clog2(TICK_CYCLES);
    logic [W-1:0] cnt;
    always_ff @(posedge clk) begin
        if (rst)                       begin cnt <= '0; tick <= 1'b0; end
        else if (cnt == TICK_CYCLES-1) begin cnt <= '0; tick <= 1'b1; end
        else                           begin cnt <= cnt + 1'b1; tick <= 1'b0; end
    end
endmodule
```

> **Reuse note for the report:** the lesson timer counted milliseconds to a terminal value and stopped. Changed to a free-running modulo counter emitting a repeating single-cycle strobe, because the game needs a periodic beat reference rather than a one-shot elapsed-time measurement.

### 5.2 `key_conditioner` (reused debouncer + new edge detector) — Owner A

```systemverilog
module key_conditioner #(
    parameter int DEBOUNCE_CYCLES = 500_000   // 10 ms @ 50 MHz
)(
    input  logic clk,
    input  logic rst,
    input  logic key_n,      // raw active-low KEY
    output logic level,      // debounced active-high level
    output logic press       // single-cycle pulse on rising edge only  <-- R11
);
    // 2-flop synchroniser -> saturating debounce counter -> level
    // press = level & ~level_q   (edge only: holding a key can never score twice)
endmodule
```

**This module is the entire defence of R11's "holding".** Nothing downstream ever sees a level, only `press` pulses. Write the testbench that holds the key for 10 ms and asserts exactly one `press`.

### 5.3 `lfsr` (reused) — Owner D

```systemverilog
module lfsr #(
    parameter int W    = 16,
    parameter logic [15:0] SEED = 16'hACE1
)(
    input  logic clk, rst, en,
    output logic [W-1:0] rnd
);
    // Fibonacci taps 16,15,13,4. Free-running (en tied high) so the sequence
    // phase depends on how long the board has been on -> notes differ per run.
endmodule
```

> **Reuse note:** the lesson used the LFSR once per round to pick a delay. Here it free-runs and is sampled on every spawn decision; different bit-fields feed lane choice and countdown value so one sample yields two independent-looking numbers.

### 5.4 `level_select` — Owner A

```systemverilog
module level_select (
    input  logic [1:0] sw,             // SW2:SW1
    output logic [3:0] cnt_lo, cnt_hi, // initial countdown range
    output logic [3:0] min_gap,        // min ticks between successive landings
    output logic [23:0] perfect_cycles,
    output logic [2:0] level_led       // LEDR2:LEDR0, one-hot  <-- R13 hardware indication
);
```

| Level | `sw` | Count range | `min_gap` | Landing rate | Perfect window |
|---|---|---|---|---|---|
| Easy | `00` | 4–6 | 4 ticks | 1.0 notes/s | 120 ms |
| Medium | `01` | 3–6 | 2 ticks | 2.0 notes/s | 80 ms |
| Hard | `1x` | 1–9 | 1 tick | 4.0 notes/s | 40 ms |

All three exceed R7's 0.5 notes/s. **Demo the R8 15-second clean run on Medium** — Hard exists to show R13, not to be survived on camera.

### 5.5 `note_scheduler` — Owner D

The one genuinely novel module. It guarantees both R7 (enough notes) and R8 (playable) by booking landing slots before spawning.

```systemverilog
module note_scheduler #(
    parameter int BOOK_DEPTH = 16,   // future ticks tracked
    parameter int MAX_GAP    = 4     // force a spawn if this many ticks pass  <-- R7 floor
)(
    input  logic clk, rst, tick,
    input  logic [15:0] rnd,
    input  logic [3:0]  cnt_lo, cnt_hi, min_gap,
    input  logic [3:0]  lane_busy,       // one bit per lane
    output logic [3:0]  spawn_en,        // one-hot lane enable
    output logic [3:0]  spawn_val
);
    // booked[i] = 1 means some note already lands i ticks from now.
    // Each tick:  booked <= booked >> 1;
    //   1. candidate lane = rnd[1:0], candidate value = cnt_lo + (rnd[6:3] % (cnt_hi-cnt_lo+1))
    //   2. reject if lane_busy[lane]
    //   3. reject if booked[value] or any booked bit within +/- min_gap of value
    //   4. otherwise assert spawn_en[lane], set booked[value] <= 1
    //   5. if dry_cnt == MAX_GAP, relax rule 3 to the nearest free slot and spawn anyway
endmodule
```

Two properties fall out and both are worth a sentence in Q1:

- No two notes ever land on the same tick, and landings are `min_gap` ticks apart, so a single player's hands can always reach every note → **R8**.
- The `MAX_GAP` fallback bounds the worst-case dry spell, so the 15-second average can never fall below the floor → **R7**.

### 5.6 `lane_fsm` — Owner B

```systemverilog
module lane_fsm #(
    parameter logic [3:0] S_IDLE = 4'b0001, S_COUNT = 4'b0010,
                          S_ZERO = 4'b0100, S_RESOLVE = 4'b1000
)(
    input  logic clk, rst, tick, press,
    input  logic spawn_en,
    input  logic [3:0]  spawn_val,
    input  logic [23:0] perfect_cycles,
    output logic [3:0]  digit,
    output logic        blank,     // R5
    output logic        busy,
    output logic        hit, perfect, miss   // Mealy pulses to score_unit
);
    logic [3:0]  state, next;
    logic [3:0]  count;
    logic [23:0] win_cnt;
    // Moore: digit/blank from state+count.  Mealy: hit/perfect/miss.
    // COUNT + press  -> next = S_IDLE, miss = 1   (early press forfeits the note, R3/R11)
    // ZERO  + press  -> next = S_RESOLVE, hit = 1, perfect = (win_cnt < perfect_cycles)
    // ZERO  + tick   -> next = S_RESOLVE, miss = 1
    // IDLE  + press  -> miss = 1 (breaks multiplier only; no points lost)
endmodule
```

### 5.7 `score_unit` — Owner C

```systemverilog
module score_unit #(
    parameter int BASE = 1, PERFECT_BONUS = 3, MAX_SCORE = 99
)(
    input  logic clk, rst,
    input  logic [3:0] hit, perfect, miss,   // one bit per lane, may assert together
    output logic [3:0] score_tens, score_ones,
    output logic [1:0] mult_state
);
    // Simultaneous resolution (design decision): the four lanes' contributions are
    // summed combinationally in one cycle, so two lanes landing together both score.
    // Overflow (design decision): saturate at 99, do not wrap.
endmodule
```

### 5.8 `pulse_stretch` — Owner B

```systemverilog
module pulse_stretch #(parameter int LEN_CYCLES = 15_000_000)  // 300 ms, inside R2's 200-500 ms
(input logic clk, rst, trig, output logic out);
endmodule
```

### 5.9 `seg7_decoder` (reused, `blank` added) — Owner C

```systemverilog
module seg7_decoder (input logic [3:0] d, input logic blank, output logic [6:0] seg);
    // active-low segments; blank -> 7'b111_1111   <-- R5
endmodule
```

> **Reuse note:** added the `blank` input. The lesson version always drove a digit; R5 requires inactive lanes to be fully dark.

### 5.10 `top` — Owner D

```systemverilog
module piano_tiles_top (
    input  logic CLOCK_50,
    input  logic [9:0] SW,
    input  logic [3:0] KEY,
    output logic [9:0] LEDR,
    output logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5
);
    logic rst = SW[0];   // R10
    // generate: 4 x key_conditioner, 4 x lane_fsm, 4 x pulse_stretch
    // LEDR[6:3] <= stretched hit pulses;  LEDR[2:0] <= level_led
endmodule
```

---

## 6. Verification plan (Q3 is worth 2 of 9 marks — do not leave it to Sunday)

Every module gets a **self-checking** testbench. Markers run them against *deliberately broken* copies of your modules, so a bench that stimulates without asserting scores near zero.

| Testbench | Must assert | Fault it must catch |
|---|---|---|
| `tb_tick_gen` | exactly one `tick` per `TICK_CYCLES`, period stable after reset | off-by-one period |
| `tb_key_conditioner` | one `press` per bounce burst; **zero** extra presses while held for 100× debounce | debouncer passing glitches; level-instead-of-edge |
| `tb_lfsr` | no all-zero lock-up; period > 1000; two seeds diverge | wrong tap set |
| `tb_lane_fsm` | hit only inside `ZERO`; early press forfeits; `blank` in IDLE; `perfect` boundary at exactly `perfect_cycles-1` and `perfect_cycles` | window off-by-one; missing forfeit |
| `tb_note_scheduler` | over 500 ticks: no two landings on one tick; gap ≥ `min_gap`; rate ≥ 0.5 notes/s | booking table shift bug |
| `tb_score_unit` | saturation at 99; two simultaneous lane hits both count; multiplier resets on miss | overflow wrap |
| `tb_seg7_decoder` | all 10 digits + blank pattern | wrong segment map |
| `tb_system` | full round with scaled params: reset → spawn → hit → score visible on HEX5:HEX4 → reset clears | integration wiring |

**Rules the brief imposes, in order of how often they bite groups:**

1. `run_all_tests.sh` must exist, run everything, and print PASS/FAIL — model it on the Ed `simulate.sh`.
2. **Verilator 5 specifically.** ModelSim initialises to `X`, Verilator to `0`. Always drive `rst` for several cycles before the first assertion or you get a bench that passes in one simulator and fails in the other.
3. Override every timing parameter in the benches (`TICK_CYCLES = 20`, `DEBOUNCE_CYCLES = 4`). At real values a system test would need ~10^9 cycles.
4. Q3 requires **one waveform of a bench failing against a deliberately broken module**. Break `lane_fsm` by making `ZERO` accept a press one tick early, capture the failing waveform, then revert. Do this on **Day 5, and commit the broken copy on a branch** so the screenshot is reproducible.

---

## 7. Workload split

Four members, four vertical slices. Each member owns their modules **and** their testbenches — nobody hands off untested code.

| | **Audrey — Timing & Input** | **Josh — Lanes & FSM** | **Shiyao — Scoring & Display** | **Amelia — Integration & Verification** |
|---|---|---|---|---|
| RTL | `tick_gen`, `key_conditioner`, `level_select` | `lane_fsm`, `pulse_stretch` | `score_unit` (+ multiplier), `seg7_decoder` | `note_scheduler`, `lfsr`, `piano_tiles_top` |
| Benches | `tb_tick_gen`, `tb_key_conditioner`, `tb_level_select` | `tb_lane_fsm` (the big one) | `tb_score_unit`, `tb_seg7_decoder` | `tb_note_scheduler`, `tb_lfsr`, **`tb_system`**, `run_all_tests.sh` |
| Owns req | R6, R11 (hold), R13 | R1, R2, R3, R5, R11 (early) | R9, R12 | R0, R4, R7, R8, R10 |
| Report | Q3 (2 module waveforms), Q4c | **Q2 FSM diagram + encoding**, Q4b | Q3 (broken-variant waveform), Q4d | **Q1 block diagram**, Q4a, Q5 table, Ed upload |
| Demo role | Plays the song / cues audio | Narrates lanes + FSM | Narrates scoring + levels | Drives Part B live edit |

**Rules of engagement**

- One shared git repo. Branch per member, `main` must always compile in Verilator.
- `params.svh` is written **on Day 0 by D and frozen** — it is the interface contract. Changing a parameter name later breaks three people.
- Everyone writes their own contribution rows for Q5 as they go, not from memory on Day 10. SparkPlus opens after the deadline and will be cross-checked against this table.
- Attribution: any module copied from another member's Ed lesson gets a comment header naming whose it was. §2.4 requires it.

---

## 8. Seven-day schedule

```mermaid
gantt
    title Piano Tiles - kickoff to submission
    dateFormat YYYY-MM-DD
    axisFormat %a %d
    section Setup
    Kickoff, decisions, repo, params.svh   :done, d0, 2026-08-27, 1d
    section RTL
    Module RTL - all four members          :a1, 2026-08-28, 2d
    Module testbenches passing             :a2, 2026-08-29, 2d
    section Integration
    Top level wired, system TB             :b1, 2026-08-30, 1d
    First DE1-SoC bring-up                 :b2, 2026-08-31, 1d
    section Polish
    Playability and song sync tuning       :c1, 2026-09-01, 1d
    Broken-variant tests, Quartus captures :c2, 2026-09-01, 1d
    Code freeze, Ed upload, rehearsal      :c3, 2026-09-02, 1d
    section Assessment
    DEMO                                   :milestone, m1, 2026-09-03, 0d
    Report writing                         :e1, 2026-09-04, 3d
    Proofread and submit                   :e2, 2026-09-07, 1d
```

### Day 0 — Thu 27 Aug (tonight, 90 min together)

- Lock every §2.3 design decision. They are already proposed in §0 above — agree or amend, then write them down verbatim, because Q1/Q2 and the demo both ask you to justify them.
- D creates the repo, the Quartus project (**relative paths in the `.qsf`** — the checklist explicitly warns about this), `params.svh`, and empty module + bench files so nobody blocks.
- Pick the song and the BPM **tonight**. Every timing constant derives from it. 120 BPM is chosen above; if you pick a different song, recompute `TICK_CYCLES = 50_000_000 × 30 / BPM` for half-beats.

### Day 1 — Fri 28 Aug: RTL

Each member writes their modules from the skeletons in §5. Target: everything compiles in Verilator by end of day, correctness not yet expected.

### Day 2 — Sat 29 Aug: unit benches

All module benches self-checking and passing. `run_all_tests.sh` running green on `main`. **Gate: do not proceed to Day 3 until every unit bench passes.**

### Day 3 — Sun 30 Aug: integration

D wires `piano_tiles_top` and writes `tb_system` with scaled parameters (`TICK_CYCLES = 20`). Expect the first real bugs here — spawn one-hot decoding and reset fan-out are the usual suspects.

### Day 4 — Mon 31 Aug: hardware

Lab session. Programme the board. First contact with real 250 ms ticks. Check: lanes blank when idle (R5), LED flash visibly 300 ms (R2), score updates (R9), SW0 clears everything (R10). Fix what simulation hid.

### Day 5 — Tue 1 Sep: polish + Q4 harvest

- Play it. Tune `min_gap` and the count range until Medium is comfortably clean for 15 s (R8) and Hard is genuinely hard (R13).
- Run the mashing test: hold all four keys for 15 s, confirm the score is near zero versus skilled play (R11). **Record the two numbers** — the rubric rewards measured figures over claims.
- **Q4 capture session (allow 2 hours).** Before compiling, each member writes their ALM/BRAM prediction down — Q4a marks the *delta explanation*, which is impossible to write honestly after seeing the answer. Then compile and capture: Fitter summary, Post-Technology Map view of the `lane_fsm` state flip-flops, three interesting LUTs with their Boolean equations, Chip Planner view.
- Break `lane_fsm` on a branch, capture the failing waveform for Q3, revert.

### Day 6 — Wed 2 Sep: freeze + rehearse

- **Code freeze at midday.** After this only comments change.
- D uploads to the Ed Assignment 1 task. Verify on a *different machine* that the Quartus project opens and the tests run — the checklist asks for exactly this and it is where relative-path mistakes surface.
- Exclude `db/`, `incremental_db/`, and all of `output_files/` except the final `.sof`.
- **Rehearse Demo Part A end to end, twice, against the clock.** You have ten minutes for eight walkthrough items plus the live change. Narration is marked ("clearly narrated, design decisions explained unprompted").
- **Drill Part B.** Each member draws a mock change card and performs it in front of the others: *halve the perfect window; make Hard spawn twice as fast; change the flash to 500 ms; make an early press cost a point; narrow the countdown range to 2–4.* Each must be one edit in `params.svh` or `level_select`, followed by re-running the relevant bench. If any of these is not a one-line edit, **that is a design bug — fix it on Day 5, not on demo day.**

### Demo — Thu 3 Sep

Arrive with the board already programmed (the brief says so). Laptop with the song cued and paused on a downbeat. Run Part A in the brief's own order, which is the order the tutor's scoresheet uses.

### Days 8–11 — Fri 4 to Mon 7 Sep: report

- Fri: Q1 (D) and Q2 (B) drafted, diagrams exported.
- Sat: Q3 (C + A) with cropped, **annotated** waveforms.
- Sun: Q4 assembled from Tuesday's captures, split a/b/c/d across all four.
- Mon: Q5 table, the AI Statement appendix, full proofread, submit before 23:59.

---

## 9. Report allocation and the two traps

**Five pages, hard limit.** The template is mandatory and reformatting to cram counts as exceeding it. At 9 marks total, 5 belong to the report — this is not the afterthought it feels like on demo day.

| Section | Marks | Lead | Figure required |
|---|---|---|---|
| Q1 System design | 0.5 | D | Block diagram (§2 above, redrawn cleanly) |
| Q2 FSM design | 0.5 | B | FSM diagram + encoding table (§3) |
| Q3 Testing | 2.0 | C + A | System test + 3 module waveforms, one *failing* |
| Q4 Hardware mindset | 2.0 | all | 4+ Quartus screenshots with captions |
| Q5 Contributions | 0 (required) | D | Table only |
| AI Statement | 0 (required) | whoever used AI | Appendix, 1 page, outside the limit |

**Trap 1 — anonymity.** SIDs only. No names anywhere in the report, including in file metadata and screenshot title bars. Crop screenshots to the content.

**Trap 2 — the AI Statement.** If any AI tool touched design, code, benches or the report, you must attach the **full session exports** as separate PDF/`.md` files in the same Canvas submission, named e.g. `AI_<tool>_<what-for>.pdf`, plus a one-page Statement naming the tools, two or three prompt/response *excerpts*, and **one place the AI was wrong, how you caught it, and what you did**. A report without a Statement is not marked at all. Nominate one member on Day 0 to keep the export folder as you go — reconstructing it on Sunday night is miserable. *(This plan itself is an AI-generated artefact and belongs in that folder.)*

---

## 10. Risk register

| Risk | Likelihood | Mitigation |
|---|---|---|
| Q4 Quartus captures left to the last day | High | Hard-scheduled on Day 5 with the prediction written first |
| Testbenches vacuous, fail marker's broken variants | High | Fault table in §6; each member breaks a *teammate's* module on Day 5 and confirms the bench catches it |
| Part B change is not a one-line edit | Medium | Day 6 drill with five mock cards; every constant lives in `params.svh` |
| Song drifts out of sync | Medium | Exact 12.5 M-cycle tick; rehearse the reset-on-downbeat cue |
| Two lanes land together and the game is unplayable | Medium | Scheduler booking table makes it structurally impossible |
| Integration slips past Day 3 | Medium | Hard gate: no integration until all unit benches pass |
| `.qsf` uses absolute paths, project fails to open for marker | Low but fatal | Day 6 check-out on a different machine |
