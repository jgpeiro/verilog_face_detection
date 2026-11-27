#!/usr/bin/env python3
"""Face detection check on any photo, for the Tang Primer 20K port.

  cd sim && python3 check_face.py my_face.jpg            (needs numpy, pillow, iverilog)
  cd sim && python3 check_face.py my_face.jpg --system   (also the full camera -> LCD simulation)

The photo is centre-cropped to 4:3 and scaled to a 320x240 RGB565 camera frame.
1. Python model (tools/golden.py): luma as cam_pipeline computes it, 64x60
   downscale as face_capture.v does it, then the detector and landmark trees.
2. RTL engine (tb_engine.v) on the same 64x60 image: box, hits and all 68
   points must match the model exactly.
3. --system: tb_face.v feeds the RGB565 frame as a camera would through
   cam_pipeline, face_capture, face_ram, face_engine, frame_buffer and lcd_out,
   checks the captured 64x60 image and the results, and saves the LCD screen
   with the overlay (<photo>_lcd.png).
The face should fill roughly 40-90 % of the picture height."""
import os, re, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'src')
sys.path.insert(0, os.path.join(HERE, '..', 'tools'))
import golden

def rom_words(path):
    words = [0] * 4096
    for a, w in re.findall(r"12'd(\d+): q <= 18'h([0-9A-F]+);", open(path).read()):
        words[int(a)] = int(w, 16)
    return words

def camera_frame(photo):
    im = Image.open(photo).convert('RGB')
    w, h = im.size
    if w * 3 > h * 4: im = im.crop(((w - h*4//3)//2, 0, (w + h*4//3)//2, h))
    else:             im = im.crop((0, (h - w*3//4)//2, w, (h + w*3//4)//2))
    a = np.asarray(im.resize((320, 240), Image.LANCZOS)).astype(np.uint32)
    return ((a[..., 0] >> 3) << 11) | ((a[..., 1] >> 2) << 5) | (a[..., 2] >> 3)

def run(cmd, **kw):
    return subprocess.run(cmd, check=True, cwd=HERE, **kw)

def main(photo, system=False, rom_v=os.path.join(SRC, 'face_rom.v')):
    p565 = camera_frame(photo)
    open(os.path.join(HERE, 'face_cam.hex'), 'w').write('\n'.join(f'{v:04x}' for v in p565.flatten()))
    luma = golden.luma565(p565)
    img = golden.downscale320(luma)
    E = golden.Engine(rom_words(rom_v))
    box = E.detect(img)
    print(f"model : {len(E.hits)} windows accepted, face box (Q4) = {box}, "
          f"~{E.stats['cycles']/36e3:.0f} ms of pixel reads at 36 MHz")
    pts = []
    if box:
        alpha, pts = E.landmarks(img, box)
        print(f"model : alpha = {alpha}")
    # ---- RTL engine on the same 64x60 image
    open(os.path.join(HERE, 'img_check.hex'), 'w').write('\n'.join(f'{v:03x}' for v in img.flatten()))
    srcs = ['face_engine.v', os.path.basename(rom_v), 'lbp_detector.v', 'ert_landmarks.v', 'face_ram.v']
    run(['iverilog', '-g2005', '-o', 'tb_eng', 'tb_engine.v'] + [os.path.join(SRC, s) for s in srcs])
    run(['vvp', '-n', 'tb_eng', '+IMG=img_check.hex', '+OUT=out_check.txt'], capture_output=True)
    r = {l.split()[0]: l.split()[1:] for l in open(os.path.join(HERE, 'out_check.txt'))}
    rtl_box = tuple(int(v) for v in r['found'][2:5]) if r['found'][0] == '1' else None
    ok = rtl_box == box
    if box: ok &= [int(v) for v in r['points']] == [v for p in pts for v in p]
    print(f"RTL   : face box (Q4) = {rtl_box}  ->  {'MATCHES the model' if ok else 'DIFFERS from the model'}")
    # ---- preview at 320x240 (points are 640x480-crop pixels: screen = 32 + x/2, y/2)
    prev = Image.fromarray(np.stack([((p565 >> 11) & 31) << 3, ((p565 >> 5) & 63) << 2,
                                     (p565 & 31) << 3], -1).astype(np.uint8)).resize((640, 480), Image.NEAREST)
    d = ImageDraw.Draw(prev)
    d.rectangle([0, 0, 63, 479], outline=(80, 80, 80)); d.rectangle([576, 0, 639, 479], outline=(80, 80, 80))
    if box:
        bx, by, bs = [v / 2 for v in box]
        d.rectangle([64 + bx, by, 64 + bx + bs, by + bs], outline=(255, 220, 0), width=2)
        for x, y in pts: d.rectangle([64 + x - 1, y - 1, 64 + x + 1, y + 1], fill=(0, 255, 64))
    base = os.path.splitext(os.path.basename(photo))[0]
    prev.save(os.path.join(HERE, base + '_landmarks.png')); print('preview:', base + '_landmarks.png')
    # ---- full system
    if system:
        srcs = ['cam_pipeline.v', 'frame_buffer.v', 'lcd_out.v', 'osd_rom.v', 'cam_monitor.v',
                'face_capture.v', 'face_ram.v', 'face_engine.v', os.path.basename(rom_v),
                'lbp_detector.v', 'ert_landmarks.v', 'face_overlay.v']
        run(['iverilog', '-g2005', '-o', 'tb_face', 'tb_face.v'] + [os.path.join(SRC, s) for s in srcs])
        out = run(['vvp', '-n', 'tb_face', '+IMG=face_cam.hex', '+OUT=face_lcd.hex'],
                  capture_output=True, text=True).stdout
        print('\n'.join('system: ' + l for l in out.splitlines() if l and not l.startswith('VCD')))
        cap = np.array([int(l, 16) for l in open(os.path.join(HERE, 'face_captured.hex'))]).reshape(60, 64)
        same_img = np.array_equal(cap, img)
        r = {l.split()[0]: l.split()[1:] for l in open(os.path.join(HERE, 'face_sys.txt'))}
        sys_box = tuple(int(v) for v in r['found'][2:5]) if r['found'][0] == '1' else None
        same_res = sys_box == box and (not box or [int(v) for v in r['points']] == [v for p in pts for v in p])
        print(f"system: captured 64x60 image {'MATCHES' if same_img else 'DIFFERS from'} the model, "
              f"results {'MATCH' if same_res else 'DIFFER'}")
        ok &= same_img and same_res
        v = np.array([int(l, 16) for l in open(os.path.join(HERE, 'face_lcd.hex'))], dtype=np.uint32)
        rgb = np.dstack([(v >> 16) & 255, (v >> 8) & 255, v & 255]).reshape(272, 480, 3).astype(np.uint8)
        rgb &= np.array([0xF8, 0xFC, 0xF8], dtype=np.uint8)          # panel's 5-6-5 wiring
        Image.fromarray(rgb).save(os.path.join(HERE, base + '_lcd.png')); print('LCD screen:', base + '_lcd.png')
    return ok

if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    sys.exit(0 if main(args[0], system='--system' in sys.argv) else 1)
