#!/usr/bin/env python3
"""Block diagrams of the Tang Primer 20K image lab, written as SVG into doc/img.
    python3 doc/src/diagrams.py
Style: light grey panel, pastel boxes with a darker outline, grey arrows,
Roboto / Roboto Condensed text (the document's fonts)."""
import os, html

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'img')

PAL = {   # fill, stroke, title colour
    'blue':   ('#DCE6F5', '#7D9DC8', '#1F3F73'),
    'green':  ('#DDF0DC', '#7DB57B', '#21562A'),
    'orange': ('#FDE5CC', '#E0A05C', '#7A4310'),
    'pink':   ('#F8DCE3', '#D88399', '#7A1F38'),
    'purple': ('#E4DFF3', '#9A8BC6', '#3E2F75'),
    'yellow': ('#FCF3C6', '#D3BA4E', '#5E4D07'),
    'teal':   ('#D6EEF0', '#6AB0B7', '#1C5459'),
    'grey':   ('#E9E9E9', '#9C9C9C', '#333333'),
    'white':  ('#FFFFFF', '#9C9C9C', '#333333'),
    'red':    ('#F7D2D6', '#C8485F', '#7A1428'),
}
INK, MUTED, LINE = '#333333', '#6B6B6B', '#555555'
FONT = "Roboto, sans-serif"
CFONT = "'Roboto Condensed', Roboto, sans-serif"
MFONT = "'Roboto Mono', monospace"

class D:
    def __init__(self, w, h, panel=True):
        self.w, self.h, self.el = w, h, []
        if panel:
            self.el.append(f'<rect x="0" y="0" width="{w}" height="{h}" fill="#F4F4F4"/>')

    def text(self, x, y, s, size=9, anchor='middle', weight='normal', color=INK, italic=False,
             font=None, rot=None):
        st = ' font-style="italic"' if italic else ''
        tr = f' transform="rotate({rot} {x} {y})"' if rot else ''
        f = font or FONT
        self.el.append(f'<text x="{x}" y="{y}" font-family="{f}" font-size="{size}" '
                       f'text-anchor="{anchor}" font-weight="{weight}" fill="{color}"{st}{tr}>'
                       f'{html.escape(s)}</text>')

    def box(self, x, y, w, h, col='blue', title=None, lines=(), tsize=9.5, lsize=7.5, r=3,
            dashed=False, title_y=None, align='middle', mono_lines=False):
        fill, stroke, tcol = PAL[col]
        da = ' stroke-dasharray="4 3"' if dashed else ''
        self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" '
                       f'stroke="{stroke}" stroke-width="1"{da}/>')
        n = len(lines)
        block = (tsize + 3 if title else 0) + n * (lsize + 2.2)
        ty = title_y if title_y is not None else y + (h - block) / 2 + tsize
        cx = x + w / 2 if align == 'middle' else x + 6
        if title:
            self.text(cx, ty, title, tsize, align if align != 'middle' else 'middle' if align == 'middle' else 'start',
                      'bold', tcol) if False else self.text(cx, ty, title, tsize, 'middle' if align == 'middle' else 'start', 'bold', tcol)
            ty += 3
        for i, l in enumerate(lines):
            self.text(cx, ty + (i + 1) * (lsize + 2.2), l, lsize, 'middle' if align == 'middle' else 'start',
                      color=MUTED if not mono_lines else INK, font=MFONT if mono_lines else CFONT)

    def region(self, x, y, w, h, col, label, label_side='left'):
        fill, stroke, tcol = PAL[col]
        self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="5" fill="{fill}" '
                       f'fill-opacity="0.35" stroke="{stroke}" stroke-width="1.1" stroke-dasharray="5 3"/>')
        if label_side == 'left':
            self.text(x + 7, y + 12, label, 8.5, 'start', 'bold', tcol)
        else:
            self.text(x + w - 7, y + 12, label, 8.5, 'end', 'bold', tcol)

    def arrow(self, pts, label=None, lpos=None, col=LINE, dashed=False, head='end', width=1.1,
              lsize=7.5, lanchor='middle', lcol=MUTED):
        d = ' '.join(f'{x},{y}' for x, y in pts)
        da = ' stroke-dasharray="4 3"' if dashed else ''
        self.el.append(f'<polyline points="{d}" fill="none" stroke="{col}" stroke-width="{width}"{da}/>')
        def headat(p, q):
            import math
            (x1, y1), (x2, y2) = p, q
            a = math.atan2(y2 - y1, x2 - x1); L, W = 7, 3.2
            bx, by = x2 - L * math.cos(a), y2 - L * math.sin(a)
            px, py = -math.sin(a) * W, math.cos(a) * W
            self.el.append(f'<polygon points="{x2},{y2} {bx+px},{by+py} {bx-px},{by-py}" fill="{col}"/>')
        if head in ('end', 'both'): headat(pts[-2], pts[-1])
        if head in ('start', 'both'): headat(pts[1], pts[0])
        if label:
            if lpos is None:
                (x1, y1), (x2, y2) = pts[0], pts[1]
                lpos = ((x1 + x2) / 2, (y1 + y2) / 2 - 4)
            self.text(lpos[0], lpos[1], label, lsize, lanchor, color=lcol, font=CFONT)

    def line(self, pts, col=LINE, width=1, dashed=False):
        d = ' '.join(f'{x},{y}' for x, y in pts)
        da = ' stroke-dasharray="3 3"' if dashed else ''
        self.el.append(f'<polyline points="{d}" fill="none" stroke="{col}" stroke-width="{width}"{da}/>')

    def rect(self, x, y, w, h, fill, stroke='none', sw=1, r=0, op=1):
        self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" '
                       f'fill-opacity="{op}" stroke="{stroke}" stroke-width="{sw}"/>')

    def save(self, name):
        s = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" '
             f'viewBox="0 0 {self.w} {self.h}">\n' + '\n'.join(self.el) + '\n</svg>\n')
        open(os.path.join(OUT, name), 'w').write(s)


