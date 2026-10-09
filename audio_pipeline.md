# Audio pipeline: microphone to vowel

```mermaid
flowchart LR
    MIC["WM8731 codec<br/>+ I²S receiver"]

    subgraph AUD["audio_clk domain · 3.072 MHz"]
        direction LR
        DEC["decimate.sv<br/>41-tap FIR, keep 1 in 4<br/>48 → 12 kHz"]
        WIN["window_function.sv<br/>Hamming, [15:0] rom[0:1023]<br/>latency 2 clk"]
        LVL["audio_level.sv<br/>level, noise floor,<br/>12 dB gate, dB readout"]
    end

    FIFO[["fft_input_buffer.sv<br/>CDC: dual-clock FIFO<br/>1024 words<br/>audio_clk → fft_clk"]]
    SYNC[["CDC: 2-flop synchroniser<br/>[confirm]<br/>audio_clk → fft_clk"]]

    subgraph FFTD["fft_clk domain · 18.432 MHz"]
        direction LR
        FFT["FFT.v<br/>1024-point"]
        MAG["fft_mag_sq.sv<br/>Re² + Im²<br/>latency 2 clk"]
        PEAK["fft_find_peak.sv<br/>bins 0–511"]
        BAND["band_energy.sv<br/>24 Mel triangles<br/>weight ROM"]
        NORM["normalise_log.sv<br/>log₂ − mean + offset<br/>latency 51 clk"]
        CLS["vowel classifier (provided)<br/>4 templates per vowel<br/>vote over 5 frames"]
        OBUF["fft_output_buffer.sv<br/>SignalTap debug only"]
    end

    GSYNC[["CDC: [mechanism, confirm]<br/>fft_clk → pixel_clk"]]

    subgraph PIX["pixel_clk domain · 25 MHz"]
        GAME["Game FSM"]
    end

    MIC -->|"audio_input[15:0] · 48 kHz"| DEC
    MIC -->|"sample[15:0] · 48 kHz"| LVL
    DEC -->|"y_data[15:0] · 12 kHz"| WIN
    WIN -->|"y_data[15:0] · 12 kHz"| FIFO
    FIFO -->|"fft_input[15:0] · 1024-word burst<br/>11.7 frames/s"| FFT
    FFT -->|"do_re[15:0], do_im[15:0]<br/>1024 bins/frame"| MAG
    MAG -->|"mag_sq[32:0] · 1 bin/clk"| PEAK
    MAG -->|"mag_sq[32:0] · 1 bin/clk"| BAND
    MAG -.-> OBUF
    BAND -->|"band_sum[23:0][39:0] · 11.7 frames/s"| NORM
    NORM -->|"feature[23:0][15:0] · 11.7 frames/s"| CLS
    LVL -->|"voice_active"| SYNC
    SYNC -->|"enable"| CLS

    PEAK -->|"peak_k[9:0] · 11.7 frames/s"| HEX53["HEX5–3<br/>peak bin"]
    LVL -->|"level_db[6:0] · 5.9 Hz"| HEX10["HEX1–0<br/>level in dB"]
    LVL -->|"led_bar[9:0]"| LEDR["LEDR9–0<br/>envelope bar"]
    CLS -->|"result[1:0], reject"| HEX2["HEX2<br/>vowel"]
    CLS -->|"result[1:0], confidence[7:0],<br/>reject, result_valid · 11.7 frames/s"| GSYNC
    GSYNC --> GAME
```
