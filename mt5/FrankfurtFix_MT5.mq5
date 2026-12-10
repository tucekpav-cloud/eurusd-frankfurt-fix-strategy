//+------------------------------------------------------------------+
//| FrankfurtFix_MT5.mq5                                             |
//| EUR/USD intraday strategy around the Frankfurt fixing            |
//| Documentation & discussion: https://forex-scalping.com/          |
//|                                                                  |
//| Trade 1: sell at 09:00 London time, close at 13:00               |
//|          (14:00 in Frankfurt, just before the ECB's daily        |
//|          currency fixing).                                       |
//| Trade 2: at 13:00, if EUR/USD fell at least 2 pips in the last   |
//|          15 minutes, buy and close at 15:00.                     |
//| Tuesday to Friday, 40-pip stop on both, nothing held overnight.  |
//|                                                                  |
//| Install: MetaEditor > open this file > Compile (F7), then drag   |
//| it onto a EURUSD M5 chart and allow algo trading.                |
//|                                                                  |
//| IMPORTANT - the broker clock:                                    |
//|  - Live: it is detected automatically. Check that the "London    |
//|    time" shown in the corner of the chart is right.              |
//|  - Strategy Tester: it cannot be detected. Most brokers run on   |
//|    GMT+2 in winter with US summer time, which is the default.    |
//|    Set correctly, trade 1 mostly runs 11:00-15:00 on the chart   |
//|    of such a broker. If yours differs, change the inputs.        |
//+------------------------------------------------------------------+
#property copyright   "Frankfurt Fix"
#property link        "https://forex-scalping.com/"
#property version     "1.00"
#property description "Sells EURUSD from 09:00 to 13:00 London time, then buys the rebound until 15:00."
#property description "Tuesday to Friday, fixed stop loss. Use on a EURUSD M5 chart."

#include <Trade\Trade.mqh>

#define ENTRY_WINDOW_MIN 2      // a trade may open up to this many minutes late
#define RETRY_SECONDS    3      // pause after a failed order
#define DROP_BARS        3      // the drop before trade 2 is measured over 3 bars of 5 minutes

enum ENUM_DST_RULE
  {
   DST_US   = 0,   // US dates (most brokers)
   DST_EU   = 1,   // European dates
   DST_NONE = 2    // No summer time
  };

input group "Trade 1: sell before the fixing"
input bool          InpUseSell       = true;    // Use trade 1
input int           InpSellHour      = 9;       // Sell at: hour (London time)
input int           InpSellMinute    = 0;       // Sell at: minute

input group "Fixing: trade 1 closes, trade 2 may open"
input int           InpFixHour       = 13;      // Fixing: hour (London time)
input int           InpFixMinute     = 0;       // Fixing: minute

input group "Trade 2: buy the rebound"
input bool          InpUseBuy        = true;    // Use trade 2
input double        InpMinDropPips   = 2.0;     // Only after a 15-minute drop of (pips)
input int           InpEndHour       = 15;      // Close at: hour (London time)
input int           InpEndMinute     = 0;       // Close at: minute

input group "Days"
input bool          InpMonday        = false;   // Trade on Monday
input bool          InpTuesday       = true;    // Trade on Tuesday
input bool          InpWednesday     = true;    // Trade on Wednesday
input bool          InpThursday      = true;    // Trade on Thursday
input bool          InpFriday        = true;    // Trade on Friday

input group "Risk"
input double        InpStopLossPips  = 40.0;    // Stop loss (pips)
input double        InpRiskPercent   = 1.0;     // Risk per trade, % of balance (0 = fixed lots)
input double        InpFixedLots     = 0.10;    // Fixed lots (used when risk is 0)
input double        InpMaxSpreadPips = 1.5;     // Skip the trade above this spread (pips)

input group "Broker clock"
input bool          InpAutoClock     = true;    // Detect the broker clock when live
input int           InpWinterOffset  = 2;       // Broker GMT offset in winter (hours)
input ENUM_DST_RULE InpDstRule       = DST_US;  // Broker summer time follows

