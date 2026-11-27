"""Minimal reader + reference implementation of dlib's shape_predictor (.dat)."""
import struct, numpy as np

class R:
    def __init__(s, b): s.b = b; s.p = 0
    def int(s):
        h = s.b[s.p]; s.p += 1
        n = h & 0x0F; neg = h & 0x80
        v = int.from_bytes(s.b[s.p:s.p+n], 'little'); s.p += n
        return -v if neg else v
    def flt(s):
        m = s.int(); e = s.int()
        return float(m) * (2.0 ** e)
    def mat(s):
        nr = s.int(); nc = s.int()
        nr, nc = abs(nr), abs(nc)
        return np.array([s.flt() for _ in range(nr*nc)], dtype=np.float64).reshape(nr, nc) if nc != 1 else \
               np.array([s.flt() for _ in range(nr)], dtype=np.float64)

def load(path):
    r = R(open(path, 'rb').read())
    ver = r.int(); assert ver == 1, ver
    init = r.mat()
    forests = []
    for _ in range(r.int()):
        trees = []
        for _ in range(r.int()):
            splits = [(r.int(), r.int(), r.flt()) for _ in range(r.int())]
            leaves = [r.mat() for _ in range(r.int())]
            trees.append((splits, np.array(leaves)))
        forests.append(trees)
    anchors = [[r.int() for _ in range(r.int())] for _ in range(r.int())]
    deltas = [np.array([(r.flt(), r.flt()) for _ in range(r.int())]) for _ in range(r.int())]
    assert r.p == len(r.b), (r.p, len(r.b))
    return dict(init=init.reshape(-1, 2), forests=forests, anchors=[np.array(a) for a in anchors], deltas=deltas)

def sim_tform_2x2(ref, cur):
    """2x2 part of the least-squares similarity transform mapping ref -> cur."""
    a0 = ref - ref.mean(0); b0 = cur - cur.mean(0)
    den = (a0**2).sum()
    a = (a0[:,0]*b0[:,0] + a0[:,1]*b0[:,1]).sum() / den
    b = (a0[:,0]*b0[:,1] - a0[:,1]*b0[:,0]).sum() / den
    return np.array([[a, -b], [b, a]])

def predict(m, gray, rect, n_cascades=None, n_trees=None):
    """gray: 2-D uint8, rect: (left, top, right, bottom) like dlib.rectangle."""
    l, t, rr, bb = rect
    W, H = rr - l, bb - t            # dlib: width()-1 = right-left
    shape = m['init'].copy()
    for c, trees in enumerate(m['forests'][:n_cascades]):
        T = sim_tform_2x2(m['init'], shape)
        pts = (T @ m['deltas'][c].T).T + shape[m['anchors'][c]]
        px = l + pts[:, 0] * W; py = t + pts[:, 1] * H
        xi = np.round(px).astype(int); yi = np.round(py).astype(int)   # dlib point() rounds
        ok = (xi >= 0) & (yi >= 0) & (xi < gray.shape[1]) & (yi < gray.shape[0])
        fv = np.zeros(len(xi)); fv[ok] = gray[yi[ok], xi[ok]]
        for splits, leaves in trees[:n_trees]:
            i = 0
            while i < len(splits):
                i1, i2, th = splits[i]
                i = 2*i + 1 if fv[i1] - fv[i2] > th else 2*i + 2
            shape = shape + leaves[i - len(splits)].reshape(-1, 2)
    return np.stack([l + shape[:, 0] * W, t + shape[:, 1] * H], 1)
