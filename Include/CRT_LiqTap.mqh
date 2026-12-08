//+------------------------------------------------------------------+
//| CRT_LiqTap.mqh — Liquidity Tap + M15 engulf (CCRTLiqTap)         |
//| Bias = Zigzag H4 (one side): Bear→HIGH taps, Bull→LOW taps.     |
//| Origin = OPEN of Houston-midnight H4 (image: 12AM Origin line). |
//| STEP 1: @1:45 NY → H4 look left → closest high wick to price. |
//| Mark that tip only. Confirm 2:00–3:59 AM NY. Lines 2/3 later. |
//+------------------------------------------------------------------+
#ifndef CRT_LIQTAP_MQH
#define CRT_LIQTAP_MQH

#include "CRT_Types.mqh"
// Requires prior include of CRT_Entry.mqh (CRT_CalTime, CRT_NthSunday, CRT_CentralIsDaylight).

input group "=== LiqTap (M15 engulfer) ==="
input bool   InpLiqTapEnable        = false;  // OFF — disconnected; morning work wiped
input bool   InpLiqTapUseH1         = true;   // Monitor H1 swing highs/lows (A,B,C…)
input bool   InpLiqTapUse4H         = true;   // Monitor 4H liquidity
input bool   InpLiqTapUse6H         = true;   // Monitor 6H liquidity
input bool   InpLiqTapUse12H        = true;   // Monitor 12H liquidity
input bool   InpLiqTapUseD1         = true;   // Monitor Daily liquidity
input int    InpLiqTapHtfLookback   = 48;     // Closed HTF bars scanned per TF
input int    InpLiqTapMinConsec     = 1;      // Engulf candles needed (1=single OK)
input bool   InpLiqTapFiltBody      = true;   // Filter: min body % of range
input double InpLiqTapBodyPct       = 60.0;   // Min body-to-range %
input bool   InpLiqTapFiltAtr       = true;   // Filter: min range vs ATR
input int    InpLiqTapAtrPeriod     = 14;     // ATR period (M15)
input double InpLiqTapAtrMult       = 0.5;    // Min range = ATR * mult
input bool   InpLiqTapFiltOppWick   = true;   // Filter: max opposing wick %
input double InpLiqTapOppWickPct    = 35.0;   // Max opposing wick % of range
input bool   InpLiqTapFiltCloseStr  = true;   // Filter: directional close strength
input double InpLiqTapCloseStrPct   = 60.0;   // Close must be this % toward extreme
input bool   InpLiqTapShowMidRef    = true;   // Draw midnight 4H H/L
input bool   InpLiqTapShowActive    = true;   // Draw active HTF reference
input bool   InpLiqTapShowTap       = false;  // (off) tap candle box
input bool   InpLiqTapShowConfirm   = false;  // (off) confirm candle box
input bool   InpLiqTapShowDiag      = false;  // Diagnostic label
input bool   InpLiqTapShowRefLbl    = true;   // Reference name on short line
input int    InpLiqTapLineBars      = 8;      // Short line length (chart bars)
input color  InpLiqTapBullClr       = clrDodgerBlue;
input color  InpLiqTapBearClr       = clrOrangeRed;
input color  InpLiqTapMarkClr       = clrDodgerBlue; // Lines 1/2/3 before stab
input color  InpLiqTapStabClr       = clrRed;        // Stabbed line (maintain)
input color  InpLiqTapTapClr        = clrGold;
input color  InpLiqTapConfClr       = clrAqua;
input int    InpLiqTapLineWidth     = 2;
input ENUM_LINE_STYLE InpLiqTapLineStyle = STYLE_SOLID;
input bool   InpLiqTapAlerts        = false;  // Alert on tap / confirm start (no buy/sell)

#define CRT_LT_PFX        "CRT_LT_"
#define CRT_LT_MAX_HTF    64
#define CRT_LT_MAX_SKIP   32
#define CRT_LT_MARK_N     3     // A,B,C nearest old highs/lows at 2AM NY

enum ENUM_CRT_LT_STATE
{
   LT_WAIT_MIDNIGHT = 0,
   LT_WAIT_4H_CLOSE,
   LT_REF_READY,
   LT_WAIT_TAP,
   LT_TAP_SEEN,
   LT_CONFIRM_ACTIVE,
   LT_SEQ_INVALID,
   LT_SIGNAL,
   LT_CUTOFF
};

struct SLiqLevel
{
   double          price;
   ENUM_TIMEFRAMES tf;
   datetime        barTime;
   bool            isHigh; // true=high (bear), false=low (bull)
};

struct SLiqSide
{
   ENUM_CRT_LT_STATE state;
   double            midRef;       // midnight 4H high (bear) / low (bull)
   double            activePx;
   ENUM_TIMEFRAMES   activeTf;
   datetime          activeBarT;
   bool              hasTap;
   datetime          tapTime;
   double            tapO, tapH, tapL, tapC;
   int               confCount;
   datetime          confFirstT;
   datetime          confLastT;
   datetime          lastSignalT;
   datetime          midTapT;      // last Mid4H sweep candle (line end memory)
   // Last tapped hunt level (persists through ClearTapSeq / confirm).
   // 2nd chart line only when this differs from Origin.
   double            lastTapPx;
   ENUM_TIMEFRAMES   lastTapTf;
   datetime          lastTapBarT;
   datetime          lastTapTime;
   bool              alertedTap;
   bool              alertedConfStart;
   bool              alertedRefChange;
   double            skipPx[CRT_LT_MAX_SKIP]; // failed/used hunt levels this session
   int               skipN;
};

