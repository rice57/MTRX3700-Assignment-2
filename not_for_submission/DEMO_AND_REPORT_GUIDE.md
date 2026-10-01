# Demo & Report Guide

**Demo: Thu/Fri 3 Sep, during your lab session · 10 minutes, marked live**
**Report: Mon 7 Sep 23:59 · 5 pages · use the provided template (.tex / .docx)**

Group of **four**, so R12 and R13 are required and Part A has **nine** items.

> ⚠️ **Do not submit this file.** Working notes only. See `README.md` in this folder.

---

# 1. Before the demo

## Must do

- [ ] **Verification compile + program the board.** The `.qsf` had stale file
      references; they are fixed, but nobody has compiled since. Confirm
      `0 errors`, then commit the bitstream:
      `git add -f home/output_files/demo.sof`
- [ ] **Re-test playability at the new tempo.** `CLKS_PER_TICK` is now
      `42_857_143` (857 ms, two beats at 140 BPM) — 14% faster than the 1 s you
      tuned on. Replay the 15 s run.
- [ ] **Count notes in a 15 s run.** R7 needs ≥ 0.5 notes/s. Roughly 0.7 at the
      new tempo, but measure it.
- [ ] **Rehearse the song cue** — hold SW0 up, song scrubbed to a downbeat and
      paused, release reset on the count-in. Budget 15 minutes; it is item 7.
- [ ] **Rehearse the narration.** It is scored out of 10 and is the difference
      between 1 and 0.75 on every Part A item. See §3.
- [ ] **Drill Part B** — one card each, out loud. See §4.
- [ ] **Arrive with the board already programmed.** Programming time comes out
      of your 10 minutes.

## Board quirks

- **KEY0 is unreliable in its top-right corner.** Mechanical wear on our board,
  not a design fault — the debouncer treats all four keys identically. Press
  bottom-left, and **demo scoring on KEY1**.
- **Always set one of SW9/SW8/SW7.** With none set, `level_led = 000`, no LED
  lights, and `rng` falls through to the easy range. R13 requires the level be
  *"clearly indicated on the hardware"* — no LED reads as no level selected.

## LED and switch map (know this cold)

| Element | Meaning |
|---|---|
| `HEX3:HEX0` | lane countdowns, blank when idle |
| `HEX5:HEX4` | score, 00–99, saturating |
| `LEDR6:3` | lane hit indicators, ~300 ms flash (fixed by spec §2.1) |
| `LEDR2:1` | multiplier: `00`=×1, `01`=×2, `10`=×4 |
| `LEDR0` | perfect-hit indicator |
| `LEDR9:7` | level: SW9=low, SW8=medium, SW7=high (SW7 wins) |
| `SW0` | reset |

---

# 2. The song and tempo — settled

**Song: Crazy Frog, 140 BPM.** `CLKS_PER_TICK = 42_857_143` in
`home/rtl/piano_tiles_top.sv:12` = **857.14 ms per tick = exactly two beats at
140 BPM**. Notes appear, count down and land only on multiples of that, which is
what R6 means by a musically meaningful unit.

**Say this at item 7:** *"our tick is two beats at 140 BPM, so notes land on
every second beat."*

### The maths, if asked

$$\text{CLKS\_PER\_TICK} = 50{,}000{,}000 \times \frac{60}{\text{BPM}} \times \text{beats per tick}$$

140 does not divide 50 MHz evenly — the exact value is 42,857,142.857, so
rounding to `42_857_143` costs **0.14 cycles per tick = 2.9 ns**. Over the 15 s
R6 cares about that totals **~50 ns**, against a budget of half a beat
(**214 ms**). A margin of roughly four million times.

**What actually threatens sync is the human cue**, not the arithmetic. Rehearse it.

### If you need to change tempo again

| Tick = | Seconds | `CLKS_PER_TICK` |
|---|---|---|
| half-beat | 0.214 | `10_714_286` |
| one beat | 0.429 | `21_428_571` |
| **two beats (current)** | **0.857** | **`42_857_143`** |

⚠️ `tick_gen.v:4`'s **default** still says `50_000_000 // 500 ms @ 120 BPM` — a
stale comment on a default the top level always overrides. Harmless, but don't
read it out to a tutor.

---

# 3. Demo Part A — walkthrough (2 marks)

**Nine items** (we are a group of four, so R12 and R13 count). Each is marked
**0 to 1**:

| Score | Meaning |
|---|---|
| **1** | shown working **and detailed narrated** |
| 0.75 | works, but narration could be more detailed |
| 0.5 | partly shown, or needed prompting |
| 0.25 | attempted, mostly not working |
| 0 | not shown |