# ======================================================================= system
def system():
    d = D(900, 470)
    d.text(450, 18, 'Tang Primer 20K + Dock: GW2A-LV18PG256C8/I7', 9, color=MUTED, italic=True)
    d.region(150, 28, 600, 432, 'grey', 'FPGA')
    # left: camera + buttons
    d.box(12, 60, 110, 70, 'orange', 'OV2640', ['DVP connector J11', 'RGB565 320×240', 'D7..D0, PCLK, HREF, VSYNC'])
    d.box(12, 150, 110, 44, 'grey', 'Buttons S0–S2', ['S0 reset, S1, S2'])
    d.box(12, 210, 110, 40, 'grey', '27 MHz oscillator', ['ball H11'])
    d.box(778, 60, 110, 70, 'teal', 'RGB LCD 480×272', ['40-pin connector J7', 'RGB 5-6-5, DE + sync', '9 MHz DCLK'])
    d.box(778, 150, 110, 44, 'grey', 'LEDs 2–5', ['status, frames, errors, face'])
    # inside
    d.box(170, 52, 150, 62, 'yellow', 'ov2640_config', ['SCCB master, open drain', '225 register writes', 'ACK check, 2 retries'])
    d.box(170, 128, 150, 44, 'grey', 'ui_control', ['debounce, short / long press'])
    d.box(170, 186, 150, 52, 'grey', 'cam_monitor', ['fps, video present, size,', 'errors → decimal'])
    d.box(170, 252, 150, 36, 'blue', 'rPLL', ['9 / 12 / 36 MHz'])
    d.box(345, 52, 170, 96, 'green', 'cam_pipeline', ['byte pairing → RGB888', 'optional gray-world AWB', '3×3 luma window, 11 effects',
                                                       'split screen', 'camera PCLK domain'])
    d.box(345, 166, 170, 62, 'blue', 'frame_buffer', ['320×240, 4:2:0 in block RAM', '38 BSRAM, dual clock', 'write PCLK, read 9 MHz'])
    d.box(545, 52, 190, 96, 'teal', 'lcd_out', ['480×272 timing, 60 Hz', 'picture window + frame', 'OSD panel (osd_rom)',
                                                'face overlay (face_overlay)', 'LCD 9 MHz domain'])
    d.box(345, 300, 170, 50, 'green', 'face_capture', ['centre 256×240 luma → 64×60', 'read-modify-write'])
    d.box(345, 372, 170, 44, 'purple', 'face_ram', ['4096 × 9, 2 BSRAM, dual clock'])
    d.box(545, 300, 190, 116, 'pink', 'face_engine  (36 MHz)', ['sequencer: capture → detect → landmarks',
                                                                 'lbp_detector: OpenCV LBP cascade',
                                                                 'ert_landmarks: dlib 68-point trees',
                                                                 'face_rom: 4096 × 18, 4 BSRAM'], title_y=322)
    # arrows
    d.arrow([(122, 121), (345, 121)], 'pixels', (232, 117))
    d.arrow([(170, 83), (122, 83)], 'SCL / SDA', (146, 78), head='both')
    d.arrow([(122, 172), (170, 150)])
    d.arrow([(122, 230), (170, 268)])
    d.arrow([(430, 148), (430, 166)])
    d.arrow([(515, 197), (575, 197), (575, 148)], 'read 2 clocks', (555, 210))
    d.arrow([(735, 95), (778, 95)])
    d.arrow([(735, 130), (760, 130), (760, 172), (778, 172)])
    d.arrow([(320, 140), (345, 140)], 'settings', (333, 135), lsize=6.8)
    d.arrow([(345, 108), (334, 108), (334, 325), (345, 325)], 'luma', (330, 270), lanchor='end')
    d.arrow([(430, 350), (430, 372)])
    d.arrow([(545, 394), (515, 394)], head='both')
    d.arrow([(545, 325), (515, 325)], 'cap_req / ack', (530, 318), head='both', lsize=6.8)
    d.arrow([(700, 300), (700, 148)], 'results (mirrored)', (706, 240), lanchor='start')
    d.arrow([(320, 230), (330, 230), (330, 246), (530, 246), (530, 138), (545, 138)], 'status', (430, 258), dashed=True)
    d.save('system.svg')

