# Ed Lesson originals

Unmodified source from the Ed Lessons, kept for **attribution and reuse
documentation**. Brief §2.4 requires that reused modules are identified and
that every change to them is documented in the report; these files are the
"before" side of that comparison.

**Nothing in this folder is compiled.** It is not listed in `demo.qsf`, and it
is not in `tb/`, so `run_all_tests_verilator.py` does not pick it up. Three of
these files are unfinished lesson skeletons (`bcd_encoder_4.sv`,
`reaction_time_fsm.sv`, `system_tb.v`) which would fail to elaborate if they
were in the build; each sits next to its completed counterpart where one
exists.

| File | Lesson | Status | Where it went in the project |
|---|---|---|---|
| `bcd_encoder_4.sv` | L2 §4.3 BCD Encoder | skeleton, unfinished | generalised into `rtl/bcd_encoder.sv` |
| `bcd_encoder_4_completed.sv` | L2 §4.3 | **completed** | the lesson answer; see note below |
| `display.sv` | L2 §4.3 | complete | pattern reused by `score_unit` (encoder + `seven_seg` per digit) |
| `display_tb.sv` | L2 §4.3 | complete | superseded by `tb/tb_bcd_encoder.sv` |
| `reaction_time_fsm.sv` | L2 §3.4 Reaction Time FSM | skeleton | — |
| `reaction_time_fsm_completed.sv` | L2 §3.4 | **completed** | the "before" for `rtl/lane_fsm.sv` (report Q2) |
| `timer_completed.v` | L1 timer | **completed** | superseded — see the width note below |
| `reaction_time_fsm_tb.sv` | L2 §3.4 | complete | reference for `tb/tb_lane_fsm.sv` |
| `system_tb.v` | Reaction Time Game — Integration Test | skeleton, unfinished | superseded by `tb/top_level_tb.sv` — see below |

## bcd_encoder_4_completed.sv

The §4.3 exercise filled in, with the reasoning written out in comments. It is
verified exhaustively over all 2048 input values against an independent model
(including the lesson's own 1438 example) — but it is **your** lesson
submission, and Lesson 2 is separately assessed. Read the comments and make
sure the elaboration-time `initial` block and the registered read make sense
to you before submitting; §4.1's whole point is *why* those two things are
what make Quartus infer an M10K block.

The assignment does not use this module. `rtl/bcd_encoder.sv` is the same
technique parameterised, sized to the 0–99 score instead of 0–2047 — 1,024
memory bits instead of 32,768.

## reaction_time_fsm_completed.sv — the "before" for report Q2

This is the module brief §2.4 singles out:

> We expect the Reaction Time Game FSM module to be changed **significantly**;
> design and implement a custom FSM for the game logic (see report Q2).

`rtl/lane_fsm.sv` is that change, and this file is what it is being compared
*against*. Verified working: a smoke test drove the full round trip
(`S_RESET` → press → `S_COUNT_DOWN` → timer expiry → `S_COUNT_UP` with the LED
lit → press → `S_PAUSE` holding the score → press → `S_RESET`) and every stage
behaved. Two details worth carrying into Q2:

- **Binary state encoding**, 2 flip-flops, versus `lane_fsm`'s one-hot 4. That
  contrast is exactly the trade-off Q2 asks you to justify, and Q4b asks what
  encoding Quartus actually chose.
- The outputs are **mostly Moore but not purely so**: in `S_COUNT_DOWN`,
  `reset = (timer_value == 0)` depends on an input, not just the state. That
  is a Mealy output, and it is doing real work — it reuses the timer's own
  reset to flip it from down-counting to up-counting on the same edge the FSM
  changes state. Worth naming as a deliberate mix rather than leaving the
  report to claim "we used Moore throughout".

`assign button_edge = (button_pressed > button_q0)` is a correct rising-edge
detector for 1-bit operands (only `1 > 0` is true). `button_pressed & ~button_q0`
is the idiomatic spelling of the same thing if you would rather it read plainly.

## timer_completed.v — do NOT use this one in the game

The Lesson 1 timer, kept for attribution. The game uses `rtl/tick_gen.v`
instead, for two documented reasons (§2.4 reuse changes — both are good
report material):

1. **The counter width is hardcoded.** This file declares
   `reg [15:0] clk_cycles`, which is fine for the lesson's `CLKS_PER_MS = 50000`
   but breaks the moment the parameter is overridden upward. `piano_tiles_top`
   would have instantiated it with tens of millions of cycles for the beat
   tick. 16 bits saturate at 65,535, so `clk_cycles` wraps forever
   and **never reaches the terminal count — the timer never ticks and the whole
   game freezes.** Demonstrated in simulation: with `CLKS_PER_MS = 100_000`,
   `timer_value` stayed at 0 for 400,000 clock cycles. The updated version uses
   `logic [$clog2(CLKS_PER_MS)-1:0]`, which is precisely the parameterisation
   habit brief §2.5 is asking for.

2. **No `tick` output.** The game needs a periodic single-cycle beat strobe
   (R6); the lesson version only exposes `timer_value`.

The updated version also holds at 0 rather than underflowing when counting
down past zero.

## system_tb.v — the integration test skeleton

Brief §2.5 points at the Reaction Time Game integration test as the worked
example of overriding timing parameters in a system-level bench. This is that
file, but note what it actually is: **a skeleton.** Below the fixed port list
it says `// Your testbench code here!` and nothing else. The parameter-override
technique §2.5 is describing lives in the lesson text and in the completed
version, not in this file.

Two further mismatches meant it could not be used as a template directly:

- It is a **DE2-115** port list: `HEX0`–`HEX3` only, no `SW`, no `HEX4`/`HEX5`.
  Assignment 1 is a DE1-SoC and needs all six displays plus `SW` (reset on
  `SW0`, level on `SW9:SW7`).
- It instantiates `top_level`, not `piano_tiles_top`.

The project's system-level integration test is **`tb/top_level_tb.sv`**, which
takes from this file the idea §2.5 actually cares about: override the timing
parameters in simulation (a tick of tens of clocks instead of tens of millions)
so a full game round simulates in moments while the synthesised RTL stays
identical.
