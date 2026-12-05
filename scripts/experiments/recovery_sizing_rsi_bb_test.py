"""RSI 20/80 + Bollinger reversal on M5, TP $5 / SL $5, with RECOVERY lot sizing (martingale-style):
start at 0.01 lot; after a loss the next lot is sized so that ONE win repays all losses since the last win plus
one base-lot profit; after a win go back to 0.01. Real costs (0.175 $/oz per side). 1 lot = 100 oz.
Margin: required margin = lots*100*price/LEVERAGE must fit in equity, else the trade cannot be taken (counted as a
margin block; the sequence resets to 0.01 and the open loss stays booked).
Variants: no cap, or reset to 0.01 after N consecutive losses.
"""
import sys; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.indicators import bollinger_bands, rsi as rsi_f
TP = SL = 5.0; COST = 0.175; WIN_OZ = TP - COST; LOSS_OZ = SL + COST; STEP = 0.01; LEVERAGE = 500.0
df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
d = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
c, h, l = (d[x].to_numpy() for x in ('close', 'high', 'low'))
up, mid, lo = bollinger_bands(d.close, 20, 2.0); up, lo = up.to_numpy(), lo.to_numpy()
pb = (c - lo) / np.where(up - lo > 0, up - lo, np.nan); r = rsi_f(d.close, 14).to_numpy(); n = len(c)
first = lambda x: x & ~np.roll(x, 1)
SIG = {'A rsi20/80 + %B20/80': (first((r <= 20) & (pb <= 0.2)), first((r >= 80) & (pb >= 0.8))),
       'C rsi + 2sigma band ': (first((r <= 20) & (c <= lo)), first((r >= 80) & (c >= up)))}


def outcomes(buy, sell):
    out, last = [], -1
    for i in np.flatnonzero(buy | sell):
        if i <= last or i + 1 >= n: continue
        dr = 1 if buy[i] else -1
        e = c[i] + dr * COST; sl = e - dr * SL; tp = e + dr * TP
        for j in range(i + 1, min(i + 1500, n)):
            if (l[j] <= sl) if dr == 1 else (h[j] >= sl): out.append((d.index[i], c[i], False)); last = j; break
            if (h[j] >= tp) if dr == 1 else (l[j] <= tp): out.append((d.index[i], c[i], True)); last = j; break
    return out


def simulate(seq, capital, cap, mode):
    eq, peak_dd, cum, lots, streak, max_lot, max_streak, blocks = capital, 0.0, 0.0, STEP, 0, STEP, 0, 0
    min_eq, ruin, wins = capital, None, 0
    for t, px, win in seq:
        lot = STEP if mode == 'fixed' else lots
        margin = lot * 100 * px / LEVERAGE
        if margin > eq:                                  # cannot open: reset, count it
            blocks += 1; lots, cum, streak = STEP, 0.0, 0
            lot = STEP
            if STEP * 100 * px / LEVERAGE > eq: ruin = t; break
        max_lot = max(max_lot, lot)
        if win:
            eq += lot * 100 * WIN_OZ; wins += 1; cum = 0.0; lots = STEP; streak = 0
        else:
            loss = lot * 100 * LOSS_OZ; eq -= loss; cum += loss; streak += 1; max_streak = max(max_streak, streak)
            lots = np.ceil((cum + STEP * 100 * WIN_OZ) / (100 * WIN_OZ) / STEP) * STEP
            if cap and streak >= cap: lots, cum, streak = STEP, 0.0, 0     # give up the recovery: accept the loss
        min_eq = min(min_eq, eq)
        if eq <= 0: ruin = t; break
    return dict(n=len(seq), win=100 * wins / max(len(seq), 1), eq=eq, min_eq=min_eq, max_lot=max_lot, max_streak=max_streak, blocks=blocks, ruin=ruin)


def show(tag, s):
    ru = f"RUIN {str(s['ruin'])[:10]}" if s['ruin'] is not None else "survived"
    print(f"    {tag:<22} final ${s['eq']:>12,.0f} | min ${s['min_eq']:>10,.0f} | max lot {s['max_lot']:6.2f} | worst streak {s['max_streak']:>2} | margin blocks {s['blocks']:>3} | {ru}")


for name, (b, s) in SIG.items():
    seq_all = outcomes(b, s)
    print(f"\n#### {name}: {len(seq_all)} sequential trades over 5 years, TP $5 / SL $5")
    for cap_name, capital in (("$500", 500.0), ("$100,000", 100000.0)):
        print(f"  start capital {cap_name}:")
        for per, seq in (("2020-25", seq_all), ("2020-22", [x for x in seq_all if x[0] < pd.Timestamp('2023-01-01', tz='UTC')]),
                         ("2023-25", [x for x in seq_all if x[0] >= pd.Timestamp('2023-01-01', tz='UTC')])):
            print(f"   {per}  (win {100*sum(x[2] for x in seq)/len(seq):.1f}%, {len(seq)} trades)")
            show("fixed 0.01 (control)", simulate(seq, capital, None, 'fixed'))
            show("recovery, no cap", simulate(seq, capital, None, 'rec'))
            show("recovery, reset @6", simulate(seq, capital, 6, 'rec'))
            show("recovery, reset @4", simulate(seq, capital, 4, 'rec'))