input group "Orders"
input long          InpMagic         = 900130;  // Magic number
input int           InpDeviation     = 10;      // Maximum price deviation (points)

CTrade   g_trade;
double   g_pip      = 0.0001;
int      g_sellMin  = 540;
int      g_fixMin   = 780;
int      g_endMin   = 900;
int      g_lastSell = 0;       // London date (yyyymmdd) of the latest trade 1
int      g_lastBuy  = 0;       // London date (yyyymmdd) of the latest trade 2
datetime g_retryAt  = 0;       // no orders before this time, after a failed one

//+------------------------------------------------------------------+
//| Start and stop                                                   |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_pip     = (_Digits==3 || _Digits==5) ? 10*_Point : _Point;
   g_sellMin = InpSellHour*60+InpSellMinute;
   g_fixMin  = InpFixHour*60+InpFixMinute;
   g_endMin  = InpEndHour*60+InpEndMinute;

   if(g_fixMin<=g_sellMin || g_endMin<=g_fixMin || InpStopLossPips<=0.0)
     {
      Print("Frankfurt Fix: the times must be in order (sell, fixing, close) and the stop must be above 0.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   if(StringFind(_Symbol,"EURUSD")<0)
      Print("Frankfurt Fix: this strategy was only tested on EURUSD, not on ",_Symbol,".");

   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)InpDeviation);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   RestoreTradeDays();
   if(!MQLInfoInteger(MQL_TESTER))
      EventSetTimer(1);

   datetime server=TimeCurrent();
   Print("Frankfurt Fix started. Broker clock is GMT",StringFormat("%+d",BrokerOffset(server)/3600),
         " and London time is ",TimeToString(ToLondon(server),TIME_DATE|TIME_MINUTES),".");
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
  }

void OnTick()
  {
   Run();
  }

void OnTimer()
  {
   Run();
   ShowStatus();
  }

//+------------------------------------------------------------------+
//| Strategy                                                         |
//+------------------------------------------------------------------+
void Run()
  {
   datetime server=TimeCurrent();               // time of the latest quote
   if(server<g_retryAt)
      return;

   datetime london = ToLondon(server);
   int      minute = MinuteOfDay(london);
   int      today  = DayKey(london);

   ulong    ticket = 0;
   bool     isSell = false;
   datetime opened = 0;
   if(FindPosition(ticket,isSell,opened))
     {
      int  from  = isSell ? g_sellMin : g_fixMin;
      int  until = isSell ? g_fixMin : g_endMin;
      bool keep  = (minute>=from && minute<until && DayKey(ToLondon(opened))==today);
      if(keep || !CloseTrade(ticket,server))
         return;
     }

   if(!DayAllowed(london))
      return;
   if(InpUseSell && today!=g_lastSell && minute>=g_sellMin && minute<g_sellMin+ENTRY_WINDOW_MIN)
      OpenTrade(false,today,server);
   else
      if(InpUseBuy && today!=g_lastBuy && minute>=g_fixMin && minute<g_fixMin+ENTRY_WINDOW_MIN
         && RecentDrop()>=InpMinDropPips-0.000001)
         OpenTrade(true,today,server);
  }

// How far the price fell in the last 15 minutes, in pips
double RecentDrop()
  {
   double latest  = iClose(_Symbol,PERIOD_M5,1);
   double earlier = iClose(_Symbol,PERIOD_M5,1+DROP_BARS);
   if(latest<=0.0 || earlier<=0.0)
      return(-1000.0);
   return((earlier-latest)/g_pip);
  }

