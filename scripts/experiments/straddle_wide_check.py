"""Kiem tra do ben cua straddle SL/trailing RONG (0.25/6/8 ATR): theo nam, buy/sell, vung lan can, chi phi."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np, inspect
import straddle_trail_test as T
src = inspect.getsource(T.run).replace('res.append((dr*(x-e)-COST, dr))', 'res.append((dr*(x-e)-COST, dr, i))').replace("return np.array([r[0] for r in res]) if res else np.zeros(1)", 'return res')
exec(src.replace('def run(', 'def runx('), T.__dict__)
full = lambda *cfg: T.runx(*cfg, 300, T.n-2)
H = (0, 24); r = full(0, .25, 6, 8, 8, H); p = np.array([x[0] for x in r]); dr = np.array([x[1] for x in r]); y = T.d.index.year.to_numpy()[[x[2] for x in r]]
print('goc', T.show(p), 't=%.2f' % (p.mean()/p.std()*len(p)**.5)); print('BUY ', T.show(p[dr == 1])); print('SELL', T.show(p[dr == -1]))
for k in sorted(set(y)): print(k, T.show(p[y == k]))
print('Lan can (dist, SL, trail):')
for ds in (0.1, 0.25, 0.5):
    for sl in (4, 6, 8):
        for tl in (6, 8, 10, 14):
            q = np.array([x[0] for x in full(0, ds, sl, tl, tl, H)]); m = len(q)//2
            print(ds, sl, tl, 'net %6.0f | nua dau %6.0f nua sau %6.0f | t=%.2f' % (q.sum(), q[:m].sum(), q[m:].sum(), q.mean()/q.std()*len(q)**.5))
for ex in (0.0, 0.1, 0.24, 0.5): print('chi phi %.2f: net %.0f' % (T.COST+ex, (p-ex).sum()))
rng = np.random.default_rng(1); b = np.array([rng.choice(p, len(p)).sum() for _ in range(4000)]); print('bootstrap P(lo)= %.1f%%' % (100*(b < 0).mean()))
print('ATR cuoi du lieu', T.atr[-1], 'gia', T.c[-1], 'ATR/gia %', 100*np.nanmean(T.atr/T.c))
print('lo 1 lenh te nhat', p.min(), 'TB lo', p[p < 0].mean(), 'TB lai', p[p > 0].mean())
