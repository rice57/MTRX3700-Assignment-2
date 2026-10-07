# Board, retraining and demo guide

Everything we learned getting Shine & Sing onto the DE1-SoC on 7 Oct, written as steps to follow.
Three parts: **A** set up and flash the board, **B** re-record and retrain the vowels (3 voices),
**C** the demo.

Commands run **in the VM terminal** unless marked *Mac*. The repo folder on the Mac is shared into the VM,
so there is no copying or git between them: edit on either side, compile in the VM.

---

## Quick reference

| What | Command (in `~/repo/home`) |
|---|---|
| Compile the game | `python3 scripts/compile_fpga.py shine_sing 2>&1 \| tee build.log` |
| Program the game | `quartus_pgm -m jtag -o "p;output_files/shine_sing.sof@2"` |
| Compile audio only | `python3 scripts/compile_fpga.py audio_top 2>&1 \| tee build.log` |
| Program audio only | `quartus_pgm -m jtag -o "p;output_files/audio_top.sof@2"` |
| Re-check timing only | `quartus_sta shine_sing 2>&1 \| tee sta.log` |
| SignalTap on / off | `quartus_stp audio_top --stp_file=audio/HD.stp --enable` / `--disable` |
| Open SignalTap | `quartus_stpw audio/HD.stp &` |
| Is the board there? | `jtagconfig` (expect `DE-SoC` and two devices) |

| Build | Reset | Notes |
|---|---|---|
| `shine_sing` (the game, what we demo) | **KEY0** | ~10 min compile |
| `audio_top` (audio only, for recording) | **KEY1** | ~4 min compile. SW9 up = status LEDs, SW8 up = test clock to codec |

---

# A. Set up and flash the board

## A1. One-time VM setup

1. **Share the repo with the VM.** Shut the VM down. UTM → right-click the VM → Edit → **Sharing** →
   Directory Share Mode **VirtFS** → choose `Documents/GitHub/MTRX3700-Assignment-2`. Save, start the VM.
2. **Install bindfs** (fixes "Permission denied" on the shared folder):
   ```
   sudo apt install -y bindfs
   mkdir -p ~/repo
   ```
3. **USB rules** for the USB-Blaster: see `home/docs/QUARTUS_ON_MAC.md` section 3 (only once per VM).
4. **Pillow** (needed only for the tutor-photo swap in part C): `pip3 install --user pillow`.

## A2. Every session

1. **Mount the shared folder** (after every VM restart):
   ```
   sudo mount -t 9p -o trans=virtio,version=9p2000.L share /mnt/repo
   sudo bindfs --force-user=$USER --force-group=$(id -gn) /mnt/repo ~/repo
   cd ~/repo/home
   touch test.txt && rm test.txt && echo OK
   ```
   `OK` = ready. Always work in `~/repo/home`, not `/mnt/repo/home` (that one is read-only to you).
2. **Connect the board.** Power on, USB cable in the port **nearest the power jack** (USB Blaster).
   UTM toolbar → USB icon → attach **Altera USB-Blaster**. Then:
   ```
   jtagconfig
   ```
   No cable listed? Detach/re-attach in UTM, then `killall jtagd; jtagconfig`. Still nothing: unplug the
   USB from the Mac and plug it back in.

## A3. Compile and program

```
python3 scripts/compile_fpga.py shine_sing 2>&1 | tee build.log
quartus_pgm -m jtag -o "p;output_files/shine_sing.sof@2"
```
Then press **KEY0**.

The compile script ends with a per-clock table. All **five** clocks must be listed with **positive**
setup and hold slack: `AUD_BCLK`, `CLOCK_50`, `adc_pll_u|...divclk` (= fft_clk, 18.432 MHz), `i2c_clk`,
`u_clocks|u_video_pll|...divclk` (pixel, 25 MHz). Note the Fmax of each for report Q4.

## A4. Is the board healthy? (2-minute check)

**Our first board had a dead audio codec** and cost us hours. If the audio side does nothing
(HEX5-3 `000`, HEX1-0 `00`, no reaction to sound), check the board before touching code:

1. Program **audio_top**, press **KEY1**, flip **SW9 up**:

   | LED | Should be |
   |---|---|
   | LEDR8 | on (audio PLL locked) |
   | LEDR4 | on (codec accepted its I2C set-up) |
   | LEDR5 | off (codec never refused a transfer) |
   | LEDR3, LEDR2 | blinking (I2C clock, FFT clock) |
   | **LEDR1, LEDR0** | **blinking (codec's BCLK and LRCK running)** |
   | LEDR9 | off (on only while KEY1 is held) |

2. LEDR1/LEDR0 dark while LEDR4 is on = **the codec on this board is faulty**. Swap boards.
3. With SW9 down: silence shows ~15-30 on HEX1-0, talking raises it, a 440 Hz phone tone shows `038`
   on HEX5-3 (1 kHz shows `085`).

---

# B. Re-record and retrain the vowels (3 voices)

The classifier compares each sound frame with 4 templates per vowel. More voices in the recordings =
templates that work for whoever sings at the demo. Plan ~20-30 minutes.

**Use the same board, mic and mic distance (~10-20 cm) you will use at the demo.**

## B1. Build the recording version

```
cd ~/repo/home
quartus_stp audio_top --stp_file=audio/HD.stp --enable
python3 scripts/compile_fpga.py audio_top 2>&1 | tee build.log
quartus_pgm -m jtag -o "p;output_files/audio_top.sof@2"
```
Press **KEY1** (reset in this build). Sing: HEX2 should light while you sing (the gate is open).

## B2. Open SignalTap and check the settings

```
quartus_stpw audio/HD.stp &
```
Top right: Hardware **DE-SoC**, Device **@2: 5CSE...** (click Scan Chain if empty).

On the **Setup** tab, check (they are saved in `HD.stp`, so this is only a check):
- Clock: `audio_side:u_audio|fft_clk`. Nodes: `feature`, `feature_valid`, `enable`.
- Sample depth **128**.
- Storage qualifier **Conditional**: `feature_valid = 1` AND `enable = 1` (store only sung frames).
- Trigger condition on `enable`: **Falling Edge**. Trigger position: **Post trigger position**.
  (The capture ends when the singer stops, and keeps what came before. Triggering on the rising edge with
  "pre" stops after ~12 frames: with a storage qualifier the post-trigger part is counted in clocks.)
- Right-click `feature` → Bus Display Format → **Hexadecimal**.

## B3. Record

Make one folder per voice. Use `voice1`, `voice2`, `voice3`, **not names** (the report is anonymous):
```
mkdir -p data/recordings/voice1 data/recordings/voice2 data/recordings/voice3
```

For **each voice**, for **each vowel** (`ee`, `ah`, `oo`, `aw`), **5 takes**:

1. Click **Run Analysis** (the play button).
2. Sing the vowel: start **loud and clear straight away**, hold it steady, about **2-3 seconds**, then stop.
   The capture finishes by itself when you stop. (The gate's noise floor creeps up while you sing, so it
   closes after ~1-2 s of one note: that is normal and is how the game behaves too.)
3. **File → Export** → Comma Separated Values → save as `data/recordings/voice1/ee1.csv`
   (then `ee2.csv` ... `ee5.csv`, then `ah1.csv` ...). Clock period: anything (it is ignored).
4. Pause 2-3 seconds before the next take so the gate closes.

Vary it a little between takes: a bit higher, a bit lower, a bit louder. Sing the vowels the way you will
in the game: **ee** (as in "see"), **ah** ("father"), **oo** ("food"), **aw** ("saw").

That is 3 voices × 4 vowels × 5 takes = 60 files. Each take gives ~12-35 frames.

## B4. Merge and train

```
python3 scripts/merge_captures.py data/recordings/ee.csv data/recordings/voice*/ee*.csv
python3 scripts/merge_captures.py data/recordings/ah.csv data/recordings/voice*/ah*.csv
python3 scripts/merge_captures.py data/recordings/oo.csv data/recordings/voice*/oo*.csv
python3 scripts/merge_captures.py data/recordings/aw.csv data/recordings/voice*/aw*.csv

python3 scripts/train_templates.py rtl/audio/templates.hex \
    data/recordings/ee.csv data/recordings/ah.csv data/recordings/oo.csv data/recordings/aw.csv --rho 0.7
```
The merge prints frames per take and flags short ones (< 8 frames): re-record those if you like.
Aim for **150+ frames per vowel** in total.

Keep `rtl/audio/templates.hex` in the command: `templates.svh`, which the hardware reads, is written next
to it.

**Reading the result.** Rows are the vowel sung, columns the vowel named, then rejected:
```
  class 0:   29    0    0    0    0        <- ee: all named ee
  class 1:    0   55    0    0    0        <- ah
  class 2:    0    0   41    0    0        <- oo
  class 3:    0    0    0   35    4        <- aw: 4 rejected (fine)
```
- Big numbers on the diagonal, small elsewhere = good. Some rejects are fine (the game just ignores them).
- Two vowels confusing each other (e.g. many `oo` named `aw`): those two are too similar in how they are
  being sung. Re-record both with a clearer difference, then train again.
- These held-out frames come from the same takes, so real singing will score a bit lower than this.
- With 3 voices, 4 templates per vowel may be tight. If accuracy drops a lot, try `--nt 6` **and** change
  `.NT(4)` to `.NT(6)` in `rtl/audio/audio_side.sv` (both must match), then compile.

## B5. Back to the game and test

```
quartus_stp audio_top --stp_file=audio/HD.stp --disable
python3 scripts/compile_fpga.py shine_sing 2>&1 | tee build.log
quartus_pgm -m jtag -o "p;output_files/shine_sing.sof@2"
```
Press **KEY0**. **Each of the three voices** sings each vowel: HEX2 must show **0 ee, 1 ah, 2 oo, 3 aw**,
and go dark in silence. Then play a round of the game.

## B6. Save it (*Mac* terminal, in the repo folder)

```
git add home/rtl/audio/templates.svh home/rtl/audio/templates.hex home/data/recordings
git commit -m "Retrain vowel templates with 3 voices"
git push
```

---

# C. The demo

## C1. How the game plays

- **Lanes:** 4 white keys, found by the FPGA from the picture. Left to right: **ee** (pink), **ah** (blue),
  **oo** (green), **aw** (yellow).
- **Countdown:** a key lights in its colour with a number (4-7 beats, 1 beat = 0.86 s) and brightens
  every beat.
- **Red = sing now.** The window lasts one beat (0.86 s).
- **Hit** = green flash, 1 point × multiplier. **Perfect** (within the first 0.25 s of red) = gold flash,
  3 points × multiplier. Window runs out = miss.
- **Timing tip:** the audio side needs ~0.34 s of steady vowel (3 agreeing classifier results) before it
  sends a hit, so start singing right as the key turns red (or a hair before, for a perfect).
- **One hit per sung note:** stop briefly between notes so the gate closes.
- **Singing during the countdown** loses that note (early = miss). Wrong vowel or empty lane breaks the streak.
- **Multiplier:** 4 in a row → ×2 (yellow), 8 in a row → ×4 (orange), any miss → ×1. Score saturates at 99.

## C2. Board controls

| Control | Function |
|---|---|
| KEY0 | Reset everything and re-run key detection |
| SW2-1 | View: 0 game, 1 edge map, 2 column profile + threshold, 3 key masks |
| SW4-3 | Picture: 0 piano 1, 1 piano 2 (noisy), 2 tutor's photo |
| SW5 | Edge detector: 0 = 1-D, 1 = Sobel |
| HEX5-3 | Peak FFT bin k (follows pitch: 440 Hz → 038) |
| HEX2 | Vowel 0-3 (dark in silence or when rejected) |
| HEX1-0 | Mic level in dB |
| LEDR9-0 | Envelope bar |

## C3. Before the slot (day before, then again that morning)

- [ ] Board health check (A4) on the board you will demo with. Note its number.
- [ ] Final `shine_sing` compiled from the committed code; timing passes on all 5 clocks; `.sof` saved.
- [ ] Each demo singer gets HEX2 right for all 4 vowels.
- [ ] **Rehearse the tutor-photo swap** (C5) with any photo of a piano, timed. Target: under 15 minutes.
- [ ] Walk through C4 once as a team, out loud, with predictions.
- [ ] Everyone can find the lines for the change cards (C6). Anyone can be asked.
- [ ] Bring: board + power, USB cable, mic, VGA cable, Mac with the VM, this guide.

## C4. Demo run-through (probes: say what will happen, and why, **before** doing it)

1. **Program, KEY0.** "The FPGA re-scans the picture and finds the key boundaries; the lanes appear."
2. **SW2-1 = 1 (edge map).** "Bright at the key gaps, dark on the key faces, because the edge detector
   measures how fast brightness changes."
3. **SW5 on (Sobel).** "Smoother, less noise: 3×3 kernel with line buffers; the boundaries shift by the
   filter delay, which we correct for."
4. **SW2-1 = 2 (profile).** "Each column's edge strength summed over the key rows; peaks are the gaps;
   the line is the threshold."
5. **SW2-1 = 3 (key masks).** "The four lanes, each in its colour, exactly on the white keys."
6. **SW4-3 = 1 (noisy piano), then KEY0.** Predict whether the 1-D detector still finds the keys, then
   with Sobel.
7. **Audio, silence.** "HEX2 dark: the gate is closed, the level is near the noise floor."
8. **440 Hz tone.** "HEX5-3 shows 038: k = round(440 × 1024 / 12000) = 38."
9. **Sing each vowel.** "HEX2 shows its number; the pitch number changes with the note, the vowel number
   does not: the features are the spectrum's shape (24 log-Mel bands), not its peak."
10. **Sing louder / quieter.** "Same vowel: the features are normalised and logged, so loudness cancels."
11. **SW2-1 = 0, play.** Explain countdown, red window, hit / perfect / miss, multiplier.
12. **Sing during a countdown.** "Early: the note is lost and the multiplier resets."

## C5. Tutor's photo swap (photo arrives 30 min before the slot)

1. Copy the photo into `~/repo/home` (e.g. via the Mac's shared folder), say `tutor.jpg`.
2. Convert (makes 320×240 greyscale `.mif`, `.hex`, `.png`):
   ```
   python3 scripts/image_to_mif.py tutor.jpg images/photo
   ```
3. Compile and program the game (A3). Only `images/photo.mif` changed; it is already named in
   `shine_sing.qsf`.
4. **SW4-3 = 2**, KEY0. Check views 1-3, then play.

Open `images/photo.png` first to check the conversion looks right.

## C6. Where things live (for change cards)

| Card | File | What to change |
|---|---|---|
| Gate margin | `rtl/audio/audio_level.sv` | `voice_active <= (s_next >> 2) > nf_next;` (`>> 2` = 4×, 12 dB) |
| Noise floor speed | `rtl/audio/audio_level.sv` | `K_DN`, `K_UP`, `HOLD_SH` |
| FFT size N | `rtl/top/shine_sing_top.sv` / `audio_side.sv` | `NSamples(1024)` (window ROM `data/hamming_1024.hex` must match) |
| Notes needed to confirm a vowel | `rtl/top/shine_sing_top.sv` | `CONFIRM = 3` |
| Reject rule | `rtl/audio/classifier.sv` / `audio_side.sv` | `RHO_NUM/RHO_DEN` (7/10), `DMAX` |
| Beat length | `rtl/top/shine_sing_top.sv` | `CLKS_PER_TICK = 21_428_571` (25 MHz × 0.857 s) |
| Perfect window | `rtl/top/shine_sing_top.sv` | `PERFECT_CYCLES = 6_250_000` (0.25 s) |
| Countdown range | `rtl/top/shine_sing_top.sv` | `EASY_MIN = 4`, `EASY_MAX = 7` |
| Points / multiplier | `rtl/game/score_unit.sv` | `BASE`, `PERFECT_BONUS`, `STREAK_TO_M2/M4` |
| Picker threshold / spacing | `rtl/video/step6_video.sv` | `.thr(20'd14304)`, `.min_gap(12)` |
| Profile rows | `rtl/video/key_finder.sv` | `Y0 = 155`, `Y1 = 205` |
| Codec set-up | `rtl/audio/set_audio_encoder.sv` | the register list (format, sample rate, mic boost) |

---

# D. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `Programming hardware cable not detected` | USB dropped out of the VM: re-attach in UTM, `killall jtagd; jtagconfig` |
| `touch: Permission denied` in the shared folder | Use `~/repo/home` (bindfs), not `/mnt/repo/home`; re-run the bindfs line |
| HEX stuck at `000` / `00` | No audio arriving: board health check (A4) |
| Quartus `syntax error near "if"` / `string` | Quartus 18.1 needs `generate ... endgenerate` around module-level `if`/`for`, and plain `parameter` instead of `parameter string`. Verilator accepts both, Quartus does not |
| Timing fails only between two different clocks | A clock name in the `.sdc` does not match (Warning 332049 / 332174 in the log). In `shine_sing`, fft_clk is the `adc_pll_u*` clock made by `derive_pll_clocks` |
| SignalTap stores only ~12 frames | Trigger is rising edge / "pre": use `enable` falling edge + "post trigger position" (B2) |
| SignalTap never triggers | The gate is not opening: sing louder or closer, check HEX2 lights |
| HEX2 names the wrong vowel | Retrain (B) with the person who will sing at the demo among the voices |

## What we changed on 7 Oct and why (for the report)

- **i2c clock:** Lesson 3's `i2c_pll` (made for Cyclone IV) cannot output 20 kHz on Cyclone V; Quartus
  quietly built 1.17 MHz (Fitter report, PLL Usage Summary), above the codec's 400 kHz limit. Replaced
  by `i2c_clk_div` (CLOCK_50 / 2500), constrained with `create_generated_clock`.
- **I2C timing:** SCL was `~clk`, falling on the same edge that changes SDA (a race). SCL now comes from a
  phase signal that is high in the second half of each bit and falls 100 ns before SDA changes; ACKs are
  sampled mid-bit.
- **Quartus 18.1 syntax:** `generate`, `parameter string`, `$error` hidden from synthesis.
- **`.sdc`:** fft_clk referred to by its `derive_pll_clocks` name so the asynchronous clock groups apply.
- **Faulty board:** dead WM8731 on the original board (another team's working design failed on it too).
