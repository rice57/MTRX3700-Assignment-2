# Board, retraining and demo guide

All commands run in the VM, in `~/repo/home`.

## Quick reference

| What | Command |
|---|---|
| Compile game | `python3 scripts/compile_fpga.py shine_sing 2>&1 \| tee build.log` |
| Program game | `quartus_pgm -m jtag -o "p;output_files/shine_sing.sof@2"` |
| Compile audio only | `python3 scripts/compile_fpga.py audio_top 2>&1 \| tee build.log` |
| Program audio only | `quartus_pgm -m jtag -o "p;output_files/audio_top.sof@2"` |
| SignalTap on / off | `quartus_stp audio_top --stp_file=audio/HD.stp --enable` / `--disable` |
| Open SignalTap | `quartus_stpw audio/HD.stp &` |

| Build | Reset | Use |
|---|---|---|
| `shine_sing` | **KEY0** | the game (demo) |
| `audio_top` | **KEY1** | recording vowels. SW9 up = status LEDs |

---

## 1. Flash the game

```
python3 scripts/compile_fpga.py shine_sing 2>&1 | tee build.log
quartus_pgm -m jtag -o "p;output_files/shine_sing.sof@2"
```
Press **KEY0**. The script's timing table must list 5 clocks, all with positive slack.

---

## 2. Re-record and retrain (3 voices)

Use the demo board, mic and mic distance (~10-20 cm).

**2.1 Build the recording version**
```
quartus_stp audio_top --stp_file=audio/HD.stp --enable
python3 scripts/compile_fpga.py audio_top 2>&1 | tee build.log
quartus_pgm -m jtag -o "p;output_files/audio_top.sof@2"
quartus_stpw audio/HD.stp &
mkdir -p data/recordings/voice1 data/recordings/voice2 data/recordings/voice3
```
Press **KEY1**. In SignalTap, pick Hardware **DE-SoC**, Device **@2**. Settings are saved in `HD.stp`
(trigger `enable` falling edge, post trigger position, storage qualifier `feature_valid && enable`).

**2.2 Record**: per voice, per vowel (`ee`, `ah`, `oo`, `aw`), **5 takes**:
1. **Run Analysis**.
2. Sing the vowel loud and steady from the start, 2-3 s, then stop. The capture ends when you stop.
3. **File → Export → CSV** → `data/recordings/voice1/ee1.csv` (… `ee5.csv`, `ah1.csv`, …).
4. Pause 2-3 s before the next take. Vary pitch slightly between takes.

Use `voice1-3`, not names (the report is anonymous).

**2.3 Merge and train**
```
for v in ee ah oo aw; do python3 scripts/merge_captures.py data/recordings/$v.csv data/recordings/voice*/$v*.csv; done
python3 scripts/train_templates.py rtl/audio/templates.hex \
    data/recordings/ee.csv data/recordings/ah.csv data/recordings/oo.csv data/recordings/aw.csv --rho 0.7
```
- Aim for 150+ frames per vowel. Re-record takes the merge flags as short.
- The confusion matrix should be mostly diagonal (rows = vowel sung, last column = rejected). If two vowels
  confuse each other, re-record both more distinctly.
- If accuracy drops a lot with 3 voices, try `--nt 6` and set `.NT(6)` in `rtl/audio/audio_side.sv`.

**2.4 Back to the game**
```
quartus_stp audio_top --stp_file=audio/HD.stp --disable
```
Then flash the game (section 1). Each voice sings each vowel: HEX2 must show **0 ee, 1 ah, 2 oo, 3 aw**.

**2.5 Commit (Mac)**
```
git add home/rtl/audio/templates.svh home/rtl/audio/templates.hex home/data/recordings
git commit -m "Retrain vowel templates with 3 voices" && git push
```

---

## 3. Demo

### How the game plays
- Lanes left to right: **ee** (pink), **ah** (blue), **oo** (green), **aw** (yellow).
- A key lights with a countdown (4-7 beats, 0.86 s each), brighter each beat.
- **Red = sing now** (one beat). Hit = green, 1 pt. Perfect (first 0.25 s) = gold, 3 pts. Times the multiplier.
- Audio needs ~0.34 s of steady vowel to register: start singing as the key turns red.
- One hit per sung note. Singing during the countdown loses the note.
- 4 in a row → ×2, 8 → ×4, any miss → ×1. Score caps at 99.