# ======================================================================= clocks
def clocks():
    d = D(900, 300)
    d.box(15, 105, 110, 50, 'grey', '27 MHz oscillator', ['ball H11 (GCLKT_0)'])
    d.box(175, 70, 190, 130, 'blue', 'rPLL  (lcd_cam_pll)', ['IDIV_SEL 2, FBDIV_SEL 3, ODIV_SEL 16',
          'VCO = 27 × 4 / 3 × 16 = 576 MHz', 'CLKOUT = 36 MHz', 'CLKOUTD = CLKOUT / 4 = 9 MHz',
          'CLKOUTD3 = CLKOUT / 3 = 12 MHz'])
    d.arrow([(125, 130), (175, 130)])
    d.box(470, 22, 170, 46, 'pink', 'face engine  36 MHz', ['clk_eng'])
    d.box(470, 84, 170, 46, 'teal', 'LCD  9 MHz', ['clk_lcd, also the LCD DCLK pin'])
    d.box(470, 146, 170, 46, 'orange', 'OV2640 XCLK  12 MHz', ['camera PCLK comes back (≈24 MHz)'])
    d.box(470, 208, 170, 46, 'grey', 'board clock  27 MHz', ['UI, SCCB, monitor'])
    d.arrow([(365, 90), (420, 90), (420, 45), (470, 45)], 'CLKOUT', (400, 40))
    d.arrow([(365, 110), (470, 107)], 'CLKOUTD', (420, 103))
    d.arrow([(365, 165), (470, 169)], 'CLKOUTD3', (420, 162))
    d.arrow([(125, 145), (150, 145), (150, 245), (470, 231)])
    # resets
    d.box(690, 22, 195, 232, 'white', 'reset_sync  ×4', [], title_y=40)
    for i, (n, c) in enumerate([('eng_rst_n', 'clk_eng'), ('lcd_rst_n', 'clk_lcd'), ('pcl_rst_n', 'CAM_PCLK'),
                                ('sys_rst_n', 'I_clk')]):
        y = 52 + i * 49
        d.box(705, y, 165, 38, ['pink', 'teal', 'orange', 'grey'][i], n, [f'4-flop shift register on {c}'],
              tsize=8.5, lsize=7)
        d.arrow([(640, y + 19 - 4 if i < 4 else y), (705, y + 19)])
    d.text(450, 280, 'asynchronous assert, synchronous release: sys_rst_n = sync(LOCK & S0); every other domain is released from sys_rst_n',
           7.5, color=MUTED, italic=True)
    d.save('clocks.svg')

