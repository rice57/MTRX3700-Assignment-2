# MTRX3700 Assignment 2: Shine & Sing

**Group assignment · 10% + 5% individual Q&A**

| | |
|---|---|
| **Demo + Q&A** | Week 9 lab session |
| **Report due** | Monday 12 Oct, 23:59 (Sydney) |
| **Marks** | Report 5 · Demo 5 · Q&A +5% |
| **Report length** | 5 pages max (Q5 contributions + AI statement excluded) |

> ⚠️ **Time check:** if Week 10 starts on Mon 12 Oct, Week 9 is the week of 5 Oct, so the demo is about a week away. Get **Pass on both sides working together on the board first**, then climb the rungs.

---

## What we're building

One FPGA, with no CPU and no software. A piano picture is shown on the VGA. The FPGA **finds the piano keys in that picture by itself** (edge detection), and four white keys become our Assignment 1 Piano Tiles lanes. When a key turns red, the player **sings that lane's vowel**: **ee**, **ah**, **oo**, **aw** (left to right). The audio side recognises the vowel and scores the hit. The score is shown on the VGA.

We also need to give the product a name.

---

## The system

Two halves that meet at the game. Almost every block is reused from Lessons 3 and 4.

```mermaid
flowchart LR
  subgraph BCLK["Audio clock · BCLK 3.072 MHz"]
    A1[codec + mic_load<br/>48 kHz 16-bit] --> A2[decimate<br/>48 → 12 kHz]
  end
  A2 -->|async FIFO · CDC| A3
  subgraph FFT["FFT clock · 18.432 MHz"]
    A3[window + FFT<br/>1024 points] --> A4[mag²] --> A5[[features<br/>peak → 8 bands → log-Mel]] --> A6[classifier<br/>provided]
  end
  subgraph PIX["Pixel clock · 25 MHz"]
    V1[piano ROM<br/>3 × .mif] --> V2[[edge detector<br/>1-D / Sobel / smooth]] --> V3[[column profile]] --> V4[[picker<br/>threshold → boundaries]] --> V5[4 key masks]
    V5 --> G1[A1 game FSM<br/>beat, hit window, score]
    G1 --> G2[renderer + view mux] --> G3[VGA chain<br/>L3 Avalon-ST]
  end
  A6 -->|vowel · sync/handshake CDC| G1
```

- **Four clocks:** 50 MHz (I2C codec setup), 3.072 MHz BCLK, 18.432 MHz FFT, 25 MHz pixel.
- **Every clock domain crossing** goes through a FIFO, a synchroniser or a handshake. That includes switches and keys.
- `[[double boxes]]` are where the grade rungs live.

---

## Key concepts (plain English)

### Audio: telling vowels apart

- **Pitch ≠ vowel.** Sing "ee" and "ah" on the same note and the loudest frequency is the same. What differs is the **shape** of the spectrum (which frequency regions are loud or quiet). One number (the peak bin) can't tell vowels apart.
- **Feature vector:** a short list of numbers, computed every FFT frame (1024 samples ≈ 85 ms at 12 kHz), that describes that shape. A better list gives better recognition. **That's the grade ladder.**
- **Classifier (provided):** we record a few examples of each vowel (enrolment, giving templates). At run time it compares each new vector with the templates and names the nearest vowel, or rejects it.
- **Band energies (Credit):** split the 512 useful FFT bins into 8 bands and add up mag² in each band.
- **Normalised (Distinction):** divide each band by the total. Twice as loud gives the same proportions.
- **Log-Mel (HD):** 24 bands, narrow at low frequencies and wide at high ones (like the ear), then take the log. More robust to pitch and loudness.
- **The gate:** estimate the background noise floor. Only classify when the sound is louder than that plus a margin, otherwise HEX2 stays blank. Level shown in dB = 20·log₁₀(level).

### Video: finding the keys

- **Edge map:** brightness = how fast the picture changes there. It's bright at key gaps and dark on the key faces. 1-D version: pixel − neighbour.
- **Column profile:** for each of the 640 columns, sum the edge strength over chosen rows. Key gaps are vertical, so they give tall peaks.
- **Picker:** columns above a threshold are boundaries. Enforce a minimum spacing so one gap isn't counted twice.
- **Sobel (Credit):** a 3×3 edge detector that also smooths noise. It needs **line buffers** (the previous 2 rows in M10K) and adds a delay that must be accounted for in the boundary positions.
- **NMS + hysteresis (Distinction):** divide the profile by its max. Keep a column only if it's bigger than both neighbours (non-maximum suppression). Use a high threshold to accept a peak and a low one to keep its neighbours.
- **Photo (HD):** blur before Sobel (same convolution module, different table) and compare each column with its **local average**, so a shadowed half of the keyboard still works.

