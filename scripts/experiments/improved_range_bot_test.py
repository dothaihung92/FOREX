"""Range-scalp + DCA bot gated by LEARNED probabilities instead of the heuristic alert score.

Protocol (to avoid fooling ourselves):
  A) fit models + pick parameters on 2020-08..2022-12, evaluate on 2023-01..2025-08 (never seen)
  B) the reverse: fit + pick on 2023-01..2025-08, evaluate on 2020-08..2022-12
A configuration is only interesting if it makes money out of sample in BOTH directions.

Models (logistic, causal features, see indicator_accuracy_study.py):
  P(break up) / P(break down) for the nearest resistance / support zone  -> replaces the SAP PHA alert
  P(range holds 4h)                                                      -> replaces the range detector
Bot (basket = DCA legs + one hard stop + TP):
  enter only if P(range holds) >= hold_thr AND P(break of the zone being faded) <= adv_thr;
  close the basket if P(adverse break) >= alert_thr; with no basket and P(break) >= alert_thr -> stand down
  until the range is re-confirmed. Total lots are capped (margin realism).
"""
import sys
sys.path.insert(0, '/home/user/FOREX')
sys.path.insert(0, '/home/user/FOREX/scripts/experiments')
from multiprocessing import get_context
from numpy.lib.stride_tricks import sliding_window_view as swv
import numpy as np
import pandas as pd
from range_scalp_dca_test import compute_state, CONTRACT, COST_OZ
from indicator_accuracy_study import auc, fit_logit, predict, FEATS

H = 12
BASE = 100000.0
MAX_TOTAL_LOTS = 15.0           # ~1:100 leverage, half the equity as margin
G = {}


def sig(x):
    return 1 / (1 + np.exp(-np.clip(x, -30, 30)))


def prep(S):
    c, hi, lo = S['c15'], S['hi'], S['lo']
    n = len(c)
    X = dict(n=n, hour=pd.DatetimeIndex(S['end15']).hour.to_numpy())
    fmax = np.full(n, np.nan); fmin = np.full(n, np.nan); c12 = np.full(n, np.nan)
    w = swv(c, H)
    fmax[:n - H] = w[1:].max(1)[:n - H]; fmin[:n - H] = w[1:].min(1)[:n - H]; c12[:n - H] = c[H:]
    h16 = np.full(n, np.nan); l16 = np.full(n, np.nan)
    h16[:n - 16] = swv(hi, 16)[1:].max(1)[:n - 16]; l16[:n - 16] = swv(lo, 16)[1:].min(1)[:n - 16]
    mom4 = np.full(n, np.nan); mom4[4:] = c[4:] - c[:-4]
    X.update(fmax=fmax, fmin=fmin, c12=c12, h16=h16, l16=l16, mom4=mom4,
             sqz=np.clip(S['a5'] / S['a20'], 0.3, 2.0), ok=np.isfinite(S['ahk']) & np.isfinite(S['a15']) & (S['a15'] > 0))
    return X


def brk_block(S, X, d):
    c, a, op, hi, lo, n = S['c15'], S['a15'], S['op'], S['hi'], S['lo'], X['n']
    lvl = S['Rt'] if d == 1 else S['Sb']
    near = S['Rb'] if d == 1 else S['St']
    cnt = S['Rc'] if d == 1 else S['Sc']
    width = (S['Rt'] - S['Rb']) if d == 1 else (S['St'] - S['Sb'])
    dist_atr = (np.maximum(near - c, 0) if d == 1 else np.maximum(c - near, 0)) / a
    press = np.full(n, np.nan)
    if d == 1:
        lab = (X['fmax'] > lvl + 0.5 * a) & (X['c12'] > lvl)
        slope = S['sl_lo'] / a
        a1 = np.where(S['U1'], 1, np.where(S['D1'], -1, 0)); a4 = np.where(S['U4'], 1, np.where(S['D4'], -1, 0))
        press[7:] = (swv(hi, 8) >= (near - 0.3 * a)[7:, None]).sum(1)
    else:
        lab = (X['fmin'] < lvl - 0.5 * a) & (X['c12'] < lvl)
        slope = -S['sl_hi'] / a
        a1 = np.where(S['D1'], 1, np.where(S['U1'], -1, 0)); a4 = np.where(S['D4'], 1, np.where(S['U4'], -1, 0))
        press[7:] = (swv(lo, 8) <= (near + 0.3 * a)[7:, None]).sum(1)
    f = np.column_stack([
        np.clip(dist_atr, 0, 1.5), np.clip(cnt, 0, 8), np.clip(width / a, 0, 6), X['sqz'], np.clip(slope, -1, 1), a1, a4,
        d * (S['rs'] - 50) / 50, S['ad'] / 50, np.clip(d * X['mom4'] / a, -4, 4), press / 8, np.clip(d * (c - op) / a, -3, 3),
        np.clip((S['rmax'] - S['rmin']) / a, 0, 20) / 20, ((X['hour'] >= 7) & (X['hour'] < 17)).astype(float),
        np.clip(np.log(S['ahk'] / a), -1, 3)])
    valid = X['ok'] & np.isfinite(lvl) & np.isfinite(f).all(1) & (np.arange(n) > 20)
    return f, lab, valid, dist_atr