### Controls
| Control | Function |
|---|---|
| KEY0 | Reset and re-detect keys |
| SW2-1 | View: 0 game, 1 edges, 2 profile, 3 key masks |
| SW4-3 | Picture: 0 piano 1, 1 piano 2, 2 tutor photo |
| SW5 | 0 = 1-D edges, 1 = Sobel |
| HEX5-3 / HEX2 / HEX1-0 | Peak bin / vowel / level dB |

### Before the slot
- [ ] Compiled from committed code, timing passes, program and test on the demo board.
- [ ] Every singer gets HEX2 right for all 4 vowels.
- [ ] Rehearse the photo swap (below), timed.
- [ ] Run through the probes below out loud as a team.

### Probes (predict before doing)
1. **KEY0**: keys re-detected, lanes appear.
2. **View 1**: bright at key gaps, dark on key faces.
3. **SW5 on**: Sobel, less noise; boundaries shift by the filter delay (corrected).
4. **View 2**: column sums; peaks = gaps; line = threshold.
5. **View 3**: four masks on the white keys.
6. **Piano 2** + KEY0: 1-D vs Sobel on the noisy picture.
7. **Silence**: HEX2 dark (gate closed).
8. **440 Hz tone**: HEX5-3 = 038 (k = 440 × 1024 / 12000).
9. **Each vowel**: HEX2 = its number; pitch changes HEX5-3, not HEX2 (features = spectrum shape).
10. **Louder / quieter**: same vowel (normalised, log).
11. **Play a round** in view 0.
12. **Sing during a countdown**: note lost, multiplier resets.

### Tutor's photo swap (arrives 30 min before)
```
python3 scripts/image_to_mif.py tutor.jpg images/photo
```
Check `images/photo.png`, flash the game, **SW4-3 = 2**, KEY0. (Needs Pillow: `pip3 install --user pillow`.)

### Change-card map
| Card | Where |
|---|---|
| Gate margin | `audio_level.sv`: `(s_next >> 2) > nf_next` (×4 = 12 dB) |
| Noise floor speed | `audio_level.sv`: `K_DN`, `K_UP`, `HOLD_SH` |
| FFT size N | `NSamples(1024)` in `shine_sing_top.sv` / `audio_side.sv` (+ window ROM) |
| Results to confirm a vowel | `shine_sing_top.sv`: `CONFIRM = 3` |
| Reject rule | `classifier.sv`: `RHO_NUM/RHO_DEN` (7/10), `DMAX` |
| Beat length | `shine_sing_top.sv`: `CLKS_PER_TICK = 21_428_571` |
| Perfect window | `shine_sing_top.sv`: `PERFECT_CYCLES = 6_250_000` |
| Countdown range | `shine_sing_top.sv`: `EASY_MIN = 4`, `EASY_MAX = 7` |
| Points / multiplier | `score_unit.sv`: `BASE`, `PERFECT_BONUS`, `STREAK_TO_M2/M4` |
| Picker threshold / spacing | `step6_video.sv`: `.thr(20'd14304)`, `.min_gap(12)` |
| Profile rows | `key_finder.sv`: `Y0 = 155`, `Y1 = 205` |

---

## Troubleshooting
| Problem | Fix |
|---|---|
| `cable not detected` | Re-attach USB-Blaster in UTM, `killall jtagd; jtagconfig` |
| Shared folder empty after VM restart | `sudo mount -t 9p -o trans=virtio,version=9p2000.L share /mnt/repo` then `sudo bindfs --force-user=$USER --force-group=$(id -gn) /mnt/repo ~/repo` |
| HEX stuck `000` / `00` | Codec not running: flash `audio_top`, SW9 up. LEDR1/0 not blinking = faulty board, swap |
| SignalTap stores ~12 frames | Trigger must be `enable` falling edge + post trigger position |
| SignalTap never triggers | Gate not opening: sing louder / closer, check HEX2 lights |
| HEX2 wrong vowel | Retrain (section 2) including that singer |
