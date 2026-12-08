//+------------------------------------------------------------------+
//| CRT_ModelOne.mqh — Model One entry                               |
//| Three sessions (same pattern, separate methods):                 |
//|   1) LondonSession      — 2 AM / 3 AM (London)                   |
//|   2) LondonBreakSession — London break                           |
//|   3) NewYorkSession     — New York                               |
//| Starting with LondonSession: gold circle @ 12:45 AM CST M15.     |
//+------------------------------------------------------------------+
#ifndef CRT_MODEL_ONE_MQH
#define CRT_MODEL_ONE_MQH

#define CRT_M1_LON_BOX   "CRT_M1_LON_BOX"
#define CRT_M1_LON_LBL   "CRT_M1_LON_LBL"
#define CRT_M1_LON_HIGH1 "CRT_M1_LON_HIGH1"
#define CRT_M1_LON_HIL1  "CRT_M1_LON_HIL1"
#define CRT_M1_LON_HIGH2 "CRT_M1_LON_HIGH2"
#define CRT_M1_LON_HIL2  "CRT_M1_LON_HIL2"
#define CRT_M1_LON_HIGH3 "CRT_M1_LON_HIGH3"
#define CRT_M1_LON_HIL3  "CRT_M1_LON_HIL3"

class CCRTModelOne
{
private:
   string   m_symbol;

   // London session mark state (gold candle)
   datetime m_lonBarT;
   double   m_lonBarHigh;
   double   m_lonBarLow;

   // H4 1 = closed before gold M15; 2/3 = older closed, more extreme than prior mark
   datetime m_lonH4_1T;
   double   m_lonH4_1High;
   datetime m_lonH4_2T;
   double   m_lonH4_2High;
   datetime m_lonH4_3T;
   double   m_lonH4_3High;

