
## Task allocation

| # | Task | Owner | Notes |
|---|---|---|---|
| **Q1. System Design (~500 words, ~1.25 pages)** | | | |
| 1.1 | Block diagram: all modules, bit widths, rates, clock domain of every block, every CDC with its mechanism named | Audrey | Everyone sends Audrey their interface widths and rates by Saturday (see 1.2–1.5) |
| 1.2 | Interface numbers for the audio front end, plus a short list of every change made to Lesson 3/4 modules and why | Shiyao | A bullet list only. Audrey folds it into 1.1 and 1.6 |
| 1.3 | Core modules (ii): band accumulator, normaliser, log-Mel, classifier wrapper and reject rule. Inputs, function, outputs, latencies, memory sizes | Amelia | About 100 words |
| 1.4 | Core modules (ii): Sobel and line buffers, smoothing, NMS/hysteresis, local-average threshold, picker | Josh | About 100 words. State any changes to the Mini-Project 2 profile and picker |
| 1.5 | Core modules (ii): game FSM, key masks, renderer, view mux, **with the FSM diagram** | Audrey | About 80 words plus the diagram |
| 1.6 | Communication (iii): classifier, VGA and FFT interfaces; valid/ready conventions; what latches in vertical blanking; what happens to a mid-frame result | Audrey | Amelia checks the classifier interface paragraph |
| **Q2. Audio and Image Processing (~900 words, ~1.75 pages)** | | | |
| 2.1 | (a) The gate: level estimate, noise floor, margin, dB conversion | Shiyao | About 150 words |
| 2.2 | (b) Each audio stage, theory and hardware, R-A0 to R-A4, with the **fixed-point format at every stage** (widths, binary point, truncation) | Amelia | About 350 words. Covers front-end formats too (decimator, window, FFT, mag²); get those numbers from Shiyao's code. A small table saves words |
| 2.3 | Figure 1: feature vectors of two vowels at each rung, as panels of one figure | Amelia | From the audio notebook. Match the axes and colours, add a caption, keep it readable at print size |
| 2.4 | (c) Each picture stage, R-V0 to R-V4: rows summed, threshold choice and how the profile view informed it, minimum spacing, Sobel delay compensation | Josh | About 350 words |
| 2.5 | Figure 2: profile of each picture read, with thresholds and boundaries found, as panels of one figure | Josh | Include the hardware-vs-notebook boundary comparison if it fits |
| **Q3. Testing and Verification (~700 words, ~1.25 pages)** | | | |
| 3.1 | (i) System test: what goes into the codec model and picture ROM, what it checks, how long it runs | Audrey | About 150 words |
| 3.2 | (ii) Audio module: band accumulator *or* log-Mel. Input rationale, why the output proves correctness, annotated waveform | Amelia | Use dividers, colour groups and comments; show only the essential signals |
| 3.3 | (ii) Video module: Sobel (delay is a strong story) *or* picker spacing | Josh | Same waveform standard |
| 3.4 | (ii) Third module: game FSM hit window *or* vowel CDC | Audrey | Gives one module from each side plus integration |
| 3.5 | (iii) One test failing against a deliberately broken module, with the breakage named | Shiyao | E.g. the gate that never clears, or a window scaling the wrong half (both appear on the markers' list). Screenshot the `$fatal` output |
| **Q4. Hardware Mindset (~300 words, ~0.75 pages)** | | | |
| 4.1 | (i) ALM, M10K and DSP prediction with calculations, then Fitter actuals and the differences | Audrey | Josh supplies the line-buffer M10K count; Amelia supplies the multipliers in the Mel/normaliser stages |
| 4.2 | (ii) Fmax of all four clocks, worst path in the slowest domain, how to fix it and the cost | Audrey | |
| 4.3 | (iii) Post-Technology Map Viewer: one CDC plus a line-buffer M10K, screenshots and the quoted RTL | Josh | His line buffer is the natural M10K. Crop and annotate the screenshots |
| **Q5, Statement and submission** | | | |
| 5.1 | Contributions table: modules and testbenches per member, who uploads | Audrey | |
| 5.2 | AI Statement: tools, 2–3 excerpts, one place the AI was wrong | Amelia | Everyone exports their own AI sessions as `AI_<tool>_<what-for>.pdf` and sends them by Sunday |
| 5.3 | **Proofread and final edit**: consistent terminology and numbers across sections, figure/caption style, template compliance, SIDs only, **5-page check**, trimming | Shiyao | Has authority to cut words. Also checks that the numbers in Q1 match Q2 and Q4 |
| 5.4 | Upload report PDF to Canvas and code to Ed (with test run script, `.sof`, `.mif`s; no `db/`) | Audrey | Upload by 9pm Monday, not 11:58 |

## Load per person

- **Shiyao (lightest):** Q2(a) gate, the Q3(iii) failing test, a changes list for Q1, and the full proofread and final edit.
- **Amelia:** Q1 audio modules, Q2(b) with fixed-point formats, Figure 1, Q3 audio waveform, AI Statement.
- **Josh:** Q1 video modules, Q2(c), Figure 2, Q3 video waveform, Q4(iii) screenshots.
- **Audrey:** block diagram, Q1 game modules with FSM, Q1(iii), Q3 system test and third waveform, Q4(i)–(ii), Q5, both uploads.