def range_block(S, X):
    c, a, n = S['c15'], S['a15'], X['n']
    Rt, Rb, Sb, St = S['Rt'], S['Rb'], S['Sb'], S['St']
    Wd = (Rb - St) / S['ahk']
    cand = X['ok'] & np.isfinite(Rt) & np.isfinite(Sb) & (S['rmax'] <= Rt) & (S['rmin'] >= Sb) & (Wd > 0.5) & (Wd < 6) & (np.arange(n) > 20)
    lab = (X['h16'] <= Rt + 0.5 * a) & (X['l16'] >= Sb - 0.5 * a)
    posn = (c - St) / np.where(Rb - St > 0, Rb - St, np.nan)
    f = np.column_stack([S['ad'] / 50, np.clip(Wd, 0, 6), np.clip(S['Rc'], 0, 8), np.clip(S['Sc'], 0, 8), X['sqz'],
                         np.abs(S['rs'] - 50) / 50, np.clip(posn, -0.5, 1.5), ((S['U1'] & S['U4']) | (S['D1'] & S['D4'])).astype(float),
                         np.clip((S['rmax'] - S['rmin']) / a, 0, 20) / 20, np.clip(np.log(S['ahk'] / a), -1, 3),
                         ((X['hour'] >= 7) & (X['hour'] < 17)).astype(float)])
    return f, lab, cand & np.isfinite(f).all(1)


def fit_scores(S, X, train_k):
    """train_k: boolean mask over M15 bars used for fitting. Returns eff. break probs, hold prob, thresholds."""
    n = X['n']
    out = {}
    rows_f, rows_y, blocks = [], [], {}
    for d in (1, -1):
        f, lab, valid, dist = brk_block(S, X, d)
        blocks[d] = (f, valid, dist)
        m = valid & (dist <= 1.5) & np.isfinite(X['fmax']) & np.isfinite(X['c12']) & train_k
        rows_f.append(f[m]); rows_y.append(lab[m])
    F, Y = np.vstack(rows_f), np.concatenate(rows_y).astype(float)
    mu, sd = F.mean(0), np.where(F.std(0) == 0, 1, F.std(0))
    w = fit_logit((F - mu) / sd, Y)
    pool = []
    for d in (1, -1):
        f, valid, dist = blocks[d]
        p = np.full(n, np.nan)
        p[valid] = sig(predict(w, (f[valid] - mu) / sd))
        eff = np.where(valid & (dist <= 1.0), p, 0.0)
        out['pb_up' if d == 1 else 'pb_dn'] = eff
        pool.append(p[valid & (dist <= 1.0) & train_k])
    pool = np.concatenate(pool)
    out['brk_q'] = {q: float(np.quantile(pool, q)) for q in (0.5, 0.6, 0.7, 0.8, 0.9)}
    f, lab, cand = range_block(S, X)
    mt = cand & np.isfinite(X['h16']) & train_k
    mu2, sd2 = f[mt].mean(0), np.where(f[mt].std(0) == 0, 1, f[mt].std(0))
    w2 = fit_logit((f[mt] - mu2) / sd2, lab[mt].astype(float))
    ph = np.full(n, np.nan)
    ph[cand] = sig(predict(w2, (f[cand] - mu2) / sd2))
    out['ph'] = ph
    out['hold_q'] = {q: float(np.quantile(ph[cand & train_k], q)) for q in (0.3, 0.5, 0.75)}
    return out


