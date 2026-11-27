#!/usr/bin/env python3
"""Builds the document's WaveDrom diagrams (doc/img/wave_*.svg, reg_*.svg).

Timing diagrams are windows of RTL simulation traces, sampled once per clock
(run doc/src/waves/run_sims.sh <dir> first). Diagrams on a millisecond time
scale (LCD line/frame, button press, face loop) are drawn from the RTL
parameters and the simulation's event log. Register diagrams use WaveDrom's
bitfield ("reg") format.
    python3 doc/src/make_waves.py <trace dir>
needs node with the wavedrom package (NODE_PATH pointing at its node_modules)."""
import json, os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vcd2wave import VCD, build, as_int

HERE = os.path.dirname(os.path.abspath(__file__))
IMG = os.path.join(HERE, '..', 'img')
JSON = os.path.join(HERE, 'waves', 'json')
W = sys.argv[1] if len(sys.argv) > 1 else '/tmp/imglab_waves'

def render(name, obj):
    os.makedirs(JSON, exist_ok=True)
    jp = os.path.join(JSON, name + '.json')
    open(jp, 'w').write(json.dumps(obj, indent=1))
    subprocess.run(['node', os.path.join(HERE, 'render_wave.js'), jp, os.path.join(IMG, name + '.svg')], check=True)

hx = lambda n: (lambda v: f'{v:0{n}X}')
dec = lambda v: str(v)
def first(v, sig, val, t0=0, t1=10**18):
    code, _ = v.sig[v.find(sig)]
    for t, x in v.ch[code]:
        if t0 <= t <= t1 and as_int(x) == val: return t
    raise ValueError((sig, val))
def period(v, clk):
    e = v.rising(clk, 0, 10**18); return e[2] - e[1]

