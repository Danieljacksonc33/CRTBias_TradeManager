//+------------------------------------------------------------------+
//| CRT_TrueOpens.mqh — Quarterly TOs (sparse / latest-only default) |
//| Show All OFF = one TMO + one TWO + one TDO (no multi-day flood). |
//| TMO 2nd Monday 00:00 | TWO Mon 18:00 | TDO 00:00                 |
//+------------------------------------------------------------------+
#ifndef CRT_TRUE_OPENS_MQH
#define CRT_TRUE_OPENS_MQH

#define CRT_QTO_PREFIX "CRT_QTO_"

datetime CRT_QtoGmtFromParts(const int year, const int mon, const int day,
                             const int hour, const int minute)
{
   MqlDateTime d;
   ZeroMemory(d);
   d.year = year;
   d.mon  = mon;
   d.day  = day;
   d.hour = hour;
   d.min  = minute;
   d.sec  = 0;
   return(StructToTime(d) + (TimeCurrent() - TimeGMT()));
}

int CRT_QtoTzSeconds()
{
   return(InpQtoUtcOffsetHours * 3600);
}

datetime CRT_QtoWallToBroker(const int year, const int mon, const int day,
                             const int hour, const int minute)
{
   const datetime gmt = CRT_QtoGmtFromParts(year, mon, day, hour, minute) - CRT_QtoTzSeconds();
   return(gmt + (TimeCurrent() - TimeGMT()));
}

void CRT_QtoGmtToWall(const datetime gmt, MqlDateTime &wall)
{
   TimeToStruct(gmt + CRT_QtoTzSeconds(), wall);
}

datetime CRT_QtoBrokerToGmt(const datetime broker)
{
   return(broker - (TimeCurrent() - TimeGMT()));
}

bool CRT_QtoOpenAt(const datetime brokerTime, double &outPrice, datetime &outBarTime)
{
   outPrice = 0.0;
   outBarTime = 0;
   if(brokerTime <= 0)
      return(false);

   const ENUM_TIMEFRAMES tfs[] = {
      (ENUM_TIMEFRAMES)Period(),
      PERIOD_M15, PERIOD_M5, PERIOD_M1, PERIOD_H1, PERIOD_H4
   };
   for(int i = 0; i < ArraySize(tfs); i++)
   {
      const ENUM_TIMEFRAMES tf = tfs[i];
      if(iBars(_Symbol, tf) < 3)
         continue;
      const int sh = iBarShift(_Symbol, tf, brokerTime, false);
      if(sh < 0)
         continue;
      outBarTime = iTime(_Symbol, tf, sh);
      outPrice = iOpen(_Symbol, tf, sh);
      if(outBarTime > 0 && outPrice > 0.0)
         return(true);
   }
   return(false);
}

void CRT_QtoDeleteAll()
{
   const int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i, -1, -1);
      if(name != "" && StringFind(name, CRT_QTO_PREFIX) == 0)
         ObjectDelete(0, name);
   }
}