def simulate2(P, i0, i1):
    """P: dict(mode,'new'|'old', legs, step, tp, hold_thr, adv_thr, alert_thr, maxloss)"""
    g = G
    O, Hh, L, C, ki = g['O'], g['H'], g['L'], g['C'], g['ki']
    S, sc = g['S'], g['sc']
    st, rng, a15, Rb, Rt, Sb, St = S['st'], S['rng'], S['a15'], S['Rb'], S['Rt'], S['Sb'], S['St']
    pbu, pbd, ph = sc['pb_up'], sc['pb_dn'], sc['ph']
    new = P['mode'] == 'new'
    legs, step_atr, tp_atr = P['legs'], P['step'], P['tp']
    maxloss = P.get('maxloss', 10.0)
    t5 = g['t5']

    def blocked(k):
        return max(pbu[k], pbd[k]) >= P['alert_thr'] if new else abs(st[k]) in (2, 3, 5)

    def range_ok(k):
        return (ph[k] >= P['hold_thr']) if new else bool(rng[k])

    bk = None
    stopped, clean, last_k = False, 0, -1
    realized, peak, mdd = 0.0, 0.0, 0.0
    res = []

    def close_basket(i, px, why):
        nonlocal bk, realized
        d = bk['d']
        tot = sum(l for p, l in bk['legs'])
        pnl = sum(l * d * (px - p) * CONTRACT for p, l in bk['legs']) - tot * COST_OZ * CONTRACT
        realized += pnl
        res.append((t5[bk['i0']], pnl, why, len(bk['legs']), tot))
        bk = None

    for i in range(i0, i1):
        k = ki[i]
        if k < 120:
            continue
        newbar = k != last_k
        last_k = k
        if bk:
            d = bk['d']
            while bk['next'] < len(bk['plan']) and ((L[i] <= bk['plan'][bk['next']]) if d == 1 else (Hh[i] >= bk['plan'][bk['next']])):
                px = bk['plan'][bk['next']]
                px = min(px, O[i]) if d == 1 else max(px, O[i])
                bk['legs'].append((px, bk['lot']))
                bk['next'] += 1
                tl = sum(l for p, l in bk['legs'])
                bk['tp'] = sum(p * l for p, l in bk['legs']) / tl + d * bk['tpd']
            if (L[i] <= bk['sl']) if d == 1 else (Hh[i] >= bk['sl']):
                close_basket(i, min(bk['sl'], O[i]) if d == 1 else max(bk['sl'], O[i]), 'hard_sl')
            elif (Hh[i] >= bk['tp']) if d == 1 else (L[i] <= bk['tp']):
                close_basket(i, bk['tp'], 'tp')
            elif newbar:
                if new:
                    adverse = (pbd[k] if d == 1 else pbu[k]) >= P['alert_thr']
                else:
                    adverse = (st[k] < 0 and abs(st[k]) in (2, 3, 5)) if d == 1 else (st[k] > 0 and abs(st[k]) in (2, 3, 5))
                if adverse:
                    close_basket(i, C[i], 'alert_exit')
        fl = sum(l * bk['d'] * (C[i] - p) * CONTRACT for p, l in bk['legs']) if bk else 0.0
        eq = realized + fl
        peak = max(peak, eq)
        mdd = min(mdd, (eq - peak) / BASE)
        if newbar:
            if blocked(k) and not bk:
                stopped, clean = True, 0
            elif stopped:
                clean = clean + 1 if (range_ok(k) and not blocked(k)) else 0
                if clean >= 8:
                    stopped = False
        if bk or stopped or not range_ok(k) or blocked(k) or np.isnan(Rb[k]) or np.isnan(Sb[k]):
            continue
        W = Rb[k] - St[k]
        atrc = a15[k]
        d = 0
        if C[i] > O[i] and C[i] - St[k] <= 0.3 * W: d = 1
        elif C[i] < O[i] and Rb[k] - C[i] <= 0.3 * W: d = -1
        if d == 0:
            continue
        if new and ((pbd[k] if d == 1 else pbu[k]) > P['adv_thr']):
            continue
        p0 = C[i]
        sl = (Sb[k] - 0.5 * atrc) if d == 1 else (Rt[k] + 0.5 * atrc)
        if d * (p0 - sl) < 1.0 * atrc:
            continue
        stp = step_atr * atrc
        plan = [p0 - d * stp * j for j in range(1, legs) if d * (p0 - d * stp * j - sl) > 0.2 * atrc]
        dist = d * (p0 - sl) + sum(d * (p - sl) for p in plan)
        lot = np.floor(BASE * maxloss / 100 / (CONTRACT * dist) * 100) / 100
        lot = min(lot, np.floor(MAX_TOTAL_LOTS / (1 + len(plan)) * 100) / 100)
        if lot < 0.01:
            continue
        tpd = P['tp_usd'] if P.get('tp_usd') else tp_atr * atrc      # absolute $/oz target overrides the ATR multiple
        bk = dict(d=d, legs=[(p0, lot)], plan=plan, next=0, lot=lot, sl=sl, tpd=tpd, tp=p0 + d * tpd, i0=i)
    if bk:
        close_basket(i1 - 1, C[i1 - 1], 'end')
    B = pd.DataFrame(res, columns=['t', 'pnl', 'why', 'legs', 'lots'])
    if B.empty:
        return dict(n=0, net=0.0, pf=0.0, mdd=0.0, win=0.0, worst=0.0, why={})
    w, lo_ = B[B.pnl > 0].pnl.sum(), -B[B.pnl <= 0].pnl.sum()
    return dict(n=len(B), net=B.pnl.sum(), pf=(w / lo_ if lo_ else 9.99), mdd=mdd * 100, win=100 * (B.pnl > 0).mean(),
                worst=B.pnl.min(), why={k: (int(v), round(float(B[B.why == k].pnl.sum()))) for k, v in B.why.value_counts().items()})