class CCRTLiqTap
{
private:
   SLiqSide   m_bear;
   SLiqSide   m_bull;
   datetime   m_midUtc;
   datetime   m_midBroker;
   datetime   m_refBarOpen;
   datetime   m_refBarClose;
   double     m_refOpen;       // Origin line = midnight H4 OPEN (image)
   double     m_refHigh;
   double     m_refLow;
   bool       m_refReady;
   string     m_refDiag;
   long       m_nyDayKey;
   bool       m_cutoff;
   int        m_bias;          // +1 bull, -1 bear, 0 wait (Zigzag)
   datetime   m_lastM15;
   datetime   m_armedMidUtc;   // Houston midnight we armed refs for
   SLiqLevel  m_mark[CRT_LT_MARK_N]; // look-left hunt ladder (internal)
   int        m_markN;
   long       m_markDayKey;          // NY day when marks were frozen
   bool       m_markStabbed[CRT_LT_MARK_N];
   int        m_stabIdx;             // current maintained stab (-1 none)
   double     m_stabPx;
   // STEP 1: the single high that got sweep + confirmation (RED).
   bool       m_confSweepOn;
   double     m_confSweepPx;
   datetime   m_confSweepBarT;       // left swing that made this high
   datetime   m_confSweepTapT;       // M15 tap/sweep candle
   datetime   m_confSweepConfT;      // M15 confirmation candle
   int        m_atrHandle;
   string     m_symbol;
   string     m_atrSymbol;

   //--- America/New_York DST (US rules; MQL5 has no IANA tz database).
   bool EasternIsDaylight(const datetime utc) const
   {
      MqlDateTime g;
      TimeToStruct(utc, g);
      // 2nd Sunday March 07:00 UTC → 1st Sunday Nov 06:00 UTC (approx US Eastern).
      const datetime startUtc = CRT_CalTime(g.year, 3, CRT_NthSunday(g.year, 3, 2), 7);
      const datetime endUtc   = CRT_CalTime(g.year, 11, CRT_NthSunday(g.year, 11, 1), 6);
      return(utc >= startUtc && utc < endUtc);
   }

   int EasternOffSec(const datetime utc) const
   {
      return(EasternIsDaylight(utc) ? -4 * 3600 : -5 * 3600);
   }

   int CentralOffSec(const datetime utc) const
   {
      return(CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600);
   }

