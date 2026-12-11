//+------------------------------------------------------------------+
//| CRT_Entry.mqh — CISD entry. Both directions.                     |
//| CISD + confirm form on LTF INSIDE the HTF sweeper window.        |
//| After sweeper closes: retest entry (Model 1A + Model 1B).        |
//| Model 1A/1B share entry; SL differs (CISD vs sweeper extreme).   |
//| Buy: wick>body → entry=body top, SL1A=CISD low; else entry=CISD  |
//| high, SL1A=body bottom (bull open / bear close). SL1B=sweeper low|
//| Sell mirrored. Take only if M1B ≥1:3 to TP2. M1A 1:4R before mid|
//| → BE both. Mid: M1A≥1:4 → SwingTrail (no bank); else TP1 50%+BE.|
//| M1A SL + M1B live: at 1:2.5R lock SL→1:2R → TP2.                 |
//| CISD ≥M15: H3/H4/H6→15m only; D1→H4 (H1 fallback).               |
//+------------------------------------------------------------------+
#ifndef CRT_ENTRY_MQH
#define CRT_ENTRY_MQH

#include "CRT_Risk.mqh"

#define CRT_ENTRY_MAX 512

struct SCRTEntrySlot
{
   string          symbol;
   ENUM_TIMEFRAMES biasTf;
   ENUM_TIMEFRAMES cisdTf;
   ENUM_CRT_BIAS   bias;
   datetime        confirmTime;
   double          crtHigh;
   double          crtLow;
   double          sweeperHigh;
   double          sweeperLow;
   double          edge;
   double          sl;         // Model 1A stop
   double          slB;        // Model 1B stop (sweeper extreme)
   double          touchTop;
   double          touchBot;
   datetime        cisdTime;
   datetime        probed;
   double          cisdHigh;
   double          cisdLow;
   double          cisdOpen;
   double          cisdClose;
   bool            cisdClosed;
   bool            ready;
   double          entry;      // Model 1A + 1B shared entry
   datetime        passTime;
   datetime        retestTime; // first touch of entry after sweeper close
   bool            played;
   bool            tagged;
   bool            taken;
   double          fillPrice; // live fill (BE after TP1)
   bool            tp1Done;   // TP1 banked (50%) + SL→entry
   datetime        tp1Time;   // when TP1 banked (BE SL arms from here)
   bool            earlyBe;   // M1A hit 1:4R before mid → both SL→entry
   bool            midTrail;  // mid hit with M1A ≥1:4 — trail, no 50% bank
   bool            m1aSlHit;  // Model 1A stopped; M1B may still be live
   bool            m1bLockDone; // M1B SL locked to 1:2 after 1:2.5R
   datetime        orderTry;
   bool            logged;
   bool            sheetSent;
   bool            missedSent;
   datetime        sheetTry;
   bool            seen;
   bool            xmlDone;   // TP or fail already written to XML journal
   string          keyName;   // key level that formed the CRT (FVG/S/R/…)
};

// Friday 12:00 Central through Sunday 21:00 Central. Buy and sell use the same gate.
// Central is CST (UTC-6) or CDT (UTC-5) on the America/Chicago clock.
datetime CRT_CalTime(const int year, const int mon, const int day, const int hour)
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

int CRT_NthSunday(const int year, const int mon, const int n)
{
   MqlDateTime first;
   TimeToStruct(CRT_CalTime(year, mon, 1, 0), first);
   int day = 1 + ((7 - first.day_of_week) % 7);
   day += 7 * (n - 1);
   return(day);
}

bool CRT_CentralIsDaylight(const datetime utc)
{
   MqlDateTime g;
   TimeToStruct(utc, g);
   const datetime startUtc = CRT_CalTime(g.year, 3, CRT_NthSunday(g.year, 3, 2), 8);
   const datetime endUtc = CRT_CalTime(g.year, 11, CRT_NthSunday(g.year, 11, 1), 7);
   return(utc >= startUtc && utc < endUtc);
}

datetime CRT_BrokerToUtc(const datetime brokerTime)
{
   return(brokerTime - (TimeCurrent() - TimeGMT()));
}

bool CRT_CentralClosedAtUtc(const datetime utc)
{
   const int off = CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600;
   MqlDateTime c;
   TimeToStruct(utc + off, c);
   if(c.day_of_week == 5 && c.hour >= 12)
      return(true);
   if(c.day_of_week == 6)
      return(true);
   if(c.day_of_week == 0 && c.hour < 21)
      return(true);
   return(false);
}

bool CRT_WeekendClosed()
{
   return(CRT_CentralClosedAtUtc(TimeGMT()));
}

// Hard blackout: 15:30–17:30 America/Chicago (CST/CDT).
// Inclusive of 3:30 PM and 5:30 PM Central. Buy and sell — no new CRT entries.
bool CRT_SpreadBlackoutAtUtc(const datetime utc)
{
   const int off = CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600;
   MqlDateTime c;
   TimeToStruct(utc + off, c);
   const int hm = c.hour * 60 + c.min;
   return(hm >= (15 * 60 + 30) && hm <= (17 * 60 + 30));
}

bool CRT_SpreadBlackout()
{
   return(CRT_SpreadBlackoutAtUtc(TimeGMT()));
}

// Spread is good when it is smaller than the stop. Buy and sell use the same test.
bool CRT_SpreadGood(const string symbol, const double entry, const double sl)
{
   const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask < bid)
      return(false);
   const double risk = MathAbs(entry - sl);
   if(risk <= 0.0)
      return(false);
   return((ask - bid) < risk);
}

bool CRT_SpanIsOpen(const datetime brokerOpen, const datetime brokerEnd)
{
   if(brokerEnd <= brokerOpen)
      return(false);
   if(CRT_CentralClosedAtUtc(CRT_BrokerToUtc(brokerOpen)))
      return(false);
   if(CRT_CentralClosedAtUtc(CRT_BrokerToUtc(brokerEnd - 1)))
      return(false);
   return(true);
}

#define CRT_TRADE_MAGIC 880011

// Defined in CRT_News.mqh (included from CRT_Objects after this file).
bool CRT_NewsBlocksTake(const string symbol);

bool CRT_IsExecutionHost()
{
   if((bool)MQLInfoInteger(MQL_TESTER))
      return(true);
   return((bool)TerminalInfoInteger(TERMINAL_VPS));
}

// Risk $ targets: CRT_Risk.mqh (InitialDeposit brackets). Do not use balance here.

double CRT_NormalizeLots(const string symbol, double lots)
{
   double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   const double minL = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   const double maxL = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0)
      step = 0.01;

   double out = MathFloor(lots / step + 0.0000001) * step;
   if(out < minL)
      out = 0.0;
   if(out > maxL)
      out = maxL;

   int lotDigits = 0;
   double probe = step;
   while(lotDigits < 8 && MathAbs(probe - MathRound(probe)) > 1.0e-8)
   {
      probe *= 10.0;
      lotDigits++;
   }
   return(NormalizeDouble(out, lotDigits));
}

bool CRT_CalcLotsRisk(const string symbol, const bool isBuy,
                      const double entryPrice, const double slPrice,
                      const double riskMoneyWanted,
                      double &lotsOut, double &riskMoneyOut)
{
   lotsOut = 0.0;
   riskMoneyOut = 0.0;
   if(entryPrice <= 0.0 || slPrice <= 0.0)
      return(false);

   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(MathAbs(entryPrice - slPrice) < point * 2.0)
      return(false);

   // Allocated $ risk only — never clamp to balance/equity (InitialDeposit is the ref).
   double riskMoney = riskMoneyWanted;
   if(riskMoney <= 0.0)
      riskMoney = CRT_RiskPerEntry();
   if(riskMoney <= 0.0)
      return(false);

   const ENUM_ORDER_TYPE orderType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double lossPerLot = 0.0;
   if(!OrderCalcProfit(orderType, symbol, 1.0, entryPrice, slPrice, lossPerLot))
      return(false);
   lossPerLot = MathAbs(lossPerLot);
   if(lossPerLot <= 0.0)
      return(false);

   double lots = CRT_NormalizeLots(symbol, riskMoney / lossPerLot);
   const double minLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   if(lots < minLot)
      return(false);

   double actualLoss = 0.0;
   if(!OrderCalcProfit(orderType, symbol, lots, entryPrice, slPrice, actualLoss))
      return(false);
   actualLoss = MathAbs(actualLoss);
   if(actualLoss <= 0.0 || actualLoss > riskMoney + 0.01)
      return(false);

   lotsOut = lots;
   riskMoneyOut = actualLoss;
   return(true);
}

bool CRT_CalcLots(const string symbol, const bool isBuy,
                  const double entryPrice, const double slPrice,
                  double &lotsOut, double &riskMoneyOut)
{
   // One leg = RiskPerEntry (TotalRisk / 2).
   return(CRT_CalcLotsRisk(symbol, isBuy, entryPrice, slPrice,
                           CRT_RiskPerEntry(), lotsOut, riskMoneyOut));
}

// Standard pip: 5/3-digit brokers use 10*point; else 1 point.
double CRT_PipSize(const string symbol)
{
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return(0.0);
   const int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(digits == 3 || digits == 5)
      return(point * 10.0);
   return(point);
}

double CRT_NormPx(const string symbol, const double price)
{
   if(price <= 0.0)
      return(0.0);
   const double tick = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   const int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double out = price;
   if(tick > 0.0)
      out = MathRound(price / tick) * tick;
   return(NormalizeDouble(out, digits));
}

bool CRT_SymbolHasPosition(const string symbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
         continue;
      return(true);
   }
   return(false);
}

bool CRT_FindCrtPosition(const string symbol, ulong &ticket, double &volume,
                         double &openPrice, double &sl, double &tp)
{
   ticket = 0;
   volume = 0.0;
   openPrice = 0.0;
   sl = 0.0;
   tp = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
         continue;
      ticket = t;
      volume = PositionGetDouble(POSITION_VOLUME);
      openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      sl = PositionGetDouble(POSITION_SL);
      tp = PositionGetDouble(POSITION_TP);
      return(true);
   }
   return(false);
}

// Close half the CRT position (lot-step safe). Returns closed volume.
double CRT_CloseHalfPosition(const string symbol, const ulong ticket, const double volume)
{
   if(ticket == 0 || volume <= 0.0)
      return(0.0);
   const double minL = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   const double step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(minL <= 0.0 || step <= 0.0)
      return(0.0);

   double half = CRT_NormalizeLots(symbol, volume * 0.5);
   // Need leftovers >= min lot when possible; else close min lot as the bank.
   if(half < minL)
      half = minL;
   if(volume - half < minL - 1.0e-8)
   {
      // Cannot leave a valid runner — skip partial (full size runs to TP2).
      if(volume < minL * 2.0 - 1.0e-8)
         return(0.0);
      half = CRT_NormalizeLots(symbol, volume - minL);
      if(half < minL)
         return(0.0);
   }

   g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
   g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
   g_cf_trade.SetTypeFillingBySymbol(symbol);
   if(!g_cf_trade.PositionClosePartial(ticket, half))
   {
      Print("CRT TP1 — partial close failed ", symbol, " ret=",
            g_cf_trade.ResultRetcode(), " ", g_cf_trade.ResultRetcodeDescription());
      return(0.0);
   }
   return(half);
}

#include "CRT_Setup.mqh"

class CCRTEntry
{
private:
   SCRTEntrySlot   m_slot[CRT_ENTRY_MAX];
   int             m_count;
   datetime        m_biasBar[8]; // H3+ only
   datetime        m_lastCheck;
   bool            m_chartVisualsOn; // edge-trigger residue clear (no per-tick blink)
   string          m_cisdPaintSig;   // only rebuild CISD marks when best slot changes
   CCRTSetup       m_setup;

   ENUM_TIMEFRAMES BiasTfAt(const int index) const
   {
      // H3 and higher only — no H2 / H1 CRT.
      switch(index)
      {
         case 0: return(PERIOD_MN1);
         case 1: return(PERIOD_W1);
         case 2: return(PERIOD_D1);
         case 3: return(PERIOD_H12);
         case 4: return(PERIOD_H8);
         case 5: return(PERIOD_H6);
         case 6: return(PERIOD_H4);
         case 7: return(PERIOD_H3);
      }
      return(PERIOD_CURRENT);
   }

