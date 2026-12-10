// FrankfurtFix_cTrader.cs - cTrader cBot
// EUR/USD intraday strategy around the Frankfurt fixing
// Documentation & discussion: https://forex-scalping.com/
//
// Trade 1: sell at 09:00 London time, close at 13:00 (14:00 in Frankfurt, just before the ECB's daily fixing).
// Trade 2: at 13:00, if EUR/USD fell at least 2 pips in the last 15 minutes, buy and close at 15:00.
// Tuesday to Friday, 40-pip stop on both, nothing held overnight.
//
// Install: cTrader > Algo > New cBot > replace all the code with this file > Build,
// then add an instance on EURUSD, m5. London summer time is handled automatically.
// Back-test with "Tick data" or "m1 bars" and set your broker's commission.

using System;
using System.Linq;
using cAlgo.API;
using cAlgo.API.Internals;

namespace cAlgo.Robots
{
    [Robot(TimeZone = TimeZones.UTC, AccessRights = AccessRights.None)]
    public class FrankfurtFix : Robot
    {
        private const string TradeLabel = "FrankfurtFix";
        private const int EntryWindowMinutes = 2;   // a trade may open up to this many minutes late

        [Parameter("Use trade 1", Group = "Trade 1: sell before the fixing", DefaultValue = true)]
        public bool UseSell { get; set; }

        [Parameter("Sell at: hour (London time)", Group = "Trade 1: sell before the fixing", DefaultValue = 9, MinValue = 0, MaxValue = 23)]
        public int SellHour { get; set; }

        [Parameter("Sell at: minute", Group = "Trade 1: sell before the fixing", DefaultValue = 0, MinValue = 0, MaxValue = 59)]
        public int SellMinute { get; set; }

        [Parameter("Fixing: hour (London time)", Group = "Fixing: trade 1 closes, trade 2 may open", DefaultValue = 13, MinValue = 0, MaxValue = 23)]
        public int FixHour { get; set; }

        [Parameter("Fixing: minute", Group = "Fixing: trade 1 closes, trade 2 may open", DefaultValue = 0, MinValue = 0, MaxValue = 59)]
        public int FixMinute { get; set; }

        [Parameter("Use trade 2", Group = "Trade 2: buy the rebound", DefaultValue = true)]
        public bool UseBuy { get; set; }

        [Parameter("Only after a 15-minute drop of (pips)", Group = "Trade 2: buy the rebound", DefaultValue = 2.0, MinValue = 0.0, Step = 0.5)]
        public double MinDropPips { get; set; }

        [Parameter("Close at: hour (London time)", Group = "Trade 2: buy the rebound", DefaultValue = 15, MinValue = 0, MaxValue = 23)]
        public int EndHour { get; set; }

        [Parameter("Close at: minute", Group = "Trade 2: buy the rebound", DefaultValue = 0, MinValue = 0, MaxValue = 59)]
        public int EndMinute { get; set; }

        [Parameter("Monday", Group = "Days", DefaultValue = false)]
        public bool TradeMonday { get; set; }

        [Parameter("Tuesday", Group = "Days", DefaultValue = true)]
        public bool TradeTuesday { get; set; }

        [Parameter("Wednesday", Group = "Days", DefaultValue = true)]
        public bool TradeWednesday { get; set; }

        [Parameter("Thursday", Group = "Days", DefaultValue = true)]
        public bool TradeThursday { get; set; }

        [Parameter("Friday", Group = "Days", DefaultValue = true)]
        public bool TradeFriday { get; set; }

        [Parameter("Stop loss (pips)", Group = "Risk", DefaultValue = 40.0, MinValue = 5.0, Step = 5.0)]
        public double StopLossPips { get; set; }

        [Parameter("Risk per trade, % of balance (0 = fixed lots)", Group = "Risk", DefaultValue = 1.0, MinValue = 0.0, MaxValue = 5.0, Step = 0.1)]
        public double RiskPercent { get; set; }

        [Parameter("Fixed lots (used when risk is 0)", Group = "Risk", DefaultValue = 0.1, MinValue = 0.01, Step = 0.01)]
        public double FixedLots { get; set; }

        [Parameter("Skip the trade above this spread (pips)", Group = "Risk", DefaultValue = 1.5, MinValue = 0.1, Step = 0.1)]
        public double MaxSpreadPips { get; set; }

        private int _sellTime;
        private int _fixTime;
        private int _endTime;
        private Bars _m5;
        private DateTime _lastSellDay = DateTime.MinValue;   // London date of the latest trade 1
        private DateTime _lastBuyDay = DateTime.MinValue;    // London date of the latest trade 2
        private DateTime _retryAt = DateTime.MinValue;       // no orders before this time, after a failed one