   int BrokerUtcOff() const
   {
      return((int)(TimeCurrent() - TimeGMT()));
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + BrokerUtcOff());
   }

   datetime BrokerToUtc(const datetime broker) const
   {
      return(broker - BrokerUtcOff());
   }

   long NyDayKey(const datetime utc) const
   {
      MqlDateTime w;
      TimeToStruct(utc + EasternOffSec(utc), w);
      return((long)w.year * 10000L + (long)w.mon * 100L + (long)w.day);
   }

   // NY wall clock → UTC for that calendar day (DST-safe double pass).
   datetime NyWallUtcForDay(const datetime utcAny, const int hour, const int minute) const
   {
      MqlDateTime w;
      TimeToStruct(utcAny + EasternOffSec(utcAny), w);
      datetime guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
                       - EasternOffSec(utcAny);
      guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
              - EasternOffSec(guess);
      return(guess);
   }

   // 01:45 New York — mark closest H4 high wick to price.
   datetime NyMarkTimeUtcForDay(const datetime utcAny) const
   {
      return(NyWallUtcForDay(utcAny, 1, 45));
   }

   // 02:00 New York — search / mitigation start.
   datetime NySearchStartUtcForDay(const datetime utcAny) const
   {
      return(NyWallUtcForDay(utcAny, 2, 0));
   }

   // 03:59 New York — morning cutoff.
   datetime NyCutoffUtcForDay(const datetime utcAny) const
   {
      return(NyWallUtcForDay(utcAny, 3, 59));
   }

   bool PastNyCutoff(const datetime utcEvent) const
   {
      if(utcEvent <= 0)
         return(true);
      return(utcEvent >= NyCutoffUtcForDay(utcEvent));
   }

   bool PastNyMarkTime(const datetime utcEvent) const
   {
      if(utcEvent <= 0)
         return(false);
      return(utcEvent >= NyMarkTimeUtcForDay(utcEvent));
   }

   // Confirm/hunt window: 2:00 AM → 3:59 AM New York.
   bool InSessionWindow(const datetime utcEvent) const
   {
      if(utcEvent <= 0)
         return(false);
      const datetime t0 = NySearchStartUtcForDay(utcEvent);
      const datetime t1 = NyCutoffUtcForDay(utcEvent);
      return(utcEvent >= t0 && utcEvent < t1);
   }

   void ClearConfirmedSweep()
   {
      m_confSweepOn = false;
      m_confSweepPx = 0.0;
      m_confSweepBarT = 0;
      m_confSweepTapT = 0;
      m_confSweepConfT = 0;
   }

   void ClearMarks()
   {
      m_markN = 0;
      m_markDayKey = 0;
      m_stabIdx = -1;
      m_stabPx = 0.0;
      ClearConfirmedSweep();
      for(int i = 0; i < CRT_LT_MARK_N; i++)
      {
         m_mark[i].price = 0.0;
         m_mark[i].tf = PERIOD_CURRENT;
         m_mark[i].barTime = 0;
         m_mark[i].isHigh = true;
         m_markStabbed[i] = false;
      }
   }

   // Lock the high that was swept AND confirmed (STEP 1 — red only).
   void LockConfirmedSweep(const SLiqSide &s)
   {
      if(s.activePx <= 0.0 && s.lastTapPx <= 0.0)
         return;
      m_confSweepOn = true;
      m_confSweepPx = (s.lastTapPx > 0.0 ? s.lastTapPx : s.activePx);
      m_confSweepBarT = (s.lastTapBarT > 0 ? s.lastTapBarT : s.activeBarT);
      m_confSweepTapT = s.lastTapTime;
      m_confSweepConfT = s.confLastT;
      // Paint state: this is THE red high.
      m_stabPx = m_confSweepPx;
      m_stabIdx = 0;
      m_markStabbed[0] = true;
      m_mark[0].price = m_confSweepPx;
      m_mark[0].barTime = m_confSweepBarT;
      m_mark[0].tf = s.lastTapTf;
      m_mark[0].isHigh = (m_bias <= 0);
      m_markN = 1;
      // Clear 2/3 — not in STEP 1.
      for(int i = 1; i < CRT_LT_MARK_N; i++)
      {
         m_mark[i].price = 0.0;
         m_mark[i].barTime = 0;
         m_markStabbed[i] = false;
      }
      Fire(StringFormat("STEP1 confirmed sweep high=%s",
                        DoubleToString(m_confSweepPx,
                           (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS))));
   }

   void SetStab(const int idx)
   {
      if(idx < 0 || idx >= m_markN)
         return;
      m_stabIdx = idx;
      m_stabPx = m_mark[idx].price;
      m_markStabbed[idx] = true; // stays red until next day's 1:50 refresh
   }

   // Live printing candle may stab a blue line → turn it red (maintain that one).
   void UpdateStabFromPrinting(const bool wantHighs, const SLiqSide &side)
   {
      if(m_stabIdx >= 0 || m_markN <= 0)
         return;
      EnsureBars(PERIOD_H4, 2);
      EnsureBars(PERIOD_M15, 2);
      // Prefer printing H4 range; fall back to printing M15.
      double hi = iHigh(m_symbol, PERIOD_H4, 0);
      double lo = iLow(m_symbol, PERIOD_H4, 0);
      if(hi <= 0.0 || lo <= 0.0)
      {
         hi = iHigh(m_symbol, PERIOD_M15, 0);
         lo = iLow(m_symbol, PERIOD_M15, 0);
      }
      if(hi <= 0.0 || lo <= 0.0)
         return;
      // Sell: the FIRST high tapped = lowest stabbed mark (becomes RED).
      // Bull: the FIRST low tapped = highest stabbed mark.
      int best = -1;
      for(int i = 0; i < m_markN; i++)
      {
         if(m_mark[i].price <= 0.0)
            continue;
         if(IsSkipped(side, m_mark[i].price))
            continue;
         const bool stabbed = wantHighs ? (hi >= m_mark[i].price)
                                        : (lo <= m_mark[i].price);
         if(!stabbed)
            continue;
         if(best < 0)
         {
            best = i;
            continue;
         }
         if(wantHighs && m_mark[i].price < m_mark[best].price)
            best = i;
         if(!wantHighs && m_mark[i].price > m_mark[best].price)
            best = i;
      }
      if(best >= 0)
      {
         // Tap only — RED waits until confirmation (STEP 1).
         SetStab(best);
         Fire(StringFormat("Sweep tap high=%s (waiting confirm)",
                           DoubleToString(m_stabPx,
                              (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS))));
      }
   }

   // Latest 00:00 America/Chicago as UTC.
   datetime LatestHoustonMidnightUtc() const
   {
      const datetime utcNow = TimeGMT();
      int off = CentralOffSec(utcNow);
      MqlDateTime w;
      TimeToStruct(utcNow + off, w);
      datetime utcMid = utcNow + off
                        - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);
      utcMid -= off;
      // Correct if DST flipped across midnight.
      const int offMid = CentralOffSec(utcMid);
      if(offMid != off)
      {
         TimeToStruct(utcNow + offMid, w);
         utcMid = utcNow + offMid
                  - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);
         utcMid -= offMid;
      }
      if(TimeGMT() < utcMid)
         utcMid -= 86400;
      return(utcMid);
   }

   void SideReset(SLiqSide &s)
   {
      s.state = LT_WAIT_MIDNIGHT;
      s.midRef = 0.0;
      s.activePx = 0.0;
      s.activeTf = PERIOD_CURRENT;
      s.activeBarT = 0;
      s.hasTap = false;
      s.tapTime = 0;
      s.tapO = s.tapH = s.tapL = s.tapC = 0.0;
      s.confCount = 0;
      s.confFirstT = 0;
      s.confLastT = 0;
      s.lastSignalT = 0;
      s.midTapT = 0;
      s.lastTapPx = 0.0;
      s.lastTapTf = PERIOD_CURRENT;
      s.lastTapBarT = 0;
      s.lastTapTime = 0;
      s.alertedTap = false;
      s.alertedConfStart = false;
      s.alertedRefChange = false;
      s.skipN = 0;
      ArrayInitialize(s.skipPx, 0.0);
   }

   void HuntSessionClear(SLiqSide &s)
   {
      ClearTapSeq(s, false);
      s.midTapT = 0;
      s.lastTapPx = 0.0;
      s.lastTapTf = PERIOD_CURRENT;
      s.lastTapBarT = 0;
      s.lastTapTime = 0;
      s.skipN = 0;
      ArrayInitialize(s.skipPx, 0.0);
      s.lastSignalT = 0;
      s.confLastT = 0;
   }

   void ClearTapSeq(SLiqSide &s, const bool keepRef)
   {
      s.hasTap = false;
      s.tapTime = 0;
      s.tapO = s.tapH = s.tapL = s.tapC = 0.0;
      s.confCount = 0;
      s.confFirstT = 0;
      s.confLastT = 0;
      s.alertedTap = false;
      s.alertedConfStart = false;
      if(!keepRef)
      {
         s.activePx = 0.0;
         s.activeTf = PERIOD_CURRENT;
         s.activeBarT = 0;
         s.alertedRefChange = false;
      }
      if(keepRef && s.activePx > 0.0)
         s.state = LT_WAIT_TAP;
      else if(m_refReady)
         s.state = LT_REF_READY;
      else
         s.state = LT_WAIT_MIDNIGHT;
   }

   double PriceEps() const
   {
      const int digs = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      return(MathPow(10.0, -MathMax(0, digs)) * 0.5);
   }

   bool SameLevel(const double a, const double b) const
   {
      if(a <= 0.0 || b <= 0.0)
         return(false);
      return(MathAbs(a - b) <= PriceEps());
   }

   bool IsSkipped(const SLiqSide &s, const double px) const
   {
      if(px <= 0.0 || s.skipN <= 0)
         return(false);
      for(int i = 0; i < s.skipN; i++)
      {
         if(SameLevel(s.skipPx[i], px))
            return(true);
      }
      return(false);
   }

   void SkipAdd(SLiqSide &s, const double px)
   {
      if(px <= 0.0 || IsSkipped(s, px))
         return;
      if(s.skipN >= CRT_LT_MAX_SKIP)
         return;
      s.skipPx[s.skipN++] = px;
   }

   void Fire(const string msg)
   {
      if(msg == "")
         return;
      Print("CRT LiqTap | ", m_symbol, " | ", msg);
      if(InpLiqTapAlerts)
         Alert("CRT LiqTap | ", m_symbol, " | ", msg);
   }

   bool EnsureBars(const ENUM_TIMEFRAMES tf, const int need) const
   {
      if(iBars(m_symbol, tf) >= need)
         return(true);
      double d[];
      const int n = CopyClose(m_symbol, tf, 0, need, d);
      return(n >= need || iBars(m_symbol, tf) >= need);
   }

   bool BarClosed(const ENUM_TIMEFRAMES tf, const int shift) const
   {
      return(shift >= 1);
   }

   //--- Midnight 4H candle: open < midBroker AND close >= midBroker; confirmed.
   bool ResolveMidnight4H()
   {
      m_refDiag = "";
      m_midUtc = LatestHoustonMidnightUtc();
      if(m_midUtc <= 0)
      {
         m_refDiag = "no Houston midnight";
         m_refReady = false;
         return(false);
      }
      m_midBroker = UtcToBroker(m_midUtc);
      if(!EnsureBars(PERIOD_H4, 40))
      {
         m_refDiag = "H4 history thin";
         m_refReady = false;
         return(false);
      }

      const int sec = PeriodSeconds(PERIOD_H4);
      int found = -1;
      datetime fOpen = 0, fClose = 0;
      // Scan closed + possibly forming (shift 0) to identify, but only arm after close.
      const int bars = iBars(m_symbol, PERIOD_H4);
      for(int sh = 0; sh < MathMin(bars, 80); sh++)
      {
         const datetime o = iTime(m_symbol, PERIOD_H4, sh);
         if(o <= 0)
            continue;
         const datetime c = o + (datetime)sec;
         // Interval (open, close]: open before midnight, close at/after midnight.
         if(o < m_midBroker && c >= m_midBroker)
         {
            found = sh;
            fOpen = o;
            fClose = c;
            break;
         }
      }
      if(found < 0)
      {
         m_refDiag = "no H4 spans Houston midnight";
         m_refReady = false;
         return(false);
      }

      m_refBarOpen = fOpen;
      m_refBarClose = fClose;
      // Printing Mid4H allowed — do NOT wait for candle close.
      m_refOpen = iOpen(m_symbol, PERIOD_H4, found);
      m_refHigh = iHigh(m_symbol, PERIOD_H4, found);
      m_refLow  = iLow(m_symbol, PERIOD_H4, found);
      if(m_refOpen <= 0.0 || m_refHigh <= 0.0 || m_refLow <= 0.0 || m_refHigh < m_refLow)
      {
         m_refDiag = "bad H4 OHLC";
         m_refReady = false;
         return(false);
      }
      m_refReady = true;
      m_refDiag = StringFormat("OriginOpen%s %s O=%s",
                               (found == 0 ? " PRINTING" : ""),
                               TimeToString(fOpen, TIME_DATE|TIME_MINUTES),
                               DoubleToString(m_refOpen, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)));
      return(true);
   }

   // @1:45 NY: H4 look left → closest high (bear) / low (bull) wick to price.
   // One mark only — tip of that H4 wick. Nothing else.
   void SnapThreePriorSwings(const bool wantHighs)
   {
      ClearMarks();
      EnsureBars(PERIOD_H4, 80);

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(bid <= 0.0)
         bid = iClose(m_symbol, PERIOD_H4, 0);
      if(bid <= 0.0)
      {
         Fire("No price @ 1:45");
         return;
      }

      // Cut: only H4 bars that opened before 1:45 NY (look left of mark time).
      const datetime cut = UtcToBroker(NyMarkTimeUtcForDay(TimeGMT()));
      const int bars = iBars(m_symbol, PERIOD_H4);
      const double eps = PriceEps();

      int bestSh = -1;
      double bestPx = 0.0;
      double bestDist = 0.0;

      for(int sh = 1; sh < MathMin(bars, 80); sh++)
      {
         const datetime bt = iTime(m_symbol, PERIOD_H4, sh);
         if(bt <= 0)
            continue;
         if(cut > 0 && bt >= cut)
            continue; // only left of 1:45

         if(wantHighs)
         {
            // Bear: H4 wick high above price — closest by number (smallest distance).
            const double h = iHigh(m_symbol, PERIOD_H4, sh);
            if(h <= 0.0 || h <= bid + eps)
               continue;
            const double dist = h - bid;
            if(bestSh < 0 || dist < bestDist - 1.0e-12)
            {
               bestSh = sh;
               bestPx = h;
               bestDist = dist;
            }
         }
         else
         {
            // Bull: H4 wick low below price — closest by number.
            const double l = iLow(m_symbol, PERIOD_H4, sh);
            if(l <= 0.0 || l >= bid - eps)
               continue;
            const double dist = bid - l;
            if(bestSh < 0 || dist < bestDist - 1.0e-12)
            {
               bestSh = sh;
               bestPx = l;
               bestDist = dist;
            }
         }
      }

      if(bestSh < 0 || bestPx <= 0.0)
      {
         Fire("No H4 wick close to price @ 1:45");
         return;
      }

      m_markN = 1;
      m_mark[0].price = bestPx;                          // tip of H4 wick
      m_mark[0].barTime = iTime(m_symbol, PERIOD_H4, bestSh);
      m_mark[0].tf = PERIOD_H4;
      m_mark[0].isHigh = wantHighs;
      m_markStabbed[0] = false;
      for(int i = 1; i < CRT_LT_MARK_N; i++)
      {
         m_mark[i].price = 0.0;
         m_mark[i].barTime = 0;
         m_markStabbed[i] = false;
      }
      m_stabIdx = -1;
      m_stabPx = 0.0;
      m_markDayKey = m_nyDayKey;
      Fire(StringFormat("1:45 mark H4 wick=%s (dist=%s) bar=%s",
                        DoubleToString(bestPx, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)),
                        DoubleToString(bestDist, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)),
                        TimeToString(m_mark[0].barTime, TIME_DATE|TIME_MINUTES)));
   }

   void BuildLadder(SLiqLevel &out[], const bool /*wantHighs*/)
   {
      ArrayResize(out, 0);
      for(int i = 0; i < m_markN; i++)
      {
         if(m_mark[i].price <= 0.0)
            continue;
         const int n = ArraySize(out);
         ArrayResize(out, n + 1);
         out[n] = m_mark[i];
      }
   }

   // First non-retired rung on A→B→C (snapped at 2AM).
   bool PickHunt(const SLiqLevel &ladder[], const SLiqSide &side, SLiqLevel &best) const
   {
      best.price = 0.0;
      best.tf = PERIOD_CURRENT;
      best.barTime = 0;
      best.isHigh = true;
      for(int i = 0; i < ArraySize(ladder); i++)
      {
         if(IsSkipped(side, ladder[i].price))
            continue;
         best = ladder[i];
         return(true);
      }
      return(false);
   }

   double AtrM15(const int shift)
   {
      if(m_atrHandle != INVALID_HANDLE && m_atrSymbol != m_symbol)
      {
         IndicatorRelease(m_atrHandle);
         m_atrHandle = INVALID_HANDLE;
         m_atrSymbol = "";
      }
      if(m_atrHandle == INVALID_HANDLE)
      {
         m_atrHandle = iATR(m_symbol, PERIOD_M15, MathMax(1, InpLiqTapAtrPeriod));
         if(m_atrHandle == INVALID_HANDLE)
            return(0.0);
         m_atrSymbol = m_symbol;
      }
      double buf[];
      if(CopyBuffer(m_atrHandle, 0, shift, 1, buf) != 1)
         return(0.0);
      return(buf[0]);
   }

   bool CandlePassesFilters(const int sh, const bool wantBull) 
   {
      const double o = iOpen(m_symbol, PERIOD_M15, sh);
      const double h = iHigh(m_symbol, PERIOD_M15, sh);
      const double l = iLow(m_symbol, PERIOD_M15, sh);
      const double c = iClose(m_symbol, PERIOD_M15, sh);
      const double range = h - l;
      if(range <= 0.0)
         return(false);
      const double body = MathAbs(c - o);

      if(InpLiqTapFiltBody)
      {
         const double pct = body / range * 100.0;
         if(pct + 1.0e-9 < InpLiqTapBodyPct)
            return(false);
      }
      if(InpLiqTapFiltAtr)
      {
         const double atr = AtrM15(sh);
         // Missing ATR: skip this filter (do not block all confirms).
         if(atr > 0.0 && range + 1.0e-12 < atr * InpLiqTapAtrMult)
            return(false);
      }
      if(InpLiqTapFiltOppWick)
      {
         double opp = 0.0;
         if(wantBull)
            opp = MathMin(o, c) - l; // lower wick
         else
            opp = h - MathMax(o, c); // upper wick
         if(opp < 0.0)
            opp = 0.0;
         const double pct = opp / range * 100.0;
         if(pct - 1.0e-9 > InpLiqTapOppWickPct)
            return(false);
      }
      if(InpLiqTapFiltCloseStr)
      {
         double str = 0.0;
         if(wantBull)
            str = (c - l) / range * 100.0;
         else
            str = (h - c) / range * 100.0;
         if(str + 1.0e-9 < InpLiqTapCloseStrPct)
            return(false);
      }
      return(true);
   }

   int DirM15(const int sh) const
   {
      const double o = iOpen(m_symbol, PERIOD_M15, sh);
      const double c = iClose(m_symbol, PERIOD_M15, sh);
      if(c > o)
         return(1);
      if(c < o)
         return(-1);
      return(0); // doji / flat
   }

   bool TouchesLevel(const int sh, const double lvl, const bool asHigh) const
   {
      const double h = iHigh(m_symbol, PERIOD_M15, sh);
      const double l = iLow(m_symbol, PERIOD_M15, sh);
      if(h <= 0.0 || l <= 0.0 || lvl <= 0.0)
         return(false);
      if(asHigh)
         return(h >= lvl); // bearish tap of HTF high
      return(l <= lvl);    // bullish tap of HTF low
   }

   void StoreTap(SLiqSide &s, const int sh)
   {
      s.hasTap = true;
      s.tapTime = iTime(m_symbol, PERIOD_M15, sh);
      s.tapO = iOpen(m_symbol, PERIOD_M15, sh);
      s.tapH = iHigh(m_symbol, PERIOD_M15, sh);
      s.tapL = iLow(m_symbol, PERIOD_M15, sh);
      s.tapC = iClose(m_symbol, PERIOD_M15, sh);
      s.confCount = 0;
      s.confFirstT = 0;
      s.confLastT = 0;
      s.alertedConfStart = false;
      s.state = LT_TAP_SEEN;
      // Remember Mid4H sweep so origin line can run through that candle.
      if(SameLevel(s.activePx, s.midRef))
         s.midTapT = s.tapTime;
      // Persist last tapped level for Line 2 (survives ClearTapSeq / confirm).
      s.lastTapPx = s.activePx;
      s.lastTapTf = s.activeTf;
      s.lastTapBarT = s.activeBarT;
      s.lastTapTime = s.tapTime;
   }

   void SetActiveRef(SLiqSide &s, const SLiqLevel &L, const bool isBear)
   {
      const bool samePx = SameLevel(s.activePx, L.price);
      const bool changed = (!samePx || s.activeTf != L.tf || s.activeBarT != L.barTime);
      if(changed && s.activePx > 0.0 && !samePx)
      {
         // New HTF price level replaces prior tap/sequence (rule 8).
         // Same price / different TF bar stamp alone does not wipe an active tap.
         ClearTapSeq(s, true);
         s.activePx = 0.0; // force assign below as fresh
         Fire(isBear ? "Bearish HTF reference changed" : "Bullish HTF reference changed");
      }

      s.activePx = L.price;
      s.activeTf = L.tf;
      s.activeBarT = L.barTime;
      if(!s.hasTap)
         s.state = LT_WAIT_TAP;
   }

   void ProcessSide(SLiqSide &s, const bool isBear, const bool allowNew)
   {
      // Hunt uses 2AM marks; Mid4H Origin is visual (printing OK) — do not block on close.
      if(m_markN <= 0)
      {
         s.state = m_cutoff ? LT_CUTOFF : LT_WAIT_MIDNIGHT;
         return;
      }

      s.midRef = isBear ? m_refHigh : m_refLow;

      SLiqLevel ladder[];
      BuildLadder(ladder, isBear);

      if(!EnsureBars(PERIOD_M15, 64))
         return;

      // Closed M15 for confirm sequence (non-repaint).
      const int sh = 1;
      const datetime barT = iTime(m_symbol, PERIOD_M15, sh);
      if(barT <= 0)
         return;
      const datetime barCloseUtc = BrokerToUtc(barT + PeriodSeconds(PERIOD_M15));

      // Wait for price to stab ANY line 1/2/3 — that one is maintained (red).
      if(!s.hasTap)
      {
         if(!allowNew || m_cutoff)
         {
            s.state = m_cutoff ? LT_CUTOFF : LT_WAIT_TAP;
            return;
         }
         // Live stab (red line) already chosen — maintain it for confirm.
         if(m_stabIdx >= 0 && m_stabIdx < m_markN &&
            !IsSkipped(s, m_mark[m_stabIdx].price))
         {
            SetActiveRef(s, m_mark[m_stabIdx], isBear);
            int tapSh = -1;
            if(TouchesLevel(1, s.activePx, isBear))
               tapSh = 1;
            else if(TouchesLevel(0, s.activePx, isBear))
               tapSh = 0; // printing stab at ~1:55 still counts
            if(tapSh >= 0)
            {
               StoreTap(s, tapSh);
               if(!s.alertedTap)
               {
                  Fire(StringFormat("Maintaining stabbed line %d", m_stabIdx + 1));
                  s.alertedTap = true;
               }
            }
            return;
         }
         // First closed-bar stab among lines — pick nearest-to-price if several.
         int best = -1;
         double bestDist = 0.0;
         const double mid = 0.5 * (iHigh(m_symbol, PERIOD_M15, sh) +
                                   iLow(m_symbol, PERIOD_M15, sh));
         for(int i = 0; i < m_markN; i++)
         {
            if(IsSkipped(s, m_mark[i].price))
               continue;
            if(!TouchesLevel(sh, m_mark[i].price, isBear))
               continue;
            const double dist = MathAbs(m_mark[i].price - mid);
            if(best < 0 || dist < bestDist)
            {
               best = i;
               bestDist = dist;
            }
         }
         if(best >= 0)
         {
            // Prefer lowest stabbed high (first high price hits).
            int pick = best;
            for(int i = 0; i < m_markN; i++)
            {
               if(IsSkipped(s, m_mark[i].price))
                  continue;
               if(!TouchesLevel(sh, m_mark[i].price, isBear))
                  continue;
               if(isBear && m_mark[i].price < m_mark[pick].price)
                  pick = i;
               if(!isBear && m_mark[i].price > m_mark[pick].price)
                  pick = i;
            }
            SetStab(pick);
            SetActiveRef(s, m_mark[pick], isBear);
            StoreTap(s, sh);
            if(!s.alertedTap)
            {
               Fire(StringFormat("Swept high=%s — waiting confirmation",
                                 DoubleToString(m_mark[pick].price,
                                    (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS))));
               s.alertedTap = true;
            }
            return;
         }
         s.state = LT_WAIT_TAP;
         return;
      }

      // Persistence: break beyond level does NOT clear tap.
      // Confirmation starts on candle AFTER tap.
      if(barT <= s.tapTime)
         return;

      // Pending sequences must not confirm after cutoff (candle close in NY time).
      if(m_cutoff || PastNyCutoff(barCloseUtc))
      {
         s.state = LT_CUTOFF;
         return;
      }

      const int dir = DirM15(sh);
      const bool wantBull = !isBear;
      const bool dirOk = wantBull ? (dir > 0) : (dir < 0);

      if(!dirOk || !CandlePassesFilters(sh, wantBull))
      {
         // Opposite candle after tap / broken confirm → retire level, hunt next.
         // Soft filter miss before confirm starts → clear tap, keep SAME level.
         const bool retire = (!dirOk || s.confCount > 0);
         if(retire)
         {
            // Hunt moves on; RED sweep line stays red until next 1:50.
            SkipAdd(s, s.activePx);
            ClearTapSeq(s, false);
            // Do NOT clear m_stabIdx / red paint — user: sweep stays red.
            s.state = LT_SEQ_INVALID;
            TryTapSameBar(s, isBear, allowNew, sh);
         }
         else
         {
            ClearTapSeq(s, true);
            s.state = LT_SEQ_INVALID;
         }
         return;
      }

      // Qualifying confirmation candle.
      if(s.confCount == 0)
      {
         s.confFirstT = barT;
         if(!s.alertedConfStart)
         {
            Fire(isBear ? "Bearish confirmation sequence started"
                        : "Bullish confirmation sequence started");
            s.alertedConfStart = true;
         }
      }
      s.confCount++;
      s.confLastT = barT;
      s.state = LT_CONFIRM_ACTIVE;

      if(s.confCount < MathMax(1, InpLiqTapMinConsec))
         return;

      const double c = iClose(m_symbol, PERIOD_M15, sh);
      bool breakOk = false;
      if(isBear)
         breakOk = (c < s.tapL); // close below original tap low
      else
         breakOk = (c > s.tapH); // close above original tap high

      if(!breakOk)
         return;

      // Engulf complete — STEP 1: lock this high as the confirmed RED sweep.
      if(s.lastSignalT == barT)
         return;
      s.lastSignalT = barT;
      s.state = LT_SIGNAL;
      LockConfirmedSweep(s);
      // Keep confirm box; retire level for hunt bookkeeping only.
      SkipAdd(s, s.activePx);
      const datetime keepConf = s.confLastT;
      ClearTapSeq(s, false);
      s.confLastT = keepConf;
      // STEP 1: do not advance to next highs yet.
   }

   // After retiring a level, same closed M15 may already be sweeping the next hunt.
   void TryTapSameBar(SLiqSide &s, const bool isBear, const bool allowNew, const int sh)
   {
      if(s.hasTap || !allowNew || m_cutoff || s.activePx <= 0.0)
         return;
      if(!TouchesLevel(sh, s.activePx, isBear))
         return;
      StoreTap(s, sh);
      if(!s.alertedTap)
      {
         Fire(isBear ? "Bearish HTF liquidity tap" : "Bullish HTF liquidity tap");
         s.alertedTap = true;
      }
   }

   string Obj(const string key) const
   {
      return(CRT_LT_PFX + key);
   }

   void DelPrefix()
   {
      const int total = ObjectsTotal(0, -1, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         const string n = ObjectName(0, i, -1, -1);
         if(n != "" && StringFind(n, CRT_LT_PFX) == 0)
            ObjectDelete(0, n);
      }
   }

   // Horizontal line: from the LEFT swing wick all the way to now (white image).
   void ShortNamedLine(const string key, const double px, const color clr,
                       const string nameTxt, const datetime anchorT = 0,
                       const datetime sweepT = 0,
                       const int styleIn = -1)
   {
      if(px <= 0.0)
         return;
      datetime t0 = anchorT;
      if(t0 <= 0)
         t0 = m_refBarOpen;
      if(t0 <= 0)
         t0 = iTime(m_symbol, PERIOD_H4, 1);
      if(t0 <= 0)
         return;

      // Always extend to now (or through sweep) — never short stubs on the right only.
      datetime tEnd = TimeCurrent();
      if(sweepT > t0)
      {
         const datetime swEnd = sweepT + (datetime)PeriodSeconds(PERIOD_M15);
         if(swEnd > tEnd)
            tEnd = swEnd;
      }
      if(tEnd <= t0)
         tEnd = t0 + (datetime)PeriodSeconds(PERIOD_H4);

      const string n = Obj(key);
      ObjectDelete(0, n);
      if(!ObjectCreate(0, n, OBJ_TREND, 0, t0, px, tEnd, px))
         return;
      ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, n, OBJPROP_WIDTH, InpLiqTapLineWidth);
      ObjectSetInteger(0, n, OBJPROP_STYLE,
                      (styleIn < 0 ? InpLiqTapLineStyle : styleIn));
      ObjectSetInteger(0, n, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, n, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, true);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, n, OBJPROP_TOOLTIP, nameTxt);

      const string ln = Obj(key + "_LBL");
      ObjectDelete(0, ln);
      if(!InpLiqTapShowRefLbl || nameTxt == "")
         return;
      // Label only at the RIGHT end — never a floating digit on candles.
      if(!ObjectCreate(0, ln, OBJ_TEXT, 0, tEnd, px))
         return;
      ObjectSetInteger(0, ln, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, ln, OBJPROP_FONTSIZE, 9);
      ObjectSetString(0, ln, OBJPROP_FONT, "Arial");
      ObjectSetString(0, ln, OBJPROP_TEXT, " " + nameTxt);
      ObjectSetInteger(0, ln, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, ln, OBJPROP_SELECTABLE, false);
   }

   // Prefer stored tap; else live/closed M15 currently piercing the level.
   datetime SweepEndFor(const double lvl, const bool asHigh, const datetime storedTap) const
   {
      if(storedTap > 0)
         return(storedTap);
      if(lvl <= 0.0 || m_symbol == "")
         return(0);
      for(int sh = 0; sh <= 1; sh++)
      {
         if(TouchesLevel(sh, lvl, asHigh))
         {
            const datetime t = iTime(m_symbol, PERIOD_M15, sh);
            if(t > 0)
               return(t);
         }
      }
      return(0);
   }

   void ClearNamedLine(const string key)
   {
      ObjectDelete(0, Obj(key));
      ObjectDelete(0, Obj(key + "_LBL"));
   }

   string TfShort(const ENUM_TIMEFRAMES tf) const
   {
      if(tf == PERIOD_H1)  return("H1");
      if(tf == PERIOD_H4)  return("H4");
      if(tf == PERIOD_H6)  return("H6");
      if(tf == PERIOD_H12) return("H12");
      if(tf == PERIOD_D1)  return("D1");
      return(EnumToString(tf));
   }

   string HuntLabel(const SLiqLevel &ladder[], const double px) const
   {
      for(int i = 0; i < ArraySize(ladder); i++)
      {
         if(!SameLevel(ladder[i].price, px))
            continue;
         return("Line " + IntegerToString(i + 1));
      }
      return("Line " + DoubleToString(px, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)));
   }

   void RectCandle(const string key, const datetime t0, const double hi, const double lo,
                   const color clr)
   {
      if(t0 <= 0 || hi <= 0.0 || lo <= 0.0)
         return;
      const string n = Obj(key);
      const datetime t1 = t0 + PeriodSeconds(PERIOD_M15);
      if(ObjectFind(0, n) < 0)
         ObjectCreate(0, n, OBJ_RECTANGLE, 0, t0, hi, t1, lo);
      ObjectSetInteger(0, n, OBJPROP_TIME, 0, t0);
      ObjectSetInteger(0, n, OBJPROP_TIME, 1, t1);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 0, hi);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 1, lo);
      ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, n, OBJPROP_FILL, true);
      ObjectSetInteger(0, n, OBJPROP_BACK, true);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
   }

   void Paint()
   {
      SLiqLevel ladder[];
      BuildLadder(ladder, m_bias < 0);

      // Origin = midnight H4 OPEN (dashed). Short label — no "Origin 4H 12AM" clutter.
      if(InpLiqTapShowMidRef && m_refReady && m_refOpen > 0.0)
         ShortNamedLine("MID_O", m_refOpen, clrBlack, "Origin",
                        m_refBarOpen, 0, STYLE_DASH);
      else
         ClearNamedLine("MID_O");
      ClearNamedLine("MID_H");
      ClearNamedLine("MID_L");

      // STEP 1: one clean horizontal line only. No floating digit boxes.
      ClearNamedLine("MK_2");
      ClearNamedLine("MK_3");
      ClearNamedLine("MK_A");
      ClearNamedLine("MK_B");
      ClearNamedLine("MK_C");
      ClearNamedLine("ACT_BEAR");
      ClearNamedLine("ACT_BULL");
      if(m_confSweepOn && m_confSweepPx > 0.0)
      {
         // Confirmed sweep high — RED.
         ShortNamedLine("MK_1", m_confSweepPx, InpLiqTapStabClr, "SWEEP",
                        m_confSweepBarT, m_confSweepTapT, STYLE_SOLID);
      }
      else if(m_stabIdx >= 0 && m_stabPx > 0.0)
      {
         // Tapped, waiting confirm — blue line, no junk label on candles.
         const int ix = MathMax(0, MathMin(m_stabIdx, CRT_LT_MARK_N - 1));
         ShortNamedLine("MK_1", m_stabPx, InpLiqTapMarkClr, "TAP",
                        (m_markN > 0 ? m_mark[ix].barTime : 0),
                        (m_bias < 0 ? m_bear.lastTapTime : m_bull.lastTapTime),
                        STYLE_SOLID);
      }
      else if(m_markN > 0 && m_mark[0].price > 0.0)
      {
         // Nearest look-left high — watching.
         ShortNamedLine("MK_1", m_mark[0].price, InpLiqTapMarkClr, "WATCH",
                        m_mark[0].barTime, 0, STYLE_SOLID);
      }
      else
         ClearNamedLine("MK_1");

      // STEP 1: no tap/confirm boxes — line only.
      ObjectDelete(0, Obj("TAP_BEAR"));
      ObjectDelete(0, Obj("TAP_BULL"));
      ObjectDelete(0, Obj("CONF_BEAR"));
      ObjectDelete(0, Obj("CONF_BULL"));

      // Diag as chart label — never overwrite CRT Comment() dashboard.
      const string dn = Obj("DIAG");
      if(InpLiqTapShowDiag)
      {
         const string txt = "LiqTap | Bias=" +
            (m_bias > 0 ? "Bull" : (m_bias < 0 ? "Bear" : "Wait")) +
            " | " + m_refDiag +
            " | NY cut=" + (m_cutoff ? "YES" : "no") +
            " | B=" + IntegerToString((int)m_bear.state) +
            " Bu=" + IntegerToString((int)m_bull.state);
         if(ObjectFind(0, dn) < 0)
            ObjectCreate(0, dn, OBJ_LABEL, 0, 0, 0);
         ObjectSetInteger(0, dn, OBJPROP_CORNER, CORNER_LEFT_LOWER);
         ObjectSetInteger(0, dn, OBJPROP_XDISTANCE, 8);
         ObjectSetInteger(0, dn, OBJPROP_YDISTANCE, 18);
         ObjectSetInteger(0, dn, OBJPROP_COLOR, clrSilver);
         ObjectSetInteger(0, dn, OBJPROP_FONTSIZE, 8);
         ObjectSetString(0, dn, OBJPROP_FONT, "Arial");
         ObjectSetString(0, dn, OBJPROP_TEXT, txt);
         ObjectSetInteger(0, dn, OBJPROP_SELECTABLE, false);
      }
      else
         ObjectDelete(0, dn);
   }

