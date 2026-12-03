"""Nhật ký giao dịch + rút kinh nghiệm từ chính các lệnh đã đóng.

Claude không thể được "huấn luyện lại" qua API. Cách làm trung thực là:
  1. Lúc vào lệnh: lưu snapshot (xu hướng M15/H1/H4, RSI, khoảng cách tới EMA, độ tự tin,
     spread, giờ, lý do của AI...).
  2. Lúc lệnh đóng: ghi kết quả (PnL, R) và gắn NHÃN nguyên nhân (ngược xu hướng H1, đuổi giá,
     bị quét stop trong vài nến...). Lưu JSONL nên khởi động lại bot vẫn nhớ.
  3. Mỗi lần hỏi Claude: đưa vào prompt các lệnh thua gần nhất + các nhóm lệnh có thống kê
     đủ mẫu mà kết quả kém/tốt hơn hẳn.

An toàn: bài học chỉ là THAM KHẢO cho advisor. RiskGuard (kích thước lệnh, SL bắt buộc, giới
hạn lỗ ngày) không bao giờ bị bài học thay đổi - mẫu nhỏ rất dễ cho "bài học" sai (overfit).
"""
from __future__ import annotations

import json
import os
from collections import defaultdict


def entry_tags(side: str, snap: dict) -> list[str]:
    """Nhãn mô tả hoàn cảnh lúc vào lệnh (có thể là nguyên nhân thua)."""
    sign = 1 if side == "BUY" else -1
    tags = []
    for tf in ("H1", "H4", "M15"):
        t = snap.get(f"trend_{tf}")
        if t in ("up", "down") and (1 if t == "up" else -1) != sign:
            tags.append(f"nguoc_xu_huong_{tf}")
    if snap.get("rsi_m5") is not None:
        r = snap["rsi_m5"]
        if (sign == 1 and r > 70) or (sign == -1 and r < 30):
            tags.append("duoi_gia_rsi_cuc_doan")
    d = snap.get("dist_ema50_atr")
    if d is not None and sign * d > 2.0:
        tags.append("xa_ema50_(duoi_gia)")
    if snap.get("confidence", 1) < 0.70:
        tags.append("tu_tin_thap")
    if snap.get("reversal_risk") == "high":
        tags.append("rui_ro_dao_chieu_cao")
    if snap.get("sl_atr", 9) < 1.5:
        tags.append("stop_chat")
    return tags or ["khong_co_nhan_xau"]


