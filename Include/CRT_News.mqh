//+------------------------------------------------------------------+
//| CRT_News.mqh — MT5 Economic Calendar (red-folder / HIGH)         |
//| - No new takes ±InpCRTNewsMinutes around HIGH news for the pair  |
//| - Open CRT legs: SL→BE when inside the pre-news window           |
//| - Alert ~InpCRTNewsMinutes before:                               |
//|   "GBPAUD — AUD CPI @ 3:30am CST. no trade B/A news"             |
//+------------------------------------------------------------------+
#ifndef CRT_NEWS_MQH
#define CRT_NEWS_MQH

#ifndef CRT_TRADE_MAGIC
#define CRT_TRADE_MAGIC 880011
#endif

input group "=== CRT News (Economic Calendar) ==="
input bool InpCRTNewsEnable      = true;  // Master switch
input int  InpCRTNewsMinutes     = 30;    // Block ± minutes around HIGH (red-folder) news
input bool InpCRTNewsBeBefore    = true;  // Move open CRT SL→BE in pre-news window
input bool InpCRTNewsAlert       = true;  // Alert ONLY for red-folder (HIGH) news

#define CRT_NEWS_ALERT_GV "CRT_NEWS_EVT_"

datetime g_crtNewsLastPoll = 0;

string CRT_NewsStripSymbol(const string symbol)
{
   string s = symbol;
   StringToUpper(s);
   // Common broker suffixes
   string suf[] = {"M", ".PRO", ".RAW", ".E", ".A", ".B", ".", "#", "_i", "MICRO"};
   for(int i = 0; i < ArraySize(suf); i++)
   {
      const int n = StringLen(suf[i]);
      if(n > 0 && StringLen(s) > n && StringFind(s, suf[i], StringLen(s) - n) == StringLen(s) - n)
      {
         s = StringSubstr(s, 0, StringLen(s) - n);
         break;
      }
   }
   // trailing single m already handled by "M"; Exness EURUSDm → strip last m if 7+ chars
   if(StringLen(s) >= 7)
   {
      const ushort last = StringGetCharacter(s, StringLen(s) - 1);
      if(last == 'M' || last == 'm')
         s = StringSubstr(s, 0, StringLen(s) - 1);
   }
   return(s);
}

bool CRT_NewsPairCurrencies(const string symbol, string &base, string &quote)
{
   base = "";
   quote = "";
   string s = CRT_NewsStripSymbol(symbol);
   if(StringLen(s) < 6)
      return(false);

   if(StringFind(s, "XAU") == 0)
   {
      base = "XAU";
      quote = StringSubstr(s, 3, 3);
      return(quote != "");
   }
   if(StringFind(s, "XAG") == 0)
   {
      base = "XAG";
      quote = StringSubstr(s, 3, 3);
      return(quote != "");
   }
   // Standard FX: EURUSD / GBPAUD
   base = StringSubstr(s, 0, 3);
   quote = StringSubstr(s, 3, 3);
   return(StringLen(base) == 3 && StringLen(quote) == 3);
}

string CRT_NewsPairLabel(const string symbol)
{
   string b, q;
   if(!CRT_NewsPairCurrencies(symbol, b, q))
      return(symbol);
   return(b + q);
}

bool CRT_NewsIsHigh(const ulong eventId)
{
   if(eventId == 0)
      return(false);
   MqlCalendarEvent ev;
   if(!CalendarEventById(eventId, ev))
      return(false);
   return(ev.importance == CALENDAR_IMPORTANCE_HIGH);
}

string CRT_NewsEventName(const ulong eventId)
{
   MqlCalendarEvent ev;
   if(!CalendarEventById(eventId, ev))
      return("News");
   if(ev.name != "")
      return(ev.name);
   return("News");
}

// America/Chicago wall clock for alert text (CST/CDT).
datetime CRT_NewsCalTime(const int year, const int mon, const int day, const int hour)
{
   MqlDateTime d;
   d.year = year;
   d.mon = mon;
   d.day = day;
   d.hour = hour;
   d.min = 0;
   d.sec = 0;
   return(StructToTime(d));
}

