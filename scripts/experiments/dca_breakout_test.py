"""Backtest DCA + bo loc pha gia (giong logic GoldBot_RSI_BB_Recovery.mq5) tren XAUUSD M5.
Trong nen: gia di nguoc truoc (DCA/SL), sau do moi xet TP (neu nen do co them lenh DCA thi chi tinh TP theo close).
Chi phi $0.35/oz. Lenh goc 0.01, khong chong lot go lo."""
import os, sys, math; sys.path.insert(0, '.')
import numpy as np, pandas as pd
from gold_bot.indicators import bollinger_bands, rsi as rsi_f
COST, STEP = 0.35, 0.01
d = pd.read_csv(os.environ.get('DATA', 'data/XAUUSD_M5_real.csv'), parse_dates=['time']).set_index('time')
o, h, l, c = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); n = len(c)
up, _, lo = bollinger_bands(d.close, 20, 2.0)
pb = ((d.close - lo) / (up - lo)).to_numpy(); r = rsi_f(d.close, 14).to_numpy()
bc = (r <= 20) & (pb <= .2); sc = (r >= 80) & (pb >= .8)
buy = bc & ~np.roll(bc, 1); sel = sc & ~np.roll(sc, 1)
# --- bo loc pha gia ---
pc = d.close.shift()
tr = pd.concat([d.high - d.low, (d.high - pc).abs(), (d.low - pc).abs()], axis=1).max(axis=1)
atr14, atr100 = tr.rolling(14).mean(), tr.rolling(100).mean()
w = lambda s: s.ewm(alpha=1/14, adjust=False).mean()
upm, dnm = d.high.diff(), -d.low.diff()
pdm = upm.where((upm > dnm) & (upm > 0), 0.0); ndm = dnm.where((dnm > upm) & (dnm > 0), 0.0)
pdi, ndi = 100 * w(pdm) / w(tr), 100 * w(ndm) / w(tr)
adx = w(100 * (pdi - ndi).abs() / (pdi + ndi))
c1 = (d.high - d.low) > 2.5 * atr14.shift()
c2 = atr14 > 1.5 * atr100
c3 = (adx > 30) & (adx > adx.shift(3))
c4 = (d.close > d.high.shift().rolling(50).max()) | (d.close < d.low.shift().rolling(50).min())
score = c1.astype(int) + c2.astype(int) + c3.astype(int) + c4.astype(int)
def blocked(min_score=2, cool=15):
    return (score >= min_score).astype(int).rolling(cool, min_periods=1).max().to_numpy() > 0

def run(dca, block=None, adds=3, step=3.0, mult=1.5, tp=3.0, stop=5.0, a=30, b=None, plain=5.0, money=0.0):
    b = b or n - 2
    pnl_all = []; i = a
    while i < b:
        if not (buy[i] or sel[i]) or (block is not None and block[i]): i += 1; continue
        dr = 1 if buy[i] else -1; j = i + 1; first = o[j]
        fills = [(first, 0.01)]; dist = step * adds if dca else 0.0
        sl = first - dr * (dist + stop) if dca else first - dr * plain
        res = None
        while j < n:
            added = False
            adverse = l[j] if dr == 1 else h[j]
            while dca and len(fills) <= adds and (block is None or not block[j - 1]):
                lvl = first - dr * step * len(fills)
                if dr * (adverse - lvl) > 0: break
                lot = math.ceil(fills[-1][1] * mult / STEP - 1e-9) * STEP
                fills.append((lvl, lot)); added = True
            vol = sum(x for _, x in fills); avg = sum(p * x for p, x in fills) / vol
            if dca and money and len(fills) > 1: tgt = avg + dr * min(tp, money / (vol * 100) + COST)
            else: tgt = avg + dr * (tp if dca else plain)
            if dr * (adverse - sl) <= 0: res = sl; break
            best = c[j] if added else (h[j] if dr == 1 else l[j])
            if dr * (best - tgt) >= 0: res = tgt; break
            j += 1
        if res is None: break
        pnl_all.append(sum((dr * (res - p) - COST) * x * 100 for p, x in fills))
        i = j + 1
    p = np.array(pnl_all if pnl_all else [0.0]); eq = np.cumsum(p); dd = (np.maximum.accumulate(np.maximum(eq, 0)) - eq).max()
    return f"chu ky {len(p):4d} | thang {100*(p>0).mean():4.1f}% | lai/lo ${p.sum():8.0f} | sut von max ${dd:6.0f} | chu ky te nhat ${p.min():6.0f}"

