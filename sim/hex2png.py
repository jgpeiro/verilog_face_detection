# hex2png.py in.hex out.png W H [panel]
#   one RRGGBB (or RGB565 if 4 digits) per line; "panel" truncates to the
#   LCD's 5-6-5 bits like the real Dock wiring does.
import sys, numpy as np
from PIL import Image
W, H = int(sys.argv[3]), int(sys.argv[4])
lines = [l.strip() for l in open(sys.argv[1]) if l.strip()]
assert len(lines) == W*H, (len(lines), W*H)
if len(lines[0]) == 4:
    v = np.array([int(l, 16) for l in lines], dtype=np.uint32)
    rgb = np.dstack([((v>>11)&31)<<3, ((v>>5)&63)<<2, (v&31)<<3])
else:
    v = np.array([int(l, 16) for l in lines], dtype=np.uint32)
    rgb = np.dstack([(v>>16)&255, (v>>8)&255, v&255])
rgb = rgb.reshape(H, W, 3).astype(np.uint8)
if len(sys.argv) > 5 and sys.argv[5] == "panel":
    rgb = rgb & np.array([0xF8, 0xFC, 0xF8], dtype=np.uint8)
Image.fromarray(rgb).save(sys.argv[2])
