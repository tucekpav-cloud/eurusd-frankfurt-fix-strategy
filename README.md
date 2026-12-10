# EUR/USD Frankfurt Fix Intraday Strategy (Pine Script v6 & MetaTrader 5)

An open-source time-based intraday trading strategy for **TradingView (Pine Script v6)** and **MetaTrader 5 (MQL5)** targeting recurring institutional order flow on **EUR/USD** around the **Frankfurt / ECB daily fixing window**.

Instead of relying on lagging technical oscillators, the strategy isolates two strict session windows (Tuesday–Friday) with no overnight exposure, dynamic risk-based position sizing, hard stop-loss protection, and realistic spot ECN transaction costs built directly into the backtest engine.

> **Backtest results, live execution notes & parameter discussions:** [Forex Scalping Forum (forex-scalping.com)](https://forex-scalping.com/)

<!-- Uncomment after uploading a TradingView or MT5 screenshot named screenshot.png -->
<!-- ![EURUSD Frankfurt Fix Strategy Preview](screenshot.png) -->

---

## Strategy Logic

All times are evaluated in **`Europe/London`** (the UK and Frankfurt switch Daylight Saving Time on the same Sundays, so Frankfurt is always `London + 1 hour` year-round):

1. **Trade 1 — Pre-Fixing Short Drift (`09:00 → 13:00 London` / `10:00 → 14:00 Frankfurt`):**
   * Opens a short position at `09:00` London time on active trading days (default: **Tuesday–Friday**).
   * Protected by a hard `40-pip` stop loss and closed automatically at `13:00` London (`14:00` Frankfurt), just ahead of the `14:15 CET` ECB reference rate fixing window.
2. **Trade 2 — Conditional Post-Drop Rebound (`13:00 → 15:00 London`):**
   * At `13:00` London time, checks whether EUR/USD declined by at least **`2.0 pips`** over the preceding 15 minutes.
   * If triggered, opens a long position (simultaneously closing/reversing Trade 1 if still open), protected by a `40-pip` stop loss, and exits flat at `15:00` London.
3. **No Overnight Exposure & Dynamic Risk Sizing:**
   * All positions close strictly intraday.
   * Position size scales dynamically to `1.0%` risk per trade based on the configured stop distance (`strategy.equity` rounded down to whole micro lots in TradingView; `ACCOUNT_BALANCE` rounded down to broker volume step—or optional fixed lots—in MetaTrader 5).

---

## Built-In Cost & Leverage Assumptions (TradingView)

To avoid over-optimistic backtests, realistic retail ECN execution friction is configured directly in `strategy()` for 5-digit spot EUR/USD feeds:

| Cost / Execution Parameter | Value | Effective Impact |
| :--- | :--- | :--- |
| **Commission** | `$0.00003` per unit (`cash_per_contract`) | `0.6 pips` round-turn ($3.00 per standard lot per side) |
| **Slippage & Spread Buffer** | `3 ticks` per fill | `0.6 pips` round-turn (0.3 pip entry + 0.3 pip exit) |
| **Total Modeled Friction** | — | **`~1.2 pips` per round-turn trade** |
| **Margin Requirement** | `3.34%` long / short | `~30:1` retail leverage (ESMA standard) |

---

## Installation & Backtesting (TradingView)

1. Open [TradingView](https://www.tradingview.com/) and load a 5-digit **EURUSD** spot chart (e.g., `ICMARKETS:EURUSD` or `OANDA:EURUSD`) on the **5-minute** timeframe (`1m`, `3m`, and `15m` are also supported; unsupported timeframes trigger an automatic guard).
2. Open the **Pine Editor** tab at the bottom of the screen.
3. Copy the code from `eurusd_frankfurt_fix_strategy.pine`, paste it into the editor, click **Save**, and select **Add to chart**.
4. Open the **Strategy Tester** tab to inspect performance. Because standard intraday charts load limited historical bars, use TradingView **Deep Backtesting** for multi-year validation (set `Test the last` to `All loaded history` when using Deep Backtesting date selectors).

---

## MetaTrader 5 (MQL5 Expert Advisor)

The `mt5/FrankfurtFix_MT5.mq5` Expert Advisor implements the exact same rules for live execution and MT5 Strategy Tester backtesting, with additional live-execution safeguards:

* **Automatic Broker Clock & DST Detection:** Detects broker GMT offset automatically on live accounts and converts to `Europe/London` time; supports configurable winter GMT offset and `US` / `EU` / `None` DST rules for Strategy Tester runs.
* **Live Execution Protections:** Configurable maximum spread filter (`1.5 pips` default), stale-quote guard (`120s`), automatic filling-mode detection (`FOK`/`IOC`/`RETURN`), and restart-safe deal-history recovery (`RestoreTradeDays()`) to prevent duplicate entries after VPS/terminal restarts.
* **Flexible Position Sizing:** Supports dynamic `% of account balance` risk sizing (via `OrderCalcProfit()` with free-margin validation) or fixed lot sizing (`InpRiskPercent = 0`).

### Installation (MetaTrader 5)

1. Open **MetaEditor** in MetaTrader 5 (`F4`) and create a new Expert Advisor named `FrankfurtFix_MT5`, or place `mt5/FrankfurtFix_MT5.mq5` inside `MQL5/Experts/`.
2. Compile with **`F7`** (0 errors).
3. Drag **FrankfurtFix_MT5** onto an **EURUSD M5** chart and enable **Algo Trading**.
4. Verify that the **London time** displayed in the top-left chart comment matches actual London time.

> **Strategy Tester Clock Note:** MT5's Strategy Tester cannot auto-detect broker GMT offset. Set `InpWinterOffset` and `InpDstRule` to match your historical data feed (most ECN brokers use `GMT+2` winter with `DST_US`, where Trade 1 runs `11:00–15:00` server time).

---

## Configurable Inputs

| Group | Parameter (TV / MT5) | Default | Description |
| :--- | :--- | :--- | :--- |
| **Trade 1** | `Use trade 1` / `Sell at (London)` | `true` / `09:00` | Toggles and schedules the pre-fixing short entry. |
| **Fixing** | `Fixing (London)` | `13:00` | Exit time for Trade 1 and evaluation time for Trade 2. |
| **Trade 2** | `Use trade 2` / `Min 15m drop` / `Close at` | `true` / `2.0 pips` / `15:00` | Controls the conditional rebound long trade and hard time exit. |
| **Days & Risk** | `Trading Days` | `Tue – Fri` | Day-of-week filter (Monday excluded by default). |
| **Days & Risk** | `Stop Loss` / `Risk per Trade` | `40.0 pips` / `1.0%` | Hard stop distance and dynamic position sizing (`0` = fixed lots in MT5). |
| **TV Back-test** | `Test the last` | `All loaded history` | Optional rolling lookback window (`3`, `6`, `10` years, or all data). |
| **MT5 Execution** | `Max Spread` / `Winter GMT` / `DST Rule` / `Magic` | `1.5 pips` / `2` / `DST_US` / `900130` | Spread filter, Strategy Tester broker clock settings, and EA magic number. |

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
