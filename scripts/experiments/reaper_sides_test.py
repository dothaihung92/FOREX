"""BUY / SELL rieng, va vi the danh tren gia lat nguoc thoi gian (doi chung: khong duoc co lai)."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np, reaper_rules_test as R
Y = R.d.index.year.to_numpy(); LV0 = dict(R.LV)
def show(t, o):
    r = np.concatenate([x[0] for x in o.values()]); b = np.concatenate([x[1] for x in o.values()]); i = np.argsort(b, kind='stable'); r, b = r[i], b[i]
    e = np.cumsum(r); print(f"{t:<26}{R.st(r)} DD {(np.maximum.accumulate(np.maximum(e,0))-e).max():.0f} | "+' '.join(f"{y%100}:{r[Y[b]==y].sum():+.0f}" for y in range(2020, 2026)), flush=True)
for s, n in ((0, 'chi BUY'), (1, 'chi SELL')):
    R.LV = {k: tuple(a[v[1] == s] for a in v) for k, v in LV0.items()}; show(n, R.run(R.REL, .26, 1, 3., 0., 0., slip=.03))
# doi chung: xao tron thu tu ngay (giu nguyen hinh dang trong ngay, mat cau truc dinh/day nhieu ngay)
for seed in (1, 2, 3):
    rng = np.random.default_rng(seed); day = R.d.index.normalize(); g = np.split(np.arange(len(R.d)), np.flatnonzero(np.diff(day.values).astype(np.int64))+1)
    prev = R.C[0]; oo = []; 
    for j in rng.permutation(len(g)):
        ix = g[j]; f = prev/R.O[ix[0]]; oo.append(np.stack([x[ix]*f for x in (R.O, R.H, R.L, R.C)], 1)); prev = oo[-1][-1, 3]
    a = np.concatenate(oo); sv = (R.O, R.H, R.L, R.C, R.d); R.O, R.H, R.L, R.C = (a[:, k].copy() for k in range(4))
    R.d = R.d.copy(); R.d[['open', 'high', 'low', 'close']] = a; R.LV = {k: R.levels(v[0], v[1]) for k, v in R.S.items()}
    show(f'doi chung xao ngay {seed}', R.run(R.C/2040., .26, 1, 3., 0., 0., slip=.03)); R.O, R.H, R.L, R.C, R.d = sv