public:
   CCRTLiqTap()
   {
      SideReset(m_bear);
      SideReset(m_bull);
      m_midUtc = 0;
      m_midBroker = 0;
      m_refBarOpen = 0;
      m_refBarClose = 0;
      m_refOpen = 0.0;
      m_refHigh = 0.0;
      m_refLow = 0.0;
      m_refReady = false;
      m_refDiag = "";
      m_nyDayKey = 0;
      m_cutoff = false;
      m_bias = 0;
      m_lastM15 = 0;
      m_armedMidUtc = 0;
      ClearMarks();
      m_atrHandle = INVALID_HANDLE;
      m_symbol = "";
      m_atrSymbol = "";
   }

   ~CCRTLiqTap()
   {
      Delete();
   }

   void Delete()
   {
      DelPrefix();
      if(m_atrHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_atrHandle);
         m_atrHandle = INVALID_HANDLE;
      }
      m_atrSymbol = "";
   }

   // biasDir: Zigzag BiasDir() → +1 bullish Bias, -1 bearish, 0 waiting.
   void Update(const string symbol, const int biasDir)
   {
      if(!InpLiqTapEnable)
      {
         Delete();
         return;
      }
      if(symbol == "")
         return;
      m_symbol = symbol;
      SymbolSelect(m_symbol, true);

      // One side only — Zigzag Bias gates direction.
      const int newBias = (biasDir > 0 ? 1 : (biasDir < 0 ? -1 : 0));
      if(newBias != m_bias)
      {
         if(newBias >= 0)
            HuntSessionClear(m_bear);
         if(newBias <= 0)
            HuntSessionClear(m_bull);
         // Highs vs lows — refresh marks if already past today's 1:50.
         ClearMarks();
         m_bias = newBias;
      }

      const datetime utcNow = TimeGMT();
      const long dayKey = NyDayKey(utcNow);
      if(dayKey != m_nyDayKey)
      {
         // New NY calendar day: clear hunt state only — marks stay until next 1:50.
         HuntSessionClear(m_bear);
         HuntSessionClear(m_bull);
         m_nyDayKey = dayKey;
         m_cutoff = false;
      }
      ResolveMidnight4H();
      if(m_midUtc > 0 && m_midUtc != m_armedMidUtc)
      {
         HuntSessionClear(m_bear);
         HuntSessionClear(m_bull);
         // Do NOT ClearMarks here — untouched blues live until next 1:50 NY.
         m_armedMidUtc = m_midUtc;
      }

      // Confirm/hunt window only: 2:00 → 3:59 NY.
      m_cutoff = !InSessionWindow(utcNow);
      if(m_refReady)
      {
         m_bear.midRef = m_refHigh;
         m_bull.midRef = m_refLow;
      }

      // At/after 1:45 NY: mark closest H4 wick high (bear) / low (bull).
      if(PastNyMarkTime(utcNow) &&
         (m_markN <= 0 || m_markDayKey != m_nyDayKey))
         SnapThreePriorSwings(m_bias > 0 ? false : true);

      // Stab → red (persists); untouched stay blue until next 1:50.
      if(m_bias != 0 && m_markN > 0 && m_stabIdx < 0)
      {
         if(m_bias < 0)
            UpdateStabFromPrinting(true, m_bear);
         else
            UpdateStabFromPrinting(false, m_bull);
      }

      EnsureBars(PERIOD_M15, 32);
      const datetime m15 = iTime(m_symbol, PERIOD_M15, 1);
      const bool newM15 = (m15 > 0 && m15 != m_lastM15);
      if(newM15 || m_lastM15 == 0)
      {
         if(m15 > 0)
            m_lastM15 = m15;
         // Hunt only from 2:00 NY (m_cutoff false) after marks exist.
         const bool allow = (!m_cutoff && m_bias != 0 && m_markN > 0);
         if(m_bias < 0)
            ProcessSide(m_bear, true, allow);
         else if(m_bias > 0)
            ProcessSide(m_bull, false, allow);
      }

      Paint();
   }
};

#endif
