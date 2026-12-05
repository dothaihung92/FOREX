"""RSI(14) 20/80 + Bollinger(20,2) reversal with a fixed 5:1 reward:risk (one win repays five losses).

BUY : RSI <= 20 and close <= lower band  (variant 'touch'), or closes back inside after being outside ('cross')
SELL: RSI >= 80 and close >= upper band  / mirror
SL = k * ATR(14); TP = 5 * SL. Costs: 0.125 half-spread + 0.05 slippage per side. Timeframes: M5, M15, H1.
Break-even hit rate at 5:1 is 16.7% before costs. Reported in R (risk units) so account size does not matter.
"""
import sys; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.indicators import atr as atr_f, bollinger_bands, rsi as rsi_f
HALF, SLIP, RR = 0.125, 0.05, 5.0
df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
m5 = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]


def tf(rule):
    if rule == '5min': return m5
    g = m5.resample(rule, label='left', closed='left')
    o = g.agg({'open': 'first', 'high': 'max', 'low': 'min', 'close': 'last'}); o['n'] = g['close'].count()
    return o[o.n >= {'15min': 3, '1h': 12}[rule]].drop(columns='n').dropna()


def run(d, k, variant, cut):
    c, h, l, o = (d[x].to_numpy() for x in ('close', 'high', 'low', 'open'))
    u, m, lo = bollinger_bands(d.close, 20, 2.0)
    r = rsi_f(d.close, 14).to_numpy(); a = atr_f(d, 14).to_numpy(); u, lo = u.to_numpy(), lo.to_numpy()
    if variant == 'touch':
        buy = (r <= 20) & (c <= lo); sell = (r >= 80) & (c >= u)
    else:
        pc = np.roll(c, 1); pl = np.roll(lo, 1); pu = np.roll(u, 1); pr = np.roll(r, 1)
        buy = (pc < pl) & (c >= lo) & (np.minimum(r, pr) <= 20); sell = (pc > pu) & (c <= u) & (np.maximum(r, pr) >= 80)
    idx = np.flatnonzero((buy | sell) & np.isfinite(a) & (a > 0)); n = len(c); Rs = []; ts = []; last_exit = -1
    for i in idx:
        if i <= last_exit or i + 1 >= n: continue
        dr = 1 if buy[i] else -1
        e = c[i] + dr * (HALF + SLIP); sl = e - dr * k * a[i]; tp = e + dr * RR * k * a[i]; risk = abs(e - sl)
        res = None
        for j in range(i + 1, min(i + 800, n)):
            hit_sl = (l[j] <= sl) if dr == 1 else (h[j] >= sl)
            hit_tp = (h[j] >= tp) if dr == 1 else (l[j] <= tp)
            if hit_sl: res = (sl - dr * (HALF + SLIP) - e) * dr / risk; last_exit = j; break
            if hit_tp: res = (tp - dr * HALF - e) * dr / risk; last_exit = j; break
        if res is not None: Rs.append(res); ts.append(d.index[i])
    return pd.Series(Rs, index=pd.DatetimeIndex(ts))


print("TF   variant  SL(ATR) | period   trades  win%   avgR   PF   | zero-cost PF (full)")
for rule, name in (('5min', 'M5'), ('15min', 'M15'), ('1h', 'H1')):
    d = tf(rule)
    for variant in ('touch', 'cross'):
        for k in (0.5, 1.0, 1.5, 2.0):
            R = run(d, k, variant, None)
            for lab, s in (('2020-22', R[R.index < '2023-01-01']), ('2023-25', R[R.index >= '2023-01-01'])):
                if len(s) < 5: print(f"{name:<4} {variant:<7} {k:>4}    | {lab} few trades"); continue
                w = s[s > 0].sum(); L = -s[s <= 0].sum()
                print(f"{name:<4} {variant:<7} {k:>4}    | {lab}  {len(s):>5}  {100*(s>0).mean():4.1f}  {s.mean():+.3f}  {w/L if L else 9.99:.2f}")