int CRT_NewsNthSunday(const int year, const int mon, const int n)
{
   MqlDateTime first;
   TimeToStruct(CRT_NewsCalTime(year, mon, 1, 0), first);
   int day = 1 + ((7 - first.day_of_week) % 7);
   day += 7 * (n - 1);
   return(day);
}

bool CRT_NewsCentralIsDaylight(const datetime utc)
{
   MqlDateTime g;
   TimeToStruct(utc, g);
   const datetime startUtc = CRT_NewsCalTime(g.year, 3, CRT_NewsNthSunday(g.year, 3, 2), 8);
   const datetime endUtc = CRT_NewsCalTime(g.year, 11, CRT_NewsNthSunday(g.year, 11, 1), 7);
   return(utc >= startUtc && utc < endUtc);
}

string CRT_NewsFormatCentralTime(const datetime serverTime)
{
   // Calendar values use trade-server time → UTC → America/Chicago.
   const datetime utc = serverTime - (TimeCurrent() - TimeGMT());
   const bool dst = CRT_NewsCentralIsDaylight(utc);
   const int off = dst ? -5 * 3600 : -6 * 3600;
   MqlDateTime c;
   TimeToStruct(utc + off, c);
   int h12 = c.hour % 12;
   if(h12 == 0)
      h12 = 12;
   const string ampm = (c.hour < 12) ? "am" : "pm";
   return(StringFormat("%d:%02d%s %s", h12, c.min, ampm, (dst ? "CDT" : "CST")));
}

// Next HIGH event for currency in [from,to]. Returns event time (UTC) or 0.
datetime CRT_NewsNextHighForCcy(const string currency, const datetime fromT,
                                const datetime toT, ulong &eventIdOut, string &nameOut)
{
   eventIdOut = 0;
   nameOut = "";
   if(currency == "" || toT <= fromT)
      return(0);

   MqlCalendarValue vals[];
   // Calendar APIs use trade-server time; datetime_to is exclusive (from <= t < to).
   const datetime toExcl = toT + 1;
   const int n = CalendarValueHistory(vals, fromT, toExcl, NULL, currency);
   if(n <= 0)
      return(0);

   datetime best = 0;
   for(int i = 0; i < n; i++)
   {
      if(!CRT_NewsIsHigh(vals[i].event_id))
         continue;
      const datetime t = vals[i].time;
      if(t < fromT || t > toT)
         continue;
      if(best == 0 || t < best)
      {
         best = t;
         eventIdOut = vals[i].event_id;
         nameOut = CRT_NewsEventName(vals[i].event_id);
      }
   }
   return(best);
}

// Any HIGH event for pair currencies with |eventTime - now| within windowSec
// (covers before and after).
bool CRT_NewsInWindow(const string symbol, const int windowMin,
                      datetime &eventTimeOut, string &eventNameOut, ulong &eventIdOut)
{
   eventTimeOut = 0;
   eventNameOut = "";
   eventIdOut = 0;
   if(!InpCRTNewsEnable || windowMin <= 0)
      return(false);

   string base, quote;
   if(!CRT_NewsPairCurrencies(symbol, base, quote))
      return(false);

   // Calendar event times = trade server time (not GMT / not local).
   const datetime now = TimeTradeServer();
   const int winSec = windowMin * 60;
   const datetime fromT = now - (datetime)winSec;
   const datetime toT = now + (datetime)winSec;

   ulong idB = 0;
   ulong idQ = 0;
   string nameB = "";
   string nameQ = "";
   const datetime tB = CRT_NewsNextHighForCcy(base, fromT, toT, idB, nameB);
   const datetime tQ = CRT_NewsNextHighForCcy(quote, fromT, toT, idQ, nameQ);

   datetime pick = 0;
   ulong pickId = 0;
   string pickName = "";
   // Prefer the event closest to now
   if(tB > 0)
   {
      pick = tB;
      pickId = idB;
      pickName = nameB;
   }
   if(tQ > 0 && (pick == 0 || MathAbs((long)(tQ - now)) < MathAbs((long)(pick - now))))
   {
      pick = tQ;
      pickId = idQ;
      pickName = nameQ;
   }
   if(pick <= 0)
      return(false);

   if(MathAbs((long)(pick - now)) > winSec)
      return(false);

   eventTimeOut = pick;
   eventNameOut = pickName;
   eventIdOut = pickId;
   return(true);
}

