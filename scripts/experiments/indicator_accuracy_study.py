"""Can the breakout / range alerts of the S/R indicator be made more accurate?

Honest protocol: everything is causal; models are FIT on 2020-08..2022-12 and SCORED on 2023-01..2025-08
(never seen). The current heuristic score is scored the same way. If a candidate cannot beat the heuristic
(and the base rate) out of sample, it is not an improvement.

Label for a breakout: with price within 1.5 ATR(M15) below the nearest resistance zone (above the support
zone for the down side), a TRUE break = within the next 12 M15 bars (3 h) a close beyond the level by 0.5 ATR
AND the close 12 bars later still beyond the level.
Label for a range: both zones exist and the last 16 bars were contained; HOLDS = price stays inside the
range (+0.5 ATR) for the next 16 M15 bars (4 h).
"""
import sys
sys.path.insert(0, '/home/user/FOREX')
from numpy.lib.stride_tricks import sliding_window_view as swv
import numpy as np
import pandas as pd
from range_scalp_dca_test import compute_state

H = 12
SPLIT = np.datetime64('2023-01-01')


def auc(y, s):
    y = np.asarray(y, bool)
    r = pd.Series(s).rank().to_numpy()
    n1, n0 = y.sum(), (~y).sum()
    return (r[y].sum() - n1 * (n1 + 1) / 2) / (n1 * n0) if n1 and n0 else float('nan')


def fit_logit(X, y, l2=5.0, iters=30):
    X1 = np.hstack([np.ones((len(X), 1)), X])
    w = np.zeros(X1.shape[1])
    reg = np.eye(len(w)) * l2
    reg[0, 0] = 0
    for _ in range(iters):
        p = 1 / (1 + np.exp(-np.clip(X1 @ w, -30, 30)))
        g = X1.T @ (p - y) + reg @ w
        Hs = X1.T @ (X1 * (p * (1 - p))[:, None]) + reg + 1e-6 * np.eye(len(w))
        step = np.linalg.solve(Hs, g)
        w -= step
        if np.abs(step).max() < 1e-7:
            break
    return w


def predict(w, X):
    return np.hstack([np.ones((len(X), 1)), X]) @ w


def top_precision(y, s, fracs=(0.05, 0.10, 0.20, 0.40)):
    o = np.argsort(-s)
    out = []
    for f in fracs:
        m = max(int(len(s) * f), 1)
        out.append(f"top{int(f*100)}%: {100*y[o[:m]].mean():4.1f}% (recall {100*y[o[:m]].sum()/max(y.sum(),1):4.1f}%)")
    return " | ".join(out)


