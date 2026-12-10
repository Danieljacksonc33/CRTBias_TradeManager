//+------------------------------------------------------------------+
//| TurtleBiasEngine.mqh — restored prior wiring (pre-overlay mess)  |
//| TF: Weekly default / Monthly / Daily only.                       |
//| Labels: 1=C1, 2=last test, 3=forming.                            |
//+------------------------------------------------------------------+
#ifndef TURTLE_BIAS_ENGINE_MQH
#define TURTLE_BIAS_ENGINE_MQH

#include "TurtleTypes.mqh"
#include "Bias.mqh"

#define TURTLE_LBL_1 "CRT_TB_CANDLE_1"
#define TURTLE_LBL_2 "CRT_TB_CANDLE_2"
#define TURTLE_LBL_3 "CRT_TB_CANDLE_3"
#define TURTLE_DOL   "CRT_TB_DOL"
#define TURTLE_DOL2  "CRT_TB_DOL2"
#define TURTLE_DOL3  "CRT_TB_DOL3"
#define TURTLE_C150  "CRT_TB_C1_50"
#define TURTLE_SWEEP "CRT_TB_SWEEP"

class CTurtleBiasEngine
{
private:
   CBias           m_bias;
   datetime        m_lastBar;
   bool            m_seeded;
   ENUM_TIMEFRAMES m_tf;
   double          m_dol;          // DOL1 price
   datetime        m_dol_bar_t;    // bar that printed DOL1 extreme
   datetime        m_dol_c1_time;  // C1 time when DOL was last reset
   int             m_dol_side;     // +1 bull (high side), -1 bear (low side), 0 off
   double          m_dol2;         // DOL2 = next more-extreme closed W1
   datetime        m_dol2_bar_t;   // W1 bar that owns DOL2
   double          m_dol3;         // DOL3 = next more-extreme closed W1 after DOL2
   datetime        m_dol3_bar_t;   // W1 bar that owns DOL3
   bool            m_drawVisuals;  // CRT: false = scan-only (Words must not wipe chart)

   ENUM_TURTLE_BIAS_KIND KindFrom(const BiasType t) const
   {
      if(t == BIAS_RETRACEMENT_BULL) return(TURTLE_KIND_RET_BULL);
      if(t == BIAS_RETRACEMENT_BEAR) return(TURTLE_KIND_RET_BEAR);
      if(t == BIAS_BREAKOUT_BULL)    return(TURTLE_KIND_BO_BULL);
      if(t == BIAS_BREAKOUT_BEAR)    return(TURTLE_KIND_BO_BEAR);
      return(TURTLE_KIND_NONE);
   }

