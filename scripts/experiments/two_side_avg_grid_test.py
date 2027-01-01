"""Luoi 2 chieu kieu clip 'Gold Hitter': moi ben 1 ro rieng, luon co lenh ca 2 ben; nguoc STEP gia thi nhoi, lot = round(0.01*1.3^n, 2);
ro dong khi gia vuot gia TB TP gia; khong SL. Duong gia trong nen M5 la cau Brown gia lap (O, C, bien do that; gap giua nen giu nguyen)."""
import numpy as np, pandas as pd
from numba import njit
d = pd.read_csv('data/XAUUSD_M5_real.csv', parse_dates=['time']).set_index('time')
O, H, L, C = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); M = 60
@njit
def sim(O, H, L, C, seed, cap, step, mult, tp, sp, comm, ddcap, lev):
    np.random.seed(seed); eq = cap; n = len(O); w = np.zeros(M+1)
    cnt = np.zeros(2, np.int64); vol = np.zeros(2); pv = np.zeros(2); last = np.zeros(2)
    base = cap; worst = 0.0; cyc = 0; stops = 0; maxlot = 0.0; maxn = 0
    for i in range(n):
        sg = (H[i]-L[i])/1.6/np.sqrt(M)
        for k in range(1, M+1): w[k] = w[k-1]+np.random.normal()*sg
        for k in range(0, M+1):
            p = O[i]+(C[i]-O[i])*k/M+w[k]-w[M]*k/M
            fl = 0.0
            for s in range(2):
                dr = 1 if s == 0 else -1
                px_out = p if s == 0 else p+sp; px_in = p+sp if s == 0 else p
                if cnt[s] > 0:
                    avg = pv[s]/vol[s]
                    if dr*(px_out-avg) >= tp:
                        eq += dr*(px_out-avg)*vol[s]*100; cyc += 1; cnt[s] = 0; vol[s] = 0; pv[s] = 0
                if cnt[s] == 0 or dr*(px_in-last[s]) <= -step:
                    lot = max(0.01, np.floor(0.01*mult**cnt[s]*100+0.5)/100)
                    cnt[s] += 1; vol[s] += lot; pv[s] += lot*px_in; last[s] = px_in; eq -= comm*lot*100
                    maxlot = max(maxlot, lot); maxn = max(maxn, cnt[s])
                fl += dr*(px_out-pv[s]/vol[s])*vol[s]*100
            worst = min(worst, fl)
            if eq+fl <= 0 or (eq+fl) < 0.0*p: return i, eq, worst, cyc, stops, maxlot, maxn
            if max(vol[0], vol[1])*100*p/lev > eq+fl: return i, eq, worst, cyc, stops, maxlot, maxn     # het ky quy
            if ddcap > 0 and fl < -ddcap*eq:
                eq += fl; stops += 1; cnt[:] = 0; vol[:] = 0; pv[:] = 0
    return -1, eq+fl, worst, cyc, stops, maxlot, maxn
def table(title, ddcap, caps, comm=0.0, sp=0.16, tp=1.0):
    print('\n'+title)
    for cap in caps:
        r = [sim(O, H, L, C, s, cap, 2.3, 1.3, tp, sp, comm, ddcap, 500.0) for s in range(5)]
        days = sorted((d.index[x[0]]-d.index[0]).days if x[0] >= 0 else 99999 for x in r); dead = sum(x[0] >= 0 for x in r)
        print(f"  ${cap:>7,}: chay {dead}/5" + (f" (som nhat {days[0]} ngay, giua {days[2] if days[2] < 99999 else 'song'})" if dead else "") +
              f" | von cuoi neu song {[round(x[1]) for x in r if x[0] < 0]} | lo treo toi da ${min(x[2] for x in r):,.0f} | lot max {max(x[5] for x in r):.2f} | nhoi max {max(x[6] for x in r)} | cat lo {[x[4] for x in r]}")
if __name__ == '__main__':
    caps = (446, 1000, 5000, 10000, 50000)
    table('GIONG CLIP (khong SL), spread 0.16', 0, caps)
    table('TP 2 gia', 0, caps, tp=2.0)
    for dc in (.1, .3): table(f'Cat ca 2 ben khi lo treo {dc:.0%} von', dc, caps)
    table('Zero: spread 0.02 + commission 0.11', 0, caps, comm=.11, sp=.02)
    print('\nBat dau o moi thang khac nhau (giong clip): ty le CHAY trong 30/90/180 ngay; ty le co lai sau 90 ngay')
    bd = 276; starts = [int(x) for x in np.searchsorted(d.index, pd.date_range('2020-09-01', '2025-02-01', freq='MS', tz='UTC'))]
    for cap in (446, 1000, 5000, 10000, 50000):
        out = []
        for dy in (30, 90, 180):
            r = []
            for a in starts:
                b = int(np.searchsorted(d.index, d.index[a]+pd.Timedelta(days=dy)))
                r.append(sim(O[a:b], H[a:b], L[a:b], C[a:b], 7, cap, 2.3, 1.3, 1.0, .16, 0.0, 0.0, 500.0))
            out.append((np.mean([x[0] >= 0 for x in r]), np.median([x[1]-cap for x in r if x[0] < 0] or [0])))
        print(f"  ${cap:>7,}: " + ' | '.join(f"{dy}n: chay {o_[0]:.0%}, lai giua neu song ${o_[1]:,.0f}" for dy, o_ in zip((30, 90, 180), out)))
