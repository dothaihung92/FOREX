"""Luat dung lai tu bao cao Strategy Tester + file .set cua MoonDog EA (XAUUSD): dinh/day H1 co k nen xac nhan, lenh stop dat ben trong
muc mot khoang theo ti le gia, SL 2 gia, TP 15, khi lai >= 1 gia thi khoa 50% lai cao nhat. Gia M5 that 08/2020-08/2025;
duong gia trong nen M5 la gia lap (buoc cham High/Low that). order: 0 ngau nhien, 1 OLHC, 2 nguoc lai (bi quan)."""
import sys, numpy as np, pandas as pd
from numba import njit
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time'); d.index = d.index.tz_localize(None); d = d[~d.index.duplicated()].sort_index()
O, H, L, C = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); Y = d.index.year.to_numpy()
MOD = {'Nova': (19, 3.64, 5.04, 15.), 'Pulse': (20, 4.0, 6.84, 15.), 'Zenith': (23, 1.39, 6.37, 15.), 'Apex': (24, 3.85, 6.78, 14.), 'Eclipse': (5, 6.87, 8.33, 15.)}
def levels(k, kl):
    b = d.resample('1h').agg({'high': 'max', 'low': 'min'}).dropna(); ix = b.index; out = []
    for s, x in ((0, b.high.to_numpy()), (1, -b.low.to_numpy())):
        for j in range(kl, len(x)-k-1):
            if x[j] >= x[j-kl:j].max() and x[j] > x[j+1:j+k+1].max(): out.append((np.searchsorted(d.index, ix[j+k+1]), s, abs(x[j])))
    out.sort(); a = np.array(out); return a[:, 0].astype(np.int64), a[:, 1].astype(np.int64), a[:, 2]
mn = d.index.hour*60+d.index.minute; wd = d.index.dayofweek
OK = np.asarray((mn >= 70) & (mn < 1303) & ~((wd == 4) & (mn >= 1080)) & ~((wd == 0) & (mn < 180)) & (wd < 5))
@njit
def sim(O, H, L, C, ok, cb, cs, cv, ob, os_, sl, tp, start, lock, cost, slip, order, seed, M):
    np.random.seed(seed); w = np.zeros(M+1); path = np.zeros(3*M+1); R = []; B = []; S = []; nx = 0
    lev = np.zeros((2, 2)); on = np.zeros(2, np.int64); pe = np.zeros(2); ps = np.zeros(2); pk = np.zeros(2)
    for i in range(len(O)):
        while nx < len(cb) and cb[nx] <= i:
            s = cs[nx]; lev[s, 1] = lev[s, 0]; lev[s, 0] = cv[nx]; nx += 1
        need = on.sum() > 0
        for s in range(2):
            for z in range(2):
                if lev[s, z] > 0:
                    e = lev[s, z]*(1-ob) if s == 0 else lev[s, z]*(1+os_)
                    if (H[i] >= e if s == 0 else L[i] <= e): need = True
        if not need: continue
        sg = (H[i]-L[i])/1.6/np.sqrt(3*M)*.6; sq = slip*(H[i]-L[i])
        up = np.random.random() < .5 if order == 0 else ((C[i] >= O[i]) == (order == 1))
        kn = (O[i], L[i], H[i], C[i]) if up else (O[i], H[i], L[i], C[i])
        for g in range(3):
            w[0] = 0.
            for m in range(1, M+1): w[m] = w[m-1]+np.random.normal()*sg
            for m in range(M+1): path[g*M+m] = min(H[i], max(L[i], kn[g]+(kn[g+1]-kn[g])*m/M+w[m]-w[M]*m/M))
        for m in range(3*M+1):
            p = path[m]
            for s in range(2):
                dr = 1-2*s
                if on[s]:
                    g = dr*(p-pe[s]); pk[s] = max(pk[s], g)
                    if g >= tp: R.append(tp-cost); B.append(i); S.append(s); on[s] = 0
                    else:
                        if pk[s] >= start: ps[s] = max(ps[s], lock*pk[s])
                        if g <= ps[s]: R.append(g-sq-cost); B.append(i); S.append(s); on[s] = 0
                for z in range(2):
                    if lev[s, z] > 0:
                        e = lev[s, z]*(1-ob) if s == 0 else lev[s, z]*(1+os_)
                        if dr*(p-e) >= 0:
                            lev[s, z] = 0.
                            if ok[i] and not on[s]: on[s] = 1; pe[s] = p+dr*sq; ps[s] = -sl; pk[s] = 0.
    return np.array(R), np.array(B), np.array(S)
def run(kl=None, sl=2., tp=None, start=1., lock=.5, cost=.16, slip=0., order=0, seed=1, M=100, scale=None, mods=MOD):
    o = {}
    for n in mods:
        k, a, b, t = MOD[n]; o[n] = sim(O, H, L, C, OK, *levels(k, kl or k), a*1e-4, b*1e-4, sl, tp or t, start, lock, cost, slip, order, seed, M)
    return o
def rep(t, o, det=False):
    r, b, s = (np.concatenate([o[n][j] for n in o]) for j in range(3)); i = np.argsort(b, kind='stable'); r, b, s = r[i], b[i], s[i]; e = np.cumsum(r)
    print(f"{t:<34}{len(r):5d} thang {100*np.mean(r>0):2.0f}% PF {r[r>0].sum()/-r[r<0].sum():.2f} net {r.sum():+6.0f} DD {(np.maximum.accumulate(np.maximum(e,0))-e).max():4.0f} B/S {r[s==0].sum():+.0f}/{r[s==1].sum():+.0f} | "+' '.join(f"{y%100}:{r[Y[b]==y].sum():+.0f}" for y in range(2020, 2026)), flush=True)
    if det:
        for n in o: q = o[n][0]; print(f"     {n:<8}{len(q):5d} thang {100*np.mean(q>0):.0f}% PF {q[q>0].sum()/-q[q<0].sum():.2f} net {q.sum():+.0f}")
if __name__ == '__main__':
    p = sys.argv[1]
    if p == 'a':
        rep('nhu MoonDog, duong ngau nhien', run(), True); rep('  duong OLHC', run(order=1)); rep('  duong nguoc (bi quan)', run(order=2))
        for s in (2, 3): rep(f'  seed {s}', run(seed=s))
        rep('  trai 30 nen', run(kl=30)); rep('  M=300', run(M=300))
    if p == 'b':
        for s in (.03, .06): rep(f'truot {s:.0%} nen', run(slip=s))
        rep('chi phi .3', run(cost=.3))
        for sl, st, lk in ((2, 3, .5), (3, 3, .5), (5, 5, .5), (8, 8, .5), (5, 1e9, 0), (10, 1e9, 0)): rep(f'SL{sl} khoa tu {st:g} {lk:.0%} TP15', run(sl=float(sl), start=float(st), lock=lk, slip=.03))
        rep('SL7 TP49 khong khoa', run(sl=7., tp=49., start=1e9, slip=.03)); rep('SL10 TP40 khong khoa', run(sl=10., tp=40., start=1e9, slip=.03))
    NE = ('Nova', 'Pulse', 'Zenith', 'Apex')
    if p == 'c':
        for kl in (30, 50, 90): rep(f'trai {kl}, ca 5', run(kl=kl)); rep(f'trai {kl}, bo Eclipse', run(kl=kl, mods=NE), kl == 30)
    if p == 'd':
        for c in (.1, .26, .36, .5, .8): rep(f'trai 30, chi phi {c}', run(kl=30, cost=c))
        for od in (1, 2): rep(f'trai 30, duong {od}', run(kl=30, order=od)); 