   void PlaceCandleLabel(const string name, const datetime t, const double price,
                         const string text, const color clr) const
   {
      if(t <= 0 || price <= 0.0)
      {
         ObjectDelete(0, name);
         return;
      }
      if(ObjectFind(0, name) < 0)
      {
         ObjectCreate(0, name, OBJ_TEXT, 0, t, price);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
         ObjectSetString(0, name, OBJPROP_FONT, "Arial Black");
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 14);
         ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LOWER);
      }
      ObjectMove(0, name, 0, t, price);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
   }

   void DrawCandleLabels(const string sym, const ENUM_TIMEFRAMES tf) const
   {
      const datetime t1 = m_bias.GetC1Time();
      const datetime t2 = m_bias.GetC2Time();
      const datetime t3 = (datetime)iTime(sym, tf, 0);

      double p1 = m_bias.GetHigh();
      double p2 = 0.0;
      double p3 = iHigh(sym, tf, 0);

      if(t2 > 0)
      {
         const int sh2 = iBarShift(sym, tf, t2, false);
         if(sh2 >= 0)
            p2 = iHigh(sym, tf, sh2);
      }
      if(t1 > 0)
      {
         const int sh1 = iBarShift(sym, tf, t1, false);
         if(sh1 >= 0)
            p1 = iHigh(sym, tf, sh1);
      }

      const double pad = SymbolInfoDouble(sym, SYMBOL_POINT) * 30.0;
      PlaceCandleLabel(TURTLE_LBL_1, t1, p1 + pad, "1", clrGold);
      // 2 only after 1 in time (never before C1)
      if(t2 > 0 && t1 > 0 && t2 > t1 && p2 > 0.0)
         PlaceCandleLabel(TURTLE_LBL_2, t2, p2 + pad, "2", clrDodgerBlue);
      else
         ObjectDelete(0, TURTLE_LBL_2);
      PlaceCandleLabel(TURTLE_LBL_3, t3, p3 + pad, "3", clrSilver);
   }

   void ClearCandleLabels() const
   {
      ObjectDelete(0, TURTLE_LBL_1);
      ObjectDelete(0, TURTLE_LBL_2);
      ObjectDelete(0, TURTLE_LBL_3);
   }

   void ClearDOL() const
   {
      ObjectDelete(0, TURTLE_DOL);
      ObjectDelete(0, TURTLE_DOL + "_LBL");
      ObjectDelete(0, TURTLE_DOL2);
      ObjectDelete(0, TURTLE_DOL2 + "_LBL");
      ObjectDelete(0, TURTLE_DOL3);
      ObjectDelete(0, TURTLE_DOL3 + "_LBL");
      ObjectDelete(0, "CRT_TB_DOL0");
      ObjectDelete(0, "CRT_TB_DOL0_LBL");
   }

   void ClearDOL2Only() const
   {
      ObjectDelete(0, TURTLE_DOL2);
      ObjectDelete(0, TURTLE_DOL2 + "_LBL");
   }

   void ClearDOL3Only() const
   {
      ObjectDelete(0, TURTLE_DOL3);
      ObjectDelete(0, TURTLE_DOL3 + "_LBL");
   }

   // Same ladder idea as Model One H4 1→2: next older closed W1 more extreme than DOL1.
   // Bull/high side → older weekly high > dol1; bear/low side → older weekly low < dol1.
   bool FindDOL2Weekly(const string sym, const datetime dol1BarT, const double dol1,
                       const int side, datetime &outT, double &outPx) const
   {
      outT = 0;
      outPx = 0.0;
      if(sym == "" || dol1BarT <= 0 || dol1 <= 0.0 || side == 0)
         return(false);

      SymbolSelect(sym, true);
      double dummy[];
      CopyClose(sym, PERIOD_W1, 0, 128, dummy);

      const int sec = PeriodSeconds(PERIOD_W1);
      if(sec <= 0)
         return(false);

      int prevSh = iBarShift(sym, PERIOD_W1, dol1BarT, false);
      if(prevSh < 0)
         prevSh = iBarShift(sym, PERIOD_W1, dol1BarT, true);
      if(prevSh < 0)
         return(false);

      const datetime prevOpen = iTime(sym, PERIOD_W1, prevSh);
      if(prevOpen <= 0)
         return(false);

      const int bars = iBars(sym, PERIOD_W1);
      const int lim = MathMin(bars - 1, 128);
      for(int sh = prevSh + 1; sh <= lim; sh++)
      {
         const datetime tOpen = iTime(sym, PERIOD_W1, sh);
         if(tOpen <= 0)
            continue;
         const datetime tClose = tOpen + (datetime)sec;
         if(tClose > prevOpen)
            continue;
         if(TimeCurrent() < tClose)
            continue; // forming week only

         if(side > 0)
         {
            const double hi = iHigh(sym, PERIOD_W1, sh);
            if(hi > dol1)
            {
               outT = tOpen;
               outPx = hi;
               return(true);
            }
         }
         else
         {
            const double lo = iLow(sym, PERIOD_W1, sh);
            if(lo < dol1)
            {
               outT = tOpen;
               outPx = lo;
               return(true);
            }
         }
      }
      return(false);
   }

   void ClearC150() const
   {
      ObjectDelete(0, TURTLE_C150);
      ObjectDelete(0, TURTLE_C150 + "_LBL");
   }

   void ClearSweep() const
   {
      ObjectDelete(0, TURTLE_SWEEP);
   }

   // Visual only — red line at held extreme: swept candle → C2.
   // Candle 2 is always the sweeper.
   void DrawSweep(const ENUM_TIMEFRAMES tf) const
   {
      if(!m_bias.HasSweep())
      {
         ClearSweep();
         return;
      }

      const datetime tSwept   = m_bias.GetSweepSweptTime();
      const datetime tSweeper = m_bias.GetC2Time(); // 2 is always the sweeper
      const double px = m_bias.GetSweepPrice();
      if(tSwept <= 0 || tSweeper <= 0 || px <= 0.0)
      {
         ClearSweep();
         return;
      }

      const int sec = (int)PeriodSeconds(tf);
      const datetime tEnd = tSweeper + (datetime)sec;

      if(ObjectFind(0, TURTLE_SWEEP) < 0)
      {
         ObjectCreate(0, TURTLE_SWEEP, OBJ_TREND, 0, tSwept, px, tEnd, px);
         ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_BACK, false);
      }
      ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_COLOR, clrRed);
      ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, TURTLE_SWEEP, OBJPROP_RAY_RIGHT, false);
      ObjectMove(0, TURTLE_SWEEP, 0, tSwept, px);
      ObjectMove(0, TURTLE_SWEEP, 1, tEnd, px);
   }

   // Visual only — C1 mid (50%). Does not change bias / ret / DOL logic.
   void DrawC150(const ENUM_TIMEFRAMES tf) const
   {
      if(!m_bias.HasC1())
      {
         ClearC150();
         return;
      }

      const datetime t0 = m_bias.GetC1Time();
      const double mid = m_bias.GetC1Mid();
      if(t0 <= 0 || mid <= 0.0)
      {
         ClearC150();
         return;
      }

      // Short segment on C1 only — label stays on C1 (not shifted onto later bars)
      const int sec = (int)PeriodSeconds(tf);
      const datetime tEnd = t0 + (datetime)sec;

      if(ObjectFind(0, TURTLE_C150) < 0)
      {
         ObjectCreate(0, TURTLE_C150, OBJ_TREND, 0, t0, mid, tEnd, mid);
         ObjectSetInteger(0, TURTLE_C150, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, TURTLE_C150, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, TURTLE_C150, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_C150, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, TURTLE_C150, OBJPROP_BACK, true);
         ObjectSetString(0, TURTLE_C150, OBJPROP_TEXT, "C1-50");
      }
      ObjectSetInteger(0, TURTLE_C150, OBJPROP_COLOR, clrGold);
      ObjectSetInteger(0, TURTLE_C150, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, TURTLE_C150, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, TURTLE_C150, OBJPROP_RAY_RIGHT, false);
      ObjectMove(0, TURTLE_C150, 0, t0, mid);
      ObjectMove(0, TURTLE_C150, 1, tEnd, mid);

      if(ObjectFind(0, TURTLE_C150 + "_LBL") < 0)
      {
         ObjectCreate(0, TURTLE_C150 + "_LBL", OBJ_TEXT, 0, t0, mid);
         ObjectSetInteger(0, TURTLE_C150 + "_LBL", OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_C150 + "_LBL", OBJPROP_HIDDEN, true);
         ObjectSetString(0, TURTLE_C150 + "_LBL", OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, TURTLE_C150 + "_LBL", OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, TURTLE_C150 + "_LBL", OBJPROP_ANCHOR, ANCHOR_LEFT);
      }
      ObjectMove(0, TURTLE_C150 + "_LBL", 0, t0, mid);
      ObjectSetInteger(0, TURTLE_C150 + "_LBL", OBJPROP_COLOR, clrGold);
      ObjectSetString(0, TURTLE_C150 + "_LBL", OBJPROP_TEXT, "C1-50");
   }

   bool DOLPriceTouches(const double hi, const double lo, const double level,
                        const int side) const
   {
      if(level <= 0.0 || side == 0 || hi <= 0.0 || lo <= 0.0)
         return(false);
      if(side > 0)
         return(hi >= level); // bull draw — tagged the high
      return(lo <= level);    // bear draw — tagged the low
   }

   // How far price has already reached from C1 (closed + forming).
   void DOLReachFromC1(const string sym, const ENUM_TIMEFRAMES tf,
                       const datetime c1t, const int side,
                       double &reach, datetime &reachBarT) const
   {
      reach = (side < 0) ? m_bias.GetLow() : m_bias.GetHigh();
      reachBarT = c1t;

      const int sh1 = iBarShift(sym, tf, c1t, false);
      if(sh1 < 0)
         return;

      // Closed bars + forming 0 (live wick can tag DOL1)
      for(int sh = sh1; sh >= 0; sh--)
      {
         if(side < 0)
         {
            const double lo = iLow(sym, tf, sh);
            if(lo > 0.0 && lo < reach)
            {
               reach = lo;
               reachBarT = (datetime)iTime(sym, tf, sh);
            }
         }
         else
         {
            const double hi = iHigh(sym, tf, sh);
            if(hi > 0.0 && hi > reach)
            {
               reach = hi;
               reachBarT = (datetime)iTime(sym, tf, sh);
            }
         }
      }
   }

   // London AdvanceTwoThreeFromOne: from current 1, push 2 and 3 further.
   void DOLAdvanceTwoThreeFromOne(const string sym, const int side)
   {
      m_dol2 = 0.0;
      m_dol2_bar_t = 0;
      m_dol3 = 0.0;
      m_dol3_bar_t = 0;
      if(side == 0 || m_dol <= 0.0 || m_dol_bar_t <= 0)
         return;

      if(!FindDOL2Weekly(sym, m_dol_bar_t, m_dol, side, m_dol2_bar_t, m_dol2))
      {
         m_dol2 = 0.0;
         m_dol2_bar_t = 0;
         return;
      }
      if(!FindDOL2Weekly(sym, m_dol2_bar_t, m_dol2, side, m_dol3_bar_t, m_dol3))
      {
         m_dol3 = 0.0;
         m_dol3_bar_t = 0;
      }
   }

   // London RotateMarks: fail/tap @1 → 2 becomes 1, 3 becomes 2, find new 3.
   void DOLRotateMarks(const string sym, const int side)
   {
      if(side == 0)
         return;

      if(m_dol2 <= 0.0 || m_dol2_bar_t <= 0)
      {
         m_dol = 0.0;
         m_dol_bar_t = 0;
         m_dol2 = 0.0;
         m_dol2_bar_t = 0;
         m_dol3 = 0.0;
         m_dol3_bar_t = 0;
         ClearDOL();
         return;
      }

      m_dol = m_dol2;
      m_dol_bar_t = m_dol2_bar_t;
      m_dol2 = m_dol3;
      m_dol2_bar_t = m_dol3_bar_t;
      m_dol3 = 0.0;
      m_dol3_bar_t = 0;

      DOLAdvanceTwoThreeFromOne(sym, side);
   }

   // True if any bias-TF bar AFTER the DOL1 bar has tapped the level (London "once tapped").
   bool DOLTouchedAfterBar(const string sym, const ENUM_TIMEFRAMES tf,
                           const datetime afterT, const double level,
                           const int side) const
   {
      if(afterT <= 0 || level <= 0.0 || side == 0)
         return(false);

      int shAfter = iBarShift(sym, tf, afterT, false);
      if(shAfter < 0)
         shAfter = iBarShift(sym, tf, afterT, true);
      if(shAfter < 0)
         return(false);

      for(int sh = shAfter - 1; sh >= 0; sh--)
      {
         const double hi = iHigh(sym, tf, sh);
         const double lo = iLow(sym, tf, sh);
         if(DOLPriceTouches(hi, lo, level, side))
            return(true);
      }
      return(false);
   }

   // Seed tip = C1 extreme / sweeper (kept). Move = London 1→2→3 rotate on tap.
   void UpdateDOL(const string sym, const ENUM_TIMEFRAMES tf)
   {
      const datetime c1t = m_bias.GetC1Time();
      const int side = m_bias.DolSide();

      if(side == 0 || c1t <= 0 || !m_bias.HasC1())
      {
         m_dol = 0.0;
         m_dol_bar_t = 0;
         m_dol_c1_time = 0;
         m_dol_side = 0;
         m_dol2 = 0.0;
         m_dol2_bar_t = 0;
         m_dol3 = 0.0;
         m_dol3_bar_t = 0;
         ClearDOL();
         return;
      }

      double reach = 0.0;
      datetime reachBarT = 0;
      DOLReachFromC1(sym, tf, c1t, side, reach, reachBarT);
      if(reach <= 0.0)
      {
         ClearDOL();
         return;
      }

      // Bear: DOL1 = C1 low;  if a later candle sweeps/breaks that low,  DOL1 = that candle's low.
      // Bull: DOL1 = C1 high; if a later candle sweeps/breaks that high, DOL1 = that candle's high.
      const bool reset = (c1t != m_dol_c1_time || side != m_dol_side);
      const bool deeper = (!reset && m_dol > 0.0 &&
                           ((side < 0 && reach < m_dol) || (side > 0 && reach > m_dol)));
      if(reset || deeper || m_dol <= 0.0)
      {
         m_dol_c1_time = c1t;
         m_dol_side = side;
         m_dol = reach;
         m_dol_bar_t = reachBarT;
         DOLAdvanceTwoThreeFromOne(sym, side);
      }

      // London move: tap @1 → 2→1, 3→2, new 3 (only bars after the DOL1 candle count).
      int guard = 0;
      while(guard++ < 64 &&
            m_dol > 0.0 && m_dol_bar_t > 0 &&
            m_dol2 > 0.0 && m_dol2_bar_t > 0 &&
            DOLTouchedAfterBar(sym, tf, m_dol_bar_t, m_dol, side))
      {
         DOLRotateMarks(sym, side);
      }

      if(m_dol2 <= 0.0)
         ClearDOL2Only();
      if(m_dol3 <= 0.0)
         ClearDOL3Only();

      DrawDOL(sym, tf);
      DrawDOL2(sym);
      DrawDOL3(sym);
   }

   void DrawDOL(const string sym, const ENUM_TIMEFRAMES tf) const
   {
      if(m_dol <= 0.0 || m_dol_bar_t <= 0)
      {
         ClearDOL();
         return;
      }

      const datetime t0 = m_dol_bar_t;
      // Prefer W1 stub length when DOL1 sits on a weekly bar (after promote).
      int sec = PeriodSeconds(PERIOD_W1);
      const int wsh = iBarShift(sym, PERIOD_W1, t0, true);
      if(wsh < 0 || iTime(sym, PERIOD_W1, wsh) != t0)
         sec = (int)PeriodSeconds(tf);
      if(sec <= 0)
         sec = (int)PeriodSeconds(tf);

      const datetime tEnd = t0 + (datetime)sec;
      const color clr = (m_dol_side < 0 ? clrOrangeRed : clrLime);
      if(ObjectFind(0, TURTLE_DOL) < 0)
      {
         ObjectCreate(0, TURTLE_DOL, OBJ_TREND, 0, t0, m_dol, tEnd, m_dol);
         ObjectSetInteger(0, TURTLE_DOL, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, TURTLE_DOL, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, TURTLE_DOL, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, TURTLE_DOL, OBJPROP_BACK, true);
         ObjectSetString(0, TURTLE_DOL, OBJPROP_TEXT, "DOL1");
      }
      ObjectSetInteger(0, TURTLE_DOL, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, TURTLE_DOL, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, TURTLE_DOL, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, TURTLE_DOL, OBJPROP_RAY_RIGHT, false);
      ObjectMove(0, TURTLE_DOL, 0, t0, m_dol);
      ObjectMove(0, TURTLE_DOL, 1, tEnd, m_dol);

      if(ObjectFind(0, TURTLE_DOL + "_LBL") < 0)
      {
         ObjectCreate(0, TURTLE_DOL + "_LBL", OBJ_TEXT, 0, tEnd, m_dol);
         ObjectSetInteger(0, TURTLE_DOL + "_LBL", OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL + "_LBL", OBJPROP_HIDDEN, true);
         ObjectSetString(0, TURTLE_DOL + "_LBL", OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, TURTLE_DOL + "_LBL", OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, TURTLE_DOL + "_LBL", OBJPROP_ANCHOR, ANCHOR_LEFT);
      }
      ObjectMove(0, TURTLE_DOL + "_LBL", 0, tEnd, m_dol);
      ObjectSetInteger(0, TURTLE_DOL + "_LBL", OBJPROP_COLOR, clr);
      ObjectSetString(0, TURTLE_DOL + "_LBL", OBJPROP_TEXT, "DOL1");
   }

   void DrawDOL2(const string sym) const
   {
      if(m_dol2 <= 0.0 || m_dol2_bar_t <= 0 || m_dol_side == 0)
      {
         ClearDOL2Only();
         return;
      }

      const int sec = PeriodSeconds(PERIOD_W1);
      if(sec <= 0)
      {
         ClearDOL2Only();
         return;
      }

      const datetime t0 = m_dol2_bar_t;
      const datetime tEnd = t0 + (datetime)sec;
      const color clr = (m_dol_side < 0 ? clrOrangeRed : clrLime);

      if(ObjectFind(0, TURTLE_DOL2) < 0)
      {
         ObjectCreate(0, TURTLE_DOL2, OBJ_TREND, 0, t0, m_dol2, tEnd, m_dol2);
         ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_BACK, true);
         ObjectSetString(0, TURTLE_DOL2, OBJPROP_TEXT, "DOL2");
      }
      ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, TURTLE_DOL2, OBJPROP_RAY_RIGHT, false);
      ObjectMove(0, TURTLE_DOL2, 0, t0, m_dol2);
      ObjectMove(0, TURTLE_DOL2, 1, tEnd, m_dol2);

      if(ObjectFind(0, TURTLE_DOL2 + "_LBL") < 0)
      {
         ObjectCreate(0, TURTLE_DOL2 + "_LBL", OBJ_TEXT, 0, tEnd, m_dol2);
         ObjectSetInteger(0, TURTLE_DOL2 + "_LBL", OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL2 + "_LBL", OBJPROP_HIDDEN, true);
         ObjectSetString(0, TURTLE_DOL2 + "_LBL", OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, TURTLE_DOL2 + "_LBL", OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, TURTLE_DOL2 + "_LBL", OBJPROP_ANCHOR, ANCHOR_LEFT);
      }
      ObjectMove(0, TURTLE_DOL2 + "_LBL", 0, tEnd, m_dol2);
      ObjectSetInteger(0, TURTLE_DOL2 + "_LBL", OBJPROP_COLOR, clr);
      ObjectSetString(0, TURTLE_DOL2 + "_LBL", OBJPROP_TEXT, "DOL2");
   }

   void DrawDOL3(const string sym) const
   {
      if(m_dol3 <= 0.0 || m_dol3_bar_t <= 0 || m_dol_side == 0)
      {
         ClearDOL3Only();
         return;
      }

      const int sec = PeriodSeconds(PERIOD_W1);
      if(sec <= 0)
      {
         ClearDOL3Only();
         return;
      }

      const datetime t0 = m_dol3_bar_t;
      const datetime tEnd = t0 + (datetime)sec;
      const color clr = (m_dol_side < 0 ? clrOrangeRed : clrLime);

      if(ObjectFind(0, TURTLE_DOL3) < 0)
      {
         ObjectCreate(0, TURTLE_DOL3, OBJ_TREND, 0, t0, m_dol3, tEnd, m_dol3);
         ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_BACK, true);
         ObjectSetString(0, TURTLE_DOL3, OBJPROP_TEXT, "DOL3");
      }
      ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, TURTLE_DOL3, OBJPROP_RAY_RIGHT, false);
      ObjectMove(0, TURTLE_DOL3, 0, t0, m_dol3);
      ObjectMove(0, TURTLE_DOL3, 1, tEnd, m_dol3);

      if(ObjectFind(0, TURTLE_DOL3 + "_LBL") < 0)
      {
         ObjectCreate(0, TURTLE_DOL3 + "_LBL", OBJ_TEXT, 0, tEnd, m_dol3);
         ObjectSetInteger(0, TURTLE_DOL3 + "_LBL", OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TURTLE_DOL3 + "_LBL", OBJPROP_HIDDEN, true);
         ObjectSetString(0, TURTLE_DOL3 + "_LBL", OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, TURTLE_DOL3 + "_LBL", OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, TURTLE_DOL3 + "_LBL", OBJPROP_ANCHOR, ANCHOR_LEFT);
      }
      ObjectMove(0, TURTLE_DOL3 + "_LBL", 0, tEnd, m_dol3);
      ObjectSetInteger(0, TURTLE_DOL3 + "_LBL", OBJPROP_COLOR, clr);
      ObjectSetString(0, TURTLE_DOL3 + "_LBL", OBJPROP_TEXT, "DOL3");
   }

   void SyncCtx(STurtleContext &ctx)
   {
      ctx.crtHigh = m_bias.GetHigh();
      ctx.crtLow  = m_bias.GetLow();

      // Bias = breakout only; Ret = retracement only (not both)
      const BiasType t = m_bias.GetBias();
      ctx.biasKind = KindFrom(t);
      ctx.bias     = TURTLE_BIAS_NONE;
      ctx.retKind  = TURTLE_KIND_NONE;

      if(t == BIAS_BREAKOUT_BULL)
      {
         ctx.bias = TURTLE_BIAS_BUY;
         ctx.comment = "Bias BO_BULL";
      }
      else if(t == BIAS_BREAKOUT_BEAR)
      {
         ctx.bias = TURTLE_BIAS_SELL;
         ctx.comment = "Bias BO_BEAR";
      }
      else if(t == BIAS_RETRACEMENT_BULL)
      {
         ctx.retKind = TURTLE_KIND_RET_BULL;
         ctx.comment = "Ret BULL";
      }
      else if(t == BIAS_RETRACEMENT_BEAR)
      {
         ctx.retKind = TURTLE_KIND_RET_BEAR;
         ctx.comment = "Ret BEAR";
      }
      else
         ctx.comment = "Bias NONE";

      if(m_bias.HasBias())
      {
         if(ctx.state == TURTLE_STATE_IDLE)
            ctx.state = TURTLE_STATE_BIAS;
      }
      else if(ctx.state == TURTLE_STATE_BIAS)
         ctx.state = TURTLE_STATE_IDLE;
   }

   // Sweeper vs EVERY prior candle inside C1 (not only the immediate previous).
   // Nearest matching reference wins.
   void ApplyInternalCRT(const string sym, const ENUM_TIMEFRAMES tf, const int shSweeper)
   {
      // Mid gate, or waiting after Ret→50 (inner extreme sweep — mirrored)
      if(!m_bias.MidReached() && !m_bias.AwaitAfter50())
         return;
      const datetime c1t = m_bias.GetC1Time();
      if(c1t <= 0 || shSweeper < 0)
         return;

      const datetime tS = (datetime)iTime(sym, tf, shSweeper);
      if(tS == 0 || tS == c1t)
         return;

      const int sh1 = iBarShift(sym, tf, c1t, false);
      if(sh1 < 0 || shSweeper >= sh1)
         return;

      const double o = iOpen(sym, tf, shSweeper);
      const double h = iHigh(sym, tf, shSweeper);
      const double l = iLow(sym, tf, shSweeper);
      const double c = iClose(sym, tf, shSweeper);

      // Prior bars after C1, then C1 itself; nearest match wins
      for(int ref = shSweeper + 1; ref <= sh1; ref++)
      {
         if(m_bias.TryInternalCRTAgainst(o, h, l, c, tS,
                                         iHigh(sym, tf, ref),
                                         iLow(sym, tf, ref),
                                         iClose(sym, tf, ref),
                                         (datetime)iTime(sym, tf, ref)))
            break;
      }
   }

   void ReplayClosed(const string sym, const ENUM_TIMEFRAMES tf)
   {
      int lookback = 52;
      if(tf == PERIOD_MN1)
         lookback = 24;
      else if(tf == PERIOD_D1)
         lookback = 120;

      const int bars = Bars(sym, tf);
      int start = lookback;
      if(start > bars - 1)
         start = bars - 1;
      if(start < 2)
         start = 2;

      const datetime tStart = (datetime)iTime(sym, tf, start);
      m_bias.Init(iOpen(sym, tf, start),
                  iHigh(sym, tf, start),
                  iLow(sym, tf, start),
                  iClose(sym, tf, start),
                  tStart);
      for(int sh = start - 1; sh >= 1; sh--)
      {
         const datetime t = (datetime)iTime(sym, tf, sh);
         m_bias.Update(iOpen(sym, tf, sh),
                       iHigh(sym, tf, sh),
                       iLow(sym, tf, sh),
                       iClose(sym, tf, sh),
                       t,
                       iHigh(sym, tf, sh + 1),
                       iLow(sym, tf, sh + 1));
         ApplyInternalCRT(sym, tf, sh);
      }
      m_lastBar = (datetime)iTime(sym, tf, 1);
   }

