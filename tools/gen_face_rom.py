#!/usr/bin/env python3
"""Builds the face-engine ROM (18-bit words) from the open-source models:
  - OpenCV lbpcascade_frontalface.xml          (face detector, LBP cascade)
  - dlib shape_predictor_68_face_landmarks.dat (68-point regression trees)
plus the OV2640 init table. Writes src/face_rom*.v and models/rom*.npy.

  ./tools/fetch_models.sh                     (downloads both models into ./models)
  python3 tools/gen_face_rom.py --blocks 4   (default build, 4 BSRAMs)
  python3 tools/gen_face_rom.py --blocks 3   (fallback if the device runs out)

ROM map (all addresses in 18-bit words) - see README / face_engine.v:
  0..31   header (bases, counts, constants, per-scale table at 16..21)
  32..    camera init entries {cmd[1:0], reg[7:0], val[7:0]}
  LBP stage table : {nweak[4:0], thr[12:0] signed}  (thr, leaves in 1/64 units)
  LBP weak (16 words): bits[15:0] = 256-bit LUT, bits[17:16] = 32-bit header
                        header = {leaf1[6:0], leaf0[6:0], fx[4:0], fy[4:0], fw[3:0], fh[3:0]}
  ERT tree (19 words): 7x {f1[8:0], f2[8:0]}, 4x {thr_a[8:0], thr_b[8:0]},
                        8x leaf {c0[5:0], c1[5:0], c2[5:0]}
  ERT features        : {fx[8:0], fy[8:0]}  Q8 position in the face rectangle
  shape               : 68x mean {mx, my} Q8, then 3x68 basis {bx, by} signed
"""
import argparse, os, pickle, re, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lbp

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
MODELS = os.environ.get('FACELAB_MODELS', os.path.join(ROOT, 'models'))

N_STAGES   = 18      # first 18 of 20 cascade stages
MIN_HITS   = 2
DEPTH      = 3       # dlib trees truncated from depth 4 (sibling leaves averaged)
K          = 3       # PCA components per leaf
GAIN       = 1.5     # compensates for the trees that are left out
QBITS_LEAF = 6
SHAPE_SH   = 10
SCALES_M   = [4, 5, 6, 7, 8, 9]      # window = 6*m px  (24..54 px)
IW, IH     = 64, 60
KS, KX, KY = 0.8819, 0.0019, 0.0541  # detector box -> dlib rectangle (fitted)

def s9(v):  return int(v) & 0x1FF
def s6(v):  return int(v) & 0x3F
def s7(v):  return int(v) & 0x7F
def s13(v): return int(v) & 0x1FFF

def cam_table():
    src = open(os.path.join(HERE, 'data', 'ov2640_init_rom.v')).read()
    ent = re.findall(r"q <= \{2'd(\d), 8'h([0-9A-F]{2}), 8'h([0-9A-F]{2})\};", src)
    ent = [(int(c), int(a, 16), int(d, 16)) for c, a, d in ent][:-1]   # drop 'default'
    assert ent[-1][0] == 2
    return [(c << 16) | (a << 8) | d for c, a, d in ent]