mid = n // 2
cases = [("Khong DCA (TP=SL=$5)", False, None), ("Khong DCA + loc pha gia", False, blocked()),
         ("DCA", True, None), ("DCA + loc pha gia", True, blocked()), ("DCA + loc nhe (3 dau hieu)", True, blocked(3, 10))]
for name, dca, blk in cases:
    print(f"{name:<30} {run(dca, blk)}")
    print(f"{'   nua dau / nua sau':<30} {run(dca, blk, b=mid).split('|')[2].strip()}  /  {run(dca, blk, a=mid).split('|')[2].strip()}")
print("\nDo nhay cua nguong loc:")
for ms, cool in ((2, 3), (3, 5), (3, 10), (3, 15), (4, 10)):
    blk = blocked(ms, cool)
    print(f"  >={ms} dau hieu, nghi {cool:2d} nen | chan {100*blk.mean():4.1f}% nen")
    print(f"     khong DCA: {run(False, blk)}")
    print(f"     DCA      : {run(True, blk)}")

print("\nBuoc nhoi theo gia (co loc pha gia mac dinh 3 dau hieu, nghi 10):")
for st in (1.0, 2.0, 3.0):
    print(f"  buoc {st:g} gia: {run(True, blocked(3, 10), step=st)}")

print("\nDa nhoi thi cat het khi ca ro lai >= X USD (buoc 1 gia, co loc):")
for m in (0.0, 0.5, 1.0, 2.0):
    print(f"  X={m:g}: {run(True, blocked(3, 10), step=1.0, money=m)}")

# --- DCA KHONG SL: theo doi equity (ca lo treo), chay khi equity <= 0 (chua tinh stop-out cua san) ---
def run_nosl(capital, money=1.0, step=1.0, adds=3, mult=1.5, tp=3.0, block=None):
    eq = capital; i = 30; cyc = 0; worst = 0.0; longest = 0
    while i < n - 2:
        if not (buy[i] or sel[i]) or (block is not None and block[i]): i += 1; continue
        dr = 1 if buy[i] else -1; j = i + 1; first = o[j]; fills = [(first, 0.01)]
        while j < n:
            adverse = l[j] if dr == 1 else h[j]; added = False
            while len(fills) <= adds and (block is None or not block[j - 1]):
                lvl = first - dr * step * len(fills)
                if dr * (adverse - lvl) > 0: break
                fills.append((lvl, math.ceil(fills[-1][1] * mult / STEP - 1e-9) * STEP)); added = True
            vol = sum(x for _, x in fills); avg = sum(p * x for p, x in fills) / vol
            fl = sum((dr * (adverse - p) - COST) * x * 100 for p, x in fills); worst = min(worst, fl)
            if eq + fl <= 0: return f"CHAY ngay {d.index[j].date()} sau {cyc} chu ky | lo treo ${fl:,.0f}"
            tgt = avg + dr * (min(tp, money / (vol * 100) + COST) if money and len(fills) > 1 else tp)
            if dr * ((c[j] if added else (h[j] if dr == 1 else l[j])) - tgt) >= 0: break
            j += 1
        longest = max(longest, j - i)
        if j >= n: return f"ro cuoi van treo | von ${eq:,.0f} | lo treo sau nhat ${worst:,.0f}"
        eq += sum((dr * (tgt - p) - COST) * x * 100 for p, x in fills); cyc += 1; i = j + 1
    return f"song sot | chu ky {cyc} | von cuoi ${eq:,.0f} | lo treo sau nhat ${worst:,.0f} | treo lau nhat {longest*5/1440:.0f} ngay"
print("\nDCA KHONG SL (buoc 1 gia, nhoi 3, cat khi lai $1, co loc pha gia):")
for cap in (500, 1000, 5000, 10000, 100000):
    print(f"  von ${cap:>7,}: {run_nosl(cap, block=blocked(3, 10))}")
