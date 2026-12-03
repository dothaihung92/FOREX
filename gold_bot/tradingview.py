"""Đọc phân tích kỹ thuật của chart XAUUSD trên TradingView và dùng làm bộ lọc xác nhận.

Dùng thư viện không chính thức `tradingview_ta` (pip install tradingview-ta): nó gọi
endpoint scanner công khai của TradingView và trả về tổng hợp chỉ báo (MA + dao động)
cho từng khung thời gian - đúng những gì bảng "Technicals" trên chart hiển thị.
KHÔNG scrape giao diện chart (vi phạm điều khoản TradingView và dễ vỡ).

Lưu ý: đây là dịch vụ không chính thức, có thể đổi/chặn bất cứ lúc nào, nên mặc định
"fail closed": nếu bật require_confirmation mà không lấy được dữ liệu thì BỎ QUA lệnh.
"""
from __future__ import annotations

import logging
import time
from dataclasses import dataclass, field

logger = logging.getLogger("gold_bot.tradingview")

# recommendation -> điểm hướng (-1 bán mạnh ... +1 mua mạnh)
_SCORE = {"STRONG_BUY": 1.0, "BUY": 0.5, "NEUTRAL": 0.0, "SELL": -0.5, "STRONG_SELL": -1.0}


@dataclass
class TradingViewConfig:
    enabled: bool = False
    symbol: str = "XAUUSD"
    exchange: str = "OANDA"
    screener: str = "cfd"
    timeframes: list[str] = field(default_factory=lambda: ["5m", "15m", "1h"])
    min_score: float = 0.25          # điểm trung bình tối thiểu cùng chiều lệnh
    require_confirmation: bool = True  # True = không xác nhận được thì bỏ lệnh
    cache_seconds: int = 30


@dataclass
class TVReading:
    timeframe: str
    recommendation: str
    buy: int
    sell: int
    neutral: int
    rsi: float | None = None

    @property
    def score(self) -> float:
        return _SCORE.get(self.recommendation, 0.0)


_INTERVALS = {
    "1m": "INTERVAL_1_MINUTE", "5m": "INTERVAL_5_MINUTES", "15m": "INTERVAL_15_MINUTES",
    "30m": "INTERVAL_30_MINUTES", "1h": "INTERVAL_1_HOUR", "4h": "INTERVAL_4_HOURS",
    "1d": "INTERVAL_1_DAY",
}


def fetch_reading(cfg: TradingViewConfig, timeframe: str) -> TVReading:
    from tradingview_ta import Interval, TA_Handler  # import trễ: dependency tùy chọn

    handler = TA_Handler(
        symbol=cfg.symbol, exchange=cfg.exchange, screener=cfg.screener,
        interval=getattr(Interval, _INTERVALS[timeframe]),
    )
    a = handler.get_analysis()
    s = a.summary
    return TVReading(timeframe, s["RECOMMENDATION"], s["BUY"], s["SELL"], s["NEUTRAL"],
                     a.indicators.get("RSI"))


class TradingViewFilter:
    def __init__(self, cfg: TradingViewConfig, fetcher=fetch_reading):
        self.cfg = cfg
        self._fetch = fetcher
        self._cache: tuple[float, list[TVReading]] | None = None

    def readings(self) -> list[TVReading]:
        now = time.monotonic()
        if self._cache and now - self._cache[0] < self.cfg.cache_seconds:
            return self._cache[1]
        out = [self._fetch(self.cfg, tf) for tf in self.cfg.timeframes]
        self._cache = (now, out)
        return out

    def confirms(self, signal: int) -> tuple[bool, str]:
        """signal: +1 mua, -1 bán. Trả về (được phép vào lệnh, lý do)."""
        if not self.cfg.enabled or signal == 0:
            return True, "tradingview filter off"
        try:
            rs = self.readings()
        except Exception as exc:  # mạng/endpoint đổi/thiếu thư viện
            logger.warning("TradingView unavailable: %s", exc)
            ok = not self.cfg.require_confirmation
            return ok, f"tradingview unavailable ({exc!r}); {'allowed' if ok else 'blocked'}"
        if not rs:
            return (not self.cfg.require_confirmation), "no tradingview readings"
        avg = sum(r.score for r in rs) / len(rs)
        detail = ", ".join(f"{r.timeframe}={r.recommendation}" for r in rs)
        ok = avg * signal >= self.cfg.min_score
        return ok, f"TV avg={avg:+.2f} need {self.cfg.min_score:+.2f} in dir {signal:+d} [{detail}]"