# ======================================================================= clock domains
def domains():
    d = D(900, 380)
    d.el.append('<g transform="translate(0,20)">')
    d.region(10, 10, 210, 340, 'grey', 'I_clk  27 MHz')
    d.region(235, 10, 210, 340, 'orange', 'CAM_PCLK  ≈24 MHz')
    d.region(460, 10, 200, 340, 'pink', 'clk_eng  36 MHz')
    d.region(675, 10, 215, 340, 'teal', 'clk_lcd  9 MHz')
    d.box(25, 40, 180, 40, 'grey', 'ui_control', ['mode, param, colour, split, face_on'])
    d.box(25, 100, 180, 40, 'yellow', 'ov2640_config', ['done, error count'])
    d.box(25, 160, 180, 40, 'grey', 'cam_monitor', ['fps, size, detections / s'])
    d.box(250, 40, 180, 50, 'green', 'cam_pipeline', ['settings: 2-flop synchroniser'])
    d.box(250, 120, 180, 50, 'blue', 'frame_buffer write', ['true dual-clock block RAM'])
    d.box(250, 210, 180, 50, 'green', 'face_capture', ['cap_req: 3-flop synchroniser'])
    d.box(475, 210, 170, 50, 'pink', 'face_engine', ['cap_ack: 2-flop synchroniser'])
    d.box(475, 290, 170, 44, 'purple', 'face_ram', ['port A PCLK, port B clk_eng'])
    d.box(690, 40, 185, 50, 'teal', 'lcd_out', ['all status: 2-flop synchronisers', '(quasi-static values)'])
    d.box(690, 120, 185, 50, 'blue', 'frame_buffer read', ['2-clock latency'])
    d.box(690, 210, 185, 50, 'teal', 'face_overlay', ['result mirror: distributed RAM,', 'written clk_eng, read async'])
    d.arrow([(205, 60), (250, 60)], 'settings', (228, 55))
    d.arrow([(205, 50), (226, 50), (226, -8), (684, -8), (684, 55), (690, 55)], 'settings, status', (450, -12))
    d.arrow([(340, 90), (340, 120)])
    d.arrow([(430, 145), (690, 145)], 'pixels (BSRAM)', (560, 140))
    d.arrow([(340, 170), (340, 210)], 'luma', (346, 186), lanchor='start')
    d.arrow([(475, 225), (430, 225)], 'cap_req', (452, 220))
    d.arrow([(430, 245), (475, 245)], 'cap_ack', (452, 240))
    d.arrow([(300, 260), (300, 312), (475, 312)], '64×60 image (port A)', (390, 307))
    d.arrow([(560, 260), (560, 290)], head='both')
    d.arrow([(645, 235), (690, 235)], 'results', (667, 230))
    d.arrow([(560, 210), (560, 196), (215, 196), (205, 180)], 'detection toggle, face found', (560, 190), dashed=True)
    d.el.append('</g>')
    d.save('domains.svg')

# ======================================================================= pipeline
def pipeline():
    d = D(900, 270)
    st = [('0', 'input', ['register D, HREF,', 'VSYNC; x, y counters'], 'orange'),
          ('1', 'byte pair', ['first + second byte', '→ RGB565 pixel'], 'orange'),
          ('3', 'RGB888 + luma', ['expand 5-6-5,', 'R/B swap, Y=(R+2G+B)/4'], 'yellow'),
          ('4', 'white balance', ['R, B × gain (Q2.6)', 'gray-world loop'], 'yellow'),
          ('5', 'luma line buffer', ['512 × 16 BSRAM', 'two previous lines'], 'blue'),
          ('6', '3×3 window', ['shift on valid pixels', 'colour aligned'], 'green'),
          ('7', 'filter bank', ['Sobel, blur, sharpen,', 'emboss, centre'], 'green'),
          ('8', 'effect mux', ['11 effects + split', '→ RGB888, x, y'], 'pink')]
    x = 12
    for i, (n, t, ls, c) in enumerate(st):
        d.box(x, 70, 96, 70, c, t, ls, tsize=9, lsize=7)
        d.text(x + 48, 62, f'stage {n}', 7.5, color=MUTED, italic=True)
        if i: d.arrow([(x - 12, 105), (x, 105)])
        x += 108
    d.text(450, 30, 'camera PCLK domain: one byte per clock in, at most one pixel every second clock out', 8.5,
           color=MUTED, italic=True)
    # AWB loop
    d.box(330, 175, 200, 40, 'yellow', 'gray-world accumulator', ['Σ(R−G), Σ(B−G) on a 1-in-16 grid'], tsize=8.5, lsize=7)
    d.arrow([(372, 140), (372, 175)])
    d.arrow([(400, 175), (400, 140)], 'gains, once per frame', (406, 162), lanchor='start')
    d.arrow([(12 + 216 + 48, 140), (12 + 216 + 48, 240), (850, 240)], 'luma tap (stage 3) → face_capture', (560, 234))
    d.arrow([(864, 105), (894, 105)])
    d.text(876, 160, 'to the', 7.5, color=MUTED); d.text(876, 170, 'frame', 7.5, color=MUTED)
    d.text(876, 180, 'buffer', 7.5, color=MUTED)
    d.save('pipeline.svg')

