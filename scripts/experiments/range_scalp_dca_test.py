"""Range scalping + DCA with an alert-based exit, on 5 years of real XAUUSD M5 data.

Rules under test (user's design):
  * Trade only while price is in a sideways range between a support and a resistance zone.
  * Scalp inside the range; add DCA legs against the position (capped); close the WHOLE basket at TP.
  * One hard stop for the basket, sized so a full basket loses `MAXLOSS_PCT` of base equity at the stop.
  * If a basket is still open when a "SAP PHA" / "DA PHA" alert fires against it -> close it.
  * If no basket is open and such an alert fires -> the bot stands down until the range is re-confirmed.

The zones/score/alerts replicate pine/gold_sr_breakout.pine and mql5/GoldSR_Breakout.mq5 and are CAUSAL
(only bars already closed at decision time). The CSV has no volume, so the volume point is dropped and the
score is out of 6 (NEAR >= 4, READY >= 5).

Part 1 measures how accurate the indicator is (range holds? do READY alerts precede real breakouts?).
Part 2 runs the bot, with variants.
"""
import sys
sys.path.insert(0, '/home/user/FOREX')
import numpy as np
import pandas as pd

from gold_bot.ai_trader.context import resample_complete
from gold_bot.indicators import adx, atr, ema, rsi

L_PIV, ZONE_W, MIN_TOUCH, MAX_LEVELS = 5, 0.5, 2, 150
PROX_ATR, BRK_BUF = 0.6, 0.15
NEAR_SCORE, READY_SCORE = 4, 5
RANGE_BARS, ADX_MAX, W_MIN, W_MAX = 16, 25.0, 1.0, 5.0     # containment bars (M15), ADX cap, width in H1-ATRs
CONTRACT = 100.0
COST_OZ = 0.30                                              # spread 0.25 + slippage 0.05 per oz per leg


def tf_frame(m5, rule, per):
    f = resample_complete(m5, rule, per)
    f['end'] = (f.index + pd.Timedelta(rule)).tz_convert(None)     # naive UTC -> real datetime64 arrays
    return f


def pivot_events(f, L):
    h, l, end = f.high.to_numpy(), f.low.to_numpy(), f['end'].to_numpy()
    ev = []
    for j in range(L, len(f) - L):
        if h[j] > h[j + 1:j + L + 1].max() and h[j] >= h[j - L:j].max():
            ev.append((end[j + L], h[j]))
        if l[j] < l[j + 1:j + L + 1].min() and l[j] <= l[j - L:j].min():
            ev.append((end[j + L], l[j]))
    return ev


def build_zones(levels, tol):
    lv = sorted(levels)
    zones = []
    if not lv:
        return zones

    def add(lo, hi, cnt):
        if cnt >= MIN_TOUCH:
            mid, half = (lo + hi) / 2, max((hi - lo) / 2, tol * 0.25)
            zones.append((mid - half, mid + half, cnt))
    lo = hi = lv[0]
    cnt = 1
    for p in lv[1:]:
        if p - lo <= tol:
            hi = p
            cnt += 1
        else:
            add(lo, hi, cnt)
            lo = hi = p
            cnt = 1
    add(lo, hi, cnt)
    return zones


def near_res(zones, px):
    best, z = 1e18, None
    for zz in zones:
        if zz[1] > px and zz[1] - px < best:
            best, z = zz[1] - px, zz
    return z


def near_sup(zones, px):
    best, z = 1e18, None
    for zz in zones:
        if zz[0] < px and px - zz[0] < best:
            best, z = px - zz[0], zz
    return z


def slope8(y):
    out = np.full(len(y), np.nan)
    if len(y) >= 8:
        c = np.correlate(y, np.arange(8, dtype=float), 'valid')
        s = y_sum = np.convolve(y, np.ones(8), 'valid')
        out[7:] = (8 * c - 28 * s) / 336.0
    return out


