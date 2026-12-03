from types import SimpleNamespace as NS

from gold_bot.ai_trader.journal import TradeJournal, entry_tags
from gold_bot.ai_trader.schema import Decision


def ctx(h1="down", rsi=75, dist=2.5):
    return NS(time="2025-01-02 10:00", price=2000.0, hour=10, spread=0.3, atr=2.0,
              tf={"M5": {"rsi": rsi, "dist_ema50_atr": dist}, "H1": {"trend": h1},
                  "H4": {"trend": "up"}, "M15": {"trend": "up"}})


def test_tags_flag_countertrend_and_chasing():
    snap = {"trend_H1": "down", "trend_H4": "up", "rsi_m5": 75, "dist_ema50_atr": 2.5,
            "confidence": 0.65, "sl_atr": 1.0}
    tags = entry_tags("BUY", snap)
    assert "nguoc_xu_huong_H1" in tags and "duoi_gia_rsi_cuc_doan" in tags
    assert "tu_tin_thap" in tags and "stop_chat" in tags and "nguoc_xu_huong_H4" not in tags


def test_journal_roundtrip_and_persistence(tmp_path):
    p = str(tmp_path / "j.jsonl")
    j = TradeJournal(p, min_sample=2)
    for pnl in (-5, -5, 10):
        j.record_entry(ctx(), Decision("OPEN_BUY", 0.8, 1996, 2008, reasoning="thử"), "BUY", 0.02, 1996, 2008, 5.0)
        j.record_close(pnl, 5.0, "sl" if pnl < 0 else "tp", bars_held=2)
    assert len(j.trades) == 3 and j.trades[0]["r"] == -1.0
    assert "bi_quet_stop_nhanh" in j.trades[0]["tags"]
    j2 = TradeJournal(p, min_sample=2)           # khởi động lại vẫn nhớ
    txt = j2.lessons_text()
    assert len(j2.trades) == 3 and "nguoc_xu_huong_H1" in txt and "Most recent losses" in txt


def test_pending_survives_restart_and_empty_lessons(tmp_path):
    p = str(tmp_path / "j.jsonl")
    j = TradeJournal(p)
    assert j.lessons_text() == ""
    j.record_entry(ctx(), Decision("OPEN_BUY", 0.8, 1996, 2008), "BUY", 0.02, 1996, 2008, 5.0)
    assert TradeJournal(p).pending["side"] == "BUY"


def test_engine_feeds_journal_and_lessons_reach_claude_prompt(tmp_path):
    from gold_bot.ai_trader.advisors import ClaudeAdvisor, ScriptedAdvisor
    from gold_bot.ai_trader.broker import SimBroker
    from gold_bot.ai_trader.engine import Engine, EngineConfig, replay
    from gold_bot.ai_trader.guard import GuardConfig, RiskGuard
    from tests.test_ai_trader import eager_buyer, synthetic

    j = TradeJournal(str(tmp_path / "j.jsonl"), min_sample=2)
    broker = SimBroker(1000.0)
    eng = Engine(ScriptedAdvisor(eager_buyer), broker, RiskGuard(GuardConfig(base_equity=1000.0)),
                 EngineConfig(lookback=1500), journal=j)
    replay(synthetic(3600, seed=3), eng, 1600, 3600)
    # lệnh bị replay() đóng cưỡng bức ở cuối dữ liệu không đi qua engine.step nên không được drain
    forced = sum(t.reason == 'end of data' for t in broker.closed)
    assert len(j.trades) == len(broker.closed) - forced >= 3
    assert all("tags" in t and "r" in t for t in j.trades)

    sent = {}

    class Msgs:
        def create(self, **kw):
            sent["prompt"] = kw["messages"][0]["content"]
            raise RuntimeError("stop here")
    adv = ClaudeAdvisor(client=NS(messages=Msgs()), use_fallbacks=False, lessons=j.lessons_text)
    adv.decide(NS(to_prompt=lambda: "SNAPSHOT"))
    assert sent["prompt"].startswith("SNAPSHOT") and "LESSONS FROM" in sent["prompt"]


def test_gated_advisor_only_calls_claude_when_rules_see_a_setup():
    from gold_bot.ai_trader.advisors import GatedAdvisor, RuleAdvisor, ScriptedAdvisor

    class FakeClaude:
        calls = 0
        def decide(self, c, hint=""):
            FakeClaude.calls += 1
            assert "rule-based screen" in hint
            return Decision("OPEN_BUY", 0.9, 1990, 2010)

    def mk(bar, pos=None):
        m = {"trend": "up", "dist_ema50_atr": 0.2, "macd_hist": 2, "macd_hist_prev": 1, "rsi": 50}
        return NS(tf={"M5": m, "M15": m, "H1": m}, atr=2.0, price=2000.0, position=pos, bar_index=bar)

    g = GatedAdvisor(RuleAdvisor(), FakeClaude(), cooldown_bars=12)
    flat = NS(tf={"M5": {"trend": "mixed"}, "M15": {"trend": "up"}, "H1": {"trend": "up"}},
              atr=2.0, price=2000.0, position=None, bar_index=1)
    flat.tf["M5"].update(dist_ema50_atr=0, macd_hist=0, macd_hist_prev=0, rsi=50)
    assert g.decide(flat).action == "HOLD" and FakeClaude.calls == 0      # không setup -> không tốn API
    assert g.decide(mk(100)).action == "OPEN_BUY" and FakeClaude.calls == 1
    assert g.decide(mk(103)).action == "HOLD" and FakeClaude.calls == 1   # đang nghỉ -> không hỏi lại
    assert g.decide(mk(120)).action == "OPEN_BUY" and FakeClaude.calls == 2
    # đang có lệnh: rules quản lý, không gọi API
    g.decide(mk(130, pos={"r": 0.2, "sl_at_be": False}))
    assert FakeClaude.calls == 2 and g.escalated == 2