   // CISD confirm TF floor: never below M15.
   ENUM_TIMEFRAMES CisdFloorM15(const ENUM_TIMEFRAMES tf) const
   {
      if(tf == PERIOD_CURRENT)
         return(PERIOD_M15);
      if(PeriodSeconds(tf) > 0 && PeriodSeconds(tf) < PeriodSeconds(PERIOD_M15))
         return(PERIOD_M15);
      return(tf);
   }

   // Compat name — same as CisdFloorM15.
   ENUM_TIMEFRAMES CisdFloorM5(const ENUM_TIMEFRAMES tf) const
   {
      return(CisdFloorM15(tf));
   }

   bool CisdTfAllowed(const ENUM_TIMEFRAMES tf) const
   {
      return(tf != PERIOD_CURRENT &&
             PeriodSeconds(tf) >= PeriodSeconds(PERIOD_M15));
   }

   // Dual-leg RR comment helpers (journal only — does not change trade logic).
   string Tp1DualComment(const SCRTEntrySlot &s) const
   {
      const double entry = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
      const double mid = MidRange(s);
      return(CRT_XmlDualTp1Comment(entry, s.sl, s.slB, mid));
   }

   string FullTpDualComment(const SCRTEntrySlot &s, const bool hadTp1) const
   {
      const double entry = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
      return(CRT_XmlDualFullTpComment(entry, s.sl, s.slB, TpFull(s), hadTp1));
   }

   // Outcome when runner dies at BE after TP1 (not SL).
   string BeDualOutcome(const SCRTEntrySlot &s) const
   {
      const double entry = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
      return(CRT_XmlDualBeOutcome(entry, s.sl, s.slB, MidRange(s)));
   }