# ======================================================================= frame buffer
def framebuffer():
    d = D(900, 300)
    d.region(10, 10, 520, 280, 'orange', 'write side: camera PCLK')
    d.region(545, 10, 345, 280, 'teal', 'read side: 9 MHz LCD clock', 'right')
    d.box(25, 40, 150, 70, 'yellow', 'stage A: transform', ['Y = (R + 2G + B) / 4', 'U = B − G,  V = R − G', 'Y → 6 bit, 2×2 dither'])
    d.box(195, 40, 145, 70, 'yellow', 'stage B: pair', ['left pixel held,', 'pair sums of U, V'])
    d.box(195, 135, 145, 60, 'blue', 'top-row buffer', ['256 × 32 BSRAM', '{Y, Y, ΣU, ΣV}'])
    d.box(360, 40, 155, 70, 'yellow', 'block word', ['bottom-right pixel:', 'U, V = Σ4 / 32 → 6 bit', 'address (y/2)·160 + x/2'])
    d.box(300, 215, 250, 55, 'purple', 'mem  19200 × 36  (38 BSRAM)', ['one word per 2×2 block'])
    d.box(570, 40, 150, 70, 'teal', 'address', ['(y/2)·160 + x/2', 'quadrant = {y0, x0}'])
    d.box(735, 40, 140, 70, 'teal', 'decode', ['pick Y of the quadrant', 'G = Y − (U+V)/4', 'R = V + G, B = U + G'])
    d.box(735, 140, 140, 45, 'teal', 'RGB888', ['2 clocks after r_en'])
    d.arrow([(175, 75), (195, 75)])
    d.arrow([(267, 110), (267, 135)], 'even rows: write', (273, 127), lanchor='start')
    d.arrow([(340, 165), (437, 165), (437, 110)], 'odd rows: read', (380, 160))
    d.arrow([(340, 75), (360, 75)])
    d.arrow([(437, 110), (437, 112)], head=None)
    d.arrow([(470, 110), (470, 215)], 'write', (476, 165), lanchor='start')
    d.arrow([(645, 110), (645, 242), (550, 242)], 'read', (651, 180), lanchor='start', head='both')
    d.arrow([(720, 75), (735, 75)])
    d.arrow([(805, 110), (805, 140)])
    d.save('framebuffer.svg')

# ======================================================================= layout
def layout():
    s = 1.6
    d = D(int(480 * s) + 60, int(272 * s) + 50)
    ox, oy = 30, 25
    d.rect(ox, oy, 480 * s, 272 * s, '#12161E')
    d.rect(ox + 330 * s, oy, 150 * s, 272 * s, '#1A202B')
    d.rect(ox + 2 * s, oy + 2 * s, 324 * s, 244 * s, '#3C4658')
    d.rect(ox + 4 * s, oy + 4 * s, 320 * s, 240 * s, '#5C7FA6')
    d.rect(ox + 4 * s, oy + 4 * s, 32 * s, 240 * s, '#3F5875')
    d.rect(ox + 292 * s, oy + 4 * s, 32 * s, 240 * s, '#3F5875')
    d.text(ox + 164 * s, oy + 120 * s, 'camera picture 320 × 240', 13, color='#FFFFFF', weight='bold')
    d.text(ox + 164 * s, oy + 132 * s, 'from the frame buffer, at (4, 4)', 9.5, color='#E8ECF2')
    d.text(ox + 164 * s, oy + 150 * s, 'face detector view: columns 32..287 of the picture', 9, color='#C9D6E6', italic=True)
    d.text(ox + 20 * s, oy + 200 * s, 'dimmed', 8, color='#C9D6E6', rot=-90)
    d.text(ox + 308 * s, oy + 200 * s, 'dimmed', 8, color='#C9D6E6', rot=-90)
    d.text(ox + 4 * s, oy + 262 * s, '05  SOBEL EDGES', 15, 'start', 'bold', '#FFB000', font=MFONT)
    lines = [(6, 'TANG PRIMER 20K', '#E8ECF2'), (18, 'FPGA IMAGE LAB', '#E8ECF2'), (44, 'info 1 (setting)', '#9FD8FF'),
             (56, 'info 2', '#9FD8FF'), (68, 'info 3', '#9FD8FF'), (80, 'SPLIT VIEW', '#9FD8FF'),
             (104, 'key hints ×5', '#7F8AA0'), (176, 'FACE FOUND  12/S', '#60E070'), (236, 'CAMERA OK', '#60E070'),
             (248, '30 FPS  320X240', '#9FD8FF')]
    for yy, t, c in lines:
        d.text(ox + 334 * s, oy + (yy + 7) * s, t, 9, 'start', color=c, font=MFONT)
    # dimensions
    d.text(ox + 240 * s, oy - 8, '480 px', 8.5, color=MUTED)
    d.text(ox - 10, oy + 136 * s, '272 px', 8.5, color=MUTED, rot=-90)
    d.text(ox + 405 * s, oy + 272 * s + 16, 'panel x ≥ 330, text at x = 334', 8, color=MUTED, italic=True)
    d.text(ox + 120 * s, oy + 272 * s + 16, 'effect name: 2× font at (4, 252)', 8, color=MUTED, italic=True)
    d.save('layout.svg')

