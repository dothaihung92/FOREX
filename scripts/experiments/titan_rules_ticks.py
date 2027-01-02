"""Luat do tu bao cao Strategy Tester (tick that) cua Quantum Titan, chay lai tren tick Exness Zero Spread (ticks.ex2archive.com).
Core A: pha dinh/day ngay hom truoc. Core B: pha dinh/day H1 lon. lat = do tre (ms) cua lenh vao, lenh doi SL va lenh dong.
Can thu muc chua YYYY_MM.npz (t ms, b, a = gia*1000): python3 titan_rules_ticks.py <thu_muc> <che_do>"""
import sys, glob, os, numpy as np, pandas as pd
from numba import njit
from multiprocessing import Pool
DIR = sys.argv[1]; COM = .055   # phi moi 0.01 lot, tinh theo gia
FOMC = '2024-01-31 2024-03-20 2024-05-01 2024-06-12 2024-07-31 2024-09-18 2024-11-07 2024-12-18 2025-01-29 2025-03-19 2025-05-07 2025-06-18 2025-07-30 2025-09-17 2025-10-29 2025-12-10 2026-01-28 2026-03-18 2026-04-29 2026-06-17 2026-07-29 2026-09-16 2026-10-28 2026-12-09'.split()
NFP = '2024-01-05 2024-02-02 2024-03-08 2024-04-05 2024-05-03 2024-06-07 2024-07-05 2024-08-02 2024-09-06 2024-10-04 2024-11-01 2024-12-06 2025-01-10 2025-02-07 2025-03-07 2025-04-04 2025-05-02 2025-06-06 2025-07-03 2025-08-01 2025-09-05 2025-11-20 2025-12-16 2026-02-11 2026-03-06 2026-04-03 2026-05-08 2026-06-05 2026-07-02 2026-08-07 2026-09-04 2026-10-02 2026-11-06 2026-12-04'.split()
HOL = '2024-02-19 2024-05-27 2024-06-19 2024-07-04 2024-09-02 2024-10-14 2024-11-11 2024-11-28 2025-02-17 2025-05-26 2025-06-19 2025-07-04 2025-09-01 2025-10-13 2025-11-11 2025-11-27 2026-02-16 2026-05-25 2026-06-19 2026-07-03 2026-09-07 2026-10-12 2026-11-11 2026-11-26'.split()
FOMC += '2021-01-27 2021-03-17 2021-04-28 2021-06-16 2021-07-28 2021-09-22 2021-11-03 2021-12-15 2022-01-26 2022-03-16 2022-05-04 2022-06-15 2022-07-27 2022-09-21 2022-11-02 2022-12-14 2023-02-01 2023-03-22 2023-05-03 2023-06-14 2023-07-26 2023-09-20 2023-11-01 2023-12-13'.split()
NFP += '2021-02-05 2021-03-05 2021-04-02 2021-05-07 2021-06-04 2021-07-02 2021-08-06 2021-09-03 2021-10-08 2021-11-05 2021-12-03 2022-02-04 2022-03-04 2022-04-01 2022-05-06 2022-06-03 2022-07-08 2022-08-05 2022-09-02 2022-10-07 2022-11-04 2022-12-02 2023-02-03 2023-03-10 2023-04-07 2023-05-05 2023-06-02 2023-07-07 2023-08-04 2023-09-01 2023-10-06 2023-11-03 2023-12-08'.split()
HOL += '2021-02-15 2021-05-31 2021-06-18 2021-07-05 2021-09-06 2021-10-11 2021-11-11 2021-11-25 2022-02-21 2022-05-30 2022-06-20 2022-07-04 2022-09-05 2022-10-10 2022-11-11 2022-11-24 2023-02-20 2023-05-29 2023-06-19 2023-07-04 2023-09-04 2023-10-09 2023-11-10 2023-11-23'.split()
BAD = {pd.Timestamp(x) for x in FOMC+NFP+HOL}
def okday(x, fri): return x not in BAD and x.dayofweek < (5 if fri else 4) and not (x.month == 12 and x.day >= 16) and not (x.month == 1 and x.day < 20)
def m1(p):
    z = np.load(p); t, b = z['t'], z['b']; m = t//60000; i = np.flatnonzero(np.r_[True, m[1:] != m[:-1]])
    return pd.DataFrame(dict(h=np.maximum.reduceat(b, i), l=np.minimum.reduceat(b, i)), index=pd.to_datetime(m[i]*60000, unit='ms'))/1e3
def swing(x, k, R, L, age):
    mx = -1e18
    for j in range(k-1, max(k-age-1, L), -1):
        if x[j] > mx:
            if k-j > R and x[j] >= x[j-L:j].max(): return x[j]
            mx = x[j]
    return np.nan
