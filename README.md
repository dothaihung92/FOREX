# Gold (XAUUSD) M5 Trading Bot

A trend-pullback trading bot for XAUUSD on the 5-minute chart, built around
MetaTrader 5, with a bar-by-bar backtester that shares its risk-management
code with the live trader so simulated and real behaviour never drift apart.

## Disclaimer

No trading strategy is guaranteed to be profitable. Gold on M5 is noisy and
spread/slippage costs are real. Backtest results here use synthetic data for
smoke-testing the engine only — **you must backtest on real historical
XAUUSD M5 data and forward-test on a demo account before ever risking real
money.** Past backtest performance never guarantees future results.

## Native MQL5 Expert Advisor (paste directly into MT5)

`mql5/GoldBot_FixedCapitalRisk.mq5` is the **recommended** native MetaTrader
5 EA port of the strategy (trend filter, RSI pullback, MACD confirmation,
session filter, trend-strength filter, hour-9-UTC exclusion, ATR
stop/target/trailing, `fixed_capital_percent_risk` sizing) - no Python
needed, just open in MetaEditor, compile, and attach to an XAUUSD M5 chart.
Sizing is anchored to a fixed `InpBaseEquity` ($500 by default) and
`InpRiskPercentPerTrade` (2% by default), never the live account equity -
see "Fixed-capital sizing" above for why.

`mql5/GoldBot_LotStep_0.05.mq5`, `_0.06.mq5`, and `_0.08.mq5` are an older
port using `equity_step` sizing (lot compounds off accumulated profit).
**Not recommended** - a real MT5 Strategy Tester run on this exact sizing
hit 100% drawdown because early wins inflated the lot size right before a
losing streak hit it. Kept in the repo for reference only; use
`GoldBot_FixedCapitalRisk.mq5` instead. The three legacy files are
identical except for `InpBaseLot`/`InpLotStep`/`InpMinLot`.

`mql5/GoldBot_DCAGrid.mq5` implements the DCA/grid position-management
design from "DCA/grid mode" below (hold through sideways/adverse moves,
add a leg every $2 adverse move, exit only on trend reversal or a
catastrophic hard stop). **Higher risk profile than the other two EAs** -
a single grid can lose up to `InpDcaHardStopPct` (15% default) of
capital before closing, vs. 2% for the other files' single-trade risk.
Read "DCA/grid mode" below in full before using it.

**Read this before using any of them:**
- These files were written to match the validated Python logic but have
  **not been compiled or run in MetaTrader** (no Windows/MT5 in the
  authoring environment). Compile in MetaEditor, run in Strategy Tester
  over real XAUUSD M5 history, and forward-test on a demo account before
  ever attaching to a real account - same rule as any new EA, doubly so
  here.
- Set `InpBrokerUtcOffsetHours` to your broker server's offset from UTC
  (varies by broker, commonly GMT+2 or GMT+3) - the session and hour
  filters are computed in UTC and need this to line up correctly.
- **The 0.06 and 0.08 lot-step files are here because they were
  requested, not because they're recommended.** Backtested on the same
  5-year data: 0.05/$100 gives +1,755.84% with -34.58% drawdown; 0.06
  gives +5,486.25% with -48.63% drawdown; 0.08 gives +12,897.97% with
  -62.19% drawdown. Past a lot-step of roughly 0.02-0.03, this is compound
  growth outrunning what any retail account can actually execute - by the
  time equity reaches the tens of thousands, the required lot size per
  trade implies notional exposure and order sizes real market liquidity
  and broker margin limits won't support, and the backtest doesn't model
  that ceiling. `config/config.yaml`'s default (0.02) is the tested,
  reasoned choice; 0.05+ is included on request but not endorsed.

## Strategy

See the docstring in `gold_bot/strategy.py` for full rationale. Summary:

1. **Trend filter (two timeframes)** — price must be above/below a slow EMA
   on M5 *and* the higher timeframe (default M15) must agree, to filter out
   most chop.
2. **Pullback trigger** — RSI must have recently dipped toward oversold
   (uptrend) or overbought (downtrend), then cross back through a mid-level,
   i.e. trade the resumption of the trend after a shallow pullback rather
   than blindly trading every EMA cross.
3. **Momentum confirmation** — MACD histogram must be turning back in the
   trend direction on the signal bar.
4. **Session filter** — entries only fire during London / New York session
   windows (configurable, UTC), since gold's real momentum is concentrated
   there; outside these windows M5 moves are mostly spread/noise.
5. **Trend strength filter** (`min_trend_strength_pct`) — skip entries when
   the EMA fast/slow gap (as % of price) is too small, i.e. right at an EMA
   cross where the "trend" isn't really established yet. Found by analyzing
   264 backtested trades for what actually separated winners from losers
   (see "Data-driven trend-strength filter" below) and validated on both the
   flat 2020-2023 period and the trending 2023-2025 period independently -
   this is the single biggest improvement found in this project, bigger than
   any parameter-grid tuning round.

Exits: ATR-based stop loss and take profit, with an optional ATR chandelier
trailing stop. All of these multipliers, EMA/RSI periods, and session times
are configurable in `config/config.yaml`.

### Data-driven trend-strength filter (the actual answer to "why so many losses")

Rather than guessing at another indicator, the losing trades themselves were
analyzed (264 trades from the tuned baseline: hour of day, day of week,
month, ADX at entry, ATR/volatility at entry, EMA-fast/slow gap, MACD
histogram magnitude) to find what actually separated winners from losers.
Three candidate filters came out of that analysis; each was backtested on
real data before adopting anything:

- **Skip Monday entries** (worst day, 25.6% win rate vs. 41-54% Tue-Fri):
  PF 1.45 -> 1.60, +61.62% -> +78.99%, but a small enough sample (only
  Mondays) to be more suspect as noise.
- **Skip lowest-ATR-quartile entries** ("dead market" filter): no real
  effect (PF 1.45 -> 1.46) - discarded.
- **Skip lowest-quartile EMA-gap entries** (require the trend to be a real
  gap, not right at the cross): PF 1.45 -> **2.10**, +61.62% ->
  **+109.39%**, drawdown *improved* -14.13% -> -8.79%.

The EMA-gap filter was the clear winner and was validated on the train/test
split used earlier in this project (2020-08 to 2023-08 / 2023-08 to
2025-08), computing the threshold from train data only to rule out
lookahead:

| Period | Baseline PF | Baseline return | + Filter PF | + Filter return |
|---|---|---|---|---|
| Train (flat/choppy 2020-2023) | 1.09 | +5.82% | **1.35** | **+14.52%** |
| Test (trending 2023-2025) | 1.87 | +53.21% | **2.47** | **+43.99%** |

This is the first change in the whole project that improved *both* the
choppy period and the trending period independently, rather than trading
one off against the other - strong evidence it isn't overfit to a single
regime. It's now the default (`min_trend_strength_pct: 0.0256` in
`config/config.yaml`). Full 5-year backtest with current defaults:

| Metric | Before this filter | After |
|---|---|---|
| Trades | 264 | 173 |
| Win rate | 44.7% | 49.71% |
| Profit factor | 1.45 | **2.10** |
| Total return (equity_step, $500) | +61.62% | **+109.39%** |
| Max drawdown | -14.13% | **-8.79%** |

### Second round on the filtered trade set - one more real filter, one overfit trap avoided

Ran the same losing-trade analysis again on the new 173-trade set (after
the EMA-gap filter) to check for further gains. Three more candidates,
each backtested before deciding:

- **Skip hour=9 (UTC) entries**: this hour sits inside the London session
  window but had a 20% win rate (n=10) vs. 35-58% for other hours -
  plausibly because common EU/UK scheduled data releases (PMI, ZEW, etc.)
  land around 09:00-09:30 UTC and whipsaw price right as the
  pullback/momentum signal fires. PF 2.10 -> **2.35**, +109.39% ->
  **+127.78%**, drawdown -8.79% -> -8.6%. **Adopted** as
  `excluded_hours: [9]` in `config/config.yaml`.
- **Skip lowest-ATR-quartile entries** (retested on the filtered set): no
  real effect (PF 2.10 -> 2.12) - discarded again.
- **Skip weak calendar months** (June/February/December had the worst win
  rates in this dataset): looked great in isolation (PF 2.10 -> 2.44) and
  even better combined with the other two filters (PF 3.18, +197.24%) -
  **deliberately NOT adopted**. With only 5 years of data, each calendar
  month has just 5 observations - nowhere near enough to distinguish a
  real seasonal effect from noise in one particular historical window,
  unlike the EMA-gap and hour-of-day filters which had much larger samples
  and a plausible mechanism. Flagging a good-looking backtest result as
  probably fake is exactly the discipline this project has tried to keep -
  don't add this filter without many more years of data confirming it.

`min_trend_strength_pct: 0.0256` + `excluded_hours: [9]` (both still in
`config/config.yaml`, but predating the confluence filters and
fixed-capital sizing added later - see "Confluence filters" and
"Fixed-capital sizing" below for what's actually in the current default)
give, full 5-year backtest with the then-current `equity_step` sizing:

| Metric | Value |
|---|---|
| Trades | 163 |
| Win rate | 51.53% |
| Profit factor | **2.35** |
| Total return (equity_step, $500) | **+127.78%** |
| Max drawdown | -8.6% |

### Mean-reversion experiment (disabled by default - read before enabling)

`gold_bot/strategy.py` also contains a Bollinger Band mean-reversion rule
set, gated behind `enable_mean_reversion: false` in `config/config.yaml`,
intended to trade the flat/choppy stretches (like 2020-2023, see below)
where the trend-pullback rules above lose money. **It is off by default
because it tested net negative on the real 5-year dataset in two different
tunings** (basic band-touch-and-return, and a stricter version with a
stable-ADX requirement, minimum band-width filter, and exit at the band
midpoint instead of a fixed ATR target). Both had a higher win rate than
the trend strategy (50-52%) but a worse profit factor (0.85-0.93), because
average losses were larger than average wins - mean-reversion stops have
to survive a further band-extension before reverting, while the target
(back to the band edge/midpoint) is comparatively close. Enabling it as
implemented would have turned the combined +22.12% / 5yr result into
**-44.32%**. The code is left in place, disabled, for further
experimentation (candidates: statistical z-score entries instead of raw
band touches, volatility-regime-aware position sizing, or simply
accepting the trend strategy sits out choppy markets rather than losing
money trying to trade them) - do not flip it on without re-running
`scripts/run_backtest.py` on real data first.

### More trades vs. higher win rate - tested, and they trade off against each other

A natural next ask is "add more indicators to catch more setups *and* win
more of them." Tested two concrete versions of that on the real 5-year
dataset (not merged into the codebase since both lost to the baseline):

- **Stochastic oscillator as an additional pullback trigger** (fire a
  trend entry when %K crosses %D from oversold/overbought, alongside the
  existing RSI trigger): trade count went 264 -> 1,747, but profit factor
  dropped from 1.45 to 0.95 and the 5-year result flipped from +61.62% to
  **-35.96%** with an -86.11% drawdown. Stochastic %K/%D crosses are too
  frequent/noisy on M5 to use as a standalone trigger.
- **ADX-rising filter** (only take a trend entry while ADX is
  increasing, i.e. the trend is strengthening rather than fading): win
  rate improved 44.7% -> 50.94% and profit factor improved 1.45 -> 1.51,
  confirming the filter does select higher-quality setups - but trade
  count collapsed 264 -> 53, so the 5-year total return dropped from
  +61.62% to +11.44% despite the better per-trade quality. Too few
  compounding opportunities.

The pattern across every experiment in this README (mean-reversion, ADX
gating on trend entries, Stochastic, ADX-rising) is consistent: loosening
entry criteria to get more trades consistently destroys quality faster
than the extra volume compensates, and tightening criteria to raise win
rate consistently removes more trades than the quality gain compensates
for. For this strategy structure, asset, and timeframe, the current
config is the best point found after this search - "just add another
indicator" is not a free lever here, each addition needs the same
real-data backtest scrutiny before being trusted.

### Other "pro trader" price-action methods - all tested, all worse

Tested several well-known gold day-trading price-action methods
standalone on the real 5-year dataset, using the same ATR-based
stop/target/trailing risk management as the main strategy for a fair
comparison (not merged into the codebase - all lost badly):

| Method | Profit factor | 5yr result |
|---|---|---|
| Current strategy (baseline) | 1.45 | +61.62% |
| Opening Range Breakout (London, 07:00-07:25 UTC) | 0.62 | account wiped out |
| ORB + HTF trend filter | 0.64 | account wiped out |
| Previous-day high/low breakout (continuation) | 0.76 | account wiped out |
| PDH/PDL breakout + HTF trend filter | 0.69 | account wiped out |
| PDH/PDL fade (reversal) | 0.84 | account wiped out |
| Liquidity sweep / stop-hunt reversal (20-bar swing) | 0.80 | account wiped out |
| Liquidity sweep + HTF trend filter | 0.77 | account wiped out |
| VWAP bounce (daily-anchored) | 0.74 | account wiped out |

### "Catch the top/bottom" reversal methods - all tested, all worse still

A second sweep specifically of the popular top/bottom-picking reversal
methods, run through the identical engine, risk management
(`fixed_capital_percent_risk` 2% of $500), ATR stop/target/trailing, and
London/NY session filter as the main strategy:

| Method | Trades | Win % | Profit factor |
|---|---|---|---|
| **Main trend-pullback strategy (baseline)** | **163** | **51.5%** | **1.69** |
| RSI 70/30 cross-back reversal | 2,928 | 35.9% | 0.77 |
| RSI 80/20 cross-back reversal (stricter) | 564 | 34.6% | 0.71 |
| Bollinger(20,2) band fade | 4,653 | 34.8% | 0.75 |
| Pin bar (wick >60%) at 20-bar high/low | 3,187 | 35.1% | 0.72 |
| Engulfing candle at 20-bar high/low | 2,489 | 36.1% | 0.79 |
| RSI divergence at 50-bar price extreme | 3,244 | 36.0% | 0.75 |
| Stochastic 80/20 cross-back reversal | 4,783 | 34.1% | 0.73 |
| Double top/bottom retest + rejection candle | 4,633 | 34.6% | 0.72 |

Every reversal method landed in a remarkably tight band: 34-36% win rate,
profit factor 0.71-0.79, all of which wipe the account many times over
across the 5-year test. Even making the extreme stricter (RSI 80/20
instead of 70/30 - fewer, "higher-conviction" signals) did not lift the
win rate at all. The structural reason is simple: gold on M5 trends hard,
so "price at a local extreme" is far more often trend continuation than a
top/bottom, and a counter-trend entry with a fixed-multiple ATR stop gets
run over. Any method marketed as picking gold tops with a high win rate
should be assumed false until it survives this exact test.

A follow-up idea - use the top/bottom signals not as entries but as an
**early-exit filter** on the main strategy (close a long early when RSI
hits overbought, or when price closes beyond the upper Bollinger band, on
the theory that the extreme marks the end of the move) - was also tested
and also failed, just mildly instead of catastrophically:

| Exit rule added to main strategy | PF | Return/5yr | Max DD | Early exits |
|---|---|---|---|---|
| None (baseline) | **1.69** | **+55.8%** | **-12.7%** | 0 |
| RSI ≥65 / ≤35 | 1.65 | +51.9% | -14.2% | 26 |
| RSI ≥70 / ≤30 | 1.62 | +49.5% | -14.6% | 8 |
| RSI ≥75 / ≤25 | 1.64 | +51.3% | -13.6% | 4 |
| RSI ≥80 / ≤20 | 1.66 | +53.3% | -13.6% | 1 |
| Close beyond Bollinger(20,2) | 1.60 | +47.6% | -14.0% | 29 |

Every variant reduced both return and profit factor AND slightly worsened
drawdown - the extremes the filter exits on are more often mid-trend
strength (which the ATR trailing stop would have ridden further) than
actual tops. The trailing stop already is the well-calibrated exit; adding
a reversal-based exit on top only cuts winners short. Consistent with the
entry-side sweep above: on gold M5, "price at an extreme" is not
usable information, in either direction, at entry or at exit.

Adding the same HTF-trend filter used by the main strategy to ORB,
liquidity-sweep, and PDH/PDL breakout did not rescue any of them (profit
factor stayed under 1). This is a useful negative result: it shows the
edge in this codebase isn't just "have a trend filter," it's the specific
combination already tuned here (RSI shallow-pullback entry + MACD
momentum confirmation + wide ATR stop + tight ATR trailing + session
filter). Swapping in a different, individually-reputable entry pattern
while keeping everything else the same does not transfer that edge.

While stress-testing these (all of them lose fast enough to draw the
account toward zero), a real gap was found and fixed in
`gold_bot/risk_manager.py`: `RiskManager.can_open_trade` did not check for
depleted/negative equity, so a sufficiently bad strategy under
`equity_step` sizing (which floors at `min_lot` regardless of equity)
could keep opening new trades even after the account was wiped out,
never converging to a stop. It now refuses to open any new trade once
equity reaches zero or below.

### Loss post-mortem - reviewing every losing trade like a trading journal

After the confluence filters were adopted, all 131 trades of the current
default config were logged with their full entry context (hour, weekday,
direction, session, RSI/ADX/trend-strength/ATR-regime at entry, distance
from EMA) and winners were compared against losers - the way a
professional reviews a trading journal to fix recurring mistakes.

Patterns found in the losers, each then validated on the train/test
split (the post-mortem sample is only 131 trades, so every "pattern" had
to prove itself out-of-sample before being trusted):

| Candidate fix from the loss review | Train | Test | Verdict |
|---|---|---|---|
| Skip hour 7 UTC (16 trades, 37.5% win, -$17) | PF 1.51→1.64, DD -10.0→-7.9 | PF 2.99→3.58, DD -3.3→-2.5 | **ADOPTED** |
| Skip London entirely, NY-only | PF up, net up | PF up, **net down** ($190→$164) | rejected |
| Skip Monday (28.6% win) | PF up, net up | **PF down** (2.99→2.77) | rejected |
| Skip trend_strength > 0.12 ("late" entries) | **net down** | PF up | rejected |
| Require high-ATR regime (rolling percentile) | PF up | **PF/net down** | rejected |

Entry-timing refinements were tested the same way - could entries be
"more precise" by waiting for a better price?

| Entry timing variant | Full-period result | Verdict |
|---|---|---|
| Enter on signal close (current) | PF 2.01, +$286 | baseline |
| Wait for next-bar confirmation | train much better, test worse (PF 2.99→2.28) | rejected - inconsistent |
| Limit order -0.25 ATR retracement | PF 1.58, +$152 | rejected |
| Limit order -0.40 ATR retracement | PF 1.39, +$95 | rejected |
| Wait for EMA-fast retest (12 bars) | PF 1.07, +$17 | rejected |

The retracement results are worth internalizing: every "get a better
price" variant made things *worse*, because the strongest moves - the
ones producing the big winners - never come back to fill a limit order.
Waiting for a discount systematically filters you OUT of the best trades
and INTO the marginal ones. Chasing entry-price perfection is a losing
refinement for a trend-following entry.

The one adopted fix - excluding hour 7 UTC (London open, first-hour
whipsaw) alongside the previously-validated hour 9 (EU/UK data releases)
- moves the full 5-year default result to:

| Metric | Before (hour 9 only) | After (hours 7+9) |
|---|---|---|
| Trades | 131 | 115 |
| Win rate | 54.96% | 57.39% |
| Profit factor | 2.01 | **2.26** |
| Total return | +57.21% | **+60.62%** |
| Max drawdown | -9.97% | **-7.90%** |

(Confirmed identical in both the numpy sweep engine and
`gold_bot/backtester.py`.) Note it improves *net dollars* as well as
quality metrics - the 16 excluded trades were net losers, not just
low-quality winners.

### DCA/grid mode - hold through sideways, average into losers, exit on trend reversal

A specific request: instead of a fixed ATR stop-loss, hold through
sideways moves, add another leg every $2 adverse move (DCA/martingale-
style averaging into a losing position), and only close the whole
position when the bot detects a trend reversal - no other exit.

**This is a fundamentally different risk model from everything else in
this project.** Every mode documented above caps the loss on a single
trade via a hard ATR-based stop. This design removes that cap entirely -
loss is bounded only by how long it takes the trend-reversal condition to
fire, which has no guaranteed maximum. That's the same *category* of risk
(unbounded downside) that wiped a real MT5 account earlier in this
project via `equity_step` compounding - here the mechanism is different
(no stop instead of growing lot size) but the failure mode is the same
shape: a real account cannot survive an adverse move that outlasts a
backtest's lucky historical recovery.

Implemented as `sizing_mode: "dca_grid"` in
`gold_bot/risk_manager.py`/`backtester.py` (`run_backtest_dca_grid()`,
a separate engine from the standard `run_backtest()` since the exit
logic is structurally different) and `mql5/GoldBot_DCAGrid.mq5`. Tested
on the real 5-year XAUUSD M5 dataset, $1000 fixed base capital, 2% risk
per $2-adverse-move leg:

**Without any hard stop** (exit only on trend reversal, exactly as
requested):

| | Trades (legs) | Win % | PF | Return/5yr | Worst single-grid open loss |
|---|---|---|---|---|---|
| Full period | 146 | 34.3% | 1.69 | +243.8% | -$655.90 (**-65.6%** of $1000) |

The strategy happened to be net profitable on this particular 5-year
history - but at one point during it, an open grid's floating loss
reached **65.6% of the entire account** before the trend-reversal
condition finally fired and the position recovered. That recovery is one
specific historical path, not a guaranteed property of the design - nothing
stops a future adverse move from taking longer to reverse than this one
did, and there is no floor if it doesn't. This backtest also does not
model broker margin calls: several simultaneous legs (e.g. 5 × 0.1 lot on
gold) represent tens of thousands of dollars of notional exposure against
$1000 of capital, and most brokers would force-liquidate the position via
a stop-out long before a -65% floating loss, at a worse price than this
backtest assumes.

**With a catastrophic hard stop added** (closes the whole grid if
floating loss breaches `dca_hard_stop_pct` of base capital, whichever
fires first - trend reversal or hard stop):

| hard stop | Return/5yr | Worst single-grid open loss | Hard-stop triggers |
|---|---|---|---|
| 15% (recommended default) | **+242.0%** | **-$378.90 (-37.9%)** | 5 |
| 20% | +234.6% | -$378.90 (-37.9%) | 3 |
| 30% | +193.3% | -$655.90 (-65.6%) | 2 |
| 50% (effectively none) | +193.3% | -$655.90 (-65.6%) | 1 |

Counterintuitively, the 15% hard stop is not just safer, it's **more
profitable** than no hard stop at all (+242.0% vs. +193.3%) - cutting a
slow-recovering grid early frees the fixed capital to redeploy into the
next signal instead of staying tied up waiting for a reversal that may
take a long time. `dca_hard_stop_pct` therefore defaults to 15% and
`RiskManager`/the MQL5 EA both refuse to run with it disabled or set to 0.

**Validated on train/test, with an important caveat about drawdown
measurement:**

| | Trades | PF | Return | Continuous-curve DD | Worst single-grid open loss |
|---|---|---|---|---|---|
| Train (2020-08 to 2023-08) | 81 | 2.06 | +185.2% | -44.1% | -$207.95 (-20.8%) |
| Test (2023-08 to 2025-08) | 65 | 1.33 | +58.6% | **-65.4%** | **-$378.90 (-37.9%)** |

The test period's max drawdown, measured on its own (as if $1000 were
deployed fresh right when the test period starts), is **worse** than the
figure that shows up in the full continuous 5-year backtest (-44.1%) -
because by the time the continuous backtest reaches the test period,
accumulated profit from the train years provides a cushion that a
freshly-funded account wouldn't have. **The -37.9% worst-single-grid
number, not the smaller continuous-curve figure, is the honest estimate
of what a real $1000 account starting today would risk.**