Note what separates 1 from 0.75: **narration, not function.** A perfectly
working item that is shown silently caps at 0.75.

| # | Demonstrate | Reqs | Who narrates |
|---|---|---|---|
| 1 | Four lanes counting down, varied initial values, inactive lanes blank | R1, R4, R5 | Josh / Amelia |
| 2 | Correct press in the 0-window scores **and** the lane's hit LED pulses visibly (200–500 ms) | R2 | Josh |
| 3 | A press outside the window (early **or** late) scores no points | R3 | Josh |
| 4 | Score updating on HEX5–HEX4 — **explain the overflow behaviour** | R9 | Shiyao |
| 5 | Reset (SW0): score and lanes cleared, game resumes | R10 | Amelia |
| 6 | Holding / mashing doesn't win — **explain the consequence beyond not scoring** | R11 | Audrey |
| 7 | 15 s of the chosen song, every note hit, in sync, cued by a group member | R6, R7, R8 | Audrey cues |
| R12 | A perfect hit scores extra; the multiplier engages **and drops**, by the rule you state | R12 | Shiyao |
| R13 | Three difficulty levels with a **visible** difference, level indicated on hardware | R13 | Audrey |

## ⭐ Narration is scored separately, out of 10

> *"Did you explain your design decisions unprompted? Not just what you built,
> but **why**. What you chose, what you tried first, why it didn't work, what you
> did instead — 'we tried X, it did Y, so we went with Z'."*

This is called **essential** for Part A. Prepare the stories; don't improvise.

### Ready-made "we tried X, it did Y, so we went with Z" stories

Each of these actually happened. Use the one attached to the item you're
narrating.

| Item | Story |
|---|---|
| **2** (hit LED) | *"We first drove the LED straight from `lane_fsm`'s `hit` output. That's a single clock — 20 ns — so the LED was electrically correct and completely invisible. We added `pulse_stretch` to hold it for 300 ms, inside R2's 200–500 ms band."* |
| **2 / R13** (LEDs) | *"Originally `level_select` drove the whole 10-bit LEDR bus and tied `LEDR[6:0]` to zero, so the hit indicators physically couldn't work. Since §2.1 fixes LEDR6:3 for hits, we narrowed `level_select` to export just its three indicator bits and assemble LEDR in the top level, so each block owns only the LEDs it's responsible for."* |
| **4** (score) | *"Our first version used `score / 10` and `score % 10` to split the digits — that synthesises a divider, which is a lot of logic for a number that never exceeds 99. We swapped to a lookup table generated at elaboration time, so the arithmetic happens at compile time and the chip just does a memory read."* |
| **4** (overflow) | *"We saturate at 99 rather than wrapping. Rolling 99 → 00 reads to a player as losing their score, and R9 asks for defined behaviour, not just that overflow is possible."* |
| **4** (BCD) | *"We considered keeping the score in BCD and incrementing it, but the score doesn't go up by one — a perfect at ×4 adds 12, and four lanes can resolve together for up to 48. Adding an arbitrary 0–48 to a BCD number needs add-3 correction on every digit, so we accumulate in binary and convert only for display."* |
| **6** (mashing) | *"Two mechanisms. The debouncer only emits a pulse on the rising edge, so holding a key scores exactly once no matter how long you hold — we tested that by holding for 400 clock cycles and asserting exactly one pulse. And an early press in `S_COUNT` forfeits the note and resets the multiplier, so a masher sits permanently at ×1 while accurate play compounds to ×4. That's the mathematical reason mashing loses, not just that it doesn't score."* |
| **7** (tempo) | *"Our first tick was 500 ms and the game was unplayable — notes arrived faster than we could react. We slowed it to one second, then set it to 857 ms, which is exactly two beats at 140 BPM for our song. 140 doesn't divide 50 MHz evenly, so we rounded: the error is 50 ns over 15 seconds against a budget of half a beat, 214 ms."* |
| **5** (reset) | *"We found a real bug here — the perfect indicator wasn't in the reset branch, so a lit LED survived SW0. Our `pulse_stretch` testbench now asserts that reset clears both indicators."* |
| **1** (lanes) | *"The four lanes are four instances of one parameterised `lane_fsm`, so 'four independent lanes' falls out of the structure rather than being four copies we'd have to keep in step."* |
| **R12** (multiplier) | *"×2 at 4 consecutive notes, ×4 at 8, and any miss drops straight back to ×1. The hit that triggers a promotion is still paid at the old rate — the promotion rewards the streak you've already achieved, it isn't retroactive."* |
| Verification | *"Every testbench was mutation tested: we deliberately broke each module and confirmed the bench fails. Our `seven_seg` bench initially passed against an inferred-latch bug, because the previous test had already left the display blank and the latch just held it. We fixed it by forcing the display to all-segments-on first — the general rule being that to test something goes to state X, you first have to force it to not-X."* |