@njit
def sim(t, b, a, gt, gl, gk, gp, gd, lat, slipx):
    """g*: cac lenh 'goi': tu gt toi gt2, muc gl (gia kich hoat theo bid), huong gd, loai gk. Tra ve giao dich."""
    out = []; busy = np.zeros((2, 3), np.int64)
    for g in range(len(gl)):
        i = np.searchsorted(t, gt[g, 0]); e = np.searchsorted(t, gt[g, 1]); d = gd[g]; n = 0; i = max(i, np.searchsorted(t, busy[gk[g], d+1]))
        if i >= e: continue
        armed = d*(b[i]-gl[g]) < 0
        while i < e and n < 1:
            if not armed:
                if d*(b[i]-gl[g]) < 0: armed = True
                i += 1; continue
            if d*(b[i]-gl[g]) < 0: i += 1; continue
            # kich hoat
            sig = a[i] if d > 0 else b[i]; q = i; T = t[i]+lat
            while q < len(t)-1 and t[q] < T: q += 1
            px = a[q] if d > 0 else b[q]
            A = gk[g] == 0; sl = sig-d*(4. if A else 15.); tp = sig+d*51. if A else 1e9; pk = -1e9; r = np.nan
            new = sl; tn = 0; j = q
            while j < len(t):
                x = b[j] if d > 0 else a[j]
                if tn > 0 and t[j] >= tn:
                    sl = new if d*(new-sl) > 0 else sl; tn = 0
                if d*(x-sl) <= 0: r = d*(x-px)-slipx; break
                gn = d*(x-px)
                if gn > pk:
                    pk = gn
                    if A and gp[0] <= pk: w = px+d*(pk-gp[1])
                    elif (not A) and pk >= gp[2]*px: w = px+d*gp[3]*px
                    else: w = sl
                    if d*(w-new) > .0005:
                        new = w
                        if lat == 0: sl = new
                        elif tn == 0: tn = t[j]+lat
                if (A and d*(x-tp) >= 0) or ((not A) and gn >= gp[4]*px):
                    T = t[j]+lat; 
                    while j < len(t)-1 and t[j] < T: j += 1
                    x = b[j] if d > 0 else a[j]; r = d*(x-px); break
                j += 1
            if j >= len(t): break
            out.append((float(t[q]), gk[g]*1., d*1., px, r, (t[j]-t[q])/1000., pk, d*(px-sig))); n += 1; busy[gk[g], d+1] = t[min(j+1, len(t)-1)]
    return out
P = dict(off=(1.10, 1.07), obp=(5.3, 5.9), R=25, L=25, age=130, start=65, end=1350, ex=(.95, .734, .0015, .00033, .0033), fri=False)
def month(z):
    p, M, cfg, lats = z; f = np.load(p); t = f['t']; b = f['b']/1e3; a = f['a']/1e3; c = {**P, **cfg}
    D = M.resample('1D').agg({'h': 'max', 'l': 'min'}).dropna(); H = M.resample('1h').agg({'h': 'max', 'l': 'min'}).dropna(); ms = lambda x: int(x.timestamp()*1000)
    gt, gl, gk, gd = [], [], [], []; y, m = map(int, os.path.basename(p)[:7].split('_')); hh, ll = H.h.to_numpy(), -H.l.to_numpy()
    for k, day in enumerate(D.index):
        if (day.year, day.month) != (y, m) or k < 1 or not okday(day, c['fri']): continue
        s0 = day+pd.Timedelta(minutes=c['start']); e0 = day+pd.Timedelta(minutes=c['end']); pre = M[day:s0-pd.Timedelta(minutes=1)]
        for d in (1, -1):
            lv = D.h.iloc[k-1]-c['off'][0] if d > 0 else D.l.iloc[k-1]+c['off'][1]
            if len(pre) and (pre.h.max() >= lv if d > 0 else pre.l.min() <= lv): continue
            gt.append((ms(s0), ms(e0))); gl.append(lv); gk.append(0); gd.append(d)
        ks = np.flatnonzero((H.index >= day) & (H.index < day+pd.Timedelta(days=1)))
        for d, x in ((1, hh), (-1, ll)):
            for q in ks:   # moi gio H1 duoc vao toi da 1 lan
                v = swing(x, q, c['R'], c['L'], c['age'])
                if np.isfinite(v): gt.append((ms(H.index[q]), ms(H.index[q])+3600000)); gl.append(d*v*(1-d*c['obp'][0 if d > 0 else 1]*1e-4)); gk.append(1); gd.append(d)
    if not gl: return {}
    g = (np.array(gt), np.array(gl), np.array(gk), np.array(c['ex'], float), np.array(gd))
    return {L: sim(t, b, a, g[0], g[1], g[2], g[3], g[4], *(L if isinstance(L, tuple) else (L, 0.))) for L in lats}
def load():
    fs = sorted(glob.glob(DIR+'/20*.npz'))
    with Pool(4) as po: M = pd.concat(po.map(m1, fs)).sort_index()
    return fs, M
def go(fs, M, cfg, lats, n=4):
    with Pool(n) as po: R = po.map(month, [(f, M[pd.Timestamp(os.path.basename(f)[:7].replace('_', '-')+'-01')-pd.Timedelta(days=45):pd.Timestamp(os.path.basename(f)[:7].replace('_', '-')+'-01')+pd.Timedelta(days=32)], cfg, lats) for f in fs], chunksize=1)
    o = {}
    for L in lats:
        x = pd.DataFrame([r for q in R for r in q.get(L, [])], columns='t k d px r hold pk slip'.split()); x['t'] = pd.to_datetime(x.t, unit='ms'); x['net'] = x.r-COM; o[L] = x.sort_values('t').reset_index(drop=True)
    return o
def rep(nm, x):
    for k, n in ((0, 'A'), (1, 'B')):
        y = x[x.k == k]; r = y.net
        if len(y): print(f"{nm:<22}{n} {len(y):4d} lenh thang {(r>0).mean():.0%} PF {r[r>0].sum()/-r[r<0].sum():.2f} TB {r.mean():+.2f} tong {r.sum():+.0f} | "+' '.join(f"{q}:{r[y.t.dt.year==q].sum():+.0f}({(y.t.dt.year==q).sum()})" for q in sorted(y.t.dt.year.unique())), flush=True)
