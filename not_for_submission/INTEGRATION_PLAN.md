# Integration plan (7 Oct, evening)

Demo: Week 9 lab. Report: Mon 12 Oct.

## Status

| Part | State |
|---|---|
| Audio front end (Shiyao) | Done on `shiyao/audio`: gate, dB, peak bin, features + classifier inside `audio_side`, `audio_to_game` for the game. 12 audio benches pass |
| Features + classifier (Amelia) | On main. `templates.svh` still to come (enrolment) |
| Video (Josh) | Done on main |
| Game + top (Audrey) | `audrey` branch: renderer, view mux, `piano_tiles_game`, `step6_top` (vowel from buttons) |
| main | Does not build: `templates.svh` missing |

With a placeholder `templates.svh`, `shiyao/audio` (merged with main) passes all 36 tests.

## The audio to game interface

`audio_to_game` replaces Audrey's `game_test_io`: same outputs (`vowel`, `vowel_valid`) in the pixel clock.
- One `vowel_valid` per sung note: sent after 3 non-rejected results with the gate open, then nothing until the gate closes. (The classifier gives a result every 85 ms; `piano_tiles_game` counts every pulse as a press.)
- Latency about 0.34 s, inside the 857 ms hit window.
- Inputs: `audio_side`'s `voice_active`, `result`, `reject`, `result_valid` (FFT clock).

## Next steps

**Amelia**
1. Commit `templates.svh` in the array format `classifier.sv` now uses. Until then main does not build.
2. Record through Shiyao's front end (Hamming window), or the templates will not match.

**Audrey** (her branch, before it can merge)
1. Delete the root `rtl/`, `tb/`, `images/` (copies of `home/`).
2. Move her benches from root `tb/` into `home/tb/`, and `game_test_io.sv` into `home/rtl/`.
3. Keep one `video_pll.sv` (it is in both `rtl/common/` and `rtl/video/`).
4. Retire the A1 top: delete `piano_tiles_top` and its benches (`tb_piano_tiles_top`, `top_level_tb`, `level_select_tb`, `note_scheduler_tb`). They fail now that `level_select` is gone and `note_scheduler` has new ports.
5. Drop her copy of `classifier.sv` (old version; main has Amelia's newer one).
6. Step 7: swap `game_test_io` for `audio_to_game`, add `adc_pll` and `i2c_pll` (see `audio_top.sv`), and add the audio clocks to the `.sdc` (see `audio_top.sdc`).

**Shiyao**
1. Commit the merge, push `shiyao/audio`, PR to main once `templates.svh` is in.
2. Compile `audio_top` in the VM; board-test tones, dB, gate. Record Fmax per clock.
3. Report: Q2(a) the gate, fixed-point table, Q3 waveform.

**Everyone**
- System test through the full top (must-have).
- Rehearse the tutor-photo swap (one `.mif`, one compile).
