# Oral Exam Prep — MTRX3700 Assignment 1

**5%, individual, straight after the demo (Thu 3 Sep).**

> ⚠️ **Do not submit this file.** Study notes only.

## Format

- **2–4 spoken sentences** per subquestion. ~60 seconds each; the tutor keeps time.
- Every subquestion has a hint. Stuck for ~15 s and the tutor reads it — **no penalty**.
- Four categories: Verilog fundamentals · combinational & sequential logic ·
  FSMs/SystemVerilog/memory · FPGA hardware & tools.
- Registered academic adjustments: tell your tutor at the start.

## How to answer

**Name the mechanism, then say why it matters.** Two sentences of substance beats
thirty seconds of hedging. If you can attach it to something in *our* design,
do — the oral is right after the demo and concrete beats generic.

**If you don't know: say what you do know and take the hint.** It costs nothing.
Silence costs the whole minute.

---

# The four sample questions — model answers

These are published as samples, so answer them cold.

### S1 · Blocking vs non-blocking

**i) What does "blocking" literally mean?**

> It blocks the statements after it from executing until it completes. A
> blocking assignment with `=` takes effect immediately and in order, so the
> next line sees the new value. A non-blocking `<=` evaluates its right-hand
> side straight away but schedules the update for the end of the timestep, so
> every non-blocking assignment in that block sees the *old* values.

**ii) Which goes where, and why never mix?**

> Non-blocking in clocked/sequential blocks, blocking in combinational blocks.
> Non-blocking models what flip-flops actually do — they all sample the old
> state simultaneously on the edge — so a shift register works regardless of
> the order you write the lines. Mixing them in one clocked block makes the
> result depend on statement order, which is a classic simulation-versus-
> synthesis mismatch: the simulator picks one interpretation and the synthesiser
> may pick another.

> 💡 **We hit this.** `pulse_stretch` briefly had `out_perfect = 1'b1;` — a
> blocking assignment among non-blocking ones in an `always_ff`. Verilator
> flagged it as `BLKSEQ` and we changed it to `<=`.

### S2 · Latches in clocked blocks

**i) Is `else` self-assignment needed in a clocked block?**

> No. The latch rule comes from *combinational* blocks — `always_comb` or
> `always @(*)` — where if some path leaves a signal unassigned, the signal has
> to remember its old value, and the only way to do that combinationally is a
> latch. A clocked block already has a flip-flop, which is storage by
> definition, so not assigning simply means "hold", which is exactly what you
> want.

**ii) What hardware implements the hold?**

> Either a multiplexer in front of the D input feeding the Q output back around,
> or the flip-flop's clock-enable input, which stops it capturing at all. On a
> Cyclone V the register has a real enable pin, so the fitter usually uses
> that — it costs nothing, whereas the mux costs a LUT input.

### S3 · Clocked vs continuous lookup table

**i) What difference to when the answer appears?**

> A clocked read is registered, so the data appears one clock edge after you
> present the address. A continuous `assign` is combinational — the answer
> appears after propagation delay, within the same cycle, no clock needed.

**ii) What would you see on the score display, and where does it matter?**

> On the board, nothing — one clock at 50 MHz is 20 nanoseconds, so the digits
> lag the internal score by an interval no human could perceive. It matters in
> the testbench: if you sample on the same edge that changed the score you read
> the *previous* value and get a false failure.

> 💡 **We use the clocked version.** `bcd_encoder`'s registered read is what
> makes Quartus recognise it as memory; a combinational read would synthesise as
> a pile of LUTs. `tb_score_unit`'s `apply()` task deliberately waits two clocks
> — one for the score register, one for the ROM read.

### S4 · Parameter overrides in testbenches

**i) Why is the override needed for simulation?**

> At 50 MHz one real second is 50 million clock cycles, and our beat tick is
> nearly 43 million. Simulating a full game round would take on the order of a
> billion cycles, which is hours of runtime and a waveform file of gigabytes.
> Scaling the parameter down to a handful of cycles makes the same behaviour
> observable in milliseconds.