   ENUM_TIMEFRAMES CisdTf(const ENUM_TIMEFRAMES biasTf) const
   {
      // Primary CISD TF — all ≥ M15. D1→H4; H3/H4/H6→15m.
      ENUM_TIMEFRAMES tf = PERIOD_CURRENT;
      if(biasTf == PERIOD_MN1) tf = PERIOD_H4;
      else if(biasTf == PERIOD_W1)  tf = PERIOD_H1;
      else if(biasTf == PERIOD_D1)  tf = PERIOD_H4;
      else if(biasTf == PERIOD_H12) tf = PERIOD_M15;
      else if(biasTf == PERIOD_H8)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H6)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H4)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H3)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H2)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H1)  tf = PERIOD_M15;
      return(CisdFloorM15(tf));
   }

   // Primary + fallback (≥ M15). Primary first; fallback only if none.
   // H3/H4/H6: no fallback. D1: H4 primary, H1 fallback.
   int CisdTfList(const ENUM_TIMEFRAMES biasTf, ENUM_TIMEFRAMES &out[]) const
   {
      ArrayResize(out, 0);
      const ENUM_TIMEFRAMES primary = CisdTf(biasTf);
      if(primary == PERIOD_CURRENT)
         return(0);

      ENUM_TIMEFRAMES secondary = PERIOD_CURRENT;
      if(biasTf == PERIOD_MN1) secondary = PERIOD_H1;
      else if(biasTf == PERIOD_W1)  secondary = PERIOD_M15;
      else if(biasTf == PERIOD_D1)  secondary = PERIOD_H1;   // D1: H4 → H1
      else if(biasTf == PERIOD_H12) secondary = PERIOD_M30;
      else if(biasTf == PERIOD_H8)  secondary = PERIOD_M30;
      // H6 / H4 / H3 — no fallback
      else if(biasTf == PERIOD_H2)  secondary = PERIOD_M30;
      else if(biasTf == PERIOD_H1)  secondary = PERIOD_M30;

      if(secondary != PERIOD_CURRENT)
         secondary = CisdFloorM15(secondary);

      ArrayResize(out, 1);
      out[0] = primary;
      if(secondary != PERIOD_CURRENT && secondary != primary)
      {
         ArrayResize(out, 2);
         out[1] = secondary;
      }
      return(ArraySize(out));
   }

   string TfSpoken(const ENUM_TIMEFRAMES tf) const
   {
      if(tf == PERIOD_MN1) return("MN");
      if(tf == PERIOD_W1)  return("W");
      if(tf == PERIOD_D1)  return("D");
      if(tf == PERIOD_H12) return("12hr");
      if(tf == PERIOD_H8)  return("8hr");
      if(tf == PERIOD_H6)  return("6hr");
      if(tf == PERIOD_H4)  return("4hr");
      if(tf == PERIOD_H3)  return("3hr");
      if(tf == PERIOD_H2)  return("2hr");
      if(tf == PERIOD_H1)  return("1hr");
      if(tf == PERIOD_M30) return("30m");
      if(tf == PERIOD_M15) return("15m");
      if(tf == PERIOD_M5)  return("5m");
      if(tf == PERIOD_M3)  return("3m");
      if(tf == PERIOD_M1)  return("1m");
      return(TfName(tf));
   }

   double MidRange(const SCRTEntrySlot &s) const
   {
      if(s.crtHigh <= s.crtLow)
         return(0.0);
      return((s.crtHigh + s.crtLow) * 0.5);
   }

   double TpFull(const SCRTEntrySlot &s) const
   {
      if(s.bias == CRT_BULLISH)
         return(s.crtHigh);
      if(s.bias == CRT_BEARISH)
         return(s.crtLow);
      return(0.0);
   }

   // Legacy CISD extreme (used only as fallback before Model 1 levels lock).
   double BreakLevel(const SCRTEntrySlot &s) const
   {
      if(s.bias == CRT_BULLISH)
         return(s.cisdHigh);
      if(s.bias == CRT_BEARISH)
         return(s.cisdLow);
      return(0.0);
   }

   bool Model1LegOk(const SCRTEntrySlot &s, const double slPx, const double tp) const
   {
      if(s.entry <= 0.0 || slPx <= 0.0 || tp <= 0.0)
         return(false);
      if(s.bias == CRT_BULLISH)
         return(slPx < s.entry && tp > s.entry);
      if(s.bias == CRT_BEARISH)
         return(slPx > s.entry && tp < s.entry);
      return(false);
   }

   // Setup-level SL is the wider stop (1B). 1A can stop out while 1B still valid.
   double Model1WiderSl(const SCRTEntrySlot &s) const
   {
      if(s.sl > 0.0 && s.slB > 0.0)
      {
         if(s.bias == CRT_BULLISH)
            return(MathMin(s.sl, s.slB));
         if(s.bias == CRT_BEARISH)
            return(MathMax(s.sl, s.slB));
      }
      if(s.slB > 0.0)
         return(s.slB);
      return(s.sl);
   }

   // Tighter stop = Model 1A (hit first). Buy: higher SL; sell: lower SL.
   double Model1TighterSl(const SCRTEntrySlot &s) const
   {
      if(s.sl > 0.0 && s.slB > 0.0)
      {
         if(s.bias == CRT_BULLISH)
            return(MathMax(s.sl, s.slB));
         if(s.bias == CRT_BEARISH)
            return(MathMin(s.sl, s.slB));
      }
      return(s.sl);
   }

   bool Model1BothOk(const SCRTEntrySlot &s, const double tp) const
   {
      return(Model1LegOk(s, s.sl, tp) && Model1LegOk(s, s.slB, tp));
   }

   // Prefer TP1 (mid). If break is already past mid, use TP2 (full CRT).
   double TpPrimary(const SCRTEntrySlot &s) const
   {
      const double mid = MidRange(s);
      const double full = TpFull(s);
      if(s.entry <= 0.0)
         return(mid > 0.0 ? mid : full);
      if(s.bias == CRT_BULLISH)
      {
         if(mid > s.entry)
            return(mid);
         if(full > s.entry)
            return(full);
      }
      else if(s.bias == CRT_BEARISH)
      {
         if(mid > 0.0 && mid < s.entry)
            return(mid);
         if(full > 0.0 && full < s.entry)
            return(full);
      }
      return(0.0);
   }

   // Reward:risk from entry→target using that leg's SL. 0 if invalid.
   double LegRr(const double entry, const double sl, const double target) const
   {
      const double risk = MathAbs(entry - sl);
      if(risk <= 0.0 || entry <= 0.0 || target <= 0.0)
         return(0.0);
      return(MathAbs(target - entry) / risk);
   }

   bool CommentIsM1A(const string comment) const
   {
      return(StringFind(comment, "M1A") >= 0);
   }

   bool CommentIsM1B(const string comment) const
   {
      return(StringFind(comment, "M1B") >= 0);
   }

   // First LTF bar AFTER sweeper close that tags the break. 0 = not yet.
   // CISD+confirm are inside the sweeper; entry/retest starts only once it ends.
   datetime FindRetestTime(const SCRTEntrySlot &s) const
   {
      if(s.retestTime > 0)
         return(s.retestTime);
      if(!s.ready || s.entry <= 0.0 || s.passTime <= 0)
         return(0);
      if(s.cisdTf == PERIOD_CURRENT)
         return(0);

      const datetime armFrom = SweeperCloseTime(s);
      if(armFrom <= 0)
         return(0);
      // Need a tag strictly after confirm and not before sweeper end.
      const datetime minT = (s.passTime > armFrom ? s.passTime : armFrom);

      const int bars = iBars(s.symbol, s.cisdTf);
      const int maxSh = MathMin(bars, 80);
      datetime first = 0;
      for(int shift = 0; shift < maxSh; shift++)
      {
         const datetime t = iTime(s.symbol, s.cisdTf, shift);
         if(t <= 0 || t <= s.passTime)
            break;
         if(t < armFrom || t < minT)
            continue;
         const double h = iHigh(s.symbol, s.cisdTf, shift);
         const double l = iLow(s.symbol, s.cisdTf, shift);
         if(!PriceTagged(s, h, l))
            continue;
         // Walk to the earliest tag (oldest among matches).
         first = t;
      }
      // Loop goes recent→old; keep last assigned = earliest.
      return(first);
   }

   bool RetestDone(const SCRTEntrySlot &s) const
   {
      if(s.taken || s.tagged || s.retestTime > 0)
         return(true);
      return(FindRetestTime(s) > 0);
   }

   void LatchRetest(SCRTEntrySlot &s)
   {
      if(s.retestTime > 0)
         return;
      const datetime t = FindRetestTime(s);
      if(t <= 0)
         return;
      s.retestTime = t;
      ApplyStop(s);
      CRT_XmlSetEntry(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime,
                      t, s.entry, s.sl);
   }

   string PairName(const string symbol) const
   {
      const string suf = CRT_ChartSymbolSuffix();
      const int sn = StringLen(suf);
      const int n = StringLen(symbol);
      if(sn > 0 && n > sn && StringSubstr(symbol, n - sn) == suf)
         return(StringSubstr(symbol, 0, n - sn));
      return(symbol);
   }

   string TfName(const ENUM_TIMEFRAMES tf) const
   {
      if(tf == PERIOD_MN1) return("MN");
      if(tf == PERIOD_W1)  return("W");
      if(tf == PERIOD_D1)  return("D");
      if(tf == PERIOD_H12) return("H12");
      if(tf == PERIOD_H8)  return("H8");
      if(tf == PERIOD_H6)  return("H6");
      if(tf == PERIOD_H4)  return("H4");
      if(tf == PERIOD_H3)  return("H3");
      if(tf == PERIOD_H2)  return("H2");
      if(tf == PERIOD_H1)  return("H1");
      if(tf == PERIOD_M30) return("M30");
      if(tf == PERIOD_M15) return("M15");
      if(tf == PERIOD_M5)  return("M5");
      if(tf == PERIOD_M3)  return("M3");
      if(tf == PERIOD_M1)  return("M1");
      return(EnumToString(tf));
   }

   void ClearCisdMark(const SCRTEntrySlot &s)
   {
      if(s.symbol != "")
         CRT_CisdMarkClear(s.symbol, s.biasTf);
   }

   // Point the locked CISD candle + TP/SL rays until the setup resolves.
   void PointCisd(SCRTEntrySlot &s)
   {
      if(s.symbol != _Symbol)
         return;
      if(s.xmlDone || s.cisdTime <= 0 ||
         (s.bias != CRT_BULLISH && s.bias != CRT_BEARISH))
      {
         ClearCisdMark(s);
         return;
      }
      ApplyStop(s);
      // TP1 mid + TP2 full. SL-A (1A) + SL-B (1B). After TP1, both rays → BE.
      const double tp1 = MidRange(s);
      const double tp2 = TpFull(s);
      double slDraw = s.sl;
      double slDrawB = s.slB;
      if(s.tp1Done)
      {
         const double be = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
         if(be > 0.0)
         {
            slDraw = be;
            slDrawB = be;
         }
      }
      CRT_CisdMarkUpdate(s.symbol, s.biasTf, s.cisdTf, s.cisdTime, s.bias,
                         s.cisdHigh, s.cisdLow, tp1, tp2, slDraw, slDrawB, true);
   }

   // Highest bias TF on this chart wins (D1 bearish over H1 bullish CISD).
   // Do NOT prefer a lower-TF locked CISD — that caused blue buy arrow on bearish bias.
   int BestChartVisualSlot() const
   {
      int best = -1;
      for(int i = 0; i < m_count; i++)
      {
         if(m_slot[i].symbol != _Symbol)
            continue;
         if(m_slot[i].xmlDone || m_slot[i].confirmTime <= 0)
            continue;
         if(m_slot[i].bias != CRT_BULLISH && m_slot[i].bias != CRT_BEARISH)
            continue;
         if(best < 0)
         {
            best = i;
            continue;
         }
         const int secI = PeriodSeconds(m_slot[i].biasTf);
         const int secB = PeriodSeconds(m_slot[best].biasTf);
         if(secI > secB)
            best = i;
         else if(secI == secB && m_slot[i].confirmTime > m_slot[best].confirmTime)
            best = i;
      }
      return(best);
   }

   // One chart-symbol setup at a time: CRT lines + CISD mark.
   // setupBias = panel Bias (H4). Turtle line is high-only Pine; bias kept for future entries.
   // Only THIS paints CISD — TrackXml must not PointCisd (fights other TFs → blink).
   void PaintChartVisuals(const ENUM_CRT_BIAS setupBias)
   {
      const int best = BestChartVisualSlot();

      if(best < 0)
      {
         if(m_chartVisualsOn)
         {
            CRT_ClearInvalidBiasResidues();
            m_chartVisualsOn = false;
            m_cisdPaintSig = "";
         }
      }
      else
      {
         m_chartVisualsOn = true;
         m_setup.PaintLines(m_slot[best],
                            InpCRTLinesEnable, InpCRTHighColor, InpCRTLowColor,
                            InpCRTLineWidth, InpCRTLineExtendBars);

         // Stable signature: only wipe orphans when the winning slot/bias changes.
         const string sig = m_slot[best].symbol + "|" +
                            IntegerToString((int)m_slot[best].biasTf) + "|" +
                            IntegerToString((int)m_slot[best].bias) + "|" +
                            IntegerToString((int)m_slot[best].cisdTime);
         if(sig != m_cisdPaintSig)
         {
            CRT_CisdMarkClearAll(); // drop opposite-color orphan arrows once
            m_cisdPaintSig = sig;
         }

         if(m_slot[best].cisdTime > 0)
            PointCisd(m_slot[best]); // in-place update
         else
            ClearCisdMark(m_slot[best]);
      }

      // Turtle Setup Line removed — always clear (input kept off for future use).
      m_setup.UpdateMidnightLine((ENUM_TIMEFRAMES)InpSetupLineTf,
                                 false,
                                 setupBias,
                                 InpSetupLineColor,
                                 InpSetupLineWidth,
                                 InpSetupLineBars,
                                 InpSetupLineLabel,
                                 InpSetupLineLookback);
   }

   void ClearCisd(SCRTEntrySlot &s)
   {
      ClearCisdMark(s);
      s.cisdTime = 0;
      s.probed = 0;
      s.cisdHigh = 0.0;
      s.cisdLow = 0.0;
      s.cisdOpen = 0.0;
      s.cisdClose = 0.0;
      s.cisdClosed = false;
      s.ready = false;
      s.entry = 0.0;
      s.sl = 0.0;
      s.slB = 0.0;
      s.passTime = 0;
      s.retestTime = 0;
      s.played = false;
      s.tagged = false;
      s.taken = false;
      s.fillPrice = 0.0;
      s.tp1Done = false;
      s.tp1Time = 0;
      s.earlyBe = false;
      s.midTrail = false;
      s.m1aSlHit = false;
      s.m1bLockDone = false;
      s.orderTry = 0;
      s.logged = false;
      s.sheetSent = false;
      s.missedSent = false;
      s.sheetTry = 0;
      s.xmlDone = false;
   }

   int Find(const string symbol, const ENUM_TIMEFRAMES biasTf) const
   {
      for(int i = 0; i < m_count; i++)
      {
         if(m_slot[i].symbol == symbol && m_slot[i].biasTf == biasTf)
            return(i);
      }
      return(-1);
   }

   // After CISD confirm the journal can only close TP1 / Full TP / SL.
   bool OutcomeLocked(const SCRTEntrySlot &s) const
   {
      return(s.ready && s.passTime > 0 && !s.xmlDone);
   }

   // Did price tag CRT mid (50%) or full extreme since CRT complete?
   bool HitMidSince(const SCRTEntrySlot &s) const
   {
      const double mid = MidRange(s);
      if(mid <= 0.0 || s.confirmTime <= 0)
         return(false);
      const double pt = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const double lo = (pt > 0.0) ? (mid - pt) : (mid * 0.999999);
      const double hi = (pt > 0.0) ? (mid + pt) : (mid * 1.000001);
      const double tpHi = (s.bias == CRT_BULLISH) ? mid : hi;
      const double tpLo = (s.bias == CRT_BULLISH) ? lo : mid;
      return(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.confirmTime, tpHi, tpLo));
   }

   bool HitFullSince(const SCRTEntrySlot &s) const
   {
      const double full = TpFull(s);
      if(full <= 0.0 || s.confirmTime <= 0)
         return(false);
      const double pt = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const double lo = (pt > 0.0) ? (full - pt) : (full * 0.999999);
      const double hi = (pt > 0.0) ? (full + pt) : (full * 1.000001);
      const double tpHi = (s.bias == CRT_BULLISH) ? full : hi;
      const double tpLo = (s.bias == CRT_BULLISH) ? lo : full;
      return(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.confirmTime, tpHi, tpLo));
   }

   // CRT ended before CISD confirm. Prefer TP W/O CISD if already tagged; never "Invalid".
   void XmlInvalidIfOpen(SCRTEntrySlot &s, const string comment = "")
   {
      if(s.xmlDone || s.confirmTime <= 0)
         return;
      if(OutcomeLocked(s))
         return;

      const string pair = PairName(s.symbol);
      const string tf = TfSpoken(s.biasTf);
      const string why = (comment != "" ? comment : "CRT ended before CISD confirm");

      if(HitFullSince(s))
         CRT_XmlMarkTpWithoutCisd(pair, tf, s.confirmTime, true,
                                  "CRT completed > was not tagged > TP hit");
      else if(HitMidSince(s))
         CRT_XmlMarkTpWithoutCisd(pair, tf, s.confirmTime, false,
                                  "CRT completed > was not tagged > TP hit");
      else
         CRT_XmlMarkInvalid(pair, tf, s.confirmTime, why);

      // Full TP / TP1 W/O CISD / close — bias ends (never mid-touch clear).
      CRT_BiasMarkSpent(s.symbol, s.biasTf, s.confirmTime);
      s.xmlDone = true;
      ClearCisdMark(s);
      // Chart pair: wipe CISD arrow/lines only when nothing else live remains.
      if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
         CRT_ClearInvalidBiasResidues();
   }

   // True if any non-done chart-symbol slot still needs CISD / CRT visuals.
   bool ChartHasLiveVisualSlot() const
   {
      return(BestChartVisualSlot() >= 0);
   }

   void RemoveAt(const int index)
   {
      if(index < 0 || index >= m_count)
         return;
      // CISD confirmed — keep slot until TrackXml writes TP1 / Full TP / SL.
      if(OutcomeLocked(m_slot[index]))
         return;
      JournalMiss(m_slot[index]);
      // Defer only while a miss push was never attempted. sheetSent means we tried;
      // do not leave a ghost slot forever if the sheet push failed.
      if(!m_slot[index].missedSent && !m_slot[index].sheetSent &&
         m_slot[index].ready && !m_slot[index].played && !m_slot[index].tagged)
         return;
      XmlInvalidIfOpen(m_slot[index], "setup removed before CISD confirm");
      ClearCisdMark(m_slot[index]);
      const int last = m_count - 1;
      if(index != last)
         m_slot[index] = m_slot[last];
      m_count = last;
      if(!ChartHasLiveVisualSlot())
         CRT_ClearInvalidBiasResidues();
   }

   void Upsert(const string symbol, const ENUM_TIMEFRAMES biasTf, const SCRTResult &r)
   {
      const ENUM_TIMEFRAMES cisd = CisdTf(biasTf);
      if(cisd == PERIOD_CURRENT)
         return;

      int idx = Find(symbol, biasTf);
      // Confirmed CISD trade stays until TP1 / Full TP / SL — ignore newer CRT.
      if(idx >= 0 && OutcomeLocked(m_slot[idx]))
      {
         m_slot[idx].seen = true;
         return;
      }
      if(idx < 0)
      {
         if(m_count >= CRT_ENTRY_MAX)
            return;
         idx = m_count;
         m_count++;
         m_slot[idx].symbol = symbol;
         m_slot[idx].cisdTime = 0;
         m_slot[idx].probed = 0;
         m_slot[idx].cisdHigh = 0.0;
         m_slot[idx].cisdLow = 0.0;
         m_slot[idx].cisdOpen = 0.0;
         m_slot[idx].cisdClose = 0.0;
         m_slot[idx].cisdClosed = false;
         m_slot[idx].ready = false;
         m_slot[idx].entry = 0.0;
         m_slot[idx].passTime = 0;
         m_slot[idx].retestTime = 0;
         m_slot[idx].played = false;
         m_slot[idx].tagged = false;
         m_slot[idx].taken = false;
         m_slot[idx].fillPrice = 0.0;
         m_slot[idx].tp1Done = false;
         m_slot[idx].tp1Time = 0;
         m_slot[idx].earlyBe = false;
         m_slot[idx].midTrail = false;
         m_slot[idx].m1aSlHit = false;
         m_slot[idx].m1bLockDone = false;
         m_slot[idx].orderTry = 0;
         m_slot[idx].sl = 0.0;
         m_slot[idx].slB = 0.0;
         m_slot[idx].logged = false;
         m_slot[idx].sheetSent = false;
         m_slot[idx].missedSent = false;
         m_slot[idx].sheetTry = 0;
         m_slot[idx].touchTop = 0.0;
         m_slot[idx].touchBot = 0.0;
         m_slot[idx].sweeperHigh = 0.0;
         m_slot[idx].sweeperLow = 0.0;
         m_slot[idx].edge = 0.0;
         m_slot[idx].confirmTime = 0;
         m_slot[idx].bias = CRT_NONE;
         m_slot[idx].seen = false;
         m_slot[idx].xmlDone = false;
         m_slot[idx].keyName = "";
         m_slot[idx].biasTf = biasTf;
         m_slot[idx].cisdTf = cisd;
      }

      const datetime prevConf = m_slot[idx].confirmTime;
      const ENUM_CRT_BIAS prevBias = m_slot[idx].bias;
      if(prevConf != r.confirmationTime || prevBias != r.bias)
      {
         if(prevConf > 0)
            XmlInvalidIfOpen(m_slot[idx], "replaced by newer CRT");
         ClearCisd(m_slot[idx]);
         m_slot[idx].xmlDone = false;
      }

      // Once CISD is locked, freeze CRT H/L for this setup. Engine redraw noise
      // must not wipe the pointed CISD candle or flip TP/SL mid-trade.
      const bool cisdLocked = (m_slot[idx].cisdTime > 0 || m_slot[idx].ready);
      if(!cisdLocked)
      {
         m_slot[idx].crtHigh = r.crtHigh;
         m_slot[idx].crtLow = r.crtLow;
         m_slot[idx].sweeperHigh = r.confirmationHigh;
         m_slot[idx].sweeperLow = r.confirmationLow;
         m_slot[idx].edge = CRT_NearTargetEdge(r.bias, r.rangeOpen, r.rangeClose,
                                              r.confirmationOpen, r.confirmationClose,
                                              r.crtHigh, r.crtLow);
         m_slot[idx].touchTop = r.crtHigh;
         m_slot[idx].touchBot = r.crtLow;
      }
      m_slot[idx].bias = r.bias;
      m_slot[idx].confirmTime = r.confirmationTime;
      if(r.keyName != "")
         m_slot[idx].keyName = r.keyName;
      SetStop(m_slot[idx], r);
      m_slot[idx].seen = true;

      const string side = (m_slot[idx].bias == CRT_BULLISH) ? "Buy" : "Sell";
      string structure = "Waiting";
      string trend = "Waiting";
      {
         CCRTTurtleBias panel;
         panel.Words(m_slot[idx].symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf, structure, trend);
      }
      CRT_XmlBiasOpen(PairName(m_slot[idx].symbol),
                      TfSpoken(m_slot[idx].biasTf),
                      side,
                      m_slot[idx].confirmTime,
                      m_slot[idx].crtHigh,
                      m_slot[idx].crtLow,
                      r.confirmationOpen,
                      r.confirmationClose,
                      structure,
                      trend,
                      m_slot[idx].keyName);

      // New confirm on this TF’s just-closed candle → push now (H3/H4/H12…).
      if(prevConf != r.confirmationTime || prevBias != r.bias)
         CRT_BiasNotifyLive(m_slot[idx].symbol, m_slot[idx].biasTf, r);
   }

   // Refresh Model 1A/1B entry+SL once CISD OHLC is known.
   void SetStop(SCRTEntrySlot &s, const SCRTResult &r)
   {
      // Do not overwrite frozen CRT levels after CISD is locked.
      if(s.cisdTime == 0 && !s.ready &&
         r.crtHigh > 0.0 && r.crtLow > 0.0 && r.crtHigh > r.crtLow)
      {
         s.crtHigh = r.crtHigh;
         s.crtLow  = r.crtLow;
      }
      if(r.bias == CRT_BULLISH || r.bias == CRT_BEARISH)
         s.bias = r.bias;
      ApplyStop(s);
   }

   // Model 1A + 1B: shared entry from CISD wick/body; SL-A on CISD, SL-B on sweeper.
   // Buy wick = lower wick (through CRT low). Sell wick = upper wick (through CRT high).
   // Wick > body → entry at body (buy: body top / sell: body bottom), SL1A at CISD extreme.
   // Body >= wick → entry at CISD extreme, SL1A at body end (buy lower / sell upper).
   //   buy lower body = open if bullish CISD, close if bearish CISD.
   //   sell upper body = open if bearish CISD, close if bullish CISD.
   // Model 1B: same entry; SL = sweeper low (buy) / sweeper high (sell).
   void ApplyStop(SCRTEntrySlot &s)
   {
      s.sl = 0.0;
      s.slB = 0.0;
      if(s.bias != CRT_BULLISH && s.bias != CRT_BEARISH)
         return;
      if(s.cisdHigh <= 0.0 || s.cisdLow <= 0.0 || s.cisdHigh < s.cisdLow)
         return;

      double o = s.cisdOpen;
      double c = s.cisdClose;
      if((o <= 0.0 || c <= 0.0) && s.cisdTime > 0 && s.cisdTf != PERIOD_CURRENT)
      {
         const int sh = iBarShift(s.symbol, s.cisdTf, s.cisdTime, true);
         if(sh >= 0)
         {
            if(o <= 0.0)
               o = iOpen(s.symbol, s.cisdTf, sh);
            if(c <= 0.0)
               c = iClose(s.symbol, s.cisdTf, sh);
         }
      }
      if(o <= 0.0 || c <= 0.0)
         return;

      s.cisdOpen = o;
      s.cisdClose = c;
      const double body = MathAbs(c - o);
      const double bodyTop = MathMax(o, c);
      const double bodyBot = MathMin(o, c);

      if(s.bias == CRT_BULLISH)
      {
         const double wick = bodyBot - s.cisdLow; // lower wick through CRT
         if(wick > body)
         {
            // Wick > body → entry at body, SL at CISD low.
            s.entry = bodyTop;
            s.sl = s.cisdLow;
         }
         else
         {
            // Body >= wick → entry at CISD high, SL at lower end of body.
            s.entry = s.cisdHigh;
            s.sl = bodyBot; // bullish CISD → open; bearish → close
         }
         s.slB = s.sweeperLow; // Model 1B
      }
      else
      {
         const double wick = s.cisdHigh - bodyTop; // upper wick through CRT
         if(wick > body)
         {
            s.entry = bodyBot;
            s.sl = s.cisdHigh;
         }
         else
         {
            s.entry = s.cisdLow;
            s.sl = bodyTop; // bearish CISD → open; bullish → close
         }
         s.slB = s.sweeperHigh;
      }
   }

   // CISD candle: first LTF that touches/through CRT extreme (body or wick).
   bool WickBeyondCrt(const SCRTEntrySlot &s, const double high, const double low) const
   {
      if(s.crtHigh <= 0.0 || s.crtLow <= 0.0 || s.crtHigh <= s.crtLow)
         return(false);
      if(high <= 0.0 || low <= 0.0)
         return(false);
      if(s.bias == CRT_BULLISH)
         return(low <= s.crtLow);   // touched CRT low
      if(s.bias == CRT_BEARISH)
         return(high >= s.crtHigh); // touched CRT high
      return(false);
   }

   void Freeze(SCRTEntrySlot &s, const int shift)
   {
      const double h = iHigh(s.symbol, s.cisdTf, shift);
      const double l = iLow(s.symbol, s.cisdTf, shift);
      const double o = iOpen(s.symbol, s.cisdTf, shift);
      const double c = iClose(s.symbol, s.cisdTf, shift);
      if(h <= 0.0 || l <= 0.0 || o <= 0.0 || c <= 0.0)
         return;
      s.cisdHigh = h;
      s.cisdLow = l;
      s.cisdOpen = o;
      s.cisdClose = c;
      s.cisdClosed = true;
   }

   // Reject a locked CISD if the closed bar wick no longer clears CRT.
   bool CisdStillValid(const SCRTEntrySlot &s) const
   {
      if(s.cisdTime <= 0 || s.cisdTf == PERIOD_CURRENT)
         return(false);
      const int shift = iBarShift(s.symbol, s.cisdTf, s.cisdTime, true);
      if(shift < 1)
         return(false); // must be a closed bar
      const double h = iHigh(s.symbol, s.cisdTf, shift);
      const double l = iLow(s.symbol, s.cisdTf, shift);
      return(WickBeyondCrt(s, h, l));
   }

   datetime SweeperOpen(const SCRTEntrySlot &s) const
   {
      return(s.confirmTime);
   }

   datetime SweeperCloseTime(const SCRTEntrySlot &s) const
   {
      const int biasSec = PeriodSeconds(s.biasTf);
      if(biasSec <= 0 || s.confirmTime <= 0)
         return(s.confirmTime);
      return(s.confirmTime + (datetime)biasSec);
   }

   bool SweeperBarClosed(const SCRTEntrySlot &s) const
   {
      if(s.confirmTime <= 0)
         return(false);
      const datetime winEnd = SweeperCloseTime(s);
      if(TimeCurrent() < winEnd)
         return(false);
      // HTF sweeper candle must be a closed bar.
      const int sh = iBarShift(s.symbol, s.biasTf, s.confirmTime, true);
      return(sh >= 1);
   }

   // Earliest closed LTF bar in [winStart, winEnd) with wick beyond CRT.
   datetime FindCisdInWindow(const SCRTEntrySlot &s, const ENUM_TIMEFRAMES tf,
                             const datetime winStart, const datetime winEnd,
                             int &outShift) const
   {
      outShift = -1;
      if(winStart <= 0 || winEnd <= winStart)
         return(0);
      const int bars = iBars(s.symbol, tf);
      if(bars < 3)
         return(0);

      int from = iBarShift(s.symbol, tf, winStart, false);
      if(from < 0)
         return(0);
      if(from > bars - 1)
         from = bars - 1;

      // Old → new (decreasing shift): first match = earliest CISD.
      for(int shift = from; shift >= 1; shift--)
      {
         const datetime t = iTime(s.symbol, tf, shift);
         if(t <= 0)
            continue;
         if(t < winStart)
            continue;
         if(t >= winEnd)
            break;
         const double h = iHigh(s.symbol, tf, shift);
         const double l = iLow(s.symbol, tf, shift);
         if(!WickBeyondCrt(s, h, l))
            continue;
         outShift = shift;
         return(t);
      }
      return(0);
   }

   // First closed LTF confirm after CISD, still inside sweeper window.
   bool FindConfirmInWindow(const SCRTEntrySlot &s, const datetime winEnd,
                            datetime &outPass, int &outShift) const
   {
      outPass = 0;
      outShift = -1;
      if(s.cisdTime <= 0 || s.cisdTf == PERIOD_CURRENT || winEnd <= 0)
         return(false);
      if(s.cisdHigh <= 0.0 || s.cisdLow <= 0.0)
         return(false);

      const int cisdShift = iBarShift(s.symbol, s.cisdTf, s.cisdTime, true);
      if(cisdShift < 1)
         return(false);

      // More recent than CISD, still opening before sweeper end.
      for(int shift = cisdShift - 1; shift >= 1; shift--)
      {
         const datetime t = iTime(s.symbol, s.cisdTf, shift);
         if(t <= 0 || t <= s.cisdTime)
            continue;
         if(t >= winEnd)
            break;
         const double c = iClose(s.symbol, s.cisdTf, shift);
         if(c <= 0.0)
            continue;

         bool ok = false;
         if(s.bias == CRT_BULLISH && c > s.cisdHigh)
            ok = true;
         if(s.bias == CRT_BEARISH && c < s.cisdLow)
            ok = true;
         if(!ok)
            continue;

         outPass = t;
         outShift = shift;
         return(true);
      }
      return(false);
   }

   // After HTF sweeper closes: lock CISD+confirm from LTF inside that sweeper.
   // Entry/retest happen only after this (Take / LatchRetest).
   void ResolveInsideSweeper(SCRTEntrySlot &s)
   {
      if(s.ready)
         return;
      if(s.confirmTime <= 0 || s.crtHigh <= 0.0 || s.crtLow <= 0.0 || s.crtHigh <= s.crtLow)
         return;
      if(!SweeperBarClosed(s))
         return;

      const datetime winStart = SweeperOpen(s);
      const datetime winEnd = SweeperCloseTime(s);
      if(winEnd <= winStart)
         return;

      // --- CISD not locked yet: first touch on primary LTF, else next TF ---
      // Primary first; secondary only if primary had none. Never < M15.
      if(s.cisdTime == 0)
      {
         ENUM_TIMEFRAMES tfs[];
         const int nTf = CisdTfList(s.biasTf, tfs);
         if(nTf <= 0)
            return;

         datetime bestT = 0;
         ENUM_TIMEFRAMES bestTf = PERIOD_CURRENT;
         int bestShift = -1;

         for(int i = 0; i < nTf; i++)
         {
            if(!CisdTfAllowed(tfs[i]))
               continue; // hard ban < M15
            if(!CRT_SymbolReady(s.symbol, tfs[i]))
            {
               datetime tmp[];
               CopyTime(s.symbol, tfs[i], 0, 80, tmp);
               if(!CRT_SymbolReady(s.symbol, tfs[i]))
                  continue;
            }
            int shift = -1;
            const datetime t = FindCisdInWindow(s, tfs[i], winStart, winEnd, shift);
            if(t <= 0 || shift < 0)
               continue;
            bestT = t;
            bestTf = tfs[i];
            bestShift = shift;
            break; // primary first; secondary only if primary had none
         }

         if(bestT <= 0 || bestTf == PERIOD_CURRENT || bestShift < 0)
            return;

         bestTf = CisdFloorM15(bestTf);
         if(!CisdTfAllowed(bestTf))
            return;
         s.cisdTf = bestTf;
         s.cisdTime = bestT;
         Freeze(s, bestShift);
         if(!CisdStillValid(s))
         {
            s.cisdTime = 0;
            s.cisdHigh = 0.0;
            s.cisdLow = 0.0;
            s.cisdOpen = 0.0;
            s.cisdClose = 0.0;
            s.cisdClosed = false;
            ClearCisdMark(s);
            return;
         }
      }
      else
      {
         // Ensure freeze on closed CISD bar.
         if(!s.cisdClosed)
         {
            const int sh = iBarShift(s.symbol, s.cisdTf, s.cisdTime, true);
            if(sh >= 1)
               Freeze(s, sh);
         }
         if(!s.cisdClosed || !CisdStillValid(s))
         {
            ClearCisdMark(s);
            s.cisdTime = 0;
            s.probed = 0;
            s.cisdHigh = 0.0;
            s.cisdLow = 0.0;
            s.cisdOpen = 0.0;
            s.cisdClose = 0.0;
            s.cisdClosed = false;
            return;
         }
      }

      // --- Confirm inside same sweeper window ---
      datetime passT = 0;
      int passSh = -1;
      if(!FindConfirmInWindow(s, winEnd, passT, passSh))
         return;

      ApplyStop(s); // Model 1A/1B entry + dual SL from CISD + sweeper
      // Always both legs — do not arm ready unless 1A and 1B geometry are valid.
      const double tpCheck = TpFull(s);
      if(!Model1BothOk(s, tpCheck))
      {
         Print("CRT Model1 skip — ", PairName(s.symbol), " ", TfSpoken(s.biasTf),
               " need valid 1A+1B (entry=", DoubleToString(s.entry, _Digits),
               " SL1A=", DoubleToString(s.sl, _Digits),
               " SL1B=", DoubleToString(s.slB, _Digits), ")");
         return;
      }
      s.ready = true;
      s.passTime = passT;
      s.retestTime = 0;
   }

   bool PriceTagged(const SCRTEntrySlot &s, const double high, const double low) const
   {
      if(s.entry <= 0.0)
         return(false);
      if(s.bias == CRT_BULLISH)
         return(low > 0.0 && low <= s.entry);
      if(s.bias == CRT_BEARISH)
         return(high > 0.0 && high >= s.entry);
      return(false);
   }

   // A tag on a closed bar that opened before this EA started already played.
   // Only post-sweeper retest tags count (same gate as live entry).
   void MarkPlayed(SCRTEntrySlot &s)
   {
      if(s.played || s.passTime <= 0 || g_crtLiveAt <= 0)
         return;

      const datetime armFrom = SweeperCloseTime(s);
      if(armFrom <= 0)
         return;

      const int bars = iBars(s.symbol, s.cisdTf);
      for(int shift = 1; shift < bars; shift++)
      {
         const datetime t = iTime(s.symbol, s.cisdTf, shift);
         if(t <= 0)
            continue;
         if(t <= s.passTime)
            break;
         if(t < armFrom)
            continue;
         if(t >= g_crtLiveAt)
            continue;
         const double h = iHigh(s.symbol, s.cisdTf, shift);
         const double l = iLow(s.symbol, s.cisdTf, shift);
         if(!PriceTagged(s, h, l))
            continue;
         s.played = true;
         s.sheetSent = true;
         s.missedSent = true;
         return;
      }
   }

   bool LiveTagged(const SCRTEntrySlot &s) const
   {
      if(s.played || s.passTime <= 0 || g_crtLiveAt <= 0)
         return(false);
      if(TimeCurrent() < g_crtLiveAt)
         return(false);

      const datetime armFrom = SweeperCloseTime(s);
      if(armFrom <= 0 || TimeCurrent() < armFrom)
         return(false);

      const int bars = iBars(s.symbol, s.cisdTf);
      for(int shift = 0; shift < bars; shift++)
      {
         const datetime t = iTime(s.symbol, s.cisdTf, shift);
         if(t <= 0 || t <= s.passTime)
            break;
         if(t < armFrom)
            continue;
         if(shift > 0 && t < g_crtLiveAt)
            continue;
         if(shift == 0)
         {
            if(CRT_WeekendClosed())
               continue;
         }
         else
         {
            const datetime end = iTime(s.symbol, s.cisdTf, shift - 1);
            if(!CRT_SpanIsOpen(t, end))
               continue;
         }
         const double h = iHigh(s.symbol, s.cisdTf, shift);
         const double l = iLow(s.symbol, s.cisdTf, shift);
         if(PriceTagged(s, h, l))
            return(true);
      }
      return(false);
   }

   void JournalMiss(SCRTEntrySlot &s)
   {
      if(s.missedSent || s.played || s.tagged || !s.ready)
         return;
      if(g_crtLiveAt == 0 || TimeCurrent() < g_crtLiveAt)
         return;

      MarkPlayed(s);
      if(s.played || s.tagged)
         return;

      ApplyStop(s);

      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string side = (s.bias == CRT_BULLISH) ? "Buy" : "Sell";
      const double tp = TpPrimary(s);
      if(!m_setup.Qualifies(s, tp))
      {
         s.sheetSent = true;
         s.missedSent = true;
         return;
      }

      const datetime now = TimeCurrent();
      if(s.sheetTry != 0 && (now - s.sheetTry) < 15)
         return;
      s.sheetTry = now;
      s.sheetSent = true;
      s.missedSent = CRT_MissedPush(PairName(s.symbol),
                                    side,
                                    TfSpoken(s.biasTf),
                                    TfSpoken(s.cisdTf),
                                    DoubleToString(s.entry, digits),
                                    tp > 0.0 ? DoubleToString(tp, digits) : "",
                                    IntegerToString((long)s.confirmTime));
   }

   void LogReady(SCRTEntrySlot &s)
   {
      if(!s.ready)
         return;

      ApplyStop(s); // Model 1A/1B entry + dual SL

      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string side = (s.bias == CRT_BULLISH) ? "Buy" : "Sell";
      const double tp1 = MidRange(s);
      const double tp2 = TpFull(s);
      const double tp = TpPrimary(s);
      const bool qualifies = m_setup.Qualifies(s, tp);
      const string id = IntegerToString((long)s.confirmTime);

      // CISD alert on confirm; entry waits for retest of Model 1 level.
      if(!s.logged)
      {
         s.logged = true;
         // "Model1" = Model 1A/1B entry — NOT the 1-minute timeframe.
         string prices = "Model1 Entry:" + DoubleToString(s.entry, digits);
         if(s.sl > 0.0)
            prices += ", SL1A:" + DoubleToString(s.sl, digits);
         if(s.slB > 0.0)
            prices += ", SL1B:" + DoubleToString(s.slB, digits);
         if(tp1 > 0.0)
            prices += ", TP1:" + DoubleToString(tp1, digits);
         if(tp2 > 0.0 && MathAbs(tp2 - tp1) > SymbolInfoDouble(s.symbol, SYMBOL_POINT))
            prices += ", TP2:" + DoubleToString(tp2, digits);
         const string msg = StringFormat("CISD %s %s %s.crt | %s | %s",
                                         PairName(s.symbol),
                                         side,
                                         TfSpoken(s.biasTf),
                                         TfSpoken(s.cisdTf),
                                         prices);
         Print("CRT entry — ", msg);
         // passTime is inside the sweeper (can be hours old on H4). Freshness =
         // how long since sweeper closed when we latched ready — not age of pass.
         const datetime winEnd = SweeperCloseTime(s);
         const int biasSec = PeriodSeconds(s.biasTf);
         const int ageClose = (winEnd > 0 ? (int)(TimeCurrent() - winEnd) : 999999);
         const int ageLim = (biasSec > 0 ? biasSec : 7200);
         const bool inWin = (s.passTime >= s.confirmTime && winEnd > 0 &&
                             s.passTime < winEnd);
         const bool recent = (inWin && ageClose >= 0 && ageClose <= ageLim);
         if(recent)
            CRT_SetupNotify(msg, s.symbol, s.biasTf, s.confirmTime, true);
         else
         {
            Print("CRT CISD alert skipped (not recent) ", PairName(s.symbol), " ",
                  TfSpoken(s.biasTf), " pass=", TimeToString(s.passTime),
                  " sinceClose=", IntegerToString(ageClose));
            CRT_SetupMarkSilent(s.symbol, s.biasTf, s.confirmTime);
         }
      }

      if(!qualifies)
         return;

      MarkPlayed(s);
      if(s.sheetSent || s.played || !LiveTagged(s))
         return;
      s.tagged = true;
      // Take ON → fill alert only; no setup sheet row.
      if(InpTakeTrades)
      {
         s.sheetSent = true;
         return;
      }
      if(!CRT_SpreadGood(s.symbol, s.entry, s.sl))
         return;

      const datetime now = TimeCurrent();
      if(s.sheetTry != 0 && (now - s.sheetTry) < 15)
         return;
      s.sheetTry = now;

      string structure = "Waiting";
      string trend = "Waiting";
      {
         CCRTTurtleBias panel;
         panel.Words(s.symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf, structure, trend);
      }
      string slTxt = "";
      if(s.sl > 0.0)
         slTxt = "1A:" + DoubleToString(s.sl, digits);
      if(s.slB > 0.0)
         slTxt += (slTxt != "" ? " " : "") + "1B:" + DoubleToString(s.slB, digits);
      s.sheetSent = CRT_SheetPush(PairName(s.symbol),
                                  side,
                                  structure,
                                  trend,
                                  TfSpoken(s.biasTf),
                                  TfSpoken(s.cisdTf),
                                  DoubleToString(s.entry, digits),
                                  slTxt,
                                  tp > 0.0 ? DoubleToString(tp, digits) : "",
                                  id);
   }

   bool SendModel1Leg(SCRTEntrySlot &s, const bool isBuy, const double price,
                      const double slRaw, const double tpPx, const double minDist,
                      const double riskMoneyWanted, const string comment,
                      double &lotsOut, double &riskOut)
   {
      lotsOut = 0.0;
      riskOut = 0.0;
      const double slPx = CRT_NormPx(s.symbol, slRaw);
      if(slPx <= 0.0)
         return(false);
      if(isBuy)
      {
         if(!(slPx < price - minDist && tpPx > price + minDist))
            return(false);
         if(!(price > slPx))
            return(false);
      }
      else
      {
         if(!(slPx > price + minDist && tpPx < price - minDist))
            return(false);
         if(!(price < slPx))
            return(false);
      }
      if(!Model1LegOk(s, slPx, tpPx))
         return(false);
      if(!CRT_SpreadGood(s.symbol, price, slPx))
         return(false);

      double lots = 0.0;
      double riskMoney = 0.0;
      if(!CRT_CalcLotsRisk(s.symbol, isBuy, price, slPx, riskMoneyWanted, lots, riskMoney))
         return(false);

      double margin = 0.0;
      const ENUM_ORDER_TYPE marginType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(!OrderCalcMargin(marginType, s.symbol, lots, price, margin))
         return(false);
      if(AccountInfoDouble(ACCOUNT_MARGIN_FREE) < margin * 1.05)
         return(false);

      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);
      const bool ok = isBuy
                      ? g_cf_trade.Buy(lots, s.symbol, price, slPx, tpPx, comment)
                      : g_cf_trade.Sell(lots, s.symbol, price, slPx, tpPx, comment);
      if(!ok)
         return(false);
      lotsOut = lots;
      riskOut = riskMoney;
      return(true);
   }

   void Take(SCRTEntrySlot &s)
   {
      if(!InpTakeTrades || !s.ready || s.taken)
         return;
      if(!CRT_IsExecutionHost())
         return;
      if(CRT_WeekendClosed())
         return;
      // Strict: no new buy/sell during 3:45–4:45 PM Central (wide spreads).
      if(CRT_SpreadBlackout())
         return;
      // Red-folder (HIGH) news ± window — no new takes on that pair.
      if(CRT_NewsBlocksTake(s.symbol))
      {
         const datetime nowSkip = TimeCurrent();
         if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
         {
            s.orderTry = nowSkip;
            Print("CRT trade — skip ", PairName(s.symbol), " ",
                  TfSpoken(s.biasTf), " red-folder news window");
         }
         return;
      }
      ApplyStop(s); // Model 1A/1B
      const bool isBuy = (s.bias == CRT_BULLISH);
      // Turtle Bias / Ret only. Both Waiting → no take.
      // Else setup side must match Bias OR Ret (same symbol).
      {
         int biasDir = 0, retDir = 0;
         CCRTTurtleBias panel;
         panel.Dirs(s.symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf, biasDir, retDir);
         const int need = isBuy ? 1 : -1;
         if(biasDir == 0 && retDir == 0)
         {
            const datetime nowSkip = TimeCurrent();
            if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
            {
               s.orderTry = nowSkip;
               Print("CRT trade — skip ", PairName(s.symbol), " ",
                     TfSpoken(s.biasTf), " ", (isBuy ? "BUY" : "SELL"),
                     " Bias and Ret Waiting");
            }
            return;
         }
         if(biasDir != need && retDir != need)
         {
            const datetime nowSkip = TimeCurrent();
            if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
            {
               s.orderTry = nowSkip;
               Print("CRT trade — skip ", PairName(s.symbol), " ",
                     TfSpoken(s.biasTf), " ", (isBuy ? "BUY" : "SELL"),
                     " not aligned with Bias(", IntegerToString(biasDir),
                     ")/Ret(", IntegerToString(retDir), ")");
            }
            return;
         }
      }
      // Order TP is always TP2 (full CRT). TP1 is managed as 50% bank + BE.
      const double tp2 = TpFull(s);
      // Always Model 1A + 1B together.
      if(!Model1BothOk(s, tp2))
         return;
      // Do not take unless M1B offers at least 1:3 to full CRT (TP2).
      {
         const double m1bRr = LegRr(s.entry, s.slB, tp2);
         if(m1bRr + 1.0e-12 < 3.0)
         {
            const datetime nowSkip = TimeCurrent();
            if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
            {
               s.orderTry = nowSkip;
               Print("CRT trade — skip ", PairName(s.symbol), " ",
                     TfSpoken(s.biasTf), " M1B RR 1:",
                     DoubleToString(m1bRr, 2), " < 1:3 (TP2)");
            }
            return;
         }
      }
      if(!CRT_SpreadGood(s.symbol, s.entry, s.sl) ||
         !CRT_SpreadGood(s.symbol, s.entry, s.slB))
         return;
      if(!LiveTagged(s))
         return;

      const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
      const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;
      // Retest gate: at shared entry, still beyond the tighter (1A) SL.
      if(isBuy)
      {
         if(!(ask <= s.entry && bid > s.sl))
            return;
      }
      else
      {
         if(!(bid >= s.entry && ask < s.sl))
            return;
      }
      if(CRT_SymbolHasPosition(s.symbol))
         return;

      const datetime now = TimeCurrent();
      if(s.orderTry != 0 && (now - s.orderTry) < 15)
         return;

      const double price = isBuy ? ask : bid;
      const double tpPx = CRT_NormPx(s.symbol, tp2);
      const double point = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const long stops = SymbolInfoInteger(s.symbol, SYMBOL_TRADE_STOPS_LEVEL);
      const double minDist = (stops > 0 && point > 0.0) ? stops * point : 0.0;

      // Split TotalRisk equally: each Model 1 leg gets RiskPerEntry.
      const double riskEach = CRT_RiskPerEntry();
      double lotsA = 0.0, riskA = 0.0, lotsB = 0.0, riskB = 0.0;

      // Preflight both legs — never send only one (always 1A + 1B).
      double preA = 0.0, preRA = 0.0, preB = 0.0, preRB = 0.0;
      const double slA = CRT_NormPx(s.symbol, s.sl);
      const double slB = CRT_NormPx(s.symbol, s.slB);
      if(!CRT_CalcLotsRisk(s.symbol, isBuy, price, slA, riskEach, preA, preRA) ||
         !CRT_CalcLotsRisk(s.symbol, isBuy, price, slB, riskEach, preB, preRB))
      {
         s.orderTry = now;
         Print("CRT trade — ", s.symbol, " Model1A+1B lot preflight failed. Not sent.");
         return;
      }

      const bool okA = SendModel1Leg(s, isBuy, price, s.sl, tpPx, minDist,
                                     riskEach, "CRT M1A", lotsA, riskA);
      const bool okB = SendModel1Leg(s, isBuy, price, s.slB, tpPx, minDist,
                                     riskEach, "CRT M1B", lotsB, riskB);
      if(!okA || !okB)
      {
         s.orderTry = now;
         Print("CRT trade — ", s.symbol, " Model1A/1B incomplete A=",
               (okA ? "OK" : "FAIL"), " B=", (okB ? "OK" : "FAIL"),
               " ret=", g_cf_trade.ResultRetcode(), " ",
               g_cf_trade.ResultRetcodeDescription());
         // Still mark taken if either filled so we do not double-spam orders.
         if(!okA && !okB)
            return;
      }

      s.taken = true;
      s.fillPrice = price;
      s.tp1Done = false;
      s.tp1Time = 0;
      s.earlyBe = false;
      s.midTrail = false;
      s.m1aSlHit = false;
      s.m1bLockDone = false;
      if(s.retestTime <= 0)
         s.retestTime = now;
      CRT_XmlSetEntry(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime,
                      s.retestTime, price, Model1WiderSl(s));
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string side = isBuy ? "BUY" : "SELL";
      const double tp1Px = CRT_NormPx(s.symbol, MidRange(s));
      Print("CRT trade — ", PairName(s.symbol), " ", side, " ", TfSpoken(s.biasTf),
            ".crt | ", TfSpoken(s.cisdTf), " Confirm | filled @ ",
            DoubleToString(price, digits),
            " | M1A ", (okA ? "OK" : "FAIL"), " SL ", DoubleToString(s.sl, digits),
            " lots ", DoubleToString(lotsA, 2), " $", DoubleToString(riskA, 2),
            " | M1B ", (okB ? "OK" : "FAIL"), " SL ", DoubleToString(s.slB, digits),
            " lots ", DoubleToString(lotsB, 2), " $", DoubleToString(riskB, 2),
            " | TP1 ", DoubleToString(tp1Px, digits),
            " TP2 ", DoubleToString(tpPx, digits));
   }

   void TrackXml(SCRTEntrySlot &s)
   {
      if(s.xmlDone || s.confirmTime <= 0)
      {
         if(s.xmlDone)
         {
            ClearCisdMark(s);
            if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
               CRT_ClearInvalidBiasResidues();
         }
         return;
      }
      if(s.bias != CRT_BULLISH && s.bias != CRT_BEARISH)
         return;

      // CISD+confirm live inside the sweeper. Resolve them as soon as it closes
      // (before any "TP W/O CISD" path — Revalidate can hit TrackXml first).
      if(!s.ready)
         ResolveInsideSweeper(s);

      const string pair = PairName(s.symbol);
      const string tf = TfSpoken(s.biasTf);

      if(s.cisdTime > 0)
         CRT_XmlSetCisd(pair, tf, s.confirmTime, TfSpoken(s.cisdTf), s.cisdTime);
      if(s.ready && s.passTime > 0)
         CRT_XmlSetCisdConfirm(pair, tf, s.confirmTime, s.passTime);

      // CISD arrow/lines: painted only in PaintChartVisuals for the winning TF.
      // Do not PointCisd here — lower-TF buy marks were fighting bearish bias (blink).

      // TP W/O CISD only AFTER sweeper close AND in-window CISD+confirm failed.
      // While the sweeper is still forming, CISD/confirm are still part of it —
      // never journal "without CISD" during that window.
      if(!s.xmlDone && !s.ready && s.confirmTime > 0 &&
         SweeperBarClosed(s) &&
         (s.bias == CRT_BULLISH || s.bias == CRT_BEARISH))
      {
         if(HitFullSince(s))
         {
            CRT_XmlMarkTpWithoutCisd(pair, tf, s.confirmTime, true,
                                     "CRT completed > was not tagged > TP hit");
            CRT_BiasMarkSpent(s.symbol, s.biasTf, s.confirmTime);
            s.xmlDone = true;
            ClearCisdMark(s);
            if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
               CRT_ClearInvalidBiasResidues();
            return;
         }
         if(HitMidSince(s))
         {
            // Mid tagged without entry tag — keep open for possible full TP.
            const int xidx = CRT_XmlFind(CRT_XmlMakeId(pair, tf, s.confirmTime));
            if(xidx >= 0 && g_crtXml[xidx].outcome == "open" &&
               StringFind(g_crtXml[xidx].comment, "was not tagged") < 0)
            {
               g_crtXml[xidx].comment = "CRT completed > was not tagged > TP hit";
               CRT_XmlRewrite();
               CRT_XmlMirrorSheet(g_crtXml[xidx]);
            }
         }
      }

      // No TP/SL until retest. Arm only from retest bar forward (not from confirm).
      LatchRetest(s);
      if(s.retestTime <= 0)
         return;

      // Mid: M1A RR≥1:4 → SwingTrail (no bank); else TP1 50%+BE → TP2.
      // M1A SL + M1B live: at 1:2.5R lock M1B SL to 1:2R, run to TP2.
      if(s.ready && s.cisdClosed && s.passTime > 0 && s.cisdTime > 0)
      {
         const double mid = MidRange(s);
         const double full = TpFull(s);
         const double pt = SymbolInfoDouble(s.symbol, SYMBOL_POINT);

         SyncLiveLegs(s);

         // 0) M1A reaches 1:4R while CRT mid still ahead → BE both (no bank).
         ManageEarlyBeBoth(s);

         // 1) CRT mid — branch on M1A RR at mid.
         if(!s.tp1Done && !s.midTrail && mid > 0.0)
         {
            const double px = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
            const bool tp1Ahead = (px > 0.0) &&
                                  ((s.bias == CRT_BULLISH && mid > px) ||
                                   (s.bias == CRT_BEARISH && mid < px));
            if(!tp1Ahead)
            {
               s.tp1Done = true;
               s.tp1Time = TimeCurrent();
               CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1DualComment(s));
               Print("CRT TP1 — ", PairName(s.symbol), " skipped (entry past mid); → TP2");
            }
            else
            {
               const double lo = (pt > 0.0) ? (mid - pt) : (mid * 0.999999);
               const double hi = (pt > 0.0) ? (mid + pt) : (mid * 1.000001);
               const double tpHi = (s.bias == CRT_BULLISH) ? mid : hi;
               const double tpLo = (s.bias == CRT_BULLISH) ? lo : mid;
               if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, tpHi, tpLo))
               {
                  const double slA = Model1TighterSl(s);
                  const double m1aRr = LegRr(px, slA, mid);
                  if(m1aRr + 1.0e-12 >= 4.0)
                     ArmMidTrail(s, pair, tf, m1aRr);
                  else
                     BankTp1(s, pair, tf);
               }
            }
         }

         // 2) TP2 / Full TP — entire CRT extreme closes the setup.
         if(full > 0.0)
         {
            const double lo = (pt > 0.0) ? (full - pt) : (full * 0.999999);
            const double hi = (pt > 0.0) ? (full + pt) : (full * 1.000001);
            const double tpHi = (s.bias == CRT_BULLISH) ? full : hi;
            const double tpLo = (s.bias == CRT_BULLISH) ? lo : full;
            if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, tpHi, tpLo))
            {
               CRT_XmlMarkTpFull(pair, tf, s.confirmTime,
                                 FullTpDualComment(s, s.tp1Done));
               CRT_BiasMarkSpent(s.symbol, s.biasTf, s.confirmTime); // Full TP ends bias
               s.xmlDone = true;
               ClearCisdMark(s);
               if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
                  CRT_ClearInvalidBiasResidues();
               return;
            }
         }

         // 3) SL — 1A can die first (journal mid-update); setup fails on wider 1B.
         ApplyStop(s);
         const ENUM_TIMEFRAMES slTf = (s.cisdTf != PERIOD_CURRENT) ? s.cisdTf : s.biasTf;
         datetime slSince = s.retestTime;
         if((s.tp1Done || s.earlyBe) && s.tp1Time > 0)
            slSince = s.tp1Time;

         // 3a) M1A SL while M1B still open → update Result now (row stays live).
         // Skip after TP1 bank (both already BE). Mid-trail keeps M1A SL live.
         if(!s.tp1Done && !s.m1aSlHit)
         {
            const double slA = Model1TighterSl(s);
            const double slB = Model1WiderSl(s);
            if(slA > 0.0 && slB > 0.0 && MathAbs(slA - slB) > 0.0 &&
               CRT_XmlHitSlNow(s.symbol, slTf, s.bias, slSince, slA) &&
               !CRT_XmlHitSlNow(s.symbol, slTf, s.bias, slSince, slB))
            {
               s.m1aSlHit = true;
               CRT_XmlMarkM1aStopped(pair, tf, s.confirmTime);
               Print("CRT journal — ", PairName(s.symbol), " ", tf,
                     " M1A SL | M1B still open");
            }
         }

         // 3a2) After M1A dies: at M1B 1:2.5R lock SL to 1:2R, keep TP2.
         ManageM1bLock(s);

         // 3b) Wider stop (1B) or BE after early-1:4 / TP1 → final Result.
         double slWatch = Model1WiderSl(s);
         if(s.tp1Done || s.earlyBe)
         {
            const double be = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
            if(be > 0.0)
               slWatch = be;
         }
         else if(s.m1bLockDone)
         {
            const double px = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
            const double riskB = MathAbs(px - Model1WiderSl(s));
            if(px > 0.0 && riskB > 0.0)
            {
               if(s.bias == CRT_BULLISH)
                  slWatch = px + 2.0 * riskB;
               else if(s.bias == CRT_BEARISH)
                  slWatch = px - 2.0 * riskB;
            }
         }
         if(slWatch > 0.0 &&
            CRT_XmlHitSlNow(s.symbol, slTf, s.bias, slSince, slWatch))
         {
            // After early BE / TP1: journal BE (with M1A/M1B RR), not SL.
            if(s.tp1Done || s.earlyBe)
            {
               const string beOut = BeDualOutcome(s);
               CRT_XmlMarkFail(pair, tf, s.confirmTime, beOut,
                               beOut + " — runner stopped at entry");
            }
            else
               CRT_XmlMarkFail(pair, tf, s.confirmTime);
            CRT_BiasMarkSpent(s.symbol, s.biasTf, s.confirmTime); // SL/BE ends bias
            s.xmlDone = true;
            ClearCisdMark(s);
            if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
               CRT_ClearInvalidBiasResidues();
         }
      }
   }

   // M1A 1:4R before CRT mid → move both legs SL to entry (full size, TP kept).
   void ManageEarlyBeBoth(SCRTEntrySlot &s)
   {
      if(s.earlyBe || s.tp1Done || s.midTrail || s.xmlDone || s.m1aSlHit)
         return;

      const double entry = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
      const double slA = Model1TighterSl(s);
      const double mid = MidRange(s);
      const double risk = MathAbs(entry - slA);
      if(entry <= 0.0 || slA <= 0.0 || risk <= 0.0 || mid <= 0.0)
         return;

      // Only when mid is still ahead of entry (otherwise mid path owns it).
      const bool midAhead = (s.bias == CRT_BULLISH && mid > entry) ||
                            (s.bias == CRT_BEARISH && mid < entry);
      if(!midAhead)
         return;

      const double r4 = 4.0 * risk;
      double lvl4 = 0.0;
      bool hit4 = false;
      bool midAlready = false;

      if(s.bias == CRT_BULLISH)
      {
         lvl4 = entry + r4;
         // 1:4 must be before mid — else mid arrives first.
         if(lvl4 + 1.0e-12 >= mid)
            return;
         const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
         if(bid > 0.0 && bid + 1.0e-12 >= mid)
            midAlready = true;
         if(bid > 0.0 && bid + 1.0e-12 >= lvl4)
            hit4 = true;
         else if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, lvl4, entry))
            hit4 = true;
         if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, mid, entry))
            midAlready = true;
      }
      else if(s.bias == CRT_BEARISH)
      {
         lvl4 = entry - r4;
         if(lvl4 - 1.0e-12 <= mid)
            return;
         const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
         if(ask > 0.0 && ask - 1.0e-12 <= mid)
            midAlready = true;
         if(ask > 0.0 && ask - 1.0e-12 <= lvl4)
            hit4 = true;
         else if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, entry, lvl4))
            hit4 = true;
         if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime, entry, mid))
            midAlready = true;
      }
      if(!hit4 || midAlready || lvl4 <= 0.0)
         return;

      s.earlyBe = true;
      if(s.tp1Time <= 0)
         s.tp1Time = TimeCurrent();
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      Print("CRT early BE — ", PairName(s.symbol), " ", TfSpoken(s.biasTf),
            " M1A 1:4 before mid @ ", DoubleToString(lvl4, digits),
            " → both SL→entry (no bank)");

      if(!InpTakeTrades || !s.taken)
         return;

      const double be = CRT_NormPx(s.symbol, entry);
      const double tpKeepPlan = CRT_NormPx(s.symbol, TpFull(s));
      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;

         const double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         if(s.fillPrice <= 0.0 && openPx > 0.0)
            s.fillPrice = openPx;
         const double useBe = CRT_NormPx(s.symbol,
                                        (s.fillPrice > 0.0) ? s.fillPrice : openPx);
         const double curTp = PositionGetDouble(POSITION_TP);
         const double useTp = (curTp > 0.0) ? curTp : tpKeepPlan;
         if(useBe <= 0.0)
            continue;
         if(!g_cf_trade.PositionModify(t, useBe, useTp))
            Print("CRT early BE — modify failed ticket=",
                  IntegerToString((long)t), " ret=",
                  g_cf_trade.ResultRetcode(), " ",
                  g_cf_trade.ResultRetcodeDescription());
      }
   }

   // Live: M1A ticket gone while M1B still open → treat as M1A SL.
   void SyncLiveLegs(SCRTEntrySlot &s)
   {
      if(!s.taken || s.m1aSlHit || s.tp1Done || s.xmlDone)
         return;

      bool hasA = false;
      bool hasB = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;
         const string c = PositionGetString(POSITION_COMMENT);
         if(CommentIsM1A(c))
            hasA = true;
         if(CommentIsM1B(c))
            hasB = true;
      }
      if(!hasA && hasB)
      {
         s.m1aSlHit = true;
         CRT_XmlMarkM1aStopped(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime);
         Print("CRT live — ", PairName(s.symbol), " M1A closed | M1B still open");
      }
   }

   // Mid hit with M1A ≥1:4 RR: arm SwingTrail on M1A only — no 50% bank.
   void ArmMidTrail(SCRTEntrySlot &s, const string pair, const string tf,
                    const double m1aRr)
   {
      if(s.midTrail || s.tp1Done)
         return;

      s.midTrail = true;
      s.tp1Time = TimeCurrent();
      const string note = StringFormat(
         "Mid trail M1A 1:%d — no 50%% bank; SwingTrail on",
         (int)MathRound(m1aRr));
      CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, note);
      Print("CRT mid trail — ", PairName(s.symbol), " ", tf,
            " M1A RR≈1:", DoubleToString(m1aRr, 2),
            " ≥1:4 → SwingTrail (no 50% bank)");

      if(!InpTakeTrades || !s.taken)
         return;

      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;
         if(!CommentIsM1A(PositionGetString(POSITION_COMMENT)))
            continue;

         // Same key MTA reads — arms SwingTrail on next manage tick.
         GlobalVariableSet("CF_RUN_" + IntegerToString((long)t), 1.0);
         const double curSl = PositionGetDouble(POSITION_SL);
         const double curTp = PositionGetDouble(POSITION_TP);
         if(curTp > 0.0)
         {
            if(!g_cf_trade.PositionModify(t, curSl, 0.0))
               Print("CRT mid trail — clear TP failed ticket=",
                     IntegerToString((long)t), " ret=",
                     g_cf_trade.ResultRetcode());
         }
      }
   }

   // After M1A SL: when M1B reaches 1:2.5R, lock SL at 1:2R and keep TP2.
   void ManageM1bLock(SCRTEntrySlot &s)
   {
      if(!s.m1aSlHit || s.m1bLockDone || s.tp1Done || s.xmlDone)
         return;

      const double entry = (s.fillPrice > 0.0) ? s.fillPrice : s.entry;
      const double slB = Model1WiderSl(s);
      const double risk = MathAbs(entry - slB);
      if(entry <= 0.0 || slB <= 0.0 || risk <= 0.0)
         return;

      const double trigger = 2.5 * risk;
      const double lockDist = 2.0 * risk;
      double lockSl = 0.0;
      bool hit = false;
      if(s.bias == CRT_BULLISH)
      {
         lockSl = entry + lockDist;
         const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
         if(bid > 0.0 && bid + 1.0e-12 >= entry + trigger)
            hit = true;
         else if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime,
                                 entry + trigger, entry))
            hit = true;
      }
      else if(s.bias == CRT_BEARISH)
      {
         lockSl = entry - lockDist;
         const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
         if(ask > 0.0 && ask - 1.0e-12 <= entry - trigger)
            hit = true;
         else if(CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias, s.retestTime,
                                 entry, entry - trigger))
            hit = true;
      }
      if(!hit || lockSl <= 0.0)
         return;

      s.m1bLockDone = true;
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      Print("CRT M1B lock — ", PairName(s.symbol),
            " 1:2.5R → SL@1:2 ", DoubleToString(lockSl, digits),
            " | run to TP2");

      if(!InpTakeTrades || !s.taken)
         return;

      const double tpKeep = CRT_NormPx(s.symbol, TpFull(s));
      const double slPx = CRT_NormPx(s.symbol, lockSl);
      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;
         if(!CommentIsM1B(PositionGetString(POSITION_COMMENT)))
            continue;

         // Drop any early trail arm — M1B keeps fixed TP2 after lock.
         GlobalVariableDel("CF_RUN_" + IntegerToString((long)t));
         const double curTp = PositionGetDouble(POSITION_TP);
         const double useTp = (curTp > 0.0) ? curTp : tpKeep;
         if(!g_cf_trade.PositionModify(t, slPx, useTp))
            Print("CRT M1B lock — modify failed ticket=",
                  IntegerToString((long)t), " ret=",
                  g_cf_trade.ResultRetcode(), " ",
                  g_cf_trade.ResultRetcodeDescription());
      }
   }

   // TP1: close 50% of each live CRT leg (Model 1A + 1B) and move SL to entry.
   void BankTp1(SCRTEntrySlot &s, const string pair, const string tf)
   {
      if(s.tp1Done)
         return;

      if(!InpTakeTrades || !s.taken)
      {
         s.tp1Done = true;
         s.tp1Time = TimeCurrent();
         CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1DualComment(s));
         Print("CRT TP1 — ", PairName(s.symbol), " ", TfSpoken(s.biasTf),
               " banked (journal). SL→entry; runner to TP2.");
         return;
      }

      ulong tickets[];
      ArrayResize(tickets, 0);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol)
            continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;
         const int n = ArraySize(tickets);
         ArrayResize(tickets, n + 1);
         tickets[n] = t;
      }
      if(ArraySize(tickets) <= 0)
      {
         s.tp1Done = true;
         s.tp1Time = TimeCurrent();
         CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1DualComment(s));
         Print("CRT TP1 — ", PairName(s.symbol), " no live position to partial.");
         return;
      }

      double closedSum = 0.0;
      bool anyLeft = false;
      const double bePlan = CRT_NormPx(s.symbol,
                                      (s.fillPrice > 0.0) ? s.fillPrice : s.entry);
      const double tpKeepPlan = CRT_NormPx(s.symbol, TpFull(s));
      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);

      for(int k = 0; k < ArraySize(tickets); k++)
      {
         if(!PositionSelectByTicket(tickets[k]))
            continue;
         const double vol = PositionGetDouble(POSITION_VOLUME);
         const double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         const double curTp = PositionGetDouble(POSITION_TP);
         if(s.fillPrice <= 0.0 && openPx > 0.0)
            s.fillPrice = openPx;

         const double closed = CRT_CloseHalfPosition(s.symbol, tickets[k], vol);
         if(closed <= 0.0)
         {
            Print("CRT TP1 — ", PairName(s.symbol), " partial failed ticket=",
                  IntegerToString((long)tickets[k]), "; will retry");
            return;
         }
         closedSum += closed;

         if(!PositionSelectByTicket(tickets[k]))
            continue;
         anyLeft = true;
         const double be = CRT_NormPx(s.symbol,
                                     (s.fillPrice > 0.0) ? s.fillPrice : openPx);
         const double tpKeep = (curTp > 0.0) ? curTp : tpKeepPlan;
         if(be > 0.0 && !g_cf_trade.PositionModify(tickets[k], be, tpKeep))
         {
            Print("CRT TP1 — BE modify failed ", s.symbol, " ticket=",
                  IntegerToString((long)tickets[k]), " ret=",
                  g_cf_trade.ResultRetcode(), " ",
                  g_cf_trade.ResultRetcodeDescription());
         }
      }

      s.tp1Done = true;
      s.tp1Time = TimeCurrent();
      CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1DualComment(s));
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      Print("CRT TP1 — ", PairName(s.symbol),
            " closed ", DoubleToString(closedSum, 2),
            " lots (50% each leg), SL→entry ",
            DoubleToString(bePlan > 0.0 ? bePlan : s.entry, digits),
            anyLeft ? ", runners→TP2" : " (no runner left)");
   }

   void PollSlot(SCRTEntrySlot &s, const SCRTEngineConfig &base)
   {
      TrackXml(s);
      if(s.ready)
      {
         LogReady(s);
         Take(s);
         return;
      }
      if(s.confirmTime <= 0 || (s.bias != CRT_BULLISH && s.bias != CRT_BEARISH))
         return;
      // Do not drop a locked CISD on a temporary history gap — keep pointing until TP/SL.
      if(s.cisdTime != 0 && iBarShift(s.symbol, s.cisdTf, s.cisdTime, true) < 0)
      {
         datetime tmp[];
         CopyTime(s.symbol, s.cisdTf, 0, 100, tmp);
      }
      if(s.cisdTime == 0)
      {
         ENUM_TIMEFRAMES tfs[];
         const int nTf = CisdTfList(s.biasTf, tfs);
         bool anyReady = false;
         for(int i = 0; i < nTf; i++)
         {
            if(!CRT_SymbolReady(s.symbol, tfs[i]))
            {
               datetime tmp[];
               CopyTime(s.symbol, tfs[i], 0, 50, tmp);
            }
            if(CRT_SymbolReady(s.symbol, tfs[i]))
            {
               anyReady = true;
               break;
            }
         }
         if(!anyReady)
         {
            static datetime s_lastUk = 0;
            if(StringFind(s.symbol, "UK100") >= 0 && TimeCurrent() != s_lastUk)
            {
               s_lastUk = TimeCurrent();
               Print("CRT CISD wait — ", s.symbol, " ", TfSpoken(s.biasTf),
                     " no M5+ history yet");
            }
            return;
         }
      }
      else if(!CRT_SymbolReady(s.symbol, s.cisdTf))
      {
         datetime tmp[];
         CopyTime(s.symbol, s.cisdTf, 0, 50, tmp);
         if(!CRT_SymbolReady(s.symbol, s.cisdTf))
            return;
      }

      const datetime cisdBefore = s.cisdTime;
      const bool readyBefore = s.ready;
      // CISD+confirm locked from LTF inside HTF sweeper; then retest entry only.
      ResolveInsideSweeper(s);
      if(s.cisdTime != 0 && cisdBefore == 0)
         Print("CRT CISD (inside sweeper) — ", PairName(s.symbol), " ", TfSpoken(s.biasTf),
               " on ", TfSpoken(s.cisdTf), " @ ", TimeToString(s.cisdTime));
      if(s.ready && !readyBefore)
         Print("CRT CISD+confirm (inside sweeper) — ", PairName(s.symbol), " ",
               TfSpoken(s.biasTf), " pass=", TimeToString(s.passTime),
               " → wait retest");
      TrackXml(s);
      LogReady(s);
      Take(s);
      if(base.enableDebug && s.ready)
         return;
   }

   void RefreshOne(const string sym, const SCRTEngineConfig &base, const ENUM_TIMEFRAMES biasTf)
   {
      if(sym == "")
         return;
      if(!CRT_SymbolReady(sym, biasTf))
      {
         const int keep = Find(sym, biasTf);
         if(keep >= 0)
            m_slot[keep].seen = true;
         return;
      }

      SCRTEngineConfig cfg = base;
      cfg.tf = biasTf;
      cfg.enableDebug = false;
      CRT_ApplyTolerancesForSymbol(cfg, sym, SweepTolerancePoints, KeyLevelTolerancePoints);

      SCRTResult r;
      CRT_RunEngine(sym, cfg, r);
      if(r.status != STATUS_CONFIRMED)
         return;
      if(r.bias != CRT_BULLISH && r.bias != CRT_BEARISH)
         return;
      if(r.confirmationTime <= 0)
         return;
      Upsert(sym, biasTf, r);
   }

   void RefreshTf(string &symbols[], const SCRTEngineConfig &base, const ENUM_TIMEFRAMES biasTf)
   {
      for(int i = 0; i < m_count; i++)
      {
         if(m_slot[i].biasTf == biasTf)
            m_slot[i].seen = false;
      }

      // Chart symbol first — alert + journal the instant that TF candle closes.
      RefreshOne(_Symbol, base, biasTf);

      const int n = ArraySize(symbols);
      for(int i = 0; i < n; i++)
      {
         if(symbols[i] == _Symbol)
            continue;
         RefreshOne(symbols[i], base, biasTf);
      }

      for(int i = m_count - 1; i >= 0; i--)
      {
         if(m_slot[i].biasTf == biasTf && !m_slot[i].seen)
            RemoveAt(i);
      }
   }

   void Revalidate(const SCRTEngineConfig &base)
   {
      for(int i = m_count - 1; i >= 0; i--)
      {
         if(!CRT_SymbolReady(m_slot[i].symbol, m_slot[i].biasTf))
            continue;

         SCRTEngineConfig cfg = base;
         cfg.tf = m_slot[i].biasTf;
         cfg.enableDebug = false;
         CRT_ApplyTolerancesForSymbol(cfg, m_slot[i].symbol, SweepTolerancePoints, KeyLevelTolerancePoints);

         SCRTResult r;
         CRT_RunEngine(m_slot[i].symbol, cfg, r);
         const bool live = (r.status == STATUS_CONFIRMED &&
                            r.confirmationTime == m_slot[i].confirmTime &&
                            r.bias == m_slot[i].bias);
         TrackXml(m_slot[i]);
         if(!live)
         {
            // CISD confirmed → keep hunting TP1 / Full TP / SL (never Invalid).
            if(OutcomeLocked(m_slot[i]))
               continue;
            XmlInvalidIfOpen(m_slot[i], "CRT no longer live");
            RemoveAt(i);
            continue;
         }
         // Freeze CRT levels after CISD lock — same rule as Upsert.
         if(m_slot[i].cisdTime == 0 && !m_slot[i].ready)
         {
            m_slot[i].crtHigh = r.crtHigh;
            m_slot[i].crtLow = r.crtLow;
            m_slot[i].sweeperHigh = r.confirmationHigh;
            m_slot[i].sweeperLow = r.confirmationLow;
            m_slot[i].edge = CRT_NearTargetEdge(r.bias, r.rangeOpen, r.rangeClose,
                                               r.confirmationOpen, r.confirmationClose,
                                               r.crtHigh, r.crtLow);
            m_slot[i].touchTop = r.crtHigh;
            m_slot[i].touchBot = r.crtLow;
         }
         SetStop(m_slot[i], r);
      }
   }