## Practical reminders

- **Board must arrive already programmed.** Programming time comes out of your
  10 minutes.
- **KEY0 is unreliable in its top-right corner** — mechanical wear on our board,
  not a design fault. Press bottom-left, and **demo scoring on KEY1**.
- **Always set one of SW9/SW8/SW7.** With none set, no level LED lights and R13
  looks unmet.
- Item 3 says "early **or** late" — show both. Early is a press during the
  countdown; late is letting the window close.
- Item 5 says "game resumes" — don't just show it clearing, show it playing
  again afterwards.

---

# 4. Demo Part B — live change request (2 marks)

**The format has changed: you do NOT edit or re-run anything.** The tutor shows
one card; you open the code in any editor and, as a group:

| | Marks |
|---|---|
| Show the **module** that owns the behaviour | 0.5 |
| Show the **line(s) or parameter** you would change | 0.5 |
| **Explain the edit** — the new value and why it produces the requested behaviour | 1.0 |

That last mark: **1.0 for exact and unprompted**, 0.75 if you needed help,
0.5 if vague or prompted.

> If satisfying a card would mean restructuring a module, a **specific,
> code-referenced explanation of why the design makes it awkward** still earns
> credit. Don't bluff — explain the obstacle precisely.

## The four card styles, mapped to our code

Nearly everything lives in the parameter block at the top of
**`home/rtl/piano_tiles_top.sv`** (lines 12–24). Open that file first.

### Style 1 — Timing constants

| Card | File · line | Change |
|---|---|---|
| "LED flashes half as long" | `piano_tiles_top.sv:13` `CLKS_PER_PULSE` | `15_000_000` → `7_500_000`. It's a cycle count at 50 MHz, so 15 M = 300 ms; halving gives 150 ms. **Flag it:** that falls below R2's 200 ms floor. |
| "Perfect window half as long" | `piano_tiles_top.sv:14` `PERFECT_CYCLES` | `12_500_000` → `6_250_000` (250 ms → 125 ms) |
| "Beat twice as fast" | `piano_tiles_top.sv:12` `CLKS_PER_TICK` | `42_857_143` → `21_428_572`. Formula in the comment: `50_000_000 × 60 / BPM × beats_per_tick` |
| "Longer debounce" | `piano_tiles_top.sv:17` `DEBOUNCE_COUNTS` | `2500` = 50 µs. ⚠️ `debounce.sv` hardcodes `logic [11:0] count`, so values above 4095 silently break — a good "why this is awkward" answer. |

### Style 2 — Scoring rules

| Card | File · line | Change |
|---|---|---|
| **"A hit is now worth 2 points"** | `piano_tiles_top.sv:18` `BASE` | `1` → `2`. Passed straight into `score_unit`. |
| "Perfect worth 5" | `piano_tiles_top.sv:19` `PERFECT_BONUS` | `3` → `5`. **Say this:** it's the *total* value of a perfect note, not a bonus on top of `BASE` — `lane_fsm` asserts `hit` and `perfect` mutually exclusively. |
| "Score caps at 50" | `piano_tiles_top.sv:20` `MAX_SCORE` | `99` → `50`. Widths derive from it: `SCORE_W = $clog2(MAX_SCORE+1)` in `score_unit.sv:85`, so the register, adder and lookup table all resize automatically. |
| "×2 needs 6 notes" | `score_unit.sv:67` `STREAK_TO_M2` | `4` → `6`. `STREAK_W = $clog2(STREAK_TO_M4+1)` resizes the counter. |

### Style 3 — Mappings

| Card | File · line | Change |
|---|---|---|
| **"KEY0 and KEY1 must swap lanes"** | `piano_tiles_top.sv:97` | The lanes are a `generate` loop over `i`, with `.button(~KEY[i])`. Swapping means indexing KEY through a mapping instead of directly — e.g. a `localparam` array `KEY_MAP` and `~KEY[KEY_MAP[i]]`. **Honest answer:** the loop currently assumes lane *i* ↔ KEY *i* ↔ HEX *i*, so a swap is a small added indirection, not a one-character edit. |
| "Score moves to HEX1:HEX0" | `piano_tiles_top.sv:133-138` | Six explicit `seven_seg` instances; swap which `.bcd()` feeds which HEX. **Note:** §2.1 fixes this layout, so this would violate the spec. |
| "Multiplier LEDs move" | `piano_tiles_top.sv:147-150` | The whole LEDR bus is assembled in four `assign` lines — deliberately in one place. Change `LEDR[2:1]` to whichever bits. |

