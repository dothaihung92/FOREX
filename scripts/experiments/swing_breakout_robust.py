"""Kiem tra do ben cua pha dinh/day H1: BUY/SELL rieng, 5 seed, theo tung nam, kieu thoat."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np
from swing_breakout_engines_test import ENG, sides, sim, ONE, REL, yr, rec
for tl, (ts, td) in (('trail .9', (.8, .9)), ('trail 3', (3, 3)), ('trail 5', (5, 5)), ('khong trail', (1e9, 1))):
    for tag, sc, a in (('5 nam', REL, 0), ('tu 10/2024', ONE, rec)):
        R = []; Y = []; S = []; G = []
        for seed in range(5):
            for nm, (k, lb, off, sl, tp) in ENG.items():
                for s, (o, h, l, c, lv) in enumerate(sides(k, lb)):
                    r, b = sim(o, h, l, c, lv, off, sc, sl, tp, ts, td, .26, seed, 100); m = b >= a
                    R.append(r[m]); Y.append(yr[b[m]]); S.append(np.full(m.sum(), s)); G.append(np.full(m.sum(), seed))
        R, Y, S, G = map(np.concatenate, (R, Y, S, G))
        print(f"{tl:<12}{tag:<11} net/seed {[round(R[G==g].sum()) for g in range(5)]} | TB BUY {R[S==0].mean():+.2f} SELL {R[S==1].mean():+.2f} | net TB theo nam " + ' '.join(f"{y}:{R[Y==y].sum()/5:+.0f}" for y in np.unique(Y)))