**ii) What does the override change in the synthesised design?**

> Nothing at all. The override lives in the testbench's instantiation; the
> module's default applies whenever nothing overrides it, and that is the value
> Quartus compiles. The RTL under test is byte-identical to what goes on the
> FPGA, which is the entire point — otherwise you would be verifying a different
> circuit from the one you ship.

---

# Category 1 · Verilog Language Fundamentals

### 1.1 · `reg`, `wire`, `logic`

**Stem:** A student says "`reg` becomes a flip-flop and `wire` becomes a wire."

**i) Is that true? What actually decides whether a flip-flop appears?**

> No — it's a common misreading of the keyword. `reg` and `wire` are about *how
> a signal is assigned*: `reg` is assigned procedurally inside an `always`
> block, `wire` is driven by a continuous `assign`. What creates a flip-flop is
> being assigned inside a **clocked** always block. A `reg` assigned in
> `always @(*)` is pure combinational logic with no storage at all.

**ii) What does `logic` change?**

> `logic` unifies the two for any signal with a single driver, so you stop
> having to pick based on how you happen to assign it. The one thing it can't do
> is model a net with multiple drivers — that still needs `wire`.

> *Hint (i): what kind of always block is it in?*
> *Hint (ii): what's the one thing wire can do that logic can't?*

### 1.2 · Width and truncation

**Stem:** Quartus warns *"truncated value with size 32 to match size of target (12)"*.

**i) Where does a 32-bit value come from if you never declared one?**

> Unsized integer literals and `int` parameters are 32 bits by default, and
> Verilog evaluates an expression at the width of its widest operand. So
> `count + 1` is computed at 32 bits and then truncated when assigned to a
> 12-bit target.

**ii) When is that harmless, and when is it a real bug?**

> Harmless when the real value always fits the target — the discarded bits are
> always zero. It's a genuine bug when the target is too narrow for the range
> the design can reach.

> 💡 **Live example:** `debounce` declares `logic [11:0] count`, which caps at
> 4095. Set `DELAY_COUNTS` above that and the comparison never becomes true, so
> the debouncer never settles and no press is ever registered — it fails
> silently. The fix is `$clog2(DELAY_COUNTS)`, which is what `tick_gen` does.

### 1.3 · `parameter` vs `localparam`

**i) What's the difference?**

> A `parameter` can be overridden when the module is instantiated; a
> `localparam` cannot — it's internal and fixed. You use `parameter` for the
> knobs a caller should turn, and `localparam` for values derived from them that
> must stay consistent.

**ii) Why derive widths from parameters instead of fixing them?**

> So that changing the knob resizes the hardware with it. In `score_unit`,
> `SCORE_W = $clog2(MAX_SCORE + 1)` means dropping `MAX_SCORE` to 50 shrinks the
> register, the adder and the lookup table automatically. If the width were
> hardcoded, raising the limit would silently overflow instead.

### 1.4 · `generate` and `genvar`

**Stem:** The four lanes come from a `generate` loop rather than four copies.

**i) What does `generate` actually do?**

> It's replication at elaboration time — before synthesis. The tool unrolls the
> loop and emits four independent copies of the logic inside it, exactly as if
> you'd typed them out. `genvar` is a compile-time index, not a signal; it
> doesn't exist in hardware.

**ii) Is it a loop at runtime?**

> No, and that's the key point. All four lanes exist physically and operate
> simultaneously on every clock edge — nothing iterates. The benefit is that
> there is one description to fix when something's wrong, so the four lanes
> can't drift out of step with each other.

### 1.5 · `always_comb` vs `always @(*)`

**i) What does `always_comb` add?**

> It infers the sensitivity list from everything read inside, the same as `@(*)`,
> but it also executes once at time zero and — importantly — the tool checks at
> elaboration that no other process assigns the same variables. So a genuine
> multiple-driver mistake becomes an error rather than a race.

