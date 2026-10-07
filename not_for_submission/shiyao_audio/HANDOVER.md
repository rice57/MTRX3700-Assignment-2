# Handover: MTRX3700 Assignment 2, audio front end (Shiyao)

Written Tue 6 Oct 2026 for Claude Code in VS Code. Read this whole file before doing anything, then follow **First session** at the end.

---

## 1. Who, what, when

- **Student:** Shiyao, USyd MTRX3700 (Mechatronics 3), Semester 2 2026. Group of four building "Shine & Sing" on a DE1-SoC (no CPU).
- **Repo:** `MTRX3700-Assignment-2` (github.com/rice57/MTRX3700-Assignment-2), cloned at `~/Documents/GitHub/MTRX3700-Assignment-2`. A fresh repo for A2 (a copy, not the A1 repo), so A1 needs no freezing or tagging. Local `main` = `origin/main` = `64a5605` as of this note; **run `git pull` first**.
- **Branches:** only `main` and `origin/josh`, and `josh` is fully merged into `main`. Plan: Shiyao does the clean-up (task 0) directly on `main`, then branches `shiyao/audio` off it.
- **Already done:** `home/ED_CHALLENGE_ID` changed from 262254 to **262256** (the A2 Ed challenge), uncommitted. Git guardrails installed for this project (`.claude/settings.json` + `.claude/hooks/block-dangerous-git.sh`, untracked: Shiyao decides whether to commit or `.gitignore` them).
- **Baseline (6 Oct, Verilator 5.050, `python3` not `python` on this Mac):** 0 passed, 22 failed. Every failure is the same single error, `rtl/band_energy.sv:34: Cannot find include file: 'mel_map.svh'`; the other lines are only `EOFNEWLINE` warnings. For a real baseline before the clean-up, move `band_energy.sv` out of `rtl/` temporarily (do not commit that), run again, put it back; or wait for Amelia to push `mel_map.svh`.
- **Deadlines:**
  - Integration with Amelia: **Wed 7 Oct**.
  - Demo + individual Q&A: Week 9 lab (this week).
  - Report (5 pages max, group): **Mon 12 Oct 23:59**.
- **Shiyao is examined individually** (Q&A 2 + random "change cards" at the demo). Every module must be something Shiyao can explain line by line and modify live. Prefer explaining and asking Shiyao to predict over silently writing code.

## Progress and the workbook (read first)

