# Integration plan (7 Oct, night)

Demo: Week 9 lab. Report: Mon 12 Oct.

## Status

| Part | State |
|---|---|
| Audio (Shiyao, Amelia) | On main: front end, features, classifier, `audio_to_game`, `audio_top` board project. Placeholder `templates.svh` |
| Video (Josh) | On main |
| Game + top (Audrey) | Merged on branch `integration` with the A2 top `shine_sing_top`: 42 tests pass |

**Audio to game:** `audio_to_game` replaces `game_test_io` (same outputs, pixel clock). One `vowel_valid` per sung note: after 3 non-rejected results with the gate open, then nothing until the gate closes. About 0.34 s, inside the 857 ms hit window.

## 1. Board test of the audio front end (Shiyao, first)

`audio_top` in the VM: `python3 scripts/compile_fpga.py audio_top`, program, press KEY0.

| Probe | Expect |
|---|---|
| Silence | HEX2 dark, HEX1-0 low (about 15-30), LEDR mostly off |
| Talk or sing | dB rises, LEDR bar grows, HEX2 lights while the sound lasts |
| Phone tone 440 Hz / 1 kHz | HEX5-3 = 038 / 085, steady |
| Stop the sound | HEX2 goes dark within a few ms |

Write down Fmax and slack per clock (the script prints them). Record templates only once this works.

## 2. Recording the templates (Amelia + Shiyao)

SignalTap (Tools > Signal Tap Logic Analyzer) in `audio_top`:
1. **Clock:** `fft_clk`. Node Finder filter: *Signal Tap: pre-synthesis*.
2. **Nodes** (search `*u_classifier*`): `feature`, `feature_valid`, `enable`.
3. **Sample depth:** 128 (about 11 s of singing; only gate-open frames are stored).
4. **Storage qualifier:** Conditional, `feature_valid = 1` AND `enable = 1`.
5. **Trigger:** `enable` rising edge, position **Pre**.
6. Save, say yes to adding it to the project, compile again, program from the SignalTap window.
7. Per vowel (ee, ah, oo, aw; the demo singer): Run Analysis, sing until the buffer fills, File > Export > CSV, radix hex (`ee.csv` ...).
8. `python3 scripts/train_templates.py templates.hex ee.csv ah.csv oo.csv aw.csv --rho 0.7`, check the confusion matrix, commit `rtl/audio/templates.svh`, compile: HEX2 now names the vowel.

If it never triggers, the gate is not opening: go back to step 1.

## 3. The A2 top (done on branch `integration`; Shiyao to PR)

`shine_sing_top` = Audrey's `step6_top` with `audio_side` + `audio_to_game` in place of the buttons, plus the audio PLLs. Project `shine_sing.qpf/.qsf/.sdc` (all 5 clocks, asynchronous groups). Audrey's leftovers are fixed and her benches restored. All 42 tests pass; the top lints clean.

Left to do:
1. PR `integration` to main.
2. In the VM: `python3 scripts/compile_fpga.py shine_sing`. Check the timing report lists all 5 clocks (the pixel clock comes from `derive_pll_clocks`; if it is missing, send the report).
3. Audrey: her step 2-4 tops and `tb_key_results` were not restored (step 6 replaces them); say if she wants them back.
4. Group: her branch had a different `images/photo.*` from Josh's; the one in `home/images/` is Josh's. Confirm which is right.

## 4. Then (everyone)

- System test through the full top: done (`tb_shine_sing_system`; the classifier's decision is replaced by `TEST_VOWEL`, so naming a real vowel is still tested only on the board once templates exist).
- Calibrate `DMAX` from the recordings.
- Rehearse the tutor-photo swap (one `.mif`, one compile).
- Report: Q2(a) the gate, fixed-point table, Q3 waveform (Shiyao).
