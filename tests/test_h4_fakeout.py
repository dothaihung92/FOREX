"""The first-H4-range false-breakout detector from the user's clip."""
import numpy as np
import pandas as pd

from gold_bot.h4_range_fakeout import FakeoutParams, find_setups, simulate


def day_bars(after):
    """00:00-04:00 New York builds a 2000-2010 range, then the given M5 bars (o, h, l, c)."""
    idx = pd.date_range("2024-03-05 00:00", periods=48 + len(after), freq="5min", tz="America/New_York")
    first = [(2005, 2010, 2000, 2005)] * 48
    df = pd.DataFrame(first + after, columns=["open", "high", "low", "close"], index=idx.tz_convert("UTC"))
    return df


def test_body_outside_then_close_back_inside_is_a_sell_with_stop_at_the_high():
    df = day_bars([(2008, 2009, 2007, 2008),          # inside
                   (2010.5, 2013, 2010.2, 2012),      # condition 1: body entirely above 2010
                   (2012, 2012.5, 2006, 2007),        # condition 2: closes back inside
                   (2007, 2007.5, 2006.5, 2007)])
    s = find_setups(df, FakeoutParams())
    assert len(s) == 1
    assert s.dir.iloc[0] == -1 and s.stop.iloc[0] == 2013.0       # stop at the breakout's extreme
    assert abs(s.dist.iloc[0] - 6.0) < 1e-9


def test_a_wick_outside_is_not_a_breakout():
    df = day_bars([(2008, 2014, 2007, 2009), (2009, 2009.5, 2006, 2007)])   # wick above, body inside
    assert len(find_setups(df, FakeoutParams())) == 0


def test_nothing_is_traded_while_the_first_h4_candle_is_still_forming():
    idx = pd.date_range("2024-03-05 00:00", periods=40, freq="5min", tz="America/New_York")
    df = pd.DataFrame({"open": 2000.0, "high": 2001.0, "low": 1999.0, "close": 2000.0}, index=idx.tz_convert("UTC"))
    assert len(find_setups(df, FakeoutParams())) == 0


def test_the_trade_pays_two_to_one_before_costs():
    df = day_bars([(2010.5, 2013, 2010.2, 2012), (2012, 2012.5, 2006, 2007)]
                  + [(2007, 2007, 1994, 1994)])       # falls straight through the 2x target (2007 - 12 = 1995)
    p = FakeoutParams(spread=0.0, slippage=0.0)
    t = simulate(df, find_setups(df, p), p)
    assert len(t) == 1 and abs(t.R.iloc[0] - 2.0) < 1e-9
