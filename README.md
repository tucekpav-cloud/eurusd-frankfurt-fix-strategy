# EUR/USD Frankfurt Fix Intraday Strategy (Pine Script v6)

An open-source **TradingView (Pine Script v6)** time-based intraday backtesting strategy targeting recurring institutional order flow on **EUR/USD** around the **Frankfurt / ECB daily fixing window**.

Instead of relying on lagging technical oscillators, the strategy isolates two strict session windows (Tuesday–Friday) with zero overnight exposure, dynamic equity-based micro-lot position sizing, hard stop-loss protection, and realistic spot ECN transaction costs built directly into the backtest engine.

> **Backtest results, live execution notes & parameter discussions:** [Forex Scalping Forum (forex-scalping.com)](https://forex-scalping.com/)

<!-- Uncomment after uploading a TradingView strategy tester screenshot named screenshot.png -->
<!-- ![EURUSD Frankfurt Fix Strategy Preview](screenshot.png) -->

---

## Strategy Logic

All times are evaluated in **`Europe/London`** (UK and Frankfurt switch Daylight Saving Time on the same Sundays, so Frankfurt is always `London + 1 hour` year-round):

1. **Trade 1 — Pre-Fixing Short Drift (`09:00 → 13:00 London` / `10:00 → 14:00 Frankfurt`):**
   * Opens a short position at `09:00` London time on active trading days (default: **Tuesday–Friday**).
   * Protected by a hard `40-pip` stop loss and closed automatically at `13:00` London (`14:00` Frankfurt), just ahead of the `14:15 CET` ECB reference rate fixing window.
2. **Trade 2 — Conditional Post-Drop Rebound (`13:00 → 15:00 London`):**
   * At `13:00` London time, checks whether EUR/USD declined by at least **`2.0 pips`** over the preceding 15 minutes.
   * If triggered, opens a long position (simultaneously reversing Trade 1 if still open), protected by a `40-pip` stop loss, and exits flat at `15:00` London.
3. **Zero Overnight Risk & Micro-Lot Risk Sizing:**
   * All positions close strictly intraday.
   * Position size scales dynamically to `1.0%` of current strategy equity per trade based on the configured stop distance, rounded down to whole micro lots (`1,000` units).

---

## Built-In Cost & Leverage Assumptions

To avoid over-optimistic backtests, realistic retail ECN execution friction is configured directly in `strategy()` for 5-digit spot EUR/USD feeds:

| Cost / Execution Parameter | Value | Effective Impact |
| :--- | :--- | :--- |
| **Commission** | `$0.00003` per unit (`cash_per_contract`) | `0.6 pips` round-turn ($3.00 per standard lot per side) |
| **Slippage & Spread Buffer** | `3 ticks` per fill | `0.6 pips` round-turn (0.3 pip entry + 0.3 pip exit) |
| **Total Modeled Friction** | — | **`~1.2 pips` per round-turn trade** |
| **Margin Requirement** | `3.34%` long / short | `~30:1` retail leverage (ESMA standard) |

---

## Installation & Backtesting (TradingView)

1. Open [TradingView](https://www.tradingview.com/) and load a 5-digit **EURUSD** spot chart (e.g., `ICMARKETS:EURUSD` or `OANDA:EURUSD`) on the **5-minute** timeframe (`1m`, `3m`, and `15m` are also supported; invalid timeframes trigger an automatic guard).
2. Open the **Pine Editor** tab at the bottom of the screen.
3. Copy the code from `eurusd_frankfurt_fix_strategy.pine`, paste it into the editor, click **Save**, and select **Add to chart**.
4. Open the **Strategy Tester** tab to inspect performance. Because standard intraday charts load limited historical bars, use TradingView **Deep Backtesting** for multi-year validation (set `Test the last` to `All loaded history` when using Deep Backtesting date selectors).

---

## Configurable Inputs

| Group | Parameter | Default | Description |
| :--- | :--- | :--- | :--- |
| **Trade 1** | Use trade 1 / Sell at (London) | `true` / `09:00` | Toggles and schedules the pre-fixing short entry. |
| **Fixing** | Fixing (London) | `13:00` | Exit time for Trade 1 and evaluation time for Trade 2. |
| **Trade 2** | Use trade 2 / Min 15m drop / Close at | `true` / `2.0 pips` / `15:00` | Controls the conditional rebound long trade and hard time exit. |
| **Days & Risk** | Trading Days | `Tue – Fri` | Day-of-week filter (Monday excluded by default). |
| **Days & Risk** | Stop Loss / Risk per Trade | `40.0 pips` / `1.0%` | Hard stop distance and equity-based micro-lot position sizing. |
| **Back-test** | Test the last | `All loaded history` | Optional rolling lookback window (`3`, `6`, `10` years, or all data). |

---

## Related Open-Source Trading Tools

* **[EURUSD Session Structure & ADR Scalper (Pine Script v5)](https://github.com/tucekpav-cloud/eurusd-scalping-indicator-pinescript)** — 14-day ADR exhaustion tracker, H4/D1 structure, and London/NY killzones.
* **[XAUUSD Scalping Indicator (Pine Script v5)](https://github.com/tucekpav-cloud/xauusd-scalping-indicator-pinescript)** — Price action & volatility scalping toolkit for Spot Gold.
* **[XAGUSD Liquidity Sweep Scalper (Pine Script v5)](https://github.com/tucekpav-cloud/xagusd-scalping-indicator-pinescript)** — Asian session & PDH/PDL liquidity sweep detector for Spot Silver.
* **[XAUUSD / XAGUSD Correlation & SMT Divergence (Pine Script v5)](https://github.com/tucekpav-cloud/xauusd-xagusd-correlation-smt-pinescript)** — Log-return correlation, Gold/Silver Ratio Z-Score, and SMT divergence engine.
* **Community & Technical Discussions:** [forex-scalping.com](https://forex-scalping.com/) — Price action scalping, ECN execution, MQL5/cTrader utilities, and live market structure notes.

---

## License

Released under the **MIT License**. Free to test, modify, and adapt for your own research.

*Disclaimer: This strategy is provided strictly for educational and quantitative research purposes. Past backtest performance does not guarantee future live trading results.*
