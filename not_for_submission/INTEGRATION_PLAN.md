# Integration plan (7 Oct, evening)

Demo: Week 9 lab. Report: Mon 12 Oct.

## Status

| Part | State |
|---|---|
| Audio front end (Shiyao) | Done on `shiyao/audio`: gate, dB, peak bin, features + classifier inside `audio_side`, `audio_to_game` for the game. 12 audio benches pass |
| Features + classifier (Amelia) | On main, with a placeholder `templates.svh`. Real templates need recordings |
| Video (Josh) | Done on main |
| Game + top (Audrey) | `audrey` branch: renderer, view mux, `piano_tiles_game`, `step6_top` (vowel from buttons) |
| main | Builds again (placeholder templates) |

`shiyao/audio` merged with main passes all 36 tests, with Amelia's `templates.svh`.

## The audio to game interface

`audio_to_game` replaces Audrey's `game_test_io`: same outputs (`vowel`, `vowel_valid`) in the pixel clock.
- One `vowel_valid` per sung note: sent after 3 non-rejected results with the gate open, then nothing until the gate closes. (The classifier gives a result every 85 ms; `piano_tiles_game` counts every pulse as a press.)
- Latency about 0.34 s, inside the 857 ms hit window.
- Inputs: `audio_side`'s `voice_active`, `result`, `reject`, `result_valid` (FFT clock).

## Recording the templates (now; needs only `audio_top`, not the full top)

1. In the VM: `git pull`, checkout `shiyao/audio`, open `home/audio_top.qpf`.
2. SignalTap, clock `fft_clk`. Nodes (in `audio_side:u_audio|classifier:u_classifier`): `feature`, `feature_valid`, `enable`. Storage qualifier: `feature_valid && enable` (one row per frame, gate open). Trigger: `enable` rises, position **Pre**.
3. `python3 scripts/compile_fpga.py audio_top`, program, then one capture per vowel (ee, ah, oo, aw; the demo singer). Export each as CSV, radix hex.
4. `python3 scripts/train_templates.py templates.hex ee.csv ah.csv oo.csv aw.csv --rho 0.7` (D = 24 is read from the capture; `--rho 0.7` matches the classifier's 7/10, the script's default is 0.9). It prints a confusion matrix. Commit `templates.svh`, recompile: HEX2 should now name the vowel.

## Next steps

**Amelia + Shiyao**
1. Record the templates (above). Calibrate `DMAX` from the same recordings.

**Audrey** (her branch, before it can merge)
1. Delete the root `rtl/`, `tb/`, `images/` (copies of `home/`).
2. Move her benches from root `tb/` into `home/tb/`, and `game_test_io.sv` into `home/rtl/`.
3. Keep one `video_pll.sv` (it is in both `rtl/common/` and `rtl/video/`).
4. Retire the A1 top: delete `piano_tiles_top` and its benches (`tb_piano_tiles_top`, `top_level_tb`, `level_select_tb`, `note_scheduler_tb`). They fail now that `level_select` is gone and `note_scheduler` has new ports.
5. Merge main into her branch first (brings `templates.svh` and Amelia's current `classifier.sv`); keep main's `classifier.sv`, not her older copy.
6. Step 7: swap `game_test_io` for `audio_to_game`, add `adc_pll` and `i2c_pll` (see `audio_top.sv`), and add the audio clocks to the `.sdc` (see `audio_top.sdc`).

**Shiyao**
1. Commit `scripts/train_templates.py`, then PR `shiyao/audio` to main.
2. Same board session as the recording: tones on HEX5-3 (440 Hz = 038, 1 kHz = 085), dB, gate. Fmax per clock.
3. Report: Q2(a) the gate, fixed-point table, Q3 waveform.

**Everyone**
- System test through the full top (must-have).
- Rehearse the tutor-photo swap (one `.mif`, one compile).