// Upcoming HIGH within the next windowMin (pre-news only).
bool CRT_NewsUpcoming(const string symbol, const int windowMin,
                      datetime &eventTimeOut, string &eventNameOut, ulong &eventIdOut)
{
   eventTimeOut = 0;
   eventNameOut = "";
   eventIdOut = 0;
   if(!InpCRTNewsEnable || windowMin <= 0)
      return(false);

   string base, quote;
   if(!CRT_NewsPairCurrencies(symbol, base, quote))
      return(false);

   const datetime now = TimeTradeServer();
   const datetime toT = now + (datetime)(windowMin * 60);

   ulong idB = 0;
   ulong idQ = 0;
   string nameB = "";
   string nameQ = "";
   const datetime tB = CRT_NewsNextHighForCcy(base, now, toT, idB, nameB);
   const datetime tQ = CRT_NewsNextHighForCcy(quote, now, toT, idQ, nameQ);

   datetime pick = 0;
   ulong pickId = 0;
   string pickName = "";
   if(tB > 0)
   {
      pick = tB;
      pickId = idB;
      pickName = nameB;
   }
   if(tQ > 0 && (pick == 0 || tQ < pick))
   {
      pick = tQ;
      pickId = idQ;
      pickName = nameQ;
   }
   if(pick <= now)
      return(false);

   eventTimeOut = pick;
   eventNameOut = pickName;
   eventIdOut = pickId;
   return(true);
}

bool CRT_NewsBlocksTake(const string symbol)
{
   if(!InpCRTNewsEnable)
      return(false);
   datetime t = 0;
   string name = "";
   ulong id = 0;
   return(CRT_NewsInWindow(symbol, InpCRTNewsMinutes, t, name, id));
}

void CRT_NewsBePosition(const ulong ticket)
{
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return;
   if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
      return;

   const string symbol = PositionGetString(POSITION_SYMBOL);
   const double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   const double sl = PositionGetDouble(POSITION_SL);
   const double tp = PositionGetDouble(POSITION_TP);
   const long type = PositionGetInteger(POSITION_TYPE);
   if(entry <= 0.0)
      return;

   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   const int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(point <= 0.0)
      return;

   // Already at BE or better — skip.
   if(type == POSITION_TYPE_BUY)
   {
      if(sl >= entry - point * 0.5)
         return;
   }
   else
   {
      if(sl > 0.0 && sl <= entry + point * 0.5)
         return;
   }

   const double be = NormalizeDouble(entry, digits);
   g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
   g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
   g_cf_trade.SetTypeFillingBySymbol(symbol);
   if(!g_cf_trade.PositionModify(ticket, be, tp))
      Print("CRT News BE — modify failed #", IntegerToString((long)ticket),
            " ", symbol, " ret=", g_cf_trade.ResultRetcode());
   else
      Print("CRT News BE — #", IntegerToString((long)ticket), " ", symbol,
            " SL→entry before red news");
}

void CRT_NewsManageOpenBe()
{
   if(!InpCRTNewsEnable || !InpCRTNewsBeBefore)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t))
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
         continue;

      const string symbol = PositionGetString(POSITION_SYMBOL);
      datetime et = 0;
      string en = "";
      ulong eid = 0;
      // Only pre-news window (upcoming) — move to BE before the release.
      if(!CRT_NewsUpcoming(symbol, InpCRTNewsMinutes, et, en, eid))
         continue;
      CRT_NewsBePosition(t);
   }
}

