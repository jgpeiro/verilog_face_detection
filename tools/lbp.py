"""OpenCV LBP cascade: loader + reference (integral image) + hardware-style model."""
import numpy as np, xml.etree.ElementTree as ET

def load(path):
    r = ET.parse(path).getroot()[0]
    feats = [tuple(int(v) for v in f.find('rect').text.split()) for f in r.find('features')]
    stages = []
    for st in r.find('stages'):
        weak = []
        for w in st.find('weakClassifiers'):
            n = [int(v) for v in w.find('internalNodes').text.split()]
            lv = [float(v) for v in w.find('leafValues').text.split()]
            subset = [(v & 0xFFFFFFFF) for v in n[3:11]]
            weak.append((n[2], subset, lv[0], lv[1]))
        stages.append((float(st.find('stageThreshold').text), weak))
    return dict(w=int(r.find('width').text), h=int(r.find('height').text), feats=feats, stages=stages)

def lbp_code(blocksum):
    """blocksum(i,j) -> sum of block (i=col 0..2, j=row 0..2). OpenCV bit order."""
    c = blocksum(1, 1)
    order = [(0,0,128),(1,0,64),(2,0,32),(2,1,16),(2,2,8),(1,2,4),(0,2,2),(0,1,1)]
    return sum(b for (i, j, b) in order if blocksum(i, j) >= c)

def eval_window(cas, blocksum_for_feat, n_stages=None):
    """Returns (passed, stages_done, last_sum)."""
    s = 0.0
    for si, (thr, weak) in enumerate(cas['stages'][:n_stages]):
        s = 0.0
        for fi, subset, l0, l1 in weak:
            c = lbp_code(blocksum_for_feat(fi))
            s += l0 if (subset[c >> 5] >> (c & 31)) & 1 else l1
        if s < thr:
            return False, si, s
    return True, si + 1, s
