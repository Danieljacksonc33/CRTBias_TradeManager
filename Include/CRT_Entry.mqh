//+------------------------------------------------------------------+
//| CRT_Entry.mqh — CISD OTE entry implementation.                   |
//| CISD + confirm form on LTF INSIDE the HTF sweeper window.        |
//| OTE retests after sweeper close; OTE2 enters on confirm close.   |
//| OTE stop: sweeper extreme. Require OTE2 RR >= 1:2 to C1 mid.   |
//| At midpoint both legs trail and their stops move to midpoint.   |
//| CISD ≥M15; H1/H2 use M5. D1→H4 (H1 fallback).                    |
//+------------------------------------------------------------------+
#ifndef CRT_ENTRY_MQH
#define CRT_ENTRY_MQH

#include "CRT_Risk.mqh"
#include "CRT_OteRisk.mqh"
#include "CRT_OtePriceBand.mqh"
#include "CRT_OteFresh.mqh"
#include "CRT_OteGate.mqh"
#include "CRT_OtePendingGuard.mqh"
#include "CRT_OteMidStop.mqh"
#include "CRT_JournalSeal.mqh"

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
   double          oteSl;      // Sweeper extreme stop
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
   double          entry;      // CISD wick/body entry
   datetime        passTime;
   datetime        retestTime; // first touch of entry after sweeper close
   bool            played;
   bool            tagged;
   bool            taken;       // OTE retest entry placed
   bool            ote2Taken;   // confirmation-close entry placed
   bool            oteLimitAttempted;
   bool            ote2LimitAttempted;
   double          ote2FillPrice;
   double          ote2ReferencePrice;
   bool            ote2RiskChecked;
   bool            ote2RiskQualified;
   double          readySignalPrice;
   datetime        ote2Time;
   datetime        ote2OrderTry;
   bool            ote2LateLogged;
   double          fillPrice; // live fill (BE after TP1)
   bool            tp1Done;   // TP1 banked (50%) + SL→entry
   ulong           tp1BankedTicket1;
   ulong           tp1BankedTicket2;
   datetime        tp1Time;   // when TP1 banked (BE SL arms from here)
   bool            midBeDone; // both CRT entries moved to BE at C1 mid
   bool            midTrail;  // midpoint hit — trail, no partial close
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

#ifndef CRT_TRADE_MAGIC
#define CRT_TRADE_MAGIC 880011
#endif

// Defined in CRT_News.mqh (included from CRT_Objects after this file).
bool CRT_NewsBlocksTake(const string symbol);
bool CRT_IsOteSweeperInSessionUtc(const datetime utc);

bool CRT_IsExecutionHost()
{
   if((bool)MQLInfoInteger(MQL_TESTER))
      return(true);
   return((bool)TerminalInfoInteger(TERMINAL_VPS));
}

bool CRT_TakeTradesEnabled()
{
   if((bool)MQLInfoInteger(MQL_TESTER))
      return(InpTesterTakeTrades);
   return(InpTakeTrades);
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
      if((ulong)PositionGetInteger(POSITION_MAGIC) == CRT_TRADE_MAGIC)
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
string CRT_Tp1TicketBankKey(const ulong ticket)
{
   return("CRT_TP1_" +
          IntegerToString((long)AccountInfoInteger(ACCOUNT_LOGIN)) + "_" +
          IntegerToString((long)CRT_TRADE_MAGIC) + "_" +
          IntegerToString((long)ticket));
}

double CRT_CloseHalfPosition(const string symbol, const ulong ticket,
                             const double volume, bool &skippedOut)
{
   skippedOut = false;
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
      {
         skippedOut = true;
         return(0.0);
      }
      half = CRT_NormalizeLots(symbol, volume - minL);
      if(half < minL)
      {
         skippedOut = true;
         return(0.0);
      }
   }

   g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
   g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
   g_cf_trade.SetTypeFillingBySymbol(symbol);
   const bool sent = g_cf_trade.PositionClosePartial(ticket, half);
   const uint retcode = g_cf_trade.ResultRetcode();
   if(!sent || (retcode != TRADE_RETCODE_DONE &&
                retcode != TRADE_RETCODE_DONE_PARTIAL))
   {
      Print("CRT TP1 — partial close failed ", symbol, " ret=",
            retcode, " ", g_cf_trade.ResultRetcodeDescription());
      return(0.0);
   }
   double remaining = 0.0;
   if(PositionSelectByTicket(ticket))
      remaining = PositionGetDouble(POSITION_VOLUME);
   const double closed = volume - remaining;
   if(closed <= 1.0e-8)
   {
      Print("CRT TP1 — partial close returned success without reducing volume ",
            symbol, " ticket=", IntegerToString((long)ticket));
      return(0.0);
   }
   return(closed);
}

#include "CRT_Setup.mqh"

class CCRTEntry
{
   CCRT_OtePendingGuard m_pendingGuard;
private:
   SCRTEntrySlot   m_slot[CRT_ENTRY_MAX];
   int             m_count;
   datetime        m_biasBar[10]; // H3+ plus H1/H2 OTE scans
   datetime        m_lastCheck;
   datetime        m_lastOteGatePoll;
   bool            m_chartVisualsOn; // edge-trigger residue clear (no per-tick blink)
   string          m_cisdPaintSig;   // only rebuild CISD marks when best slot changes
   CCRTSetup       m_setup;