public:
   CTurtleBiasEngine()
   {
      m_lastBar = 0;
      m_seeded  = false;
      m_tf      = PERIOD_W1;
      m_dol = 0.0;
      m_dol_bar_t = 0;
      m_dol_c1_time = 0;
      m_dol_side = 0;
      m_dol2 = 0.0;
      m_dol2_bar_t = 0;
      m_dol3 = 0.0;
      m_dol3_bar_t = 0;
      m_drawVisuals = true;
   }

   // CRT journal/sheet Words(): compute Bias/Ret without touching chart objects.
   void SetDrawVisuals(const bool on) { m_drawVisuals = on; }

   void Init()
   {
      m_lastBar = 0;
      m_seeded  = false;
      m_tf      = PERIOD_W1;
      m_dol = 0.0;
      m_dol_bar_t = 0;
      m_dol_c1_time = 0;
      m_dol_side = 0;
      m_dol2 = 0.0;
      m_dol2_bar_t = 0;
      m_dol3 = 0.0;
      m_dol3_bar_t = 0;
      if(m_drawVisuals)
      {
         ClearCandleLabels();
         ClearDOL();
         ClearC150();
      }
   }

   bool Update(STurtleContext &ctx)
   {
      const string sym = (ctx.symbol == "" ? _Symbol : ctx.symbol);
      const ENUM_TIMEFRAMES tf = TurtleBiasTfNormalize(ctx.biasTf);
      ctx.biasTf = tf;

      if(m_seeded && tf != m_tf)
      {
         m_seeded = false;
         m_lastBar = 0;
      }
      m_tf = tf;

      if(Bars(sym, tf) < 3)
      {
         SyncCtx(ctx);
         return(false);
      }

      if(!m_seeded)
      {
         ReplayClosed(sym, tf);
         m_seeded = true;
         if(m_bias.HasBias())
            ctx.biasTime = m_lastBar;
      }

      // Bias / ret transitions: CLOSED bar 1 only. Forming bar 0 must never
      // drive Update (iClose(...,0) tracks the live bid and would fake a close).
      const datetime t0 = (datetime)iTime(sym, tf, 0);
      const datetime t1 = (datetime)iTime(sym, tf, 1);
      if(t1 != 0 && t0 != 0 && t1 != t0 && t1 != m_lastBar)
      {
         const BiasType before = m_bias.GetBias();
         m_bias.Update(iOpen(sym, tf, 1),
                       iHigh(sym, tf, 1),
                       iLow(sym, tf, 1),
                       iClose(sym, tf, 1),
                       t1,
                       iHigh(sym, tf, 2),
                       iLow(sym, tf, 2));
         ApplyInternalCRT(sym, tf, 1);
         m_lastBar = t1;

         const BiasType after = m_bias.GetBias();
         if(after != before &&
            (after == BIAS_RETRACEMENT_BULL || after == BIAS_RETRACEMENT_BEAR))
         {
            Print("Turtle RET on CLOSED ", EnumToString(tf), " bar ",
                  TimeToString(t1, TIME_DATE|TIME_MINUTES),
                  " → ", (after == BIAS_RETRACEMENT_BULL ? "RET_BULL" : "RET_BEAR"),
                  " | forming bar is ", TimeToString(t0, TIME_DATE|TIME_MINUTES));
         }

         if(m_bias.HasBias())
            ctx.biasTime = t1;
      }

      // Live: body/break with Bias → origin; Ret/BO into 50 → wait (mirrored)
      {
         const double bid = SymbolInfoDouble(sym, SYMBOL_BID);
         const double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
         m_bias.ApplyLiveRules(bid, ask, iHigh(sym, tf, 0), iLow(sym, tf, 0));
      }

      SyncCtx(ctx);
      if(m_drawVisuals)
      {
         DrawCandleLabels(sym, tf);
         UpdateDOL(sym, tf);
         DrawC150(tf);
         DrawSweep(tf);
      }
      return(m_bias.HasBias());
   }

   void Deinit()
   {
      if(!m_drawVisuals)
         return;
      ClearCandleLabels();
      ClearDOL();
      ClearC150();
      ClearSweep();
   }
};

#endif
//+------------------------------------------------------------------+
