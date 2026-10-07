# Session 1: one voice (classifier training data, 7 Oct)

Superseded by the 3-voice recordings (see `not_for_submission/BOARD_AND_DEMO_GUIDE.md`, part B). Kept for the report.

SignalTap captures of the classifier's input on the DE1-SoC (`audio_top` with `audio/HD.stp`), recorded 7 Oct.

- **Signals:** `feature[23..0][15..0]` (24 log-Mel features), `feature_valid`, `enable` (the gate), clocked by `fft_clk`.
- **Storage qualifier:** only frames with `feature_valid = 1` and `enable = 1` are stored.
- **Trigger:** `enable` falling edge, post-trigger position (the capture ends when the singer stops).
- **Takes:** 6 short notes per vowel (the gate closes after ~1-2 s of a steady note as the noise floor
  tracks up), varied pitch. `ee1-6`, `ah1-6`, `oo1-6`, `aw1-6`.
- **Merged:** `ee.csv`, `ah.csv`, `oo.csv`, `aw.csv` are the takes of each vowel joined (valid rows only):
  ee 99, ah 184, oo 139, aw 130 frames.

Retrain (from `home/`):

    python3 scripts/train_templates.py rtl/audio/templates.hex \
        data/recordings/session1_one_voice/{ee,ah,oo,aw}.csv --rho 0.7

Result on 7 Oct: held-out accuracy 100% on accepted frames, 2.4% rejected (all rejects in aw).