### Style 4 — Note behaviour

| Card | File · line | Change |
|---|---|---|
| **"Notes may only spawn 3 to 6"** | `piano_tiles_top.sv:22-24` | `EASY_MIN`/`EASY_MAX` etc. are parameters passed into `rng`. Set the pair to `4'd3`/`4'd6`. **Good point to make:** these were hoisted out of `rng.v` to the top level precisely so difficulty tuning is one place. |
| "Early press should cost a point" | `lane_fsm.sv:60-62` | `S_COUNT` + `press` currently sets `miss` and forfeits the note. `score_unit` would need a deduction path — it has no subtract today, only a saturating add. **Honest answer:** this needs a new behaviour in `score_unit`, plus a decision on flooring at zero. |
| "Mistimed press should not forfeit" | `lane_fsm.sv:60-62` | Remove the `state <= S_RESOLVE` so the lane stays in `S_COUNT`. **Say this:** we deliberately forfeit, because R11 requires an early press to carry a consequence beyond not scoring. |

### R12/R13 extension cards (we may get one)

| Card | Where |
|---|---|
| "Perfect window half as long" | `PERFECT_CYCLES`, `piano_tiles_top.sv:14` |
| "Multiplier maxes at ×2" | `score_unit.sv:137-139` — the `mult_next` priority chain |
| "Change what a level changes" | `piano_tiles_top.sv:22-24` spawn ranges; `level_select.v:20-22` for the switch→level mapping |

## How to run Part B as a group

1. **One person drives the editor.** Decide who now.
2. Open `piano_tiles_top.sv` **first** — it's the answer to most cards.
3. Say the module, then the line, then the value, then **why**: *"`CLKS_PER_PULSE`
   is a raw cycle count at 50 MHz, so 15 million is 300 ms; halving it to 7.5
   million gives 150 ms."*
4. If it's awkward, **say exactly why**, pointing at the code. That earns credit.

**Drill this tonight**: each person draws one card from the four styles and
performs it out loud. It is 2 of 9 marks and requires no working hardware.

---
# 5. Report — who does what

**5 pages hard. SIDs only — no names anywhere**, including file metadata and
screenshot title bars.

**Use the provided template**: `mtrx3700_a1_template.tex` or
`mtrx3700_a1_template.docx` from Canvas. Reformatting to cram in more content is
treated as exceeding the page limit. Keep the sections in the prescribed order.

| Q | Marks | Lead | Deliverable |
|---|---|---|---|
| Q1 System design | 0.5 | **Amelia** | Block diagram of modules + signals. Redraw the Mermaid diagram in the main `README.md`. |
| Q2 FSM design | 0.5 | **Josh** | `lane_fsm` diagram: states, one-hot encodings, transitions, I/O. Justify the encoding **and** the Moore/Mealy mix. |
| Q3 Testing | **2.0** | **Shiyao + Audrey** | See below |
| Q4 Hardware mindset | **2.0** | split a/b/c/d | See below |
| Q5 Contributions | 0 (required) | uploader | Table + name who uploads to Ed |
| Statement | 0 (required) | whoever used AI | 1 page, outside the limit |

## Q2 notes (Josh)

- **One-hot, 4 flip-flops** vs the reaction-time FSM's binary 2. Say why: the
  next-state logic collapses to a single AND-OR term per state.
- **Moore/Mealy is deliberately mixed.** `digit` and `blank` are Moore — pure
  functions of state, so the HEX digits are glitch-free. `hit`/`perfect`/`miss`
  are registered one-cycle pulses. Name the mix and the reason; the rubric
  rewards it over "we used Moore because it's safer".
- The "before" is `home/ed_lesson_originals/reaction_time_fsm_completed.sv`.

## Q3 notes (2 marks — the biggest single block)

Needs the **system test** + **3 module unit tests on different modules**, each
with an annotated waveform, and **at least one showing a bench failing against a
deliberately broken module**.

Suggested set, based on the mutation testing already done:

