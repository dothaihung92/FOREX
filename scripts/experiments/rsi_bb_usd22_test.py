"""M5 RSI(14) 20/80 + Bollinger reversal with FIXED dollar targets: TP $2 / SL $2 per oz (1:1).
Signals as in rsi_bb_pctb_m5_test.py (A: RSI+%B 20/80, B: %B only, C: RSI + 2-sigma band). Reports real costs and
zero costs, 2020-22 vs 2023-25. With a $2 stop, a 0.35 $/oz round-trip cost is 0.175R, so break-even hit rate is 58.8%.
"""
import sys; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.indicators import bollinger_bands, rsi as rsi_f
import os
SL_USD, TP_USD = float(os.environ.get("SL_USD", 2.0)), float(os.environ.get("TP_USD", 2.0))
df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
d = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
c, h, l = (d[x].to_numpy() for x in ('close', 'high', 'low'))
up, mid, lo = bollinger_bands(d.close, 20, 2.0); up, lo = up.to_numpy(), lo.to_numpy()
pb = (c - lo) / np.where(up - lo > 0, up - lo, np.nan); r = rsi_f(d.close, 14).to_numpy(); n = len(c)
first = lambda x: x & ~np.roll(x, 1)
SIG = {'A rsi20/80 + %B20/80': (first((r <= 20) & (pb <= 0.2)), first((r >= 80) & (pb >= 0.8))),
       'B %B20/80 only      ': (first(pb <= 0.2), first(pb >= 0.8)),
       'C rsi + 2sigma band ': (first((r <= 20) & (c <= lo)), first((r >= 80) & (c >= up)))}


def run(buy, sell, cost_side):
    out, ts, last = [], [], -1
    for i in np.flatnonzero(buy | sell):
        if i <= last or i + 1 >= n: continue
        dr = 1 if buy[i] else -1
        e = c[i] + dr * cost_side; sl = e - dr * SL_USD; tp = e + dr * TP_USD
        for j in range(i + 1, min(i + 1500, n)):
            if (l[j] <= sl) if dr == 1 else (h[j] >= sl):
                out.append(-(SL_USD + cost_side)); ts.append(d.index[i]); last = j; break      # SL: pay slippage-side cost
            if (h[j] >= tp) if dr == 1 else (l[j] <= tp):
                out.append(TP_USD - cost_side); ts.append(d.index[i]); last = j; break           # TP: limit fill, pay entry cost only
    return pd.Series(out, index=pd.DatetimeIndex(ts))


def line(s):
    if len(s) < 20: return "few trades"
    w, L = s[s > 0].sum(), -s[s <= 0].sum()
    return f"{len(s):>5} trades win {100*(s>0).mean():4.1f}%  net ${s.sum():+8.0f}/oz  PF {w/L if L else 9.99:.2f}"


for label, cs in (("REAL COSTS (0.175 $/oz each side)", 0.175), ("ZERO COSTS (diagnostic)", 0.0)):
    print(f"\n=== {label}  | TP ${TP_USD:g} / SL ${SL_USD:g} ===")
    for name, (b, s) in SIG.items():
        R = run(b, s, cs)
        print(f"  {name} 2020-22: {line(R[R.index < '2023-01-01'])}\n  {' '*21} 2023-25: {line(R[R.index >= '2023-01-01'])}")