def build(blocks):
    cas = lbp.load(os.path.join(MODELS, 'lbpcascade_frontalface.xml'))
    pkl = os.path.join(MODELS, 'sp68.pkl')
    if not os.path.exists(pkl):                      # parse dlib's .dat once (~10 s)
        import dlib_sp
        pickle.dump(dlib_sp.load(os.path.join(MODELS, 'shape_predictor_68_face_landmarks.dat')), open(pkl, 'wb'))
    sp = pickle.load(open(pkl, 'rb'))
    words = [0] * 32
    cam = cam_table()
    words += cam
    # ---------------- LBP cascade
    stage_base = len(words)
    stages = cas['stages'][:N_STAGES]
    for thr, weak in stages:
        tq = int(np.floor(thr * 64 + 0.5))
        words.append((len(weak) << 13) | s13(tq))
    weak_base = len(words)
    for thr, weak in stages:
        for fi, subset, l0, l1 in weak:
            fx, fy, fw, fh = cas['feats'][fi]
            q0, q1 = int(round(l0 * 64)), int(round(l1 * 64))
            assert -64 <= q0 < 64 and -64 <= q1 < 64
            hdr = (s7(q1) << 25) | (s7(q0) << 18) | (fx << 13) | (fy << 8) | (fw << 4) | fh
            bits = 0
            for j in range(8): bits |= subset[j] << (32 * j)
            for j in range(16):
                words.append((((hdr >> (2 * j)) & 3) << 16) | ((bits >> (16 * j)) & 0xFFFF))
    # per-scale scan limits
    scale_words = []
    for m in SCALES_M:
        sf = [((fx*m+2)>>2, (fy*m+2)>>2, max(1,(fw*m+2)>>2), max(1,(fh*m+2)>>2)) for fx, fy, fw, fh in cas['feats']]
        used = {fi for _, wk in stages for fi, *_ in wk}
        spanx = max([6*m] + [sf[i][0] + 3*sf[i][2] for i in used])
        spany = max([6*m] + [sf[i][1] + 3*sf[i][3] for i in used])
        scale_words.append((m << 14) | ((IW - spanx) << 7) | (IH - spany))
    # ---------------- ERT (dlib cascade 0)
    init = sp['init']; c0 = sp['forests'][0]
    fpos = sp['deltas'][0] + init[sp['anchors'][0]]
    budget = blocks * 1024
    nsp = 2**DEPTH - 1
    def ert_words(T):
        used = sorted({f for t in c0[:T] for (a, b, _) in t[0][:nsp] for f in (a, b)})
        return T * (nsp + (nsp + 1)//2 + 2**DEPTH) + len(used) + 68 * (1 + K), used
    T = 1
    while len(words) + ert_words(T + 1)[0] <= budget and T < 200: T += 1
    _, used = ert_words(T)
    fmap = {f: i for i, f in enumerate(used)}
    trees = c0[:T]
    L = np.array([t[1] for t in trees])
    L = (L[:, 0::2] + L[:, 1::2]) / 2                         # depth 4 -> 3
    X = L.reshape(-1, 136)
    _, _, Vt = np.linalg.svd(X, full_matrices=False); B = Vt[:K]
    C = X @ B.T
    sc = np.abs(C).max(0) / 31
    Cq = np.round(C / sc).astype(int).reshape(T, 8, K)
    tree_base = len(words)
    for ti, (splits, _) in enumerate(trees):
        for i in range(nsp):
            a, b, _ = splits[i]; words.append((fmap[a] << 9) | fmap[b])
        th = [int(np.clip(round(splits[i][2] * 2), -255, 255)) for i in range(nsp)] + [0]
        for j in range(0, nsp + 1, 2):
            words.append((s9(th[j]) << 9) | s9(th[j + 1]))
        for leaf in range(8):
            c = Cq[ti, leaf]; words.append((s6(c[0]) << 12) | (s6(c[1]) << 6) | s6(c[2]))
    feat_base = len(words)
    for f in used:
        fx, fy = np.round(fpos[f] * 256).astype(int)
        assert 0 <= fx < 512 and 0 <= fy < 512
        words.append((fx << 9) | fy)
    shape_base = len(words)
    for x, y in np.round(init * 256).astype(int): words.append((x << 9) | y)
    Bq = np.round(B * (sc * GAIN)[:, None] * 2**(8 + SHAPE_SH)).astype(int)    # K x 136
    assert np.abs(Bq).max() < 256, np.abs(Bq).max()
    for k in range(K):
        for i in range(68): words.append((s9(Bq[k, 2*i]) << 9) | s9(Bq[k, 2*i + 1]))
    assert len(words) <= budget, (len(words), budget)
    hdr = [32, stage_base, N_STAGES, weak_base, tree_base, T, feat_base, shape_base,
           int(round(KS * 256)), s9(round(KX * 256)), s9(round(KY * 256)), MIN_HITS,
           len(SCALES_M), 0, 0, 0] + scale_words
    words[:len(hdr)] = hdr
    info = dict(T=T, features=len(used), total=len(words), cam=len(cam),
                lbp=feat_base - stage_base if False else tree_base - stage_base)
    return words, info

def write_verilog(words, path, blocks, info):
    n = blocks * 1024
    lines = [f"            12'd{i}: q <= 18'h{w:05X};" for i, w in enumerate(words) if w]
    v = f"""// -----------------------------------------------------------------------------
// face_rom.v  -  GENERATED by tools/gen_face_rom.py ({blocks} block RAMs). Do not edit.
// Contents: OV2640 init table, OpenCV LBP face cascade ({N_STAGES} stages),
// dlib 68-point landmark trees ({info['T']} trees, depth {DEPTH}, {K}-component leaves).
// {info['total']} of {n} words used.
// Sources: opencv/data/lbpcascades/lbpcascade_frontalface.xml (OpenCV licence)
//          dlib-models shape_predictor_68_face_landmarks.dat (iBUG 300-W: non-commercial)
// -----------------------------------------------------------------------------
module face_rom (
    input             clk,
    input      [11:0] addr,
    output reg [17:0] q
);
    // synchronous ROM -> {blocks} x pROM 1024x18
    always @(posedge clk) begin
        case (addr)
{chr(10).join(lines)}
            default: q <= 18'h00000;
        endcase
    end
endmodule
"""
    open(path, 'w').write(v)

if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('--blocks', type=int, default=4)
    a = ap.parse_args()
    words, info = build(a.blocks)
    suffix = '' if a.blocks == 4 else f'_{a.blocks}blk'
    write_verilog(words, os.path.join(ROOT, 'src', f'face_rom{suffix}.v'), a.blocks, info)
    np.save(os.path.join(MODELS, f'rom{suffix}.npy'), np.array(words, dtype=np.int64))
    print(info)
