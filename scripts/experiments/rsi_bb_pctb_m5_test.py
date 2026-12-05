"""M5 reversal: RSI(14) 20/80 and Bollinger %B 20/80 (price in the bottom/top 20% of the BB(20,2) channel).

A) RSI<=20 & %B<=0.2  /  RSI>=80 & %B>=0.8      (first bar of the condition only)
B) %B<=0.2 / %B>=0.8 alone (no RSI)
C) RSI 20/80 & close beyond the 2-sigma band     (previous baseline)
SL = k*ATR(14), TP = RR*SL; one position at a time; real costs (0.125 half-spread + 0.05 slippage per side).
Break-even hit rate = 1/(1+RR) before costs. Two periods: 2020-22 / 2023-25.
"""
import sys; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.indicators import atr as atr_f, bollinger_bands, rsi as rsi_f
HALF, SLIP = 0.125, 0.05
df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
d = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
c, h, l = (d[x].to_numpy() for x in ('close', 'high', 'low'))
up, mid, lo = bollinger_bands(d.close, 20, 2.0)
up, lo = up.to_numpy(), lo.to_numpy()
pb = (c - lo) / np.where(up - lo > 0, up - lo, np.nan)
r = rsi_f(d.close, 14).to_numpy(); a = atr_f(d, 14).to_numpy()


def first(x):
    return x & ~np.roll(x, 1)


SIG = {
    'A rsi20/80 + %B20/80': (first((r <= 20) & (pb <= 0.2)), first((r >= 80) & (pb >= 0.8))),
    'B %B20/80 only      ': (first(pb <= 0.2), first(pb >= 0.8)),
    'C rsi + 2sigma band ': (first((r <= 20) & (c <= lo)), first((r >= 80) & (c >= up))),
}
n = len(c)


def run(buy, sell, k, rr):
    idx = np.flatnonzero((buy | sell) & np.isfinite(a) & (a > 0))
    Rs, ts, last = [], [], -1
    for i in idx:
        if i <= last or i + 1 >= n: continue
        dr = 1 if buy[i] else -1
        e = c[i] + dr * (HALF + SLIP); sl = e - dr * k * a[i]; tp = e + dr * rr * k * a[i]; risk = abs(e - sl)
        for j in range(i + 1, min(i + 1500, n)):
            if (l[j] <= sl) if dr == 1 else (h[j] >= sl):
                Rs.append((sl - dr * (HALF + SLIP) - e) * dr / risk); ts.append(d.index[i]); last = j; break
            if (h[j] >= tp) if dr == 1 else (l[j] <= tp):
                Rs.append((tp - dr * HALF - e) * dr / risk); ts.append(d.index[i]); last = j; break
    return pd.Series(Rs, index=pd.DatetimeIndex(ts))


print("signal                 SL  RR  BE% | 2020-22: n   win%  avgR   PF | 2023-25: n   win%  avgR   PF")
both = []
for name, (b, s) in SIG.items():
    for k in (1.0, 2.0):
        for rr in (1.0, 2.0, 3.0, 5.0):
            R = run(b, s, k, rr)
            out = []
            ok = True
            for s_ in (R[R.index < '2023-01-01'], R[R.index >= '2023-01-01']):
                if len(s_) < 20: out.append("   few trades            "); ok = False; continue
                w, L = s_[s_ > 0].sum(), -s_[s_ <= 0].sum(); pf = w / L if L else 9.99
                out.append(f"{len(s_):>5} {100*(s_>0).mean():5.1f} {s_.mean():+.3f} {pf:5.2f}"); ok &= pf > 1
            print(f"{name} {k:>3} {rr:>3.0f} {100/(1+rr):4.0f} | {out[0]} | {out[1]}" + ("   <== PF>1 both" if ok else ""))
            if ok: both.append((name.strip(), k, rr))
print(f"\n24 cells tested; PF>1 in both periods: {len(both)} -> {both}")
