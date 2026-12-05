"""Sweep absolute take-profit targets ($3..$10 per oz) for the range-scalp + DCA bot.

Same two-way out-of-sample protocol as improved_range_bot_test.py: for each TP the other parameters are chosen on
one period and judged on the unseen one (A: fit 2020-22 -> test 2023-25; B: fit 2023-25 -> test 2020-22).
Costs: 0.30 $/oz per leg. Basket stop sized to lose 10% at the stop, total lots capped.
"""
import sys
sys.path.insert(0, '/home/user/FOREX'); sys.path.insert(0, '/home/user/FOREX/scripts/experiments')
from multiprocessing import get_context
import numpy as np
import pandas as pd
import improved_range_bot_test as M
from range_scalp_dca_test import compute_state

TPS = [3, 4, 5, 6, 7, 8, 9, 10]


def configs(sc, tp):
    out = []
    for hq in (0.5, 0.75):
        for xq in (0.8, 0.9):
            for lg, stp in ((1, 0.5), (2, 0.5), (2, 1.0), (4, 0.5), (4, 1.0)):
                out.append(dict(mode='new', legs=lg, step=stp, tp=0.5, tp_usd=float(tp), hold_thr=sc['hold_q'][hq],
                                adv_thr=sc['brk_q'][0.7], alert_thr=sc['brk_q'][xq], hq=hq, xq=xq))
    return out


def run(name, S, X, tr_rng, te_rng):
    t5, k_end = M.G['t5'], S['end15']
    M.G['sc'] = M.fit_scores(S, X, (k_end >= tr_rng[0]) & (k_end < tr_rng[1]))
    sc = M.G['sc']
    i_tr = (int(np.searchsorted(t5, tr_rng[0])), int(np.searchsorted(t5, tr_rng[1])))
    i_te = (int(np.searchsorted(t5, te_rng[0])), int(np.searchsorted(t5, te_rng[1])))
    pool = get_context('fork').Pool(4)
    print(f"\n######## {name}: select on {str(tr_rng[0])[:7]}..{str(tr_rng[1])[:7]}, judge on {str(te_rng[0])[:7]}..{str(te_rng[1])[:7]}", flush=True)
    print("  TP$ | chosen on train (legs/step/hold/alert)      | TRAIN net / PF / maxDD         | UNSEEN net / PF / maxDD / win | profitable cfgs unseen")
    summary = []
    for tp in TPS:
        grid = configs(sc, tp)
        tr = pool.map(M._job, [(P, *i_tr) for P in grid])
        te = pool.map(M._job, [(P, *i_te) for P in grid])
        score = [(r['net'] / M.BASE * 100) / max(abs(r['mdd']), 1.0) if r['n'] >= 30 else -9e9 for r in tr]
        j = int(np.argmax(score))
        P, a, b = grid[j], tr[j], te[j]
        npos = sum(r['net'] > 0 for r in te)
        print(f"  {tp:>3} | L{P['legs']} s{P['step']} h{P['hq']} a{P['xq']:<4}                          | "
              f"{a['net']:+9,.0f} / {a['pf']:.2f} / {a['mdd']:6.1f}% | {b['net']:+9,.0f} / {b['pf']:.2f} / {b['mdd']:6.1f}% / {b['win']:4.1f}% ({b['n']} bsk) | {npos}/{len(grid)}", flush=True)
        summary.append((tp, b['net'], npos, len(grid)))
    # baselines at the same TPs: old heuristic gating (4 legs) on the unseen period
    print("  old heuristic gating, 4 legs / step 0.5, UNSEEN period:")
    jobs = [(dict(mode='old', legs=4, step=0.5, tp=0.5, tp_usd=float(tp)), *i_te) for tp in TPS]
    for tp, r in zip(TPS, pool.map(M._job, jobs)):
        print(f"     TP ${tp:>2}: net {r['net']:+9,.0f} PF {r['pf']:.2f} maxDD {r['mdd']:6.1f}% win {r['win']:4.1f}% ({r['n']} baskets) {r['why']}")
    pool.close(); pool.join()


def main():
    df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv')
    df['time'] = pd.to_datetime(df['time'], utc=True)
    m5 = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
    print("computing state...", flush=True)
    S = compute_state(m5)
    X = M.prep(S)
    t5 = m5.index.tz_convert(None).to_numpy()
    M.G.update(O=m5.open.to_numpy(), H=m5.high.to_numpy(), L=m5.low.to_numpy(), C=m5.close.to_numpy(), t5=t5, S=S,
               ki=np.searchsorted(S['end15'], t5 + np.timedelta64(5, 'm'), side='right') - 1)
    d = np.datetime64
    A, B = (d('2020-08-01'), d('2023-01-01')), (d('2023-01-01'), d('2025-09-01'))
    run("A", S, X, A, B)
    run("B (reverse)", S, X, B, A)


if __name__ == '__main__':
    main()