void OpenTrade(const bool buy,const int today,const datetime server)
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick) || tick.bid<=0.0)
      return;
   if(server-tick.time>120)                     // no fresh prices: market closed or holiday
      return;
   if((tick.ask-tick.bid)/g_pip>InpMaxSpreadPips)
      return;                                   // spread too wide, look again on the next tick

   double distance = InpStopLossPips*g_pip;
   double price    = buy ? tick.ask : tick.bid;
   double stop     = NormalizeDouble(buy ? price-distance : price+distance,_Digits);
   double lots     = LotSize(buy,price,stop);
   bool   done     = (lots<=0.0);               // too small to trade: skip it today

   if(!done)
     {
      bool sent=false;
      if(buy)
         sent=g_trade.Buy(lots,_Symbol,0.0,stop,0.0,"FrankfurtFix");
      else
         sent=g_trade.Sell(lots,_Symbol,0.0,stop,0.0,"FrankfurtFix");
      uint code=g_trade.ResultRetcode();
      done=(sent && (code==TRADE_RETCODE_DONE || code==TRADE_RETCODE_DONE_PARTIAL || code==TRADE_RETCODE_PLACED));
      if(!done)
        {
         g_retryAt=server+RETRY_SECONDS;
         Print("Frankfurt Fix: order failed, ",code," ",g_trade.ResultRetcodeDescription());
        }
     }

   if(done && buy)
      g_lastBuy=today;
   if(done && !buy)
      g_lastSell=today;
  }

bool CloseTrade(const ulong ticket,const datetime server)
  {
   if(g_trade.PositionClose(ticket))
     {
      uint code=g_trade.ResultRetcode();
      if(code==TRADE_RETCODE_DONE || code==TRADE_RETCODE_DONE_PARTIAL || code==TRADE_RETCODE_PLACED)
         return(true);
     }
   g_retryAt=server+RETRY_SECONDS;
   Print("Frankfurt Fix: close failed, ",g_trade.ResultRetcode()," ",g_trade.ResultRetcodeDescription());
   return(false);
  }

//+------------------------------------------------------------------+
//| Position size                                                    |
//+------------------------------------------------------------------+
double LotSize(const bool buy,const double price,const double stop)
  {
   ENUM_ORDER_TYPE type = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double minLot = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double lots   = InpFixedLots;
   if(step<=0.0)
      return(0.0);

   if(InpRiskPercent>0.0)
     {
      double result=0.0;                        // what 1 lot loses when the stop is hit
      if(!OrderCalcProfit(type,_Symbol,1.0,price,stop,result) || result>=0.0)
        {
         Print("Frankfurt Fix: could not work out the position size.");
         return(0.0);
        }
      lots=AccountInfoDouble(ACCOUNT_BALANCE)*InpRiskPercent/100.0/MathAbs(result);
     }

   lots=MathFloor(lots/step+0.0000001)*step;
   if(lots>maxLot)
      lots=maxLot;
   if(lots<minLot)
     {
      Print("Frankfurt Fix: the account is too small for ",DoubleToString(InpRiskPercent,2),
            "% risk with this stop. Trade skipped.");
      return(0.0);
     }
   int digits=(int)MathMax(0.0,MathCeil(-MathLog10(step)-0.000001));
   lots=NormalizeDouble(lots,digits);

   double margin=0.0;
   if(OrderCalcMargin(type,_Symbol,lots,price,margin) && margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     {
      Print("Frankfurt Fix: not enough free margin for ",DoubleToString(lots,digits)," lots. Trade skipped.");
      return(0.0);
     }
   return(lots);
  }

//+------------------------------------------------------------------+
//| Positions and history                                            |
//+------------------------------------------------------------------+
bool FindPosition(ulong &ticket,bool &isSell,datetime &opened)
  {
   for(int i=PositionsTotal()-1; i>=0; i--)
     {
      ulong t=PositionGetTicket(i);             // also selects the position
      if(t==0)
         continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=InpMagic)
         continue;
      ticket=t;
      isSell=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_SELL);
      opened=(datetime)PositionGetInteger(POSITION_TIME);
      return(true);
     }
   return(false);
  }

