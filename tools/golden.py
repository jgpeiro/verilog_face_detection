"""Bit-exact integer reference of the FPGA face engine. Reads the same ROM
words as the hardware, so it also checks the ROM packing."""
import numpy as np

IW, IH = 64, 60
MAX_HITS = 32

def sx(v, bits):                      # sign-extend
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v

def luma565(p):
    """RGB565 camera pixels -> luma, as cam_pipeline does: (R + 2G + B) / 4 of
    the 8-bit expanded channels."""
    p = p.astype(np.int64)
    r = ((p >> 11) & 31); g = ((p >> 5) & 63); b = p & 31
    r8 = (r << 3) | (r >> 2); g8 = (g << 2) | (g >> 4); b8 = (b << 3) | (b >> 2)
    return (r8 + 2 * g8 + b8) >> 2

def downscale320(luma):
    """Tang Primer 20K: 240x320 luma -> 60x64 9-bit detector image (face_capture.v):
    central 256 columns, 4x4 blocks, sum over 4 rows of (4-pixel sum >> 3)."""
    crop = luma[:, 32:288].astype(np.int64)                    # 240 x 256
    hs = crop.reshape(240, 64, 4).sum(2) >> 3
    return hs.reshape(60, 4, 64).sum(1)

def downscale(gray):
    """gray: 480x640 uint8 camera frame -> 60x64 9-bit image (as the RTL)."""
    crop = gray[:, 64:576].astype(np.int64)                    # 480 x 512
    hs = crop.reshape(480, 64, 8).sum(2) >> 5                  # per 8-px group
    return hs.reshape(60, 8, 64).sum(1)                        # sum of 8 rows

class Engine:
    def __init__(s, rom):
        s.r = [int(w) for w in rom]
        h = s.r
        s.stage_base, s.n_stages, s.weak_base = h[1], h[2], h[3]
        s.tree_base, s.n_trees, s.feat_base, s.shape_base = h[4], h[5], h[6], h[7]
        s.ks, s.kx, s.ky, s.min_hits, s.n_scales = h[8], sx(h[9], 9), sx(h[10], 9), h[11], h[12]
        s.scales = [((w >> 14) & 0xF, (w >> 7) & 0x7F, w & 0x7F) for w in h[16:16 + s.n_scales]]

    # ------------------------------------------------------------ detector
    def lbp_feature(s, img, wx, wy, m, fx, fy, fw, fh):
        fx = (fx*m + 2) >> 2; fy = (fy*m + 2) >> 2
        fw = max(1, (fw*m + 2) >> 2); fh = max(1, (fh*m + 2) >> 2)
        b = [[int(img[wy+fy+j*fh : wy+fy+(j+1)*fh, wx+fx+i*fw : wx+fx+(i+1)*fw].sum()) for i in range(3)] for j in range(3)]
        c = b[1][1]
        order = [(0,0,128),(1,0,64),(2,0,32),(2,1,16),(2,2,8),(1,2,4),(0,2,2),(0,1,1)]
        return sum(bit for i, j, bit in order if b[j][i] >= c), 9*fw*fh

    def eval_window(s, img, wx, wy, m, stats):
        wa = s.weak_base; score = 0
        for st in range(s.n_stages):
            sw = s.r[s.stage_base + st]
            nweak, thr = sw >> 13, sx(sw, 13)
            acc = 0
            for _ in range(nweak):
                ws = s.r[wa:wa + 16]
                hdr = 0
                for j in range(16): hdr |= ((ws[j] >> 16) & 3) << (2 * j)
                fh, fw, fy, fx = hdr & 15, (hdr >> 4) & 15, (hdr >> 8) & 31, (hdr >> 13) & 31
                l0, l1 = sx(hdr >> 18, 7), sx(hdr >> 25, 7)
                code, cyc = s.lbp_feature(img, wx, wy, m, fx, fy, fw, fh)
                stats['cycles'] += cyc
                acc += l0 if (ws[code >> 4] >> (code & 15)) & 1 else l1
                wa += 16
            if acc < thr:
                return None
            score = acc - thr
        return score

    def detect(s, img):
        stats = dict(cycles=0, windows=0)
        hits = []; best = None
        for si, (m, xmax, ymax) in enumerate(s.scales):
            for wy in range(0, ymax + 1, 2):
                for wx in range(0, xmax + 1, 2):
                    stats['windows'] += 1
                    sc = s.eval_window(img, wx, wy, m, stats)
                    if sc is None: continue
                    if len(hits) < MAX_HITS:
                        hits.append((wx, wy, si))
                        if best is None or sc > best[0]: best = (sc, wx, wy, si)
        s.stats = stats; s.hits = hits; s.best = best
        if best is None: return None
        _, bx, by, bsi = best
        bws = 6 * s.scales[bsi][0]
        n = sx_ = sy_ = ss_ = 0
        for wx, wy, si in hits:
            ws = 6 * s.scales[si][0]
            if abs((2*wx + ws) - (2*bx + bws)) < bws and abs((2*wy + ws) - (2*by + bws)) < bws:
                n += 1; sx_ += wx; sy_ += wy; ss_ += ws
        if n < s.min_hits: return None
        return (sx_ * 16 // n, sy_ * 16 // n, ss_ * 16 // n)      # Q4 box

    # ------------------------------------------------------------ landmarks
    def rect(s, box4):
        bx, by, bs = box4
        S = (bs * s.ks) >> 8
        l = bx + (bs >> 1) + ((bs * s.kx) >> 8) - (S >> 1)
        t = by + (bs >> 1) + ((bs * s.ky) >> 8) - (S >> 1)
        return l, t, S

    def pixel(s, img, f, l, t, S):
        w = s.r[s.feat_base + f]
        px = l + (((w >> 9) * S) >> 8); py = t + (((w & 0x1FF) * S) >> 8)
        xi = (px + 8) >> 4; yi = (py + 8) >> 4
        return int(img[yi, xi]) if 0 <= xi < IW and 0 <= yi < IH else 0

    def landmarks(s, img, box4):
        l, t, S = s.rect(box4)
        alpha = [0, 0, 0]
        for ti in range(s.n_trees):
            base = s.tree_base + 19 * ti
            i = 0
            while i < 7:
                w = s.r[base + i]
                v1 = s.pixel(img, w >> 9, l, t, S); v2 = s.pixel(img, w & 0x1FF, l, t, S)
                tw = s.r[base + 7 + (i >> 1)]
                thr = sx(tw >> 9, 9) if (i & 1) == 0 else sx(tw, 9)
                i = 2*i + 1 if v1 - v2 > thr else 2*i + 2
            lw = s.r[base + 11 + (i - 7)]
            alpha = [alpha[0] + sx(lw >> 12, 6), alpha[1] + sx(lw >> 6, 6), alpha[2] + sx(lw, 6)]
        pts = []
        for p in range(68):
            mw = s.r[s.shape_base + p]
            nx, ny = mw >> 9, mw & 0x1FF
            ax = ay = 0
            for k in range(3):
                bw = s.r[s.shape_base + 68 * (k + 1) + p]
                ax += alpha[k] * sx(bw >> 9, 9); ay += alpha[k] * sx(bw, 9)
            nx += ax >> 10; ny += ay >> 10
            X4 = l + ((nx * S) >> 8); Y4 = t + ((ny * S) >> 8)
            pts.append((min(511, max(0, (X4 + 1) >> 1)), min(479, max(0, (Y4 + 1) >> 1))))
        return alpha, pts
