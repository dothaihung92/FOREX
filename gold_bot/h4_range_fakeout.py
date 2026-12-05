"""First-H4-candle range, false-breakout reversal (from the user's VT Markets clip).

1. Range: high/low of the first H4 candle of the New York day (00:00-04:00
   America/New_York). Usable only after it closes; reset every NY day.
2. On M5: a candle whose BODY closes entirely outside the range (condition 1),
   then a candle that closes back inside (condition 2). In the clip the
   re-entry candle is the very next one; `max_wait` allows a looser reading.
3. Enter against the breakout at the re-entry candle's close. Stop at the
   extreme of the breakout move; target = `rr` x stop distance. Several trades
   a day are allowed; one position at a time.

Costs and exits follow the project's convention: half the spread plus slippage
on each side, exits triggered on the side of the book that trades, and a bar
that touches both stop and target books the stop.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np
import pandas as pd


@dataclass
class FakeoutParams:
    rr: float = 2.0
    max_wait: int = 1            # candles allowed between the breakout close and the re-entry close
    min_stop: float = 0.0        # $; skip setups with a smaller stop (0 = as in the clip)
    min_stop_atr: float = 0.0    # same, in M5 ATR
    spread: float = 0.25
    slippage: float = 0.05
    tz: str = "America/New_York"


def find_setups(m5: pd.DataFrame, p: FakeoutParams) -> pd.DataFrame:
    """Every valid setup: (entry bar, direction, stop price), no look-ahead."""
    ny = m5.index.tz_convert(p.tz)
    day = ny.normalize()
    hour = ny.hour
    O, H, L, C = (m5[k].to_numpy(dtype=float) for k in ("open", "high", "low", "close"))
    tr = np.maximum(H - L, np.abs(H - np.roll(C, 1)), np.abs(L - np.roll(C, 1)))
    atr = pd.Series(tr).ewm(alpha=1 / 14, adjust=False).mean().to_numpy()

    out = []
    cur_day, hi, lo = None, None, None
    rng_hi = rng_lo = None
    first_h, first_l = -np.inf, np.inf
    pending = None                 # (direction of breakout, bar index, extreme so far)
    for i in range(len(C)):
        if day[i] != cur_day:      # new NY day: start collecting the first H4 candle
            cur_day, rng_hi, rng_lo, pending = day[i], None, None, None
            first_h, first_l = -np.inf, np.inf
        if hour[i] < 4:
            first_h, first_l = max(first_h, H[i]), min(first_l, L[i])
            continue
        if rng_hi is None:         # the first H4 candle has closed: draw the range
            if not np.isfinite(first_h):
                continue           # no data in 00:00-04:00 NY (e.g. a holiday)
            rng_hi, rng_lo = first_h, first_l
        body_hi, body_lo = max(O[i], C[i]), min(O[i], C[i])
        above, below = body_lo > rng_hi, body_hi < rng_lo      # body ENTIRELY outside

        if pending is not None:
            d, k, ext = pending
            ext = max(ext, H[i]) if d == 1 else min(ext, L[i])
            if rng_lo <= C[i] <= rng_hi:                       # condition 2: closed back inside
                dist = abs(C[i] - ext)
                if dist > 0 and dist >= p.min_stop and dist >= p.min_stop_atr * atr[i]:
                    out.append((i, -d, ext, dist, atr[i]))      # trade against the breakout
                pending = None
                continue
            if (d == 1 and above) or (d == -1 and below):      # breakout still running: wait again
                pending = (d, i, ext)
                continue
            if i - k < p.max_wait:                             # not back yet, still allowed to wait
                pending = (d, k, ext)
                continue
            pending = None                                     # waited too long: no setup
        if above:                                              # condition 1
            pending = (1, i, H[i])
        elif below:
            pending = (-1, i, L[i])
    return pd.DataFrame(out, columns=["bar", "dir", "stop", "dist", "atr"])


def simulate(m5: pd.DataFrame, setups: pd.DataFrame, p: FakeoutParams) -> pd.DataFrame:
    """One position at a time. R = P&L in units of the planned stop distance, after costs."""
    o, h, l, c = (m5[k].to_numpy(dtype=float) for k in ("open", "high", "low", "close"))
    half, slip, n = p.spread / 2, p.slippage, len(c)
    rows, busy = [], -1
    for s in setups.itertuples(index=False):
        i, d = int(s.bar), int(s.dir)
        if i <= busy:
            continue
        entry = c[i] + d * (half + slip)
        sl = s.stop
        tp = c[i] + d * p.rr * s.dist
        px, j = None, i
        for j in range(i + 1, n):
            if d == 1:
                ob, hb, lb = o[j] - half, h[j] - half, l[j] - half
                if ob <= sl: px = ob - slip; break
                if ob >= tp: px = ob; break
                if lb <= sl: px = sl - slip; break
                if hb >= tp: px = tp - slip; break
            else:
                oa, ha, la = o[j] + half, h[j] + half, l[j] + half
                if oa >= sl: px = oa + slip; break
                if oa <= tp: px = oa; break
                if ha >= sl: px = sl + slip; break
                if la <= tp: px = tp + slip; break
        if px is None:
            break
        rows.append((m5.index[i], d, s.dist, d * (px - entry) / s.dist, j))
        busy = j
    return pd.DataFrame(rows, columns=["time", "dir", "stop_usd", "R", "exit_bar"])