   int CentralOff(const datetime utc) const
   {
      return(CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600);
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + (TimeCurrent() - TimeGMT()));
   }

   datetime LatestMidnightUtc() const
   {
      const datetime utcNow = TimeGMT();
      int off = CentralOff(utcNow);
      MqlDateTime w;
      TimeToStruct(utcNow + off, w);
      datetime utcMid = utcNow - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      const int offMid = CentralOff(utcMid);
      if(offMid != off)
      {
         TimeToStruct(utcNow + offMid, w);
         utcMid = utcNow - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);
      }

      TimeToStruct(utcMid + CentralOff(utcMid), w);
      if(w.hour != 0 || w.min != 0 || w.sec != 0)
         utcMid -= (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      return(utcMid);
   }

   // Today's Central 12:45 AM as UTC (London formative mark). Before that → yesterday.
   datetime LondonTarget1245Utc() const
   {
      datetime utcMid = LatestMidnightUtc();
      datetime utc1245 = utcMid + 45 * 60;

      MqlDateTime c;
      TimeToStruct(utc1245 + CentralOff(utc1245), c);
      if(c.hour != 0 || c.min != 45)
         utc1245 = utcMid + 45 * 60;

      if(TimeGMT() < utc1245)
      {
         utcMid -= 86400;
         TimeToStruct(utcMid + CentralOff(utcMid), c);
         if(c.hour != 0 || c.min != 0 || c.sec != 0)
            utcMid -= (datetime)(c.hour * 3600 + c.min * 60 + c.sec);
         utc1245 = utcMid + 45 * 60;
      }
      return(utc1245);
   }

   int LondonFind1245Shift() const
   {
      if(m_symbol == "" || !SymbolSelect(m_symbol, true))
         return(-1);

      const datetime utcTarget = LondonTarget1245Utc();
      const datetime brokerT = UtcToBroker(utcTarget);

      double dummy[];
      CopyClose(m_symbol, PERIOD_M15, 0, 160, dummy);

      MqlDateTime want;
      TimeToStruct(utcTarget + CentralOff(utcTarget), want);

      int sh = iBarShift(m_symbol, PERIOD_M15, brokerT, false);
      if(sh >= 0)
      {
         const datetime tBar = iTime(m_symbol, PERIOD_M15, sh);
         if(tBar > 0)
         {
            const datetime utcBar = CRT_BrokerToUtc(tBar);
            MqlDateTime c;
            TimeToStruct(utcBar + CentralOff(utcBar), c);
            if(c.year == want.year && c.mon == want.mon && c.day == want.day &&
               c.hour == 0 && c.min == 45)
               return(sh);
         }
      }

      const int bars = iBars(m_symbol, PERIOD_M15);
      const int lim = MathMin(bars - 1, 160);
      for(int i = 0; i <= lim; i++)
      {
         const datetime t = iTime(m_symbol, PERIOD_M15, i);
         if(t <= 0)
            continue;
         const datetime utc = CRT_BrokerToUtc(t);
         MqlDateTime c;
         TimeToStruct(utc + CentralOff(utc), c);
         if(c.year == want.year && c.mon == want.mon && c.day == want.day &&
            c.hour == 0 && c.min == 45)
            return(i);
      }
      return(-1);
   }

   void LondonClearCircle() const
   {
      ObjectDelete(0, CRT_M1_LON_BOX);
      ObjectDelete(0, CRT_M1_LON_LBL);
      ObjectDelete(0, CRT_M1_LON_HIGH1);
      ObjectDelete(0, CRT_M1_LON_HIL1);
      ObjectDelete(0, CRT_M1_LON_HIGH2);
      ObjectDelete(0, CRT_M1_LON_HIL2);
      ObjectDelete(0, CRT_M1_LON_HIGH3);
      ObjectDelete(0, CRT_M1_LON_HIL3);
      // Prior names
      ObjectDelete(0, "CRT_M1_LON_HIGH");
      ObjectDelete(0, "CRT_M1_LON_HIL");
      ObjectDelete(0, "CRT_M1_1245_BOX");
      ObjectDelete(0, "CRT_M1_1245_LBL");
      ObjectDelete(0, "CRT_M15_1245_BOX");
      ObjectDelete(0, "CRT_M15_1245_LBL");
   }

   // Last H4 that already closed BEFORE the boxed 12:45 CST M15 opened.
   // Not the printing H4, not any H4 that closed after that M15.
   int LondonFindH4ClosedBeforeGold(const datetime goldM15Open) const
   {
      if(goldM15Open <= 0 || m_symbol == "")
         return(-1);

      SymbolSelect(m_symbol, true);
      double dummy[];
      CopyClose(m_symbol, PERIOD_H4, 0, 64, dummy);

      const int sec = PeriodSeconds(PERIOD_H4);
      if(sec <= 0)
         return(-1);

      const int bars = iBars(m_symbol, PERIOD_H4);
      const int lim = MathMin(bars - 1, 48);
      // Newest→older: first H4 whose close <= gold M15 open = last closed prior.
      for(int sh = 1; sh <= lim; sh++)
      {
         const datetime tOpen = iTime(m_symbol, PERIOD_H4, sh);
         if(tOpen <= 0)
            continue;
         const datetime tClose = tOpen + (datetime)sec;
         if(tClose <= goldM15Open)
            return(sh);
      }
      return(-1);
   }

   // Next older closed H4 before prevSh, more extreme than prevExt (same rule as 2→3).
   // bull: older low < prevExt; bear: older high > prevExt.
   int LondonFindH4NextExtreme(const int prevSh, const double prevExt, const int side) const
   {
      if(prevSh < 1 || prevExt <= 0.0 || side == 0)
         return(-1);

      const int sec = PeriodSeconds(PERIOD_H4);
      if(sec <= 0)
         return(-1);

      const datetime prevOpen = iTime(m_symbol, PERIOD_H4, prevSh);
      if(prevOpen <= 0)
         return(-1);

      const int bars = iBars(m_symbol, PERIOD_H4);
      const int lim = MathMin(bars - 1, 64);
      for(int sh = prevSh + 1; sh <= lim; sh++)
      {
         const datetime tOpen = iTime(m_symbol, PERIOD_H4, sh);
         if(tOpen <= 0)
            continue;
         const datetime tClose = tOpen + (datetime)sec;
         if(tClose > prevOpen)
            continue;
         if(TimeCurrent() < tClose)
            continue;

         if(side > 0)
         {
            const double lo = iLow(m_symbol, PERIOD_H4, sh);
            if(lo < prevExt)
               return(sh);
         }
         else
         {
            const double hi = iHigh(m_symbol, PERIOD_H4, sh);
            if(hi > prevExt)
               return(sh);
         }
      }
      return(-1);
   }

   // Green stub on closed H4 extreme: bull→low, bear→high. Tag "1" / "2".
   void LondonDrawH4ExtremeMark(const int h4Sh, const int side, const string tag,
                                const string lineName, const string lblName,
                                datetime &outT, double &outExt)
   {
      if(h4Sh < 1 || tag == "" || side == 0)
      {
         ObjectDelete(0, lineName);
         ObjectDelete(0, lblName);
         outT = 0;
         outExt = 0.0;
         return;
      }

      const int sec = PeriodSeconds(PERIOD_H4);
      const datetime t0 = iTime(m_symbol, PERIOD_H4, h4Sh);
      const double px = (side > 0 ? iLow(m_symbol, PERIOD_H4, h4Sh)
                                  : iHigh(m_symbol, PERIOD_H4, h4Sh));
      if(sec <= 0 || t0 <= 0 || px <= 0.0 || TimeCurrent() < t0 + (datetime)sec)
      {
         ObjectDelete(0, lineName);
         ObjectDelete(0, lblName);
         outT = 0;
         outExt = 0.0;
         return;
      }

      outT = t0;
      outExt = px;
      const datetime t1 = t0 + (datetime)sec;
      const color clr = (side > 0 ? clrLime : clrOrangeRed);

      if(ObjectFind(0, lineName) < 0)
      {
         ObjectCreate(0, lineName, OBJ_TREND, 0, t0, px, t1, px);
         ObjectSetInteger(0, lineName, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lineName, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, lineName, OBJPROP_BACK, false);
         ObjectSetInteger(0, lineName, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, lineName, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, lineName, OBJPROP_ZORDER, 10);
         ObjectSetInteger(0, lineName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, lineName, 0, t0, px);
      ObjectMove(0, lineName, 1, t1, px);
      ObjectSetInteger(0, lineName, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, lineName, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);

      if(ObjectFind(0, lblName) < 0)
      {
         ObjectCreate(0, lblName, OBJ_TEXT, 0, t0, px);
         ObjectSetInteger(0, lblName, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lblName, OBJPROP_HIDDEN, true);
         ObjectSetString(0, lblName, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, lblName, OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, lblName, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
         ObjectSetInteger(0, lblName, OBJPROP_ZORDER, 11);
         ObjectSetInteger(0, lblName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, lblName, 0, t0, px);
      ObjectSetString(0, lblName, OBJPROP_TEXT, tag);
      ObjectSetInteger(0, lblName, OBJPROP_COLOR, clr);
   }

   void LondonDrawCircle(const int sh)
   {
      const datetime t0 = iTime(m_symbol, PERIOD_M15, sh);
      const double hi = iHigh(m_symbol, PERIOD_M15, sh);
      const double lo = iLow(m_symbol, PERIOD_M15, sh);
      if(t0 <= 0 || hi <= 0.0 || lo <= 0.0 || hi < lo)
      {
         LondonClearCircle();
         return;
      }

      m_lonBarT = t0;
      m_lonBarHigh = hi;
      m_lonBarLow = lo;

      const datetime t1 = t0 + (datetime)PeriodSeconds(PERIOD_M15);
      const datetime utcBar = CRT_BrokerToUtc(t0);
      MqlDateTime c;
      TimeToStruct(utcBar + CentralOff(utcBar), c);
      const string stamp = StringFormat("London %04d-%02d-%02d %02d:%02d %s",
                                        c.year, c.mon, c.day, c.hour, c.min,
                                        (CRT_CentralIsDaylight(utcBar) ? "CDT" : "CST"));

      if(ObjectFind(0, CRT_M1_LON_BOX) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_BOX, OBJ_RECTANGLE, 0, t0, hi, t1, lo);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_BACK, false);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_FILL, false);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_COLOR, clrGold);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_ZORDER, 8);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_BOX, 0, t0, hi);
      ObjectMove(0, CRT_M1_LON_BOX, 1, t1, lo);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_COLOR, clrGold);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_FILL, false);

      if(ObjectFind(0, CRT_M1_LON_LBL) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_LBL, OBJ_TEXT, 0, t0, hi);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_HIDDEN, true);
         ObjectSetString(0, CRT_M1_LON_LBL, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_COLOR, clrGold);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ZORDER, 9);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_LBL, 0, t0, hi);
      ObjectSetString(0, CRT_M1_LON_LBL, OBJPROP_TEXT, stamp);
   }

   // Bias/Ret Bias side: +1 bull → H4 lows; -1 bear → H4 highs; 0 → no 1/2 marks.
   int LondonBiasSide(const int biasDir, const int retDir) const
   {
      if(biasDir > 0 || retDir > 0)
         return(1);
      if(biasDir < 0 || retDir < 0)
         return(-1);
      return(0);
   }

   //--- Session 1: London. Gold 12:45 M15 + H4 "1"/"2" extremes by Bias/Ret Bias.
   void LondonSession(const int biasDir, const int retDir)
   {
      const int sh = LondonFind1245Shift();
      if(sh < 0)
      {
         LondonClearCircle();
         m_lonBarT = 0;
         m_lonBarHigh = 0.0;
         m_lonBarLow = 0.0;
         m_lonH4_1T = 0;
         m_lonH4_1High = 0.0;
         m_lonH4_2T = 0;
         m_lonH4_2High = 0.0;
         m_lonH4_3T = 0;
         m_lonH4_3High = 0.0;
         return;
      }
      LondonDrawCircle(sh);

      const int side = LondonBiasSide(biasDir, retDir);
      const int h4One = LondonFindH4ClosedBeforeGold(m_lonBarT);
      LondonDrawH4ExtremeMark(h4One, side, "1", CRT_M1_LON_HIGH1, CRT_M1_LON_HIL1,
                              m_lonH4_1T, m_lonH4_1High);

      const int h4Two = LondonFindH4NextExtreme(h4One, m_lonH4_1High, side);
      LondonDrawH4ExtremeMark(h4Two, side, "2", CRT_M1_LON_HIGH2, CRT_M1_LON_HIL2,
                              m_lonH4_2T, m_lonH4_2High);

      const int h4Three = LondonFindH4NextExtreme(h4Two, m_lonH4_2High, side);
      LondonDrawH4ExtremeMark(h4Three, side, "3", CRT_M1_LON_HIGH3, CRT_M1_LON_HIL3,
                              m_lonH4_3T, m_lonH4_3High);
   }

   //--- Session 2: London break (same Model One pattern — not built yet).
   void LondonBreakSession()
   {
   }

   //--- Session 3: New York (same Model One pattern — not built yet).
   void NewYorkSession()
   {
   }

