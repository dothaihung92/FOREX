"""Backtest the two-sided STOP grid seen in the user's two Facebook clips.

Clip 1: M5, spacing $1.22, lots 0.01 x6 / 0.04 x6 / 0.14 x6 per side.
Clip 2: M1, spacing $0.30, 0.01 x10 per side (simulated on M5 bars - coarser
than the clip, see caveat in the output).
The clips show no stop-loss and no basket target, so several targets are run,
without a stop (as in the clips) and with a basket stop. $100,000 account,
full Exness costs. Every run printed.
"""
import sys; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.stop_grid import StopGridParams, run_stop_grid

df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
df = df.set_index('time').sort_index()
SPLIT = pd.Timestamp('2023-01-01', tz='UTC')
CLIP1 = (0.01,) * 6 + (0.04,) * 6 + (0.14,) * 6
CLIP2 = (0.01,) * 10

def line(name, p):
    res = {}
    for lab, d in (('ALL', df), ('20-22', df[df.index < SPLIT]), ('23-25', df[df.index >= SPLIT])):
        res[lab] = run_stop_grid(d, p, 100_000.0)
    a = res['ALL']
    days = (df.index[-1] - df.index[0]).days if a['ruined_at'] is None else (df.index[a['ruined_at']] - df.index[0]).days
    status = f"RUINED after {days}d" if a['ruined_at'] is not None else f"net ${a['equity']-100000:+,.0f}"
    print(f"{name:<44} {status:<20} baskets TP {a['n_tp']:>5} stop {a['n_stop']:>4} | worst float ${a['worst_float']:>10,.0f} "
          f"maxDD {a['max_dd_pct']:>6.1f}% | 20-22 ${res['20-22']['equity']-100000:>+9,.0f} | 23-25 ${res['23-25']['equity']-100000:>+9,.0f}")

print("CLIP 1 - spacing $1.22, lots 0.01/0.04/0.14 (1.14 lots per side), $100k")
for tgt in (5, 10, 20, 50):
    line(f"  target ${tgt}, NO stop (as in clip)", StopGridParams(1.22, CLIP1, tgt, None))
for tgt, st in ((10, 500), (10, 2000), (20, 2000)):
    line(f"  target ${tgt}, basket stop -${st}", StopGridParams(1.22, CLIP1, tgt, st))
print("\nCLIP 2 - spacing $0.30, 0.01 x10 per side, $100k (M5 bars: coarser than the clip's M1)")
for tgt in (1, 2, 5):
    line(f"  target ${tgt}, NO stop (as in clip)", StopGridParams(0.30, CLIP2, tgt, None))
line("  target $2, basket stop -$50", StopGridParams(0.30, CLIP2, 2, 50))
