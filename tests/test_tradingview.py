from gold_bot.tradingview import TradingViewConfig, TradingViewFilter, TVReading


def fake(rec):
    return lambda cfg, tf: TVReading(tf, rec, 10, 2, 5)


def test_buy_confirmed_and_sell_blocked():
    f = TradingViewFilter(TradingViewConfig(enabled=True), fetcher=fake("STRONG_BUY"))
    assert f.confirms(1)[0] is True
    assert f.confirms(-1)[0] is False


def test_neutral_blocks():
    f = TradingViewFilter(TradingViewConfig(enabled=True), fetcher=fake("NEUTRAL"))
    assert f.confirms(1)[0] is False


def test_disabled_always_allows():
    f = TradingViewFilter(TradingViewConfig(enabled=False), fetcher=fake("STRONG_SELL"))
    assert f.confirms(1)[0] is True


def test_unavailable_fails_closed_or_open():
    def boom(cfg, tf):
        raise RuntimeError("no net")
    assert TradingViewFilter(TradingViewConfig(enabled=True), fetcher=boom).confirms(1)[0] is False
    assert TradingViewFilter(TradingViewConfig(enabled=True, require_confirmation=False), fetcher=boom).confirms(1)[0] is True


def test_config_500_loads():
    from gold_bot.config import load_config
    c = load_config("config/config_500.yaml")
    assert c.risk.base_equity == 500 and c.dry_run and c.tradingview.enabled
