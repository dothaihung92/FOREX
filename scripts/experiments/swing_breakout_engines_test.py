"""Pha dinh/day H1 (y tuong 'Scraper Gold'): 4 engine A-D, SL/TP doc tu video, offset & trailing uoc luong.
(1) Do that, khong can duong gia gia lap: sau khi cham gia vao, gia di tiep bao nhieu (close M5 that).
(2) Mo phong day du; trong nen M5 la cau Brown gia lap -> khong thay duoc da (momentum) o cap tick."""
import numpy as np, pandas as pd
from numba import njit
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time')
h1 = d.resample('1h').agg({'open': 'first', 'high': 'max', 'low': 'min', 'close': 'last'}).dropna()
O, H, L, C = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); hh, hl = h1.high.to_numpy(), h1.low.to_numpy()
# nen H1 cuoi cung DA DONG tai moi nen M5
hidx = np.searchsorted(h1.index, d.index.floor('1h'))-1
#        k  lookback offset  SL  TP
ENG = {'A': (2, 50, .8, 5., 15.), 'B': (3, 100, .5, 5., 25.), 'C': (5, 200, 1.2, 10., 25.), 'D': (10, 400, 1.2, 8., 17.)}
@njit
def levels(hi, k, lb):            # dinh gan nhat chua bi pha (dung -low cho day)
    n = len(hi); out = np.full(n, np.nan)
    for i in range(2*k, n):
        mx = -1e18
        for j in range(i, max(k, i-lb), -1):
            if hi[j] >= mx and j <= i-k:
                ok = True
                for m in range(j-k, j):
                    if hi[m] > hi[j]: ok = False; break
                if ok: out[i] = hi[j]; break
            mx = max(mx, hi[j])
    return out
@njit
def events(O, H, L, C, lv, off, sc):        # lan cham dau tien cua moi muc: (bar, gia vao)
    bars = []; px = []; used = 0.0
    for i in range(1, len(O)):
        v = lv[i]
        if np.isnan(v) or v == used: continue
        e = v-off*sc[i]
        if C[i-1] >= e: continue
        if H[i] >= e: bars.append(i); px.append(max(e, O[i])); used = v
    return np.array(bars), np.array(px)
@njit
def sim(O, H, L, C, lv, off, sc, sl, tp, ts, td, cost, seed, M):   # chi chieu BUY; SELL = doi dau gia
    np.random.seed(seed); w = np.zeros(M+1); R = []; B = []; used = 0.0; pos = False; e = s = t = 0.0; q = 1.0; prev = C[0]
    for i in range(1, len(O)):
        sg = (H[i]-L[i])/1.6/np.sqrt(M); v = lv[i]; lev = v-off*sc[i]
        if not pos and (np.isnan(v) or v == used or H[i]+3*sg < lev): prev = C[i]; continue
        for k in range(1, M+1): w[k] = w[k-1]+np.random.normal()*sg
        for k in range(0, M+1):
            p = O[i]+(C[i]-O[i])*k/M+w[k]-w[M]*k/M
            if pos:
                if p <= s or p >= t: R.append(p-e-cost); B.append(i); pos = False
                elif p-e >= ts*q and p-td*q > s: s = p-td*q
            elif v != used and not np.isnan(v) and prev < lev <= p:
                pos = True; used = v; e = p; q = sc[i]; s = e-sl*q; t = e+tp*q
            prev = p
    return np.array(R), np.array(B)
def sides(k, lb):
    return ((O, H, L, C, levels(hh, k, lb)[hidx]), (-O, -L, -H, -C, levels(-hl, k, lb)[hidx]))
ONE = np.ones(len(C)); REL = C/4300.0; yr = d.index.year.to_numpy(); rec = int(np.searchsorted(d.index, pd.Timestamp('2024-10-01', tz='UTC')))
if __name__ == '__main__':
    print('(1) GIA THAT: gia di tiep TB sau khi cham (gia/oz, chua tru phi ~0.26); +-: sai so')
    for nm, (k, lb, off, sl, tp) in ENG.items():
        for tag, sc, a in (('5 nam', REL, 0), ('tu 10/2024', ONE, rec)):
            F = []
            for o, h, l, c, lv in sides(k, lb):
                b, px = events(o, h, l, c, lv, off, sc); m = (b >= a) & (b < len(c)-50); b, px = b[m], px[m]
                F.append(np.stack([c[b+x]-px for x in (0, 1, 3, 12, 48)], 1))
            F = np.concatenate(F); se = F.std(0)/len(F)**.5
            print(f"  {nm} {tag:<11} n={len(F):5d} | " + ' | '.join(f"{t}: {m:+.2f}+-{s:.2f}" for t, m, s in zip(('cuoi nen', '5p', '15p', '1h', '4h'), F.mean(0), se)))
    print('\n(2) MO PHONG lot 0.01, chi phi 0.26')
    for tl, (ts, td) in (('trailing sat .9 (nhu video)', (.8, .9)), ('trailing 3', (3, 3)), ('khong trailing', (1e9, 1))):
        for tag, sc, a in (('5 nam, khoang cach theo % gia', REL, 0), ('tu 10/2024, so goc', ONE, rec)):
            allr = []; line = []
            for nm, (k, lb, off, sl, tp) in ENG.items():
                z = []
                for o, h, l, c, lv in sides(k, lb):
                    R, B = sim(o, h, l, c, lv, off, sc, sl, tp, ts, td, .26, 1, 100); z.append(R[B >= a])
                z = np.concatenate(z); allr.append(z); line.append(f"{nm} {z.mean():+.2f}")
            r = np.concatenate(allr); pf = r[r > 0].sum()/-r[r < 0].sum()
            print(f"  {tl:<28}{tag:<31} {len(r):5d} lenh thang {100*(r>0).mean():.0f}% PF {pf:.2f} net ${r.sum():7.0f} TB {r.mean():+.3f}+-{r.std()/len(r)**.5:.3f} | {', '.join(line)}")
