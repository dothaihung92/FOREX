"""Straddle SL xa + trailing bat dau o 1 gia. Duong gia trong nen M5 la GIA LAP (cau Brown qua O,H,L,C that), khong phai tick that.
Moi cau hinh chay 5 duong gia ngau nhien. Chi phi: commission 0.11 + spread 0.02 + truot gia vao 0.07 + truot gia ra 0.06 (do tu bao cao demo)."""
import numpy as np, pandas as pd
from numba import njit
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time').loc['2024-10-01':]
O, H, L, C = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); K = 20; COST = 0.11+0.02+0.07+0.06
@njit
def path(O, H, L, C, K, seed):
    # Cau Brown tu O den C, bien do theo (H-L). KHONG ep di thang O->H->L->C (ban dau lam vay: duong gia qua thang,
    # cho ban dang chay +0.64/lenh trong khi demo that -0.30/lenh -> sai).
    np.random.seed(seed); n = len(O); M = 300; out = np.empty(n*M); w = np.zeros(M+1)
    for i in range(n):
        sg = (H[i]-L[i])/1.6/np.sqrt(M)
        for k in range(1, M+1): w[k] = w[k-1]+np.random.normal()*sg
        for k in range(1, M+1): out[i*M+k-1] = O[i]+(C[i]-O[i])*k/M+w[k]-w[M]*k/M
    return out
@njit
def sim(p, dist, sl, start, tr, lock, refresh, cost):
    res = []; n = len(p); i = 0
    while i < n-1:
        up = p[i]+dist; dn = p[i]-dist; j = i+1; end = min(i+refresh, n-1)
        while j < end and dn < p[j] < up: j += 1
        if dn < p[j] < up: i = j; continue
        dr = 1 if p[j] >= up else -1; e = p[j]; s = e-dr*sl
        while j < n-1:
            if dr*(p[j]-s) <= 0: break
            if dr*(p[j]-e) >= start:
                ns = p[j]-dr*tr
                if dr*(ns-e) >= lock and dr*(ns-s) > 0: s = ns
            j += 1
        res.append(dr*(p[j]-e)-cost); i = j
    return np.array(res)
paths = [path(O, H, L, C, K, s) for s in range(5)]; days = len(np.unique(d.index.date))
print('khop bien do: that %.2f, gia lap %.2f |' % ((H-L).mean(), np.mean(np.ptp(paths[0].reshape(-1, 300), axis=1))), 'nen', len(d), 'ngay', days, '| chi phi/lenh', COST)
def row(name, *a):
    r = [sim(p, *a, 10, COST) for p in paths]; q = np.concatenate(r)
    print(f"{name:<44} lenh/ngay {len(q)/5/days:5.0f} | thang {100*(q>0).mean():4.1f}% | TB/lenh {q.mean():+.3f} (truoc phi {q.mean()+COST:+.3f}) | sai so {q.std()/len(q)**.5:.3f} | net/ngay ${q.sum()/5/days:+.1f}")
row('Ban dang chay: SL1 start.25 cach.2', 1, 1, .25, .2, .12)
for sl in (2, 3, 5, 8, 12):
    for tr in (.3, .5, 1.0): row(f'SL {sl} gia, bat dau 1 gia, cach {tr}', 1, sl, 1.0, tr, 0 if tr == 1 else .12)