| Test | Why it's instructive |
|---|---|
| `top_level_tb` (system) | Caught a real scheduler double-grant: it re-granted a lane because `lane_busy` is a registered view and hadn't caught up. |
| `tb_score_unit` | 9 tests, 5/5 injected faults caught. Two DUT instances on the same stimulus at different `MAX_SCORE` **prove** the parameter is real, not hard-coded. |
| `key_conditioner_tb` | The R11 test: holding a key for 400 clocks yields **exactly one** pulse. Injected "level instead of edge" was caught. |
| `tb_seven_seg` | **Use this as the failing-test demonstration.** |

### The failing-test story — use the one that actually happened

`tb_seven_seg` originally **passed** against a `seven_seg` with the `default:`
arm removed — an inferred latch. The previous test had already left the display
blank, so the latch simply held that value and the check agreed with it. Fixed
by driving `bcd = 8` (all segments lit) before each out-of-range check, so a
latch holds the *opposite* of what's expected. Re-injected, now caught.

That's a real bug found in our own verification, with a general lesson: **to
test that something goes to state X, first force it to not-X.** That is exactly
the *"failing-test demonstration insightful"* the HD band asks for.

*(Alternative if you prefer: break `score_unit` to wrap instead of saturate and
capture the 99 → 00 roll.)*

### The "evidence of functional correctness" paragraph

Say specifically: expected values are derived **independently** of each DUT (a
bench that copies the module's own table agrees with itself); every bench was
**mutation tested**, with the injected faults and results recorded; the system
test runs the real scheduler, four real lane FSMs and the real beat generator
together, with continuous monitors on the one-hot and busy/grant invariants.

## Q4 notes (2 marks — all four parts need a working Quartus compile)

| Part | Marks | Lead | Content |
|---|---|---|---|
| a | 0.4 | Amelia | Predicted vs actual ALMs/BRAM + explain the delta |
| b | 0.6 | Josh | Post-Technology Map Viewer: `lane_fsm` state flip-flops; compare declared one-hot with what Quartus chose |
| c | 0.6 | Shiyao | Three LUTs from next-state or scoring logic: Boolean expressions, how you identified them, the Verilog lines that produced them |
| d | 0.4 | Audrey | Chip Planner screenshot + 3 reasons for the placement |

**Q4a — the prediction is already committed**, timestamped 1 Sep in the main
`README.md`, before the first full-design compile. Use it; that is what makes
the answer honest. The interesting question is whether `bcd_encoder`'s
2 × 128 × 4 = 1,024-bit tables became M10K memory or LUTs.

**Q4c hunting ground:** `score_unit`'s saturating comparator
(`int'(sum) >= MAX_SCORE`) and the multiplier next-state logic.

**Q4d strongest reason:** the six `seven_seg` decoders drive HEX pins directly,
so they get pinned to the I/O ring, and everything else clusters around them.

⚠️ **The Quartus licence expires 9 Sep.** The report is due the 7th. Get all Q4
captures done well before then — there is no margin.

## The AI Statement (required — a report without it is not marked)

Needs: which tools and what for, 2–3 representative prompt/response **excerpts**,
**one place the AI was wrong**, how it was detected, what was done about it, and
how the AI-generated code that was kept was tested and validated. Plus full
session exports as separate files in the same Canvas submission.

**Good "AI was wrong" example:** the assistant reported `FAIL_NO_SCORE` from the
system test as evidence that scoring was broken. It wasn't. The **testbench**
had a race — it drove `press` immediately after `@(posedge clk)`, racing the
DUT's own sampling at that edge, so the FSM saw the press a clock early, pulsed
`hit`, passed through `S_RESOLVE` and was back in `S_IDLE` before the check ran.
Detected by dumping the FSM state at the press. Fixed by driving on the negedge,
per `docs/WRITING_TESTBENCHES.md` step 5.

**Validation to state:** every module has a self-checking bench; each was
mutation tested by deliberately breaking the module and confirming the bench
fails; the full suite runs green in Verilator 5.

---

# 6. Submission checklist (brief §6)

- [ ] `.qpf`, `.qsf`, `.sdc`, all RTL, all testbenches
- [ ] **Relative paths only** in the `.qsf` — verified clean
- [ ] Exclude `db/`, `incremental_db/`, `output_files/` — **except the final
      `.sof`**, which must be included: `git add -f home/output_files/demo.sof`
- [ ] Project opens and compiles **on another machine**
- [ ] Test runner script present and reporting PASS/FAIL
- [ ] **Delete or exclude this folder** before submitting
- [ ] Report as **PDF** on Canvas, **one member only**, built from the provided
      template, SIDs only
- [ ] AI session exports attached as separate files