// After a restart, remember today's trades so that none is opened twice
void RestoreTradeDays()
  {
   g_lastSell=0;
   g_lastBuy=0;
   if(!HistorySelect(TimeCurrent()-3*86400,TimeCurrent()+86400))
      return;
   for(int i=HistoryDealsTotal()-1; i>=0; i--)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0)
         continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagic)
         continue;
      if(HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_IN)
         continue;
      int day=DayKey(ToLondon((datetime)HistoryDealGetInteger(deal,DEAL_TIME)));
      if(HistoryDealGetInteger(deal,DEAL_TYPE)==DEAL_TYPE_SELL)
         g_lastSell=(int)MathMax(g_lastSell,day);
      else
         g_lastBuy=(int)MathMax(g_lastBuy,day);
     }
  }

//+------------------------------------------------------------------+
//| Clock: broker time -> GMT -> London time                         |
//+------------------------------------------------------------------+
int BrokerOffset(const datetime server)
  {
   if(InpAutoClock && !MQLInfoInteger(MQL_TESTER))
      return((int)MathRound((double)(TimeTradeServer()-TimeGMT())/1800.0)*1800);

   datetime gmt    = server-InpWinterOffset*3600;
   bool     summer = (InpDstRule==DST_US && IsUsSummer(gmt)) || (InpDstRule==DST_EU && IsEuSummer(gmt));
   return(InpWinterOffset*3600+(summer ? 3600 : 0));
  }

datetime ToLondon(const datetime server)
  {
   datetime gmt=server-BrokerOffset(server);
   return(gmt+(IsEuSummer(gmt) ? 3600 : 0));
  }

// The nth Sunday of a month at a given GMT hour (nth = 0 means the last Sunday of a 31-day month)
datetime SundayOf(const int year,const int month,const int nth,const int hour)
  {
   MqlDateTime d;
   ZeroMemory(d);
   d.year=year;
   d.mon=month;
   d.day=1;
   datetime first=StructToTime(d);
   MqlDateTime f;
   TimeToStruct(first,f);
   int day=1+(7-f.day_of_week)%7;               // first Sunday
   if(nth>0)
      day+=7*(nth-1);
   else
      while(day+7<=31)
         day+=7;
   return(first+(day-1)*86400+hour*3600);
  }

bool IsEuSummer(const datetime gmt)
  {
   MqlDateTime d;
   TimeToStruct(gmt,d);
   return(gmt>=SundayOf(d.year,3,0,1) && gmt<SundayOf(d.year,10,0,1));
  }

bool IsUsSummer(const datetime gmt)
  {
   MqlDateTime d;
   TimeToStruct(gmt,d);
   return(gmt>=SundayOf(d.year,3,2,7) && gmt<SundayOf(d.year,11,1,6));
  }

int DayKey(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t,d);
   return(d.year*10000+d.mon*100+d.day);
  }

int MinuteOfDay(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t,d);
   return(d.hour*60+d.min);
  }

bool DayAllowed(const datetime london)
  {
   MqlDateTime d;
   TimeToStruct(london,d);
   switch(d.day_of_week)
     {
      case 1:
         return(InpMonday);
      case 2:
         return(InpTuesday);
      case 3:
         return(InpWednesday);
      case 4:
         return(InpThursday);
      case 5:
         return(InpFriday);
     }
   return(false);
  }

void ShowStatus()
  {
   datetime server=TimeTradeServer();
   ulong    ticket=0;
   bool     isSell=false;
   datetime opened=0;
   string   state="no position";
   if(FindPosition(ticket,isSell,opened))
      state=isSell ? "trade 1 (sell) is open" : "trade 2 (buy) is open";
   Comment("Frankfurt Fix: ",state,
           "\nLondon time ",TimeToString(ToLondon(server),TIME_DATE|TIME_SECONDS),"  (please check this is right)",
           "\nSell ",StringFormat("%02d:%02d",InpSellHour,InpSellMinute),
           ", fixing ",StringFormat("%02d:%02d",InpFixHour,InpFixMinute),
           ", last close ",StringFormat("%02d:%02d",InpEndHour,InpEndMinute)," London");
  }
//+------------------------------------------------------------------+