**ii) When would `@(*)` behave differently?**

> `@(*)` doesn't always see signals read inside a function called from the
> block, so the block can fail to re-evaluate when those change — a simulation
> bug that doesn't exist in the synthesised hardware. `always_comb` is stricter
> about this.

### 1.6 · Part-selects

**Stem:** `digits[4*d +: 4]` where `d` is a loop variable.

**i) What does `+:` mean and why not `[4*d+3 : 4*d]`?**

> It means "start at this bit and take this many going up". The plain form is
> illegal when the bounds are variables — a part-select needs a constant width
> known at compile time. `+:` splits it: the start can vary at runtime, the
> width stays fixed at 4.

**ii) What hardware does that become?**

> A multiplexer. A fixed-width window sliding to a variable position is exactly
> what a mux does, so it's cheap — no barrel shifter needed.

---

# Category 2 · Combinational & Sequential Logic

### 2.1 · Metastability and synchronisers

**Stem:** The switches and buttons pass through two flip-flops before use.

**i) What goes wrong without it?**

> A button is asynchronous — it can change at any moment, including inside the
> flip-flop's setup-and-hold window. When that happens the flop can go
> metastable: its output sits between logic 0 and 1 for an unbounded time.
> Anything reading it may resolve it differently, so two parts of the design can
> disagree about whether the button was pressed.

**ii) Why does a second flop help — does it guarantee correctness?**

> It gives the first flop a full clock period to settle before anything else
> looks at it. It doesn't *guarantee* anything — metastability has no bounded
> resolution time — but it pushes the mean time between failures out to
> astronomical figures. It's a probability argument, not a proof.

> *Hint (ii): think mean time between failures, not "fixed".*

### 2.2 · Debouncing

**i) What physically happens when you press a mechanical button?**

> The contacts don't close cleanly — they bounce apart and together several
> times over a few milliseconds. Electrically that's a burst of edges, so a
> single physical press looks like many presses to logic running at 50 MHz.

**ii) How does the counter approach fix it, and what sets the constant?**

> The debouncer only accepts a new level once the input has been *stable* for
> `DELAY_COUNTS` cycles; any burst shorter than that resets the counter and is
> rejected. The constant has to exceed the worst-case bounce but stay well below
> the fastest genuine press, so there's a wide window — ours is 2500 cycles,
> 50 µs.

### 2.3 · Edge detection (this is our R11 answer)

**i) How do you turn a level into a one-cycle pulse?**

> Register the level to get a one-cycle-delayed copy, then AND the current level
> with the inverse of the delayed one: `press = level & ~level_q`. That's true
> for exactly one clock, on the rising edge only.

**ii) Why does it matter for the game?**

> R11 says holding a key must not score repeatedly. Nothing downstream of the
> conditioner ever sees the level — only the pulse — so holding a button
> produces exactly one scoring event no matter how long you hold it. Our
> testbench holds a key for 400 clock cycles and asserts the pulse count is
> exactly one.

### 2.4 · Synchronous vs asynchronous reset

**i) What's the difference?**

> A synchronous reset is sampled on the clock edge like any other input, so it
> only takes effect on an edge. An asynchronous reset appears in the sensitivity
> list and takes effect immediately, whether or not the clock is running.

**ii) Which did you use and why?**

> Synchronous throughout. SW0 goes through a two-flop synchroniser and then acts
> as an ordinary input on every clocked block. It's easier to time — it's just
> data on a path the analyser already checks — and it avoids recovery and
> removal timing problems on reset release. The cost is that it needs a running
> clock, which we always have from the 50 MHz oscillator.

> 💡 One module has **no** reset at all: `rng`. Its LFSR is seeded by an
> `initial` statement, which Quartus turns into the register's power-up value.
> That's deliberate — resetting it would make every game produce the identical
> note sequence.

