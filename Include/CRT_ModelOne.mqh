//+------------------------------------------------------------------+
//| CRT_ModelOne.mqh — London 0:45 CST gold + H4 1/2/3 + M1 confirm  |
//| Side ONLY from Turtle Bias / Ret Bias (LondonBiasSide).          |
//| Cutoff 7:00 CST. Engulf = close beyond tap extreme.              |
//| H4 break-while-waiting + H4 override on engulf. No HUD.          |
//+------------------------------------------------------------------+
#ifndef CRT_MODEL_ONE_MQH
#define CRT_MODEL_ONE_MQH

input group "=== CRT Model One (London 1/2/3) ==="
input bool  InpCRT_M1_ShowGold   = true;                 // showGold — 0:45 CST gold box
input bool  InpCRT_M1_DoRotate   = true;                 // doRotate — fail/rotate + H4 breaks
input int   InpCRT_M1_H4Lookback = 64;                   // h4Lookback (8..128)
input color InpCRT_M1_ClrGoldBox = C'255,165,0';         // clrGoldBox (orange; fill soft)
input color InpCRT_M1_ClrLive    = clrLime;              // clrLive
input color InpCRT_M1_ClrLocked  = clrRed;               // clrLocked — confirmed level 1
input color InpCRT_M1_ClrConfirm = clrDodgerBlue;        // clrConfirm — M1 line

#define CRT_M1_LON_BOX   "CRT_M1_LON_BOX"
#define CRT_M1_LON_LBL   "CRT_M1_LON_LBL"
#define CRT_M1_LON_HIGH1 "CRT_M1_LON_HIGH1"
#define CRT_M1_LON_HIL1  "CRT_M1_LON_HIL1"
#define CRT_M1_LON_HIGH2 "CRT_M1_LON_HIGH2"
#define CRT_M1_LON_HIL2  "CRT_M1_LON_HIL2"
#define CRT_M1_LON_HIGH3 "CRT_M1_LON_HIGH3"
#define CRT_M1_LON_HIL3  "CRT_M1_LON_HIL3"
#define CRT_M1_LON_M1    "CRT_M1_LON_M1"
#define CRT_M1_LON_M1L   "CRT_M1_LON_M1L"

class CCRTModelOne
{
private:
   string   m_symbol;

   datetime m_lonBarT;
   double   m_lonBarHigh;
   double   m_lonBarLow;

   datetime m_lonH4_1T;
   double   m_lonH4_1High;
   datetime m_lonH4_2T;
   double   m_lonH4_2High;
   datetime m_lonH4_3T;
   double   m_lonH4_3High;

   int      m_lonSide;
   bool     m_lonConfirmed;
   bool     m_lonFrozen;
   datetime m_lonTouchT;

   datetime m_confirmTouchT;
   double   m_confirmM1Price;
   datetime m_confirmBarT;

   // History arrays (oldest → newest), rebuilt each Update
   double   m_h4Hi[];
   double   m_h4Lo[];
   double   m_h4Cl[];
   datetime m_h4Ot[];
   datetime m_h4Ct[];
   int      m_h4N;

   double   m_m15O[];
   double   m_m15H[];
   double   m_m15L[];
   double   m_m15C[];
   datetime m_m15T[];
   int      m_m15N;

