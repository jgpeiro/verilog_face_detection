"""Turns a window of an RTL simulation trace (VCD) into a WaveDrom diagram.

Signals are sampled once per clock cycle, just before the next rising edge of
the chosen clock, so each column shows the value a register holds during that
cycle. Buses become labelled data segments; colours cycle through WaveDrom's
palette (or follow a fixed value -> colour map)."""
import json, re

class VCD:
    def __init__(self, path):
        self.sig = {}            # full name -> (id, width)
        self.ch = {}             # id -> [(time, value)]
        scope = []
        t = 0
        for line in open(path):
            tok = line.split()
            if not tok: continue
            if tok[0] == '$scope': scope.append(tok[2])
            elif tok[0] == '$upscope': scope.pop()
            elif tok[0] == '$var':
                w, code, name = int(tok[2]), tok[3], tok[4]
                full = '.'.join(scope + [name])
                self.sig.setdefault(full, (code, w))
                self.ch.setdefault(code, [])
            elif tok[0][0] == '#': t = int(tok[0][1:])
            elif tok[0][0] in 'bBrR':
                self.ch.setdefault(tok[1], []).append((t, tok[0][1:]))
            elif tok[0][0] in '01xzXZ' and len(tok) == 1:
                self.ch.setdefault(tok[0][1:], []).append((t, tok[0][0]))

    def find(self, name):
        if name in self.sig: return name
        hits = [k for k in self.sig if k.endswith('.' + name) or k == name]
        if not hits: raise KeyError(name)
        return min(hits, key=len)

    def value(self, name, t):
        code, w = self.sig[self.find(name)]
        v = None
        for tt, vv in self.ch[code]:
            if tt > t: break
            v = vv
        return v

    def rising(self, clk, t0, t1):
        code, _ = self.sig[self.find(clk)]
        out, prev = [], None
        for tt, vv in self.ch[code]:
            if prev == '0' and vv == '1' and t0 <= tt <= t1: out.append(tt)
            prev = vv
        return out

def as_int(v):
    if v is None or re.search('[xXzZ]', v): return None
    return int(v, 2)

def build(vcd, clk, t0, t1, lanes, title=None, hscale=1, head=None, edges=None, foot=None, config=None,
          samples=None, every=1):
    """lanes: list of dicts {name, sig, kind:'clk'|'bit'|'bus', fmt: callable, color: callable}
       or lists [group label, lane, lane...] or {} for a spacer."""
    if samples is None:
        edges_t = vcd.rising(clk, t0, t1)
        samples = [edges_t[i + 1] - 1 for i in range(len(edges_t) - 1)]   # just before the next edge
        samples = samples[::every]
    def lane(sp):
        if not sp: return {}
        if isinstance(sp, list):
            return [sp[0]] + [lane(x) for x in sp[1:]]
        kind = sp.get('kind', 'bit')
        if kind == 'clk':
            return {'name': sp['name'], 'wave': 'p' + '.' * (len(samples) - 1)}
        if kind == 'derived':                                 # sp['fn'](vcd, t) -> label or None
            wave, data, prev, ci = '', [], object(), 0
            for t in samples:
                lab = sp['fn'](vcd, t)
                if lab == prev: wave += '.'; continue
                prev = lab
                if lab is None: wave += 'x' if not sp.get('none_z') else 'z'
                elif lab in ('0', '1') and sp.get('bits'): wave += lab
                else:
                    wave += sp['color'](lab) if 'color' in sp else '345679'[ci % 6]; ci += 1
                    data.append(lab)
            d = {'name': sp['name'], 'wave': wave}
            if data: d['data'] = data
            return d
        if kind == 'const':
            return {'name': sp['name'], 'wave': sp['wave'], 'data': sp.get('data', [])}
        wave, data, prev = '', [], object()
        ci = 0
        for t in samples:
            raw = vcd.value(sp['sig'], t)
            if kind == 'bit':
                c = 'x' if raw is None or raw in 'xXzZ' else raw[-1]
                wave += '.' if c == prev else c
                prev = c
            else:
                v = as_int(raw)
                key = ('x' if v is None else v)
                if sp.get('hide') and v is not None and sp['hide'](v):
                    key = ('hide',)
                if key == prev: wave += '.'; continue
                prev = key
                if key == 'x': wave += 'x'
                elif key == ('hide',): wave += 'z' if sp.get('hide_z') else 'x'
                else:
                    col = sp['color'](v) if 'color' in sp else '345679'[ci % 6]
                    ci += 1
                    wave += col
                    data.append(sp.get('fmt', lambda v: f'{v:X}')(v))
        d = {'name': sp['name'], 'wave': wave}
        if data: d['data'] = data
        return d
    out = {'signal': [lane(s) for s in lanes], 'config': {'hscale': hscale}}
    if config: out['config'].update(config)
    if head is not None: out['head'] = head
    if foot is not None: out['foot'] = foot
    if edges: out['edge'] = edges
    return out, samples

def save(obj, path):
    open(path, 'w').write(json.dumps(obj, indent=1))