**Recommendation:** if you use this mode, `dca_hard_stop_pct` must stay
enabled (15% is both the safest and the most profitable setting tested).
Understand that even with the hard stop, a single grid can still lose
~38% of the account's fixed capital before closing, which happened twice
in 5 years of real data - this is a materially higher risk profile than
`fixed_capital_percent_risk` (the default mode), where a single trade's
max loss is capped at `risk_per_trade_pct` (2%) by design. This mode is
provided because it was explicitly requested and tested honestly, not
because it's recommended over the default for a small account.

### Multi-trigger experiment - trying to raise trade count without losing quality

131→115 trades in 5 years (~2/month) prompted the obvious question: can
more entries be added without destroying the edge? Instead of loosening
the existing entry, five ADDITIONAL independent triggers were tested
*inside the full validated filter stack* (M5+M15+H1 trend alignment,
session, hour exclusions, trend-strength, ATR expansion) - the idea being
each trigger catches a different kind of entry within the same
high-quality context:

| Trigger (inside the same filter stack) | Trades | Win % | PF | Net/5yr |
|---|---|---|---|---|
| T1 RSI pullback cross (current entry) | 115 | 57.4% | **2.26** | **+$303** |
| T2 MACD histogram sign flip | 959 | 36.4% | 0.87 | -$396 |
| T3 Stochastic K/D cross | 825 | 37.7% | 0.92 | -$215 |
| T4 price reclaims EMA-fast | 887 | 39.2% | 1.02 | +$43 |
| T5 relaxed T1 (lookback 12, threshold +10) | 469 | 41.8% | 1.08 | +$109 |
| T6 inside-bar breakout | 1,051 | 35.7% | 0.86 | -$476 |

Every union of triggers was also tested (T1+T2, T1+T4, T1+T2+T3, ... on
full/train/test): **all of them collapse the result** - the best union
(T1+T4) manages PF 1.03 and +$67, because T1's 115 good trades get
drowned in ~800 mediocre ones. Even T5, which is just the current entry
with slightly relaxed thresholds, drops PF from 2.26 to 1.08 while
quadrupling trades.

Two conclusions worth keeping:
1. **The filter stack is not the edge.** The exact pullback-resume
   sequence of the current entry (recent oversold → RSI crosses back with
   MACD confirming) is the edge; the filters only refine it. Running
   *other* textbook triggers through the same filters produces
   noise-level results (PF 0.86-1.08), which is why "just add more
   setups" fails.
2. **~2 trades/month at PF 2.26 is what a real after-cost edge on gold M5
   looks like.** The honest ways to get more out of it are raising risk
   per trade within the documented drawdown tradeoffs (see the
   fixed-capital risk table), not adding lower-quality entries - every
   variant of "more trades" tested in this project has ended at PF ≤ 1.1.

### R:R ratio and pyramiding - one adopted, one rejected

Two more pro-trader ideas were tested: (1) widen the reward:risk ratio to
5:3 (~1.67, vs. the previous 2.5:2.0 ATR = 1.25) so winners pay more per
trade, and (2) pyramiding ("nhồi lệnh") - add a second/third position
when a trade is moving favorably, on the theory that a confirmed trend
deserves more size. Both were cross-checked against
`gold_bot/backtester.py` (exact match) before trusting results.

**R:R ratio 5:3** - several ATR magnitudes at that ratio, single position:

| SL / TP (ATR) | Full PF | Full net | Train PF | Test PF |
|---|---|---|---|---|
| 2.0 / 2.5 (previous, ratio 1.25) | 2.26 | +$303 | 1.64 | 3.58 |
| 1.2 / 2.0 (ratio 1.67) | 1.62 | +$298 | 1.11 | 2.71 |
| **1.8 / 3.0 (ratio 1.67, adopted)** | **2.28** | **+$348** | **1.78** | 3.28 |
| 2.4 / 4.0 (ratio 1.67) | 2.07 | +$223 | 1.53 | 3.29 |
| 3.0 / 5.0 (ratio 1.67) | 2.24 | +$199 | 1.68 | 3.51 |

`1.8/3.0` improves PF and net dollars on both the full period and train
independently (1.64→1.78), and while test PF eased slightly (3.58→3.28,
still excellent), test net dollars actually improved ($198→$207) since
the wider stop lets fewer trades get shaken out early. Adopted as the new
`atr_sl_mult`/`atr_tp_mult` default. The other magnitudes at the same
ratio are worse or inconsistent, confirming this isn't just "any 5:3
works" - the absolute ATR distance matters as much as the ratio.

**Pyramiding** - add a leg (each risking a smaller % of the fixed $500 so
total risk stays capped) when price extends further in favor, moving
earlier legs' stops to breakeven once a new leg opens:

| Variant | Full PF | Full net | Train PF | Test PF |
|---|---|---|---|---|
| Baseline: 1 leg, 2% risk | 2.26 | +$303 | 1.64 | 3.58 |
| 2 legs, 1% each, add at +1.0 ATR | 1.50 | +$129 | 1.16 | 2.03 |
| 3 legs, 0.67% each, add at +1.0 ATR | 1.53 | +$107 | 1.15 | 2.14 |
| 2 legs, 1% each, add at +1.5 ATR | 1.49 | +$103 | 1.32 | 1.70 |

Every pyramiding variant **cuts profit factor and net profit roughly in
half in every period** - full, train, and test all agree, no exceptions.
The reason is the same one found in the multi-trigger experiment: adding
a leg requires more trades to fire, and the additional trades are lower
quality than the original entry (win rate on the pyramid legs drags the
blended win rate from 57% down to 45-48%). The tight 1.0-ATR trailing
stop that already lets winners run is doing the "let it ride" job
pyramiding is meant to do - stacking more entries on top just adds noise.
**Rejected**, not adopted.

### Economic calendar (news) filter - tested with real data, rejected

The `excluded_hours: [7, 9]` filter already blocks fixed UTC hours that
tend to coincide with scheduled releases, but that's a blunt proxy - it
blocks those hours every day, news or not. A more precise version was
tested: use the actual Forex Factory economic calendar (real event
timestamps, not just typical hours) to skip entries within a window of
any **High-impact USD event** (NFP, CPI, FOMC statements, Fed Chair
speeches, ISM PMIs, retail sales, unemployment - 1,100 such events in the
covered range). Data: `data/calendar/ff_calendar_2020-2023.csv`, scraped
from Forex Factory by the public `spoluan/forex-factory-scraper` project.
Timezone was verified (fixed UTC+8 offset) by cross-checking known NFP
release times (8:30am ET) against the file's stated local times across
both EST and EDT periods, confirming the conversion held in both DST
states.

**Data limitation, disclosed upfront:** this source's scrape stops at
2023-12-22, so it covers most of the project's usual train period
(2020-08 to 2023-08) plus a few extra months, but **none** of the
2023-2025 test period. Validated instead via an internal split of the
calendar-covered range (early: 2020-08 to 2022-06, late: 2022-06 to
2023-12) as the closest available substitute.