class TradeJournal:
    def __init__(self, path: str = "", min_sample: int = 8, recent_losses: int = 5):
        self.path = path
        self.pending_path = path + ".pending" if path else ""
        self.min_sample = min_sample
        self.recent_losses = recent_losses
        self.trades: list[dict] = []
        self.pending: dict | None = None
        if path and os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                for line in f:
                    try:
                        self.trades.append(json.loads(line))
                    except ValueError:
                        pass
        if self.pending_path and os.path.exists(self.pending_path):
            try:
                with open(self.pending_path, encoding="utf-8") as f:
                    self.pending = json.load(f)
            except (OSError, ValueError):
                pass

    # ------------------------------------------------------------------ ghi
    def record_entry(self, ctx, decision, side: str, lots: float, sl: float, tp: float, risk_usd: float) -> None:
        tf = ctx.tf or {}
        m5 = tf.get("M5") or {}
        snap = {
            "time": str(ctx.time), "side": side, "price": ctx.price, "hour": ctx.hour,
            "spread": ctx.spread, "atr": ctx.atr, "lots": lots, "sl": sl, "tp": tp, "risk_usd": risk_usd,
            "confidence": decision.confidence, "reversal_risk": decision.reversal_risk,
            "ai_trend": decision.trend, "reasoning": decision.reasoning,
            "trend_M15": (tf.get("M15") or {}).get("trend"),
            "trend_H1": (tf.get("H1") or {}).get("trend"),
            "trend_H4": (tf.get("H4") or {}).get("trend"),
            "rsi_m5": m5.get("rsi"), "dist_ema50_atr": m5.get("dist_ema50_atr"),
            "sl_atr": abs(ctx.price - sl) / ctx.atr if ctx.atr else None,
        }
        snap["tags"] = entry_tags(side, snap)
        self.pending = snap
        self._write_pending()

    def record_close(self, pnl: float, risk_usd: float = 0.0, reason: str = "", bars_held: int | None = None) -> dict:
        snap = self.pending or {"side": "?", "tags": ["khong_ro_luc_vao"]}
        risk = snap.get("risk_usd") or risk_usd
        rec = dict(snap, pnl=round(pnl, 2), r=round(pnl / risk, 2) if risk else 0.0,
                   exit_reason=reason, bars_held=bars_held)
        if pnl <= 0 and bars_held is not None and bars_held <= 3:
            rec["tags"] = list(rec["tags"]) + ["bi_quet_stop_nhanh"]
        self.trades.append(rec)
        self.pending = None
        if self.path:
            os.makedirs(os.path.dirname(self.path) or ".", exist_ok=True)
            with open(self.path, "a", encoding="utf-8") as f:
                f.write(json.dumps(rec, default=str, ensure_ascii=False) + "\n")
        self._write_pending()
        return rec

    def _write_pending(self) -> None:
        if not self.pending_path:
            return
        os.makedirs(os.path.dirname(self.pending_path) or ".", exist_ok=True)
        if self.pending is None:
            if os.path.exists(self.pending_path):
                os.remove(self.pending_path)
            return
        with open(self.pending_path, "w", encoding="utf-8") as f:
            json.dump(self.pending, f, default=str, ensure_ascii=False)

    # ------------------------------------------------------------ thống kê
    def tag_stats(self) -> dict[str, dict]:
        agg: dict[str, list[dict]] = defaultdict(list)
        for t in self.trades:
            for tag in t.get("tags", []):
                agg[tag].append(t)
        out = {}
        for tag, ts in agg.items():
            n = len(ts)
            out[tag] = {"n": n, "win_pct": 100 * sum(x["pnl"] > 0 for x in ts) / n,
                        "avg_r": sum(x["r"] for x in ts) / n}
        return out

    def lessons_text(self) -> str:
        """Văn bản đưa vào prompt. Rỗng nếu chưa có lệnh nào."""
        if not self.trades:
            return ""
        n = len(self.trades)
        wins = sum(t["pnl"] > 0 for t in self.trades)
        avg_r = sum(t["r"] for t in self.trades) / n
        lines = ["", "LESSONS FROM THIS SYSTEM'S OWN PAST TRADES (reference only; the risk guard is unchanged)",
                 f"- {n} closed trades, {100 * wins / n:.0f}% winners, average {avg_r:+.2f}R."]
        losses = [t for t in self.trades if t["pnl"] <= 0][-self.recent_losses:]
        if losses:
            lines.append("- Most recent losses (what the setup looked like, so you do not repeat it):")
            for t in losses:
                lines.append(f"  * {str(t.get('time'))[:16]} {t.get('side')} {t['r']:+.2f}R "
                             f"[{', '.join(t.get('tags', []))}] exit={t.get('exit_reason', '')}; "
                             f"your reasoning then: {str(t.get('reasoning', ''))[:140]}")
        bad, good = [], []
        for tag, s in self.tag_stats().items():
            if s["n"] < self.min_sample or tag == "khong_co_nhan_xau":
                continue
            row = f"{tag}: n={s['n']}, win {s['win_pct']:.0f}%, avg {s['avg_r']:+.2f}R"
            (bad if s["avg_r"] < 0 else good).append((s["avg_r"], row))
        if bad:
            lines.append(f"- Setup traits with a negative record (n>={self.min_sample}) - need much stronger confluence:")
            lines += [f"  * {r}" for _, r in sorted(bad)]
        if good:
            lines.append("- Setup traits that have worked:")
            lines += [f"  * {r}" for _, r in sorted(good, reverse=True)]
        lines.append("- Small samples are noisy: treat these as a tiebreaker toward HOLD, not as certainty.")
        return "\n".join(lines)