def compute_state(m5):
    m15, h1, h4 = tf_frame(m5, '15min', 3), tf_frame(m5, '1h', 12), tf_frame(m5, '4h', 48)
    a15, a5, a20 = atr(m15, 14).to_numpy(), atr(m15, 5).to_numpy(), atr(m15, 20).to_numpy()
    rs, ad = rsi(m15.close, 14).to_numpy(), adx(m15, 14).to_numpy()
    c15, hi15, lo15 = m15.close.to_numpy(), m15.high.to_numpy(), m15.low.to_numpy()
    sl_lo, sl_hi = slope8(lo15), slope8(hi15)
    rmax = pd.Series(hi15).rolling(RANGE_BARS).max().to_numpy()
    rmin = pd.Series(lo15).rolling(RANGE_BARS).min().to_numpy()
    end15 = m15['end'].to_numpy()

    def aligned(f):
        return np.searchsorted(f['end'].to_numpy(), end15, side='right') - 1
    i1, i4 = aligned(h1), aligned(h4)
    ah1 = atr(h1, 14).to_numpy()
    e50h, e100h, ch = ema(h1.close, 50).to_numpy(), ema(h1.close, 100).to_numpy(), h1.close.to_numpy()
    e50f, e100f, cf = ema(h4.close, 50).to_numpy(), ema(h4.close, 100).to_numpy(), h4.close.to_numpy()

    ev = sorted(pivot_events(h1, L_PIV) + pivot_events(h4, L_PIV), key=lambda x: x[0])
    n = len(m15)
    st = np.zeros(n, dtype=int)
    Rb = np.full(n, np.nan); Rt = np.full(n, np.nan); Sb = np.full(n, np.nan); St = np.full(n, np.nan)
    rng = np.zeros(n, dtype=bool)
    Rc = np.zeros(n); Sc = np.zeros(n); ahk = np.full(n, np.nan)
    U1 = np.zeros(n, bool); D1 = np.zeros(n, bool); U4 = np.zeros(n, bool); D4 = np.zeros(n, bool)
    levels, seen, ptr, zones = [], set(), 0, []
    upK = dnK = -10 ** 9
    upLvl = dnLvl = 0.0
    prev_ready = 0
    for k in range(2, n):
        if i1[k] < 110 or i4[k] < 110 or np.isnan(a15[k]) or np.isnan(a20[k]):
            continue
        dirty = False
        while ptr < len(ev) and ev[ptr][0] <= end15[k]:
            p = ev[ptr][1]
            ptr += 1
            if p not in seen:
                levels.append(p); seen.add(p); dirty = True
                if len(levels) > MAX_LEVELS:
                    seen.discard(levels.pop(0))
        if dirty or k % 4 == 0:
            zones = build_zones(levels, ZONE_W * ah1[i1[k]])
        c1, c2, atrc = c15[k], c15[k - 1], a15[k]
        R, S = near_res(zones, c1), near_sup(zones, c1)
        Rp, Sp = near_res(zones, c2), near_sup(zones, c2)
        up1 = ch[i1[k]] > e50h[i1[k]] > e100h[i1[k]]; dn1 = ch[i1[k]] < e50h[i1[k]] < e100h[i1[k]]
        up4 = cf[i4[k]] > e50f[i4[k]] > e100f[i4[k]]; dn4 = cf[i4[k]] < e50f[i4[k]] < e100f[i4[k]]
        squeeze = a5[k] < 0.75 * a20[k]
        upProx = R is not None and max(R[0] - c1, 0) <= PROX_ATR * atrc
        dnProx = S is not None and max(c1 - S[1], 0) <= PROX_ATR * atrc
        sUp = int(upProx) + int(squeeze) + int(sl_lo[k] > 0) + int(up1) + int(up4) + int(55 <= rs[k] <= 70)
        sDn = int(dnProx) + int(squeeze) + int(sl_hi[k] < 0) + int(dn1) + int(dn4) + int(30 <= rs[k] <= 45)
        readyUp, readyDn = upProx and sUp >= READY_SCORE, dnProx and sDn >= READY_SCORE
        nearUp = upProx and NEAR_SCORE <= sUp < READY_SCORE
        nearDn = dnProx and NEAR_SCORE <= sDn < READY_SCORE
        brkUp = Rp is not None and c1 > Rp[1] + BRK_BUF * atrc and c2 <= Rp[1]
        brkDn = Sp is not None and c1 < Sp[0] - BRK_BUF * atrc and c2 >= Sp[0]
        if brkUp: upK, upLvl = k, Rp[1]
        if brkDn: dnK, dnLvl = k, Sp[0]
        fakeUp = k > upK and k - upK <= 3 and c1 < upLvl
        fakeDn = k > dnK and k - dnK <= 3 and c1 > dnLvl
        upAct = (k - upK) <= 3 and not fakeUp
        dnAct = (k - dnK) <= 3 and not fakeDn
        if fakeUp: upK = -10 ** 9
        if fakeDn: dnK = -10 ** 9
        s = 0
        if brkUp: s = 3
        elif brkDn: s = -3
        elif fakeUp: s = 4
        elif fakeDn: s = -4
        elif upAct: s = 5
        elif dnAct: s = -5
        elif readyUp: s = 2
        elif readyDn: s = -2
        elif nearUp: s = 1
        elif nearDn: s = -1
        st[k] = s
        ahk[k] = ah1[i1[k]]
        U1[k], D1[k], U4[k], D4[k] = up1, dn1, up4, dn4
        if R is not None: Rc[k] = R[2]
        if S is not None: Sc[k] = S[2]
        if R is not None: Rb[k], Rt[k] = R[0], R[1]
        if S is not None: Sb[k], St[k] = S[0], S[1]
        if R is not None and S is not None:
            W = R[0] - S[1]
            ah = ah1[i1[k]]
            rng[k] = (W_MIN * ah <= W <= W_MAX * ah and rmax[k] <= R[1] and rmin[k] >= S[0] and ad[k] < ADX_MAX)
    return dict(m15=m15, st=st, Rb=Rb, Rt=Rt, Sb=Sb, St=St, rng=rng, a15=a15, c15=c15, hi=hi15, lo=lo15, end15=end15,
                a5=a5, a20=a20, rs=rs, ad=ad, sl_lo=sl_lo, sl_hi=sl_hi, rmax=rmax, rmin=rmin, Rc=Rc, Sc=Sc, ahk=ahk,
                U1=U1, D1=D1, U4=U4, D4=D4, op=m15.open.to_numpy())