def _job(args):
    return simulate2(*args)


def fmt(r):
    return (f"{r['n']:>4} baskets | win {r['win']:4.1f}% | PF {r['pf']:.2f} | net ${r['net']:+9,.0f} ({r['net']/BASE*100:+5.1f}%) | "
            f"maxDD {r['mdd']:6.1f}% | worst ${r['worst']:+8,.0f} | {r['why']}")


def protocol(name, S, X, train_rng, test_rng):
    t5 = G['t5']
    k_end = S['end15']
    tr_k = (k_end >= train_rng[0]) & (k_end < train_rng[1])
    G['sc'] = fit_scores(S, X, tr_k)
    sc = G['sc']
    i_tr = (int(np.searchsorted(t5, train_rng[0])), int(np.searchsorted(t5, train_rng[1])))
    i_te = (int(np.searchsorted(t5, test_rng[0])), int(np.searchsorted(t5, test_rng[1])))
    grid = []
    for hq in (0.5, 0.75):
        for aq in (0.5, 0.7):
            for xq in (0.8, 0.9):
                for tp in (0.4, 0.7):
                    for stp in (0.5, 1.0):
                        for lg in (2, 4):
                            grid.append(dict(mode='new', legs=lg, step=stp, tp=tp, hold_thr=sc['hold_q'][hq] if hq in sc['hold_q'] else sc['hold_q'][0.5],
                                             adv_thr=sc['brk_q'][aq], alert_thr=sc['brk_q'][xq], hq=hq, aq=aq, xq=xq))
    pool = get_context('fork').Pool(4)      # forked AFTER the scores exist, so workers see them
    print(f"\n######## {name}: fit+select on {str(train_rng[0])[:7]}..{str(train_rng[1])[:7]}, test on {str(test_rng[0])[:7]}..{str(test_rng[1])[:7]} ({len(grid)} configs)", flush=True)
    tr_res = pool.map(_job, [(P, *i_tr) for P in grid])
    score = [(r['net'] / BASE * 100) / max(abs(r['mdd']), 1.0) if r['n'] >= 60 else -9e9 for r in tr_res]
    order = np.argsort(score)[::-1]
    print("  top-5 configs by TRAIN return/drawdown, and how they did on the unseen period:")
    top = order[:5]
    te_res = pool.map(_job, [(grid[j], *i_te) for j in top])
    for rank, (j, r_te) in enumerate(zip(top, te_res)):
        P = grid[j]
        print(f"  #{rank+1} legs={P['legs']} step={P['step']} tp={P['tp']} hold>=q{P['hq']} adv<=q{P['aq']} alert>=q{P['xq']}")
        print(f"      TRAIN {fmt(tr_res[j])}")
        print(f"      TEST  {fmt(r_te)}")
    # also: how many of ALL configs make money on the unseen period? (not used for selection)
    all_te = pool.map(_job, [(P, *i_te) for P in grid])
    pos = sum(1 for r in all_te if r['net'] > 0)
    print(f"  (information only) configs profitable on the UNSEEN period: {pos}/{len(grid)}; best {max(r['net'] for r in all_te):+,.0f}, "
          f"median {np.median([r['net'] for r in all_te]):+,.0f}")
    base = dict(mode='old', legs=4, step=0.5, tp=0.5)
    b_tr, b_te = pool.map(_job, [(base, *i_tr), (base, *i_te)])
    print(f"  OLD heuristic bot (lot-capped)  TRAIN {fmt(b_tr)}\n                                  TEST  {fmt(b_te)}")
    pool.close(); pool.join()


def main():
    df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv')
    df['time'] = pd.to_datetime(df['time'], utc=True)
    m5 = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
    print("computing state...", flush=True)
    S = compute_state(m5)
    X = prep(S)
    t5 = m5.index.tz_convert(None).to_numpy()
    G.update(O=m5.open.to_numpy(), H=m5.high.to_numpy(), L=m5.low.to_numpy(), C=m5.close.to_numpy(), t5=t5, S=S,
             ki=np.searchsorted(S['end15'], t5 + np.timedelta64(5, 'm'), side='right') - 1)
    d = lambda s: np.datetime64(s)
    A = (d('2020-08-01'), d('2023-01-01')); B = (d('2023-01-01'), d('2025-09-01'))
    protocol("A", S, X, A, B)
    protocol("B (reverse)", S, X, B, A)


if __name__ == '__main__':
    main()
