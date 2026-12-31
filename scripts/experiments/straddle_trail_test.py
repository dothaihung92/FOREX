"""Straddle breakout + trailing tren XAUUSD M5: dat BUY/SELL STOP moi nen, SL, trailing doi SL khi nen dong.
Bao thu: SL xet truoc; nen vua khop ma cham SL -> tinh thua. Khoang cach theo ATR(14 nen M5 hoac H1).
Chon thong so o NUA DAU, cham diem o NUA SAU. Chi phi = spread+commission+truot gia moi oz."""
import os, sys, itertools
import numpy as np, pandas as pd
COST = float(os.environ.get('COST', 0.26))
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time')
o, h, l, c = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); n = len(c); hr = d.index.hour.to_numpy()
pc = d.close.shift(); tr = pd.concat([d.high-d.low, (d.high-pc).abs(), (d.low-pc).abs()], axis=1).max(axis=1)
atr = tr.rolling(168).mean().to_numpy()      # ~14 gio
def chan(N): return (d.high.rolling(N).max().to_numpy(), d.low.rolling(N).min().to_numpy()) if N else (None, None)
CH = {N: chan(N) for N in (0, 24, 72, 288)}
def run(N, dist, sl, start, trail, hours, a, b):
    hi, lo = CH[N]; res = []; i = a
    while i < b:
        A = atr[i]
        if not A > 0 or not hours[0] <= hr[i] < hours[1]: i += 1; continue
        up = (hi[i] if N else c[i]) + dist*A; dn = (lo[i] if N else c[i]) - dist*A
        j = i+1; bu = h[j] >= up; sd = l[j] <= dn
        if not (bu or sd): i += 1; continue
        if bu and sd: dr = 1 if abs(o[j]-up) < abs(o[j]-dn) else -1
        else: dr = 1 if bu else -1
        e = max(up, o[j]) if dr == 1 else min(dn, o[j]); s = e - dr*sl*A; best = e
        while True:
            adv = l[j] if dr == 1 else h[j]
            if dr*(adv - s) <= 0:
                x = s if j == i+1 else (min(s, o[j]) if dr == 1 else max(s, o[j])); break
            fav = h[j] if dr == 1 else l[j]
            best = max(best, fav) if dr == 1 else min(best, fav)
            if dr*(best - e) >= start*A:
                ns = best - dr*trail*A
                if dr*(c[j]-ns) <= 0: x = c[j]; break          # gia da vuot muc trailing: thoat o gia dong
                if dr*(ns - s) > 0: s = ns
            j += 1
            if j >= n-1: x = c[n-2]; break
        res.append((dr*(x-e)-COST, dr)); i = max(j, i+1)
    return np.array([r[0] for r in res]) if res else np.zeros(1)
def show(p):
    w = p[p > 0].sum(); L = -p[p < 0].sum(); eq = np.cumsum(p); dd = (np.maximum.accumulate(np.maximum(eq, 0))-eq).max()
    return f"{len(p):5d} lenh thang {100*(p>0).mean():4.1f}% net ${p.sum():8.0f} PF {w/L if L else 0:4.2f} DD ${dd:6.0f}"
if __name__ == '__main__':
    mid = n//2; rows = []
    print('ATR trung binh M5: %.2f gia | chi phi %.2f' % (np.nanmean(atr), COST))
    for N, dist, sl, (st, tl), H in itertools.product((0, 24, 72, 288), (0.25, 1.0, 2.0), (1.5, 3, 6), ((1, 1), (2, 2), (4, 4), (8, 8)), ((0, 24), (7, 17))):
        p = run(N, dist, sl, st, tl, H, 300, mid)
        if len(p) >= 100: rows.append((p.sum()/ (p.std()*len(p)**.5+1e-9), (N, dist, sl, st, tl, H), p))
    rows.sort(key=lambda r: -r[0]); print('so cau hinh', len(rows), '| co lai o nua dau:', sum(r[2].sum() > 0 for r in rows))
    pos = 0
    for k, (t, cfg, p) in enumerate(rows):
        q = run(*cfg, mid, n-2); pos += q.sum() > 0
        if k < 10: print(cfg, 't=%.2f' % t, '\n    nua dau:', show(p), '\n    nua sau:', show(q))
    print('co lai o nua sau:', pos, '/', len(rows))
