"""So sanh mo phong co thu 6 va bi thieu thu 6 (nhu Strategy Tester khi phien thu 6 cua symbol dang dong vi nghi le)."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np, reaper_rules_test as R
def go(t, seed):
    o = R.run(R.C/2040., .26, seed, 3., 0., 0., slip=.03); r = np.concatenate([x[0] for x in o.values()]); b = np.concatenate([x[1] for x in o.values()]); i = np.argsort(b, kind='stable'); r, b = r[i], b[i]
    e = np.cumsum(r); Y = R.d.index.year.to_numpy()[b]; print(f"{t:<14}{R.st(r)} DD {(np.maximum.accumulate(np.maximum(e, 0))-e).max():.0f} | "+' '.join(f"{y%100}:{r[Y==y].sum():+.0f}" for y in range(2020, 2026)), flush=True)
for s in (1, 2, 3): go(f'du 5 ngay #{s}', s)
R.d = R.d[R.d.index.dayofweek != 4]; R.O, R.H, R.L, R.C = (R.d[x].to_numpy() for x in ('open', 'high', 'low', 'close'))
R.LV = {k: R.levels(v[0], v[1]) for k, v in R.S.items()}
for s in (1, 2, 3): go(f'thieu T6 #{s}', s)