        protected override void OnStart()
        {
            _sellTime = SellHour * 60 + SellMinute;
            _fixTime = FixHour * 60 + FixMinute;
            _endTime = EndHour * 60 + EndMinute;

            if (_fixTime <= _sellTime || _endTime <= _fixTime)
            {
                Print("The times must be in order: sell, fixing, close.");
                Stop();
                return;
            }

            if (!SymbolName.Contains("EURUSD"))
                Print("This strategy was only tested on EURUSD, not on {0}.", SymbolName);

            _m5 = MarketData.GetBars(TimeFrame.Minute5);

            // After a restart, remember today's trades so that none is opened twice
            foreach (var trade in History.Where(t => t.Label == TradeLabel && t.SymbolName == SymbolName))
            {
                var day = ToLondon(trade.EntryTime).Date;
                if (trade.TradeType == TradeType.Sell && day > _lastSellDay)
                    _lastSellDay = day;
                if (trade.TradeType == TradeType.Buy && day > _lastBuyDay)
                    _lastBuyDay = day;
            }

            Print("Frankfurt Fix started. London time is {0:yyyy-MM-dd HH:mm}.", ToLondon(Server.Time));
        }

        protected override void OnTick()
        {
            var now = Server.Time;
            if (now < _retryAt)
                return;

            var london = ToLondon(now);
            var minute = london.Hour * 60 + london.Minute;

            var position = Positions.Find(TradeLabel, SymbolName);
            if (position != null)
            {
                var isSell = position.TradeType == TradeType.Sell;
                var from = isSell ? _sellTime : _fixTime;
                var until = isSell ? _fixTime : _endTime;
                var keep = minute >= from && minute < until && ToLondon(position.EntryTime).Date == london.Date;
                if (keep || !CloseTrade(position, now))
                    return;
            }

            if (!DayAllowed(london.DayOfWeek))
                return;

            var fixingUtc = new DateTime(now.Year, now.Month, now.Day, now.Hour, now.Minute, 0, DateTimeKind.Utc)
                .AddMinutes(_fixTime - minute);

            if (UseSell && london.Date != _lastSellDay && InEntryWindow(minute, _sellTime))
                OpenTrade(TradeType.Sell, now, london.Date);
            else if (UseBuy && london.Date != _lastBuyDay && InEntryWindow(minute, _fixTime)
                     && DropBefore(fixingUtc) >= MinDropPips - 0.000001)
                OpenTrade(TradeType.Buy, now, london.Date);
        }

        private static bool InEntryWindow(int minute, int start)
        {
            return minute >= start && minute < start + EntryWindowMinutes;
        }

        // How far the price fell in the 15 minutes before the fixing, in pips
        private double DropBefore(DateTime fixing)
        {
            var last = _m5.OpenTimes.GetIndexByTime(fixing.AddMinutes(-5));   // the 5-minute bar that ends at the fixing
            if (last < 3)
                return double.MinValue;
            return (_m5.ClosePrices[last - 3] - _m5.ClosePrices[last]) / Symbol.PipSize;
        }

        private void OpenTrade(TradeType type, DateTime now, DateTime today)
        {
            if (Symbol.Spread / Symbol.PipSize > MaxSpreadPips)
                return;   // spread too wide, look again on the next tick

            var units = RiskPercent > 0
                ? Account.Balance * RiskPercent / 100.0 / (StopLossPips * Symbol.PipValue)
                : Symbol.QuantityToVolumeInUnits(FixedLots);

            units = Math.Min(units, Symbol.VolumeInUnitsMax);

            if (units < Symbol.VolumeInUnitsMin)
            {
                Print("The account is too small for {0}% risk with this stop. Trade skipped.", RiskPercent);
            }
            else
            {
                var volume = Symbol.NormalizeVolumeInUnits(units, RoundingMode.Down);
                var result = ExecuteMarketOrder(type, SymbolName, volume, TradeLabel, StopLossPips, null);
                if (!result.IsSuccessful)
                {
                    _retryAt = now.AddSeconds(3);
                    Print("Order failed: {0}", result.Error);
                    return;
                }
            }

            if (type == TradeType.Sell)
                _lastSellDay = today;
            else
                _lastBuyDay = today;
        }

        private bool CloseTrade(Position position, DateTime now)
        {
            var result = ClosePosition(position);
            if (result.IsSuccessful)
                return true;

            _retryAt = now.AddSeconds(3);
            Print("Close failed: {0}", result.Error);
            return false;
        }

        private bool DayAllowed(DayOfWeek day)
        {
            switch (day)
            {
                case DayOfWeek.Monday: return TradeMonday;
                case DayOfWeek.Tuesday: return TradeTuesday;
                case DayOfWeek.Wednesday: return TradeWednesday;
                case DayOfWeek.Thursday: return TradeThursday;
                case DayOfWeek.Friday: return TradeFriday;
                default: return false;
            }
        }

        // UK summer time runs from the last Sunday of March to the last Sunday of October, changing at 01:00 UTC
        private static DateTime ToLondon(DateTime utc)
        {
            var summerStart = LastSunday(utc.Year, 3).AddHours(1);
            var summerEnd = LastSunday(utc.Year, 10).AddHours(1);
            return utc >= summerStart && utc < summerEnd ? utc.AddHours(1) : utc;
        }

        private static DateTime LastSunday(int year, int month)
        {
            var lastDay = new DateTime(year, month, 31);   // March and October both have 31 days
            return lastDay.AddDays(-(int)lastDay.DayOfWeek);
        }
    }
}
