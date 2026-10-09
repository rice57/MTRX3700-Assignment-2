# Audio pipeline: microphone to vowel

```mermaid
flowchart LR
    MIC["WM8731 codec<br/>+ I²S receiver"]

    subgraph AUD["audio_clk domain · 3.072 MHz"]
        direction LR
        DEC["decimate.sv<br/>41-tap FIR, keep 1 in 4<br/>48 → 12 kHz"]
        WIN["window_function.sv<br/>Hamming, 1024 × 16 ROM<br/>latency 2 clk"]
        LVL["audio_level.sv<br/>level, noise floor,<br/>12 dB gate, dB readout"]
    end

    FIFO[["fft_input_buffer.sv<br/>dual-clock FIFO, 1024 × 16<br/>CDC: audio_clk → fft_clk"]]

    subgraph FFTD["fft_clk domain · 18.432 MHz"]
        direction LR
        FFT["FFT.v<br/>1024-point"]
        MAG["fft_mag_sq.sv<br/>Re² + Im²<br/>latency 2 clk"]
        PEAK["fft_find_peak.sv<br/>bins 0–511"]
        BAND["band_energy.sv<br/>24 Mel triangles<br/>UQ0.12 weight ROM"]
        NORM["normalise_log.sv<br/>log₂ − mean + 128<br/>latency 51 clk"]
        CLS["vowel classifier (provided)<br/>4 templates per vowel<br/>vote over M = 5 frames"]
        OBUF["fft_output_buffer.sv<br/>SignalTap debug only"]
    end

    MIC -->|"SQ16.0 · 48 kHz"| DEC
    MIC -->|"SQ16.0 · 48 kHz"| LVL
    DEC -->|"SQ16.0 · 12 kHz"| WIN
    WIN -->|"SQ16.0 · 12 kHz"| FIFO
    FIFO -->|"SQ16.0 · 1024-word burst per frame"| FFT
    FFT -->|"Re, Im: 2 × SQ16.0<br/>bit-reversed order"| MAG
    MAG -->|"UQ33.0 · 1 bin per clk"| PEAK
    MAG -->|"UQ33.0 · 1 bin per clk"| BAND
    MAG -.-> OBUF
    BAND -->|"24 × UQ40.0 · band_valid"| NORM
    NORM -->|"24 × UQ8.8 (16-bit) · feature_valid<br/>1 vector per 1 572 864 clk"| CLS
    LVL -->|"voice_active (1 bit) → enable<br/>[CDC: audio_clk → fft_clk]"| CLS

    PEAK -->|"peak_k UQ9.0"| HEX53["HEX5–3<br/>peak bin"]
    LVL -->|"level_db 7-bit"| HEX10["HEX1–0<br/>level in dB"]
    LVL -->|"led_bar 10-bit"| LEDR["LEDR9–0<br/>envelope bar"]
    CLS -->|"result 2-bit, reject"| HEX2["HEX2<br/>vowel"]
    CLS -->|"result 2-bit, confidence 8-bit,<br/>reject, result_valid"| GAME["Game FSM<br/>[CDC → pixel clock]"]
```