def main():
    df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv')
    df['time'] = pd.to_datetime(df['time'], utc=True)
    m5 = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
    print("computing state...", flush=True)
    S = compute_state(m5)
    c, hi, lo, op, a = S['c15'], S['hi'], S['lo'], S['op'], S['a15']
    n = len(c)
    end = S['end15']
    hour = pd.DatetimeIndex(end).hour.to_numpy()
    fmax = np.full(n, np.nan); fmin = np.full(n, np.nan); c12 = np.full(n, np.nan)
    w = swv(c, H)
    fmax[:n - H] = w[1:].max(1)[:n - H]
    fmin[:n - H] = w[1:].min(1)[:n - H]
    c12[:n - H] = c[H:]
    hmax16 = np.full(n, np.nan); lmin16 = np.full(n, np.nan)
    w16h, w16l = swv(hi, 16), swv(lo, 16)
    hmax16[:n - 16] = w16h[1:].max(1)[:n - 16]
    lmin16[:n - 16] = w16l[1:].min(1)[:n - 16]
    ok = np.isfinite(S['ahk']) & np.isfinite(a) & (a > 0)
    sqz = np.clip(S['a5'] / S['a20'], 0.3, 2.0)
    mom4 = np.full(n, np.nan); mom4[4:] = c[4:] - c[:-4]

    rows = []
    for d in (1, -1):
        lvl = S['Rt'] if d == 1 else S['Sb']
        near = S['Rb'] if d == 1 else S['St']
        cnt = S['Rc'] if d == 1 else S['Sc']
        width = (S['Rt'] - S['Rb']) if d == 1 else (S['St'] - S['Sb'])
        dist = np.maximum(near - c, 0) if d == 1 else np.maximum(c - near, 0)
        dist_atr = dist / a
        valid = ok & np.isfinite(lvl) & (dist_atr <= 1.5) & np.isfinite(fmax) & (np.arange(n) > 20)
        if d == 1:
            brk = (fmax > lvl + 0.5 * a) & (c12 > lvl)
            slope = S['sl_lo'] / a
            a1, a4 = np.where(S['U1'], 1, np.where(S['D1'], -1, 0)), np.where(S['U4'], 1, np.where(S['D4'], -1, 0))
            ww = swv(hi, 8); press = np.full(n, np.nan); press[7:] = (ww >= (near - 0.3 * a)[7:, None]).sum(1)
        else:
            brk = (fmin < lvl - 0.5 * a) & (c12 < lvl)
            slope = -S['sl_hi'] / a
            a1, a4 = np.where(S['D1'], 1, np.where(S['U1'], -1, 0)), np.where(S['D4'], 1, np.where(S['U4'], -1, 0))
            ww = swv(lo, 8); press = np.full(n, np.nan); press[7:] = (ww <= (near + 0.3 * a)[7:, None]).sum(1)
        feats = np.column_stack([
            dist_atr, np.clip(cnt, 0, 8), np.clip(width / a, 0, 6), sqz, np.clip(slope, -1, 1),
            a1, a4, d * (S['rs'] - 50) / 50, S['ad'] / 50, np.clip(d * mom4 / a, -4, 4), press / 8,
            np.clip(d * (c - op) / a, -3, 3), np.clip((S['rmax'] - S['rmin']) / a, 0, 20) / 20,
            ((hour >= 7) & (hour < 17)).astype(float), np.clip(np.log(S['ahk'] / a), -1, 3)])
        # the CURRENT heuristic (volume point missing), same definition as the indicator
        old = ((dist_atr <= 0.6).astype(int) + (S['a5'] < 0.75 * S['a20']) + (slope > 0) + (a1 == 1) + (a4 == 1) +
               (((S['rs'] >= 55) & (S['rs'] <= 70)) if d == 1 else ((S['rs'] >= 30) & (S['rs'] <= 45))))
        ok2 = valid & np.isfinite(feats).all(1)
        idx = np.flatnonzero(ok2)
        rows.append(pd.DataFrame(feats[idx], columns=FEATS).assign(y=brk[idx], old=np.asarray(old)[idx] * (dist_atr[idx] <= 0.6), d=d, t=end[idx]))
    D = pd.concat(rows).sort_values('t').reset_index(drop=True)
    tr, te = D[D.t < SPLIT].reset_index(drop=True), D[D.t >= SPLIT].reset_index(drop=True)
    print(f"\n=== BREAKOUT PREDICTION ({len(tr):,} train rows / {len(te):,} test rows; positives {tr.y.mean()*100:.1f}% / {te.y.mean()*100:.1f}%) ===")
    print(f"  base rate of a TRUE break when price is within 1.5 ATR of the zone: train {tr.y.mean()*100:.1f}%, test {te.y.mean()*100:.1f}%")
    print(f"  current score AUC: train {auc(tr.y, tr.old):.3f}, test {auc(te.y, te.old):.3f}")
    for thr in (4, 5, 6):
        m = te.old >= thr
        if m.sum():
            print(f"    heuristic score>={thr}: test precision {100*te.y[m].mean():4.1f}% on {m.sum()} rows (recall {100*te.y[m].sum()/te.y.sum():4.1f}%)")
    mu, sd = tr[FEATS].mean(), tr[FEATS].std().replace(0, 1)
    Xtr, Xte = ((tr[FEATS] - mu) / sd).to_numpy(), ((te[FEATS] - mu) / sd).to_numpy()
    wts = fit_logit(Xtr, tr.y.to_numpy().astype(float))
    s_tr, s_te = predict(wts, Xtr), predict(wts, Xte)
    print(f"  LOGISTIC model AUC: train {auc(tr.y, s_tr):.3f}, test {auc(te.y, s_te):.3f}")
    print("  logistic test precision:", top_precision(te.y.to_numpy(), s_te))
    print("  heuristic  test precision:", top_precision(te.y.to_numpy(), te.old.to_numpy() + np.random.default_rng(0).random(len(te)) * 1e-3))
    print("  coefficients (standardised; + means more likely to break):")
    for f, cf in sorted(zip(FEATS, wts[1:]), key=lambda x: -abs(x[1])):
        print(f"      {f:<12} {cf:+.3f}")
    # stability check across the two test years
    for lo_, hi_ in (('2023-01-01', '2024-01-01'), ('2024-01-01', '2025-09-01')):
        m = ((te.t >= np.datetime64(lo_)) & (te.t < np.datetime64(hi_))).to_numpy()
        yv, ov = te.y.to_numpy(), te.old.to_numpy()
        print(f"  test {lo_[:4]}: AUC {auc(yv[m], s_te[m]):.3f} | heuristic AUC {auc(yv[m], ov[m]):.3f} | base {100*yv[m].mean():.1f}%")

    # ---------------- RANGE holds?
    print("\n=== RANGE HOLDING (4h) ===")
    Rt, Rb, Sb, St = S['Rt'], S['Rb'], S['Sb'], S['St']
    cand = ok & np.isfinite(Rt) & np.isfinite(Sb) & np.isfinite(hmax16) & (S['rmax'] <= Rt) & (S['rmin'] >= Sb) & (np.arange(n) > 20)
    Wd = (Rb - St) / S['ahk']
    cand &= (Wd > 0.5) & (Wd < 6)
    holds = (hmax16 <= Rt + 0.5 * a) & (lmin16 >= Sb - 0.5 * a)
    posn = (c - St) / np.where(Rb - St > 0, Rb - St, np.nan)
    rf = np.column_stack([S['ad'] / 50, np.clip(Wd, 0, 6), np.clip(S['Rc'], 0, 8), np.clip(S['Sc'], 0, 8), sqz,
                          np.abs(S['rs'] - 50) / 50, np.clip(posn, -0.5, 1.5), (S['U1'] & S['U4']) | (S['D1'] & S['D4']),
                          np.clip((S['rmax'] - S['rmin']) / a, 0, 20) / 20, np.clip(np.log(S['ahk'] / a), -1, 3),
                          ((hour >= 7) & (hour < 17)).astype(float)])
    RF = ['adx', 'width_h1atr', 'cnt_R', 'cnt_S', 'sqz', 'rsi_extreme', 'pos_in_range', 'trend_aligned', 'rng_w', 'h1_vs_m15', 'session']
    m = cand & np.isfinite(rf).all(1)
    idx = np.flatnonzero(m)
    R = pd.DataFrame(rf[idx], columns=RF).assign(y=holds[idx], t=end[idx], cur=(S['rng'][idx]))
    rtr, rte = R[R.t < SPLIT].reset_index(drop=True), R[R.t >= SPLIT].reset_index(drop=True)
    print(f"  candidates: {len(rtr):,} train / {len(rte):,} test | base hold rate train {rtr.y.mean()*100:.1f}%, test {rte.y.mean()*100:.1f}%")
    cur = rte[rte.cur]
    print(f"  CURRENT rule (ADX<25 + width 1-5 ATR): test hold rate {100*cur.y.mean():.1f}% on {len(cur):,} bars")
    mu2, sd2 = rtr[RF].astype(float).mean(), rtr[RF].astype(float).std().replace(0, 1)
    w2 = fit_logit(((rtr[RF].astype(float) - mu2) / sd2).to_numpy(), rtr.y.to_numpy().astype(float))
    s2 = predict(w2, ((rte[RF].astype(float) - mu2) / sd2).to_numpy())
    print(f"  LOGISTIC AUC test {auc(rte.y, s2):.3f}")
    print("  logistic test hold-rate:", top_precision(rte.y.to_numpy(), s2))
    print("  coefficients:", ", ".join(f"{f} {cf:+.2f}" for f, cf in sorted(zip(RF, w2[1:]), key=lambda x: -abs(x[1]))))


FEATS = ['dist_atr', 'cnt', 'width_atr', 'squeeze', 'slope_dir', 'h1_align', 'h4_align', 'rsi_dir', 'adx',
         'mom4', 'press8', 'body', 'rng_w', 'session', 'h1_vs_m15']

if __name__ == '__main__':
    sys.path.insert(0, '/home/user/FOREX/scripts/experiments')
    main()