def indicator_accuracy(S):
    st, Rt, Sb, a, c, hi, lo, rng = S['st'], S['Rt'], S['Sb'], S['a15'], S['c15'], S['hi'], S['lo'], S['rng']
    n = len(st)
    print("\n=== PART 1: how accurate is the indicator? (M15, 5 years, causal) ===")
    # --- READY alerts -> what happened in the next 12 M15 bars (3 hours)?
    res = {'up': [0, 0, 0], 'down': [0, 0, 0]}          # true break / fake / no break
    for k in range(2, n - 13):
        if abs(st[k]) != 2 or st[k - 1] == st[k]:
            continue
        up = st[k] > 0
        lvl = Rt[k] if up else Sb[k]
        if np.isnan(lvl):
            continue
        fut = c[k + 1:k + 13]
        beyond = (fut > lvl + 0.5 * a[k]) if up else (fut < lvl - 0.5 * a[k])
        touched = ((fut > lvl) if up else (fut < lvl)).any()
        held = (c[k + 12] > lvl) if up else (c[k + 12] < lvl)
        key = 'up' if up else 'down'
        if beyond.any() and held: res[key][0] += 1
        elif touched: res[key][1] += 1
        else: res[key][2] += 1
    for key in res:
        t = sum(res[key])
        if t:
            print(f"  READY {key:<5}: {t:>4} alerts -> true break {100*res[key][0]/t:4.1f}% | "
                  f"broke then fell back {100*res[key][1]/t:4.1f}% | never broke {100*res[key][2]/t:4.1f}%")
    # --- real breakouts: did an alert come first?  A real breakout = close beyond the zone by 0.5 ATR AND still
    #     beyond 8 bars later (defined without using the score).
    real = alerted = ready_before = 0
    for k in range(14, n - 9):
        for up in (True, False):
            lvl = Rt[k - 1] if up else Sb[k - 1]
            if np.isnan(lvl):
                continue
            cond = (c[k] > lvl + 0.5 * a[k] and c[k - 1] <= lvl and c[k + 8] > lvl) if up else \
                   (c[k] < lvl - 0.5 * a[k] and c[k - 1] >= lvl and c[k + 8] < lvl)
            if cond:
                real += 1
                w = st[k - 12:k]
                if ((w == 1) | (w == 2)).any() if up else ((w == -1) | (w == -2)).any(): alerted += 1
                if (w == 2).any() if up else (w == -2).any(): ready_before += 1
    if real:
        print(f"  Real breakouts (held 2h): {real} | preceded by a NEAR/READY alert in prior 3h: "
              f"{100*alerted/real:4.1f}% | by a READY alert: {100*ready_before/real:4.1f}%")
    # --- range episodes: does the range hold afterwards?
    ep = hold16 = hold48 = 0
    for k in range(2, n - 49):
        if rng[k] and not rng[k - 1]:
            ep += 1
            tolr = 0.5 * a[k]
            top, bot = S['Rt'][k] + tolr, S['Sb'][k] - tolr
            if hi[k + 1:k + 17].max() <= top and lo[k + 1:k + 17].min() >= bot: hold16 += 1
            if hi[k + 1:k + 49].max() <= top and lo[k + 1:k + 49].min() >= bot: hold48 += 1
    print(f"  Range detected {rng.sum()/n*100:4.1f}% of the time in {ep} episodes. Price stayed inside the range "
          f"(+0.5 ATR) for the next 4h in {100*hold16/max(ep,1):4.1f}% of episodes, next 12h in {100*hold48/max(ep,1):4.1f}%")