void CRT_QtoEnsureStub(const string tag, const datetime t0, const double price,
                       const datetime t1, const color clr, const int width,
                       const string label, const bool showLabel)
{
   const string line = CRT_QTO_PREFIX + tag;
   const string txt  = CRT_QTO_PREFIX + tag + "_L";

   if(ObjectFind(0, line) < 0)
   {
      ObjectCreate(0, line, OBJ_TREND, 0, t0, price, t1, price);
      ObjectSetInteger(0, line, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, line, OBJPROP_BACK, true);
      ObjectSetInteger(0, line, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, line, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, line, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, line, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, line, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, line, OBJPROP_RAY_RIGHT, false);
   ObjectMove(0, line, 0, t0, price);
   ObjectMove(0, line, 1, t1, price);

   if(!showLabel)
   {
      ObjectDelete(0, txt);
      return;
   }
   if(ObjectFind(0, txt) < 0)
   {
      ObjectCreate(0, txt, OBJ_TEXT, 0, t1, price);
      ObjectSetInteger(0, txt, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, txt, OBJPROP_HIDDEN, true);
   }
   // Label at the right tip of the stub so it does not sit on the open candles.
   ObjectSetInteger(0, txt, OBJPROP_ANCHOR, ANCHOR_LEFT);
   ObjectSetString(0, txt, OBJPROP_TEXT, " " + label);
   ObjectSetInteger(0, txt, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, txt, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, txt, OBJPROP_FONT, "Consolas");
   ObjectMove(0, txt, 0, t1, price);
}

bool CRT_QtoDrawStub(const string tag, const datetime brokerOpen, const color clr,
                     const int width, const string label, const int lenBars,
                     const bool showLabel)
{
   double px = 0.0;
   datetime barT = 0;
   if(!CRT_QtoOpenAt(brokerOpen, px, barT))
      return(false);

   const ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   const int sec = PeriodSeconds(tf);
   if(sec <= 0)
      return(false);

   const datetime t0 = (barT > 0 ? barT : brokerOpen);
   const datetime t1 = t0 + (datetime)(sec * MathMax(1, lenBars));
   CRT_QtoEnsureStub(tag, t0, px, t1, clr, width, label, showLabel);
   return(true);
}

datetime CRT_QtoNthWeekdayWallBroker(const int year, const int mon, const int n,
                                     const int weekday,
                                     const int hour, const int minute)
{
   datetime cursor = CRT_QtoWallToBroker(year, mon, 1, hour, minute);
   MqlDateTime w;
   CRT_QtoGmtToWall(CRT_QtoBrokerToGmt(cursor), w);
   int guard = 0;
   while(w.day_of_week != weekday && guard < 8)
   {
      cursor += 86400;
      CRT_QtoGmtToWall(CRT_QtoBrokerToGmt(cursor), w);
      guard++;
   }
   if(n > 1)
      cursor += (datetime)(7 * (n - 1) * 86400);
   CRT_QtoGmtToWall(CRT_QtoBrokerToGmt(cursor), w);
   return(CRT_QtoWallToBroker(w.year, w.mon, w.day, hour, minute));
}

datetime CRT_QtoTYO(const int year)
{
   return(CRT_QtoNthWeekdayWallBroker(year, 4, 1, 1, 0, 0));
}

datetime CRT_QtoTMO(const int year, const int mon)
{
   return(CRT_QtoNthWeekdayWallBroker(year, mon, 2, 1, 0, 0));
}

datetime CRT_QtoTWO(const int year, const int mon, const int dayMon)
{
   return(CRT_QtoWallToBroker(year, mon, dayMon, 18, 0));
}

datetime CRT_QtoTDO(const int year, const int mon, const int day)
{
   return(CRT_QtoWallToBroker(year, mon, day, 0, 0));
}

datetime CRT_QtoSession(const int year, const int mon, const int day,
                        const int hour, const int minute)
{
   return(CRT_QtoWallToBroker(year, mon, day, hour, minute));
}

void CRT_QtoAddUnique(datetime &arr[], const datetime t)
{
   if(t <= 0)
      return;
   const int n = ArraySize(arr);
   for(int i = 0; i < n; i++)
      if(arr[i] == t)
         return;
   ArrayResize(arr, n + 1);
   arr[n] = t;
}

void CRT_QtoCollectHistory(datetime &yearly[], datetime &monthly[], datetime &weekly[],
                           datetime &daily[], datetime &london[], datetime &nyam[],
                           datetime &nypm[])
{
   ArrayResize(yearly, 0);
   ArrayResize(monthly, 0);
   ArrayResize(weekly, 0);
   ArrayResize(daily, 0);
   ArrayResize(london, 0);
   ArrayResize(nyam, 0);
   ArrayResize(nypm, 0);

   const datetime gmtNow = TimeGMT();
   MqlDateTime nowW;
   CRT_QtoGmtToWall(gmtNow, nowW);

   const int lookDays = MathMax(7, InpQtoLookbackDays);
   const datetime gmtFrom = gmtNow - (datetime)lookDays * 86400;
   MqlDateTime fromW;
   CRT_QtoGmtToWall(gmtFrom, fromW);

   for(int y = fromW.year; y <= nowW.year; y++)
      CRT_QtoAddUnique(yearly, CRT_QtoTYO(y));

   int y = fromW.year;
   int m = fromW.mon;
   while(y < nowW.year || (y == nowW.year && m <= nowW.mon))
   {
      CRT_QtoAddUnique(monthly, CRT_QtoTMO(y, m));
      m++;
      if(m > 12)
      {
         m = 1;
         y++;
      }
   }

   datetime dayGmt = CRT_QtoGmtFromParts(fromW.year, fromW.mon, fromW.day, 12, 0);
   const datetime endGmt = CRT_QtoGmtFromParts(nowW.year, nowW.mon, nowW.day, 12, 0) + 86400;
   while(dayGmt <= endGmt)
   {
      MqlDateTime dw;
      CRT_QtoGmtToWall(dayGmt, dw);

      CRT_QtoAddUnique(daily, CRT_QtoTDO(dw.year, dw.mon, dw.day));
      CRT_QtoAddUnique(london, CRT_QtoSession(dw.year, dw.mon, dw.day, 1, 30));
      CRT_QtoAddUnique(nyam, CRT_QtoSession(dw.year, dw.mon, dw.day, 7, 30));
      CRT_QtoAddUnique(nypm, CRT_QtoSession(dw.year, dw.mon, dw.day, 13, 30));

      if(dw.day_of_week == 1)
         CRT_QtoAddUnique(weekly, CRT_QtoTWO(dw.year, dw.mon, dw.day));

      dayGmt += 86400;
   }
}

void CRT_QtoSortDesc(datetime &times[])
{
   const int n = ArraySize(times);
   for(int i = 0; i < n; i++)
   {
      for(int j = i + 1; j < n; j++)
      {
         if(times[j] > times[i])
         {
            const datetime tmp = times[i];
            times[i] = times[j];
            times[j] = tmp;
         }
      }
   }
}

void CRT_QtoDrawSeries(const string kind, datetime &times[], const color clr,
                       const string label, const bool enabled, const bool onlyLatest,
                       const int maxStubs)
{
   if(!enabled)
      return;
   const int n = ArraySize(times);
   if(n <= 0)
      return;

   const int width = MathMax(1, InpQtoWidth);
   const int lenBars = MathMax(1, InpQtoLineBars);
   const datetime gmtNow = TimeGMT();
   const int cap = MathMax(1, maxStubs);

   CRT_QtoSortDesc(times);

   if(onlyLatest)
   {
      for(int i = 0; i < n; i++)
      {
         const datetime g = CRT_QtoBrokerToGmt(times[i]);
         if(g > gmtNow + 3600)
            continue;
         if(CRT_QtoDrawStub(kind + "_0", times[i], clr, width, label, lenBars, InpQtoShowLabels))
            return;
      }
      return;
   }

   int drawn = 0;
   for(int i = 0; i < n; i++)
   {
      const datetime g = CRT_QtoBrokerToGmt(times[i]);
      if(g > gmtNow + 3600)
         continue;
      if(!CRT_QtoDrawStub(kind + "_" + IntegerToString(drawn), times[i], clr, width,
                          label, lenBars, InpQtoShowLabels))
         continue;
      drawn++;
      if(drawn >= cap)
         break;
   }
}

void CRT_QtoUpdate(const bool force = false)
{
   static datetime s_lastBar = 0;
   static bool     s_wasOn   = false;

   if(!InpQtoEnable)
   {
      if(s_wasOn)
         CRT_QtoDeleteAll();
      s_wasOn = false;
      s_lastBar = 0;
      return;
   }
   s_wasOn = true;

   const datetime bar = iTime(_Symbol, (ENUM_TIMEFRAMES)Period(), 0);
   if(!force && bar != 0 && bar == s_lastBar)
      return;
   s_lastBar = bar;

   CRT_QtoDeleteAll();

   datetime yearly[], monthly[], weekly[], daily[], london[], nyam[], nypm[];
   CRT_QtoCollectHistory(yearly, monthly, weekly, daily, london, nyam, nypm);

   // Individual toggles only — Show All does NOT force every type.
   // Show All OFF = latest only (removes multi-day TDO flood). Checked = history.
   const bool onlyLatest = !InpQtoShowAll;

   CRT_QtoDrawSeries("TYO",  yearly,  InpQtoClrYear,   "TYO",  InpQtoShowYear,   onlyLatest, 4);
   CRT_QtoDrawSeries("TMO",  monthly, InpQtoClrMonth,  "TMO",  InpQtoShowMonth,  onlyLatest, 6);
   CRT_QtoDrawSeries("TWO",  weekly,  InpQtoClrWeek,   "TWO",  InpQtoShowWeek,   onlyLatest, 8);
   CRT_QtoDrawSeries("TDO",  daily,   InpQtoClrDay,    "TDO",  InpQtoShowDay,    onlyLatest, MathMax(5, InpQtoMaxDaily));
   CRT_QtoDrawSeries("LTO",  london,  InpQtoClrLondon, "LTO",  InpQtoShowLondon, onlyLatest, 8);
   CRT_QtoDrawSeries("AMTO", nyam,    InpQtoClrNyAm,   "AMTO", InpQtoShowNyAm,   onlyLatest, 8);
   CRT_QtoDrawSeries("PMTO", nypm,    InpQtoClrNyPm,   "PMTO", InpQtoShowNyPm,   onlyLatest, 8);
}

#endif