- **Shiyao follows along in the MTRX3700 workbook, tab "A2 · Shiyao: Audio front end".** Its sections are numbered exactly like the tasks in §5 (Task 0 … Task 7; Task 2 has 2a window and 2b level/gate/dB; Task 3 has steps a–g). Use the same numbers and step letters in every plan and report, e.g. "Task 3, step c (headroom)".
- **Status (6 Oct, 17:00):** Tasks 0 and 1 done (`c830385`, `618edbe` on `main`; branch `shiyao/audio`). Task 2 done but **not committed** (files staged). Task 3 plan written, waiting for approval.
- **Explain before acting.** Shiyao is examined on this code. Every plan says, in plain words, what each step changes, where the code comes from (which Ed workspace folder or lesson), and what a choice costs. Keep each approval small (a few steps), then show the result.
- **Decided for Task 3** (from the workbook's "Three decisions"):
  1. Headroom: divide by 4 inside `low_pass_conv`: `y_data <= W'(acc >>> 2);`. Note `acc` is 40 bits with 16 fraction bits, so `acc[31:16]` is ×1, `acc[33:18]` is ÷4, and `acc[29:14]` would be ×4 (the earlier plan had this backwards). Test with a full-scale tone.
  2. Self-checking benches now for `fft_input_buffer`, `fft_mag_sq`, `fft_find_peak`, `mic_load` (+ `tb_decimate`); `i2c_master` and `set_audio_encoder` later, before the code upload.
  3. Stop after steps a–c for a check, then d–g.
  (Shiyao confirms these in Claude Code; if he answers differently, his answer wins.)

## 2. Shiyao's scope (from the repo README, "Team split")

| Item | Rung | Status |
|---|---|---|
| Codec + `mic_load`, decimation 48 → 12 kHz, window, FIFO, FFT, mag², peak bin on HEX5–3 | R-A0 (Pass A) | **Window done** (verified). Rest of the pipeline is **not in the repo yet** |
| Level in dB on HEX1–0, LEDR9–0 envelope bar, the gate (noise floor + margin) | R-A1 (Pass B) | **`audio_level.sv` done** (verified) |
| Audio clock-domain crossing (BCLK → FFT clock) | Must-have | To do |
| Tests: gate, dB, window, decimator | Must-have | Gate/dB/window done; decimator to do |
| Report: Q2(a) the gate; Q3 one audio module | Report | To do |

Not Shiyao's: Mel bands, log/normalise, classifier wiring, enrolment, HEX2 (Amelia); video (Josh); game, top level, `.sdc`, system test (Audrey). Shiyao helps Amelia with fixed point and dB/log.

### Aiming for HD, not Pass

The audio rungs are cumulative: R-A0/A1 (Pass) → R-A2 8 bands (Credit) → R-A3 normalised, "same vowel twice as loud → same lane" (Distinction) → R-A4 24 log-Mel (HD). Amelia builds R-A2 to R-A4, but every one of them runs on Shiyao's front end, and the group mark also needs the must-haves (timing, CDC, tests) and the report/demo. What Shiyao's part needs for HD:

- **Headroom (R-A3 depends on it).** `low_pass_conv` taps have gain ~3.15, so keeping the top 16 bits wraps inputs above about ±10,400 (−10 dBFS). A loud vowel then wraps and its spectrum is garbage, so "twice as loud → same lane" fails. Pick the output bits (or scale by 1/4) so a full-scale input cannot wrap, and test it with a loud tone.
- **Window on (R-A2+).** Leakage smears energy across Mel bands; the Hamming window is what keeps neighbouring bands apart (Audio Ladder §7.1 numbers go in the report).
- **A gate that classifies only real voice.** Gating is the biggest single factor in accuracy (83 % with the gate, 57 % without, MP §11). Optional upgrade if HEX2 flickers: frame hysteresis (open after 2 loud frames, close after 8 quiet).
- **A clean mag² stream for `band_energy`:** 1024 contiguous words per frame, bit-reversed, 33-bit, so bands are never silently reset.
- **Must-haves that cap the grade:** every crossing through FIFO/synchroniser/handshake; BCLK and FFT clocks constrained and passing timing; benches that catch broken modules.
- **Help Amelia reach R-A4:** benches for `band_energy` and `normalise_log` (she has none), check her log2 against the same leading-one idea as the dB display, and the fixed-point format table for the whole audio chain (report Q2).

## 3. Files in this folder (`not_for_submission/shiyao_audio/`)

All verified in Verilator 5.020 with the repo's flags (`-Wall --Wno-fatal --Wno-TIMESCALEMOD --timing --assert`). Lint on both RTL files is clean.

| File | Goes to | What |
|---|---|---|
| `window_function.sv` | `home/rtl/audio/` | Hamming window. ROM (`$readmemh`) of 1024 × Q1.15, one multiply, keeps bits [30:15], 2-clock latency, `x_ready = y_ready` |
| `gen_hamming.py` | `home/scripts/` | Run from `home/`: writes `data/hamming_1024.hex`: `min(32767, floor(w*32768 + 0.5))`, w = 0.54 − 0.46·cos(2πn/(N−1)) (same as `audio_model.hamming()`) |
| `hamming_1024.hex` | `home/data/` | The ROM contents. `INIT_FILE` defaults to `data/hamming_1024.hex`, relative to `home/`, where both the test runner (`chdir_to_project_root`) and Quartus run; Josh's ROMs use `images/...` the same way. Add it to the `.qsf` |
| `tb_window_function.sv` | `home/tb/audio/` | 3 frames (+0x4000, −0x4000, +0x4000) with gaps; every output vs the formula; symmetry; ends = 1310 (0.08 × 0x4000, truncated); centre ≥ 16380; exactly 3 frames. Prints `ALL TESTS PASSED: window_function` |
| `audio_level.sv` | `home/rtl/audio/` | Level `s`, minimum-tracker floor `nf`, `voice_active`, `level_db` (held 2¹³ samples), `led_bar[9:0]` |
| `tb_audio_level.sv` | `home/tb/audio/` | 0.6 s noise → 1.5 s sung tone → 1.0 s noise at 48 kHz. Independent 64-bit integer model checks `s`, `nf`, `voice_active`, `level_db`, `led_bar` every sample. Prints `ALL TESTS PASSED: audio_level` |

### `audio_level` recipe (per 48 kHz sample, 16 fraction bits on `s` and `nf`)

```
s  += (|x|<<16 − s) >>> 8                       level, τ = 256 samples (5.3 ms)
nf += (s − nf) >>> 11   if s < nf               floor falls fast (43 ms)
      (s − nf) >>> 19   else if voice_active    rises very slowly while someone sings (hold_sh = 4)
      (s − nf) >>> 15   otherwise               rises slowly in a quiet room (0.68 s)
voice_active = (s >> 2) > nf                    open when 12 dB above the floor (K = 4)
nf reset = 4096 << 16 (1/8 full scale)
level_db = ((8·e + next 3 bits) · 3) >> 2, clip 99, e = leading-one position of s minus 16
led_bar[i] = (e >= 6 + i)                       6 dB per LED; a quiet room (~50 LSB) lights none
```

- The `nf` update uses the **new** `s` (same order as the mini-project Python `gate()`), and `voice_active` from the previous sample.
- dB reads 0 to 2.23 dB below 20·log₁₀(s). Full-scale sine (mean |x| = 20860) reads 85; 32767 reads 89.
- Bench results: gate opens 0.2 ms after the tone starts, stays open for all 1.5 s, closes 3.3 ms after it ends, never opens in noise.
- Mutants that the bench catches (checked): no fast fall (`s < nf` branch removed), K = 2 instead of 4, no hold while open, dB "next 3 bits" off by one. Keep these as the "markers break our modules" evidence for the report.

## 4. Repo facts that matter

- **Tests:** `python3 home/scripts/run_all_tests_verilator.py` (or `... tb_audio_level` for one). Today `common.collect_verilog_files` globs `rtl/` and `tb/` **non-recursively** (task 0 changes that). Pass string: `ALL TESTS PASSED`. README requires `$fatal` on the first mismatch (both benches do this) and Verilator **5.050**.
- **Every testbench build compiles every RTL file in `home/rtl/`.** Amelia's `band_energy.sv` does `` `include "mel_map.svh" ``, and **`mel_map.svh` is not in the repo** (generated by her `gen_mel_map.py`). Expect every test to fail to build until she commits it. Check this first; do not "fix" her file, tell Shiyao.
- **Top level** is still the A1 `piano_tiles_top` (CLOCK_50, SW, KEY, HEX0–5, LEDR). It has no audio ports and uses LEDR for game indicators, which conflicts with "LEDR9–0 envelope bar". Audrey owns the top; raise it, don't edit it.
- `demo.qsf` already has the `AUD_*` and `FPGA_I2C_*` pins. It also lists `rtl/key_conditioner.v`, which does not exist (Quartus will fail on it).
- **Josh's `video_side.sv`** is the model to copy: one wrapper with a documented port list "for Audrey to interface with". Shiyao's equivalent is `audio_side.sv` (§5 task 4).
- Useful existing modules: `synchroniser.sv` (2-flop, 1 bit), `cdc_latch.sv` (req/ack bundle crossing), `seven_seg.sv` (with `blank`), `bcd_encoder.sv`.
- **Amelia's modules (no testbenches yet):**
  - `band_energy #(NSamples=1024, W=33, NBands=24, BAND_W=W+7)`: wants `mag[32:0]` with `mag_valid` high for **1024 consecutive clocks per frame in bit-reversed order** (as the FFT delivers). It resets its counter and sums whenever `mag_valid` is low. Pulses `band_valid` with `band_sum`.
  - `normalise_log #(NBands=24, BAND_W=40, FW=16, LOG_FRAC=8)`: `band_valid` → `busy` → `feature_valid`, `feature[24][16]` (log2 minus the mean, offset by 2^(FW−1)).
- **Ed workspaces are downloaded** to `~/MTRX3700/ed_workspaces/` (folder names are Ed's default `home`, `home (1)` … `home (7)`; each also has a `.zip`). Checked contents:

  | Folder | What it is | Use |
  |---|---|---|
  | `home (6)` | **Mini-Project pitch-detect workspace**: `top_level.sv`, `fft_pitch_detect.sv`, `decimate.sv`, passthrough `window_function.sv`, `fft_output_buffer.sv`, `display.sv`, `seven_seg.sv`, `fft_ip_r22sdf/` (FFT.v + 9 files), `mic/` (PLLs + `set_audio_encoder.sv`), `sim_models/` (`dcfifo.v`, `wm8731_model.sv`), `fft_pitch_detect_tb.sv`, `test_waveform.hex`, `FFT_stream.qsf/.sdc` | the base. Its `async_fifo.v`, `fft_find_peak.sv`, `fft_input_buffer.sv`, `fft_mag_sq.sv`, `low_pass_conv.sv`, `mic/mic_load.sv`, `mic/i2c_master.sv` are **empty stubs**: replace them with the rows below (its README says the same) |
  | `home` | Lesson 3 Task 2.1: `i2c_master.sv` (Shiyao's answer; old TODO comments remain but the code is filled in), `set_audio_encoder_tb.sv` | → `mic/i2c_master.sv` |
  | `home (1)` | Lesson 3 Task 2.2: `mic_load.sv` (Shiyao's answer), `mic_load_tb.sv` | → `mic/mic_load.sv` |
  | `home (2)` | Lesson 3 mic-input workspace: its `mic_load.sv` and `i2c_master.sv` are 1-line stubs; has `clock_divider.sv`, `adc_pll.sv`, `mic_input_tb.sv`, `WM8731.qsf` | reference only (LED bar, codec bench) |
  | `home (3)` | Lesson 4 Task 3.2a: `fft_input_buffer.sv` (answer), `async_fifo.sv` (Shiyao's generated dcfifo), `tb_fft_input_buffer.sv` | → `fft_input_buffer.sv`, `async_fifo` |
  | `home (4)` | Task 3.2b: `fft_mag_sq.sv` (answer), `tb_fft_mag_sq.sv` | → `fft_mag_sq.sv` |
  | `home (5)` | Task 3.2c: `fft_find_peak.sv` (answer), `tb_fft_find_peak.sv` | → `fft_find_peak.sv` |
  | `home (7)` | A2 provided classifier: `classifier.sv`, `tb_classifier.sv`, `templates.svh`, `templates_test.svh/.hex`, `train_templates.py`, `make_test_templates.py` | → `rtl/audio/`, `tb/audio/`, `scripts/` (Amelia has not added them) |
  | `~/MTRX3700/Mini-Project/low_pass_conv.sv` | the fixed one-multiplier filter (Ed fix) | → `low_pass_conv.sv` (the workspace copy is a stub) |

  Before copying, run each lesson bench in its own folder (`simulate.sh`) to confirm the answer passes, then the full `fft_pitch_detect_tb.sv` in `home (6)` once the stubs are replaced. Keep the lesson benches: they become the repo's tests for those modules (README wants one per module). Not downloaded and not needed yet: the A2 audio notebook, `audio_model.py`, `vowel_to_hex.py`.
  - `fft_input_buffer` reads the FIFO in one 1024-word burst once it is full, so the FFT input is contiguous; confirm the FFT output (and so `mag_valid`) is too, for `band_energy`.
  - The workspace `window_function` has ports `x_valid, x_ready, x_data[W-1:0], y_valid, y_ready, y_data` and parameters `W, NSamples`; ours uses `N`. Rename to `NSamples` (or override by name) when swapping.

  Mini-project pipeline order (BCLK side, 3.072 MHz): `mic_load` → `decimate` (low-pass + keep 1 in 4) → `window_function` → `fft_input_buffer` (async FIFO) → FFT side (18.432 MHz): `FFT` → `fft_mag_sq` → `fft_find_peak`. So the window runs on the 12 kHz stream in the audio clock, before the FIFO.
- Use the **fixed** one-multiplier `low_pass_conv.sv` from `~/MTRX3700/Mini-Project/` (Ed fix), not the workspace's original.

## 5. Tasks, in order (each has a "done when")

0. **Repo clean-up, on `main`** (one commit, after telling the team: nobody should have unpushed work while files move).
   - **Delete (A1 leftovers):** `home/ed_lesson_originals/`; `not_for_submission/DEMO_AND_REPORT_GUIDE.md` and `ORAL_EXAM_PREP.md` (A1 notes); rewrite `not_for_submission/README.md` (it describes the A1 files; keep the "exclude this folder from the Ed upload" rule).
   - **Ask the owner before deleting:** `not_for_submission/mp2_reference/` and `home/rtl/display.sv` (Josh's Barcode Reader mini-project; `display.sv` is not in the `.qsf`); `level_select.v`, `pulse_stretch.sv`, `piano_tiles_top.sv`, `top_level_tb.sv` and their benches (Audrey's game; keep until her A2 top exists).
   - **Organise by side** with `git mv` (keeps history):
     ```
     home/rtl/common/  bcd_encoder, seven_seg, synchroniser, cdc_latch, debounce
     home/rtl/video/   col_profiles, conv3x3, debug_views, edge_1d, edge_frame_ram, image_rom, key_finder,
                       lane_extract, peak_pick, picture_roms, raster_source, sobel, video_pll, video_side
     home/rtl/game/    lane_fsm, note_scheduler, score_unit, tick_gen, rng, level_select, pulse_stretch, piano_tiles_top
     home/rtl/audio/   band_energy, normalise_log (+ ours)
     home/rtl/sim/     vga_monitor_model (simulation model, never synthesised)
     home/tb/{common,video,game,audio,system}/   the matching benches
     home/data/        .hex recordings, hamming_1024.hex, test_waveform.hex
     ```
   - **Make the scripts follow:** in `home/scripts/common.py`, `collect_verilog_files` must search subfolders (`Path(directory).rglob(suffix)`); add `-I<dir>` for every `rtl/` subfolder to the Verilator command (in `run_all_tests_verilator.py` and `simulate.py`) so `` `include "mel_map.svh" `` still resolves; same for `run_all_tests_modelsim.py`. Update the `rtl/...` paths in `demo.qsf` so Quartus still compiles (full new Quartus project comes later).
   - **Leave for later:** the new Quartus project (rename, new top, 4 clocks in the `.sdc`, drop the missing `rtl/key_conditioner.v` line); `home/README.md` is still the A1 scaffold README.
   - Done when: `python3 home/scripts/run_all_tests_verilator.py` gives the same pass/fail list as the baseline taken before the move (task 1 takes the baseline first), and the team knows the new paths.
1. **Set up.** `git pull`; run `/git-guardrails-claude-code` in this repo; Verilator 5.050 is installed. Run the test script once and record what passes and fails **before task 0**. After task 0 is committed and pushed (Shiyao pushes, not Claude), `git checkout -b shiyao/audio`.
   - Done when: the baseline is written down and the branch exists.
2. **Bring in the verified files** (§3 table) on `shiyao/audio`, and add `data/hamming_1024.hex` to the `.qsf`.
   - Done when: `run_all_tests_verilator.py tb_window_function` and `... tb_audio_level` both print `ALL TESTS PASSED` with the repo's own script.
3. **Import the pitch-detect pipeline for R-A0** (from the Ed files Shiyao supplies): codec + `mic_load` → one-multiplier low-pass → `decimate` ÷4 → async FIFO (BCLK → FFT clock) → `window_function` (replace the passthrough; compare its ports first) → FFT → mag² → find-peak → BCD → HEX5–3. Write `tb_decimate.sv`: `decimate` contains the low-pass filter, so check that `y_valid` pulses exactly once per 4 filter outputs and each kept value equals the filter output at that moment (a ramp does not come out as 0, 4, 8 through the filter); catch "keeps 1 in 3".
   - Done when: the workspace's own pitch-detect bench passes with the new window (peak bin unchanged for `test_waveform.hex`; `vowel_to_hex.py ah --peak` gives the expected bin), plus `tb_decimate` passes.
4. **Write `audio_side.sv`**, the one wrapper for Audrey (copy the header style of `video_side.sv`). Draft port list to agree with Audrey and Amelia:
   - In: `CLOCK_50`, `reset` (per-clock synchronised), `AUD_ADCDAT`, `AUD_BCLK`, `AUD_ADCLRCK`; out: `AUD_XCK`, `FPGA_I2C_SCLK`; inout: `FPGA_I2C_SDAT`.
   - Out to the top: `peak_k[9:0]`, `level_db[6:0]`, `led_bar[9:0]`, `voice_active`, `vowel[1:0]`, `vowel_valid`, `reject`, and the clock each one lives in (document it).
   - `audio_level` runs in the BCLK domain on the 48 kHz samples. `voice_active` crosses to the FFT clock through `synchroniser` (1 bit). `level_db` and `led_bar` are multi-bit: cross with `cdc_latch` (never raw).
   - Done when: it compiles with `-Wall` and a short `tb_audio_side` (or the system test) shows peak bin and dB from a `.hex` input.
5. **Integrate with Amelia (Wed 7 Oct).** Checklist:
   - `mel_map.svh` committed; her two modules get testbenches (README requires one per module).
   - Confirm the L4 mag² output really is 1024 **contiguous** valid words, bit-reversed, 33-bit. If the FFT can stall mid-frame, `band_energy` silently resets: test it.
   - Pass B feature: `peak_k` zero-extended to one 16-bit word, D = 1. Higher rungs: D = 24 from `normalise_log`.
   - Classifier `enable` = `voice_active` through `synchroniser` into the FFT clock.
   - Classifier `DMAX = 65535` is **not** "off": the largest distance is D × 65535. Set `DMAX = 2^DW − 1` (DW = 22 at D = 24) or calibrate it.
   - A closed gate does **not** clear `result`: blank HEX2 on `!voice_active || reject`, never on `result` alone. The game takes a hit only when `reject = 0`.
   - Vote ties go to class 0 (ee). M = 5 frames × 85 ms = 0.43 s must fit inside the game's hit window.
   - Enrolment: SignalTap trigger position **Pre**, as in the lesson text.
   - Done when: one simulation feeds a vowel `.hex` through the pipeline into the classifier and the result is checked.
6. **Board (needs the FPGA).** Probes: tones → HEX5–3 = round(f·1024/12000) (440 Hz → 038, 1 kHz → 085); silence → HEX2 blank, dB low; 2 s vowel → dB rises, gate opens. SignalTap on `s`, `nf`, `voice_active`. Timing Analyzer: BCLK and FFT clocks constrained and passing.
7. **Report material.** Q2(a): the gate (floor tracker, K = 4 margin, rates and what they mean in ms, why the floor rises at 2⁻¹⁹ while open, the held-vowel limit of about 2.4 to 2.8 s from MP §9 and §10). Q3: one audio module with an annotated waveform. Note each AI mistake caught (the 1-page AI Statement needs at least one).

## 6. Open questions to resolve, not guess

- Whether Verilator 5.050 finds `mel_map.svh` from `rtl/audio/` without `-I` (add it anyway).
- The exact port names of the workspace's passthrough `window_function.sv` (match them so it drops in).
- Who owns LEDR in the A2 top (README says envelope bar; the A1 top uses it for the game).
- Clock names and frequencies for the `.sdc` (50 MHz, BCLK, FFT clock 18.432 MHz from `adc_pll`, 25 MHz pixel): confirm with Audrey.

## 7. Working rules for this repo

- Name the workbook task and step in every plan and summary (see "Progress and the workbook").

- One branch per person; merge to `main` only when the whole test script passes. Never push, force-push or delete branches without Shiyao saying so (git-guardrails enforces this).
- Do not edit teammates' files (`band_energy`, `normalise_log`, `video_side`, the top). Write the issue down for Shiyao to raise.
- Every new module gets a self-checking bench that computes its own expected values, stops with `$fatal`, prints `ALL TESTS PASSED: <name>`, and is shown to fail on at least one deliberately broken copy.
- Writing style for anything report-bound: dot points with a bold lead, no em dashes, no filler, numbers checked by running them.
- When Shiyao asks "why", explain with the mini-project slide it comes from (§9 gate/dB, §10 Audio Ladder, §12 classifier, §13 enrolment).

## 8. Which skill to use when

Claude picks skills automatically when a request matches; Shiyao can force one with `/name`. The Karpathy rules in `~/.claude/CLAUDE.md` are always on (think first, keep it simple, change only what was asked, define the check).

| Situation in this project | Skill |
|---|---|
| Before writing `audio_side.sv` or the integration: agree the shape first | `/superpowers:brainstorming`, then `/superpowers:writing-plans`, then `/superpowers:executing-plans` |
| Stress-test the plan or the `audio_side` port list before the meeting with Amelia/Audrey | `/grill-me` |
| Any new module (`decimate`, `audio_side`): write the bench first, see it fail, then the RTL | "use TDD" (`/superpowers:test-driven-development`) |
| A bench fails, Verilator won't build, peak bin is wrong on the board | "debug this" (`/superpowers:systematic-debugging`) |
| Before saying anything is done | `verification-before-completion` (automatic): show the `ALL TESTS PASSED` line |
| First thing in this repo | `/git-guardrails-claude-code` |
| End of each session | `/handoff`; next session starts with "read the handoff file and continue" |
| Shiyao needs a concept for the Q&A (FFT bins, CDC, fixed point, minimum tracker) | `/eli5 <topic>` for a quick picture, `/teach <topic>` to be quizzed properly |
| Need Verilator, Quartus, SignalTap or DE1-SoC docs | "research <topic>" (Agent Reach); `/deep-research <question>` for a bigger cited answer |
| Report sections | write them, then "remove AI-isms from <file>" (`avoid-ai-writing`) |
| No skill fits | "find a skill for <task>" (`find-skills`) |

## 9. First session

1. Read this file, `README.md` (repo root) and `home/rtl/video_side.sv`.
2. Baseline (task 1): already known to be 0/22 because of `mel_map.svh` (§1). Get the real baseline with `band_energy.sv` set aside temporarily, unless Amelia has pushed it.
3. Plan task 0 with `/superpowers:writing-plans` and show the plan (file moves, script changes, deletions needing an owner's OK) before moving anything. Then do it on `main`; Shiyao commits and pushes.
4. Branch `shiyao/audio`, do task 2 and show both `ALL TESTS PASSED` lines from the repo's own script.
5. Plan task 3 from the Ed workspace table in §4 (files already downloaded).