### 2.5 · Counters and rollover

**Stem:** A free-running counter compared against a terminal value.

**i) Why `cnt >= LIMIT-1` rather than `cnt == LIMIT`?**

> Because you act on the cycle *before* wrapping, so the period is exactly
> `LIMIT` cycles rather than `LIMIT+1`. Using `>=` instead of `==` is also
> defensive: if the counter ever started at an unexpected value it still
> recovers, whereas `==` could miss the single matching value and free-run.

**ii) How wide must the counter be?**

> Enough to hold `LIMIT-1`, which is `$clog2(LIMIT)` bits. Deriving it means the
> counter resizes if the limit changes; hardcoding it is how you get a timer
> that silently never fires.

### 2.6 · Setup, hold and slack

**i) What is setup time, and what is slack?**

> Setup time is how long data must be stable *before* a clock edge for the
> flip-flop to capture it reliably. Slack is the margin: how much earlier than
> required the data actually arrived. Positive slack means the path meets
> timing.

**ii) Ours reports +0.17 ns. What does that mean and what if it were negative?**

> It means the worst path in the design still has 0.17 ns to spare at 50 MHz —
> tight-sounding but met, and the design is correct at that frequency. Negative
> slack would mean data arriving too late to be captured reliably, so the fix is
> to shorten the logic path — pipeline it, simplify the expression — or run the
> clock slower.

---

# Category 3 · FSMs, SystemVerilog & Memory

### 3.1 · Moore vs Mealy

**i) What's the difference?**

> A Moore output depends only on the current state, so it's stable for the whole
> state duration and changes only just after a clock edge. A Mealy output
> depends on the state *and* the current inputs, so it can change part-way
> through a cycle — which makes it faster to respond but glitchy.

**ii) Where did you mix them, and why?**

> In `lane_fsm`, `digit` and `blank` are Moore — pure functions of the state —
> so the 7-segment display is glitch-free and holds steady for the whole beat.
> The scoring events are computed from the state together with the press, then
> registered, so they respond in the cycle the press arrives instead of waiting
> for the next beat. The mix is deliberate: display wants stability, scoring
> wants latency.

### 3.2 · State encoding

**i) One-hot versus binary — what's the trade-off?**

> One-hot uses one flip-flop per state — four for our four states — but the
> next-state logic for each state collapses to a single AND-OR term, so it's
> shallow and fast. Binary uses only `ceil(log2 N)` flip-flops but needs decode
> logic to work out which state you're in. FPGAs have far more flip-flops than
> you usually need, so one-hot often costs nothing real.

**ii) Does Quartus keep the encoding you declared?**

> Not necessarily — it may re-encode if it thinks another scheme fits better,
> and you check what it actually chose in the Post-Technology Map Viewer. That's
> exactly what report question 4b asks for: compare the encoding you declared
> with the one that ended up on the chip.

### 3.3 · Block RAM inference

**i) What makes Quartus put an array into a memory block?**

> A read from the array inside a clocked block with a non-blocking assignment.
> That registered-read shape is what the M10K physically is — address in on the
> edge, data out registered — so the tool can map it directly.

**ii) What stops it?**

> Reading combinationally, needing more ports than the block provides, or the
> array being small enough that distributed logic is cheaper. Our `bcd_encoder`
> tables are only 2 × 128 × 4 = 1024 bits, so Quartus may well decide LUTs are
> cheaper than committing a whole 10 kbit block — either outcome is defensible,
> and explaining which happened is the mark.

### 3.4 · `initial` blocks and synthesis

**Stem:** An `initial` block fills the lookup table, but students are told
`initial` isn't synthesisable.

**i) Why does this one work?**

> Because it's pure constant computation with no timing in it. Quartus evaluates
> it at elaboration — before synthesis — and emits the results as the memory's
> power-up contents, which get baked into the bitstream. None of the divides and
> modulos become hardware; they happen once on the build machine.

