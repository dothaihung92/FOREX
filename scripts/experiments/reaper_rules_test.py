"""Dung lai luat doc tu video 'Gold Reaper' (bang lenh Strategy Tester 01/2024) va mo phong tren XAUUSD M5 that.
Duong gia trong nen M5 la cau Brown gia lap. Tham so chua nhin thay ro: nguong hoa von (BE), trailing cua S2-S4."""
import sys, numpy as np, pandas as pd
from numba import njit
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time')
srv = d.index.tz_convert('America/New_York').tz_localize(None)+pd.Timedelta(hours=7)      # gio server GMT+2/+3
d.index = srv; d = d[~d.index.duplicated()].sort_index()
O, H, L, C = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close'))
#      khung  k  offBuy offSell SL   TP   khoaBE
S = {'S1': ('W-SAT', 3, 3.1, 1.5, 61., 14.5, .3), 'S2': ('4h', 8, .4, 1.0, 7., 49., 0), 'S3': ('1D', 3, 1.7, .7, 10., 41., 0),
     'S4': ('1D', 2, 1.3, 1.2, 6., 33., 0), 'S5': ('1h', 19, 1.2, 1.1, 53., 9., .8), 'S6': ('1h', 24, 1.15, 1.45, 101., 8., .8), 'S7': ('1h', 23, .6, 1.45, 22.5, 14.5, .3)}
def levels(rule, k):
    b = d.resample(rule).agg({'high': 'max', 'low': 'min'}).dropna(); out = []; ix = b.index
    for s, x in ((0, b.high.to_numpy()), (1, -b.low.to_numpy())):
        for j in range(k, len(x)-k-1):
            if x[j] >= x[j-k:j].max() and x[j] > x[j+1:j+k+1].max():
                out.append((np.searchsorted(d.index, ix[j+k+1]), s, abs(x[j])))
    out.sort(); a = np.array(out); return a[:, 0].astype(np.int64), a[:, 1].astype(np.int64), a[:, 2]
@njit
def sim(O, H, L, C, cb, cs, cv, off, sl, tp, lock, be, ts, td, sc, cost, seed, rev, M, slip, order):
    np.random.seed(seed); w = np.zeros(M+1); path = np.zeros(M+2); R = []; B = []; why = []; nx = 0
    lev = np.zeros((2, 2)); pe = np.zeros((2, 2)); ps = np.zeros((2, 2)); pt = np.zeros((2, 2)); on = np.zeros((2, 2), np.int64)
    for i in range(len(O)):
        while nx < len(cb) and cb[nx] <= i:
            s = cs[nx]; lev[s, 1] = lev[s, 0]; lev[s, 0] = cv[nx]; nx += 1
        q = sc[i]; sg = (H[i]-L[i])/1.6/np.sqrt(M); need = on.sum() > 0
        for s in range(2):
            for z in range(2):
                if lev[s, z] > 0:
                    dr = 1-2*s
                    if dr*(lev[s, z]-dr*off[s]*q-(H[i] if s == 0 else L[i])) <= 0: need = True
        if not need: continue
        # duong gia PHAI cham dung High va Low that: O -> cuc 1 -> cuc 2 -> C, nhieu cau Brown, kep trong [L, H]
        up = np.random.random() < .5 if order == 0 else ((C[i] >= O[i]) == (order == 1))
        kn = (O[i], L[i], H[i], C[i]) if up else (O[i], H[i], L[i], C[i]); n3 = M//3; sl_ = slip*(H[i]-L[i])
        for g3 in range(3):
            x0, x1 = kn[g3], kn[g3+1]; w[0] = 0.
            for m in range(1, n3+1): w[m] = w[m-1]+np.random.normal()*sg*.6
            for m in range(n3+1): path[g3*n3+m] = min(H[i], max(L[i], x0+(x1-x0)*m/n3+w[m]-w[n3]*m/n3))
        for m in range(3*n3+1):
            p = path[m]
            for s in range(2):
                dr = 1-2*s
                for z in range(2):
                    if on[s, z]:
                        g = dr*(p-pe[s, z])
                        if dr*(p-ps[s, z]) <= 0 or g >= tp*q:
                            R.append((tp*q if g >= tp*q else g-sl_)-cost); B.append(i); why.append(0 if g < 0 else 1); on[s, z] = 0; continue
                        if lock > 0 and g >= be*q and dr*(pe[s, z]+dr*lock*q-ps[s, z]) > 0: ps[s, z] = pe[s, z]+dr*lock*q
                        if ts > 0 and g >= ts*q and dr*(p-dr*td*q-ps[s, z]) > 0: ps[s, z] = p-dr*td*q
                for z in range(2):
                    if lev[s, z] > 0 and dr*(p-(lev[s, z]-dr*off[s]*q)) >= 0:
                        lev[s, z] = 0.0
                        if rev:
                            for y in range(2):
                                if on[1-s, y]: R.append(-dr*(p-pe[1-s, y])-cost); B.append(i); why.append(2); on[1-s, y] = 0
                        for y in range(2):
                            if not on[s, y]: on[s, y] = 1; pe[s, y] = p+dr*sl_; ps[s, y] = p-dr*sl*q; break
    return np.array(R), np.array(B), np.array(why)
LV = {n: levels(v[0], v[1]) for n, v in S.items()}; ONE = np.ones(len(C)); REL = C/2040.
def run(sc, cost, seed, be, ts2, td2, M=90, td5=5., rev=True, slip=0., order=0):
    out = {}
    for n, (r, k, ob, os_, sl, tp, lock) in S.items():
        ts, td = (ts2, td2) if n in ('S2', 'S3', 'S4') else ((td5, td5) if n == 'S5' else (0., 0.))
        out[n] = sim(O, H, L, C, *LV[n], np.array([ob, os_]), sl, tp, lock, be, ts, td, sc, cost, seed, rev, M, slip, order)
    return out
def st(r):
    return f"{len(r):5d} lenh thang {100*np.mean(r>0):3.0f}% PF {r[r>0].sum()/max(-r[r<0].sum(),1e-9):.2f} net {r.sum():+7.0f} gia" if len(r) else 'khong co lenh'
if __name__ == '__main__':
    a, b = np.searchsorted(d.index, pd.to_datetime(['2024-01-04', '2024-06-21'])); cut = lambda o: np.concatenate([x[0][(x[1] >= a) & (x[1] < b)] for x in o.values()])
    print('BAO CAO CUA HO 04/01-21/06/2024: 265 lenh, thang 82%, PF 2.66, +834 gia (1668$ / 0.02 lot)\nDUNG LAI cung giai doan, chi phi 0.2:')
    for be in (2., 3., 4.):
        for ts, td in ((0., 0.), (5., 5.), (10., 7.)): print(f"  BE {be} trail S2-4 {ts}/{td}: {st(cut(run(ONE, .2, 1, be, ts, td)))}")
