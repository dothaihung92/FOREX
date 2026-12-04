"""Two-sided STOP-order grid, as shown in the user's Facebook clips.

Buy-stop orders are laid above the anchor price and sell-stop orders below
it, `spacing` dollars apart. When price runs, the orders in that direction
fill one after another (lots can grow by tier, e.g. 0.01 -> 0.04 -> 0.14).
The whole basket is closed when its total P&L reaches `target_usd`; a fresh
grid is then laid around the current price. An optional basket stop closes
everything at `-stop_usd`. The clips show no stop.

This is the momentum mirror image of `two_sided_grid.py` (limit orders that
fade moves): this one chases moves. Whipsaws are its enemy - price that
fills buys on the way up and sells on the way down leaves both sides losing.

Bars are walked open -> low -> high -> close for up bars and open -> high ->
low -> close for down bars. Between fills the basket's exposure is constant,
so P&L is linear in price and the exact price where the target is reached is
solved for, not read off a bar extreme.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import pandas as pd

CONTRACT = 100.0


@dataclass
class StopGridParams:
    spacing: float = 1.22
    lots: tuple = (0.01,) * 6 + (0.04,) * 6 + (0.14,) * 6   # per level, nearest first
    target_usd: float = 10.0
    stop_usd: float | None = None
    spread: float = 0.25
    slippage: float = 0.05


@dataclass
class Basket:
    anchor: float
    p: StopGridParams
    buys: list = field(default_factory=list)      # (fill price, lots)
    sells: list = field(default_factory=list)
    nb: int = 0                                   # buy levels filled
    ns: int = 0

    def next_buy(self):
        return self.anchor + (self.nb + 1) * self.p.spacing if self.nb < len(self.p.lots) else None

    def next_sell(self):
        return self.anchor - (self.ns + 1) * self.p.spacing if self.ns < len(self.p.lots) else None

    def slope(self):
        return CONTRACT * (sum(l for _, l in self.buys) - sum(l for _, l in self.sells))

    def pnl(self, mid):
        """Mark to market, including what closing would cost now."""
        h, s = self.p.spread / 2, self.p.slippage
        return (sum((mid - h - s - e) * l for e, l in self.buys)
                + sum((e - (mid + h + s)) * l for e, l in self.sells)) * CONTRACT

    def lots_open(self):
        return sum(l for _, l in self.buys) + sum(l for _, l in self.sells)


def run_stop_grid(df: pd.DataFrame, p: StopGridParams, start_balance: float = 100_000.0) -> dict:
    o, h, l, c = (df[k].to_numpy() for k in ("open", "high", "low", "close"))
    half, slip = p.spread / 2, p.slippage
    bal = start_balance
    b = Basket(o[0], p)
    eq_low, worst_float, n_tp, n_stop, max_lots = bal, 0.0, 0, 0, 0.0
    cycles = []
    ruined = None
    peak = bal
    max_dd = 0.0

    for i in range(len(c)):
        path = [o[i], l[i], h[i], c[i]] if c[i] >= o[i] else [o[i], h[i], l[i], c[i]]
        closed_this_bar = False
        for a, z in zip(path[:-1], path[1:]):
            if closed_this_bar:
                break
            cur = a
            while True:
                # next pending order crossed on the way from cur to z
                if z > cur:
                    lv = b.next_buy()
                    nxt = lv if lv is not None and cur < lv <= z else None
                else:
                    lv = b.next_sell()
                    nxt = lv if lv is not None and z <= lv < cur else None
                seg_end = nxt if nxt is not None else z
                # target / stop inside [cur, seg_end] at constant exposure
                for level, kind in ((p.target_usd, "tp"), (-(p.stop_usd or 0.0), "stop")):
                    if kind == "stop" and not p.stop_usd:
                        continue
                    if not (b.buys or b.sells):
                        continue
                    pc, pe, k = b.pnl(cur), b.pnl(seg_end), b.slope()
                    hit = None
                    if kind == "tp":
                        if pc >= level:
                            hit = cur
                        elif pe >= level and k != 0:
                            hit = cur + (level - pc) / k       # P&L is linear between fills
                    else:
                        if pc <= level:
                            hit = cur
                        elif pe <= level and k != 0:
                            hit = cur + (level - pc) / k
                    if hit is not None:
                        realised = b.pnl(hit)
                        bal += realised
                        cycles.append((i, kind, realised, len(b.buys) + len(b.sells)))
                        if kind == "tp":
                            n_tp += 1
                        else:
                            n_stop += 1
                        b = Basket(hit, p)
                        closed_this_bar = True
                        break
                if closed_this_bar:
                    break
                if nxt is None:
                    break
                # fill the order
                if z > cur:
                    b.buys.append((nxt + half + slip, p.lots[b.nb])); b.nb += 1
                else:
                    b.sells.append((nxt - half - slip, p.lots[b.ns])); b.ns += 1
                max_lots = max(max_lots, b.lots_open())
                cur = nxt
        fl = b.pnl(c[i])
        worst_float = min(worst_float, fl)
        eq = bal + fl
        peak = max(peak, eq)
        max_dd = min(max_dd, (eq - peak) / peak)
        if eq <= 0 and ruined is None:
            ruined = i
            break
    return dict(balance=bal, equity=bal + b.pnl(c[min(i, len(c) - 1)]), n_tp=n_tp, n_stop=n_stop,
                worst_float=worst_float, max_dd_pct=100 * max_dd, max_lots=max_lots,
                ruined_at=ruined, cycles=cycles, open_positions=len(b.buys) + len(b.sells))