public:
   CCRTModelOne()
   {
      m_symbol = "";
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      m_lonH4_1T = 0;
      m_lonH4_1High = 0.0;
      m_lonH4_2T = 0;
      m_lonH4_2High = 0.0;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;
   }

   void Init(const string symbol = "")
   {
      m_symbol = (symbol == "" ? _Symbol : symbol);
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      m_lonH4_1T = 0;
      m_lonH4_1High = 0.0;
      m_lonH4_2T = 0;
      m_lonH4_2High = 0.0;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;
      LondonClearCircle();
   }

   // Runs all Model One sessions. biasDir/retDir from Turtle Bias panel.
   void Update(const string symbol = "",
               const int biasDir = 0,
               const int retDir = 0)
   {
      if(symbol != "")
         m_symbol = symbol;
      if(m_symbol == "")
         m_symbol = _Symbol;

      LondonSession(biasDir, retDir);
      LondonBreakSession();
      NewYorkSession();
   }

   void Delete()
   {
      LondonClearCircle();
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      m_lonH4_1T = 0;
      m_lonH4_1High = 0.0;
      m_lonH4_2T = 0;
      m_lonH4_2High = 0.0;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;
   }

   datetime LondonBarTime() const { return(m_lonBarT); }
   double   LondonBarHigh() const { return(m_lonBarHigh); }
   double   LondonBarLow()  const { return(m_lonBarLow); }
   bool     LondonHasMark() const { return(m_lonBarT > 0 && m_lonBarHigh >= m_lonBarLow); }

   datetime LondonH4OneTime() const { return(m_lonH4_1T); }
   double   LondonH4OneHigh() const { return(m_lonH4_1High); }
   datetime LondonH4TwoTime() const { return(m_lonH4_2T); }
   double   LondonH4TwoHigh() const { return(m_lonH4_2High); }
   datetime LondonH4ThreeTime() const { return(m_lonH4_3T); }
   double   LondonH4ThreeHigh() const { return(m_lonH4_3High); }

   // Compat while only London is live.
   datetime BarTime() const { return(LondonBarTime()); }
   double   BarHigh() const { return(LondonBarHigh()); }
   double   BarLow()  const { return(LondonBarLow()); }
   bool     HasMark() const { return(LondonHasMark()); }
};

#endif
//+------------------------------------------------------------------+
