# Broken copies the benches catch (evidence for Q3, "markers break our modules")

Each row: one deliberate edit to the module (in a scratch copy, never committed), run with
`python3 home/scripts/run_all_tests_verilator.py <bench>`. All fail with `$fatal`; the unbroken module passes.
Task 3, steps d to f, 6 Oct.

| Bench | Broken copy | Message that catches it |
|---|---|---|
| tb_fft_input_buffer | burst of 1023 words (`n == NSamples-2`) | frame 0: fft_input_valid was high for 1023 cycles, must be 1024 consecutive |
| tb_fft_input_buffer | `fft_read = full` only | frame 0: fft_input_valid was high for 1 cycles, must be 1024 consecutive |
| tb_fft_mag_sq | unsigned multiply of the real part | output 2: mag_sq = 8589803521, expected 1 |
| tb_fft_mag_sq | valid one clock early | mag_valid = 1 but an input was not valid 2 clocks ago |
| tb_fft_find_peak | no negative-half filter | frame 0: peak_k = 959, expected 489 |
| tb_fft_find_peak | `>=` instead of `>` | frame 2: peak_k = 511, expected 0 |
| tb_fft_find_peak | no restart when mag_valid drops | frame 0: peak_k = 127, expected 489 |
| tb_mic_load | LSB taken from the register, not adcdat | 8 of 8 samples received, 4 wrong |
| tb_mic_load | falling edge of ADCLRC (right channel) | 8 of 8 samples received, 8 wrong |
| tb_decimate | keeps 1 in 3 | filter output 3: y_valid = 1, expected 0 (one in every 4) |
| tb_decimate | keeps the wrong phase | filter output 0: y_valid = 0, expected 1 |
| tb_decimate | filter without the /4 (the headroom bug) | filter output 48: y_data = 14135, true filtered value = -12851 (wrapped?) |
| tb_fft_pitch_detect | window is a passthrough | window: sample 1 is -2, expected -2 x 2622 >> 15 = -1 |
| tb_fft_pitch_detect | decimate keeps 1 in 3 | frame 0: peak bin 63, expected 84 |
| tb_fft_pitch_detect | FIFO burst of 1023 words | FFT input burst was 1023 clocks long, must be 1024 contiguous |

## A bench that missed one first (AI Statement material)

The first version of tb_fft_pitch_detect passed with the 1023-word FIFO burst. The test input is periodic, so the FFT
simply finished its frame with the first word of the next burst and the peak bin and mag_valid length were still right.
Fixed by checking the FFT input enable is exactly 1024 contiguous clocks. tb_fft_input_buffer catches the same bug
at unit level.

Also: the earlier headroom plan said `acc[29:14]` divides by 4. It multiplies by 4 (`acc[33:18]` divides by 4);
caught on review, and the final change is `y_data <= W'(acc >>> 2)`.

## Task 4, audio_side (6 Oct)

| Bench | Broken copy | Message that catches it |
|---|---|---|
| tb_audio_side | level_db and led_bar swapped in the cdc_latch bundle | quiet part reads 0 dB, expected a low non-zero level |
| tb_audio_side | gate not connected (voice_active stuck at 0) | voice_active is 0 at sample 10080, 480 samples into the tone |
| tb_audio_side | level fed the sample with the sign bit flipped (offset binary) | voice_active opened in the quiet part (sample 178) |

## Task 3 leftover, codec set-up (6 Oct)

| Bench | Broken copy | Message that catches it |
|---|---|---|
| tb_i2c_master | address sent LSB first | write 0: error = 1 for the right address |
| tb_i2c_master | data byte sent LSB first | write 0: R7 = 0x082, expected 0x041 |
| tb_i2c_master | master holds SDA low in ACK1 (fakes the ACK) | the slave saw 7 I2C protocol error(s) |
| tb_i2c_master | write_ready high during the transfer | write_ready came back after 0 clocks; a 3-byte transfer needs about 30 |
| tb_set_audio_encoder | R7 = 0x042 (I2S, not Left-Justified) | R7 Digital Audio Interface Format = 0x042, expected 0x041 |
| tb_set_audio_encoder | last command (R9 Active) never sent | R9 Active Control = 0x000, expected 0x001 |

Bench bug caught on the way (AI Statement material): the first tb_i2c_master declared `int n_before = write_count;`
inside the `initial` block. Such a variable is static, so the initialiser ran once at time 0 and the second write
was reported as "2 writes". Fixed by declaring and assigning separately.

## Integration step: audio_to_game, classifier in audio_side (7 Oct)

| Bench | Broken copy | Message that catches it |
|---|---|---|
| tb_audio_to_game | never disarms (a pulse per good result) | unexpected vowel_valid (vowel 2): 1 pulse(s) expected so far |
| tb_audio_to_game | counts rejected results | pulse 0: vowel = 1, expected 2 |
| tb_audio_to_game | no re-arm when the gate closes | pulse 1: vowel = 3, expected 1 |
| tb_audio_to_game | CONFIRM off by one | unexpected vowel_valid (vowel 2): 0 pulse(s) expected so far |
| tb_audio_to_game | sends while the gate is shut (only visible at CONFIRM = 1) | CONFIRM = 1 copy: 10 pulses, expected 6 |
| tb_audio_side | classifier enable tied to 1 | classifier enable = 1 but voice_active = 0 |

Two benches that missed at first (AI Statement material): the shut-gate send was invisible at CONFIRM = 3 (the count is
held at 0, so the term is redundant there), fixed with a second CONFIRM = 1 copy; and "every shut-gate result is
rejected" passed with the classifier always enabled, because the placeholder templates reject noise anyway. Fixed by
checking the enable wiring directly.

## Whole-system test, shine_sing_top (7 Oct)

tb_shine_sing_system (codec model as microphone, VGA pins as display, TEST_VOWEL standing in for the classifier).
One run is about 70 s of wall time (0.9 s of simulated time).

| Broken copy | Message that catches it |
|---|---|
| the vowel's lane is wrong (`vowel ^ 1` into the game) | lane 0 was not hit within 0.3 s of the singing ... (HEX2 = 0, HEX1-0 = 61) |
| audio_to_game never sees the gate | lane 0 was not hit within 0.3 s of the singing ... (HEX2 = 0, HEX1-0 = 61) |
| mic_load reads the right channel (silence) | lane 0 was not hit within 0.3 s of the singing ... (HEX2 = -1, HEX1-0 = 00) |
| HEX3 shows the wrong peak digit | HEX5-3 shows 88, expected the peak bin 84 |
| view switch stuck on the edge map | lane 0 never turned red within 0.9 s (VGA frames so far: 53; red seen on lanes 0000) |

**Survived (not a bug in the test, but worth knowing):** the Sobel switch tied to 0 (1-D edges). Both detectors find the
same keys, so the whole-system test cannot tell them apart. tb_key_finder, tb_sobel and tb_step6_video cover the detectors.

Mistakes caught on the way (AI Statement material):
- Two "failures" of the first broken copies were my own syntax error in the bench (adjacent string literals are not
  joined in SystemVerilog), not the design being caught. Found because the message line was missing: always read why a
  broken copy failed.
- Wrapping the classifier in a `generate` block (for TEST_VOWEL) renamed `dut.u_classifier` to
  `dut.g_classifier.u_classifier` and broke tb_audio_side's enable check. The full suite caught it.
- With the placeholder templates the classifier rejects the test tone in every frame, so a whole-system test through the
  real classifier could never see a hit; that is why the classifier's decision is the one thing replaced.