**ii) What kind of `initial` would not work?**

> Anything that models behaviour over time — delays, waits, sequences of
> assignments — because there is no hardware that "runs" statements. That's
> testbench territory. The synthesisable case is specifically memory and
> register initialisation.

### 3.5 · `typedef enum` for states

**i) What does it buy over `localparam`?**

> Type safety and readability. The states are a distinct type, so assigning a
> plain integer or a value from a different enum is flagged rather than silently
> accepted, and simulators and the Quartus FSM viewer display the state *names*
> instead of bit patterns.

**ii) Does it change the hardware?**

> No — you still specify the encoding, and it synthesises identically to
> localparams with the same values. It's purely a design-time aid.

### 3.6 · Distributed vs block RAM

**i) What's the difference?**

> Block RAM is a dedicated hard memory block on the die — large, but you get it
> in fixed granularity. Distributed RAM is built from the LUTs in the logic
> fabric — small and flexible, but it consumes the same resource you need for
> logic.

**ii) Which suits a small table?**

> Distributed, usually. Spending a 10 kbit block on a 1 kbit table wastes 90% of
> it, and if the design is short of logic rather than memory, the trade goes the
> other way. It's a fitter decision, and the fitter report tells you what it
> chose.

---

# Category 4 · FPGA Hardware & Tools

### 4.1 · What an ALM is

**i) What's inside one?**

> On a Cyclone V, an Adaptive Logic Module has a fracturable 8-input lookup
> table that can be split into two smaller independent functions, plus two full
> adders and two flip-flops. "Adaptive" is the fracturing — one ALM can serve
> one big function or two small ones.

**ii) Why does the fitter report ALMs rather than gates?**

> Because the ALM is the physical unit being allocated. A LUT implements *any*
> function of its inputs by table lookup, so a gate count is meaningless — a
> 4-input AND and a 4-input XOR cost exactly the same.

### 4.2 · Timing analysis

**i) What is the `.sdc` file for?**

> It tells the timing analyser what the clock actually is — ours declares
> `CLOCK_50` with a 20 ns period. Without it the tool has no timing requirement
> to check against, so "timing met" would be meaningless. It also declares false
> paths for the switches, buttons, LEDs and displays.

**ii) Why are those declared false paths?**

> Because they have no meaningful timing relationship to the clock. A human
> pressing a button and an LED being looked at are not synchronous events, so
> constraining them would make the tool optimise paths that don't matter, at the
> expense of ones that do.

### 4.3 · Verilator vs ModelSim

**i) What differs between them for uninitialised registers?**

> ModelSim is a 4-state simulator: registers start as `X`, meaning unknown.
> Verilator is 2-state and starts everything at 0. So a register that hasn't
> been reset reads as X in one and 0 in the other.

**ii) What habit does that force?**

> Always drive reset before asserting anything, and arm any continuous monitor
> only after the first reset. Otherwise a bench can pass in one simulator and
> fail in the other for reasons that have nothing to do with the design — and
> the submission is run in Verilator 5 specifically.

### 4.4 · Simulation versus synthesis mismatch

**i) What is it, and give a cause.**

> It's when the simulated behaviour and the synthesised hardware differ, which
> is the worst class of bug because the tests pass and the board misbehaves.
> A classic cause is mixing blocking and non-blocking assignments in a clocked
> block, where the simulator resolves an ordering the synthesiser doesn't.

**ii) How do you defend against it?**

> Follow the assignment rules strictly, take the linter's warnings seriously
> rather than suppressing them, and complete every `case` and `if` so nothing is
> left to inference. We caught exactly this: Verilator's `BLKSEQ` warning on a
> stray blocking assignment in `pulse_stretch`.

### 4.5 · Place and route

**i) What does the fitter actually decide?**

> Which physical ALM each piece of logic goes into, and which routing wires
> connect them. It's an optimisation against the timing constraints — it will
> place connected logic close together to shorten paths.