# ======================================================================= face architecture
def face_arch():
    d = D(900, 330)
    d.region(10, 10, 250, 310, 'orange', 'camera PCLK')
    d.region(275, 10, 400, 310, 'pink', 'clk_eng 36 MHz')
    d.region(690, 10, 200, 310, 'teal', 'clk_lcd 9 MHz', 'right')
    d.box(25, 40, 220, 56, 'green', 'cam_pipeline stage 3', ['luma Y = (R + 2G + B) / 4', 'with x, y of every pixel'])
    d.box(25, 120, 220, 86, 'green', 'face_capture', ['waits for a frame start after cap_req', 'columns 32..287, 4×4 blocks',
                                                       'pixel = Σ4 rows (Σ4 px / 8), 9 bit', 'read-modify-write on port A'])
    d.box(25, 230, 220, 70, 'purple', 'face_ram  4096 × 9', ['0..3839  64×60 image', '3840..3980  points, box, flags',
                                                              '3984..  detector hits'], tsize=9)
    d.box(290, 40, 170, 70, 'pink', 'face_engine', ['ROM header, capture', 'handshake, sequencing,', 'box smoothing, results'])
    d.box(290, 130, 170, 80, 'red', 'lbp_detector', ['6 window sizes 24–54 px', '18 cascade stages', 'MB-LBP features, 256-bit LUTs',
                                                     'grouping + divider'])
    d.box(480, 130, 180, 80, 'red', 'ert_landmarks', ['67 trees, depth 3', '2 pixels compared per node',
                                                      '3 PCA coefficients per leaf', '68 points, 18×18 multiplier'])
    d.box(480, 40, 180, 70, 'purple', 'face_rom  4096 × 18', ['4 BSRAM', 'LBP cascade (18 stages)', 'dlib trees, features, shape'])
    d.box(705, 130, 170, 80, 'teal', 'face_overlay', ['result mirror (LUT RAM)', 'per-line point list (16)', '3×3 dots, 2-px box'])
    d.box(705, 40, 170, 70, 'teal', 'lcd_out', ['draws over the picture,', 'dims the side strips'])
    d.arrow([(135, 96), (135, 120)])
    d.arrow([(135, 206), (135, 230)], 'port A', (141, 222), lanchor='start')
    d.arrow([(290, 100), (265, 100), (265, 150), (245, 150)], 'cap_req / cap_ack', (293, 124), lanchor='start', head='both', lsize=7)
    d.arrow([(245, 265), (375, 265), (375, 210)], 'port B', (310, 260), head='both')
    d.arrow([(375, 110), (375, 130)], head='both')
    d.arrow([(460, 170), (480, 170)], 'box', (470, 165))
    d.arrow([(570, 110), (570, 130)], 'model', (576, 123), lanchor='start')
    d.arrow([(460, 75), (480, 75)], head='both')
    d.arrow([(660, 190), (705, 190)], 'result writes', (683, 184))
    d.arrow([(790, 130), (790, 110)])
    d.text(475, 290, 'loop: capture (≈1 frame) → detect (≈46 ms)', 8, color=MUTED, italic=True)
    d.text(475, 302, '→ landmarks → write results', 8, color=MUTED, italic=True)
    d.save('face_arch.svg')

# ======================================================================= memory maps
def memmap(name, title, rows, width=560):
    h = 40 + sum(r[2] for r in rows) + 10
    d = D(width + 300, h)
    d.text(10, 22, title, 9, 'start', 'bold', INK)
    y = 32
    for a, label, hh, col, note in rows:
        d.box(140, y, width - 200, hh, col, label, [], tsize=8.5)
        d.text(130, y + 9, a, 7.5, 'end', color=MUTED, font=MFONT)
        d.text(width - 50, y + hh / 2 + 3, note, 7.5, 'start', color=MUTED, font=CFONT)
        y += hh
    d.save(name)

