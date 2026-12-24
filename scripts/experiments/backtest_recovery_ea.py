"""Backtest sat logic EA GoldBot_RSI_BB_Recovery.mq5 tren XAUUSD M5 5 nam.
Vao lenh tai open nen ke tiep sau tin hieu (nen dong), chi nen DAU cua vung; 1 vi the; TP=SL=$5; SL truoc neu cung nen.
Lot gap lo: ceil((cum + 0.01*winPerLot)/winPerLot/0.01)*0.01, winPerLot = 100*(TP - spread). Thang -> 0.01.
Ky quy lot*100*px/500 > 90% free margin -> reset ve 0.01 (chap nhan lo)."""
import sys, math; sys.path.insert(0, '/home/user/FOREX')
import numpy as np, pandas as pd
from gold_bot.indicators import bollinger_bands, rsi as rsi_f
SPREAD = float(sys.argv[1]) if len(sys.argv) > 1 else 0.25   # $/oz round-trip spread (vao o ask, thoat o bid)
SLIP = float(sys.argv[2]) if len(sys.argv) > 2 else 0.10     # truot gia/oz tong
CAPITAL = float(__import__('os').environ.get('CAPITAL', 100000));  TP = SL = 5.0; LEV = 500.0; STEP = 0.01; BASE = 0.01
import os
DATA = os.environ.get('DATA', 'data/XAUUSD_M5_real.csv')   # vd: DATA=data/XAUUSD_M1.csv python3 ... (CSV 'time,open,high,low,close' hoac file export MT5 <DATE> <TIME>)
df = pd.read_csv(DATA, sep=None, engine='python')
df.columns = [str(x).strip('<>').lower() for x in df.columns]
if 'time' not in df.columns: raise SystemExit('can cot time')
if 'date' in df.columns: df['time'] = df['date'].astype(str) + ' ' + df['time'].astype(str)
df['time'] = pd.to_datetime(df['time'], utc=True)
d = df.set_index('time').sort_index()
o, h, l, c = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); n = len(c); idx = d.index
up, mid, lo = bollinger_bands(d.close, 20, 2.0); up, lo = up.to_numpy(), lo.to_numpy()
pb = (c - lo) / np.where(up - lo > 0, up - lo, np.nan); r = rsi_f(d.close, 14).to_numpy()
RL, RH, PL, PH = (float(os.environ.get(k, v)) for k, v in (('RSI_LO', 20), ('RSI_HI', 80), ('PB_LO', .2), ('PB_HI', .8)))
buyc = (r <= RL) & (pb <= PL); selc = (r >= RH) & (pb >= PH)
buy = buyc & ~np.roll(buyc, 1); sel = selc & ~np.roll(selc, 1)
REENTRY = os.environ.get('REENTRY', '0') == '1'
MULT = float(os.environ.get('MULT', 0))   # >0: lot ke = lot vua thua x MULT (khong go het lo); 0 = go het lo
cost_oz = SPREAD + SLIP                       # tong chi phi/oz moi lenh
def run(max_lot=None, reset_after=0, start=None, end=None):
    eq = CAPITAL; peak = eq; cum = 0.0; streak = 0; max_lot_used = BASE; max_streak = 0; blocks = 0; maxdd = 0; trades = wins = 0
    prev_lot = BASE; i = 1; ruin = None; yearly = {}; minlot_eq = eq
    lo_i = 30 if start is None else int(np.searchsorted(idx, start)); hi_i = n - 2 if end is None else int(np.searchsorted(idx, end))
    i = lo_i
    while i < hi_i:
        zb = REENTRY and cum > 0 and buyc[i]; zs = REENTRY and cum > 0 and selc[i]   # dang go lo: cho vao theo TRANG THAI vung, khong can nen dau
        if not (buy[i] or sel[i] or zb or zs): i += 1; continue
        dr = 1 if (buy[i] or zb) else -1; ent = o[i + 1]
        win_per_lot = 100 * (TP - SPREAD)
        if cum <= 0: lots = BASE
        elif MULT > 0: lots = max(math.ceil(prev_lot * MULT / STEP - 1e-9) * STEP, prev_lot + STEP)
        else: lots = math.ceil((cum + BASE * win_per_lot) / win_per_lot / STEP - 1e-9) * STEP
        if max_lot: lots = min(lots, max_lot)
        if lots * 100 * ent / LEV > 0.9 * (eq): blocks += 1; cum = 0; streak = 0; lots = BASE
        if lots * 100 * ent / LEV > eq: ruin = idx[i]; break
        sl = ent - dr * SL; tp = ent + dr * TP; res = None; j = i + 1
        while j < min(i + 4000, n):
            hit_sl = (l[j] <= sl) if dr == 1 else (h[j] >= sl); hit_tp = (h[j] >= tp) if dr == 1 else (l[j] <= tp)
            if hit_sl: res = False; break
            if hit_tp: res = True; break
            j += 1
        if res is None: i = j; continue
        pnl_oz = (TP if res else -SL) - cost_oz       # chi phi tru ca 2 truong hop
        prev_lot = lots; pnl = lots * 100 * pnl_oz; eq += pnl; trades += 1; max_lot_used = max(max_lot_used, lots)
        yr = idx[j].year; yearly[yr] = yearly.get(yr, 0) + pnl
        if pnl > 0: wins += 1; cum = 0; streak = 0
        else:
            cum += -pnl; streak += 1; max_streak = max(max_streak, streak)
            if reset_after and streak >= reset_after: cum = 0; streak = 0
        peak = max(peak, eq); maxdd = max(maxdd, (peak - eq) / peak)
        if eq <= 0: ruin = idx[j]; break
        i = j + 1
    return dict(trades=trades, win=100 * wins / max(trades, 1), eq=eq, maxdd=100 * maxdd, max_lot=max_lot_used, max_streak=max_streak, blocks=blocks, ruin=ruin, yearly=yearly)
def show(tag, s):
    ru = f"CHAY {str(s['ruin'])[:10]}" if s['ruin'] is not None else "song sot"
    print(f"{tag:<34} lenh {s['trades']:>4} | thang {s['win']:4.1f}% | von cuoi ${s['eq']:>10,.0f} ({100*(s['eq']/CAPITAL-1):+6.1f}%) | maxDD {s['maxdd']:5.1f}% | lot max {s['max_lot']:6.2f} | chuoi thua max {s['max_streak']:>2} | reset ky quy {s['blocks']} | {ru}")
print(f"He so lot: {'go het lo' if MULT==0 else 'x'+str(MULT)}"); print(f"Nguong: RSI {RL:g}/{RH:g}, %B {PL:g}/{PH:g}, re-entry={REENTRY}")
print(f"Chi phi: spread ${SPREAD} + truot ${SLIP} = ${cost_oz}/oz/lenh. Von ${CAPITAL:,.0f}")
for name, kw in (("Co dinh 0.01 (doi chung)", dict(max_lot=BASE)), ("EA: khong tran lot", {}), ("EA: tran 5 lot", dict(max_lot=5)),
                 ("EA: tran 1 lot", dict(max_lot=1)), ("EA: reset sau 8 thua", dict(reset_after=8))):
    s = run(**kw); show(name, s)
    if name.startswith("EA: khong"): print("   theo nam:", {k: round(v) for k, v in sorted(s['yearly'].items())})
print("\nChia giai doan (EA khong tran lot):")
for a, b in (("2020-08-01", "2023-01-01"), ("2023-01-01", "2025-09-01")):
    show(f"  {a[:4]}-{b[:4]}", run(start=pd.Timestamp(a, tz='UTC'), end=pd.Timestamp(b, tz='UTC')))