   int CentralOff(const datetime utc) const
   {
      return(CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600);
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + (TimeCurrent() - TimeGMT()));
   }

   int H4Lookback() const
   {
      int n = InpCRT_M1_H4Lookback;
      if(n < 8)  n = 8;
      if(n > 128) n = 128;
      return(n);
   }

   bool IsGoldM15Broker(const datetime brokerT) const
   {
      if(brokerT <= 0)
         return(false);
      const datetime utc = CRT_BrokerToUtc(brokerT);
      MqlDateTime c;
      TimeToStruct(utc + CentralOff(utc), c);
      return(c.hour == 0 && c.min == 45);
   }

   // 7:00 America/Chicago on gold's Central calendar day → broker time.
   datetime CstCutoffBroker(const datetime goldBrokerT) const
   {
      const datetime goldUtc = CRT_BrokerToUtc(goldBrokerT);
      MqlDateTime c;
      TimeToStruct(goldUtc + CentralOff(goldUtc), c);
      datetime guess = CRT_CalTime(c.year, c.mon, c.day, 7) - CentralOff(goldUtc);
      guess = CRT_CalTime(c.year, c.mon, c.day, 7) - CentralOff(guess);
      return(UtcToBroker(guess));
   }

   void BuildH4History()
   {
      m_h4N = 0;
      ArrayResize(m_h4Hi, 0);
      ArrayResize(m_h4Lo, 0);
      ArrayResize(m_h4Cl, 0);
      ArrayResize(m_h4Ot, 0);
      ArrayResize(m_h4Ct, 0);
      if(m_symbol == "")
         return;

      SymbolSelect(m_symbol, true);
      double dummy[];
      CopyClose(m_symbol, PERIOD_H4, 0, H4Lookback() + 2, dummy);

      const int sec = PeriodSeconds(PERIOD_H4);
      if(sec <= 0)
         return;
      const int bars = iBars(m_symbol, PERIOD_H4);
      const int lim = MathMin(bars - 1, H4Lookback());
      const datetime now = TimeCurrent();

      // Push oldest → newest (sh = lim … 1)
      for(int sh = lim; sh >= 1; sh--)
      {
         const datetime ot = iTime(m_symbol, PERIOD_H4, sh);
         if(ot <= 0)
            continue;
         const datetime ct = ot + (datetime)sec;
         if(now < ct)
            continue; // forming only
         const double hi = iHigh(m_symbol, PERIOD_H4, sh);
         const double lo = iLow(m_symbol, PERIOD_H4, sh);
         const double cl = iClose(m_symbol, PERIOD_H4, sh);
         if(hi <= 0.0 || lo <= 0.0)
            continue;

         const int n = m_h4N;
         ArrayResize(m_h4Hi, n + 1);
         ArrayResize(m_h4Lo, n + 1);
         ArrayResize(m_h4Cl, n + 1);
         ArrayResize(m_h4Ot, n + 1);
         ArrayResize(m_h4Ct, n + 1);
         m_h4Hi[n] = hi;
         m_h4Lo[n] = lo;
         m_h4Cl[n] = cl;
         m_h4Ot[n] = ot;
         m_h4Ct[n] = ct;
         m_h4N = n + 1;
      }
   }

   void BuildM15History()
   {
      m_m15N = 0;
      ArrayResize(m_m15O, 0);
      ArrayResize(m_m15H, 0);
      ArrayResize(m_m15L, 0);
      ArrayResize(m_m15C, 0);
      ArrayResize(m_m15T, 0);
      if(m_symbol == "")
         return;

      SymbolSelect(m_symbol, true);
      double dummy[];
      CopyClose(m_symbol, PERIOD_M15, 0, 100, dummy);

      const int sec = PeriodSeconds(PERIOD_M15);
      if(sec <= 0)
         return;
      const int bars = iBars(m_symbol, PERIOD_M15);
      const int lim = MathMin(bars - 1, 96);
      const datetime now = TimeCurrent();

      for(int sh = lim; sh >= 1; sh--)
      {
         const datetime ot = iTime(m_symbol, PERIOD_M15, sh);
         if(ot <= 0)
            continue;
         const datetime ct = ot + (datetime)sec;
         if(now < ct)
            continue;
         const double o = iOpen(m_symbol, PERIOD_M15, sh);
         const double h = iHigh(m_symbol, PERIOD_M15, sh);
         const double l = iLow(m_symbol, PERIOD_M15, sh);
         const double c = iClose(m_symbol, PERIOD_M15, sh);
         if(h <= 0.0 || l <= 0.0)
            continue;

         const int n = m_m15N;
         ArrayResize(m_m15O, n + 1);
         ArrayResize(m_m15H, n + 1);
         ArrayResize(m_m15L, n + 1);
         ArrayResize(m_m15C, n + 1);
         ArrayResize(m_m15T, n + 1);
         m_m15O[n] = o;
         m_m15H[n] = h;
         m_m15L[n] = l;
         m_m15C[n] = c;
         m_m15T[n] = ot;
         m_m15N = n + 1;
      }
   }

   // f1 — newest→oldest; ct <= goldOpen
   bool F1(const datetime goldOpen, const double goldExt, const int sd,
           datetime &outOt, double &outPx) const
   {
      outOt = 0;
      outPx = 0.0;
      if(goldOpen <= 0 || goldExt <= 0.0 || sd == 0 || m_h4N <= 0)
         return(false);
      for(int i = m_h4N - 1; i >= 0; i--)
      {
         if(m_h4Ct[i] > goldOpen)
            continue;
         if(sd > 0)
         {
            if(m_h4Lo[i] > 0.0 && m_h4Lo[i] <= goldExt)
            {
               outOt = m_h4Ot[i];
               outPx = m_h4Lo[i];
               return(true);
            }
         }
         else
         {
            if(m_h4Hi[i] > 0.0 && m_h4Hi[i] >= goldExt)
            {
               outOt = m_h4Ot[i];
               outPx = m_h4Hi[i];
               return(true);
            }
         }
      }
      return(false);
   }

   // fNext — ot < prevOt && ct <= prevOt
   bool FNext(const datetime prevOt, const double prevExt, const int sd,
              datetime &outOt, double &outPx) const
   {
      outOt = 0;
      outPx = 0.0;
      if(prevOt <= 0 || prevExt <= 0.0 || sd == 0 || m_h4N <= 0)
         return(false);
      for(int i = m_h4N - 1; i >= 0; i--)
      {
         if(!(m_h4Ot[i] < prevOt && m_h4Ct[i] <= prevOt))
            continue;
         if(sd > 0)
         {
            if(m_h4Lo[i] < prevExt)
            {
               outOt = m_h4Ot[i];
               outPx = m_h4Lo[i];
               return(true);
            }
         }
         else
         {
            if(m_h4Hi[i] > prevExt)
            {
               outOt = m_h4Ot[i];
               outPx = m_h4Hi[i];
               return(true);
            }
         }
      }
      return(false);
   }

   datetime H4End(const datetime ot) const
   {
      if(ot <= 0)
         return(0);
      for(int i = 0; i < m_h4N; i++)
      {
         if(m_h4Ot[i] == ot)
            return(m_h4Ct[i]);
      }
      return(ot + 4 * 3600);
   }

   bool Touches(const double h, const double l, const double level, const int sd) const
   {
      if(level <= 0.0 || sd == 0)
         return(false);
      if(sd < 0)
         return(h >= level);
      return(l <= level);
   }

   // Pine: sd<0 ? c<tL : c>tH  (close beyond tap extreme)
   bool Engulfs(const double /*o*/, const double c, const double /*h*/, const double /*l*/,
                const double tH, const double tL, const int sd) const
   {
      if(tH <= 0.0 || tL <= 0.0 || sd == 0)
         return(false);
      if(sd < 0)
         return(c < tL);
      return(c > tH);
   }

   void ClearDrawObjects() const
   {
      ObjectDelete(0, CRT_M1_LON_BOX);
      ObjectDelete(0, CRT_M1_LON_LBL);
      ObjectDelete(0, CRT_M1_LON_HIGH1);
      ObjectDelete(0, CRT_M1_LON_HIL1);
      ObjectDelete(0, CRT_M1_LON_HIGH2);
      ObjectDelete(0, CRT_M1_LON_HIL2);
      ObjectDelete(0, CRT_M1_LON_HIGH3);
      ObjectDelete(0, CRT_M1_LON_HIL3);
      ObjectDelete(0, CRT_M1_LON_M1);
      ObjectDelete(0, CRT_M1_LON_M1L);
      ObjectDelete(0, "CRT_M1_LON_PTR");
      ObjectDelete(0, "CRT_M1_LON_HIGH");
      ObjectDelete(0, "CRT_M1_LON_HIL");
   }

   void DrawTrend(const string lineName, const string lblName,
                  const datetime t0, const datetime t1, const double px,
                  const string tag, const color clr, const int width) const
   {
      if(t0 <= 0 || t1 <= t0 || px <= 0.0)
      {
         ObjectDelete(0, lineName);
         ObjectDelete(0, lblName);
         return;
      }
      if(ObjectFind(0, lineName) < 0)
      {
         ObjectCreate(0, lineName, OBJ_TREND, 0, t0, px, t1, px);
         ObjectSetInteger(0, lineName, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, lineName, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, lineName, OBJPROP_BACK, false);
         ObjectSetInteger(0, lineName, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, lineName, OBJPROP_ZORDER, 10);
         ObjectSetInteger(0, lineName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, lineName, 0, t0, px);
      ObjectMove(0, lineName, 1, t1, px);
      ObjectSetInteger(0, lineName, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, lineName, OBJPROP_WIDTH, width);
      ObjectSetInteger(0, lineName, OBJPROP_RAY_RIGHT, false);

      if(tag != "")
      {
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
      else
         ObjectDelete(0, lblName);
   }

   void DrawGoldBox(const datetime gT, const double gH, const double gL) const
   {
      if(!InpCRT_M1_ShowGold || gT <= 0 || gH <= 0.0 || gL <= 0.0)
      {
         ObjectDelete(0, CRT_M1_LON_BOX);
         ObjectDelete(0, CRT_M1_LON_LBL);
         return;
      }
      const datetime gEnd = gT + 15 * 60;
      if(ObjectFind(0, CRT_M1_LON_BOX) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_BOX, OBJ_RECTANGLE, 0, gT, gH, gEnd, gL);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_BACK, true);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_FILL, true);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_ZORDER, 8);
         ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_BOX, 0, gT, gH);
      ObjectMove(0, CRT_M1_LON_BOX, 1, gEnd, gL);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_COLOR, clrOrange);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_BGCOLOR, InpCRT_M1_ClrGoldBox);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, CRT_M1_LON_BOX, OBJPROP_FILL, true);

      // Pine: label at gT+450000 ms (= 450 sec)
      if(ObjectFind(0, CRT_M1_LON_LBL) < 0)
      {
         ObjectCreate(0, CRT_M1_LON_LBL, OBJ_TEXT, 0, gT + 450, gH);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_HIDDEN, true);
         ObjectSetString(0, CRT_M1_LON_LBL, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_FONTSIZE, 8);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ANCHOR, ANCHOR_LOWER);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_ZORDER, 9);
         ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, CRT_M1_LON_LBL, 0, gT + 450, gH);
      ObjectSetString(0, CRT_M1_LON_LBL, OBJPROP_TEXT, "0:45 CST/CDT");
      ObjectSetInteger(0, CRT_M1_LON_LBL, OBJPROP_COLOR, clrOrange);
   }

   void ResetConfirm()
   {
      m_confirmTouchT = 0;
      m_confirmM1Price = 0.0;
      m_confirmBarT = 0;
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
      ResetConfirm();
   }

   bool FindGold(datetime &gT, double &gH, double &gL) const
   {
      gT = 0;
      gH = 0.0;
      gL = 0.0;
      // Prefer newest in closed history, then live M15 bar 0 if gold
      for(int i = m_m15N - 1; i >= 0; i--)
      {
         if(IsGoldM15Broker(m_m15T[i]))
         {
            gT = m_m15T[i];
            gH = m_m15H[i];
            gL = m_m15L[i];
            return(true);
         }
      }
      const datetime t0 = iTime(m_symbol, PERIOD_M15, 0);
      if(IsGoldM15Broker(t0))
      {
         gT = t0;
         gH = iHigh(m_symbol, PERIOD_M15, 0);
         gL = iLow(m_symbol, PERIOD_M15, 0);
         return(gH > 0.0 && gL > 0.0);
      }
      // Also search a bit further on chart if arrays empty
      const int bars = iBars(m_symbol, PERIOD_M15);
      const int lim = MathMin(bars - 1, 160);
      for(int sh = 0; sh <= lim; sh++)
      {
         const datetime t = iTime(m_symbol, PERIOD_M15, sh);
         if(!IsGoldM15Broker(t))
            continue;
         gT = t;
         gH = iHigh(m_symbol, PERIOD_M15, sh);
         gL = iLow(m_symbol, PERIOD_M15, sh);
         return(gH > 0.0 && gL > 0.0);
      }
      return(false);
   }

   void RebuildTwoThree(const int sd, datetime &t1, double &x1,
                        datetime &t2, double &x2, datetime &t3, double &x3) const
   {
      t2 = 0; x2 = 0.0; t3 = 0; x3 = 0.0;
      FNext(t1, x1, sd, t2, x2);
      FNext(t2, x2, sd, t3, x3);
   }

   void LondonRebuildLadder(const int side)
   {
      LondonResetMarks();
      m_lonSide = side;
      if(side == 0)
         return;

      datetime gT = 0;
      double gH = 0.0, gL = 0.0;
      if(!FindGold(gT, gH, gL))
         return;

      m_lonBarT = gT;
      m_lonBarHigh = gH;
      m_lonBarLow = gL;

      const double goldExt = (side > 0 ? gL : gH);
      if(goldExt <= 0.0)
         return;

      datetime t1 = 0, t2 = 0, t3 = 0;
      double x1 = 0.0, x2 = 0.0, x3 = 0.0;
      if(!F1(gT, goldExt, side, t1, x1))
         return;
      FNext(t1, x1, side, t2, x2);
      FNext(t2, x2, side, t3, x3);

      bool confirmed = false;
      bool frozen = false;
      datetime touchT = 0;
      datetime lastBreakTime = gT;
      datetime confirmTouchT = 0;
      double confirmM1Price = 0.0;
      datetime confirmBarT = 0;
      const datetime cutoff = CstCutoffBroker(gT);
      const int m15Sec = 15 * 60;

      if(InpCRT_M1_DoRotate && t1 > 0 && x1 > 0.0)
      {
         for(int i = 0; i < m_m15N; i++)
         {
            if(confirmed || frozen)
               break;

            const datetime barT = m_m15T[i];
            if(barT < gT)
               continue;
            if(barT + (datetime)m15Sec > cutoff)
               break;

            const double bh = m_m15H[i];
            const double bl = m_m15L[i];
            const double bo = m_m15O[i];
            const double bc = m_m15C[i];

            // c) H4 BREAK WHILE WAITING (one break per M15 bar)
            for(int h = 0; h < m_h4N; h++)
            {
               if(m_h4Ct[h] <= lastBreakTime)
                  continue;
               if(m_h4Ct[h] > barT + (datetime)m15Sec)
                  continue;
               const bool h4Breaks = (side < 0)
                  ? (m_h4Cl[h] > x1 && m_h4Hi[h] > x1)
                  : (m_h4Cl[h] < x1 && m_h4Lo[h] < x1);
               if(!h4Breaks)
                  continue;

               t3 = t2; x3 = x2;
               t2 = t1; x2 = x1;
               t1 = m_h4Ot[h];
               x1 = (side < 0 ? m_h4Hi[h] : m_h4Lo[h]);
               touchT = 0;
               lastBreakTime = m_h4Ct[h];
               break; // one break per M15
            }

            // d) waiting for touch
            if(touchT <= 0)
            {
               if(Touches(bh, bl, x1, side))
                  touchT = barT;
               continue;
            }

            // e)
            if(barT <= touchT)
               continue;

            // f) toucher OHLC
            double tH = 0.0, tL = 0.0;
            bool foundTap = false;
            for(int j = 0; j < m_m15N; j++)
            {
               if(m_m15T[j] == touchT)
               {
                  tH = m_m15H[j];
                  tL = m_m15L[j];
                  foundTap = true;
                  break;
               }
            }
            if(!foundTap)
            {
               touchT = 0;
               continue;
            }

            // g) engulf?
            if(Engulfs(bo, bc, bh, bl, tH, tL, side))
            {
               // H4 containing barT
               double h4ClE = 0.0, h4HiE = 0.0, h4LoE = 0.0;
               datetime h4CtE = 0, h4OtE = 0;
               bool haveH4 = false;
               for(int h = 0; h < m_h4N; h++)
               {
                  if(barT >= m_h4Ot[h] && barT < m_h4Ct[h])
                  {
                     h4ClE = m_h4Cl[h];
                     h4HiE = m_h4Hi[h];
                     h4LoE = m_h4Lo[h];
                     h4CtE = m_h4Ct[h];
                     h4OtE = m_h4Ot[h];
                     haveH4 = true;
                     break;
                  }
               }

               const bool h4Inv = haveH4 && (side < 0 ? (h4ClE > x1) : (h4ClE < x1));
               if(h4Inv)
               {
                  // VOID engulf — shift onto that H4
                  t3 = t2; x3 = x2;
                  t2 = t1; x2 = x1;
                  t1 = h4OtE;
                  x1 = (side < 0 ? h4HiE : h4LoE);
                  touchT = 0;
                  lastBreakTime = h4CtE;
                  continue;
               }

               confirmed = true;
               confirmTouchT = touchT;
               confirmM1Price = (side < 0 ? tL : tH);
               confirmBarT = barT;
               RebuildTwoThree(side, t1, x1, t2, x2, t3, x3);
               break;
            }

            // h) else if touches level 2 → promote 2→1 (fail rotate)
            if(x2 > 0.0 && Touches(bh, bl, x2, side))
            {
               if(t2 <= 0 || x2 <= 0.0)
               {
                  t1 = 0; x1 = 0.0;
                  t2 = 0; x2 = 0.0;
                  t3 = 0; x3 = 0.0;
                  frozen = true;
                  break;
               }
               t1 = t2; x1 = x2;
               t2 = t3; x2 = x3;
               RebuildTwoThree(side, t1, x1, t2, x2, t3, x3);
               touchT = barT;
               continue;
            }
         }
      }

      m_lonH4_1T = t1;
      m_lonH4_1High = x1;
      m_lonH4_2T = t2;
      m_lonH4_2High = x2;
      m_lonH4_3T = t3;
      m_lonH4_3High = x3;
      m_lonConfirmed = confirmed;
      m_lonFrozen = frozen || confirmed;
      m_lonTouchT = touchT;
      m_confirmTouchT = confirmTouchT;
      m_confirmM1Price = confirmM1Price;
      m_confirmBarT = confirmBarT;
   }

   void LondonDrawAll(const int side) const
   {
      ClearDrawObjects();
      if(side == 0)
         return;

      if(m_lonBarT > 0)
         DrawGoldBox(m_lonBarT, m_lonBarHigh, m_lonBarLow);

      // Level 1: extend h4End + 4h
      if(m_lonH4_1T > 0 && m_lonH4_1High > 0.0)
      {
         const datetime e1 = H4End(m_lonH4_1T) + 4 * 3600;
         const color c1 = (m_lonConfirmed ? InpCRT_M1_ClrLocked : InpCRT_M1_ClrLive);
         const int w1 = (m_lonConfirmed ? 3 : 2);
         DrawTrend(CRT_M1_LON_HIGH1, CRT_M1_LON_HIL1,
                   m_lonH4_1T, e1, m_lonH4_1High, "1", c1, w1);
      }

      if(m_lonH4_2T > 0 && m_lonH4_2High > 0.0)
      {
         const datetime e2 = H4End(m_lonH4_2T);
         DrawTrend(CRT_M1_LON_HIGH2, CRT_M1_LON_HIL2,
                   m_lonH4_2T, e2, m_lonH4_2High, "2", InpCRT_M1_ClrLive, 2);
      }

      if(m_lonH4_3T > 0 && m_lonH4_3High > 0.0)
      {
         const datetime e3 = H4End(m_lonH4_3T);
         DrawTrend(CRT_M1_LON_HIGH3, CRT_M1_LON_HIL3,
                   m_lonH4_3T, e3, m_lonH4_3High, "3", InpCRT_M1_ClrLive, 2);
      }

      // M1 confirm line (blue) — label only "M1" at end
      if(m_lonConfirmed && m_confirmTouchT > 0 && m_confirmBarT > 0 && m_confirmM1Price > 0.0)
      {
         const datetime m1End = m_confirmBarT + 45 * 60; // +2700000 ms
         DrawTrend(CRT_M1_LON_M1, CRT_M1_LON_M1L,
                   m_confirmTouchT, m1End, m_confirmM1Price,
                   "", InpCRT_M1_ClrConfirm, 3);
         // Label at end
         if(ObjectFind(0, CRT_M1_LON_M1L) < 0)
         {
            ObjectCreate(0, CRT_M1_LON_M1L, OBJ_TEXT, 0, m1End, m_confirmM1Price);
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_HIDDEN, true);
            ObjectSetString(0, CRT_M1_LON_M1L, OBJPROP_FONT, "Arial");
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_FONTSIZE, 9);
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_ANCHOR, ANCHOR_LEFT);
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_ZORDER, 11);
            ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
         }
         ObjectMove(0, CRT_M1_LON_M1L, 0, m1End, m_confirmM1Price);
         ObjectSetString(0, CRT_M1_LON_M1L, OBJPROP_TEXT, "M1");
         ObjectSetInteger(0, CRT_M1_LON_M1L, OBJPROP_COLOR, InpCRT_M1_ClrConfirm);
      }
   }

   void LondonSession(const int biasDir, const int retDir)
   {
      // Sole bias source: Turtle Bias / Ret Bias
      const int side = LondonBiasSide(biasDir, retDir);
      if(side == 0)
      {
         ClearDrawObjects();
         LondonResetMarks();
         m_lonBarT = 0;
         m_lonBarHigh = 0.0;
         m_lonBarLow = 0.0;
         return;
      }

      BuildH4History();
      BuildM15History();
      LondonRebuildLadder(side);
      LondonDrawAll(side);
   }

   void LondonBreakSession() {}
   void NewYorkSession() {}

public:
   CCRTModelOne()
   {
      m_symbol = "";
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      m_h4N = 0;
      m_m15N = 0;
      LondonResetMarks();
   }

   // Bias/Ret Bias side: +1 bull → H4 lows; -1 bear → H4 highs; 0 → off.
   int LondonBiasSide(const int biasDir, const int retDir) const
   {
      if(biasDir > 0 || retDir > 0)
         return(1);
      if(biasDir < 0 || retDir < 0)
         return(-1);
      return(0);
   }

   void Init(const string symbol = "")
   {
      m_symbol = (symbol == "" ? _Symbol : symbol);
      m_lonBarT = 0;
      m_lonBarHigh = 0.0;
      m_lonBarLow = 0.0;
      LondonResetMarks();
      ClearDrawObjects();
   }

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
      ClearDrawObjects();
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

   datetime LondonConfirmTouchT() const { return(m_confirmTouchT); }
   double   LondonConfirmM1Price() const { return(m_confirmM1Price); }
   datetime LondonConfirmBarT() const { return(m_confirmBarT); }
};

#endif
//+------------------------------------------------------------------+