def maps():
    memmap('face_ram_map.svg', 'face_ram  (4096 × 9 bit)', [
        ('0', '64×60 detector image', 90, 'green', 'written by face_capture, read by the detector and the trees'),
        ('3840', '68 landmarks  x0, y0, x1, y1 …', 34, 'teal', 'camera-crop pixels: x 0..511, y 0..479'),
        ('3976', 'face box  x0, y0, x1, y1', 18, 'yellow', 'mirrored to face_overlay'),
        ('3980', 'flags', 16, 'yellow', 'bit 0 face valid, bit 1 points valid'),
        ('3984', 'detector hits  (x, y, size) × 32', 30, 'pink', 'grouping input'),
        ('4080', 'unused', 16, 'grey', '')], width=560)
    memmap('face_rom_map.svg', 'face_rom  (4096 × 18 bit)', [
        ('0', 'header: bases, counts, constants', 18, 'grey', 'read once by face_engine'),
        ('16', 'scale table (6 window sizes)', 16, 'grey', '{m, x max, y max}'),
        ('32', 'old camera table (not used here)', 28, 'white', 'from the 4K face lab; ov2640_config sets up the camera'),
        ('265', 'LBP stage table (18)', 16, 'red', '{n weak, threshold}'),
        ('283', 'LBP weak classifiers (119 × 16 words)', 70, 'red', '256-bit LUT + 32-bit header each'),
        ('2187', 'ERT trees (67 × 19 words)', 50, 'pink', 'splits, thresholds, 8 leaves of 3 coefficients'),
        ('3460', 'ERT feature positions', 22, 'purple', 'Q8 position inside the face rectangle'),
        ('3820', 'mean shape + 3 × 68 basis', 26, 'purple', 'shape = mean + Σ αk · basis k'),
        ('4092', 'unused', 14, 'grey', ''),
    ], width=560)

# ======================================================================= SCCB FSM
def sccb_fsm():
    d = D(900, 250)
    pos = {'PWRUP': (60, 60), 'FETCH': (200, 60), 'DECODE': (340, 60), 'WAIT': (340, 170), 'START': (480, 60),
           'BITS': (620, 60), 'STOP': (760, 60), 'GAP': (760, 170), 'DONE': (480, 170)}
    cols = {'PWRUP': 'grey', 'FETCH': 'grey', 'DECODE': 'blue', 'WAIT': 'grey', 'START': 'yellow', 'BITS': 'yellow',
            'STOP': 'yellow', 'GAP': 'orange', 'DONE': 'green'}
    notes = {'PWRUP': '50 ms', 'FETCH': 'ROM read', 'DECODE': 'cmd 0/1/2', 'WAIT': '10 ms', 'START': 'SDA ↓ while SCL high',
             'BITS': '27 bits, ACK sampled', 'STOP': 'SDA ↑ while SCL high', 'GAP': '100 µs, retry?', 'DONE': 'idle'}
    for k, (x, y) in pos.items():
        d.box(x - 55, y - 22, 110, 44, cols[k], 'S_' + k, [notes[k]], tsize=9, lsize=7)
    A = d.arrow
    A([(115, 60), (145, 60)]); A([(255, 60), (285, 60)]); A([(395, 60), (425, 60)], 'write', (410, 54))
    A([(535, 60), (565, 60)]); A([(675, 60), (705, 60)]); A([(760, 82), (760, 148)])
    A([(340, 82), (340, 148)], 'wait', (346, 120), lanchor='start'); A([(340, 82), (480, 148)], 'end', (420, 120))
    A([(285, 170), (200, 170), (200, 82)], 'next entry', (240, 165))
    A([(705, 170), (650, 170), (650, 215), (200, 215), (200, 82)], 'next entry', (430, 210))
    A([(760, 192), (760, 235), (120, 235), (120, 100), (285, 100), (300, 82)],
      'NACK and fewer than 2 retries: same entry again (error count +1 after the third try)', (450, 230), dashed=True)
    d.save('sccb_fsm.svg')

