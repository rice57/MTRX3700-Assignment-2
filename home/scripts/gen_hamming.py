#!/usr/bin/env python3
"""Writes data/hamming_1024.hex (run from home/: python scripts/gen_hamming.py): the 1024 Hamming window coefficients as unsigned Q1.15 (one 4-digit hex per line).
w[n] = 0.54 - 0.46*cos(2*pi*n/(N-1)), the same window as audio_model.hamming(); 1.0 is clipped to 32767."""
import math, pathlib
N = 1024
out = pathlib.Path("data/hamming_1024.hex"); out.parent.mkdir(exist_ok=True)
with open(out, "w") as f:
    for n in range(N):
        w = 0.54 - 0.46 * math.cos(2 * math.pi * n / (N - 1))
        f.write(f"{min(32767, math.floor(w * 32768 + 0.5)):04X}\n")