---

## Grade ladder (cumulative)

| Grade | Audio | Video |
|---|---|---|
| **Pass A** | **R-A0:** L4 pitch detector + provided classifier in one design. HEX5–3 shows peak bin `k = round(f·N/fs)`. | **R-V0:** Picture (view 0) and 1-D edge map (view 1). |
| **Pass B** | **R-A1:** Level in dB on HEX1–0. HEX2 blank in silence and shows the vowel after holding 2 s. (Recognition is expected to fail with the peak bin as the only feature.) | **R-V1:** Boundaries found on the FPGA (no hard-coded coordinates). **Game works:** keys brighten, turn red, vowel = hit, score on screen. View 2 = profile + threshold, view 3 = key masks. |
| **Credit** | **R-A2:** 8 band energies. Two vowels at the same pitch and loudness hit their own lanes. | **R-V2:** 3×3 Sobel (SW5) with line buffers. The noisy 2nd picture works. |
| **Distinction** | **R-A3:** Normalised bands. Same vowel twice as loud → same lane. | **R-V3:** Normalise, NMS, two hysteresis thresholds adjustable from KEYs/SW0. One setting reads both pictures. |
| **HD** | **R-A4:** 24 log-Mel bands. More robust to pitch and distance. | **R-V4:** Smoothing before Sobel + local-average threshold. Reads the tutor's shadowed photo. |

Audio and video are marked equally. The game must stay playable at every rung.

---

## Board controls

| Control | Function |
|---|---|
| KEY0 | Reset everything and re-run key detection |
| SW2–1 | View: 0 game · 1 edge map · 2 column profile + threshold(s) · 3 key masks |
| SW4–3 | Image: 0 piano 1 · 1 piano 2 (noisy) · 2 tutor's photo |
| SW5 | Edge detector: 0 = 1-D, 1 = Sobel |
| HEX5–3 | Peak FFT bin k (000–511) |
| HEX2 | Vowel 0–3 (blank if silent or rejected) |
| HEX1–0 | Mic level in dB (00–99) |
| LEDR9–0 | Envelope bar |
| KEY3–1, SW0, SW6, SW7 | Free: threshold adjustment / debug |

---

## Must-haves (easy marks to lose)

- [ ] **Timing:** all 4 clocks pass the Timing Analyzer, and the PLL clocks are constrained in the `.sdc`.
- [ ] **CDC:** every crossing goes through a FIFO, synchroniser or handshake.
- [ ] **A self-checking testbench for every module:** it computes its own expected values, stops with `$fatal` on the first mismatch, and prints `ALL TESTS PASSED: <name>` at the end.
- [ ] **A whole-system test** (a few audio frames + a few small video frames) and **a script that runs all tests in Verilator 5.050**.
- [ ] **Markers break our modules on purpose** (e.g. a gate that never clears, a band off by one bin, a picker with no minimum spacing) and check that our tests catch it. Write strong tests.
- [ ] **Reuse:** Lessons 3/4, Mini-Project 2, our A1 game. Document any changes in the report. The University Program edge-detection core is **not allowed**.
- [ ] **Each picture is its own `.mif`, named in the `.qsf`.** The tutor's photo arrives 30 min before the slot, so it must be one file swap + one compile. **Rehearse this.**
- [ ] **AI:** allowed. Attach exports as `AI_<tool>_<what-for>.pdf` plus the 1-page AI Statement (including one place the AI was wrong and how we caught it). No Statement = report not marked.
- [ ] **Code upload to Ed (one person):** `.qpf`, `.qsf`, `.sdc`, `.qsys`/script, all RTL + testbenches, `.hex`/`.mif`, notebooks, `.sof`, and the test script. Exclude `db/`, `incremental_db/`, `output_files/` (except the `.sof`).
- [ ] **SPARKPlus** survey: everyone fills it in.

---

## How it's marked