# ======================================================================= LBP feature
def lbp():
    d = D(900, 220)
    x0, y0, c = 60, 35, 52
    order = {(0, 0): 7, (1, 0): 6, (2, 0): 5, (2, 1): 4, (2, 2): 3, (1, 2): 2, (0, 2): 1, (0, 1): 0}
    for j in range(3):
        for i in range(3):
            col = 'yellow' if (i, j) == (1, 1) else 'blue'
            t = 'centre' if (i, j) == (1, 1) else f'bit {order[(i, j)]}'
            d.box(x0 + i * c, y0 + j * c, c, c, col, t, ['Σ block'], tsize=8.5, lsize=7, r=0)
    d.text(x0 + 1.5 * c, y0 + 3 * c + 18, 'one feature: 3 × 3 blocks of w × h pixels', 8, color=MUTED, italic=True)
    d.box(300, 40, 240, 120, 'white', 'per weak classifier', ['1. scale the rectangle: v·m/4 (m = 4..9)', '2. sum the 9 blocks from the 64×60 image',
           '   (one pixel per clock, centre first)', '3. code bit = (block ≥ centre)', '4. LUT[code] (256 bits) picks leaf 0 or 1',
           '5. stage sum += leaf;  reject if < threshold'], tsize=9, lsize=7.5, align='left')
    d.box(570, 40, 310, 120, 'white', 'scan', ['window sizes 24, 30, 36, 42, 48, 54 px (6·m)', 'steps of 2 px in x and y',
           'early rejection: most windows end in stage 1–3', 'accepted windows (≤ 32) stored in face_ram',
           'best window + neighbours averaged → face box', 'at least 2 hits required'], tsize=9, lsize=7.5, align='left')
    d.save('lbp.svg')

# ======================================================================= build flow
def buildflow():
    d = D(900, 220)
    d.box(15, 80, 140, 60, 'grey', 'src/*.v', ['RTL (no vendor IP)', 'imglab.cst, .sdc'])
    d.box(15, 160, 140, 46, 'grey', 'tools/*.py', ['generate ROMs, OSD'])
    d.region(180, 10, 520, 95, 'green', 'open-source flow  (open_toolchain/build.sh)')
    d.box(195, 40, 150, 52, 'green', 'Yosys', ['synth_gowin'])
    d.box(370, 40, 150, 52, 'green', 'nextpnr-himbaechel', ['GW2A-18C, place + route'])
    d.box(545, 40, 140, 52, 'green', 'gowin_pack', ['Apicula, dual-purpose', 'pins as GPIO'])
    d.region(180, 120, 520, 90, 'blue', 'vendor flow')
    d.box(195, 148, 325, 52, 'blue', 'Gowin IDE  (imglab.gprj)', ['GowinSynthesis + place & route', 'impl/project_process_config.json: SSPI as IO'])
    d.box(735, 70, 150, 60, 'pink', 'imglab_primer20k.fs', ['bitstreams/'])
    d.box(735, 150, 150, 50, 'orange', 'openFPGALoader', ['-b tangprimer20k [-f]'])
    d.arrow([(155, 110), (195, 66)]); d.arrow([(345, 66), (370, 66)]); d.arrow([(520, 66), (545, 66)])
    d.arrow([(685, 66), (735, 90)]); d.arrow([(155, 120), (195, 174)]); d.arrow([(520, 174), (735, 110)])
    d.arrow([(810, 130), (810, 150)]); d.arrow([(155, 183), (175, 183), (175, 110)], head=None)
    d.save('buildflow.svg')

# ======================================================================= BSRAM budget
def bsram():
    d = D(900, 150)
    use = [('frame buffer  19200 × 36', 38, 'blue'), ('face model ROM', 4, 'pink'), ('face RAM', 2, 'purple'),
           ('luma line buffer', 1, 'green'), ('FB top-row buffer', 1, 'yellow')]
    x, y, c = 20, 30, 18.5
    i = 0
    for name, n, col in use:
        fill, stroke, _ = PAL[col]
        for k in range(n):
            d.rect(x + i * c, y, c - 3, 34, fill, stroke, 1, 2)
            i += 1
    d.text(20, 20, 'Block RAMs of the GW2A-18: 46 × 18 Kbit, all in use', 9, 'start', 'bold')
    xx = 20
    for name, n, col in use:
        fill, stroke, _ = PAL[col]
        d.rect(xx, 90, 12, 12, fill, stroke, 1, 2)
        d.text(xx + 17, 100, f'{name}: {n}', 8, 'start', color=INK, font=CFONT)
        xx += 175
    d.text(20, 130, 'kept out of block RAM: font ROM and camera register table (logic), overlay result mirror (distributed RAM)',
           8, 'start', color=MUTED, italic=True)
    d.save('bsram.svg')

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for f in (system, clocks, domains, pipeline, framebuffer, layout, face_arch, maps, sccb_fsm, lbp, buildflow, bsram):
        f()
    print('diagrams written to', os.path.abspath(OUT))