# ============================================================= image lab (sys.vcd)
def sys_waves():
    v = VCD(os.path.join(W, 'sys.vcd'))
    P = period(v, 'tb.pclk')
    code, _ = v.sig[v.find('tb.href')]
    rises = [t for (t, x), (tp, xp) in zip(v.ch[code][1:], v.ch[code]) if x == '1' and xp == '0']
    t3 = rises[1]                                       # camera line 3 (odd)
    # ---- DVP bytes -> pixels
    obj, _ = build(v, 'tb.pclk', t3 - 3 * P, t3 + 17 * P, [
        {'name': 'PCLK', 'kind': 'clk'},
        {'name': 'HREF', 'sig': 'tb.href'},
        {'name': 'D[7:0]', 'sig': 'tb.pixdata', 'kind': 'bus', 'fmt': hx(2)},
        {},
        ['stage 0', {'name': 'x0 (byte)', 'sig': 'u_proc.x0', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'}],
        ['stage 1', {'name': 'v1', 'sig': 'u_proc.v1'},
                    {'name': 'p1 (RGB565)', 'sig': 'u_proc.p1', 'kind': 'bus', 'fmt': hx(4)}],
        ['stage 3', {'name': 'v3', 'sig': 'u_proc.v3'},
                    {'name': 'x3 (pixel)', 'sig': 'u_proc.x3', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
                    {'name': 'l3 (luma)', 'sig': 'u_proc.l3', 'kind': 'bus', 'fmt': dec}],
    ], config={'hscale': 1})
    render('wave_dvp', obj)
    # ---- valid flow through the pipeline
    tv = first(v, 'u_proc.v3', 1, t3)
    obj, _ = build(v, 'tb.pclk', tv - 2 * P, tv + 20 * P, [
        {'name': 'PCLK', 'kind': 'clk'},
        {'name': 'v3', 'sig': 'u_proc.v3'},
        {'name': 'v4', 'sig': 'u_proc.v4'},
        {'name': 'v5', 'sig': 'u_proc.v5'},
        {'name': 'v6', 'sig': 'u_proc.v6'},
        {'name': 'x6 (window)', 'sig': 'u_proc.x6', 'kind': 'bus', 'fmt': dec},
        {'name': 'v7', 'sig': 'u_proc.v7'},
        {},
        {'name': 'o_de', 'sig': 'u_proc.o_de'},
        {'name': 'o_x', 'sig': 'u_proc.o_x', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'o_rgb', 'sig': 'u_proc.o_rgb', 'kind': 'bus', 'fmt': hx(6)},
    ])
    render('wave_pipe', obj)
    # ---- frame buffer: odd row, block words
    tw = first(v, 'u_fb.w_x', 8, t3)
    obj, _ = build(v, 'tb.pclk', tw - 2 * P, tw + 16 * P, [
        {'name': 'PCLK', 'kind': 'clk'},
        {'name': 'w_de', 'sig': 'u_fb.w_de'},
        {'name': 'w_x', 'sig': 'u_fb.w_x', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'w_rgb', 'sig': 'u_fb.w_rgb', 'kind': 'bus', 'fmt': hx(6)},
        {},
        ['stage A', {'name': 'a_de', 'sig': 'u_fb.a_de'},
                    {'name': 'a_x', 'sig': 'u_fb.a_x', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
                    {'name': 'a_y6', 'sig': 'u_fb.a_y6', 'kind': 'bus', 'fmt': dec}],
        ['line buf', {'name': 'lbq', 'sig': 'u_fb.lbq', 'kind': 'bus', 'fmt': hx(8), 'color': lambda v: '6'}],
        ['stage B', {'name': 'fb_we', 'sig': 'u_fb.fb_we'},
                    {'name': 'fb_wa', 'sig': 'u_fb.fb_wa', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '8'},
                    {'name': 'fb_wd', 'sig': 'u_fb.fb_wd', 'kind': 'bus', 'fmt': hx(9), 'color': lambda v: '7'}],
    ])
    render('wave_fbwrite', obj)
    # ---- LCD: start of the picture on line 50
    L = period(v, 'tb.lclk')
    tl = first(v, 'u_lcd.hc', 44, 19_000_000_000)
    rgb = lambda vv, t: (lambda r, g, b: None if None in (r, g, b) else f'{r:02X}{g:02X}{b:02X}')(
        as_int(vv.value('u_lcd.o_r', t)), as_int(vv.value('u_lcd.o_g', t)), as_int(vv.value('u_lcd.o_b', t)))
    rv = lambda vv, t: f"{as_int(vv.value('u_fb.r_rgb', t)):06X}" if vv.value('u_fb.r_valid', t) == '1' else None
    obj, _ = build(v, 'tb.lclk', tl, tl + 11 * L, [
        {'name': 'clk_lcd', 'kind': 'clk'},
        {'name': 'hc', 'sig': 'u_lcd.hc', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        ['t0', {'name': 'fb_en', 'sig': 'u_lcd.fb_en'},
               {'name': 'fb_x', 'sig': 'u_lcd.fb_x', 'kind': 'bus', 'fmt': dec}],
        ['t2', {'name': 'r_valid', 'sig': 'u_fb.r_valid'},
               {'name': 'r_rgb', 'kind': 'derived', 'fn': rv, 'color': lambda v: '5'}],
        ['t3', {'name': 'img3', 'sig': 'u_lcd.img3'}],
        ['out', {'name': 'LCD_DE', 'sig': 'u_lcd.o_de'},
                {'name': 'LCD RGB', 'kind': 'derived', 'fn': rgb, 'color': lambda s: '7' if s != '3C4658' and s != '12161E' else '4'}],
    ], config={'hscale': 2})
    render('wave_lcdpix', obj)
    # ---- OSD text path on line 8 (title)
    to = first(v, 'u_lcd.hc', 43 + 334 - 3, 17_000_000_000)
    obj, _ = build(v, 'tb.lclk', to, to + 14 * L, [
        {'name': 'clk_lcd', 'kind': 'clk'},
        ['t0', {'name': 'x0', 'sig': 'u_lcd.x0', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'}],
        ['t1', {'name': 'hit1', 'sig': 'u_lcd.hit1'},
               {'name': 'idx1', 'sig': 'u_lcd.idx1', 'kind': 'bus', 'fmt': dec},
               {'name': 'gcol1', 'sig': 'u_lcd.gcol1', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'}],
        ['t2', {'name': 'code2', 'sig': 'u_lcd.code2', 'kind': 'bus',
                'fmt': lambda c: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ :-./+>"[c] if c < 43 else '?', 'color': lambda v: '5'}],
        ['t3', {'name': 'bits3', 'sig': 'u_lcd.bits3', 'kind': 'bus', 'fmt': lambda b: f'{b:08b}', 'color': lambda v: '6'},
               {'name': 'glyph_on', 'sig': 'u_lcd.glyph_on'}],
        ['out', {'name': 'LCD RGB', 'kind': 'derived', 'fn': rgb,
                 'color': lambda s: '3' if s == 'E8ECF2' else '4'}],
    ])
    render('wave_osd', obj)

# ============================================================= SCCB (sccb.vcd)
def sccb_wave():
    v = VCD(os.path.join(W, 'sccb.vcd'))
    names = {0: 'PWRUP', 1: 'FETCH', 2: 'DECODE', 3: 'WAIT', 4: 'START', 5: 'BITS', 6: 'STOP', 7: 'GAP', 8: 'DONE'}
    def field(vv, t):
        st = as_int(vv.value('dut.state', t)); b = as_int(vv.value('dut.bitn', t))
        if st == 4: return 'start'
        if st == 6: return 'stop'
        if st != 5 or b is None: return None
        if b in (8, 17, 26): return 'ack'
        return ['ID 60', 'reg FF', 'value 01'][0 if b < 8 else 1 if b < 17 else 2]
    cols = {'start': '9', 'stop': '9', 'ack': '7', 'ID 60': '3', 'reg FF': '5', 'value 01': '4'}
    q = v.rising('dut.qtick', 0, 10**18)
    smp = [q[i + 1] - 1 for i in range(len(q) - 1)][::2][:24]
    obj, _ = build(v, 'dut.qtick', 0, 0, [
        {'name': 'SCL', 'sig': 'tb.scl'},
        {'name': 'SDA', 'sig': 'tb.sda'},
        {},
        {'name': 'phase', 'kind': 'derived', 'fn': field, 'color': lambda s: cols[s]},
        {'name': 'FPGA drives 0', 'kind': 'derived', 'bits': True,
         'fn': lambda vv, t: '1' if vv.value('dut.sda_oe', t) == '1' and vv.value('dut.sda_o', t) == '0' else '0'},
        {'name': 'camera ACK', 'sig': 'tb.sda_low'},
        {'name': 'ack_bad', 'sig': 'dut.ack_bad'},
    ], samples=smp, config={'hscale': 1})
    obj['head'] = {'text': 'start of an SCCB write: start, device ID 0x60, acknowledge (one column per half SCL period, 10 µs)'}
    render('wave_sccb', obj)

# ============================================================= reset (reset.vcd)
def reset_wave():
    v = VCD(os.path.join(W, 'reset.vcd'))
    code, _ = v.sig[v.find('tb.I_clk')]
    edges = [t for t, x in v.ch[code] if 282_000 <= t <= 872_000]
    samples = [edges[i + 1] - 1 for i in range(len(edges) - 1)]
    obj, _ = build(v, 'tb.I_clk', 0, 0, [
        {'name': 'I_clk (27 MHz)', 'sig': 'tb.I_clk'},
        {'name': 'clk_lcd (9 MHz)', 'sig': 'tb.clk_lcd'},
        {'name': 'LOCK & S0', 'kind': 'derived', 'bits': True,
         'fn': lambda vv, t: '1' if vv.value('tb.pll_lock', t) == '1' and vv.value('tb.I_rst_n', t) == '1' else '0'},
        {'name': 'u_rst_sys.sr', 'sig': 'u_rst_sys.sr', 'kind': 'bus', 'fmt': lambda x: f'{x:04b}',
         'color': lambda x: '3' if x == 0 else '5' if x < 15 else '7'},
        {'name': 'sys_rst_n', 'sig': 'tb.sys_rst_n'},
        {'name': 'u_rst_lcd.sr', 'sig': 'u_rst_lcd.sr', 'kind': 'bus', 'fmt': lambda x: f'{x:04b}',
         'color': lambda x: '3' if x == 0 else '5' if x < 15 else '7'},
        {'name': 'lcd_rst_n', 'sig': 'tb.lcd_rst_n'},
    ], samples=samples, config={'hscale': 1})
    render('wave_reset', obj)

# ============================================================= face (face.vcd)
DET = {0: 'IDLE', 1: 'SCALE', 2: 'SCALE2', 3: 'WIN', 4: 'STAGE', 5: 'STAGE2', 6: 'HDR', 7: 'FEAT', 8: 'SUM',
       9: 'SUM0', 11: 'LUT', 12: 'LUT2', 13: 'STEND', 14: 'HIT', 15: 'NEXT', 16: 'GRP', 17: 'GRP2', 18: 'DIV',
       19: 'FIN', 20: 'WAIT'}
ERT = {0: 'IDLE', 1: 'R1', 2: 'R2', 3: 'R3', 4: 'R4', 5: 'TREE', 6: 'NODE', 7: 'SPL', 8: 'FEAT', 9: 'FX', 10: 'FY',
       11: 'PIX', 12: 'PIX2', 13: 'THR', 14: 'THR2', 15: 'LEAF', 16: 'PT', 17: 'PTM', 18: 'PTC', 19: 'PTB',
       20: 'PTA', 21: 'PTW', 22: 'WAIT', 23: 'MUL'}
def face_waves():
    v = VCD(os.path.join(W, 'face.vcd'))
    P = period(v, 'tb.pclk'); E = period(v, 'tb.eclk'); L = period(v, 'tb.lclk')
    # ---- downscaler read-modify-write (camera line 1, crop columns 32..)
    t = first(v, 'u_cap.ds_st', 1)
    obj, _ = build(v, 'tb.pclk', t - 12 * P, t + 6 * P, [
        {'name': 'PCLK', 'kind': 'clk'},
        {'name': 'l_v', 'sig': 'tb.l_v'},
        {'name': 'l_x', 'sig': 'tb.l_x', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'luma', 'sig': 'tb.l_y8', 'kind': 'bus', 'fmt': dec},
        {'name': 'hsum', 'sig': 'u_cap.hsum', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '6'},
        {},
        {'name': 'ds_st', 'sig': 'u_cap.ds_st', 'kind': 'bus', 'fmt': lambda s: ['idle', 'read', 'write', '?'][s],
         'color': lambda s: ['2', '5', '9', '2'][s]},
        {'name': 'ram_addr', 'sig': 'u_cap.ram_addr', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '8'},
        {'name': 'ram_q', 'sig': 'u_cap.ram_q', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '3'},
        {'name': 'ram_we', 'sig': 'u_cap.ram_we'},
        {'name': 'ram_din', 'sig': 'u_cap.ram_din', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '7'},
    ])
    render('wave_rmw', obj)
    # ---- detector: block sum over one 3x3 block
    t = first(v, 'u_det.state', 9)
    stc = lambda s: {'SUM0': '4', 'SUM': '5', 'LUT': '9', 'LUT2': '9', 'WAIT': '2', 'HDR': '3', 'FEAT': '6'}.get(DET.get(s, '?'), '3')
    obj, _ = build(v, 'tb.eclk', t - 2 * E, t + 21 * E, [
        {'name': 'clk_eng', 'kind': 'clk'},
        {'name': 'state', 'sig': 'u_det.state', 'kind': 'bus', 'fmt': lambda s: DET.get(s, str(s)), 'color': stc},
        {'name': 'blk', 'sig': 'u_det.blk', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'ram_addr', 'sig': 'u_det.ram_addr', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '8'},
        {'name': 'ram_q', 'sig': 'u_det.ram_q', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '3'},
        {'name': 'bacc', 'sig': 'u_det.bacc', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '7'},
    ], config={'hscale': 1})
    render('wave_detsum', obj)
    # ---- landmark trees: one node (two pixels, compare)
    t = first(v, 'u_ert.state', 6)
    ec = lambda s: {'NODE': '4', 'SPL': '4', 'FEAT': '5', 'FX': '5', 'FY': '5', 'PIX': '6', 'THR': '9', 'THR2': '9',
                    'MUL': '2', 'WAIT': '2', 'LEAF': '7', 'TREE': '3'}.get(ERT.get(s, '?'), '3')
    obj, _ = build(v, 'tb.eclk', t - 1 * E, t + 20 * E, [
        {'name': 'clk_eng', 'kind': 'clk'},
        {'name': 'state', 'sig': 'u_ert.state', 'kind': 'bus', 'fmt': lambda s: ERT.get(s, str(s)), 'color': ec},
        {'name': 'ni (node)', 'sig': 'u_ert.ni', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'rom_addr', 'sig': 'u_ert.rom_addr', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '8'},
        {'name': 'ram_addr', 'sig': 'u_ert.ram_addr', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '8'},
        {'name': 'v1 (pixel 1)', 'sig': 'u_ert.v1', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '3'},
        {'name': 'px', 'sig': 'u_ert.px', 'kind': 'bus', 'fmt': lambda p: str(p - 8192 if p >= 4096 else p),
         'color': lambda v: '7'},
    ], config={'hscale': 1})
    render('wave_ertnode', obj)
    # ---- overlay: scan at the start of an LCD line, then a dot
    t = first(v, 'u_face.line_start', 1)
    obj, _ = build(v, 'tb.lclk', t - 1 * L, t + 14 * L, [
        {'name': 'clk_lcd', 'kind': 'clk'},
        {'name': 'line_start', 'sig': 'u_face.line_start'},
        {'name': 'sidx', 'sig': 'u_face.sidx', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'rq', 'sig': 'u_face.rq', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '3'},
        {'name': 'tmpx', 'sig': 'u_face.tmpx', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '5'},
        {'name': 'bl_n', 'sig': 'u_face.bl_n', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '7'},
    ])
    obj['head'] = {'text': 'entries 0..4: box and flags (index 136..140), then x, y of each point'}
    render('wave_ovlscan', obj)
    td = first(v, 'u_face.dot_on', 1, t)
    obj, _ = build(v, 'tb.lclk', td - 4 * L, td + 6 * L, [
        {'name': 'clk_lcd', 'kind': 'clk'},
        {'name': 'x (t0)', 'sig': 'u_face.x', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '2'},
        {'name': 'pen', 'sig': 'u_face.pen', 'kind': 'bus', 'fmt': dec, 'color': lambda v: '5'},
        {'name': 'dot_on (t1)', 'sig': 'u_face.dot_on'},
        {'name': 'box_on (t1)', 'sig': 'u_face.box_on'},
    ])
    render('wave_ovldot', obj)
    # ---- the face loop, from the event log (ms scale)
    ev = []
    for line in open(os.path.join(W, 'face_sim.log')):
        m = re.match(r'EV\s+([\d.]+) ms req=(\d) ack=(\d) cst=(\d) eng=(\d+) face=(\d)', line)
        if m: ev.append((float(m.group(1)),) + tuple(int(x) for x in m.groups()[1:]))
    return ev

def face_loop(ev):
    """Capture handshake and engine phases as a schematic built from the logged events."""
    names = {3: 'F_CAP', 4: 'F_CAPW', 5: 'F_DET', 6: 'detect', 7: 'F_ERT', 8: 'landmarks', 9: 'results'}
    t_ack = next(e[0] for e in ev if e[2] == 1)
    t_det = next(e[0] for e in ev if e[4] == 6)
    t_ert = next(e[0] for e in ev if e[4] == 8)
    t_wr = next(e[0] for e in ev if e[4] == 9)
    t_req = next(e[0] for e in ev if e[1] == 1)
    ms = lambda a, b: f'{b - a:.1f} ms'
    lanes = [  # one column per step, '|' = long gap
        ('VSYNC (camera)', '0.10....10.....|....', None),
        ('cap_req (engine)', '01.......0.....|...1', None),
        ('face_capture', '23.4....5.2....|...3', ['idle', 'armed', 'capturing', 'done', 'idle', 'armed']),
        ('cap_ack', '0.......1.0....|....', None),
        ('engine', '2.........5....|79.2', ['wait for frame', 'detector', 'trees', 'results', 'wait']),
        ('face_valid', '0..............|..1.', None)]
    assert len({len(w) for _, w, _ in lanes}) == 1
    obj = {'signal': [dict(name=n, wave=w, **({'data': d} if d else {})) for n, w, d in lanes],
           'config': {'hscale': 1},
           'head': {'text': f'one detection pass (simulation: capture {ms(t_req, t_ack)}, detector {ms(t_det, t_ert)}, '
                            f'trees + results {ms(t_ert, t_wr)})'}}
    render('wave_faceloop', obj)

# ============================================================= drawn from RTL parameters
def manual():
    render('wave_lcdline', {'signal': [
        {'name': 'clk_lcd', 'wave': 'p.|..|..|..|..'},
        {'name': 'hc', 'wave': '2.|3.|4.|5.|2.', 'data': ['0', '41', '43', '523', '0']},
        {'name': 'LCD_HS', 'wave': '0.|1.|..|..|0.'},
        {'name': 'LCD_DE', 'wave': '0.|..|1.|0.|..'},
        {'name': 'LCD RGB', 'wave': 'x.|..|5.|x.|..', 'data': ['480 pixels']},
    ], 'head': {'text': 'one line: 525 clocks at 9 MHz = 58.3 µs (sync 41, back porch 2, active 480, front porch 2)'},
        'config': {'hscale': 1}})
    render('wave_lcdframe', {'signal': [
        {'name': 'line (vc)', 'wave': '2.|3.|4.|5.|2.', 'data': ['0', '10', '12', '284', '0']},
        {'name': 'LCD_VS', 'wave': '0.|1.|..|..|0.'},
        {'name': 'active lines', 'wave': '0.|..|1.|0.|..'},
    ], 'head': {'text': 'one frame: 286 lines = 16.7 ms, 59.9 Hz (sync 10, back porch 2, active 272, front porch 2)'},
        'config': {'hscale': 1}})
    short = [('key_n (S1)', '1.010..|..101..|..'), ('pressed', '0......|1......|0.'),
             ('short_press', '0......|.......|10')]
    hold = [('key_n (hold)', '1.0....|..|..1..|..'), ('pressed', '0......|1.|.....|0.'),
            ('long_press', '0......|.1|0....|..')]
    assert len({len(w) for _, w in short}) == 1 and len({len(w) for _, w in hold}) == 1
    render('wave_key', {'signal': [['short press'] + [{'name': n, 'wave': w} for n, w in short], {},
                                   ['hold'] + [{'name': n, 'wave': w} for n, w in hold]],
        'head': {'text': 'a level must be stable for 20 ms (gaps); held for 700 ms it gives long_press, and no short_press on release'},
        'config': {'hscale': 1}})

def regs():
    render('reg_fbword', {'reg': [
        {'name': 'V / 8', 'bits': 6, 'attr': 'signed', 'type': 2},
        {'name': 'U / 8', 'bits': 6, 'attr': 'signed', 'type': 2},
        {'name': 'Y bottom-right', 'bits': 6, 'type': 4},
        {'name': 'Y bottom-left', 'bits': 6, 'type': 4},
        {'name': 'Y top-right', 'bits': 6, 'type': 5},
        {'name': 'Y top-left', 'bits': 6, 'type': 5},
    ], 'config': {'bits': 36, 'lanes': 1, 'hspace': 860}})
    render('reg_rgb565', {'reg': [
        {'name': 'B[4:0]', 'bits': 5, 'type': 5}, {'name': 'G[2:0]', 'bits': 3, 'type': 4},
        {'name': 'G[5:3]', 'bits': 3, 'type': 4}, {'name': 'R[4:0]', 'bits': 5, 'type': 2},
    ], 'config': {'bits': 16, 'lanes': 1, 'hspace': 560}})
    render('reg_camrom', {'reg': [
        {'name': 'value', 'bits': 8, 'type': 4}, {'name': 'register', 'bits': 8, 'type': 5},
        {'name': 'cmd', 'bits': 2, 'type': 2, 'attr': ['0 write', '1 wait', '2 end']},
    ], 'config': {'bits': 18, 'lanes': 1, 'hspace': 560}})
    render('reg_lbphdr', {'reg': [
        {'name': 'fh', 'bits': 4, 'type': 4}, {'name': 'fw', 'bits': 4, 'type': 4},
        {'name': 'fy', 'bits': 5, 'type': 5}, {'name': 'fx', 'bits': 5, 'type': 5},
        {'name': 'leaf 0', 'bits': 7, 'type': 2, 'attr': '1/64'}, {'name': 'leaf 1', 'bits': 7, 'type': 2, 'attr': '1/64'},
    ], 'config': {'bits': 32, 'lanes': 1, 'hspace': 860}})
    render('reg_flags', {'reg': [
        {'name': 'face', 'bits': 1, 'type': 4}, {'name': 'points', 'bits': 1, 'type': 5},
        {'bits': 7, 'name': ''},
    ], 'config': {'bits': 9, 'lanes': 1, 'hspace': 420}})
    render('reg_colorcfg', {'reg': [
        {'name': 'byte swap', 'bits': 1, 'type': 4}, {'name': 'R/B swap', 'bits': 1, 'type': 5},
        {'name': 'FPGA AWB off', 'bits': 1, 'type': 2},
    ], 'config': {'bits': 3, 'lanes': 1, 'hspace': 420}})

if __name__ == '__main__':
    os.makedirs(IMG, exist_ok=True)
    manual(); regs()
    sys_waves(); sccb_wave(); reset_wave()
    if os.path.exists(os.path.join(W, 'face_sim.log')) and 'finish' in open(os.path.join(W, 'face_sim.log')).read():
        face_loop(face_waves())
    print('wave diagrams written to', os.path.abspath(IMG))