| Part | Marks | What |
|---|---|---|
| Report Q1 System design | 1 | Block diagram (widths, rates, clock domains, every crossing named). Our main modules + FSM diagrams. Interfaces. |
| Report Q2 Audio + image | 1.5 | Theory + hardware for each rung reached. Fixed-point formats at every stage. The gate. Two notebook figures. |
| Report Q3 Testing | 1.5 | System test. 3 module tests (≥1 audio, ≥1 video) with annotated waveforms. One test shown failing against a broken module. |
| Report Q4 Hardware mindset | 1 | Predict ALM/M10K/DSP, then compare with the Fitter. Fmax of each clock. A CDC + a DSP/M10K in the Technology Map Viewer. |
| Demo A: probes | 2.5 | 12 probes. **Say what will happen and why *before* the tutor does it.** |
| Demo B: change card | 2.5 | Random card (e.g. "change the gate margin", "what if N = 512"). Show the module, show the line, explain. **Anyone can be asked.** |
| Extras | ≤ 1 | Beyond the top rung (MFCC, 5th vowel, on-screen text…), within the 2.5 cap. |

---

## Team split

Two on audio, two on video, matching the equal marking. One person on each side also owns a shared job (integration / testing). **Everyone writes the tests for their own modules.**

### Shiyao: Audio front end
- Codec + `mic_load`, decimation 48 → 12 kHz, window, FIFO, FFT, mag², peak bin on HEX5–3 (**R-A0**)
- Level in dB on HEX1–0, envelope bar, **the gate** (noise floor + margin) (**R-A1**)
- Audio clock domain crossing (BCLK → FFT)
- Tests: gate, dB, window, decimator
- Report: Q2(a) the gate, Q3 one audio module

### Amelia: Audio features + classifier
- 8 band energies (**R-A2**) → normalised (**R-A3**) → 24 log-Mel (**R-A4**)
- Fixed-point format at every stage
- Provided classifier: interface, enrolment (recording the vowels), HEX2, reject rule
- Audio notebook: feature-vector figure for the report
- Tests: band accumulator, normaliser, log/Mel
- Report: Q2(b) audio stages

### Josh: Image processing
- Image ROMs (3 `.mif`), 1-D edge (**R-V0**), Sobel + line buffers (**R-V2**), smoothing (**R-V4**)
- Column profile, picker, normalise/NMS/hysteresis (**R-V3**), local-average threshold (**R-V4**)
- Views 1 & 2, threshold controls on KEYs/SW0
- Image notebook: profile figure, compare with the hardware's boundaries
- Tests: edge detector, Sobel delay, profile, picker spacing
- Report: Q2(c) picture stages, Q3 one video module

### Audrey: Game, display + integration
- A1 game FSM adapted: lanes, beat, hit window, score with the vowel as the hit
- Key masks (view 3), renderer (brighten / red / score), view mux, top level
- Vowel CDC into the pixel clock domain; key boundaries latched in vertical blanking
- `.sdc`, Timing Analyzer, resource prediction, system test + run script
- Report: Q1, Q3 system test, Q4, Q5

---

## Agree on day 1

- **Audio → game:** how the vowel arrives (2 bits + valid + rejected) and how it crosses into the 25 MHz domain.
- **Video → game:** format of the 4 lane boundaries (x start / end) and the rule that they only update during vertical blanking.
- **Features → classifier:** vector length D, bit width, fixed-point format, valid convention. Check the provided classifier first.
- **Game:** which 4 white keys are the lanes, the beat length, and a hit window long enough for the classifier's decision (explain both in the report).

---

## Order of work

1. **Pass on both sides, integrated.** Shiyao: R-A0/A1 · Amelia: classifier hooked up with the peak bin · Josh: R-V0 + profile/picker · Audrey: game running on the found keys. **This alone is a pass**, so get it on the board first.
2. **Credit.** Amelia: 8 bands · Josh: Sobel. Shiyao + Audrey: CDC review, `.sdc`, test script working in Verilator 5.050.
3. **Distinction → HD.** Amelia: normalise → log-Mel · Josh: NMS/hysteresis → smoothing/local average. Shiyao: help with fixed point and dB/log. Audrey: system test, timing, resources.
4. **Before demo day.** Rehearse all 12 probes *with predictions*. Practise the photo `.mif` swap. Write the report from our own sections.

> The individual Q&A (5%) and the change cards test the **whole** design, not just your part. Do a walkthrough where each person explains their modules to the others.
