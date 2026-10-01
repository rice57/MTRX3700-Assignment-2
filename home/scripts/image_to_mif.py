#!/usr/bin/env python3
"""Any picture -> 320x240 8-bit grey .mif + .hex + .png (for the reader, or for the assignment's piano).
    python3 scripts/image_to_mif.py photo.jpg images/photo
Needs Pillow. Stretches to exactly 320x240 and converts to greyscale. (No letterbox: grey borders
next to white keys would add false vertical edges, i.e. false key boundaries.)"""
import sys, os
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from make_barcode import write_mif, write_hex, write_png, W, H

src, out = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("L")
orig = im.size
im = im.resize((W, H), Image.LANCZOS)   # stretch to fill 320x240: key gaps stay vertical, no grey borders
img = np.asarray(im, dtype=np.uint8)
write_mif(out + ".mif", img); write_hex(out + ".hex", img); write_png(out + ".png", img)
print(f"wrote {out}.mif/.hex/.png from {src} ({orig[0]}x{orig[1]} stretched to {W}x{H})")