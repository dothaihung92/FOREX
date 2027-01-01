"""Luoi 2 chieu, von 100k, lot goc 0.01: bat dau o moi thang, 3 duong gia moi lan."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np, pandas as pd
from two_side_avg_grid_test import sim, O, H, L, C, d
cap = 100000
for dd in (0.0, 0.1):
    print('KHONG cat lo' if dd == 0 else 'Cat lo 10%')
    for dy in (30, 90, 180, 365):
        r = []; end = d.index[-1]-pd.Timedelta(days=dy)
        for a in np.searchsorted(d.index, pd.date_range(pd.Timestamp('2020-09-01', tz='UTC'), end, freq='MS')):
            b = int(np.searchsorted(d.index, d.index[a]+pd.Timedelta(days=dy)))
            r += [sim(O[a:b], H[a:b], L[a:b], C[a:b], s, cap, 2.3, 1.3, 1.0, .16, 0.0, dd, 500.0) for s in range(3)]
        dead = np.array([x[0] >= 0 for x in r]); g = np.array([x[1]-cap for x in r]); w = np.array([x[2] for x in r]); al = ~dead
        q = np.percentile(g[al], (10, 50, 90)) if al.any() else (0, 0, 0)
        print(f"  {dy:3d} ngay ({len(r)} lan): chay {dead.mean():4.0%} | song: lai 10/50/90% = {q[0]:,.0f}/{q[1]:,.0f}/{q[2]:,.0f} | song ma lo {np.mean(g[al]<0):.0%} | lo treo sau nhat giua ${np.median(w[al]):,.0f} | TB tat ca (chay = -100k) {np.where(dead,-cap,g).mean():,.0f} | bi cat TB {np.mean([x[4] for x in r]):.1f} | lot max giua {np.median([x[5] for x in r]):.2f}")
full = [sim(O, H, L, C, s, cap, 2.3, 1.3, 1.0, .16, 0.0, dd, 500.0) for dd in (0.0, .1) for s in range(5)]
for x in full: print('5 nam:', 'CHAY '+str(d.index[x[0]].date()) if x[0] >= 0 else 'song', round(x[1]), 'cat', x[4])
