"""Backtest the first-H4-candle false-breakout strategy from the user's clip, on 5 years
of real XAUUSD M5 with full costs. Every variant printed; must be profitable in both halves."""
import sys; sys.path.insert(0, '/home/user/FOREX')
from dataclasses import replace
import numpy as np, pandas as pd
from gold_bot.h4_range_fakeout import FakeoutParams, find_setups, simulate

df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
df = df.set_index('time').sort_index()
SPLIT = pd.Timestamp('2023-01-01', tz='UTC'); YEARS = (df.index[-1] - df.index[0]).days / 365.25

def stats(t, risk=2.0):
    if len(t) == 0:
        return "n=0"
    r = t.R.to_numpy(); eq = 1 + np.cumsum(r * risk / 100)
    pk = np.maximum.accumulate(np.concatenate([[1.0], eq]))[1:]
    pf = r[r > 0].sum() / -r[r <= 0].sum() if (r <= 0).any() else np.inf
    return (f"n={len(r):>4} ({len(r)/YEARS:>3.0f}/yr) win {100*(r>0).mean():4.1f}% meanR {r.mean():+.3f} PF {pf:4.2f} "
            f"ret@2% {100*(eq[-1]-1):+7.1f}% DD {100*((eq-pk)/pk).min():6.1f}%")

def run(name, p):
    t = simulate(df, find_setups(df, p), p)
    a, b = t[t.time < SPLIT], t[t.time >= SPLIT]
    ok = len(a) and len(b) and a.R.mean() > 0 and b.R.mean() > 0
    print(f"{name:<36} {stats(t)}\n{'':<36}   2020-22: {stats(a)}\n{'':<36}   2023-25: {stats(b)}   {'OK' if ok else 'FAIL'}")
    return t

base = FakeoutParams()
t = run("AS IN THE CLIP (next candle, 1:2)", base)
print(f"{'':<36}   stop size: median ${t.stop_usd.median():.2f}, 25% of trades under ${t.stop_usd.quantile(.25):.2f} "
      f"(round-trip cost $0.35 = {0.35/t.stop_usd.median():.0%} of the median stop)\n")
run("re-entry within 3 candles", replace(base, max_wait=3))
run("stop at least 1 ATR", replace(base, min_stop_atr=1.0))
run("stop at least $3", replace(base, min_stop=3.0))
run("1:1 instead of 1:2", replace(base, rr=1.0))
run("1:3 instead of 1:2", replace(base, rr=3.0))