def simulate(m5, S, legs=4, step_atr=0.5, tp_atr=0.5, sl_buf=0.5, maxloss_pct=10.0, base=100000.0,
             alert_exit=True, stop_on_near=False, resume_bars=8, entry_zone=0.3, label=''):
    O, H, L, C = (m5[k].to_numpy() for k in ('open', 'high', 'low', 'close'))
    t5 = m5.index.tz_convert(None).to_numpy()
    end5 = t5 + np.timedelta64(5, 'm')
    ki = np.searchsorted(S['end15'], end5, side='right') - 1
    st, rng, a15 = S['st'], S['rng'], S['a15']
    Rb, Rt, Sb, St = S['Rb'], S['Rt'], S['Sb'], S['St']
    n = len(C)
    bk = None
    stopped, clean = False, 0
    realized, peak, mdd = 0.0, 0.0, 0.0
    baskets, last_k = [], -1
    eq_min_floor = 0.0
    blocked_alert = (lambda s: abs(s) in (2, 3, 5) or (stop_on_near and abs(s) == 1))
    start = int(np.searchsorted(ki, 120))

    def close_basket(i, px, reason):
        nonlocal bk, realized
        d = bk['d']
        pnl = sum(l * d * (px - p) * CONTRACT for p, l in bk['legs']) - sum(l for p, l in bk['legs']) * COST_OZ * CONTRACT
        realized += pnl
        baskets.append(dict(t=t5[bk['i0']], hold=i - bk['i0'], d=d, legs=len(bk['legs']), pnl=pnl, why=reason,
                            lots=sum(l for p, l in bk['legs'])))
        bk = None

    for i in range(start, n):
        k = ki[i]
        newbar = k != last_k
        last_k = k
        if bk:
            d = bk['d']
            # adverse-first inside the bar: DCA fills, then hard stop, then take-profit
            while bk['next'] < len(bk['plan']) and ((L[i] <= bk['plan'][bk['next']]) if d == 1 else (H[i] >= bk['plan'][bk['next']])):
                px = bk['plan'][bk['next']]
                px = min(px, O[i]) if d == 1 else max(px, O[i])
                bk['legs'].append((px, bk['lot']))
                bk['next'] += 1
                tl = sum(l for p, l in bk['legs'])
                avg = sum(p * l for p, l in bk['legs']) / tl
                bk['tp'] = avg + d * bk['tpd']
            if ((L[i] <= bk['sl']) if d == 1 else (H[i] >= bk['sl'])):
                close_basket(i, min(bk['sl'], O[i]) if d == 1 else max(bk['sl'], O[i]), 'hard_sl')
            elif ((H[i] >= bk['tp']) if d == 1 else (L[i] <= bk['tp'])):
                close_basket(i, bk['tp'], 'tp')
            elif newbar and alert_exit and ((st[k] < 0 and blocked_alert(st[k])) if d == 1 else (st[k] > 0 and blocked_alert(st[k]))):
                close_basket(i, C[i], 'alert_exit')
        # equity / drawdown (mark to market at the close)
        fl = 0.0
        if bk:
            fl = sum(l * bk['d'] * (C[i] - p) * CONTRACT for p, l in bk['legs'])
        eq = realized + fl
        peak = max(peak, eq)
        mdd = min(mdd, (eq - peak) / base)
        if newbar:
            if blocked_alert(st[k]) and not bk:
                stopped, clean = True, 0
            elif stopped:
                clean = clean + 1 if (rng[k] and not blocked_alert(st[k])) else 0
                if clean >= resume_bars:
                    stopped = False
        if bk or stopped or not rng[k] or blocked_alert(st[k]) or np.isnan(Rb[k]) or np.isnan(Sb[k]):
            continue
        W = Rb[k] - St[k]
        atrc = a15[k]
        d = 0
        if C[i] > O[i] and C[i] - St[k] <= entry_zone * W: d = 1
        elif C[i] < O[i] and Rb[k] - C[i] <= entry_zone * W: d = -1
        if d == 0:
            continue
        p0 = C[i]
        sl = (Sb[k] - sl_buf * atrc) if d == 1 else (Rt[k] + sl_buf * atrc)
        if d * (p0 - sl) < 1.0 * atrc:
            continue
        step = step_atr * atrc
        plan = [p0 - d * step * j for j in range(1, legs) if d * (p0 - d * step * j - sl) > 0.2 * atrc]
        dist = d * (p0 - sl) + sum(d * (p - sl) for p in plan)
        lot = np.floor(base * maxloss_pct / 100 / (CONTRACT * dist) * 100) / 100
        if lot < 0.01:
            continue
        bk = dict(d=d, legs=[(p0, lot)], plan=plan, next=0, lot=lot, sl=sl, tpd=tp_atr * atrc, tp=p0 + d * tp_atr * atrc, i0=i)
    if bk:
        close_basket(n - 1, C[-1], 'end')
    B = pd.DataFrame(baskets)
    print(f"\n--- {label} ---")
    if B.empty:
        print("  no baskets")
        return
    w, lo_ = B[B.pnl > 0].pnl.sum(), -B[B.pnl <= 0].pnl.sum()
    print(f"  baskets {len(B)} | win {100*(B.pnl>0).mean():.1f}% | PF {w/lo_ if lo_ else float('inf'):.2f} | net ${B.pnl.sum():+,.0f} "
          f"({B.pnl.sum()/base*100:+.1f}%) | max DD {mdd*100:.1f}% | worst basket ${B.pnl.min():+,.0f} ({B.pnl.min()/base*100:.1f}%)")
    print(f"  exits: " + ", ".join(f"{k} {v} (${B[B.why==k].pnl.sum():+,.0f})" for k, v in B.why.value_counts().items()))
    print(f"  legs used avg {B.legs.mean():.2f}, max lots in one basket {B.lots.max():.2f}, max hold {B.hold.max()*5/60:.1f}h")
    B['yr'] = pd.to_datetime(B.t).dt.year
    print("  by year: " + ", ".join(f"{y}: ${g.pnl.sum():+,.0f}" for y, g in B.groupby('yr')))
    ts = pd.to_datetime(B.t)
    for nm, m in (("2020-22", ts < '2023-01-01'), ("2023-25", ts >= '2023-01-01')):
        g = B[m]
        if len(g):
            print(f"  {nm}: {len(g)} baskets, net ${g.pnl.sum():+,.0f}, worst ${g.pnl.min():+,.0f}")


def main():
    df = pd.read_csv('/home/user/FOREX/data/XAUUSD_M5_real.csv')
    df['time'] = pd.to_datetime(df['time'], utc=True)
    m5 = df.set_index('time').sort_index()[['open', 'high', 'low', 'close']]
    print("computing indicator state (causal)...", flush=True)
    S = compute_state(m5)
    indicator_accuracy(S)
    print("\n=== PART 2: bot on $100,000 (basket stop sized to lose 10% at the stop) ===")
    simulate(m5, S, label="USER RULES: 4 legs, TP 0.5 ATR, exit on adverse READY/BREAK alert, stand down after alert")
    simulate(m5, S, alert_exit=False, label="same but NO alert exit (hard stop only)")
    simulate(m5, S, stop_on_near=True, label="also treat NEAR alert as exit/stand-down")
    simulate(m5, S, maxloss_pct=2.0, label="same rules, basket stop sized to 2% instead of 10%")


if __name__ == '__main__':
    main()