   ENUM_TIMEFRAMES BiasTfAt(const int index) const
   {
      // H3+ CRT plus H1/H2 OTE-only scans.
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
         case 8: return(PERIOD_H2);
         case 9: return(PERIOD_H1);
      }
      return(PERIOD_CURRENT);
   }

   bool EntryBiasTfAllowed(const ENUM_TIMEFRAMES tf) const
   {
      return(tf == PERIOD_H1 || tf == PERIOD_H2 || CRT_BiasTfAllowed(tf));
   }

   bool OteSessionRequired(const ENUM_TIMEFRAMES tf) const
   {
      return(tf == PERIOD_H1 || tf == PERIOD_H2);
   }

   // Existing setups keep an M15 floor; H1/H2 OTE scans use M5.
   ENUM_TIMEFRAMES CisdFloorM15(const ENUM_TIMEFRAMES tf) const
   {
      if(tf == PERIOD_CURRENT)
         return(PERIOD_M15);
      if(PeriodSeconds(tf) > 0 && PeriodSeconds(tf) < PeriodSeconds(PERIOD_M15))
         return(PERIOD_M15);
      return(tf);
   }

   ENUM_TIMEFRAMES CisdFloorForBiasTf(const ENUM_TIMEFRAMES tf,
                                      const ENUM_TIMEFRAMES biasTf) const
   {
      if(biasTf == PERIOD_H1 || biasTf == PERIOD_H2)
      {
         if(tf == PERIOD_CURRENT || PeriodSeconds(tf) < PeriodSeconds(PERIOD_M5))
            return(PERIOD_M5);
         return(tf);
      }
      return(CisdFloorM15(tf));
   }

   bool CisdTfAllowed(const ENUM_TIMEFRAMES tf,
                      const ENUM_TIMEFRAMES biasTf) const
   {
      return(tf != PERIOD_CURRENT &&
             PeriodSeconds(tf) >=
                PeriodSeconds((biasTf == PERIOD_H1 || biasTf == PERIOD_H2)
                              ? PERIOD_M5 : PERIOD_M15));
   }

   string Tp1OteComment(const SCRTEntrySlot &s) const
   {
      const double entry = EntryPriceForJournal(s);
      const double mid = MidRange(s);
      return(CRT_XmlOteTp1Comment(entry, s.oteSl, mid));
   }

   string FullTpOteComment(const SCRTEntrySlot &s, const bool hadTp1) const
   {
      const double entry = EntryPriceForJournal(s);
      return(CRT_XmlOteFullTpComment(entry, s.oteSl, TpFull(s), hadTp1));
   }

   // Outcome when runner dies at BE after TP1 (not SL).
   string BeOteOutcome(const SCRTEntrySlot &s) const
   {
      const double entry = EntryPriceForJournal(s);
      return(CRT_XmlOteBeOutcome(entry, s.oteSl, MidRange(s)));
   }

   ENUM_TIMEFRAMES CisdTf(const ENUM_TIMEFRAMES biasTf) const
   {
      // H1/H2 use M5; all other OTE scans retain the M15 floor.
      ENUM_TIMEFRAMES tf = PERIOD_CURRENT;
      if(biasTf == PERIOD_MN1) tf = PERIOD_H4;
      else if(biasTf == PERIOD_W1)  tf = PERIOD_H1;
      else if(biasTf == PERIOD_D1)  tf = PERIOD_H4;
      else if(biasTf == PERIOD_H12) tf = PERIOD_M15;
      else if(biasTf == PERIOD_H8)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H6)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H4)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H3)  tf = PERIOD_M15;
      else if(biasTf == PERIOD_H2)  tf = PERIOD_M5;
      else if(biasTf == PERIOD_H1)  tf = PERIOD_M5;
      return(CisdFloorForBiasTf(tf, biasTf));
   }

   // Primary + fallback. H1/H2 use M5 only; no fallback.
   // D1: H4 primary, H1 fallback.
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

      if(secondary != PERIOD_CURRENT)
         secondary = CisdFloorForBiasTf(secondary, biasTf);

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

   bool OteLegOk(const SCRTEntrySlot &s, const double slPx, const double tp) const
   {
      if(s.entry <= 0.0 || slPx <= 0.0 || tp <= 0.0)
         return(false);
      if(s.bias == CRT_BULLISH)
         return(slPx < s.entry && tp > s.entry);
      if(s.bias == CRT_BEARISH)
         return(slPx > s.entry && tp < s.entry);
      return(false);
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

   bool CommentIsOTE(const string comment) const
   {
      return(StringFind(comment, "OTE") >= 0 || StringFind(comment, "M1B") >= 0);
   }

   bool CurrentTurtleSide(const string symbol, int &side) const
   {
      side = 0;
      int biasDir = 0, retDir = 0;
      CCRTTurtleBias panel;
      if(!panel.Dirs(symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf,
                     biasDir, retDir))
         return(false);
      side = (biasDir != 0 ? biasDir : retDir);
      return(true);
   }

   bool HasOtePosition(const string symbol) const
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) == symbol &&
            (ulong)PositionGetInteger(POSITION_MAGIC) == CRT_TRADE_MAGIC &&
            CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            return(true);
      }
      return(false);
   }

   bool HasAnyEntry(const SCRTEntrySlot &s) const
   {
      return(s.taken || s.ote2Taken);
   }

   void RecoverOpenOtePositions(SCRTEntrySlot &s)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket) ||
            PositionGetString(POSITION_SYMBOL) != s.symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC)
            continue;
         const string comment = PositionGetString(POSITION_COMMENT);
         if(!CRT_OteGateSameSetup(comment, s.biasTf, s.confirmTime))
            continue;
         const double open = PositionGetDouble(POSITION_PRICE_OPEN);
         const datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
         const bool ote2 = StringFind(comment, "CRT OTE2|") == 0;
         const bool newlyRecovered = ote2 ? !s.ote2Taken : !s.taken;
         if((ote2 ? !s.ote2Taken : !s.taken) &&
            !CRT_OteMidRrQualified(s.bias == CRT_BULLISH, open,
                                   CRT_NormPx(s.symbol, s.oteSl), MidRange(s)))
            PrintFormat("CRT OTE: %s actual fill does not verify at least 2R with the original stop.", s.symbol);
         if(ote2)
         {
            s.ote2Taken = true;
            s.ote2FillPrice = open;
            s.ote2Time = opened;
            CRT_OteRecordActualFill(s.bias == CRT_BULLISH, open,
                                    CRT_NormPx(s.symbol, s.oteSl), MidRange(s),
                                    s.ote2RiskChecked, s.ote2RiskQualified,
                                    s.ote2ReferencePrice);
         }
         else
         {
            s.taken = true;
            s.fillPrice = open;
            s.retestTime = opened;
            s.ote2Taken = true;
         }
         if(newlyRecovered)
            CRT_XmlSetEntry(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime,
                            opened, open, s.oteSl);
         if(GlobalVariableCheck("CF_RUN_" + IntegerToString((long)ticket)))
         {
            s.midTrail = true;
            if(s.tp1Time <= 0)
               s.tp1Time = TimeCurrent();
         }
      }
   }

   bool Tp1TicketBanked(const SCRTEntrySlot &s, const ulong ticket) const
   {
      if(ticket == 0)
         return(false);
      return(ticket == s.tp1BankedTicket1 || ticket == s.tp1BankedTicket2 ||
             GlobalVariableCheck(CRT_Tp1TicketBankKey(ticket)));
   }

   void MarkTp1TicketBanked(SCRTEntrySlot &s, const ulong ticket)
   {
      if(s.tp1BankedTicket1 == 0)
         s.tp1BankedTicket1 = ticket;
      else if(s.tp1BankedTicket2 == 0 && s.tp1BankedTicket1 != ticket)
         s.tp1BankedTicket2 = ticket;

      const string key = CRT_Tp1TicketBankKey(ticket);
      ResetLastError();
      if(GlobalVariableSet(key, (double)TimeCurrent()) <= 0)
         PrintFormat("CRT TP1 — could not persist banked ticket #%I64u: error=%d",
                     ticket, GetLastError());
   }

   double EntryPriceForJournal(const SCRTEntrySlot &s) const
   {
      if(s.fillPrice > 0.0)
         return(s.fillPrice);
      if(s.ote2FillPrice > 0.0)
         return(s.ote2FillPrice);
      return(s.entry);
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
      // TP1 mid + TP2 full, with the OTE stop.
      const double tp1 = MidRange(s);
      const double tp2 = TpFull(s);
      double slDraw = s.oteSl;
      const double slDrawB = 0.0;
      if(s.tp1Done)
      {
         const double be = s.midBeDone ? FirstBreakEvenLevel(s) :
                           EntryPriceForJournal(s);
         if(be > 0.0)
            slDraw = be;
      }
      CRT_CisdMarkUpdate(s.symbol, s.biasTf, s.cisdTf, s.cisdTime, s.bias,
                         s.cisdHigh, s.cisdLow, tp1, tp2, slDraw, slDrawB,
                         s.entry, s.ote2ReferencePrice, true);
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
      s.oteSl = 0.0;
      s.passTime = 0;
      s.retestTime = 0;
      s.played = false;
      s.tagged = false;
      s.taken = false;
      s.ote2Taken = false;
      s.oteLimitAttempted = false;
      s.ote2LimitAttempted = false;
      s.ote2FillPrice = 0.0;
      s.ote2ReferencePrice = 0.0;
      s.ote2RiskChecked = false;
      s.ote2RiskQualified = false;
      s.readySignalPrice = 0.0;
      s.ote2Time = 0;
      s.ote2OrderTry = 0;
      s.ote2LateLogged = false;
      s.fillPrice = 0.0;
      s.tp1Done = false;
      s.tp1BankedTicket1 = 0;
      s.tp1BankedTicket2 = 0;
      s.tp1Time = 0;
      s.midBeDone = false;
      s.midTrail = false;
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
      XmlInvalidIfOpen(m_slot[index], "setup removed before CISD confirm");
      ClearCisdMark(m_slot[index]);
      const int last = m_count - 1;
      if(index != last)
         m_slot[index] = m_slot[last];
      m_count = last;
      if(!ChartHasLiveVisualSlot())
         CRT_ClearInvalidBiasResidues();
   }

   void DropFilteredAt(const int index)
   {
      if(index < 0 || index >= m_count)
         return;
      if(HasAnyEntry(m_slot[index]) && HasOtePosition(m_slot[index].symbol))
      {
         m_slot[index].seen = true;
         return;
      }
      if(!m_slot[index].xmlDone && m_slot[index].confirmTime > 0)
         CRT_XmlMarkRuleClose(PairName(m_slot[index].symbol),
                              TfSpoken(m_slot[index].biasTf),
                              m_slot[index].confirmTime);
      ClearCisdMark(m_slot[index]);
      const int last = m_count - 1;
      if(index != last)
         m_slot[index] = m_slot[last];
      m_count = last;
      if(!ChartHasLiveVisualSlot())
         CRT_ClearInvalidBiasResidues();
   }

   void PruneUnseenAt(const int index)
   {
      if(index < 0 || index >= m_count)
         return;
      if(OteSessionRequired(m_slot[index].biasTf) &&
         (m_slot[index].confirmTime <= 0 ||
          !CRT_IsOteSweeperInSessionUtc(
             CRT_BrokerToUtc(m_slot[index].confirmTime))))
      {
         DropFilteredAt(index);
         return;
      }
      int allowedSide = 0;
      if(!CurrentTurtleSide(m_slot[index].symbol, allowedSide))
      {
         m_slot[index].seen = true;
         return;
      }
      if(allowedSide == 0 || allowedSide != (int)m_slot[index].bias)
      {
         DropFilteredAt(index);
         return;
      }
      RemoveAt(index);
   }

   void Upsert(const string symbol, const ENUM_TIMEFRAMES biasTf, const SCRTResult &r)
   {
      const int existing = Find(symbol, biasTf);
      const datetime sweepTime = (r.sweepTime > 0 ? r.sweepTime :
                                  r.confirmationTime);
      if(OteSessionRequired(biasTf) &&
         (sweepTime <= 0 ||
          !CRT_IsOteSweeperInSessionUtc(CRT_BrokerToUtc(sweepTime))))
      {
         DropFilteredAt(existing);
         return;
      }
      int allowedSide = 0;
      if(!CurrentTurtleSide(symbol, allowedSide))
      {
         if(existing >= 0)
            m_slot[existing].seen = true;
         return;
      }
      if(allowedSide == 0 || allowedSide != (int)r.bias)
      {
         DropFilteredAt(existing);
         return;
      }

      const ENUM_TIMEFRAMES cisd = CisdTf(biasTf);
      if(cisd == PERIOD_CURRENT)
         return;

      int idx = existing;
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
         m_slot[idx].ote2Taken = false;
         m_slot[idx].oteLimitAttempted = false;
         m_slot[idx].ote2LimitAttempted = false;
         m_slot[idx].ote2FillPrice = 0.0;
         m_slot[idx].ote2ReferencePrice = 0.0;
         m_slot[idx].ote2RiskChecked = false;
         m_slot[idx].ote2RiskQualified = false;
         m_slot[idx].readySignalPrice = 0.0;
         m_slot[idx].ote2Time = 0;
         m_slot[idx].ote2OrderTry = 0;
         m_slot[idx].ote2LateLogged = false;
         m_slot[idx].fillPrice = 0.0;
         m_slot[idx].tp1Done = false;
         m_slot[idx].tp1BankedTicket1 = 0;
         m_slot[idx].tp1BankedTicket2 = 0;
         m_slot[idx].tp1Time = 0;
         m_slot[idx].midBeDone = false;
         m_slot[idx].midTrail = false;
         m_slot[idx].orderTry = 0;
         m_slot[idx].oteSl = 0.0;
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
      const bool previousCisdLocked =
         (m_slot[idx].cisdTime > 0 || m_slot[idx].ready);
      if(previousCisdLocked && prevConf == r.confirmationTime &&
         prevBias != r.bias)
      {
         // A refreshed CRT result must not reverse a confirmed CISD setup.
         m_slot[idx].seen = true;
         return;
      }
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
         if(r.bias == CRT_BULLISH || r.bias == CRT_BEARISH)
            m_slot[idx].bias = r.bias;
      }
      m_slot[idx].confirmTime = r.confirmationTime;
      if(r.keyName != "")
         m_slot[idx].keyName = r.keyName;
      SetStop(m_slot[idx], r);
      m_slot[idx].seen = true;

   }

   // Refresh OTE entry and sweeper stop once CISD OHLC is known.
   void SetStop(SCRTEntrySlot &s, const SCRTResult &r)
   {
      // Do not overwrite frozen CRT levels after CISD is locked.
      if(s.cisdTime == 0 && !s.ready &&
         r.crtHigh > 0.0 && r.crtLow > 0.0 && r.crtHigh > r.crtLow)
      {
         s.crtHigh = r.crtHigh;
         s.crtLow  = r.crtLow;
      }
      if(s.cisdTime == 0 && !s.ready &&
         (r.bias == CRT_BULLISH || r.bias == CRT_BEARISH))
         s.bias = r.bias;
      ApplyStop(s);
   }

   // Keep the CISD wick/body entry; OTE uses the sweeper extreme as its stop.
   // Buy wick = lower wick (through CRT low). Sell wick = upper wick (through CRT high).
   // Wick > body → entry at body (buy: body top / sell: body bottom).
   // Body >= wick → entry at CISD extreme.
   void ApplyStop(SCRTEntrySlot &s)
   {
      s.oteSl = 0.0;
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
            s.entry = bodyTop;
         }
         else
         {
            s.entry = s.cisdHigh;
         }
         s.oteSl = s.sweeperLow;
      }
      else
      {
         const double wick = s.cisdHigh - bodyTop; // upper wick through CRT
         if(wick > body)
         {
            s.entry = bodyBot;
         }
         else
         {
            s.entry = s.cisdLow;
         }
         s.oteSl = s.sweeperHigh;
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
      return(CRT_OteSweeperExpectedClose(s.confirmTime, s.biasTf));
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

   bool FreshSweeper(const SCRTEntrySlot &s) const
   {
      MqlTick tick;
      if((!(bool)MQLInfoInteger(MQL_TESTER) &&
          !(bool)TerminalInfoInteger(TERMINAL_CONNECTED)) ||
         !SymbolInfoTick(s.symbol, tick))
         return(false);
      return(CRT_OteFreshSweeper(s.confirmTime, SweeperCloseTime(s), g_crtLiveAt,
                                 TimeCurrent(), tick.time,
                                 iTime(s.symbol, s.biasTf, 1)));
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

   // Lock CISD+confirm inside the sweeper; entries wait for its close.
   void ResolveInsideSweeper(SCRTEntrySlot &s)
   {
      if(s.ready)
         return;
      if(s.confirmTime <= 0 || s.crtHigh <= 0.0 || s.crtLow <= 0.0 || s.crtHigh <= s.crtLow)
         return;

      const datetime winStart = SweeperOpen(s);
      const datetime winEnd = SweeperCloseTime(s);
      if(winEnd <= winStart)
         return;

      // --- CISD not locked yet: first touch on primary LTF, else next TF ---
      // H1/H2 use M5; other setup TFs retain the M15 floor.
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
            if(!CisdTfAllowed(tfs[i], s.biasTf))
               continue;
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

         bestTf = CisdFloorForBiasTf(bestTf, s.biasTf);
         if(!CisdTfAllowed(bestTf, s.biasTf))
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

      ApplyStop(s);
      const double tpCheck = TpFull(s);
      if(!OteLegOk(s, s.oteSl, tpCheck))
      {
         Print("CRT OTE skip — ", PairName(s.symbol), " ", TfSpoken(s.biasTf),
               " invalid entry/stop/TP geometry");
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

      ApplyStop(s);

      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string side = (s.bias == CRT_BULLISH) ? "Buy" : "Sell";
      const double tp1 = MidRange(s);
      const double tp2 = TpFull(s);
      const double tp = TpPrimary(s);
      const bool qualifies = m_setup.Qualifies(s, tp);
      const string id = IntegerToString((long)s.confirmTime);

      // CISD alert on confirm; entry waits for the OTE retest.
      if(!s.logged)
      {
         s.logged = true;
         string prices = "OTE Entry:" + DoubleToString(s.entry, digits);
         if(s.oteSl > 0.0)
            prices += ", OTE SL:" + DoubleToString(s.oteSl, digits);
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
      if(CRT_TakeTradesEnabled())
      {
         s.sheetSent = true;
         return;
      }
      if(!CRT_SpreadGood(s.symbol, s.entry, s.oteSl))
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
      if(s.oteSl > 0.0)
         slTxt = "OTE:" + DoubleToString(s.oteSl, digits);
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

   void LogQualifiedReady(SCRTEntrySlot &s)
   {
      if(s.logged || s.readySignalPrice <= 0.0)
         return;
      s.logged = true;
      const string side = (s.bias == CRT_BULLISH ? "Buy" : "Sell");
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string msg = StringFormat("%s %s. Entry: %s SL: %s, mid50 = %s, TP = %s",
                                      PairName(s.symbol), side,
                                      DoubleToString(s.readySignalPrice, digits),
                                      DoubleToString(s.oteSl, digits),
                                      DoubleToString(MidRange(s), digits),
                                      DoubleToString(TpFull(s), digits));
      CRT_TradeReadyNotify(msg, s.symbol, s.biasTf, s.confirmTime);
      if(!CRT_XmlCanWrite())
      {
         PrintFormat("CRT ready journal skipped: %s %s journal disabled or this chart is not the active writer.",
                     s.symbol, TfSpoken(s.biasTf));
         return;
      }
      string structure = "Waiting", trend = "Waiting";
      CCRTTurtleBias panel;
      panel.Words(s.symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf, structure, trend);
      const int shift = iBarShift(s.symbol, s.biasTf, s.confirmTime, true);
      if(shift < 1)
      {
         PrintFormat("CRT ready journal skipped: %s sweeper history unavailable.", s.symbol);
         return;
      }
      const string pair = PairName(s.symbol), tf = TfSpoken(s.biasTf);
      CRT_XmlBiasOpen(pair, tf, side, s.confirmTime, s.crtHigh, s.crtLow,
                      iOpen(s.symbol, s.biasTf, shift), iClose(s.symbol, s.biasTf, shift),
                      structure, trend, s.keyName, s.symbol);
      CRT_XmlSetCisd(pair, tf, s.confirmTime, TfSpoken(s.cisdTf), s.cisdTime);
      CRT_XmlSetCisdConfirm(pair, tf, s.confirmTime, s.passTime);
   }

   bool HasSetupOte2(const SCRTEntrySlot &s, const bool isBuy) const
   {
      return(m_pendingGuard.HasOte2(s.symbol, CRT_TRADE_MAGIC, isBuy,
                                    s.biasTf, s.confirmTime));
   }

   bool OteLimitHistoryClear(const SCRTEntrySlot &s, const string leg) const
   {
      if(s.confirmTime <= 0 || !HistorySelect(s.confirmTime, TimeCurrent() + 60))
         return(false);
      for(int i = 0; i < HistoryOrdersTotal(); i++)
      {
         const ulong ticket = HistoryOrderGetTicket(i);
         long magic = 0, type = 0;
         string symbol = "", held = "";
         if(ticket == 0 || !HistoryOrderGetInteger(ticket, ORDER_MAGIC, magic) ||
            !HistoryOrderGetInteger(ticket, ORDER_TYPE, type) ||
            !HistoryOrderGetString(ticket, ORDER_SYMBOL, symbol) ||
            !HistoryOrderGetString(ticket, ORDER_COMMENT, held))
            return(false);
         if(CRT_OteLimitHistoryBlocks(magic, symbol, type, held, CRT_TRADE_MAGIC,
                                      s.symbol, s.biasTf, s.confirmTime, leg))
            return(false);
      }
      return(true);
   }

   void SendOteLimit(SCRTEntrySlot &s, const bool isBuy, const double limit,
                     const double sl, const double tp, const double lots,
                     const string leg, const double token)
   {
      long modes = 0, expirations = 0;
      if(!SymbolInfoInteger(s.symbol, SYMBOL_ORDER_MODE, modes) ||
         !SymbolInfoInteger(s.symbol, SYMBOL_EXPIRATION_MODE, expirations) ||
         !CRT_OteLimitCapabilities(modes, expirations) ||
         !OteLimitHistoryClear(s, leg))
      {
         if(leg == "CRT OTE2") s.readySignalPrice = 0.0;
         CRT_OteGateRelease(token);
         PrintFormat("CRT OTE limit skipped: %s lacks required order/expiry support or prior attempt is uncertain.", s.symbol);
         return;
      }
      const datetime now = TimeTradeServer();
      if(now <= 0)
      {
         if(leg == "CRT OTE2") s.readySignalPrice = 0.0;
         CRT_OteGateRelease(token);
         return;
      }
      if(leg == "CRT OTE2")
         s.ote2LimitAttempted = true;
      else
         s.oteLimitAttempted = true;

      MqlTradeRequest request = {};
      MqlTradeResult result = {};
      request.action = TRADE_ACTION_PENDING;
      request.symbol = s.symbol;
      request.magic = CRT_TRADE_MAGIC;
      request.volume = lots;
      request.type = isBuy ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
      request.price = limit;
      request.sl = sl;
      request.tp = tp;
      request.type_filling = ORDER_FILLING_RETURN;
      request.type_time = ORDER_TIME_SPECIFIED;
      request.expiration = now + 5;
      request.comment = CRT_OteGateComment(leg, s.biasTf, s.confirmTime);
      if(leg == "CRT OTE2" && !FreshSweeper(s))
      {
         s.readySignalPrice = 0.0;
         CRT_OteGateRelease(token);
         return;
      }
      const bool sent = OrderSend(request, result);
      if(leg == "CRT OTE")
         PrintFormat("CRT OTE1 %s: broker fill can race OTE2 closure and cancellation; no atomic OCO is available.", s.symbol);
      ulong order = result.order;
      bool orderScanAmbiguous = false;
      if(order == 0 && result.deal != 0 && HistoryDealSelect(result.deal))
         order = (ulong)HistoryDealGetInteger(result.deal, DEAL_ORDER);
      if(order == 0)
      {
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            const ulong candidate = OrderGetTicket(i);
            if(candidate == 0 || !OrderSelect(candidate))
            {
               order = 0;
               orderScanAmbiguous = true;
               break;
            }
            if(OrderGetString(ORDER_SYMBOL) == s.symbol &&
               OrderGetInteger(ORDER_MAGIC) == CRT_TRADE_MAGIC &&
               CRT_OteGateCommentMatches(OrderGetString(ORDER_COMMENT), request.comment))
            {
               if(order != 0)
               {
                  order = 0;
                  orderScanAmbiguous = true;
                  break;
               }
               order = candidate;
            }
         }
      }
      if(orderScanAmbiguous)
      {
         if(leg == "CRT OTE2") s.readySignalPrice = 0.0;
         PrintFormat("CRT OTE limit %s: ambiguous order scan; gate remains locked for reconciliation.", s.symbol);
         m_pendingGuard.Scan(CRT_TRADE_MAGIC, true);
         return;
      }
      if(leg == "CRT OTE2" &&
         !CRT_OteReadyOrderAccepted(sent, result.retcode, order, result.deal))
         s.readySignalPrice = 0.0;
      if((order != 0 || result.deal != 0) &&
         !CRT_OteGateStoreTickets(token, order, result.deal))
         PrintFormat("CRT OTE limit %s: could not persist tickets; gate remains fenced until reconciled.", s.symbol);
      if(CRT_OteLimitDefinitivelyRejected(result.retcode, order, result.deal))
         CRT_OteGateFinish(token, false, 0, 0);
      else
         CRT_OteGateFinish(token, true, order, result.deal);
      if(leg == "CRT OTE")
         m_pendingGuard.Scan(CRT_TRADE_MAGIC, true);
      PrintFormat("CRT OTE limit %s: sent=%d ret=%u order=%I64u expires=%s; 2.5R applies only to requested price, not guaranteed fill.",
                  s.symbol, (int)sent, result.retcode, order,
                  TimeToString(request.expiration, TIME_DATE | TIME_SECONDS));
   }

   bool SendOteTrade(SCRTEntrySlot &s, const bool isBuy, const double price,
                     const double slRaw, const double tpPx, const double minDist,
                     const double riskMoneyWanted, const string comment,
                     double &lotsOut, double &riskOut)
   {
      lotsOut = 0.0;
      riskOut = 0.0;
      if(comment == "CRT OTE2" && (!FreshSweeper(s) ||
                                  (s.logged && !CRT_TakeTradesEnabled())))
         return(false);
      const double slPx = CRT_NormPx(s.symbol, slRaw);
      if(slPx <= 0.0)
         return(false);
      long executionMode = 0;
      int deviation = 0;
      double worstPrice = 0.0;
      const double point = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const double tick = SymbolInfoDouble(s.symbol, SYMBOL_TRADE_TICK_SIZE);
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      if(!MathIsValidNumber(point) || point <= 0.0 ||
         !SymbolInfoInteger(s.symbol, SYMBOL_TRADE_EXEMODE, executionMode))
         return(false);
      const bool limitMode = CRT_OteLimitModeSupported(executionMode);
      if(limitMode && ((comment == "CRT OTE2" && s.ote2LimitAttempted) ||
                       (comment == "CRT OTE" && s.oteLimitAttempted)))
         return(false);
      const bool priceOk = limitMode
         ? CRT_OteLimitPrice(executionMode, isBuy, price, slPx, MidRange(s),
                             tpPx, minDist, tick, digits, worstPrice)
         : CRT_OtePriceBand(executionMode, isBuy, price, slPx, MidRange(s),
                            tpPx, minDist, point, tick, digits,
                            InpSlippagePoints, deviation, worstPrice);
      if(!priceOk)
      {
         PrintFormat("CRT OTE skipped: %s has unsupported execution or no safe bounded price band.", s.symbol);
         return(false);
      }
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
      if(!OteLegOk(s, slPx, tpPx))
         return(false);
      if(!CRT_SpreadGood(s.symbol, price, slPx))
         return(false);

      double lots = 0.0;
      double riskMoney = 0.0;
      if(!CRT_CalcLotsRisk(s.symbol, isBuy, worstPrice, slPx, riskMoneyWanted, lots, riskMoney))
      {
         PrintFormat("CRT OTE skipped: %s risk-based lot calculation failed.", s.symbol);
         return(false);
      }

      double margin = 0.0;
      const ENUM_ORDER_TYPE marginType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      ResetLastError();
      if(!OrderCalcMargin(marginType, s.symbol, lots, worstPrice, margin))
      {
         PrintFormat("CRT OTE skipped: %s margin calculation failed (error %d).", s.symbol, GetLastError());
         return(false);
      }
      if(AccountInfoDouble(ACCOUNT_MARGIN_FREE) < margin * 1.05)
      {
         PrintFormat("CRT OTE skipped: %s insufficient free margin.", s.symbol);
         return(false);
      }

      double gateToken = 0.0;
      if(!CRT_OteGateAcquire(s.symbol, s.biasTf, s.confirmTime, gateToken))
         return(false);
      bool legExists = true;
      if(!CRT_OteGateLegExists(s.symbol, s.biasTf, s.confirmTime, comment, legExists) ||
         legExists)
      {
         CRT_OteGateRelease(gateToken);
         return(false);
      }
      if(comment == "CRT OTE" && !HasSetupOte2(s, isBuy))
      {
         CRT_OteGateRelease(gateToken);
         PrintFormat("CRT OTE skipped: %s has no open OTE2 for this setup.", s.symbol);
         return(false);
      }
      bool sealed = true;
      if(!CRT_JournalSealReadState(s.symbol, s.biasTf, s.confirmTime, CRT_TRADE_MAGIC, sealed) ||
         sealed)
      {
         CRT_OteGateRelease(gateToken);
         PrintFormat("CRT OTE skipped: %s setup is sealed or its journal state is unavailable.", s.symbol);
         return(false);
      }
      long currentMode = 0;
      if(!SymbolInfoInteger(s.symbol, SYMBOL_TRADE_EXEMODE, currentMode) ||
         currentMode != executionMode ||
         (!CRT_OteExecutionModeSupported(currentMode) && !CRT_OteLimitModeSupported(currentMode)))
      {
         CRT_OteGateRelease(gateToken);
         PrintFormat("CRT OTE skipped: %s execution mode changed.", s.symbol);
         return(false);
      }
      if(comment == "CRT OTE2")
      {
         long modes = 0, expirations = 0;
         if(!FreshSweeper(s) ||
            (limitMode && (!SymbolInfoInteger(s.symbol, SYMBOL_ORDER_MODE, modes) ||
                           !SymbolInfoInteger(s.symbol, SYMBOL_EXPIRATION_MODE, expirations) ||
                           !CRT_OteLimitCapabilities(modes, expirations) ||
                           !OteLimitHistoryClear(s, comment))))
         {
            CRT_OteGateRelease(gateToken);
            return(false);
         }
         s.readySignalPrice = (limitMode ? worstPrice : price);
      }
      if(!CRT_TakeTradesEnabled())
      {
         CRT_OteGateRelease(gateToken);
         if(comment == "CRT OTE2" && !CRT_OteGatePoll(s.symbol))
         {
            s.readySignalPrice = 0.0;
            PrintFormat("CRT ready alert skipped: %s gate release is not confirmed.", s.symbol);
         }
         return(false);
      }
      if(limitMode)
      {
         SendOteLimit(s, isBuy, worstPrice, slPx, tpPx, lots, comment, gateToken);
         return(false);
      }
      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetAsyncMode(false);
      g_cf_trade.SetDeviationInPoints((ulong)deviation);
      g_cf_trade.SetTypeFilling(ORDER_FILLING_FOK);
      const string orderComment = CRT_OteGateComment(comment, s.biasTf, s.confirmTime);
      if(comment == "CRT OTE2" && !FreshSweeper(s))
      {
         s.readySignalPrice = 0.0;
         CRT_OteGateRelease(gateToken);
         return(false);
      }
      const bool ok = isBuy
                      ? g_cf_trade.Buy(lots, s.symbol, price, slPx, tpPx, orderComment)
                      : g_cf_trade.Sell(lots, s.symbol, price, slPx, tpPx, orderComment);
      const uint retcode = g_cf_trade.ResultRetcode();
      const bool accepted = ok && (retcode == TRADE_RETCODE_DONE ||
                                   retcode == TRADE_RETCODE_DONE_PARTIAL);
      const double actualPrice = g_cf_trade.ResultPrice();
      const double actualVolume = g_cf_trade.ResultVolume();
      if(accepted &&
         !CRT_OteReportedFillValid(isBuy, price, actualPrice, actualVolume, lots,
                                   slPx, MidRange(s), tpPx, minDist, point, deviation))
      {
         if(comment == "CRT OTE2") s.readySignalPrice = 0.0;
         PrintFormat("CRT OTE: %s fill details missing or outside protected band; gate locked for reconciliation.", s.symbol);
         return(false);
      }
      if(comment == "CRT OTE2" &&
         !CRT_OteReadyOrderAccepted(ok, retcode, g_cf_trade.ResultOrder(), g_cf_trade.ResultDeal()))
         s.readySignalPrice = 0.0;
      CRT_OteGateFinishResult(gateToken, retcode,
                              g_cf_trade.ResultOrder(), g_cf_trade.ResultDeal());
      if(!accepted)
      {
         PrintFormat("CRT OTE order not confirmed: %s ret=%u %s",
                     s.symbol, retcode, g_cf_trade.ResultRetcodeDescription());
         return(false);
      }
      lotsOut = actualVolume;
      riskOut = riskMoney * actualVolume / lots;
      return(true);
   }

   bool SendOte2Trade(SCRTEntrySlot &s, const double tp2,
                      const double riskMoneyWanted)
   {
      const datetime closed = SweeperCloseTime(s);
      const datetime nowCheck = TimeCurrent();
      if(!s.ote2LateLogged && !s.ote2Taken && !s.ote2LimitAttempted &&
         !s.logged && s.passTime > 0 && s.cisdTime > 0 && s.cisdClosed &&
         closed > g_crtLiveAt && g_crtLiveAt > 0 && nowCheck > closed + 1)
      {
         s.ote2LateLogged = true;
         PrintFormat("CRT OTE2 skipped: %s %s evaluated %d seconds after sweeper close; fresh entry window expired.",
                     s.symbol, TfSpoken(s.biasTf), (int)(nowCheck - closed));
      }
      if(s.ote2Taken || s.passTime <= 0 || s.cisdTime <= 0 || !s.cisdClosed ||
         !SweeperBarClosed(s) || !FreshSweeper(s))
         return(false);

      const datetime now = TimeCurrent();
      if(s.ote2OrderTry != 0 && (now - s.ote2OrderTry) < 15)
         return(false);

      const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
      const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return(false);

      const bool isBuy = (s.bias == CRT_BULLISH);
      const double price = isBuy ? ask : bid;
      const double slPx = CRT_NormPx(s.symbol, s.oteSl);
      const double tpPx = CRT_NormPx(s.symbol, tp2);
      const double mid = MidRange(s);
      const double point = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const long stops = SymbolInfoInteger(s.symbol, SYMBOL_TRADE_STOPS_LEVEL);
      const double minDist = (stops > 0 && point > 0.0) ? stops * point : 0.0;
      const bool geometryOk = isBuy
         ? (slPx < price - minDist && mid > price && tpPx > price + minDist)
         : (slPx > price + minDist && mid < price && mid > 0.0 && tpPx < price - minDist);
      if(!s.ote2RiskChecked)
      {
         s.ote2RiskChecked = true;
         s.ote2ReferencePrice = price;
         s.ote2RiskQualified = geometryOk && CRT_OteMidRrQualified(isBuy, price, slPx, mid);
      }
      if(!geometryOk || !s.ote2RiskQualified ||
         !CRT_OteBothMidRrQualified(isBuy, s.entry, price, slPx, mid))
      {
         s.ote2OrderTry = now;
         PrintFormat("CRT OTE2 skipped: %s %s midpoint 2R check failed; OTE1=%.*f OTE2=%.*f SL=%.*f midpoint=%.*f.",
                     s.symbol, TfSpoken(s.biasTf), (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS), s.entry,
                     (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS), price,
                     (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS), slPx,
                     (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS), mid);
         return(false);
      }
      if(!CRT_SpreadGood(s.symbol, price, slPx))
         return(false);
      double lots = 0.0, actualRisk = 0.0;
      const bool entered = SendOteTrade(s, isBuy, price, slPx, tpPx, minDist,
                                        riskMoneyWanted, "CRT OTE2", lots, actualRisk);
      LogQualifiedReady(s);
      if(!entered)
      {
         s.ote2OrderTry = now;
         return(false);
      }

      s.ote2Taken = true;
      s.ote2FillPrice = (g_cf_trade.ResultPrice() > 0.0 ?
                          g_cf_trade.ResultPrice() : price);
      s.ote2Time = now;
      CRT_XmlSetEntry(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime,
                      s.ote2Time, s.ote2FillPrice, s.oteSl);
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      Print("CRT OTE2 — ", PairName(s.symbol), " ",
            (isBuy ? "BUY" : "SELL"), " at confirmation close @ ",
            DoubleToString(s.ote2FillPrice, digits), " | SL ",
            DoubleToString(slPx, digits), " | TP2 ",
            DoubleToString(tpPx, digits), " lots ",
            DoubleToString(lots, 2), " $", DoubleToString(actualRisk, 2));
      return(true);
   }

   void MarkBiasRuleClose(const string symbol)
   {
      if(HasOtePosition(symbol))
         return;

      int best = -1;
      for(int i = 0; i < m_count; i++)
      {
         if(m_slot[i].symbol != symbol || !HasAnyEntry(m_slot[i]) ||
            m_slot[i].xmlDone)
            continue;
         if(best < 0 || m_slot[i].confirmTime > m_slot[best].confirmTime)
            best = i;
      }
      if(best < 0)
         return;

      CRT_XmlMarkRuleClose(PairName(symbol), TfSpoken(m_slot[best].biasTf),
                           m_slot[best].confirmTime);
      m_slot[best].xmlDone = true;
      ClearCisdMark(m_slot[best]);
   }

   void ForceCloseMisalignedOtePositions()
   {
      if(!InpForceCloseMisalignedOte)
         return;

      static datetime lastCheck = 0;
      static datetime lastFailureLog = 0;
      const datetime now = TimeCurrent();
      if(now == 0 || now == lastCheck)
         return;
      lastCheck = now;

      string checkedSymbols[];
      int checkedBias[];
      int checkedRet[];
      bool checkedReady[];

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;

         const string symbol = PositionGetString(POSITION_SYMBOL);
         if((ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC ||
            !CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;

         const long type = PositionGetInteger(POSITION_TYPE);
         if(type != POSITION_TYPE_BUY && type != POSITION_TYPE_SELL)
            continue;
         const int positionSide = (type == POSITION_TYPE_BUY ? 1 : -1);

         int cacheIndex = -1;
         for(int k = 0; k < ArraySize(checkedSymbols); k++)
         {
            if(checkedSymbols[k] == symbol)
            {
               cacheIndex = k;
               break;
            }
         }
         if(cacheIndex < 0)
         {
            cacheIndex = ArraySize(checkedSymbols);
            ArrayResize(checkedSymbols, cacheIndex + 1);
            ArrayResize(checkedBias, cacheIndex + 1);
            ArrayResize(checkedRet, cacheIndex + 1);
            ArrayResize(checkedReady, cacheIndex + 1);
            checkedSymbols[cacheIndex] = symbol;
            checkedBias[cacheIndex] = 0;
            checkedRet[cacheIndex] = 0;
            CCRTTurtleBias panel;
            checkedReady[cacheIndex] =
               panel.Dirs(symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf,
                          checkedBias[cacheIndex], checkedRet[cacheIndex]);
         }
         if(!checkedReady[cacheIndex])
            continue;

         const int requiredSide = (checkedBias[cacheIndex] != 0 ?
                                   checkedBias[cacheIndex] :
                                   checkedRet[cacheIndex]);
         if(requiredSide == positionSide)
            continue;

         g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
         g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
         g_cf_trade.SetTypeFillingBySymbol(symbol);
         const ulong deviation = (ulong)MathMax(0, InpSlippagePoints);
         const bool closed = g_cf_trade.PositionClose(ticket, deviation);
         const uint retcode = g_cf_trade.ResultRetcode();
         if(!closed || (retcode != TRADE_RETCODE_DONE &&
                        retcode != TRADE_RETCODE_DONE_PARTIAL))
         {
            if(lastFailureLog == 0 || now - lastFailureLog >= 30)
            {
               lastFailureLog = now;
               PrintFormat("CRT rule guard: failed to close misaligned OTE #%I64u %s; Bias=%d Ret=%d; ret=%u %s",
                           ticket, symbol, checkedBias[cacheIndex],
                           checkedRet[cacheIndex], retcode,
                           g_cf_trade.ResultRetcodeDescription());
            }
            continue;
         }

         PrintFormat("CRT rule guard: closed misaligned OTE #%I64u %s; side=%s Bias=%d Ret=%d",
                     ticket, symbol,
                     (positionSide > 0 ? "BUY" : "SELL"),
                     checkedBias[cacheIndex], checkedRet[cacheIndex]);
         MarkBiasRuleClose(symbol);
      }
   }

   void Take(SCRTEntrySlot &s)
   {
      RecoverOpenOtePositions(s);
      if(!s.ready || s.xmlDone)
         return;
      if(s.bias != CRT_BULLISH && s.bias != CRT_BEARISH)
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
      ApplyStop(s);
      const bool isBuy = (s.bias == CRT_BULLISH);
      // Turtle Bias / Ret only. Both Waiting → no take.
      // An active Bias takes precedence; use Ret Bias only while Bias waits.
      {
         int biasDir = 0, retDir = 0;
         CCRTTurtleBias panel;
         if(!panel.Dirs(s.symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf,
                        biasDir, retDir))
            return;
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
         const bool aligned = (biasDir != 0 ? biasDir == need : retDir == need);
         if(!aligned)
         {
            const datetime nowSkip = TimeCurrent();
            if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
            {
               s.orderTry = nowSkip;
               Print("CRT trade — skip ", PairName(s.symbol), " ",
                     TfSpoken(s.biasTf), " ", (isBuy ? "BUY" : "SELL"),
                     " not aligned with active Bias(", IntegerToString(biasDir),
                     ")/Ret(", IntegerToString(retDir), ")");
            }
            return;
         }
      }
      // Order TP starts at the full CRT; midpoint activates trailing.
      const double tp2 = TpFull(s);
      if(!OteLegOk(s, s.oteSl, tp2))
         return;
      const double riskPerLeg = CRT_RiskMoneyTarget() * 0.5;

      // OTE2 enters at market after both confirmation and sweeper close.
      if(!s.ote2Taken && !s.tp1Done && !s.midTrail &&
         s.passTime > 0 && s.cisdClosed)
         SendOte2Trade(s, tp2, riskPerLeg);

      // OTE keeps its original retest entry and may coexist with OTE2.
      if(!CRT_TakeTradesEnabled() || s.taken || !s.ote2Taken ||
         !HasSetupOte2(s, s.bias == CRT_BULLISH) ||
         s.tp1Done || s.midTrail || !LiveTagged(s))
         return;

      // OTE uses the OTE2 qualification; its retest entry is more favorable.
      if(!s.ote2RiskChecked || !s.ote2RiskQualified)
      {
         const datetime nowSkip = TimeCurrent();
         if(s.orderTry == 0 || (nowSkip - s.orderTry) >= 60)
         {
            s.orderTry = nowSkip;
            const double ote2Rr = LegRr(s.ote2ReferencePrice, s.oteSl, MidRange(s));
            Print("CRT trade — skip ", PairName(s.symbol), " ",
                  TfSpoken(s.biasTf), " OTE: OTE2 RR 1:",
                  DoubleToString(ote2Rr, 2),
                  " below 1:2 (CRT midpoint)");
         }
         return;
      }

      const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
      const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;
      // Retest gate: price must remain beyond the OTE stop.
      if(isBuy)
      {
         if(!(ask <= s.entry && bid > s.oteSl))
            return;
      }
      else if(!(bid >= s.entry && ask < s.oteSl))
         return;
      if(!CRT_SpreadGood(s.symbol, s.entry, s.oteSl))
         return;

      const datetime now = TimeCurrent();
      if(s.orderTry != 0 && (now - s.orderTry) < 15)
         return;

      const double price = isBuy ? ask : bid;
      const double mid = MidRange(s);
      if(!CRT_OteMidRrQualified(isBuy, price, s.oteSl, mid))
         return;
      const double tpPx = CRT_NormPx(s.symbol, tp2);
      const double point = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
      const long stops = SymbolInfoInteger(s.symbol, SYMBOL_TRADE_STOPS_LEVEL);
      const double minDist = (stops > 0 && point > 0.0) ? stops * point : 0.0;
      double preLots = 0.0, preRisk = 0.0;
      const double oteSl = CRT_NormPx(s.symbol, s.oteSl);
      if(!CRT_CalcLotsRisk(s.symbol, isBuy, price, oteSl, riskPerLeg,
                           preLots, preRisk))
      {
         s.orderTry = now;
         Print("CRT OTE trade — ", s.symbol, " lot preflight failed. Not sent.");
         return;
      }

      double lots = 0.0, actualRisk = 0.0;
      if(!SendOteTrade(s, isBuy, price, s.oteSl, tpPx, minDist,
                       riskPerLeg, "CRT OTE", lots, actualRisk))
      {
         s.orderTry = now;
         return;
      }

      s.taken = true;
      s.fillPrice = (g_cf_trade.ResultPrice() > 0.0 ?
                     g_cf_trade.ResultPrice() : price);
      s.tp1Done = false;
      s.tp1Time = 0;
      s.midBeDone = false;
      s.midTrail = false;
      if(s.retestTime <= 0)
         s.retestTime = now;
      CRT_XmlSetEntry(PairName(s.symbol), TfSpoken(s.biasTf), s.confirmTime,
                      s.retestTime, price, s.oteSl);
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      const string side = isBuy ? "BUY" : "SELL";
      const double tp1Px = CRT_NormPx(s.symbol, MidRange(s));
      Print("CRT trade — ", PairName(s.symbol), " ", side, " ", TfSpoken(s.biasTf),
            ".crt | ", TfSpoken(s.cisdTf), " Confirm | filled @ ",
            DoubleToString(price, digits),
            " | OTE SL ", DoubleToString(s.oteSl, digits),
            " lots ", DoubleToString(lots, 2), " $", DoubleToString(actualRisk, 2),
            " | TP1 ", DoubleToString(tp1Px, digits),
            " TP2 ", DoubleToString(tpPx, digits));
   }

   void TrackXml(SCRTEntrySlot &s)
   {
      RecoverOpenOtePositions(s);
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
      if(!s.xmlDone && !s.ready && !HasAnyEntry(s) &&
         !HasOtePosition(s.symbol) && s.confirmTime > 0 &&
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

      // A ready signal without a broker entry is not a trade outcome.
      if(!HasAnyEntry(s))
         return;

      // OTE uses its retest time; OTE2 management starts at its fill.
      LatchRetest(s);
      datetime managementStart = 0;
      if(s.taken && s.retestTime > 0)
         managementStart = s.retestTime;
      if(s.ote2Taken && s.ote2Time > 0 &&
         (managementStart <= 0 || s.ote2Time < managementStart))
         managementStart = s.ote2Time;
      if(managementStart <= 0 && s.retestTime > 0)
         managementStart = s.retestTime;
      if(managementStart <= 0)
         return;

      if(s.ready && s.cisdClosed && s.passTime > 0 && s.cisdTime > 0)
      {
         const double mid = MidRange(s);
         const double full = TpFull(s);
         const double pt = SymbolInfoDouble(s.symbol, SYMBOL_POINT);

         const double bid = SymbolInfoDouble(s.symbol, SYMBOL_BID);
         const double ask = SymbolInfoDouble(s.symbol, SYMBOL_ASK);
         const bool midHit = mid > 0.0 && bid > 0.0 && ask > 0.0 &&
            (s.bias == CRT_BULLISH ? bid >= mid : ask <= mid);
         if(midHit && !s.midTrail && HasAnyEntry(s) && HasOtePosition(s.symbol))
         {
            ArmMidTrail(s, pair, tf, WorstOpenOteRr(s, mid));
         }
         else if(s.midTrail)
            ArmMidTrail(s, pair, tf, 0.0);
         if(s.midTrail && !s.midBeDone)
            MoveOtePositionsToBreakeven(s);

         // 2) TP2 / Full TP — entire CRT extreme closes the setup.
         if(full > 0.0)
         {
            const double lo = (pt > 0.0) ? (full - pt) : (full * 0.999999);
            const double hi = (pt > 0.0) ? (full + pt) : (full * 1.000001);
            const double tpHi = (s.bias == CRT_BULLISH) ? full : hi;
            const double tpLo = (s.bias == CRT_BULLISH) ? lo : full;
            if(!HasOtePosition(s.symbol) &&
               CRT_XmlHitTpNow(s.symbol, s.biasTf, s.bias,
                               managementStart, tpHi, tpLo))
            {
               CRT_XmlMarkTpFull(pair, tf, s.confirmTime,
                                 FullTpOteComment(s, s.tp1Done));
               CRT_BiasMarkSpent(s.symbol, s.biasTf, s.confirmTime); // Full TP ends bias
               s.xmlDone = true;
               ClearCisdMark(s);
               if(s.symbol == _Symbol && !ChartHasLiveVisualSlot())
                  CRT_ClearInvalidBiasResidues();
               return;
            }
         }

         // 3) OTE stop or the ratcheted profit-lock closes the setup.
         ApplyStop(s);
         const ENUM_TIMEFRAMES slTf = (s.cisdTf != PERIOD_CURRENT) ? s.cisdTf : s.biasTf;
         datetime slSince = managementStart;
         if(s.midBeDone && s.tp1Time > 0)
            slSince = s.tp1Time;

         double slWatch = s.oteSl;
         if(s.midBeDone)
         {
            slWatch = mid;
         }
         if(slWatch > 0.0 && !HasOtePosition(s.symbol) &&
            CRT_XmlHitSlNow(s.symbol, slTf, s.bias, slSince, slWatch))
         {
            if(s.midBeDone)
            {
               CRT_XmlMarkFail(pair, tf, s.confirmTime, "Midpoint Stop",
                               "OTE runner stopped at CRT midpoint");
            }
            else if(s.tp1Done)
               CRT_XmlMarkFail(pair, tf, s.confirmTime, "SL Hit",
                               "OTE SL Hit — breakeven was not confirmed");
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

   bool MidAheadOfAllEntries(const SCRTEntrySlot &s, const double mid) const
   {
      bool found = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC ||
            !CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;
         const double open = PositionGetDouble(POSITION_PRICE_OPEN);
         if(open <= 0.0)
            continue;
         found = true;
         if((s.bias == CRT_BULLISH && mid <= open) ||
            (s.bias == CRT_BEARISH && mid >= open))
            return(false);
      }
      if(found)
         return(true);

      if(s.taken && s.fillPrice > 0.0 &&
         ((s.bias == CRT_BULLISH && mid <= s.fillPrice) ||
          (s.bias == CRT_BEARISH && mid >= s.fillPrice)))
         return(false);
      if(s.ote2Taken && s.ote2FillPrice > 0.0 &&
         ((s.bias == CRT_BULLISH && mid <= s.ote2FillPrice) ||
          (s.bias == CRT_BEARISH && mid >= s.ote2FillPrice)))
         return(false);
      const double entry = (s.taken && s.fillPrice > 0.0) ?
                           s.fillPrice : s.ote2FillPrice;
      if(entry > 0.0)
         return(s.bias == CRT_BULLISH ? mid > entry : mid < entry);
      return(s.entry > 0.0 &&
             (s.bias == CRT_BULLISH ? mid > s.entry : mid < s.entry));
   }

   double WorstOpenOteRr(const SCRTEntrySlot &s, const double target) const
   {
      double worst = 1.0e100;
      bool found = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC ||
            !CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;
         const double open = PositionGetDouble(POSITION_PRICE_OPEN);
         const double rr = LegRr(open, s.oteSl, target);
         if(rr <= 0.0)
            return(0.0);
         if(rr < worst)
            worst = rr;
         found = true;
      }
      if(found)
         return(worst);

      if(s.taken && s.fillPrice > 0.0)
         worst = MathMin(worst, LegRr(s.fillPrice, s.oteSl, target));
      if(s.ote2Taken && s.ote2FillPrice > 0.0)
         worst = MathMin(worst, LegRr(s.ote2FillPrice, s.oteSl, target));
      if(worst < 1.0e100)
         return(worst);
      return(LegRr(s.entry, s.oteSl, target));
   }

   bool MoveOtePositionsToBreakeven(SCRTEntrySlot &s)
   {
      bool allMoved = true;
      bool found = false;
      g_cf_trade.SetExpertMagicNumber(CRT_TRADE_MAGIC);
      g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
      g_cf_trade.SetTypeFillingBySymbol(s.symbol);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC ||
            !CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;

         found = true;
         const double currentSl = PositionGetDouble(POSITION_SL);
         const double tp = PositionGetDouble(POSITION_TP);
         const double tickSize = SymbolInfoDouble(s.symbol, SYMBOL_TRADE_TICK_SIZE);
         const double mid = MidRange(s);
         const double stop = tickSize > 0.0
            ? (s.bias == CRT_BULLISH ? MathCeil(mid / tickSize - 1.0e-10)
                                     : MathFloor(mid / tickSize + 1.0e-10)) * tickSize
            : mid;
         const double be = CRT_NormPx(s.symbol, stop);
         const bool alreadyAtOrBeyondBe = (s.bias == CRT_BULLISH ?
            currentSl >= be : (currentSl > 0.0 && currentSl <= be));
         if(alreadyAtOrBeyondBe)
            continue;

         if(be <= 0.0)
         {
            allMoved = false;
            Print("CRT midpoint stop — modify failed ticket=",
                  IntegerToString((long)ticket), " invalid midpoint price.");
            continue;
         }
         const bool modified = g_cf_trade.PositionModify(ticket, be, tp);
         const uint retcode = g_cf_trade.ResultRetcode();
         if(!modified || (retcode != TRADE_RETCODE_DONE &&
                          retcode != TRADE_RETCODE_NO_CHANGES))
         {
            allMoved = false;
            Print("CRT midpoint stop — modify failed ticket=",
                  IntegerToString((long)ticket), " ret=",
                  retcode, " ", g_cf_trade.ResultRetcodeDescription());
         }
      }
      s.midBeDone = allMoved;
      if(!found)
         s.midBeDone = true;
      if(s.midBeDone && s.tp1Time <= 0)
         s.tp1Time = TimeCurrent();
      return(s.midBeDone);
   }

   double FirstBreakEvenLevel(const SCRTEntrySlot &s) const
   {
      double level = 0.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket))
            continue;
         if(PositionGetString(POSITION_SYMBOL) != s.symbol ||
            (ulong)PositionGetInteger(POSITION_MAGIC) != CRT_TRADE_MAGIC ||
            !CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;
         const double open = PositionGetDouble(POSITION_PRICE_OPEN);
         if(open <= 0.0)
            continue;
         if(level <= 0.0 ||
            (s.bias == CRT_BULLISH ? open > level : open < level))
            level = open;
      }
      if(level > 0.0)
         return(level);
      if(s.taken && s.fillPrice > 0.0)
         level = s.fillPrice;
      if(s.ote2Taken && s.ote2FillPrice > 0.0 &&
         (level <= 0.0 ||
          (s.bias == CRT_BULLISH ? s.ote2FillPrice > level :
                                   s.ote2FillPrice < level)))
         level = s.ote2FillPrice;
      return(level > 0.0 ? level : s.entry);
   }

   void ArmMidTrail(SCRTEntrySlot &s, const string pair, const string tf,
                    const double oteRr)
   {
      if(s.tp1Done)
         return;

      if(!s.midTrail)
      {
         s.midTrail = true;
         s.tp1Time = TimeCurrent();
         const string note = StringFormat(
            "Mid trail OTE 1:%d — no 50%% bank; SwingTrail on",
            (int)MathRound(oteRr));
         CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, note);
         Print("CRT mid trail — ", PairName(s.symbol), " ", tf,
               " OTE RR≈1:", DoubleToString(oteRr, 2),
               " → SwingTrail (no 50% bank)");
      }

      if(!HasAnyEntry(s))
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
         if(!CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;

         const ulong positionId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         if(!CRT_OteSaveMidStop(positionId, MidRange(s)))
            continue;
         // Same key MTA reads — arms SwingTrail on next manage tick.
         const string runKey = "CF_RUN_" + IntegerToString((long)t);
         ResetLastError();
         if(!GlobalVariableCheck(runKey) && GlobalVariableSet(runKey, 1.0) <= 0)
         {
            PrintFormat("CRT mid trail — could not persist runner ticket #%I64u: error=%d",
                        t, GetLastError());
            continue;
         }
         const double curSl = PositionGetDouble(POSITION_SL);
         const double curTp = PositionGetDouble(POSITION_TP);
         if(curTp > 0.0)
         {
            const bool modified = g_cf_trade.PositionModify(t, curSl, 0.0);
            const uint retcode = g_cf_trade.ResultRetcode();
            if(!modified || (retcode != TRADE_RETCODE_DONE &&
                             retcode != TRADE_RETCODE_NO_CHANGES))
               Print("CRT mid trail — clear TP failed ticket=",
                     IntegerToString((long)t), " ret=",
                     retcode);
         }
      }
   }

   // TP1: close half the OTE position and move its SL to entry.
   void BankTp1(SCRTEntrySlot &s, const string pair, const string tf)
   {
      if(s.tp1Done)
         return;

      if(!HasAnyEntry(s))
      {
         s.tp1Done = true;
         s.tp1Time = TimeCurrent();
         CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1OteComment(s));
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
         if(!CommentIsOTE(PositionGetString(POSITION_COMMENT)))
            continue;
         const int n = ArraySize(tickets);
         ArrayResize(tickets, n + 1);
         tickets[n] = t;
      }
      if(ArraySize(tickets) <= 0)
      {
         s.tp1Done = true;
         s.tp1Time = TimeCurrent();
         s.midBeDone = true;
         CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1OteComment(s));
         Print("CRT TP1 — ", PairName(s.symbol), " no live position to partial.");
         return;
      }

      double closedSum = 0.0;
      bool anyLeft = false;
      bool skippedPartial = false;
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
         const double currentSl = PositionGetDouble(POSITION_SL);
         const double curTp = PositionGetDouble(POSITION_TP);
         if(s.fillPrice <= 0.0 && openPx > 0.0)
            s.fillPrice = openPx;

         if(!Tp1TicketBanked(s, tickets[k]))
         {
            bool skipped = false;
            const double closed = CRT_CloseHalfPosition(
               s.symbol, tickets[k], vol, skipped);
            if(closed <= 0.0 && !skipped)
            {
               Print("CRT TP1 — ", PairName(s.symbol),
                     " partial failed ticket=",
                     IntegerToString((long)tickets[k]), "; will retry");
               return;
            }
            if(closed > 0.0)
               closedSum += closed;
            if(skipped)
            {
               skippedPartial = true;
               Print("CRT TP1 — ", PairName(s.symbol), " ticket=",
                     IntegerToString((long)tickets[k]),
                     " volume too small for a valid runner; keeping full size to TP2.");
            }
            MarkTp1TicketBanked(s, tickets[k]);
         }

         if(!PositionSelectByTicket(tickets[k]))
            continue;
         anyLeft = true;
         const double be = CRT_NormPx(s.symbol, openPx);
         const double tpKeep = (curTp > 0.0) ? curTp : tpKeepPlan;
         const bool alreadyAtOrBeyondBe = (s.bias == CRT_BULLISH ?
            currentSl >= be : (currentSl > 0.0 && currentSl <= be));
         const double nextSl = alreadyAtOrBeyondBe ? currentSl : be;
         const double point = SymbolInfoDouble(s.symbol, SYMBOL_POINT);
         if(be > 0.0 &&
            (MathAbs(nextSl - currentSl) > point * 0.5 ||
             MathAbs(tpKeep - curTp) > point * 0.5))
         {
            const bool modified =
               g_cf_trade.PositionModify(tickets[k], nextSl, tpKeep);
            const uint retcode = g_cf_trade.ResultRetcode();
            if(!modified || (retcode != TRADE_RETCODE_DONE &&
                             retcode != TRADE_RETCODE_NO_CHANGES))
               Print("CRT TP1 — BE modify failed ", s.symbol, " ticket=",
                     IntegerToString((long)tickets[k]), " ret=",
                     retcode, " ", g_cf_trade.ResultRetcodeDescription());
         }
      }

      s.tp1Done = true;
      s.tp1Time = TimeCurrent();
      s.midBeDone = MoveOtePositionsToBreakeven(s);
      CRT_XmlMarkTp1Banked(pair, tf, s.confirmTime, Tp1OteComment(s));
      const int digits = (int)SymbolInfoInteger(s.symbol, SYMBOL_DIGITS);
      Print("CRT TP1 — ", PairName(s.symbol),
            " closed ", DoubleToString(closedSum, 2),
            skippedPartial ? " lots; small leg kept whole, SL→entry " :
                             " lots (partial bank), SL→entry ",
            DoubleToString(FirstBreakEvenLevel(s), digits),
            anyLeft ? ", runners→TP2" : " (no runner left)");
   }

   void PollSlot(SCRTEntrySlot &s, const SCRTEngineConfig &base)
   {
      TrackXml(s);
      if(s.ready)
      {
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
      // Process this confirmed setup before scanning the rest of the watchlist.
      const int idx = Find(sym, biasTf);
      if(idx >= 0 && m_slot[idx].seen &&
         m_slot[idx].confirmTime == r.confirmationTime && m_slot[idx].bias == r.bias)
         PollSlot(m_slot[idx], base);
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

      for(int i = m_count - 1; i >= 0; )
      {
         if(m_slot[i].biasTf == biasTf && !m_slot[i].seen)
         {
            const int countBefore = m_count;
            PruneUnseenAt(i);
            if(m_count < countBefore)
               continue;
         }
         i--;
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
   void ProtectOte1Pending() { m_pendingGuard.Scan(CRT_TRADE_MAGIC, true); }

   CCRTEntry()
   {
      m_count = 0;
      m_lastCheck = 0;
      m_lastOteGatePoll = 0;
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
      m_pendingGuard.Scan(CRT_TRADE_MAGIC);
      ForceCloseMisalignedOtePositions();

      if(ArraySize(symbols) >= 1)
      {
         CRT_SheetArm();

         for(int i = 0; i < 10; i++)
         {
            const ENUM_TIMEFRAMES tf = BiasTfAt(i);
            if(!EntryBiasTfAllowed(tf))
               continue;
            const datetime bar = iTime(_Symbol, tf, 0);
            if(bar == 0 || bar == m_biasBar[i])
               continue;
            m_biasBar[i] = bar;
            RefreshTf(symbols, base, tf);
         }

         // Fast revalidate so journal/sheet picks up new/dead CRT quickly.
         const datetime now = TimeCurrent();
         if(now > 0 && (m_lastOteGatePoll == 0 || now < m_lastOteGatePoll ||
                         (now - m_lastOteGatePoll) >= 5))
         {
            m_lastOteGatePoll = now;
            uint checkedGroups[];
            for(int j = 0; j < ArraySize(symbols); j++)
            {
               if(symbols[j] == "")
                  continue;
               const uint group = CRT_OteGateGroup(symbols[j]);
               bool seen = false;
               for(int k = 0; k < ArraySize(checkedGroups); k++)
                  if(checkedGroups[k] == group)
                     seen = true;
               if(seen)
                  continue;
               const int count = ArraySize(checkedGroups);
               if(ArrayResize(checkedGroups, count + 1) != count + 1)
                  break;
               checkedGroups[count] = group;
               bool active = false;
               double token = 0.0;
               if(CRT_OteGateReadActive(group, active, token) && active)
                  CRT_OteGatePoll(symbols[j]);
            }
         }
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