public:
   CCRTEntry()
   {
      m_count = 0;
      m_lastCheck = 0;
      m_chartVisualsOn = false;
      m_cisdPaintSig = "";
      ArrayInitialize(m_biasBar, 0);
   }

   int Count() const { return(m_count); }

   // For chart cleanup: true while a live/invalid-not-yet-cleared setup still paints.
   bool HasLiveChartVisuals() const { return(ChartHasLiveVisualSlot()); }

   bool Ready(const string symbol, const ENUM_TIMEFRAMES biasTf, double &entry) const
   {
      entry = 0.0;
      const int idx = Find(symbol, biasTf);
      if(idx < 0 || !m_slot[idx].ready)
         return(false);
      entry = m_slot[idx].entry;
      return(true);
   }

   bool LiveKill(const SCRTEntrySlot &s) const
   {
      if(s.confirmTime <= 0 || (s.bias != CRT_BULLISH && s.bias != CRT_BEARISH))
         return(false);
      const datetime t0 = iTime(s.symbol, s.biasTf, 0);
      if(t0 <= s.confirmTime)
         return(false);

      const double h = iHigh(s.symbol, s.biasTf, 0);
      const double l = iLow(s.symbol, s.biasTf, 0);
      if(h <= 0.0 || l <= 0.0 || s.crtHigh <= s.crtLow)
         return(false);

      double pt = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      if(pt <= 0.0)
         pt = _Point;
      const double tol = (double)SweepTolerancePoints * pt;
      const double span = s.crtHigh - s.crtLow;
      // 50% of CRT H–L — forming bias candle counts before close.
      const double halfWay = (s.bias == CRT_BULLISH)
                             ? (s.crtLow + span * 0.50)
                             : (s.crtHigh - span * 0.50);

      if(s.bias == CRT_BULLISH)
      {
         if(CRT_IsSweepHigh(h, s.crtHigh, tol))
            return(true);
         if(s.edge > 0.0 && CRT_IsSweepHigh(h, s.edge, tol))
            return(true);
         if(CRT_IsSweepHigh(h, halfWay, tol))
            return(true);
         if(s.sweeperLow > 0.0 && CRT_IsSweepLow(l, s.sweeperLow, tol))
            return(true);
      }
      else
      {
         if(CRT_IsSweepLow(l, s.crtLow, tol))
            return(true);
         if(s.edge > 0.0 && CRT_IsSweepLow(l, s.edge, tol))
            return(true);
         if(CRT_IsSweepLow(l, halfWay, tol))
            return(true);
         if(s.sweeperHigh > 0.0 && CRT_IsSweepHigh(h, s.sweeperHigh, tol))
            return(true);
      }
      return(false);
   }

   // Rising edge at 12:00 AM Central clock — start looking for setups then.
   bool PollMidnightMonitorArm(const ENUM_TIMEFRAMES tf)
   {
      return(m_setup.PollArmOnMidnightClose(tf));
   }

   bool MidnightMonitoringArmed() const
   {
      return(m_setup.MonitoringArmed());
   }

   void Update(string &symbols[], const SCRTEngineConfig &base,
               const ENUM_CRT_BIAS setupBias = CRT_NONE)
   {
      if(ArraySize(symbols) >= 1)
      {
         CRT_SheetArm();

         for(int i = 0; i < 8; i++)
         {
            const ENUM_TIMEFRAMES tf = BiasTfAt(i);
            if(!CRT_BiasTfAllowed(tf))
               continue;
            const datetime bar = iTime(_Symbol, tf, 0);
            if(bar == 0 || bar == m_biasBar[i])
               continue;
            m_biasBar[i] = bar;
            RefreshTf(symbols, base, tf);
         }

         // Fast revalidate so journal/sheet picks up new/dead CRT quickly.
         const datetime now = TimeCurrent();
         if(m_lastCheck == 0 || (now - m_lastCheck) >= 2)
         {
            m_lastCheck = now;
            Revalidate(base);
         }

         for(int i = 0; i < m_count; i++)
            PollSlot(m_slot[i], base);

         for(int k = m_count - 1; k >= 0; k--)
         {
            // After CISD confirm, 50% is TP1 — not Invalid. Leave LiveKill alone.
            if(OutcomeLocked(m_slot[k]))
               continue;
            if(LiveKill(m_slot[k]))
            {
               XmlInvalidIfOpen(m_slot[k], "bias cleared / 50% path before CISD");
               RemoveAt(k);
            }
         }
      }

      // Always paint (setup line history does not need the watch list).
      PaintChartVisuals(setupBias);
      CRT_SetupArm();
   }
};

#endif