While building this, a real bug was caught and fixed before trusting any
result: the first implementation converted timestamps to integers via
numpy's `.view('int64')`, which silently assumes nanosecond-precision
`datetime64[ns]` - but the XAUUSD index is `datetime64[us]` (microseconds,
pandas' newer default), so the comparison was off by a factor of 1000 and
the filter matched **zero bars out of 350,903** at every window size
tested, which produced identical "before/after" numbers that looked like
"the filter never triggers" instead of a bug. Fixed by switching to
`pd.merge_asof` for the nearest-event lookup, which handles dtype
alignment correctly - re-verified with a sanity check (13,722 of 350,903
bars fall within 60 minutes of a high-impact event, matching the ~13%
back-of-envelope estimate from event frequency × window width).

Results, full calendar-covered period (2020-08 to 2023-12):

| Filter | Trades | Win % | PF | Return |
|---|---|---|---|---|
| None (baseline) | 76 | 51.3% | 1.76 | +30.5% |
| Skip ±15min around High USD news | 61 | 49.2% | 1.50 | +16.2% |
| Skip ±30min | 55 | 47.3% | 1.51 | +15.6% |
| Skip ±60min | 48 | 45.8% | 1.30 | +8.4% |
| Skip ±120min | 44 | 43.2% | 1.24 | +6.5% |
| Skip ±240min | 40 | 42.5% | 1.18 | +4.5% |

Every window size makes the strategy **worse**, monotonically - the wider
the exclusion, the worse the result. The internal early/late split
confirms this isn't reliable even where it looks locally positive:

| | Trades | PF | Return |
|---|---|---|---|
| EARLY baseline | 40 | 1.86 | +17.2% |
| EARLY skip ±30min | 32 | **1.14** | +2.8% |
| LATE baseline | 36 | 1.67 | +13.2% |
| LATE skip ±30min | 23 | **2.17** | +12.8% |

The filter roughly halves performance in the early sub-period but
improves it in the late one - opposite directions, the same
inconsistency test that rejected other candidates earlier in this
README. **Rejected.**

**Why this is the opposite of the intuitive "avoid news" expectation:**
the entry only fires *after* RSI pullback + MACD confirmation, meaning by
construction it enters after a move has already started confirming
direction - not at the news release itself. A big NFP or CPI surprise
often *is* the catalyst for the clean trending move this strategy is
built to catch; excluding the hours around it removes some of the
strongest trend-continuation trades, not just noise. This differs from
`excluded_hours: [7, 9]`, which targets specific *pre-London-open*
whipsaw hours unrelated to any particular event - a different, narrower
mechanism that survived validation earlier in this README precisely
because it wasn't about news timing at all.

### TradingView indicator sweep - 12 popular indicators tested as confirmation filters

Every indicator implemented from scratch (matching TradingView's standard
formulas) that hadn't already been tried in this project - SuperTrend,
Ichimoku Cloud (price vs. Kumo + Tenkan/Kijun cross), Parabolic SAR, CCI,
Williams %R, Hull Moving Average slope, Vortex Indicator, Keltner
Channel position, Donchian breakout, Awesome Oscillator, and DMI (+DI/-DI)
- was layered as a confirmation filter on top of the full validated entry
(same method that found H1+ATR-expansion worked earlier):

| Indicator filter | Trades | Win % | PF | Return/5yr | Max DD |
|---|---|---|---|---|---|
| **None (baseline)** | **115** | **57.4%** | **2.28** | **+69.6%** | **-9.2%** |
| SuperTrend agrees | 28 | 57.1% | 2.40 | +20.5% | -5.4% |
| Ichimoku (price vs. cloud) | 59 | 54.2% | 1.92 | +28.7% | -7.4% |
| Ichimoku Tenkan/Kijun cross | 8 | 50.0% | 1.29 | +1.6% | -5.2% |
| Parabolic SAR agrees | 90 | 54.4% | 1.98 | +44.8% | -9.7% |
| CCI > 0 / < 0 | 53 | 47.2% | 1.36 | +11.1% | -8.5% |
| CCI not extreme (±150) | 108 | 57.4% | 2.17 | +60.6% | -9.8% |
| Williams %R not extreme | 115 | 57.4% | 2.28 | +69.6% | -9.2% |
| Hull MA slope agrees | 52 | 51.9% | 1.72 | +20.0% | -8.4% |
| Vortex VI+/VI- agrees | 19 | 52.6% | 1.95 | +10.9% | -3.7% |
| Keltner Channel mid position | 113 | 57.5% | 2.28 | +68.3% | -9.2% |
| Awesome Oscillator agrees | 3 | 100% | ∞ | +8.6% | -1.2% |
| DMI (+DI/-DI) agrees | 60 | 55.0% | 2.17 | +36.1% | -8.9% |

None beat the baseline on a risk-adjusted basis after accounting for
sample size. **SuperTrend** looked like the standout (PF 2.40 > 2.28) and
was checked on train/test the way every other candidate in this project
has been:

| | Trades | PF | Return |
|---|---|---|---|
| Train, baseline | 67 | 1.78 | +28.2% |
| Train, +SuperTrend | 19 | 2.42 | +13.9% |
| Test, baseline | 48 | 3.28 | +41.3% |
| Test, +SuperTrend | 9 | 2.37 | +6.6% |

**Rejected.** The higher PF is real but comes entirely from throwing away
trades - 9 trades in a 2-year test window is far too small to trust (the
same failure mode as the earlier-rejected "ADX rising" filter), and net
profit collapses in both periods despite the prettier PF. Williams %R and
Keltner-mid barely filtered anything (115→115 and 113 trades) - not
useful, just redundant with conditions the entry already implies. CCI,
Ichimoku, Parabolic SAR, Hull MA, Vortex, and DMI all reduce both trade
count and profit factor together - straightforward net negatives, no
train/test check needed to reject them.

**Conclusion, consistent with every other filter search in this
project:** classic TradingView trend/momentum indicators mostly measure
the same underlying trend the current EMA/RSI/MACD stack already
captures, so requiring them to "agree" just prunes trades without adding
real information - and the ones that prune enough to look good on PF do
so by shrinking the sample past the point of being trustworthy.

### Trailing-stop tuning and partial profit-taking - both confirm current settings are already near-optimal

Two more exit-side ideas were tested against the 1.8/3.0 SL/TP default:

**Trailing-stop ATR multiplier** (currently 1.0):

| trail_mult | Full PF | Train PF | Test PF |
|---|---|---|---|
| 0.7 (tighter) | 1.71 | 1.23 | 2.55 |
| 0.85 | 2.00 | 1.44 | 3.14 |
| **1.0 (current)** | **2.28** | **1.78** | **3.28** |
| 1.2 | 2.06 | 1.63 | 2.90 |
| 1.5 (looser) | 1.65 | 1.39 | 2.15 |

1.0 is the peak in all three periods independently - tighter cuts winners
short before they run, looser gives back too much on the way down.
Already optimal; not changed.

**Partial profit-taking** (scale out 50% at N× initial risk, move the
remaining 50%'s stop to breakeven, let it trail) - the mirror image of
pyramiding: locks in profit and *reduces* risk instead of adding it:

| Scale-out level | Full PF | Full net | Train PF | Test PF |
|---|---|---|---|---|
| None (current) | **2.28** | **+$348** | **1.78** | 3.28 |
| 50% at 0.5R | 1.37 | +$91 | 1.11 | 1.90 |
| 50% at 0.75R | 1.85 | +$219 | 1.40 | 2.76 |
| 50% at 1.0R | 2.03 | +$276 | 1.47 | 3.17 |
| 50% at 1.5R | 2.14 | +$308 | 1.57 | 3.26 |

Scaling out gets closer to the baseline as the trigger level rises (1.5R
is close but still below baseline on every metric), never beats it. The
1.0-ATR trailing stop is already capturing full winners better than any
scale-out variant that gives up half the position early. Confirms: don't
fix what isn't broken - the current exit logic is a local optimum among
everything tested here.

### Multi-pair test - the edge does not transfer to FX pairs

The identical framework (same entry, same filter stack, timeframes mapped
one step up: signals on M15, HTF M15→H1, HTF2 H1→H4) was run on 10 years
(2012-2022) of real M15 data for 11 FX pairs plus XAUUSD-M15 as the
reference row, $500 fixed capital, 2%/trade, per-pair typical retail
spreads. Data: public ejtraderLabs/historical-data dataset
(`data/*_m15.csv`), MT5 server timestamps normalized to UTC, integer
price scaling normalized per pair.

| Pair | Trades | Win % | PF | Net/10yr | Train PF | Test PF | Verdict |
|---|---|---|---|---|---|---|---|
| AUDUSD | 100 | 41.0% | 1.10 | +$29 | 1.22 | 0.92 | fail (test loses) |
| XAUUSD M15 (reference) | 145 | 35.9% | 1.03 | +$13 | 1.01 | 1.08 | breakeven |
| GBPJPY | 115 | 33.0% | 0.82 | -$76 | 0.79 | 0.89 | fail |
| AUDJPY | 78 | 35.9% | 0.79 | -$57 | 0.58 | 1.28 | fail |
| USDCHF | 151 | 33.1% | 0.68 | -$193 | 0.86 | 0.47 | fail |
| EURGBP | 172 | 32.6% | 0.64 | -$249 | 0.78 | 0.41 | fail |
| USDCAD | 195 | 32.3% | 0.62 | -$291 | 0.60 | 0.66 | fail |
| GBPUSD | 148 | 27.7% | 0.59 | -$247 | 0.58 | 0.62 | fail |
| USDJPY | 119 | 31.9% | 0.55 | -$200 | 0.58 | 0.52 | fail |
| EURUSD | 129 | 27.9% | 0.54 | -$234 | 0.65 | 0.44 | fail |
| EURJPY | 97 | 32.0% | 0.53 | -$163 | 0.61 | 0.41 | fail |
| EURCHF | 113 | 25.7% | 0.50 | -$247 | 0.32 | 0.92 | fail |

To rule out "the gold-tuned filters are killing the FX pairs," the sweep
was repeated with the core strategy only (no trend-strength threshold, no
hour exclusions, no H1 confirmation, no ATR expansion): **every symbol got
worse**, including XAUUSD-M15 itself (1.03 → 0.78). The filters help
everywhere; the core edge simply doesn't exist outside gold.

Conclusions:
1. **No FX pair is suitable for this strategy.** The best (AUDUSD)
   is marginal on the full period and loses in the test split. EURUSD -
   the most-traded pair in the world - is one of the worst (PF 0.54, 27.9%
   win rate), consistent with the well-known tendency of FX majors to
   mean-revert intraday, which is fatal for a trend-pullback entry.
2. **Even gold itself is only breakeven on M15 with M5-tuned
   parameters** - the edge is specific to the symbol AND the timeframe
   (and possibly the 2020-2025 regime; the M15 test covers 2012-2022).
   "It works on gold M5" does not mean "it works on gold."
3. Caveats: FX results use approximate constant quote→USD conversion
   rates and assumed typical retail spreads; MT5 server-time normalization
   ignores DST (±1h on session boundaries). None of these approximations
   is remotely large enough to flip PF 0.5-0.8 into profitability.

### Scalping methods - all tested with real costs, 9 of 10 lose money

A sweep of scalping-style methods (small ATR targets, max hold 1 hour, up
to 10 trades/day) on the same real 5-year M5 data, $500 fixed capital, 1%
risk per trade, real costs (25-point spread + 5-point slippage per side).
The backtest engine for this sweep was cross-checked against
`gold_bot/backtester.py` on an identical config (exact match: 131 trades,
PF 1.29, $687.50 final) before any result below was trusted.

| Method (TP/SL in ATR, hold ≤ 12 bars) | Trades | Win % | PF | Net/5yr | Max consec. losses | Worst month |
|---|---|---|---|---|---|---|
| Main-signal entries, TP 0.5/SL 1.0 | 137 | 66.4% | 0.88 | -$29 | 4 | -$21 |
| Main-signal entries, TP 1.0/SL 1.0 | 136 | 54.4% | 1.10 | +$31 | 5 | -$21 |
| EMA5/20 cross scalp, TP 0.5 | 2,426 | 56.3% | 0.58 | -$2,277 | 7 | -$104 |
| EMA5/20 cross scalp, TP 1.0 | 2,389 | 43.3% | 0.71 | -$1,982 | 13 | -$117 |
| Momentum burst (body>1.2 ATR), TP 0.5 | 3,769 | 55.0% | 0.55 | -$3,942 | 11 | -$163 |
| 12-bar breakout scalp, TP 0.5 | 8,017 | 55.7% | 0.57 | -$7,878 | 12 | -$240 |
| 12-bar breakout scalp, TP 1.0 | 6,929 | 42.9% | 0.70 | -$6,073 | 16 | -$224 |
| EMA20 touch-and-go, TP 0.75 | 7,027 | 49.5% | 0.68 | -$5,877 | 11 | -$219 |
| Stochastic 30/70 trend scalp, TP 0.5 | 2,200 | 57.1% | 0.61 | -$1,923 | 7 | -$115 |
| Stochastic trend scalp, TP 1.0 | 2,166 | 44.1% | 0.74 | -$1,633 | 16 | -$95 |
| **Main strategy (not scalping, baseline)** | **131** | **55.0%** | **2.01** | **+$286** | 7 | -$30 |

(Net figures below -$500 mean the fixed-lot simulation kept trading past
the point a real $500 account would already have been wiped out — a real
account dies at the first -100%.)

The one "profitable" row (+$31 over five years, PF 1.10) is not an
independent scalping method — it is the main strategy's own entries with
the winners cut short at 1 ATR, which destroys 89% of the profit the same
entries produce with the full exit logic (+$286). Every genuinely
scalping-frequency method (2,000-8,000 trades) lost badly despite several
having win rates above 55%.

The structural reason is arithmetic, not tuning: round-trip cost here is
0.35 in price terms (spread 0.25 + slippage 2×0.05) against a mean M5
ATR of ~1.5. A 0.5-ATR take-profit is ~0.76 of price movement, so costs
consume ~46% of every winner, while losers pay the same toll. High win
rates cannot overcome an average loss roughly twice the average net win —
which is exactly the shape every row above shows (avg loss ≈ $5.15 vs.
net win ≈ $2-3 after costs at TP 0.5). Scalping ads showing high win
rates are exploiting precisely this blind spot: win rate is the number
they show, cost-adjusted expectancy is the number that empties the
account. On M1 the same arithmetic gets ~2x worse (ATR shrinks ~√5 while
spread stays fixed), so no M1 test is needed to know it's worse - the
cost share per trade rises above 100% of the median winner.

### Confluence filters - stacking independent signals for higher-quality entries

Rather than swap the entry pattern (which the sweeps above show doesn't
transfer the edge), a set of *additional* confirmation filters were tested
on top of the existing entry, requiring several independent signals to
agree before firing - the idea being fewer, higher-conviction trades
rather than more trades:

| Extra filter added to main strategy | Trades | Win % | PF | Return/5yr | Max DD |
|---|---|---|---|---|---|
| None (baseline) | 163 | 51.5% | 1.69 | +55.8% | -12.7% |
| 3rd timeframe (H1) trend alignment | 137 | 54.0% | 1.91 | +55.6% | -9.97% |
| ADX ≥ threshold (trending regime required) | 129 | 50.4% | 1.67 | +41.8% | -8.42% |
| ADX rising | 35 | 62.9% | 2.80 | +25.3% | -3.89% |
| Confirmation candle (signal bar closes in trend direction) | 163 | 51.5% | 1.69 | +55.8% | -12.7% |
| ATR expanding (volatility above its own 20-bar average) | 154 | 53.3% | 1.82 | +60.2% | -10.8% |
| RSI(21) agrees with direction | 154 | 52.0% | 1.73 | +55.3% | -11.4% |
| Not overextended from EMA-fast (≤1 ATR) | 130 | 50.8% | 1.52 | +35.2% | -14.7% |
| HTF(M15) RSI not against direction | 162 | 51.2% | 1.65 | +52.7% | -12.7% |
| **H1 alignment + ATR expanding (adopted)** | **131** | **55.0%** | **2.01** | **+57.2%** | **-9.97%** |

Two individually-promising results were set aside rather than adopted:
"ADX rising" alone hits PF 2.80 but only fires 35 times in 5 years - too
small a sample to trust without a lot more data (a handful of lucky
trades can produce a PF that high by chance). "Confirmation candle" did
literally nothing (identical numbers to baseline) because the RSI
cross-up/cross-down condition already implies the signal bar closed in
the trend direction most of the time - it's a redundant filter, not a
real confirmation.

**H1 alignment + ATR expanding** was the strongest genuine combination and
was validated the same way every other filter in this project has been -
independently on the train (2020-08 to 2023-08) and test (2023-08 to
2025-08) regimes, not just the full 5-year blend:

| Regime | Baseline PF | +Filter PF | Baseline Max DD | +Filter Max DD |
|---|---|---|---|---|
| Train (2020-2023) | 1.29 | **1.51** | -12.7% | **-9.97%** |
| Test (2023-2025) | 2.55 | **2.99** | -5.25% | **-3.25%** |

Both profit factor and max drawdown improved in *both* regimes
independently, not just on average - the bar this project requires before
trusting a filter (see the trend-strength and hour-exclusion filters
earlier, and contrast with the rejected calendar-seasonality filter).
This is now `require_htf2_confirmation: true` and `require_atr_expansion:
true` in `config/config.yaml` (both default to `false` in
`StrategyConfig` so existing configs are unaffected unless explicitly
opted in). The cost is fewer trades (131 vs. 163 over 5 years, roughly
20% fewer) in exchange for a meaningfully better win rate, profit factor,
and drawdown - a reasonable trade for a small ($500) account where
drawdown recovery matters more than trade frequency.

## Risk management

`gold_bot/risk_manager.py` centralizes every risk rule so backtest and live
trading use identical logic:

- `max_trades_per_day` and `max_concurrent_trades` caps.
- `max_daily_loss_pct` circuit breaker — once tripped, no new trades open
  until the next calendar day (UTC).
- Optional ATR-based trailing stop that only ever moves in the trade's
  favor.
- Position sizing, controlled by `risk.sizing_mode`:
  - **`fixed_capital_percent_risk`** (current default) — same ATR-normalized
    lot math as `percent_risk` below, but the reference capital is always
    the fixed `base_equity` (e.g. $500), never the live/floating equity.
    Profit and loss are still tracked (`self.equity`, shown in reports,
    used for the daily-loss circuit breaker via `base_equity` too), they
    just never feed back into the lot-size calculation. See "Fixed-capital
    sizing" below for why this replaced `equity_step` as the default.
  - **`percent_risk`** (the textbook compounding approach) — lot size
    computed so a stop-out risks exactly `risk_per_trade_pct` of *current*
    equity. Risk is normalized automatically against the stop distance
    (wider ATR stop → smaller lot), but because it compounds, a winning
    streak inflates the lot size right before a losing streak hits it —
    same failure mode as `equity_step` below, just risk-normalized instead
    of milestone-based.
  - **`equity_step`** (legacy default, kept for backwards compatibility) —
    start at `base_lot` while equity is at `base_equity` ($500); add
    `lot_step` for every `equity_step_usd` ($100) of profit above that,
    remove `lot_step` for every $100 of loss, never going below `min_lot`.
    **This does not normalize risk against the stop distance** — the lot
    is fixed by the equity milestone alone, so the dollar risk of a given
    trade moves with ATR/volatility at entry time instead of staying
    constant. It also **compounds**: lot size grows off accumulated profit,
    which is what caused a real MT5 Strategy Tester account to blow up —
    see "Fixed-capital sizing" below. Not recommended for small accounts.
  - **`fixed_lot`** — a literal constant lot (`base_lot`), ignoring both
    equity and stop distance entirely. Simplest option, but dollar risk per
    trade is uncontrolled when ATR widens (a volatile entry risks more $
    than a calm one, with no normalization at all).

### Fixed-capital sizing (why the default changed from `equity_step`)

A real MT5 Strategy Tester run on `GoldBot_LotStep_0.06.mq5` (compounding
`equity_step` sizing, $500 starting balance) hit 100.26% max drawdown and
stopped trading after only 30 trades, roughly a year into an 8-year test
window. The cause wasn't a code bug: early wins pushed `equity_step`'s lot
size up (it compounds by design), and when a losing streak followed
(-$365.52 across 7 trades) it hit at the now-larger lot size, wiping the
account. Any *aggregate* backtest drawdown number (e.g. -8.6% in the table
below) is an average across the whole test — it says nothing about whether
one specific bad stretch, hitting after a specific run of wins, can drive
equity to zero. A real account can't survive that; a backtest average
doesn't warn you about it.

The fix: **stop computing lot size from floating/accumulated equity.**
`fixed_capital_percent_risk` and `fixed_lot` both anchor position size to a
capital number that never moves (`base_equity`), no matter how much the
account has actually won or lost. Profit/loss is still tracked and
reported — it just can't inflate the next trade's risk.

**Note:** the table below predates the confluence filters, hour-7
exclusion, and 5:3 R:R ratio adopted later in this README (it used the
163-trade signal set, not the current 115-trade one) - kept for the
sizing-mode comparison it makes (fixed-capital vs. equity_step vs.
fixed_lot), which still holds. See "Increasing profit further" below for
an up-to-date risk/trade table on the actual current default.

Full 5-year real-data comparison, same signals/filters, `fixed_capital_percent_risk`:

| Base capital | risk/trade | Trades | Win % | PF | Return/5yr | Max DD | Final equity |
|---|---|---|---|---|---|---|---|
| $500 | 1% | 163 | 51.5% | 1.66 | +27.4% | -6.6% | $637 |
| $500 | 2% (**default**) | 163 | 51.5% | 1.69 | +55.8% | -12.7% | $779 |
| $500 | 3% | 163 | 51.5% | 1.68 | +81.9% | -19.8% | $909 |
| $500 | 5% | 161 | 52.2% | 1.72 | +142.1% | -28.2% | $1,210 |
| $500 | 8% | 159 | 52.8% | 1.77 | +238.2% | -39.9% | $1,691 |
| $500 | 10% | 159 | 52.8% | 1.77 | +298.6% | -49.5% | $1,993 |
| $1000 | 1% | 163 | 51.5% | 1.69 | +27.9% | -6.4% | $1,279 |
| $1000 | 2% | 163 | 51.5% | 1.71 | +58.1% | -12.6% | $1,581 |
| $1000 | 3% | 162 | 51.9% | 1.71 | +85.9% | -19.3% | $1,859 |
| $1000 | 5% | 161 | 52.2% | 1.74 | +145.0% | -28.1% | $2,450 |
| $1000 | 8% | 159 | 52.8% | 1.77 | +239.3% | -39.7% | $3,393 |
| $1000 | 10% | 159 | 52.8% | 1.78 | +301.6% | -49.2% | $4,016 |

`$500`- and `$1000`-base results are near-identical in % terms at the same
`risk_per_trade_pct`, as expected — this mode is scale-invariant since it
never looks at live equity.

For reference, `fixed_lot` (no ATR/equity normalization at all) on $500,
and the old `equity_step 0.02/$100` (compounding) at the same $500 base:

| Sizing | Trades | Win % | PF | Return/5yr | Max DD | Final equity |
|---|---|---|---|---|---|---|
| equity_step 0.02/$100 (legacy default, compounds) | 163 | 51.5% | **2.35** | **+127.8%** | -8.6% | $1,139 |
| fixed_lot 0.02 | 163 | 51.5% | 1.97 | +56.5% | -8.6% | $782 |
| fixed_capital_percent_risk 2% (new default) | 163 | 51.5% | 1.69 | +55.8% | -12.7% | $779 |

**The honest tradeoff**: `equity_step`'s headline PF (2.35) and return
(+127.8%) look better than the fixed-capital numbers because compounding
lets winners size up — but that's exactly the mechanism that turned one bad
losing streak into a total account wipeout on a real MT5 run. The
fixed-capital numbers (PF ~1.7, +55.8%/5yr at 2%/trade) are lower but
represent risk that stays bounded to a percentage of a number that never
changes — a losing streak costs the same dollars whether it happens on
day 1 or year 4. If you want higher return and are willing to accept the
real risk of a compounding blowup, `percent_risk` or `equity_step` are
still available; they are not recommended for accounts under ~$2,000 where
a single bad streak is catastrophic rather than a paper loss.

**The actual current `config/config.yaml` default** combines this sizing
with the confluence filters from "Confluence filters" above
(`require_htf2_confirmation` + `require_atr_expansion`, both `true`),
which was not yet the case in the sizing comparison table above (that
table used only the entry logic, not the confluence filters). With both
turned on:

| Metric | Value |
|---|---|
| Trades | 115 |
| Trades | 97 with the price-action filter (115 without) |
| Win rate | 56.7% (54.8% without; 57.39% was reported before the cost fix) |
| Profit factor | **2.39** (2.05 without; 2.28 before the cost fix) |
| Total return (fixed_capital_percent_risk 2%, $500) | **+65.9%** / 5 years (+60.9% without; +69.57% before the cost fix) |
| Max drawdown | **-7.4%** (-10.0% without) |

(These figures include the hour-7 exclusion from the loss post-mortem and
the 5:3 R:R ratio from "R:R ratio and pyramiding" below.)

### $500 account backtest (legacy `equity_step` numbers - superseded above)

These numbers are kept for history; the current default is
`fixed_capital_percent_risk` (see "Fixed-capital sizing" above) since
`equity_step` is the compounding mode responsible for a real MT5 account
blowup. With `backtest.initial_balance: 500`, the `equity_step` sizing
below, and both the trend-strength and hour-of-day filters described
earlier, the full 5-year real-data backtest gives:

| Metric | Value |
|---|---|
| Trades | 163 |
| Win rate | 51.53% |
| Profit factor | 2.35 |
| Total return | +127.78% / 5 years ($500 → $1,138.90) |
| Max drawdown | -8.6% |

(The `equity_step` vs. `percent_risk` sizing comparison table below predates
both filters - it was run on the original 264-trade signal set to choose
the sizing parameters. The filters change which trades fire, not how lots
are sized, so the sizing conclusion - `equity_step 0.02/$100` wins on
risk-adjusted terms - still holds, but the absolute numbers below are from
before the filters and are superseded by the table above.)

This sizing choice came from grid-searching the `equity_step` parameters
themselves (`base_lot`/`lot_step` of 0.01 vs 0.02, `equity_step_usd` of 50
vs 100) alongside `percent_risk` at several risk levels, all on the same
$500 starting balance:

| Sizing | Return / 5yr | Max DD | Final equity |
|---|---|---|---|
| equity_step 0.01/$100 | +20.35% | -7.4% | $602 |
| equity_step 0.01/$50 | +30.81% | -7.74% | $654 |
| **equity_step 0.02/$100 (current default)** | **+61.62%** | **-14.13%** | **$808** |
| equity_step 0.02/$50 | +57.96% | -19.76% | $790 |
| percent_risk 2%/trade | +48.05% | -22.05% | $740 |
| percent_risk 3%/trade | +70.52% | -30.91% | $853 |
| percent_risk 5%/trade | +126.77% | -45.39% | $1,134 |

`equity_step 0.02/$100` had the best profit factor (1.45 at the time) and a
better return-to-drawdown ratio than any `percent_risk` level tested, which
is why it's the default - but as always, past backtest performance doesn't
guarantee this ordering holds on future data.

### Updated risk/return ceiling after the trend-strength filter

The "why not just raise risk_per_trade_pct" table further down was run
before the trend-strength filter existed. With the filter, the achievable
monthly-compounded-return ceiling roughly doubled - re-running the same
`percent_risk` sweep on a $1,000 account:

| risk/trade | Annualized monthly rate | Max drawdown |
|---|---|---|
| 1% | 0.39%/mo | -6.4% |
| 3% | 1.12%/mo | -18.3% |
| 5% | 1.89%/mo | -25.9% |
| 8% | 2.99%/mo | -35.5% |
| 10% | 3.58%/mo | -42.4% |
| 12% | 4.10%/mo | -48.7% |
| 15% | 4.76%/mo | -57.5% |
| 20% | 5.57%/mo | -68.6% |
| 25% | 5.99%/mo | -77.7% |
| 30% (near the ceiling) | 6.01%/mo | -85.7% |

The peak achievable monthly rate is now ~6%/month (vs. ~3%/month before
this filter) but plateaus there - 25% and 30% risk give almost the same
monthly rate while drawdown gets dramatically worse, the same
diminishing-then-negative pattern as before, just shifted up. **10%/month
is still not achievable at any risk level even with this improved
strategy** - responsible risk levels (3-8%/trade) give 1-3%/month with
18-36% drawdown, which is still a large improvement over the pre-filter
numbers at the same risk level.

Two caveats specific to a small account: (1) XAUUSD's contract size means
even `min_lot=0.02` is 2 oz — at ~$3,300/oz that's ~$6,600 of notional
exposure against $500 of capital, so check your broker's margin
requirement and leverage before going live, this is not "safe" just
because the position sizing is small in lot terms. (2) with such a small
account, `max_daily_loss_pct` and `max_trades_per_day` matter more than
usual — a string of losses is a bigger percentage swing on $500 than on
$10,000, so don't disable those circuit breakers.

## Broker cost profile (Exness Standard)

The default `backtest` costs in `config/config.yaml` are set for an Exness
Standard account: no commission, all cost inside the spread.

**The advertised "min spread 0.20 pips" does not apply to gold.** That
figure is for major FX pairs, and "min" is a best-case quote under ideal
liquidity, not an average. XAUUSD on a Standard account trades far wider
and widens further around news and the daily rollover. Backtesting gold at
0.20 pips inflates every result — it is the same class of mistake as
removing the loss cap, which is what blew up a live account earlier in
this project. The defaults stay deliberately pessimistic:

| Setting | Value | Why |
|---|---|---|
| `spread_points` | 25 (= $0.25) | Conservative for XAUUSD on a Standard (commission-free) account |
| `commission_per_lot` | 0.0 | Matches Exness Standard's no-commission model |
| `slippage_points` | 5 (= $0.05/side) | M5 entries are market orders; assume they fill worse than the close |

To pin these to your own account, read the live number in MT5 (Market
Watch → right-click XAUUSD → Specification → Spread), sampling both a
quiet session and a news release, then set `spread_points` to the wider of
the two. Costs are the single most sensitive input in this project — the
strategy's edge is roughly 4%/year before costs, so a spread assumption
that is too optimistic can manufacture an edge that does not exist.

One more note on this account type: **1:Unlimited leverage is not a
feature to use.** It removes the broker's margin call as a backstop, which
means nothing external stops a losing position before the balance is gone.
Position sizing here is driven by `risk_percent` against a fixed capital
base, never by available margin, and that should not change regardless of
what leverage the account permits.

## BB + RSI 30/70 with TP swept 3-6 - tested and rejected

A plain Bollinger-Band reversal setup, tested on request: **BUY** when
price closes back inside the lower band with RSI < 30, **SELL** when it
closes back inside the upper band with RSI > 70, flat SL/TP, no trend or
session filter. "TP 3-6" is ambiguous in this project's vocabulary, so
both readings were swept rather than guessed: as ATR multiples and as
absolute dollar moves on gold.

Real XAUUSD M5 data (350,903 bars, 2,809 raw signals), real Exness
Standard costs ($0.25 spread + $0.05 slippage/side, no commission), $500
start, 2% fixed-capital risk. Best cell of each sweep:

| Reading | Best SL/TP | Trades | Win% | Net | PF | Max DD |
|---|---|---|---|---|---|---|
| ATR multiples | SL 2.0 / TP 5.0 | 2,451 | 27.9% | -$1,068 | 0.94 | ruin |
| Absolute USD | SL $4 / TP $5 | 2,455 | 43.5% | -$662 | 0.94 | ruin |

**All 24 combinations lose.** PF ranges 0.84-0.94 across the entire grid;
not one cell clears 1.0. Widening TP raises the payoff but drops the hit
rate by more, and widening SL raises the hit rate but costs more per loss
— the two effects cancel, which is what a strategy with no edge looks
like when you sweep its parameters.

The diagnostic that matters is the zero-cost run:

| Config | PF with costs removed | PF with real costs |
|---|---|---|
| SL $4 / TP $5 | 1.044 | **0.941** |
| SL 2.0 / TP 5.0 ATR | 1.040 | **0.941** |

The raw signal is worth PF ~1.04 — indistinguishable from noise before a
single dollar of cost is paid. Trading costs did not break a good
strategy here; they exposed an empty one. This is also a concrete
demonstration of why the spread assumption above is not a detail: run
this same sweep at the advertised 0.20-pip figure and the table prints
profits.

Ruin is explicit, not theoretical. On the least-bad configuration a $500
account reaches $0 after 2,144 trades (2025-02-07). The -300%/-500%
returns elsewhere in the sweep are the simulation continuing past
bankruptcy; in reality the account is gone once, early.

Why it fails is the same reason recorded twice already in this project:
on XAUUSD M5, price piercing the lower band with RSI < 30 is usually a
downtrend accelerating, not a bottom. This is the third independent
confirmation, alongside the eight rejected top/bottom-catching variants
and the built-in `enable_mean_reversion` mode that ships disabled for
exactly this reason.

## BB as a trend-following trigger - also tested, also rejected

The reversal test above failed because it traded against the trend, so the
obvious follow-up was to keep every validated filter of the default
strategy (EMA 50/100 stack, M15 + H1 confluence, trend-strength gate,
session and excluded-hour filters) and swap **only** the entry trigger
from the RSI pullback to a Bollinger one. Train 2020-2022 / test
2023-2025, shipped 5:3 R:R, real costs. `scripts/experiments/bb_trend_pullback_test.py`.

| Variant | Train PF | Test PF | Trades (train) |
|---|---|---|---|
| **BASELINE (shipped RSI pullback)** | **1.16** | **1.36** | 56 |
| V1 bounce off BB midline | 0.85 | 0.82 | 2,389 |
| V2 midline + MACD | 0.83 | 0.80 | 2,287 |
| V3 lower-band bounce in uptrend | 0.84 | 0.88 | 995 |
| V4 midline + RSI pullback | 0.85 | 0.81 | 1,515 |

All four lose in both regimes, and the trade-count column explains why.
The baseline takes 56 trades in three years; the BB midline trigger takes
2,389. Price bouncing off the midline during an uptrend is a routine
event with no selectivity. **The edge was never in which oscillator fires
the entry — it is in how rarely the entry fires at all.** Replacing a rare
trigger with a common one destroys the thing that made it profitable.

BB was then tried as an additional *filter* layered on the baseline rather
than a replacement:

| Variant | Train PF | Test PF |
|---|---|---|
| BASELINE | 1.16 | 1.36 |
| V5 require price on the trend side of the BB midline | 1.38 (up) | 1.19 (down) |
| V6 require room left to the outer band | 1.03 (down) | 1.50 (up) |

Both look attractive in one regime — and they improve in *opposite*
regimes, which is the signature of noise rather than edge. On a 56-trade
sample, filtering out a dozen trades moves PF from 1.16 to 1.38 by chance
alone. Picking V6 on the strength of its 1.50 test figure would be
selecting a parameter on the test set, which is the definition of
overfitting this project's train/test split exists to prevent.

**All six variants rejected** under the standing rule that a change must
improve both regimes to be adopted. Bollinger Bands are not added to the
strategy in any form.

## Indicator COMBINATION sweep - every pair and triple tested, baseline still wins

The single-indicator sweep above tested 12 indicators one at a time. This
tests every **combination** of 1, 2 and 3 of them layered on the validated
entry — 168 combinations reaching the 20-trade minimum — to answer
directly: which combination makes the most profit?
`scripts/experiments/indicator_combo_sweep.py`.

Results are in R multiples (profit ÷ initial risk) so they do not depend
on lot rounding, and each combination re-walks the timeline rather than
just subsetting the baseline's trade list — filtering a trade out can free
a later signal that was previously shadowed, and ignoring that would
misreport.

| Combination | Trades | Net R | PF | Train PF | Test PF |
|---|---|---|---|---|---|
| Stoch | 113 | +18.6 | 1.29 | 1.21 | 1.37 |
| **BASELINE (no extra filter)** | **115** | **+16.6** | **1.25** | **1.13** | **1.37** |
| Ichimoku + Stoch | 57 | +8.8 | 1.27 | 1.15 | 1.42 |
| SuperTrend + Ichimoku + Stoch | 39 | +8.5 | 1.40 | 1.45 | 1.36 |

**Nothing beats the baseline.** Stochastic tops the profit ranking, and it
does not survive inspection:

* It removes exactly **2 trades** across five years (115 → 113). Both
  happen to be losers, totalling -2.03R. The entire "edge" is those two
  trades.
* On the test period it removes **zero** trades — its PF equals the
  baseline's to four decimals (1.3747 vs 1.3747). It does nothing there.
* Randomisation test: drop 2 trades at random from the baseline, 20,000
  times. **14.1%** of random draws do at least as well as Stochastic.
  p ≈ 0.14 — indistinguishable from luck.

`Ichimoku + Stoch` is the only combination that beats the baseline's PF in
both regimes, and it does so by discarding 58 trades whose combined result
is **+7.76R** — it throws away winners. Net profit falls from +16.6R to
+8.85R. A higher profit factor bought by cutting profit in half is not an
improvement; **PF is not money.**

The clearest overfitting demonstration in this project so far: the
best-on-train combination is `Ichimoku + HullMA + DMI` at **PF 2.44**,
roughly double the baseline, on 10 trades. On the test period it scores
**PF 0.91** — a loss. Ranking 168 combinations on one dataset and picking
the winner is exactly how that result gets produced, which is why the
train/test split is not optional here.

Side finding: the `ATRexp` filter produces results **identical** to the
baseline in every combination it appears in. The ATR-expansion condition
is already implied by the existing entry filters — it is redundant code,
not a filter.

**Conclusion:** across 12 indicators individually, 168 combinations of
them, Bollinger reversal and trend variants, and every other filter search
in this project, no indicator combination has improved on the shipped
EMA/RSI/MACD entry. The strategy's edge comes from selectivity (115 trades
in five years), and every candidate either prunes that sample past the
point of significance or adds nothing the existing filters do not already
capture.

## Breakout / momentum entries ("trade with a strong break") - tested and rejected

Tested on request, and the natural counterpart to the rejected reversal
work: instead of fading an extreme, join it. Four ways of detecting a
strong break — Donchian channel breaks (20/50/100 bars), large momentum
candles (body > k x ATR), range expansion with a decisive close, and
squeeze breaks after an ATR contraction — each at three filter levels
(raw / + M15+H1 trend / + session and hour filters) and two exits (shipped
1.8/3.0 and a wider 2.5/5.0, since breakout systems conventionally need
more room). 60 variants reached the 20-trade minimum.
`scripts/experiments/breakout_momentum_test.py`.

| Criterion | Variants passing |
|---|---|
| Net profit over the full period | **1 of 60** |
| PF > 1 on train | 5 of 60 |
| PF > 1 on test | **0 of 60** |
| PF > 1 on **both** | **0 of 60** |

Not one variant is profitable on the test period. The single full-period
winner is a 2x ATR momentum candle with the full filter stack at SL
2.5/TP 5.0: 361 trades over five years, **+4.07R**, PF 1.02, train PF 1.08
→ test PF 0.96. At 2% risk on $500 that is **+$40 in five years, about $8
a year.** That is noise, not a strategy.

The zero-cost diagnostic explains why, and the answer is different from
the BB case:

| Strategy | Trades | PF with costs removed | PF with real costs |
|---|---|---|---|
| **BASELINE (pullback)** | 115 | **1.475** | **1.252** |
| M2.0 momentum + full filters | 361 | 1.059 | 1.017 |
| R2.0 range expansion | 698 | 1.082 | 0.985 |
| D20 Donchian + filters | 1,866 | 1.001 | 0.945 |
| D20 Donchian raw | 6,679 | **1.003** | 0.920 |

**Breakout has almost no edge even when trading is free.** Raw Donchian
scores PF 1.003 with every cost removed — a coin flip. The baseline scores
1.475. So costs are not what kills breakout here; the signal itself
carries no information. On XAUUSD M5, a strong break does not predict the
next move: price clearing a 20-bar high continues or reverses at close to
even odds. This is the mirror image of the BB reversal finding — piercing
the lower band is not a bottom, and breaking the high is not a
continuation. Both directions of the same naive read of extremes fail.

Per-trade expectancy: baseline **+0.1443R**, best breakout **+0.0113R** —
about 13x worse.

Two secondary observations worth keeping: the full filter stack (trend +
session + hour) produced the best result for *every* trigger family, and
the wider 2.5/5.0 exit beat 1.8/3.0 for *every* breakout trigger. Both
adjustments point the right way; neither can rescue an entry signal that
has no edge to begin with.

## Gold/FX correlation filter - the thesis is right, the timeframe is wrong

Requested design: before entering gold, check AUD/USD, EUR/USD and USD/CHF
(dollar up → gold down) and only trade when they agree.

**Step 1 - is the relationship real?** Measured on the repo's own 10-year
FX data against gold returns, and the answer depends entirely on
timeframe:

| Timeframe | EURUSD | AUDUSD | USDCHF | USD basket |
|---|---|---|---|---|
| M15 | +0.004 | +0.007 | -0.015 | -0.008 |
| H1 | -0.017 | -0.019 | -0.005 | +0.017 |
| H4 | +0.150 | +0.155 | -0.215 | -0.204 |
| **D1** | **+0.404** | **+0.439** | **-0.512** | **-0.542** |
| **W1** | **+0.410** | **+0.540** | **-0.679** | **-0.628** |

At daily and weekly scale the correlation is strong and **every sign
matches the conventional thesis exactly** — AUD/USD and EUR/USD move with
gold, USD/CHF against it, and a USD basket is the strongest signal of all
at -0.54/-0.63. The reasoning behind the idea is sound.

At M15 and H1 it is **zero**. Lagged correlations (FX leading gold by 1, 2
and 4 bars) are also ~0.00, so the pairs do not lead gold either — they
move *with* it, on a slow clock. A bar-to-bar "check the pairs before
entering" rule has no information to work with. This is the same lesson as
the indicator sweeps, arriving from a different direction: a relationship
that is real does not automatically survive at the timeframe you want to
trade.

**Step 2 - test it as a slow regime gate instead**, which is the framing
the data does support: allow gold longs only while the dollar has been
drifting down over the past N hours, shorts only while it drifts up.
`scripts/experiments/fx_correlation_filter_test.py`, 20 variants across
four pairs/baskets × four lookbacks.

The result cannot be trusted, and the reason is worth stating plainly:
**the repo's FX data ends 2022-03-04 while gold M5 runs to 2025-08**,
leaving a ~1.5-year overlap containing just **34 baseline trades** (a
losing stretch for the baseline: -2.56R, PF 0.89). 18 of 20 filters
"improved" on it — which is what happens when any filter prunes a losing
sample. The best, a 12h USD basket, reached PF 1.46 (+4.68R from 19
trades). It does not survive checking:

* Randomisation test: 6.9% of random 19-trade subsets do at least as well
  (p = 0.069) — and 20 variants were tried, so ~1.4 hits this good are
  expected from chance alone.
* Lookback instability: 4h → -1.31R, **12h → +4.68R**, 24h → -2.09R, 72h →
  -1.04R. A real regime effect does not appear at 12 hours and vanish at 4
  and 24.

**Not adopted.** The filter is implemented (`gold_bot/correlation.py`,
`require_usd_confirmation` in config) and **ships disabled**, in the same
spirit as `enable_mean_reversion`: the code is ready, the evidence is not.
The alignment is deliberately strict — FX bars stamped at the same time as
a gold bar are treated as *not yet visible*, since they close at the same
instant, and the filter fails closed when FX history is missing rather
than silently allowing trades. `tests/test_correlation.py` covers both.

To settle this properly you need FX M15 history covering **2022-2025**,
which would raise the overlap from 34 to ~115 baseline trades and allow a
train/test split. Drop those files into `data/` and re-run the script.
Until then, treat the dollar relationship as context for reading the
market, not as a mechanical entry filter.

**On Bitcoin:** there is no BTC data in this repo, so the BTC/gold part of
the thesis was not tested and no claim is made about it either way. It is
worth noting that the BTC argument as usually stated is not falsifiable as
a trading rule — "sometimes inverse, sometimes correlated, depending on
sentiment" describes every pair of assets and produces no entry signal.
Testing it would need a specific rule and BTC M5/M15 history.

## Two-sided martingale grid (BUY+SELL, $1 spacing, TP $1.50, no stop) - tested, catastrophic

Built exactly as requested: a BUY and a SELL opened together, 10 pending
levels per side $1 apart, +0.01 lot per level, basket take-profit $1.50,
no stop-loss anywhere. `gold_bot/two_sided_grid.py`,
`scripts/experiments/two_sided_grid_test.py`, MT5 port in
`mql5/GoldBot_TwoSidedGrid.mq5`.

**The arithmetic, before any backtest.** If one side's ladder fills
completely that is 0.01+0.02+...+0.10 = **0.55 lots = 55 oz**, so every
further $1 against you costs **$55** - while the target for that same
basket is **$1.50**. Opening the full grid costs about **$38.50** in
spread and slippage alone, roughly **26x the profit it is trying to
make**.

**The backtest**, 5 years of real XAUUSD M5 data, real Exness Standard
costs:

| Starting balance | Outcome |
|---|---|
| $500 | **wiped out after 6 days** |
| $1,000 | **wiped out after 6 days** |
| $5,000 | **wiped out after 1,199 days** |
| $10,000 | **wiped out after 1,307 days** |
| $50,000 | **wiped out after 1,643 days** |
| $100,000 | survived, down 72.5% |

On the $500 run it closed **754 baskets and won 753 of them - a 99.9% win
rate - and still lost the entire account.** That is the martingale
signature, not a flaw in the test: each win banks $1.50, and the one loss
is unbounded because nothing closes a losing basket.

**Nothing rescues it.** Every variation was tested:

| Variation | Result |
|---|---|
| As requested ($1 step, TP $1.50) | wiped out, 6 days |
| Wider step ($3 / $5) | wiped out, 31 / 811 days |
| Bigger target ($50) | wiped out, 1,530 days |
| Fewer levels (5) | wiped out, 3 days |
| More levels (20) | wiped out, 6 days |
| Flat 0.01 lot, no martingale | wiped out, 98 days |
| **Zero trading costs** (impossible) | **wiped out, 98 days** |
| Basket loss cap $25 / $50 / $100 / $200 | wiped out in all four |

The zero-cost row is the decisive one: remove every dollar of spread and
slippage and the account still dies, just more slowly. **The problem is
structural, not a matter of tuning or broker costs.**

**Why a big move in either direction loses.** Being hedged on both ends
does not protect the basket - it guarantees that whichever way price runs,
the far side's ladder keeps filling with losing trades. A violent move up
fills all ten sell levels; a violent move down fills all ten buy levels.
The "both ends" structure is what converts a one-directional risk into a
two-directional one. This is pinned as a test
(`test_a_big_move_either_way_loses_because_the_far_side_keeps_filling`).

**A note on how this was measured.** The first version of the simulator
closed winning baskets at the bar's extreme rather than at the price where
$1.50 was actually crossed, and reported a fictional **+$204,000** profit
on the same data that really wipes the account out in 6 days. The fix -
solving for the exact price at which the basket is worth the target, since
basket P/L is linear in price - is covered by
`tests/test_two_sided_grid.py` so the error cannot return silently. Any
grid backtest that shows a smooth rising equity curve deserves exactly
this suspicion.

## Review of GoldBot_DynamicTP_FastClose.mq5 (uploaded EA)

Reviewed and ported to Python (`gold_bot/dynamic_tp_grid.py`) so it could be
backtested on the project's five years of real XAUUSD M5 data rather than
judged by reading. Port fidelity is pinned by `tests/test_dynamic_tp_grid.py`.

### Defects found by reading the code

**1. The emergency close can deadlock the EA permanently.** `OnTick` sets
`isClosingBasket = true`, fires `OrderSendAsync` for every position, and
returns. The flag is cleared only when `CountPositions() == 0`. If any close
is rejected the flag is never cleared, the close is never retried, and every
subsequent tick returns early — the EA stops managing anything while the
positions stay open with no stop-loss. There is no timeout, no retry, and no
`OnTradeTransaction` handler to observe the async results.

**2. The close request never sets `type_filling`, which makes rejection
likely.** For `TRADE_ACTION_DEAL`, `MqlTradeRequest.type_filling` must carry a
mode the symbol supports. Left zeroed it is `ORDER_FILLING_FOK`, which many
brokers reject for market orders on metals (retcode 10030, "Unsupported
filling mode"). `CTrade` sets this automatically — the raw `OrderSendAsync`
path in `CheckAndExecuteAsyncBasketTP` does not. This is the trigger that
makes defect 1 fire.

**3. Lot sizes silently drop a step.** `MathFloor(rawLot / lotStep) * lotStep`
is exact only when the division lands cleanly. In IEEE 754, `0.07/0.01` is
6.9999999999999991 and `0.10/0.01` is 9.9999999999999982, so layers 7 and 10
open 0.06 and 0.09 instead of 0.07 and 0.10. MQL5 uses the same doubles, so
this happens in the terminal. A full 20-layer basket is 2.08 lots, not the
intended 2.10.

**4. A side with no positions opens instantly.** The guard is
`lastBuyPrice == 0 || MathAbs(ask - lastBuyPrice) >= InpStepPrice`. When the
focus flips to a side that is flat, `lastPrice` is 0 and the short-circuit
skips the distance requirement entirely.

**5. `MathAbs` makes the focus rule add in both directions.** The comment
says "nhồi vế dương" (add to the winning side), but absolute distance means a
$1 move *against* that side also triggers another add. It averages down into
the side it believes is winning.

**6. Trade results are never checked.** The `trade.Buy`/`trade.Sell` calls in
the grid logic ignore their return value, so a rejected order (insufficient
margin, bad volume, market closed) is retried every tick indefinitely.

**7. The trend read repaints.** `GetTrendDirection` copies buffer index 0, the
still-forming bar, so the entry direction can flip within a bar.

**8. Per-tick history scans.** `HistorySelectByPosition` runs once per
position inside both `ManageGridAndDisplay` and
`CheckAndExecuteAsyncBasketTP` — up to 40 history selects per tick.

**9. Market orders are sent with an explicit price.**
`trade.Buy(lot, _Symbol, ask, ...)` invites requotes on market-execution
accounts; passing 0.0 lets the terminal fill at market.

**10. No stop-loss anywhere**, and no margin check before opening.

### The structural flaw: the dynamic TP is a trap

`requiredTP = max($2, totalLots x $10)` scales with **gross** lots, while a
basket's profit is driven by **net** exposure. Because the EA opens both
directions, gross grows much faster than net:

| Positions | Total lots | Required TP | Net exposure | Move needed |
|---|---|---|---|---|
| 1 | 0.01 | $2.00 | $1/$ | $2.00 |
| 6 | 0.21 | $2.10 | $3/$ | $0.70 |
| 10 | 0.53 | $5.30 | $5/$ | $1.06 |
| 15 | 1.18 | $11.80 | $8/$ | $1.48 |
| 20 | 2.08 | $20.80 | $10/$ | $2.08 |

**The deeper the trouble, the further away the exit moves.** In the limit, a
perfectly hedged basket — say 0.5 lot long against 0.5 lot short — has zero
net exposure and a $10 target, so *no price in the world closes it*. It is
frozen permanently, paying swap on both sides. (Swap is not even modelled in
the backtest below, so real results would be worse.)

### Backtest, five years of real XAUUSD M5, real Exness Standard costs

| Starting balance | Outcome |
|---|---|
| $500 | **wiped out the same day** (13.5 hours in) |
| $1,000 | **wiped out the same day** |
| $5,000 | **wiped out after 1,321 days** |
| $10,000 | **wiped out after 1,327 days** |
| $50,000 | **wiped out after 1,624 days** |
| $100,000 | **wiped out after 1,704 days** |

**Every capital level is wiped out.** On the $500 run the EA closed 14
baskets and won 13 of them before the account was gone - the martingale
signature seen throughout this project. The largest basket reached 20
positions and 2.08 lots: 208 oz, roughly $405,000 of notional against $500
of capital.

Parameter sweep at $10,000, to find what is actually load-bearing:

| Variant | Result |
|---|---|
| As uploaded | wiped out, 1,327 days |
| Step $3 | +1.8% |
| Step $5 | wiped out, 1,699 days |
| Max 10 layers | -53.8% |
| Max 40 layers | +202.5% |
| Focus at 3 positions | wiped out, 1,326 days |
| Focus at 12 positions | wiped out, 94 days |
| **Flat 0.01 lot (no ramp)** | **+10.2%**, worst float only -$2,425 |
| TP $5/lot (easier target) | wiped out, 33 days |
| TP $20/lot (harder target) | +105.4% |
| Zero trading costs (impossible) | +96.2% |

Two things stand out. **Removing the lot ramp is the single change that
most reduces the damage** - the worst floating loss falls from -$30,375 to
-$2,425, an order of magnitude, because the ramp is what turns a bad
basket into a fatal one. And **making the target harder ($20/lot) beats
making it easier ($5/lot, dead in 33 days)**, which is the opposite of the
intuition behind "fast close".

The results that look positive are not a green light. "Max 40 layers" at
+202.5% carried a -$23,271 floating loss on a $10,000 account: it survived
because this particular five-year path happened to retrace in time, not
because the risk was bounded. One slower retrace and the row reads WIPED
OUT like the others.

A basket loss cap does not rescue it either - $50, $100, $250, $500 and
$1,000 caps all still lose the account, because capping each basket simply
books the losses one at a time while the wins stay capped at a few dollars.

### Bar-by-bar trace of the blow-up ($500 account, first day)

`scripts/experiments/dynamic_tp_grid_trace.py` replays the account's only
trading day so the mechanism is visible rather than summarised:

| Time (UTC) | Event | Positions | Lots | Realised | Balance |
|---|---|---|---|---|---|
| 08:20 | TP | 1 | 0.01 | +$4.13 | $504.13 |
| 08:30 | TP | 2 | 0.03 | +$6.05 | $510.18 |
| 09:00 | TP | 4 | 0.10 | +$2.82 | $513.00 |
| … | … | … | … | … | … |
| 12:20 | TP | 9 | 0.44 | +$63.43 | $621.89 |
| 12:35 | TP | 3 | 0.06 | +$16.71 | $638.60 |
| **13:35** | **STOP-OUT** | **20** | **2.08** | **−$874.88** | **−$236.28** |

Thirteen consecutive winning baskets totalling **+$138.60**, then one
basket losing **−$874.88** — **6.3x everything the EA had earned** — and
the account is gone in **5.2 hours**. The final basket carried 2.08 lots,
208 oz, against $500 of capital.

This is what a 93% win rate looks like when the losses are uncapped. The
equity curve going into 13:35 is a clean rising staircase; nothing in it
warns you.

### Repaired rewrite: `mql5/GoldBot_DynamicTP_Fixed.mq5`

All ten defects fixed, risk bounded, and the defaults chosen from the
backtest rather than from taste. `InpLotStep` defaults to **0.0** — the
lot ramp is the single change that turned a survivable grid into a fatal
one.

Flat 0.01 lot, five years of real XAUUSD M5, by starting capital:

| Config | $500 | $1,000 | $5,000 |
|---|---|---|---|
| 20 layers, no cap | WIPED 94d | WIPED 98d | +20% |
| 20 layers, cap $50 | WIPED 6d | WIPED 13d | -62% |
| **20 layers, cap $100 (default)** | **+29%** | **+14%** | **+3%** |
| 10 layers, no cap | +23% | +11% | +2% |
| 10 layers, cap $50 | -4% | -2% | -0% |
| 20 layers step $3, no cap | +34% | +17% | +3% |
| 20 layers step $3, cap $100 | WIPED 63d | -50% | -10% |

Two results here are counterintuitive and both matter more than the
returns:

**A tighter loss cap is worse.** Halving the cap from $100 to $50 turned
+29% into a wipe-out in 6 days. Too tight a cap keeps realising losses on
noise before the grid can recover. This is why the cap in the rewrite
scales with **lots held** (`InpMaxLossPerLotUSD`), not with account
balance — it has to be wide enough for the grid it protects. A percentage
-of-balance cap would set a $500 account's limit at exactly the $50 that
killed it.

**The parameters are not independent.** Step $1 + cap $100 returned +29%
on $500; step $3 with the same cap was wiped out in 63 days. Neighbouring
settings flip between healthy and fatal.

That fragility is the real finding. These numbers come from one five-year
path with no out-of-sample split, and a configuration whose neighbours
blow up is a knife edge that happened to land well, not a robust system.
The +29% is not an expectation. Note too that the worst floating loss is
roughly constant in **dollars** across account sizes (-$113 to -$274), so
a small account carries far more percentage risk from the identical
basket.

### Is there a better rule for which side to add to?

Asked directly: adding to "whichever side shows more profit" looks wrong,
because with a dozen positions open the tiniest price move puts one side
ahead. **That critique is correct.** Measured on a 12-position hedged
basket, the decision flips after **$0.01** of price movement — the rule
carries no directional information whatever.

Six alternatives were implemented and backtested (flat 0.01 lot, 20
layers, $100 cap, five years of real XAUUSD M5):

| Rule for which side to add | $500 | $1,000 | $5,000 |
|---|---|---|---|
| **profit (the original, noise-driven)** | **+29%** | **+14%** | **+3%** |
| ema — follow the EMA trend | WIPED 4d | -39% | -8% |
| momentum — follow the last hour | WIPED 11d | WIPED 14d | -19% |
| net — extend the bigger side | WIPED 5d | WIPED 25d | WIPED 172d |
| onesided — never hedge | WIPED 5d | WIPED 34d | WIPED 194d |
| loser — average into the loser | WIPED 3d | -73% | -15% |
| profit + EMA must agree | WIPED 14d | WIPED 74d | -30% |
| exposure — maximise net exposure | WIPED 4d | WIPED 14d | WIPED 157d |

**Every "smarter" rule is worse.** The noisy one is the only survivor, and
the reason is not that it predicts direction — it does not.

The mechanism is the dynamic TP. The target scales with **gross** lots
while basket profit depends on **net** exposure, so a basket with no net
exposure can never close (documented above). Measuring the hedge ratio
(|net lots| / total lots) explains the table:

| Rule | Hedge ratio | Outcome |
|---|---|---|
| profit | 0.259 — most directional | survives |
| momentum | 0.259 | dies |
| ema | 0.243 | dies |
| onesided | 0.148 | dies |
| net | 0.040 | dies |
| loser | 0.004 — almost perfectly hedged | dies fastest |

The rules that hedge the basket toward flat (`loser` at 0.004, `net` at
0.040) build baskets that **cannot reach their target at any price**. They
sit open until the loss cap fires, over and over — 190 baskets for
`loser`, versus 80 for `profit`. Death by a thousand cuts.

So "add to the winning side" is not a trend signal and was never one. It
is a **target-seeking rule**: the winning side is by construction the side
price has moved toward, so extending it pulls the basket toward the exit
that closes it. Replacing it with a real trend signal breaks that, because
a trend signal will happily keep adding to the side price is moving *away*
from.

The honest conclusion is not "the original rule is good". It is that
**the dynamic-TP structure only tolerates a rule that chases the exit**,
which is a symptom of the structure being wrong, not of the rule being
right. Fixing the direction logic cannot help while the target still
recedes as the basket grows.

### The grid EA at $100,000 - and the root cause of why it cannot scale

Running the repaired grid EA on a $100,000 account, five years of real
XAUUSD M5:

| Configuration | Result | Per year | Worst floating |
|---|---|---|---|
| lot 0.01 (the tested default) | +$144 (+0.14%) | +0.03% | -$113 |
| lot 0.10 (x10) | -$6,790 | -1.36% | -$1,178 |
| lot 0.50 (x50) | -$27,887 | -5.58% | -$5,892 |
| lot 1.00 (x100) | -$55,774 | -11.15% | -$11,785 |
| lot 2.00 (x200) | **WIPED OUT in 39 days** | - | -$23,570 |

The percentage result does **not** survive scaling: 0.01 lot on $500
returned +29%, but the same lots-to-capital ratio on $100,000 blows the
account up in 39 days.

**Root cause, and it is a single number.** A round trip on one lot of gold
costs (spread $0.25 + slippage 2 x $0.05) x 100 oz = **$35 per lot**. The
EA's target is `InpProfitPerLotUSD = $10 per lot`. **The target is below
the cost floor**, so every basket larger than about 0.06 lots loses money
*even when it wins*:

| Basket | Target needed | Round-trip cost | |
|---|---|---|---|
| 0.01 lot | $2.00 (absolute floor) | $0.35 | profitable |
| 0.06 lot | $2.00 | $2.10 | already underwater |
| 0.20 lot | $2.00 | $7.00 | loses when it wins |
| 2.00 lot | $20.00 | $70.00 | loses when it wins |
| 40.0 lot | $400.00 | $1,400.00 | loses when it wins |

The `$2` absolute floor is what made the 0.01-lot configuration look
viable. It masks the per-lot arithmetic at tiny sizes and stops masking it
the moment the account grows.

Raising the target above the cost floor helps but does not rescue it:

| Base lot | Target/lot | Result | Per year | Worst floating |
|---|---|---|---|---|
| 0.50 | $10 | -$27,887 | -5.58% | -$5,892 |
| 0.50 | $150 | +$2,061 | **+0.41%** | -$5,865 |
| 1.00 | $10 | -$55,774 | -11.15% | -$11,785 |
| 1.00 | $150 | +$4,122 | **+0.82%** | -$11,731 |

Best case at $100,000: **+0.82% a year while carrying an $11,731 floating
loss.**

### What $100,000 should run instead

The project's default strategy - EMA 50/100 + RSI pullback + MACD, M15/H1
confirmation, a hard ATR stop on every trade, 5:3 R:R - on the same data
and the same account:

| Risk per trade | Net over 5 years | Per year | PF | Max drawdown |
|---|---|---|---|---|
| 1% | +$16,622 | +3.32% | 1.25 | -11.3% |
| **2%** | **+$33,234** | **+6.65%** | **1.25** | **-22.1%** |
| 3% | +$49,820 | +9.96% | 1.25 | -32.4% |
| 5% | +$83,059 | +16.61% | 1.25 | -51.8% |

And unlike the grid, it holds up out of sample: train 2020-2022 PF 1.13,
test 2023-2025 PF 1.37.

**Eight times the return of the best grid configuration, with a stop-loss
on every single trade.** At $100,000, 1-2% risk is the sensible band.

Two caveats that matter at this account size. The edge is modest and thin
- 115 trades in five years at PF 1.25 - so a losing year is entirely
normal. And this backtest models $0.05 of slippage per side, which is
realistic for small orders; 1-2 lot gold orders fill worse than that, so
treat the figures as an upper bound and verify fills on a demo account
first.

## AI trader (`gold_bot/ai_trader/`, `scripts/run_ai_trader.py`)

An AI that reads the chart, decides buy/sell, places its own stop and target,
and manages the open trade - with a risk guard it cannot override.

```
closed bars -> snapshot (M5/M15/H1/H4, indicators, confirmed S/R levels)
            -> advisor (Claude, or a rules control)  --proposes-->  Decision
            -> RiskGuard.review()  --the only door to the broker-->  SimBroker / MT5
```

**What the AI decides:** open buy/sell, where the stop and target go (placed
beyond chart structure), adjust an open trade, close early, or do nothing.
**What it cannot decide:** lot size (code computes it from the stop distance),
whether a stop exists, and anything that widens risk.

### On "hold the loser if the chart might come back" - deliberately not built

Holding a losing position on the hope of a return is the mechanism that ended
every no-stop design tested in this repository (the grid EA died in 5.2 hours
after 13 straight wins; the two-sided grid died in 6 days). The same intent -
*don't get shaken out by noise* - is served safely instead:

* the AI places the stop **beyond structure** (below support / above resistance),
  so a normal pullback does not stop the trade out;
* lot size is derived from that distance, so a wider structural stop means a
  **smaller lot at the same dollar risk** - room to breathe at no extra risk;
* an open trade can be **closed early** when its premise breaks, which is the
  disciplined version of "reading whether it will come back".

### Guarantees enforced in code (and tested)

| Rule | Why |
|---|---|
| Stop-loss mandatory, correct side, 1-4 ATR away | no unprotected trade, ever |
| A stop can only be **tightened**, never widened | no "hoping" |
| Target extended only once the stop is at breakeven | ride winners risk-free |
| One position, no averaging down, no pyramiding | every grid/DCA test failed |
| Lot from stop distance; **rejected, not rounded up**, below min lot | rounding up once silently doubled risk |
| Net reward:risk >= 1.5 after spread and slippage | costs decide small edges |
| Daily loss, daily trade count, consecutive-loss cooldown, 15% drawdown halt | caps a bad day or a bad model |
| Kill-switch file, trading window, spread filter | operational brakes |
| Any advisor error, refusal, timeout or garbage output -> HOLD | fail closed |

`test_no_advisor_can_get_an_unprotected_or_oversized_position_through` runs an
advisor that behaves as badly as possible (random actions, stops on the wrong
side, NaN, 1e9, attempts to widen stops) through the real engine and asserts
the invariants above hold. It found a genuine bug in the guard (a NaN price
crashed it instead of being refused), now fixed.

### What is NOT known

**Whether Claude trades gold profitably is unmeasured.** Nothing here
shows it has an edge, and an LLM cannot be backtested the way fixed rules can:
the same input may produce a different answer, and a long replay costs real
money. The rules-only control (`--advisor rules`, free) exists so that any LLM
result has something to be compared against. The only honest evaluation is
paper trading on live data for weeks and comparing it to that control.

Control replay on real data, Apr-Jun 2024: 9 trades, 22% win, -$29.73, worst
single loss -$8.84 against a $10 risk budget. Nine trades prove nothing about
profitability; they show the engine and the loss bound work on real data.

The MT5 execution path (`MT5Broker`, `paper`/`live` modes) needs Windows and a
terminal and was **not run** in the authoring environment. Use a demo account.

### Can the AI "learn" from five years of winning and losing trades? (measured: no)

Claude cannot be trained through the API. The only way to give it
experience is to show it past situations and their outcomes. That is honest
only if every example had already resolved before the decision, so
`gold_bot/ai_trader/experience.py` stamps each example with its resolution
bar, and the study below uses only examples resolved before each month began.

122,016 situations (every 15 min, 08-19 UTC, both directions, SL 1.8 / TP 3.0 ATR,
full costs) from the 5-year file. Walk-forward, monthly refits, Jan 2022 - Jul 2025
(88,396 out-of-sample situations). Two learners: kNN (what a retrieval prompt would
hand a model) and gradient boosting (an upper bound on what is learnable).

| | kNN | Gradient boosting |
|---|---|---|
| correlation(predicted, realised R) | +0.015 | +0.018 |
| worst predicted decile, realised mean R | -0.164 | -0.187 |
| **best predicted decile, realised mean R** | **-0.117** | **-0.118** |
| unconditional (all situations) | -0.131 | -0.131 |
| tradable top 10%, one position at a time | -0.089R, 95% CI [-0.129, -0.050] | -0.096R, CI [-0.143, -0.047] |

Showing the model the best-ranked situations improves the outcome by ~0.014R
(-0.131 -> -0.117) and the result is still a loss; as a tradable sequence the
confidence interval excludes zero on the losing side. Experience over generic
features does not rank future outcomes.

**The instrument works.** Applied to the validated strategy's 115 signals the same
labeller gives win 40.9%, mean +0.075R, versus -0.131R for random entries, and
reproduces the repository backtester exactly (40.9% win, PF 1.14) under matching
assumptions. The edge in this project comes from hand-built, selective rules; a
learner fed generic indicator values does not rediscover it. So the
retrieval-of-past-trades feature was **not wired into the AI trader**: it would
add cost and noise to the prompt with no measured benefit.

### Correction to earlier headline numbers: costs were understated by half the spread

`backtester.py` charged `spread/2 + slippage` on entry and only slippage on exit, so a
round trip paid half the quoted spread. Gold costs a full $0.25 round trip on Exness
Standard. **Fixed** (the exit now also pays `spread/2`); every figure below was re-run:

| Default strategy, 5 years, $500 base, 2% risk | Win | PF | Return | Max DD |
|---|---|---|---|---|
| before the fix (half spread) | 57.4% | 2.28 | +69.6% | -9.2% |
| **after the fix (full spread)** | **54.8%** | **2.05** | **+60.9%** | **-10.0%** |
| after the fix, trailing stop off | - | 1.19 | +25.8% | -21.6% |

Still clearly positive, but ~12% smaller than reported. Figures in older sections of this
file (parameter sweeps, the $100,000 tables, per-year results) were produced with the
half-spread backtester and are overstated by a similar proportion; their *rankings* are
unaffected because the same cost error applied to every variant.

Two more things the re-run shows. Roughly half of the profit comes from the trailing stop
(off: PF 1.19). And the trailing distance of 1.0 ATR sits on a sharp peak that was tuned on
this same data: 0.8 -> PF 1.51, 1.0 -> 2.05, 1.2 -> 1.86, 1.5 -> 1.50, 3.0 -> 1.30. Neighbouring
settings are far worse, which is the signature of a tuned optimum, so expect the live edge to
be smaller than the backtest.

### Raising the return - what works, what does not (corrected costs)

`scripts/experiments/profit_levers.py`, `risk_bootstrap.py`. A change counts only if it
helps both 2020-22 and 2023-25.

**Risk per trade is the one reliable lever** - return is linear in it, the edge (PF) does
not change, and both halves scale together:

| Risk/trade | 5-yr return | Historical max DD | Bootstrap median DD | 95th-pct DD | P(DD > 25%) |
|---|---|---|---|---|---|
| 2% (default) | +60.9% | -10.0% | -6.4% | -12.1% | 0.0% |
| 3% | +90.5% | -15.8% | -8.8% | -17.1% | 0.6% |
| 4% | +122.2% | -21.2% | -10.9% | -21.8% | 2.4% |
| 5% | +152.2% | -26.0% | -12.8% | -26.3% | 6.3% |
| 6% | +181.1% | -30.6% | -14.6% | -30.7% | 11.2% |
| 8% | +237.3% | -41.4% | -17.7% | -39.0% | 23.0% |

Bootstrap = the 115 real trade results resampled 20,000 times. It captures bad sequencing
luck, **not** the edge being smaller than measured. The edge itself is +0.265R per trade
with a 95% interval of [+0.10, +0.44] from only 115 trades. If the true edge were half of
the backtest, 5% risk gives a median +76% with a 6% chance of losing money and a 95th-
percentile drawdown of -48%; at a quarter of the edge, a 22% chance of losing money.

| Idea | Result | Verdict |
|---|---|---|
| Compound (risk % of current equity) | 3%: +130% vs +91% fixed; gains concentrated in 2023-25 (train +33% vs +36% fixed) | helps in aggregate, not both halves; raises ruin risk after a losing run |
| Trailing distance retune | 1.0 is already the best of 0.8-3.0 | nothing left; and it is a tuned peak |
| Stop/target multiples (1.5-2.5 / 3-8) | best alternative TP 8.0: +65.8% all, but test +35.3% < +36.4% | not both halves - rejected |
| More trades / looser filters / pyramiding / other pairs / indicators | tested earlier | rejected - PF collapses |

### Price-action pattern memory: "remember which candles hit TP, learn from losses" (measured: does not work)

`gold_bot/pa_learner.py`, `scripts/experiments/pa_memory_test.py`. Trend-following only
(EMA50/200 with slope on the signal timeframe). Each in-trend candle is encoded as one of
432 price-action patterns - candle shape (pin, strong/weak body with or against the trend),
previous candle, engulfing, 10-bar breakout, pullback to EMA20, H4 agreement - with the stop
beyond the last two candles' structure and a fixed R target. The memory keeps each pattern's
record from every setup it sees, learns an outcome only once that setup has actually hit its
stop or target, shrinks thin records towards the average, and trades a pattern only while its
estimate clears a threshold. Losing patterns switch themselves off. This is exactly what an
MQL5 EA could run with two arrays and a file.

**The premise fails first: a pattern's record does not carry forward.** Correlation between a
pattern's average result in 2020-22 and in 2023-25 (patterns seen 30+ times in both):

| Signal TF | 1.5R target | 2R | 3R |
|---|---|---|---|
| M15 | -0.05 | -0.04 | +0.07 |
| H1 | -0.16 | -0.20 | -0.13 |

The best fifth of patterns in 2020-22 (+0.03 to +0.15R) became -0.10 to -0.16R in 2023-25,
on every configuration. There is nothing stable to remember.

**The learner then chases noise.** 54 learner configurations (2 timeframes x 3 targets x 3
thresholds x 3 prior strengths), all printed by the script: **none is positive in both
2021-22 and 2023-25**. The only arrangement slightly positive in both halves is the one with
*no* learning (H1, 3R: +0.023R / +0.061R, t ~ 0.9, not significant) - and switching learning
on makes it worse (-0.019 / -0.018). Not built into an EA.

### Price-action filter on the validated strategy (adopted)

`scripts/experiments/pa_filter_test.py`. Each of the strategy's signals is kept or dropped
by the candle it fires on. A filter had to improve both 2020-22 and 2023-25 AND beat
dropping the same number of signals at random (2,000-draw permutation test). A fast
replica of the backtester was used for the permutations and checked against the real
one first (115 trades, 54.8% win, PF 2.02 vs 2.05).

| Filter (13 tried) | Kept | 2020-22 meanR | 2023-25 meanR | Both better | p(random) |
|---|---|---|---|---|---|
| none | 123 | +0.194 | +0.318 | - | - |
| **close in top 30% of range** | 100 | **+0.304** | **+0.351** | **yes** | **0.020** |
| 2-bar reversal | 37 | +0.301 | +0.485 | yes | 0.092 |
| pin OR engulfing | 23 | +0.251 | +0.386 | yes | 0.283 |
| strong body >= 60% | 87 | +0.183 | +0.376 | no | 0.300 |
| not extended from EMA50 | 95 | +0.161 | +0.366 | no | 0.423 |
| last M15 candle with trend | 92 | +0.100 | +0.285 | no | 0.911 |
| veto long wick against trade | 118 | +0.205 | +0.300 | no | 0.571 |

p = 0.020 after 13 tries is weak on its own (~0.7 false positives expected at p<0.05).
What makes it credible is the threshold sweep - **every** cut-off from 0.55 to 0.90
improves both halves, rising steadily rather than spiking at one value:

| Close position >= | 0.55 | 0.6 | 0.65 | **0.7** | 0.75 | 0.8 | 0.85 | 0.9 |
|---|---|---|---|---|---|---|---|---|
| 2020-22 meanR (base +0.194) | +0.206 | +0.237 | +0.254 | **+0.304** | +0.298 | +0.305 | +0.310 | +0.309 |
| 2023-25 meanR (base +0.318) | +0.324 | +0.332 | +0.332 | **+0.351** | +0.322 | +0.349 | +0.486 | +0.460 |

0.7 was the cut-off written down before the results were seen and sits in the middle
of that plateau; 0.85 scores higher but choosing it would be fitting to the data. It is
also a sensible reading of price action: a candle that closes near its high means
buyers were still in control at the close.

Real backtester, full costs, $500 base, 2% risk:

| | Trades | Win | PF | Return | Max DD |
|---|---|---|---|---|---|
| without | 115 | 54.8% | 2.05 | +60.9% | -10.0% |
| **with (now default)** | **97** | **56.7%** | **2.39** | **+65.9%** | **-7.4%** |
| with, 2020-22 | 45 | 53.3% | 2.35 | +29.9% | -7.4% |
| with, 2023-25 | 52 | 59.6% | 2.41 | +36.0% | -6.9% |

The gain is mostly in quality rather than raw return: 18 fewer trades, a smaller
drawdown, and a higher profit factor. At the same -10% drawdown the risk per trade
could be about 2.7% instead of 2%.

### `GoldBot_FixedCapitalRisk.mq5` v2.00 - the EA had drifted from the strategy

Version 1.00 traded a different system from the one the backtest describes: stop and
target 2.0/2.5 ATR instead of 1.8/3.0, only hour 9 excluded instead of 7 and 9, no H1
confirmation, no ATR-expansion filter, MT5's `iATR` (simple average) instead of Wilder's
ATR, and MT5's `iMACD` (SMA signal line) instead of an EMA signal line. Version 2.00
computes ATR, RSI, EMA and MACD itself with the same recurrences as `indicators.py`
and adds the price-action filter. `tests/test_ea_parity.py` transcribes the EA's
recurrences and entry conditions line for line and checks they fire on exactly the
same bars as `generate_signals` on 40,000 real M5 bars. Still not compiled in MT5.

### Strategy review: can we trade more often AND earn more? (Nov 2026)

`scripts/experiments/strategy_review.py`. Yardstick: return per unit of drawdown (ret/DD),
because with fixed-fraction sizing the best ret/DD earns the most at any chosen level of
pain. Real backtester, full costs, $10,000 fixed base, 1% risk; must be profitable in both
2020-22 and 2023-25.

| Stream | Trades/yr | 5-yr return | Max DD | ret/DD | PF | 2020-22 | 2023-25 |
|---|---|---|---|---|---|---|---|
| **M5 current (all filters)** | **20** | **+32.0%** | **-3.9%** | **8.11** | **2.33** | +13.8% | +18.2% |
| M5 sessions 07-20 | 25 | +28.0% | -4.7% | 6.01 | 1.78 | +12.4% | +15.6% |
| M5 no H1 confirmation | 23 | +32.4% | -3.9% | 8.21 | 2.08 | +12.5% | +19.9% |
| M5 no ATR-expansion | 21 | +30.7% | -3.9% | 7.78 | 2.14 | +12.9% | +17.7% |
| M5 no close-position | 23 | +29.6% | -5.4% | 5.44 | 2.01 | +10.9% | +18.7% |
| M5 no trend-strength | 30 | +23.5% | -7.3% | 3.22 | 1.53 | +11.2% | +12.2% |
| M15 same logic | 18 | -17.3% | -20.5% | - | 0.56 | -5.7% | -11.6% |
| H1 same logic | 7 | -6.3% | -8.8% | - | 0.60 | -5.3% | -1.0% |
| H1 Donchian-20 + H4 trend | 132 | +7.6% | -37.5% | 0.20 | 1.02 | -15.4% | +21.5% |
| H1 Donchian, long only | 76 | +29.5% | -27.1% | 1.09 | 1.14 | -10.6% | +38.6% |

Findings:

* **The filters are not what keeps the trade count low.** Removing any one of them adds
  1-10 trades a year; the core entry (RSI pullback re-crossing 50 with MACD turning) is
  the bottleneck. Removing filters lowers ret/DD every time. "No H1 confirmation" scores
  marginally higher (8.21 vs 8.11), a difference well inside noise - not adopted.
* **The same logic loses on M15 and H1** (PF 0.56-0.60). The M5 edge does not transfer
  across timeframes, which is a warning that part of it may be specific to the M5
  parameters it was developed on. A reason to keep risk moderate, not a reason to drop it.
* **Classic trend-following trades far more but only works in a bull market.** H1
  Donchian makes 132 trades a year, lost 15% in 2020-22 and made 21.5% in 2023-25;
  long-only is the 2023-25 gold rally, not an edge.
* Nothing qualified to build a portfolio from: only one stream passed.

The only lever that raises profit without lowering ret/DD is risk per trade
(bootstrap of the 97 trades, 20,000 resamples):

| Risk/trade | Median 5-yr | Per year | Median DD | 95th-pct DD | P(DD > 20%) |
|---|---|---|---|---|---|
| 1% | +32% | +6.4% | -3.1% | -5.7% | 0.0% |
| 2% | +64% | +12.9% | -5.5% | -10.6% | 0.0% |
| 3% | +96% | +19.3% | -7.6% | -15.0% | 0.9% |
| 4% | +128% | +25.8% | -9.4% | -19.0% | 4.0% |
| 5% | +159% | +32.2% | -11.1% | -22.8% | 8.8% |
| 6% | +191% | +38.6% | -12.6% | -26.5% | 15.1% |

(Sequencing luck only - not the risk that the true edge is smaller than measured.)

### Risk 6-10% per trade (`scripts/experiments/high_risk_test.py`)

Real backtester, $10,000 fixed base, full costs, EA rules (daily loss limit 3% of base):

| Risk | 5-yr return | Per year | Max DD | 2020-22 | 2023-25 |
|---|---|---|---|---|---|
| 2% | +64% | +12.9% | -7.8% | +27% | +37% |
| 5% | +160% | +32.2% | -18.9% | +68% | +91% |
| 6% | +194% | +39.2% | -22.5% | +84% | +110% |
| 8% | +258% | +52.2% | -29.4% | +112% | +146% |
| 10% | +323% | +65.3% | -36.1% | +141% | +183% |

Return and historical drawdown both scale linearly. Bootstrap 95th-percentile drawdown:
-26% at 6%, -33% at 8%, -40% at 10%. **If the true edge is half the measured one**, the
95th-percentile drawdown becomes -49% at 6% and -75% at 10%, with an 11-19% chance of a
drawdown beyond 50% at 8-10%. With fixed-capital sizing every loss is a fixed slice of the
base, so a drawdown raises the effective risk on what is left: at 10%, ten straight losses
(about a 1% chance in five years at the measured 43% loss rate) erase the base entirely.
The longest losing streak on record is 5 trades = -50% of the base at 10%.

### Trailing stop switched OFF (user's choice)

`use_trailing_stop: false` in config.yaml and `InpUseTrailingStop = false` in the EA (v2.01).
Measured on the current strategy (with the price-action filter), $10,000 base, 2% risk:

| | Trades | Win | PF | 5-yr return | Max DD | ret/DD | 2020-22 | 2023-25 | Hit TP | Avg loss | Median hold |
|---|---|---|---|---|---|---|---|---|---|---|---|
| trailing ON (1 ATR) | 97 | 56.7% | 2.33 | +64.0% | -7.8% | 8.21 | +27.4% | +36.6% | 28% | -0.57R | 20 min |
| **trailing OFF** | 97 | 50.5% | 1.56 | +57.1% | **-17.3%** | 3.30 | +27.7% | +29.3% | 51% | -1.05R | 45 min |

Still profitable in both halves and the return is only ~7 points lower, but the drawdown more
than doubles: with the trailing stop on, a losing trade is usually closed at about half the
planned risk because the stop tightens after the first bar; with it off, every loser runs to the
full stop. At the same drawdown, trailing ON could run ~2.2x the risk per trade.

### No stop-loss, small take-profit, $100,000 account (`scripts/experiments/no_stop_small_tp_test.py`)

On the real 2020-25 data - a +72% gold bull market - every variant "wins": 100% of trades
eventually reach a $2-$5 target. That is the trap. Re-run on the same five years with the
trend reversed (log-mirrored path: identical volatility, gold falls 42% from $1,955 to
$1,137, comparable to 2011-2015):

| Variant (no stop-loss) | Market | Trades hit TP | Profit from TPs | Worst account moment |
|---|---|---|---|---|
| Strategy entries, TP $2, 1 lot | real (bull) | 100% | +$20,000 | **-$35,804** |
| Strategy entries, TP $2, 1 lot | reversed (bear) | 100% | +$20,200 | **-$39,698** |
| Buy only, daily, TP $5, 0.1 lot | real (bull) | 100% | +$63,850 | -$14,673 |
| Buy only, daily, TP $5, 0.1 lot | reversed (bear) | 96% | +$61,050 | **-$283,635 - account gone** |

The buy-only version wins 96% of its trades and is wiped out several times over. The
trend-following entries survive both paths, but only by sitting through a ~-40% floating
loss for +20% in five years (ret/DD ~0.5); the same entries with a stop made +64% with a
-7.8% drawdown at 2% risk. Removing the stop does not create an edge; it moves the losses
into rare, large drawdowns.

### $100,000 configuration, trailing back ON, and DCA (`scripts/experiments/dca_basket_test.py`)

Defaults now: `base_equity: 100000`, `initial_balance: 100000`, 2% risk ($2,000 per trade,
about 5 lots at a typical $3.8 stop), `min_lot`/`lot_step` 0.01, trailing stop ON. EA v2.02
matches (`InpBaseEquity = 100000`, `InpUseTrailingStop = true`). Real backtester: 97 trades,
PF 2.33, +63.9% ($100,000 -> $163,875), max drawdown -7.8%.

DCA was tested on the same entries: add legs as price moves against the trade, close the
whole basket at the target, one hard stop for the basket - sized so a full basket risks the
same 2% as one trade. All 13 variants:

| Variant | Win | PF | 5-yr return | Max DD | 2020-22 | 2023-25 |
|---|---|---|---|---|---|---|
| **current: 1 trade, trailing ON** | 56.7% | 2.33 | **+63.9%** | -6.5% | +27.4% | +36.5% |
| 2 legs, 0.5 ATR, original TP | 56.7% | 1.34 | +28.5% | -11.3% | +18.5% | +10.0% |
| 4 legs, 1.0 ATR, original TP | 74.7% | 1.44 | +21.2% | -6.5% | +2.3% | +18.9% |
| 3 legs, 0.5 ATR, small TP | 89.7% | 1.95 | +18.9% | -6.5% | +8.5% | +10.4% |
| 4 legs, 1.0 ATR, small TP | **95.8%** | 2.52 | +12.2% | -1.9% | +7.1% | +5.1% |
| (others: see script output) | 54-93% | 1.12-2.30 | +8% to +26% | | | |

DCA raises the win rate to as much as 96% and cuts the return by 70-85% in every variant.
The strategy earns most on trades that work immediately; with the basket's risk fixed, DCA
makes the first leg smaller, so those trades earn less, while the extra legs mostly add to
trades that were going to lose. **Not built into the EA.**

### Verdict

Do not run this on a live account. The defects above are fixable, but the
dynamic-TP-plus-two-sided-grid structure is not a tuning problem: it is
the same family as the martingale designs already rejected in this project,
with an added failure mode (a target that recedes as the basket grows)
that the others did not have.

## Increasing profit further - what was tried and what actually works

Every profit lever a trader would reasonably try has now been tested on
real data in this project. Summary, from most to least effective:

**1. Risk per trade — the only lever that reliably scales profit, on the
current default config (115 trades, 5:3 R:R, hours 7+9 excluded):**

| risk/trade | Win % | PF | Return/5yr | Max DD | Final ($500) | Avg $/month |
|---|---|---|---|---|---|---|
| 1% | 57.4% | 2.14 | +32.1% | -5.4% | $661 | $2.68 |
| **2% (current default)** | **57.4%** | **2.28** | **+69.6%** | **-9.2%** | **$848** | **$5.80** |
| 3% | 57.4% | 2.28 | +103.5% | -14.5% | $1,017 | $8.62 |
| 5% | 57.4% | 2.29 | +173.9% | -24.0% | $1,369 | $14.49 |
| 8% | 57.9% | 2.25 | +271.7% | -37.9% | $1,858 | $22.64 |

PF is essentially flat from 1-8% (2.14 to 2.29) because `fixed_capital_
percent_risk` is scale-invariant - raising risk% doesn't change which
trades win or lose, only their size. This means **the risk% dial is the
one lever that's honestly "free" upside**, at the direct, disclosed cost
of proportionally larger drawdown. Above 5% the DD (-24% and climbing)
starts to matter psychologically even though the math hasn't broken -
that's a personal risk-tolerance choice, not a strategy quality one.

**2. Everything else tested, and why it didn't help:**

| Approach | Result | Why |
|---|---|---|
| More entry triggers (MACD flip, Stochastic, breakout, etc.) | PF collapses to 0.86-1.08 | Alternative triggers have no real edge; diluting 115 good trades with hundreds of mediocre ones |
| Trading other FX pairs | All fail (best AUDUSD fails test split) | The pullback-resume edge doesn't exist on mean-reverting FX majors |
| Scalping (small targets, high frequency) | 9 of 10 variants lose | Spread+slippage cost eats ~46% of a small ATR target |
| Pyramiding (add legs to winners) | PF roughly halves in every period | Added legs are lower quality than the original entry |
| Wider TP without matching SL widening | Worse | Only the *ratio* held at 5:3 mattered; the current 1.8/3.0 magnitude is a genuine local optimum, not just "bigger TP" |
| Partial profit-taking (scale out early) | Never beats no-scale-out | The existing 1.0-ATR trailing stop already captures full winners better |
| Trailing-stop retuning | 1.0 ATR already optimal | Confirmed by direct sweep, both tighter and looser are worse |
| Compounding (`equity_step`/`percent_risk` sizing) | Higher backtest PF, but... | ...this is the exact mechanism that wiped a real MT5 account - rejected on realized evidence, not backtest looks |

**Bottom line**: the strategy's edge is what it is - about 23 trades/year
at 57% win rate and 2.28 profit factor. That edge is now fully harvested;
every attempt to extract more from it (more trades, bigger targets,
tighter/looser exits, other markets, added positions) either does nothing
or actively makes it worse. The only remaining honest dial is risk per
trade, which is a straight trade of more $ upside for more $ drawdown at
a fixed win rate - not a "free" improvement, but not a guess either since
the whole curve above is measured, not estimated.

## Windows: start.bat and update.py

**`start.bat`** — double-click it. On first run it builds a private Python
environment in `.venv` and installs dependencies; after that it shows a
menu:

| Option | What it does |
|---|---|
| 1 | Charts on offline data, simulated fills — no broker, no risk |
| 2 | Real Exness charts, balance and positions, **read-only** |
| 3 | Real account **with order entry** — requires typing `LIVE` to confirm |
| 4 | Run a backtest |
| 5 | Update to the latest code (`update.py`) |
| 6 | Run the test suite |

It checks for Python 3.10+ before doing anything and says where to get it
if missing, rather than failing later with a syntax error from inside the
package. Option 3 prints a warning and does nothing unless you type `LIVE`
exactly — Enter on an empty prompt cancels.

**`update.py`** — run it directly or via option 5. It is deliberately
conservative about your work:

* **Stops if you have uncommitted changes** instead of overwriting them,
  and prints the three ways to proceed (`--stash`, discard, or commit).
* **Fast-forward only.** It never merges, resets or rewrites history. If
  your branch has diverged from the server it stops, leaves the repository
  untouched, and shows the reset command so *you* decide whether local
  commits are expendable.
* Retries the fetch on network errors with backoff (2s → 16s) rather than
  failing on one bad connection.
* Reinstalls dependencies only when `requirements.txt` actually changed.
* Runs the tests afterwards, so a broken update surfaces here rather than
  in front of a live chart — and tells you how to roll back if they fail.

```bash
python update.py               # normal update
python update.py --stash       # set local edits aside first
python update.py --skip-tests  # faster, skips the health check
```

## Market dashboard (charts + manual order entry)

A local web dashboard: TradingView-style candles for gold and the FX pairs,
the bot's own indicators overlaid, live account state, and manual BUY/SELL
against an Exness (or any MT5) account.

```bash
# 1. Look around - offline CSV replay, simulated fills. Any OS, no risk.
python scripts/run_dashboard.py

# 2. Real Exness charts, balance and positions - READ ONLY, cannot trade.
python scripts/run_dashboard.py --broker mt5

# 3. Real account WITH order entry. Windows + a logged-in MT5 terminal.
python scripts/run_dashboard.py --broker mt5 --live-trading
```

Opens at `http://127.0.0.1:8787/`.

**What it shows:** candlestick chart with EMA 50/100 and Bollinger overlays
(the same indicators the strategy trades on, so the picture matches the
logic), a synced RSI pane with the 30/70 guides, a watchlist of all
configured pairs with their session change, account balance/equity/free
margin, and open positions with live P/L and a close button.

**What it will refuse to do.** This page can move real money, so the limits
are enforced server-side in `gold_bot/dashboard/orders.py`, not just in the
browser:

| Rule | Why |
|---|---|
| **A stop-loss is mandatory** | Every blow-up documented in this project traces to an uncapped loss. The dashboard will not send a naked market order even if asked. |
| Max 5% of equity risked per order | Matches the project's sizing discipline; a manual click should not exceed what the bot would risk. |
| Stop/target must be on the correct side of price | Catches the classic fat-finger inversion before the broker does. |
| Lot size within broker min/max and on a valid step | Rejected locally with a clear reason rather than a numeric MT5 retcode. |
| `max_concurrent_trades` from config | The manual panel obeys the same limit as the bot. |
| Confirmation dialog stating dollars at risk | The number you actually care about, shown before anything is sent. |
| Bound to `127.0.0.1` only | The API has no authentication because it assumes it is unreachable; `make_server` raises rather than binding a public address. |
| Trading disabled unless `--live-trading` | Charts and account view need no such flag. Default is read-only. |

Credentials come from `config/config.yaml` or the `MT5_LOGIN` /
`MT5_PASSWORD` / `MT5_SERVER` environment variables — never from the
command line, where they would land in shell history.

**One thing the dashboard tells you that MT5 will not.** On a small account
the broker's minimum lot can exceed the risk you asked for. Requesting 2%
of a $500 account on gold at `min_lot: 0.02` actually risks about 4% —
XAUUSD's 0.02 lot is 2 oz, and nothing smaller can be traded. The sizing
button reports the *real* percentage and warns when the minimum overshoots
the target, instead of silently handing over double the intended risk.

The chart library (TradingView Lightweight Charts v4.1.3, Apache-2.0) is
vendored into `gold_bot/dashboard/static/` rather than loaded from a CDN: a
trading tool should not go blank because a third-party host is unreachable,
and if the chart ever fails to load, the account and position panels still
render so open risk can still be managed.

No new Python dependencies — the server is standard-library `http.server`.
Covered by `tests/test_dashboard_orders.py` and
`tests/test_dashboard_server.py` (29 tests, including every refusal above).

## Project layout

```
config/config.yaml       Strategy, risk, session, and MT5 connection settings
gold_bot/
  indicators.py          EMA, RSI, ATR, MACD (vectorized, pandas)
  strategy.py             Signal generation (trend + pullback + session filter)
  risk_manager.py         Position sizing / daily limits / trailing stop
  backtester.py            Bar-by-bar backtest engine + performance summary
  mt5_connector.py         Thin wrapper over the MetaTrader5 package (Windows only)
  live_trader.py            Polling loop tying strategy + risk + MT5 together
scripts/
  run_backtest.py         CLI: backtest over a historical OHLC CSV
  run_live.py               CLI: run the live/paper trading loop
tests/                    pytest unit tests (indicators, strategy, risk manager)
data/XAUUSD_M5_demo_sample.csv   Synthetic OHLC data for smoke-testing only
```

## Setup

```bash
pip install -r requirements.txt
```

`MetaTrader5` only installs/works on Windows (it talks to a local MT5
terminal process). On Linux/macOS you can still develop the strategy and run
backtests — just skip live trading.

## Backtesting

Provide a CSV with columns `time,open,high,low,close` (time parseable as
UTC), for example real XAUUSD M5 history exported from your broker/MT5:

```bash
python scripts/run_backtest.py --data data/XAUUSD_M5_demo_sample.csv --config config/config.yaml
python scripts/run_backtest.py --data data/your_real_data.csv --plot equity.png
```

Output includes trade count, win rate, profit factor, total return, and max
drawdown.

### Real backtest results (honest numbers, read before trusting this bot)

`data/XAUUSD_M5_real.csv` is 5 years of real XAUUSD M5 data (2020-08-21 to
2025-08-01, 350,903 bars), pulled from the public dataset in
[ilahuerta-IA/backtrader-pullback-window-xauusd](https://github.com/ilahuerta-IA/backtrader-pullback-window-xauusd).

Parameters were tuned with `scripts/optimize.py` using a train/test split
(train: 2020-08 to 2023-08, test: 2023-08 to 2025-08) to reduce overfitting.
**Important caveat:** every single parameter combination tested lost money
on the train split. The reason: the train period was essentially flat for
gold (+0.4% net over 3 years, choppy), while the test period was a strong
uptrend (+71.2%). A trend-pullback strategy structurally needs a trend to
profit from — no amount of parameter tuning fixes that, it can only reduce
how much a choppy period costs you.

A second round of tuning (`scripts/optimize.py --rank-by win_rate_pct`, adding
`atr_tp_mult`, `rsi_oversold/overbought`, and `trailing_atr_mult` to the grid)
found that a **tighter trailing stop matters more than the take-profit
distance** — most winners exit via the trailing stop long before reaching a
far take-profit, so shrinking `atr_tp_mult` from 3.0 to 2.5 changed nothing,
while tightening `trailing_atr_mult` from 1.2 to 1.0 locked in profit sooner
on essentially the same set of trades. Current strategy defaults
(`ema_slow=100`, `rsi_pullback_level=50`, `atr_sl_mult=2.0`, `atr_tp_mult=2.5`,
`trailing_atr_mult=1.0`) generate the same 264 trades / 44.7% win rate no
matter which position-sizing mode is used (sizing only changes lot size,
not entry/exit signals). With `percent_risk` sizing at 1%/trade and a
$10,000 starting balance, that's:

| Metric | Value |
|---|---|
| Trades | 264 (~53/year) |
| Win rate | 44.7% |
| Profit factor | 1.28 |
| Total return | +22.12% / 5 years |
| Max drawdown | -11.78% |

(See "$500 account backtest" above for the same signals under the
`equity_step` sizing that's the current config default — same trades,
different lot sizing, so a different profit factor/drawdown since the
$-per-lot ratio isn't identical between the two modes.)

That is a real edge, but a modest one (~4%/year before broker commissions),
concentrated almost entirely in the 2024-2025 trending period — 2020-2023
was flat-to-losing. **Do not expect this to profit in a sideways/choppy
gold market.** Win rate stays under 45% because the strategy is designed to
cut losers quickly and let a minority of trend trades run — chasing a
higher win rate directly (e.g. tighter take-profit) was tried in the second
optimization round and did not improve profit factor or return, since it
just converts winning trend trades into smaller wins without reducing the
loss count. Re-run `scripts/optimize.py` periodically as new data comes in,
and never skip the demo-account forward-test step before going live.

### Why not just raise `risk_per_trade_pct` for bigger returns?

Position sizing is risk-based (`gold_bot/risk_manager.py`), so return and
drawdown both scale with `risk_per_trade_pct` roughly together. On the same
5-year dataset:

| risk/trade | Annualized return | Max drawdown |
|---|---|---|
| 1% (default) | ~4%/yr | -11.8% |
| 2% | ~7.9%/yr | -22.2% |
| 3% | ~12.0%/yr | -30.6% |
| 5% | ~18.0%/yr | -45.7% |
| 8% | ~29.2%/yr | -61.9% |
| 12% | ~40.7%/yr | **-77.4%** |

There is no setting that gives 50%/yr without a historical drawdown well
past 80% — i.e. a near-certain account blowup the first time markets don't
cooperate. Increasing `risk_per_trade_pct` is a real lever if you
deliberately want more volatility for more expected return, but pick a
number using this table, not a target return in isolation.

### Is 10%/month achievable? (asked directly - tested directly)

The table above predates the current strategy (5:3 R:R, hour 7/9
exclusion, H1+ATR confluence) and only shows the 5-year *average*
annualized rate, which hides how lumpy monthly results actually are with
only ~23 trades/year (~2/month). Re-run on $1000 with the current
strategy, looking at the real month-by-month distribution (61 calendar
months) instead of just the average:

| risk/trade | Avg $/mo | Median $/mo | Worst month | Best month | Months hitting ≥10% | Max DD (5yr) |
|---|---|---|---|---|---|---|
| 2% (current default) | +1.14% | +0.73% | -7.1% | +8.3% | **0%** | -10.1% |
| 5% | +2.80% | +1.82% | -18.0% | +21.2% | 6.6% | -24.1% |
| 8% | +4.45% | +3.08% | -29.5% | +34.3% | 31.1% | -37.4% |
| 10% | +5.61% | +3.78% | -36.2% | +42.7% | 34.4% | -45.8% |
| 15% | +8.44% | +5.61% | -53.7% | +63.9% | 45.9% | -65.3% |
| 20% | +11.25% | +7.57% | -71.9% | +86.3% | 49.2% | -82.9% |
| 30% | +16.82% | +11.35% | -108.2%* | +128.3% | 52.5% | -113.9%* |

(*Max drawdown/worst-month figures below -100% mean a real account would
already be at zero or negative and stopped out by the broker well before
reaching that number - the simulation keeps computing past the point a
live account would have died.)

**Answer: no, not sustainably, at any risk level.** At the current sane
default (2%), average is +1.14%/month and the single best month in 5
years only hit +8.3% - 10% was never reached even once. Pushing risk to
20%/trade gets the *average* month above 10% (+11.25%), but look at the
other columns: the *median* month is only +7.57% (most months still miss
the target), 51% of months are below +10%, and the worst month is -71.9%
with -82.9% max drawdown - i.e. the strategy would have been wiped out
(or margin-called by the broker) at least once in that same 5-year
window. The "average" is dragged up by a handful of huge lucky months
while typical months and bad stretches would have already ended the
account. There is no risk% where "consistent 10%/month" and "survives the
next 5 years" are both true on this strategy's real trade frequency and
win rate - the math (23 trades/year × 57% win rate × PF 2.28) simply
doesn't generate that return without also generating account-ending
variance.

## Live / paper trading (Windows + MT5 required)

1. Install and log into the MT5 terminal for your broker.
2. Set credentials via environment variables (preferred over editing
   `config.yaml` directly):

   ```bash
   set MT5_LOGIN=12345678
   set MT5_PASSWORD=your-password
   set MT5_SERVER=YourBroker-Demo
   ```

3. Run:

   ```bash
   python scripts/run_live.py --config config/config.yaml
   ```

Start on a **demo account** first. The loop polls every `--poll-seconds`
(default 15s), evaluates the strategy once per newly closed M5 bar, trails
stops on open positions, and opens new trades only when the risk manager
allows it.

## Tests

```bash
pytest tests/ -v
```

## Tuning

All strategy/risk/session parameters live in `config/config.yaml` — no code
changes needed to experiment with EMA periods, RSI levels, ATR multipliers,
risk per trade, or session windows. Re-run the backtest after every change
on real historical data before touching a live/demo account.

## Chạy với vốn $500 + xác nhận chart TradingView

```bash
pip install -r requirements.txt
python scripts/tv_check.py --watch 60            # xem phân tích TradingView XAUUSD (không giao dịch)
python scripts/run_live.py --config config/config_500.yaml          # DRY-RUN: chỉ ghi log
python scripts/run_live.py --config config/config_500.yaml --live   # gửi lệnh thật (MT5, Windows)
```
`config/config_500.yaml`: rủi ro 1% ($5)/lệnh trên vốn cố định $500, `dry_run: true` mặc định.
Bot chỉ vào lệnh khi tín hiệu của chiến lược M5 **và** điểm trung bình TradingView (5m/15m/1h)
cùng chiều. Nếu không lấy được dữ liệu TradingView thì bỏ lệnh. `tradingview-ta` là
thư viện không chính thức, có thể ngừng hoạt động bất cứ lúc nào.

## AI trader tự phân tích, vào lệnh và rút kinh nghiệm từ lệnh thua

```bash
export ANTHROPIC_API_KEY=...  MT5_LOGIN=... MT5_PASSWORD=... MT5_SERVER=...
python scripts/run_ai_trader.py paper --advisor claude --base-equity 500 --risk-pct 1   # ảo, dữ liệu thật
python scripts/run_ai_trader.py live  --advisor claude --base-equity 500 --risk-pct 1   # lệnh thật (demo trước)
```
Claude đọc chart M5/M15/H1/H4 -> đề xuất lệnh -> `RiskGuard` duyệt (SL bắt buộc, lot tính từ SL,
giới hạn lỗ ngày, kill switch = tạo file `STOP_TRADING`) -> MT5 vào lệnh.

**Học từ lệnh thua** (`gold_bot/ai_trader/journal.py`): lúc vào lệnh lưu snapshot; lúc đóng lệnh ghi
PnL/R và gắn nhãn nguyên nhân (ngược xu hướng H1/H4, đuổi giá, stop chặt, bị quét stop nhanh...).
Nhật ký `logs/ai_trader/{paper,live}_journal.jsonl` bền qua các lần khởi động lại; mỗi lần hỏi
Claude, các lệnh thua gần nhất và nhóm setup có >= 8 mẫu và kết quả âm/dương được đưa vào prompt.
Bài học chỉ là tham khảo, không bao giờ nới giới hạn của RiskGuard. Đây là "học trong ngữ cảnh",
không phải huấn luyện lại model; mẫu nhỏ thì bài học rất nhiễu.

**Giảm chi phí API: `--advisor gated`.** Chiến lược chỉ có vài tín hiệu/tháng nên không nên hỏi Claude
mỗi 15 phút. Chế độ `gated` để bản rules (miễn phí) lọc trước; chỉ khi rules thấy setup mới gọi Claude
(xác nhận / chỉnh SL-TP / phủ quyết), có thời gian nghỉ `--cooldown-bars` (mặc định 12 nến M5) để không
hỏi lặp cùng một setup. Quản lý lệnh đang mở do rules làm. RiskGuard vẫn là cửa duy nhất tới broker.
`python scripts/run_ai_trader.py paper --advisor gated --base-equity 500`

## Indicator TradingView: tự vẽ vùng kháng cự/hỗ trợ + cảnh báo sắp phá đỉnh

File `pine/gold_sr_breakout.pine` (Pine Script v5). Cách dùng: TradingView -> mở chart OANDA:XAUUSD khung 15m
(khung chart phải <= 1h) -> Pine Editor -> dán nội dung file -> "Add to chart". Indicator tự vẽ các vùng S/R
(gộp pivot 1h và 4h), bảng trạng thái (CHƯA / GẦN PHÁ / SẮP PHÁ / ĐÃ PHÁ / PHÁ GIẢ, điểm 0-7 cho cả hai chiều)
và 8 alert. Tạo alert: chuột phải chart -> Add alert -> Condition chọn "Gold S/R Zones..." -> chọn loại cảnh báo,
Trigger "Once Per Bar Close". CHƯA được biên dịch/kiểm thử trên TradingView thật; nếu có lỗi cú pháp, copy
thông báo lỗi để sửa. Volume trên CFD là tick volume; chấm điểm chỉ là quy tắc kinh nghiệm, chưa backtest.

## Indicator MT5: `mql5/GoldSR_Breakout.mq5`

Bản MQL5 của indicator TradingView ở trên: vẽ vùng KC/HT (pivot H1+H4), bảng trạng thái, chấm điểm 0-7 cho
chiều lên/xuống, mũi tên khi phá / phá giả, và cảnh báo Alert popup / push điện thoại / âm thanh / email.
Cách dùng: MetaEditor -> File -> Open Data Folder -> MQL5/Indicators -> chép file vào -> F7 biên dịch -> kéo
indicator vào chart XAUUSD M15. Push điện thoại: bật `InpPush` và nhập MetaQuotes ID trong Tools > Options >
Notifications. CHƯA được biên dịch/kiểm thử trên MT5 thật; nếu MetaEditor báo lỗi, gửi lại nội dung lỗi để sửa.
Chỉ đánh giá khi nến mới mở (dùng nến đã đóng), không vẽ lại lịch sử; chưa backtest.

## EA RSI 20/80 + Bollinger(20,2) với R:R 5:1 - `mql5/GoldBot_RSI_BB_RR5.mq5`

EA đảo chiều: BUY khi giá quay lại trong băng Bollinger dưới sau khi RSI <= 20, SELL ngược lại với RSI >= 80
(chế độ `MODE_TOUCH` = chạm/ra ngoài băng). SL = 2 x ATR, TP = 5 x SL (1 lệnh thắng gỡ 5 lệnh thua), một vị
thế, không DCA/martingale, rủi ro tính trên vốn cố định `InpBaseEquity`, bỏ lệnh nếu lot tối thiểu vượt
`InpHardRiskPct`. Backtest (`scripts/experiments/rsi_bb_rr5_test.py`, 5 năm, chi phí thật, đơn vị R): với 5:1
hòa vốn cần 16,7% thắng nhưng thực tế chỉ 14-18% nên **hầu hết 48 cấu hình có PF < 1**. Duy nhất M15 / CROSS /
SL 2 ATR dương ở cả hai giai đoạn (PF 1,15 trên 2020-22 và 1,10 trên 2023-25; 141 và 190 lệnh; ~+0,1R/lệnh,
~65 lệnh/năm, tương đương ~+6-7%/năm ở rủi ro 1%). Chọn từ 48 ô nên có thể là nhiễu. Chưa biên dịch trên MT5.

## Hien thi BB + RSI tren bieu do (MT5)
- `mql5/GoldRSI_Panel.mq5`: RSI(14) o cua so con, moc 20/80, doi mau xanh/do trong vung qua ban/qua mua.
- `mql5/GoldRSI_BB_Chart.mq5`: Bollinger(20,2) tren bieu do gia + mui ten BUY/SELL dung dieu kien cua EA
  `GoldBot_RSI_BB_Recovery` (chi nen dau cua vung), bang trang thai (RSI, %B) va canh bao.
  Bien dich CA HAI file trong MetaEditor (F7) roi keo `GoldRSI_BB_Chart` len chart XAUUSD M5; cua so RSI tu dong duoc them.
  Chua bien dich/kiem thu tren MT5 that.

## Backtest tren TradingView
`pine/gold_rsi_bb_recovery_strategy.pine`: strategy Pine v5 cung logic voi EA RSI+BB Recovery (lot gap lo, TP/SL $, nguong RSI/%B, tran lot, reset). Dan vao Pine Editor -> Add to chart tren XAUUSD M5 -> tab "Strategy Tester". Chua bien dich/kiem thu tren TradingView that.

## GoldBot_RSI_BB_Recovery: DCA và bộ lọc phá giá

- `InpUseDCA` (mặc định bật, cần tài khoản hedging): nhồi theo `InpDcaStepGia`, `InpDcaMaxAdds`, `InpDcaLotMult`; chốt cả rổ ở giá trung bình + `InpDcaTpGia`; SL cứng cách mức nhồi cuối `InpDcaStopGia`. `InpDcaUseSL=false` (mặc định): rổ DCA KHÔNG có SL, lỗ không giới hạn. Khi đã nhồi, cắt toàn bộ lệnh ngay khi tổng rổ lãi ≥ `InpDcaProfitUsd`.
- `InpBreakFilter`: chấm 4 dấu hiệu (nến sốc, ATR bùng nổ, ADX mạnh, phá khung N nến); đủ `InpBrMinScore` thì ngừng vào lệnh và ngừng nhồi trong `InpBrCooldown` nến.
- Backtest M5 2020-2025 (`scripts/experiments/dca_breakout_test.py`, lot gốc 0.01, chi phí $0.35/oz): không DCA -$332, thêm lọc +$2; DCA -$1,469, DCA + lọc -$770. DCA cho kết quả tệ hơn không DCA.

## GoldBot_Straddle_Trail (XAUUSD M1)

`mql5/GoldBot_Straddle_Trail.mq5`: BUY STOP + SELL STOP cách giá 1.0, SL 3.0, trailing bắt đầu khi lãi 1.0 giá, cách 0.30, lot cố định 0.01. Chỉ dời SL khi khóa được ít nhất `InpLockGia` (0.12) để đủ phí; thắng/thua tính sau commission. Thông số đo từ video người dùng gửi. Chưa biên dịch, chưa backtest (cần dữ liệu tick).

Kết quả demo 31/12/2026 (Exness Zero, 177 lệnh): -$53.91 (gộp -$34.44, phí -$19.47). Backtest M5 2020-2025 (`straddle_trail_test.py`, `straddle_wide_check.py`): chỉ 3/288 cấu hình có lãi ở nửa đầu; bản SL/trailing rộng (6/8 ATR) +$1,356 mỗi 0.01 lot, PF 1.11, nhưng toàn bộ lãi đến từ lệnh BUY và năm 2025 lỗ. Không coi là có lợi thế chắc chắn.

SL xa + trailing từ 1 giá (`straddle_intrabar_test.py`, đường giá giả lập trong nến M5, khớp với demo: -0.26 so với -0.30 mỗi lệnh): mọi SL 2-12 giá đều lỗ khoảng $0.26-0.37 mỗi lệnh 0.01 lot, xấp xỉ đúng bằng chi phí. Tỷ lệ thắng tăng nhưng không tạo lợi thế.

## GoldBot_LuoiHaiChieu (kiểu clip "Gold Hitter")

Lưới hai chiều, mỗi bên một rổ riêng: bước 2.3 giá, lot ×1.3, chốt cả rổ khi vượt giá trung bình 1.0 giá, không SL từng lệnh. `InpMaxLossPct` (10%) cắt hết cả hai bên; đặt 0 để giống clip. Mô phỏng (`two_side_avg_grid_test.py`, đường giá trong nến M5 là giả lập): không cắt lỗ thì vốn $50,000 cháy 19% trong 30 ngày, 67% trong 180 ngày; $446 cháy 98% trong 30 ngày. Có cắt lỗ 10% thì vốn $446-$10,000 vẫn mất dần hết. Chưa biên dịch.

## GoldBot_PhaDinhDay (ý tưởng "Scraper Gold")

Bốn engine A-D đặt BUY STOP dưới đỉnh H1 chưa bị phá và SELL STOP trên đáy. SL/TP/trailing đọc từ video; khoảng đặt lệnh và cách tìm đỉnh/đáy là ước lượng. Không phải code gốc, chưa biên dịch trên MT5.
Mô phỏng (`swing_breakout_engines_test.py`, `swing_breakout_robust.py`; lot 0.01, chi phí $0.26, mỗi engine 1 lệnh mỗi chiều, đường giá trong nến M5 giả lập nên không thấy được đà ở cấp tick):
- Trailing sát 0.9 như video: 5 năm khoảng -$2,300, từ 10/2024 khoảng -$330.
- Chỉ SL/TP (`InpExit=2`): 5 năm khoảng -$500; từ 10/2024 khoảng +$1,300, gần như toàn bộ từ BUY.

## GoldBot_PhaCanDaKhung (luật dựng lại từ video "Gold Reaper")

7 chiến lược con phá đỉnh/đáy trên H1, H4, D1, W1. Khung, số nến xác nhận, khoảng vào lệnh, SL/TP đọc từ bảng lệnh Strategy Tester 01/2024 trong video và đối chiếu với giá M5 thật. Ngưỡng hòa vốn và việc đóng lệnh khi có lệnh ngược là suy luận. Không phải code gốc, chưa biên dịch trên MT5.

Mô phỏng 08/2020-08/2025, 0.01 lot mỗi lệnh, chi phí $0.26, giá trong nến M5 giả lập nhưng buộc chạm High/Low thật (`reaper_rules_test.py`, `reaper_5y_test.py`, `reaper_sides_test.py`):
- Khoảng 2,460 lệnh, PF 1.36-1.44, lãi $2,800-$3,400, sụt giảm khoảng $500.
- Nhạy với trượt giá: trượt 3% độ dài nến PF 1.29, 6% PF 1.21, 10% PF 1.07.
- BUY PF 1.68, SELL PF 0.92 (trượt 3%): gần hết lãi đến từ BUY trong giai đoạn vàng tăng.
- Đối chứng xáo trộn thứ tự ngày: lỗ cả 3 lần (PF 0.69-0.85), tức mô phỏng không tự tạo ra lãi.
- 04/01-21/06/2024: bản dựng lại 228 lệnh, PF 1.18-1.30; báo cáo của người bán 265 lệnh, PF 2.66.

Strategy Tester Exness demo, real ticks, 01-12/2026, $3,000, 0.01 lot: +$3,179, PF 1.91, 551 lệnh. KẾT QUẢ NÀY KHÔNG DÙNG ĐƯỢC LÀM BẰNG CHỨNG: cả năm không có giao dịch nào vào thứ 6, nhiều khả năng do sàn đang đóng phiên thứ 6 (01/01/2027 nghỉ lễ) và Tester áp lịch phiên hiện tại cho cả quá khứ. Các cú khớp lệch 15-200 giá lúc mở cửa đầu tuần cũng có thể do đó. Cần chạy lại khi phiên thứ 6 mở. Bản 1.11 cảnh báo khi thiếu phiên.

## MoonDog_EA v2.03 (bản tự làm lại theo cách đánh của MoonDog EA, không phải bản gốc; tên cũ: GoldBot_PhaDinhKhoaLai)

Luật đo từ lịch sử lệnh đặt/hủy trong báo cáo: phá đỉnh/đáy H1, 5 module, SL 2 giá, TP 15 (Apex 14), khóa 50% lãi cao nhất từ khi lãi 1 giá, chỉ xét lại lúc mở nến H1, vào lại cùng mức tối đa 5 lần, đặt lệnh từ 23:15 tới 21:43 hôm sau. Theo sách hướng dẫn V4.40 của bản gốc: thứ 2 bắt đầu từ 05:00, thứ 6 dừng lúc 18:00, nghỉ quanh NFP/CPI (-30/+60 phút) và FOMC (-60/+150 phút), có thêm mức khóa lãi riêng từng module (`InpLockPerModule`, mặc định tắt).

Bộ lọc của bản gốc là hai mô hình ONNX nằm trong file kín, nên dùng hồi quy logistic gần đúng (`InpFilter`): biến động, đà 12 giờ, độ lệch MA144, độ thẳng xu hướng D1, thứ và giờ. Khớp trên 2021-2023, chấm trên 2024-2025/08: 235/342 lệnh MoonDog có lệnh tương ứng của bot, 191/289 lệnh của bot có lệnh MoonDog tương ứng. Hệ số trong EA khớp lại trên toàn bộ 2021-2025.

Có thêm thứ 6 tới 18:00 và bỏ sáng thứ 2: 736 lệnh, +$383 / +$236 / +$59 với chi phí $0.16 / $0.36 / $0.60 (hệ số khớp trên cùng giai đoạn; không có dữ liệu thứ 6 để khớp).

Mô phỏng M5 02/2021-08/2025, 0.01 lot, không tính thứ 6: 597 lệnh, chi phí $0.16: +$320, sụt giảm khoảng $50; $0.36: +$200; $0.60: +$57. Riêng 2024-2025/08: +$182 / +$125 / +$55. Đường giá trong nến M5 là giả lập; chưa biên dịch trên MT5.

Báo cáo gốc ($1,000 thành $44.8 triệu) không dùng làm bằng chứng lợi nhuận: chất lượng dữ liệu 60%, tick giả lập, khớp lý tưởng, lot tăng tới 200.

## Quantum_Titan (bản tự làm lại theo cách đánh của "Quantum Titan MT5", không phải bản gốc)

Luật suy ra từ báo cáo tick thật 2026: Core A phá đỉnh/đáy ngày hôm trước (SL 4 giá, SL bám sau 0.73 giá), Core B phá đỉnh/đáy H1 lớn (SL 15 giá, TP 0.33%, khóa hòa vốn khi lãi 0.15%). Nghỉ ngày FOMC, NFP, lễ Mỹ và 16/12-19/01.

Chạy chính mã EA trên tick Exness Zero Spread bằng bộ giả lập nhỏ (không phải MT5): trùng 153/163 lệnh của báo cáo (A 103/111, B 50/52), không có lệnh nào thừa ở Core A, 2 lệnh thừa ở Core B. Chưa biên dịch trên MT5.

`scripts/experiments/titan_rules_ticks.py`, tick thật 2021-2026, 0.01 lot mỗi Core, đã trừ phí $0.055 mỗi lệnh, trễ 100 ms + SL trượt thêm 0.1 giá: Core A 869 lệnh, PF 1.38, +$241; Core B 397 lệnh, PF 2.06, +$870, lãi cả 6 năm; cả hai sụt giảm $72. Trễ 200 ms + trượt 0.2: A +$87 (PF 1.12), B +$824. Luật chỉ dò trên 2026; 2021-2025 là dữ liệu chưa dùng để dò, nhưng tác giả gốc có thể đã tối ưu trên giai đoạn đó.
