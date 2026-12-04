"""The two-sided stop grid from the user's clips."""
import pandas as pd
import pytest

from gold_bot.stop_grid import StopGridParams, run_stop_grid


def bars(rows):
    idx = pd.date_range("2024-01-01", periods=len(rows), freq="5min", tz="UTC")
    return pd.DataFrame(rows, columns=["open", "high", "low", "close"], index=idx)


FREE = dict(spread=0.0, slippage=0.0)


def test_a_clean_run_books_exactly_the_target():
    df = bars([(2000, 2000, 2000, 2000), (2000, 2003, 2000, 2003), (2003, 2006, 2003, 2006)])
    r = run_stop_grid(df, StopGridParams(1.0, (0.01,) * 10, 5.0, None, **FREE), 10_000)
    assert r["n_tp"] >= 1
    assert r["cycles"][0][2] == pytest.approx(5.0)


def test_a_whipsaw_through_both_ladders_locks_the_basket_for_good():
    """Up through every buy stop, down through every sell stop: equal and opposite
    exposure, so P&L can never move again - the target is unreachable forever."""
    p = StopGridParams(1.0, (0.01,) * 5, 50.0, None, **FREE)   # target out of reach of one leg
    df = bars([(2000, 2000, 2000, 2000), (2000, 2005.5, 2000, 2005.5),
               (2005.5, 2005.5, 1994.5, 1994.5)] + [(1994.5, 2100, 1900, 2050)] * 20)
    r = run_stop_grid(df, p, 10_000)
    assert r["open_positions"] == 10 and r["n_tp"] == 0
    loss = r["equity"] - r["balance"]
    assert loss < 0
    # wild later moves change nothing: the loss is frozen
    r2 = run_stop_grid(df.iloc[:3], p, 10_000)
    assert r2["equity"] - r2["balance"] == pytest.approx(loss)


def test_a_basket_stop_unlocks_it_at_a_loss():
    p = StopGridParams(1.0, (0.01,) * 5, 50.0, 10.0, **FREE)
    df = bars([(2000, 2000, 2000, 2000), (2000, 2005.5, 2000, 2005.5),
               (2005.5, 2005.5, 1994.5, 1994.5), (1994.5, 1994.5, 1990, 1990)])
    r = run_stop_grid(df, p, 10_000)
    assert r["n_stop"] == 1 and r["cycles"][0][2] == pytest.approx(-10.0)
