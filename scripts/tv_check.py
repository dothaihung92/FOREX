#!/usr/bin/env python3
"""In phân tích kỹ thuật TradingView hiện tại của XAUUSD (không giao dịch).

Usage: python scripts/tv_check.py [--config config/config_500.yaml] [--watch 60]
"""
import argparse, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gold_bot.config import load_config
from gold_bot.tradingview import TradingViewFilter


def show(f: TradingViewFilter) -> None:
    for r in f.readings():
        print(f"{r.timeframe:>4}  {r.recommendation:<12} buy={r.buy} sell={r.sell} neutral={r.neutral} rsi={r.rsi}")
    for sig, name in ((1, "BUY"), (-1, "SELL")):
        ok, why = f.confirms(sig)
        print(f"  {name}: {'cho phép' if ok else 'chặn'} - {why}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default="config/config_500.yaml")
    ap.add_argument("--watch", type=int, default=0, help="lặp lại mỗi N giây")
    a = ap.parse_args()
    cfg = load_config(a.config)
    cfg.tradingview.enabled = True
    cfg.tradingview.cache_seconds = 0
    f = TradingViewFilter(cfg.tradingview)
    while True:
        show(f)
        if not a.watch:
            break
        time.sleep(a.watch)


if __name__ == "__main__":
    main()