**ii) Name reasons the placement looks the way it does.**

> Pin locations dominate: our six 7-segment decoders drive HEX pins directly, so
> they get pulled to the I/O ring on that edge of the die and everything feeding
> them clusters nearby. The design is also tiny relative to the device, so the
> fitter has enormous freedom and packs it into one small region rather than
> spreading it. And the single global clock gets a dedicated clock network, so
> clock distribution doesn't constrain placement at all.

### 4.6 · `.sof`, `.pof` and warnings

**i) What's the difference between a `.sof` and a `.pof`?**

> A `.sof` is an SRAM object file loaded straight into the FPGA's configuration
> RAM over JTAG — instant, but volatile, so it's gone when power drops. A `.pof`
> programs the on-board configuration flash so the design reloads itself at
> power-up.

**ii) Our build reports ~200 warnings. Is that a problem?**

> Most are pin assignments for board peripherals the design doesn't use — the
> project carries the whole DE1-SoC pinout, and unused assignments are simply
> ignored. The ones that matter are inferred latches, implicit nets, undriven
> signals and truncation on something you thought was wide enough. Knowing which
> warnings are noise is the actual skill; our build script filters the known-
> harmless ones so anything left is worth reading.

---

# Questions about *our* design

The oral follows the demo, so be ready for these.

| Question | Answer in one breath |
|---|---|
| Why saturate the score at 99? | R9 asks for *defined* overflow. Wrapping to 00 reads to a player as losing their score, so we clamp. |
| Why a lookup table instead of `score/10`? | `/` and `%` synthesise a divider — a lot of logic for a number that never exceeds 99. The table is computed at elaboration and costs a memory read. |
| Why not keep the score in BCD? | The score doesn't increment by one — a perfect at ×4 adds 12, and four lanes can resolve together for 48. Arbitrary BCD addition needs add-3 correction per digit. |
| Why is `PERFECT_BONUS` a total, not a bonus? | `lane_fsm` asserts `hit` and `perfect` mutually exclusively, so a perfect note only ever contributes one term. The name is legacy from the group's interface contract. |
| How does the multiplier stop mashing? | Any miss — including pressing on a blank lane — drops it to ×1, and an early press also forfeits the note. A masher sits permanently at ×1 while clean play compounds to ×4. |
| Why is the hit LED stretched? | The `hit` pulse is one clock, 20 ns. We hold it 300 ms so a human can see it, inside R2's 200–500 ms band. |
| What sets the beat? | `tick_gen` divides 50 MHz by `CLKS_PER_TICK` = 42,857,143, giving 857 ms — exactly two beats at our song's 140 BPM. |
| Why one-hot in `lane_fsm`? | Four flip-flops instead of two, but the next-state logic per state is a single AND-OR term. Flip-flops are the resource we have spare. |
| How do you know the testbenches are any good? | Every one was mutation tested — we broke the module deliberately and confirmed the bench fails. A bench that can't fail proves nothing. |
| What's the most interesting bug you found? | Our `seven_seg` bench passed against an inferred-latch bug, because the previous test had left the display blank and the latch just held it. To test something reaches state X you must first force it to not-X. |

---

# Quick self-test

Cover the answers. If you can't do these in two sentences, revise that section.

1. Why must `<=` and `=` never mix in one clocked block?
2. Why doesn't an unassigned register in a clocked block create a latch?
3. What single property of a lookup-table read makes Quartus choose block RAM?
4. Why does a testbench override a timing parameter, and what does that change on the FPGA?
5. Why two flip-flops on an asynchronous input, and what does it *not* guarantee?
6. What does +0.17 ns of setup slack mean?
7. Why is `press = level & ~level_q` the answer to R11?
8. Where in our design is a Mealy output, and why is it Mealy?
9. Why is `$clog2` used for counter widths instead of a fixed number?
10. Why does a `.sof` disappear when the board is power-cycled?
