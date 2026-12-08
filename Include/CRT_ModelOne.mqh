//+------------------------------------------------------------------+
//| CRT_ModelOne.mqh — Model One entry                               |
//| Three sessions (same pattern, separate methods):                 |
//|   1) LondonSession      — 2 AM / 3 AM (London)                   |
//|   2) LondonBreakSession — London break                           |
//|   3) NewYorkSession     — New York                               |
//| LondonSession: 0:45 CST; H4 1 at/beyond M15; confirm→red.        |
//| Fail (tap @1, next M15 no engulf) → rotate 2→1, 3→2, new 3       |
//| until confirm or 03:59 NY; then lines hold until next day.       |
//+------------------------------------------------------------------+
#ifndef CRT_MODEL_ONE_MQH
#define CRT_MODEL_ONE_MQH

#define CRT_M1_LON_BOX   "CRT_M1_LON_BOX"
#define CRT_M1_LON_LBL   "CRT_M1_LON_LBL"
#define CRT_M1_LON_PTR   "CRT_M1_LON_PTR"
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

   // H4 1 = closed before gold M15; 2/3 = older closed, more extreme than prior
   datetime m_lonH4_1T;
   double   m_lonH4_1High;
   datetime m_lonH4_2T;
   double   m_lonH4_2High;
   datetime m_lonH4_3T;
   double   m_lonH4_3High;

   // Dynamic fail/rotate state (rebuilt from M15 history each Update)
   int      m_lonSide;
   bool     m_lonConfirmed;   // tap @1 + next M15 engulfed → setup locked
   bool     m_lonFrozen;      // confirmed OR past 03:59 NY — no more rotation
   datetime m_lonTouchT;      // M15 open that tapped current level 1

   int CentralOff(const datetime utc) const
   {
      return(CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600);
   }

   // America/New_York DST (US rules; MQL5 has no IANA tz database).
   bool EasternIsDaylight(const datetime utc) const
   {
      MqlDateTime g;
      TimeToStruct(utc, g);
      const datetime startUtc = CRT_CalTime(g.year, 3, CRT_NthSunday(g.year, 3, 2), 7);
      const datetime endUtc   = CRT_CalTime(g.year, 11, CRT_NthSunday(g.year, 11, 1), 6);
      return(utc >= startUtc && utc < endUtc);
   }

   int EasternOff(const datetime utc) const
   {
      return(EasternIsDaylight(utc) ? -4 * 3600 : -5 * 3600);
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + (TimeCurrent() - TimeGMT()));
   }

   // NY wall clock → UTC for that Eastern calendar day (DST-safe double pass).
   datetime NyWallUtcForDay(const datetime utcAny, const int hour, const int minute) const
   {
      MqlDateTime w;
      TimeToStruct(utcAny + EasternOff(utcAny), w);
      datetime guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
                       - EasternOff(utcAny);
      guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
              - EasternOff(guess);
      return(guess);
   }

   // 03:59 New York — London search cutoff for this gold session day.
   datetime LondonNyCutoffUtc(const datetime goldBrokerT) const
   {
      const datetime goldUtc = CRT_BrokerToUtc(goldBrokerT);
      return(NyWallUtcForDay(goldUtc, 3, 59));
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
      ObjectDelete(0, CRT_M1_LON_PTR);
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

   void LondonResetMarks()
   {
      m_lonH4_1T = 0;
      m_lonH4_1High = 0.0;
      m_lonH4_2T = 0;
      m_lonH4_2High = 0.0;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;
      m_lonSide = 0;
      m_lonConfirmed = false;
      m_lonFrozen = false;
      m_lonTouchT = 0;
   }

   // Nearest closed H4 BEFORE 0:45 CST that the M15 can sweep:
   // bear → H4 high >= gold M15 high (same level or higher);
   // bull → H4 low  <= gold M15 low  (same level or lower).
   // 0:45 M15 must not sit beyond the H4 it will sweep.
   int LondonFindH4SweepableBeforeGold(const datetime goldM15Open,
                                       const double goldExt,
                                       const int side) const
   {
      if(goldM15Open <= 0 || goldExt <= 0.0 || side == 0 || m_symbol == "")
         return(-1);

      SymbolSelect(m_symbol, true);
      double dummy[];
      CopyClose(m_symbol, PERIOD_H4, 0, 64, dummy);

      const int sec = PeriodSeconds(PERIOD_H4);
      if(sec <= 0)
         return(-1);

      const int bars = iBars(m_symbol, PERIOD_H4);
      const int lim = MathMin(bars - 1, 64);
      for(int sh = 1; sh <= lim; sh++)
      {
         const datetime tOpen = iTime(m_symbol, PERIOD_H4, sh);
         if(tOpen <= 0)
            continue;
         const datetime tClose = tOpen + (datetime)sec;
         if(tClose > goldM15Open)
            continue; // must already be closed before gold opened
         if(TimeCurrent() < tClose)
            continue;

         if(side > 0)
         {
            const double lo = iLow(m_symbol, PERIOD_H4, sh);
            if(lo > 0.0 && lo <= goldExt) // same level or further (lower)
               return(sh);
         }
         else
         {
            const double hi = iHigh(m_symbol, PERIOD_H4, sh);
            if(hi > 0.0 && hi >= goldExt) // same level or further (higher)
               return(sh);
         }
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

   int LondonH4ShiftFromTime(const datetime t0) const
   {
      if(t0 <= 0 || m_symbol == "")
         return(-1);
      return(iBarShift(m_symbol, PERIOD_H4, t0, true));
   }

   // Store extreme from a closed H4 shift (no draw).
   void LondonStoreH4Extreme(const int h4Sh, const int side,
                             datetime &outT, double &outExt) const
   {
      outT = 0;
      outExt = 0.0;
      if(h4Sh < 1 || side == 0)
         return;

      const int sec = PeriodSeconds(PERIOD_H4);
      const datetime t0 = iTime(m_symbol, PERIOD_H4, h4Sh);
      const double px = (side > 0 ? iLow(m_symbol, PERIOD_H4, h4Sh)
                                  : iHigh(m_symbol, PERIOD_H4, h4Sh));
      if(sec <= 0 || t0 <= 0 || px <= 0.0 || TimeCurrent() < t0 + (datetime)sec)
         return;

      outT = t0;
      outExt = px;
   }

   // H4 stub: preserved candidates = green; swept+confirmed candle 1 = red.
   void LondonDrawH4ExtremeAt(const datetime t0, const double px, const int side,
                              const string tag,
                              const string lineName, const string lblName,
                              const bool sweptConfirmed)
   {
      if(t0 <= 0 || px <= 0.0 || tag == "" || side == 0)
      {
         ObjectDelete(0, lineName);
         ObjectDelete(0, lblName);
         return;
      }

      const int sec = PeriodSeconds(PERIOD_H4);
      if(sec <= 0)
      {
         ObjectDelete(0, lineName);
         ObjectDelete(0, lblName);
         return;
      }

      const datetime t1 = t0 + (datetime)sec;
      const color clr = (sweptConfirmed ? clrRed : clrLime);
      const int width = (sweptConfirmed ? 3 : 2);

      if(ObjectFind(0, lineName) < 0)
      {
         ObjectCreate(0, lineName, OBJ_TREND, 0, t0, px, t1, px);
         ObjectSetInteger(0, lineName, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lineName, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, lineName, OBJPROP_BACK, false);
         ObjectSetInteger(0, lineName, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, lineName, OBJPROP_WIDTH, width);
         ObjectSetInteger(0, lineName, OBJPROP_ZORDER, 10);
         ObjectSetInteger(0, lineName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, lineName, 0, t0, px);
      ObjectMove(0, lineName, 1, t1, px);
      ObjectSetInteger(0, lineName, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, lineName, OBJPROP_WIDTH, width);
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

   void LondonDrawStoredMarks(const int side)
   {
      // Confirmed tap+engulf H4 → red "1" (any in the ladder); live/preserved 2/3 → green.
      LondonDrawH4ExtremeAt(m_lonH4_1T, m_lonH4_1High, side, "1",
                            CRT_M1_LON_HIGH1, CRT_M1_LON_HIL1, m_lonConfirmed);
      LondonDrawH4ExtremeAt(m_lonH4_2T, m_lonH4_2High, side, "2",
                            CRT_M1_LON_HIGH2, CRT_M1_LON_HIL2, false);
      LondonDrawH4ExtremeAt(m_lonH4_3T, m_lonH4_3High, side, "3",
                            CRT_M1_LON_HIGH3, CRT_M1_LON_HIL3, false);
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

      // Keep stamp off the candle: label above + thin pointer to the box high.
      const double point = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      const double rng = MathMax(hi - lo, point * 10.0);
      const double pad = MathMax(rng * 3.0, point * 80.0);
      const datetime tMid = t0 + (datetime)(PeriodSeconds(PERIOD_M15) / 2);
      const double lblPx = hi + pad;

      if(ObjectFind(0, CRT_M1_LON_PTR) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_PTR, OBJ_TREND, 0, tMid, hi, tMid, lblPx);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_BACK, false);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_STYLE, STYLE_DOT);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_COLOR, clrGold);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_ZORDER, 8);
         ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_PTR, 0, tMid, hi);
      ObjectMove(0, CRT_M1_LON_PTR, 1, tMid, lblPx);
      ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_COLOR, clrGold);
      ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, CRT_M1_LON_PTR, OBJPROP_RAY_RIGHT, false);

      if(ObjectFind(0, CRT_M1_LON_LBL) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_LBL, OBJ_TEXT, 0, tMid, lblPx);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_HIDDEN, true);
         ObjectSetString(0, CRT_M1_LON_LBL, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ANCHOR, ANCHOR_LOWER);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_COLOR, clrGold);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ZORDER, 9);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_LBL, 0, tMid, lblPx);
      ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ANCHOR, ANCHOR_LOWER);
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

   bool LondonM15TouchesLevel(const int sh, const double level, const int side) const
   {
      if(sh < 0 || level <= 0.0 || side == 0)
         return(false);
      const double h = iHigh(m_symbol, PERIOD_M15, sh);
      const double l = iLow(m_symbol, PERIOD_M15, sh);
      if(h <= 0.0 || l <= 0.0)
         return(false);
      if(side < 0)
         return(h >= level); // bear → tap H4 high
      return(l <= level);    // bull → tap H4 low
   }

   // Next closed M15 fully engulfs the tap candle in bias direction.
   bool LondonM15EngulfsTap(const int confSh, const int tapSh, const int side) const
   {
      if(confSh < 1 || tapSh < 1 || side == 0)
         return(false);

      const double tH = iHigh(m_symbol, PERIOD_M15, tapSh);
      const double tL = iLow(m_symbol, PERIOD_M15, tapSh);
      const double o  = iOpen(m_symbol, PERIOD_M15, confSh);
      const double c  = iClose(m_symbol, PERIOD_M15, confSh);
      const double h  = iHigh(m_symbol, PERIOD_M15, confSh);
      const double l  = iLow(m_symbol, PERIOD_M15, confSh);
      if(tH <= 0.0 || tL <= 0.0 || h <= 0.0 || l <= 0.0)
         return(false);
      if(!(h >= tH && l <= tL))
         return(false); // must engulf full tap range
      if(side < 0)
         return(c < o); // bearish engulf
      return(c > o);    // bullish engulf
   }

   // Seed labels 1/2/3 from gold (in memory only).
   // 1 = nearest closed H4 before 0:45 at/beyond gold M15 extreme; 2/3 = further.
   void LondonSeedMarks(const int side)
   {
      LondonResetMarks();
      m_lonSide = side;
      if(side == 0 || m_lonBarT <= 0)
         return;

      const double goldExt = (side > 0 ? m_lonBarLow : m_lonBarHigh);
      if(goldExt <= 0.0)
         return;

      double dummy[];
      CopyClose(m_symbol, PERIOD_H4, 0, 64, dummy);

      const int h4One = LondonFindH4SweepableBeforeGold(m_lonBarT, goldExt, side);
      LondonStoreH4Extreme(h4One, side, m_lonH4_1T, m_lonH4_1High);

      const int h4Two = LondonFindH4NextExtreme(h4One, m_lonH4_1High, side);
      LondonStoreH4Extreme(h4Two, side, m_lonH4_2T, m_lonH4_2High);

      const int h4Three = LondonFindH4NextExtreme(h4Two, m_lonH4_2High, side);
      LondonStoreH4Extreme(h4Three, side, m_lonH4_3T, m_lonH4_3High);
   }

   // From current candle 1, push 2 and 3 further (older, more extreme).
   void LondonAdvanceTwoThreeFromOne(const int side)
   {
      m_lonH4_2T = 0;
      m_lonH4_2High = 0.0;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;
      if(side == 0 || m_lonH4_1T <= 0 || m_lonH4_1High <= 0.0)
         return;

      const int sh1 = LondonH4ShiftFromTime(m_lonH4_1T);
      if(sh1 < 1)
         return;

      const int h4Two = LondonFindH4NextExtreme(sh1, m_lonH4_1High, side);
      LondonStoreH4Extreme(h4Two, side, m_lonH4_2T, m_lonH4_2High);

      const int h4Three = LondonFindH4NextExtreme(h4Two, m_lonH4_2High, side);
      LondonStoreH4Extreme(h4Three, side, m_lonH4_3T, m_lonH4_3High);
   }

   // Fail @1 (tap, no engulf) → 2 becomes 1, 3 becomes 2, find new 3 further.
   void LondonRotateMarks(const int side)
   {
      if(side == 0)
         return;

      if(m_lonH4_2T <= 0 || m_lonH4_2High <= 0.0)
      {
         // Nothing to promote — clear 1 and stop searching.
         m_lonH4_1T = 0;
         m_lonH4_1High = 0.0;
         m_lonH4_2T = 0;
         m_lonH4_2High = 0.0;
         m_lonH4_3T = 0;
         m_lonH4_3High = 0.0;
         m_lonFrozen = true;
         return;
      }

      m_lonH4_1T = m_lonH4_2T;
      m_lonH4_1High = m_lonH4_2High;
      m_lonH4_2T = m_lonH4_3T;
      m_lonH4_2High = m_lonH4_3High;
      m_lonH4_3T = 0;
      m_lonH4_3High = 0.0;

      // New 1 is set; push 2/3 further from it (keeps ladder filled).
      LondonAdvanceTwoThreeFromOne(side);
   }

   // Confirmed H4 is candle 1 (red); rebuild green 2/3 further from that candle.
   void LondonLockConfirmedOne(const int side)
   {
      m_lonConfirmed = true;
      m_lonFrozen = true;
      m_lonTouchT = 0;
      // Whatever H4 just got tap+engulf is already in slot 1 — extend 2/3 past it.
      LondonAdvanceTwoThreeFromOne(side);
   }

   // Replay M15 from gold → now (or 03:59 NY): tap@1 + no engulf → rotate.
   void LondonRebuildFromHistory(const int side)
   {
      LondonSeedMarks(side);
      if(side == 0 || m_lonH4_1High <= 0.0)
         return;

      double dummy[];
      CopyClose(m_symbol, PERIOD_M15, 0, 96, dummy);

      const datetime cutoffUtc = LondonNyCutoffUtc(m_lonBarT);
      const int m15Sec = PeriodSeconds(PERIOD_M15);
      if(m15Sec <= 0)
         return;

      const int bars = iBars(m_symbol, PERIOD_M15);
      const int lim = MathMin(bars - 1, 96);

      // Oldest closed M15 at/after gold → newest closed (shift high → 1).
      int oldest = -1;
      for(int i = 1; i <= lim; i++)
      {
         const datetime t = iTime(m_symbol, PERIOD_M15, i);
         if(t <= 0)
            continue;
         if(t < m_lonBarT)
            break;
         oldest = i;
      }
      if(oldest < 1)
      {
         if(TimeGMT() >= cutoffUtc)
            m_lonFrozen = true;
         return;
      }

      for(int sh = oldest; sh >= 1; sh--)
      {
         if(m_lonConfirmed || m_lonFrozen)
            break;

         const datetime barT = iTime(m_symbol, PERIOD_M15, sh);
         if(barT <= 0 || barT < m_lonBarT)
            continue;

         const datetime barCloseUtc = CRT_BrokerToUtc(barT + (datetime)m15Sec);
         if(barCloseUtc > cutoffUtc)
            break; // past 03:59 NY — stop searching; marks stay

         if(m_lonTouchT == 0)
         {
            if(m_lonH4_1High > 0.0 && LondonM15TouchesLevel(sh, m_lonH4_1High, side))
               m_lonTouchT = barT;
            continue;
         }

         if(barT <= m_lonTouchT)
            continue;

         // Next closed candle after the tap — confirm or fail/rotate.
         const int tapSh = iBarShift(m_symbol, PERIOD_M15, m_lonTouchT, true);
         if(tapSh < 1)
         {
            m_lonTouchT = 0;
            continue;
         }

         if(LondonM15EngulfsTap(sh, tapSh, side))
         {
            // This H4 (current 1 — maybe originally 2 or 3 after fails) is the
            // red candle; not necessarily the nearest to 0:45. Then 2/3 move further.
            LondonLockConfirmedOne(side);
            break;
         }

         // Tap but no engulf → fail: 2→1, 3→2, new 3 further; keep hunting.
         LondonRotateMarks(side);
         m_lonTouchT = 0;

         // Same fail candle may already tap the new level 1.
         if(!m_lonFrozen && m_lonH4_1High > 0.0 &&
            LondonM15TouchesLevel(sh, m_lonH4_1High, side))
            m_lonTouchT = barT;
      }

      if(!m_lonConfirmed && TimeGMT() >= cutoffUtc)
         m_lonFrozen = true; // no setup by 03:59 NY — hold until next day
   }

   //--- Session 1: London. Gold 12:45 M15 + H4 "1"/"2"/"3" with fail/rotate.
   void LondonSession(const int biasDir, const int retDir)
   {
      const int sh = LondonFind1245Shift();
      if(sh < 0)
      {
         LondonClearCircle();
         m_lonBarT = 0;
         m_lonBarHigh = 0.0;
         m_lonBarLow = 0.0;
         LondonResetMarks();
         return;
      }
      LondonDrawCircle(sh);

      const int side = LondonBiasSide(biasDir, retDir);
      if(side == 0)
      {
         ObjectDelete(0, CRT_M1_LON_HIGH1);
         ObjectDelete(0, CRT_M1_LON_HIL1);
         ObjectDelete(0, CRT_M1_LON_HIGH2);
         ObjectDelete(0, CRT_M1_LON_HIL2);
         ObjectDelete(0, CRT_M1_LON_HIGH3);
         ObjectDelete(0, CRT_M1_LON_HIL3);
         LondonResetMarks();
         return;
      }

      // Rebuild 1/2/3 (+ rotations) from gold→now so remounts stay consistent.
      LondonRebuildFromHistory(side);
      LondonDrawStoredMarks(side);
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
      m_lonSide = 0;
      m_lonConfirmed = false;
      m_lonFrozen = false;
      m_lonTouchT = 0;
   }

   void Init(const string symbol = "")
   {
      m_symbol = (symbol == "" ? _Symbol : symbol);
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      LondonResetMarks();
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
      LondonResetMarks();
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
   bool     LondonSetupConfirmed() const { return(m_lonConfirmed); }
   bool     LondonSearchFrozen() const { return(m_lonFrozen); }

   // Compat while only London is live.
   datetime BarTime() const { return(LondonBarTime()); }
   double   BarHigh() const { return(LondonBarHigh()); }
   double   BarLow()  const { return(LondonBarLow()); }
   bool     HasMark() const { return(LondonHasMark()); }
};

#endif
//+------------------------------------------------------------------+
