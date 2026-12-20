"""Thu: model hoc co the LOC bo cac tin hieu RSI+BB hay thua khong?
Moi tin hieu (vung RSI/%B, M5, TP=SL=$5) -> dac trung luc vao lenh -> nhan thang/thua.
Huan luyen 2020-08..2022-12, kiem tra 2023-01..2025-08 (va chieu nguoc lai). Khong nhin truoc tuong lai."""
import sys, os; sys.path.insert(0, '/home/user/FOREX'); sys.path.insert(0, '/home/user/FOREX/scripts/experiments')
import numpy as np, pandas as pd
from indicator_accuracy_study import auc, fit_logit, predict
from gold_bot.indicators import bollinger_bands, rsi as rsi_f
RL, RH, PL, PH = (float(os.environ.get(k, v)) for k, v in (('RSI_LO', 30), ('RSI_HI', 70), ('PB_LO', .3), ('PB_HI', .7)))
COST = 0.35; TP = SL = 5.0
df = pd.read_csv('data/XAUUSD_M5_real.csv'); df['time'] = pd.to_datetime(df['time'], utc=True)
d = df.set_index('time').sort_index(); idx = d.index
o, h, l, c = (d[x].to_numpy() for x in ('open', 'high', 'low', 'close')); n = len(c)
up, mid, lo = bollinger_bands(d.close, 20, 2.0); up, mid, lo = up.to_numpy(), mid.to_numpy(), lo.to_numpy()
pb = (c - lo) / np.where(up - lo > 0, up - lo, np.nan); r = rsi_f(d.close, 14).to_numpy()
tr = np.maximum(h - l, np.maximum(abs(h - np.roll(c, 1)), abs(l - np.roll(c, 1)))); atr = pd.Series(tr).rolling(14).mean().to_numpy()
ema50 = d.close.ewm(span=50).mean().to_numpy(); ema200 = d.close.ewm(span=200).mean().to_numpy()
ret12 = pd.Series(c).diff(12).to_numpy(); rng48 = (pd.Series(h).rolling(48).max() - pd.Series(l).rolling(48).min()).to_numpy()
buyc = (r <= RL) & (pb <= PL); selc = (r >= RH) & (pb >= PH); buy = buyc & ~np.roll(buyc, 1); sel = selc & ~np.roll(selc, 1)
rows = []; i = 250; last = -1
while i < n - 2:
    if i <= last or not (buy[i] or sel[i]): i += 1; continue
    dr = 1 if buy[i] else -1; ent = o[i + 1]; sl = ent - dr * SL; tp = ent + dr * TP; res = None
    for j in range(i + 1, min(i + 4000, n)):
        hs = (l[j] <= sl) if dr == 1 else (h[j] >= sl); ht = (h[j] >= tp) if dr == 1 else (l[j] <= tp)
        if hs: res = 0; break
        if ht: res = 1; break
    if res is None: i += 1; continue
    a = atr[i]; hr = idx[i].hour
    rows.append(dict(t=idx[i], y=res, dr=dr, rsi_x=(r[i] - 50) * dr * -1 / 50, pb_x=(pb[i] - .5) * dr * -1,
        trend=(c[i] - ema200[i]) * dr / a, slope50=(ema50[i] - ema50[i - 20]) * dr / a, mom12=ret12[i] * dr / a,
        vol=a / c[i] * 1e3, rng=rng48[i] / a, hr_sin=np.sin(2 * np.pi * hr / 24), hr_cos=np.cos(2 * np.pi * hr / 24),
        prev=rows[-1]['y'] if rows else 1, prev2=(rows[-1]['y'] + (rows[-2]['y'] if len(rows) > 1 else 1)) if rows else 2, run=0))
    last = j; i = j + 1
T = pd.DataFrame(rows)
F = ['rsi_x', 'pb_x', 'trend', 'slope50', 'mom12', 'vol', 'rng', 'hr_sin', 'hr_cos', 'prev', 'prev2']
T['year'] = T.t.dt.year
print(f"Nguong RSI {RL:g}/{RH:g} %B {PL:g}/{PH:g}: {len(T)} lenh, thang {100*T.y.mean():.1f}% (hoa von sau chi phi ~{100*(SL+COST)/(TP+SL):.1f}%)")
def run(train, test, tag):
    mu, sd = train[F].mean(), train[F].std() + 1e-9
    Xtr = ((train[F] - mu) / sd).to_numpy(); Xte = ((test[F] - mu) / sd).to_numpy()
    w = fit_logit(Xtr, train.y.to_numpy().astype(float)); s = predict(w, Xte); y = test.y.to_numpy()
    print(f"\n[{tag}] train {len(train)} lenh ({100*train.y.mean():.1f}% thang) -> test {len(test)} lenh ({100*y.mean():.1f}% thang), AUC = {auc(y, s):.3f}")
    print("   Giu lai X% lenh co diem CAO nhat | so lenh | ty le thang | EV/lenh ($/oz, sau chi phi) | chuoi thua max")
    for keep in (1.0, 0.7, 0.5, 0.3, 0.2):
        thr = np.quantile(s, 1 - keep); m = s >= thr; yy = y[m]
        wr = yy.mean(); ev = wr * (TP - COST) - (1 - wr) * (SL + COST)
        mx = cur = 0
        for v in yy:
            cur = 0 if v else cur + 1; mx = max(mx, cur)
        print(f"   {int(keep*100):>3}%                              | {m.sum():>7} | {100*wr:6.1f}%     | {ev:+6.3f}                     | {mx}")
a = T[T.t < pd.Timestamp('2023-01-01', tz='UTC')]; b = T[T.t >= pd.Timestamp('2023-01-01', tz='UTC')]
run(a, b, "Hoc 2020-22 -> Thu 2023-25"); run(b, a, "Hoc 2023-25 -> Thu 2020-22 (nguoc)")