void CRT_NewsFireAlert(const string pair, const string currency,
                       const string eventName, const datetime eventTime,
                       const ulong eventId)
{
   if(!InpCRTNewsAlert || eventId == 0 || eventTime <= 0)
      return;
   // Hard gate: alerts only for red-folder (HIGH). Never yellow/orange/low.
   if(!CRT_NewsIsHigh(eventId))
      return;

   const string key = CRT_NEWS_ALERT_GV + IntegerToString((long)eventId);
   if(StringLen(key) <= 63 && GlobalVariableCheck(key))
      return; // once per event

   const string when = CRT_NewsFormatCentralTime(eventTime);
   const string ccy = (currency != "" ? currency : "?");
   const string name = (eventName != "" ? eventName : "News");
   // e.g. "EURUSD — USD FOMC Statement @ 3:30am CST. no trade B/A news"
   const string msg = StringFormat(
      "%s — %s %s @ %s. no trade B/A news",
      pair, ccy, name, when);

   // Prefer shared CRT alert channels (VPS-aware).
   // Mark fingerprint only after host allows fire (avoid eating the alert on PC
   // when VPS-only mode is on).
   if(!CRT_AlertHostAllowed())
      return;
   if(StringLen(key) <= 63)
   {
      GlobalVariableSet(key, (double)TimeCurrent());
      GlobalVariableTemp(key);
   }
   CRT_AlertFire(msg);
}

void CRT_NewsScanAlertsForSymbol(const string symbol)
{
   if(!InpCRTNewsEnable || !InpCRTNewsAlert || symbol == "")
      return;

   string base, quote;
   if(!CRT_NewsPairCurrencies(symbol, base, quote))
      return;

   const datetime now = TimeTradeServer();
   // Alert when event is within lead window (default 30m), once.
   const int lead = MathMax(1, InpCRTNewsMinutes);
   const datetime toT = now + (datetime)(lead * 60 + 90); // small grace

   ulong idB = 0;
   ulong idQ = 0;
   string nameB = "";
   string nameQ = "";
   const datetime tB = CRT_NewsNextHighForCcy(base, now, toT, idB, nameB);
   const datetime tQ = CRT_NewsNextHighForCcy(quote, now, toT, idQ, nameQ);

   const string pair = CRT_NewsPairLabel(symbol);

   if(tB > now && idB != 0 && CRT_NewsIsHigh(idB))
   {
      const int mins = (int)MathRound((double)(tB - now) / 60.0);
      if(mins <= lead)
         CRT_NewsFireAlert(pair, base, nameB, tB, idB);
   }
   if(tQ > now && idQ != 0 && CRT_NewsIsHigh(idQ))
   {
      const int mins = (int)MathRound((double)(tQ - now) / 60.0);
      if(mins <= lead)
         CRT_NewsFireAlert(pair, quote, nameQ, tQ, idQ);
   }
}

void CRT_NewsScanAlertsWatch(const string &watch[])
{
   if(!InpCRTNewsEnable || !InpCRTNewsAlert)
      return;

   CRT_NewsScanAlertsForSymbol(_Symbol);
   const int n = ArraySize(watch);
   for(int i = 0; i < n; i++)
   {
      if(watch[i] == "" || watch[i] == _Symbol)
         continue;
      CRT_NewsScanAlertsForSymbol(watch[i]);
   }
}

void CRT_NewsInit()
{
   g_crtNewsLastPoll = 0;
   if(InpCRTNewsEnable)
      Print("CRT News — red-folder (HIGH) only | ±", InpCRTNewsMinutes,
            "m no-take | BE before news=", (InpCRTNewsBeBefore ? "ON" : "OFF"),
            " | alert=", (InpCRTNewsAlert ? "ON red-folder only" : "OFF"));
}

void CRT_NewsDeinit()
{
}

// Call from timer/tick. watch[] = Engine.Watch (may be empty).
void CRT_NewsOnTimer(const string &watch[])
{
   if(!InpCRTNewsEnable)
      return;

   const datetime now = TimeCurrent();
   if(g_crtNewsLastPoll > 0 && (now - g_crtNewsLastPoll) < 15)
      return; // light throttle
   g_crtNewsLastPoll = now;

   CRT_NewsManageOpenBe();
   CRT_NewsScanAlertsWatch(watch);
}

#endif
//+------------------------------------------------------------------+
