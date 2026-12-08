//+------------------------------------------------------------------+
//| CRT_StateMachine.mqh — deterministic CRT confirmation            |
//+------------------------------------------------------------------+
#ifndef CRT_STATE_MACHINE_MQH
#define CRT_STATE_MACHINE_MQH

#include "CRT_Types.mqh"
#include "CRT_RangeDetector.mqh"
#include "CRT_SweepDetector.mqh"
#include "CRT_RejectionDetector.mqh"
#include "CRT_KeyLevelDetector.mqh"
#include "CRT_Logger.mqh"

struct SCRTEngineConfig
{
   ENUM_TIMEFRAMES tf;
   double          sweepTolerancePrice;
   double          keyLevelTolerancePrice;
   int             maxBarsScan;
   int             maxCRTAgeCandles; // 0 = unlimited (implementation control)
   int             srSwingStrength;
   bool            enableFVG;
   bool            enableOrderBlock;
   bool            enableBreaker;
   bool            enableSR;
   bool            enableOC;
   bool            enableATH;
   bool            requireKeyBeyondExtreme; // STRICT outside CRT when true
   bool            enableDebug;
};

void CRT_FillConfirmed(SCRTResult &out,
                       const ENUM_CRT_BIAS bias,
                       const SCRTRangeCandle &range,
                       const ENUM_TIMEFRAMES tf,
                       const ENUM_CRT_SWEEP sweep,
                       const SCRTKeyLevel &kl,
                       const double confOpen,
                       const double confHigh,
                       const double confLow,
                       const double confClose,
                       const datetime confTime)
{
   out.bias = bias;
   out.status = STATUS_CONFIRMED;
   out.state = (bias == CRT_BULLISH) ? STATE_CONFIRMED_BULLISH : STATE_CONFIRMED_BEARISH;
   out.timeframe = tf;
   out.rangeTime = range.time;
   out.crtHigh = range.rangeHigh;
   out.crtLow = range.rangeLow;
   out.rangeOpen = range.rangeOpen;
   out.rangeClose = range.rangeClose;
   out.rangeBodyHigh = range.rangeBodyHigh;
   out.rangeBodyLow = range.rangeBodyLow;
   out.keyType = kl.type;
   out.keyLevelHigh = kl.keyLevelHigh;
   out.keyLevelLow = kl.keyLevelLow;
   out.keyLevelTime = kl.keyLevelTime;
   out.keyName = CRT_KeyTypeToString(kl.type);
   out.sweep = sweep;
   out.keyLevelTap = true;
   out.confirmationOpen = confOpen;
   out.confirmationHigh = confHigh;
   out.confirmationLow = confLow;
   out.confirmationClose = confClose;
   out.confirmationTime = confTime;
   out.sweepTime = confTime;
   out.reason = "";
}

// Evaluate one range candidate vs later CLOSED candles (shifts < rangeShift, >= 1).
bool CRT_EvaluateCandidate(const string symbol,
                           const SCRTEngineConfig &cfg,
                           const SCRTRangeCandle &range,
                           const int rangeShift,
                           const SCRTKeyLevelSet &keys,
                           SCRTResult &out)
{
   CRT_ResultClear(out);
   out.timeframe = cfg.tf;
   out.rangeTime = range.time;
   out.crtHigh = range.rangeHigh;   // immutable for this candidate
   out.crtLow = range.rangeLow;
   out.rangeOpen = range.rangeOpen;
   out.rangeClose = range.rangeClose;
   out.rangeBodyHigh = range.rangeBodyHigh;
   out.rangeBodyLow = range.rangeBodyLow;
   out.state = STATE_RANGE_FOUND;
   out.status = STATUS_WAITING;

   if(rangeShift <= 1)
   {
      out.state = STATE_WAITING_FOR_SWEEP;
      return(false);
   }

   bool sweptHigh = false;
   bool sweptLow  = false;
   bool bearishDead = false;
   bool bullishDead = false;

   out.state = STATE_WAITING_FOR_SWEEP;

   // Chronological: oldest after range → newest closed
   for(int shift = rangeShift - 1; shift >= 1; shift--)
   {
      const int age = rangeShift - shift; // completed candles since range
      if(cfg.maxCRTAgeCandles > 0 && age > cfg.maxCRTAgeCandles)
      {
         out.bias = CRT_NONE;
         out.status = STATUS_INVALIDATED;
         out.state = STATE_INVALIDATED;
         out.reason = "Candidate expired (MaxCRTAgeCandles implementation control).";
         CRT_Log(cfg.enableDebug, out.reason);
         return(false);
      }

      const double h = iHigh(symbol, cfg.tf, shift);
      const double l = iLow(symbol, cfg.tf, shift);
      const double c = iClose(symbol, cfg.tf, shift);
      const double o = iOpen(symbol, cfg.tf, shift);
      const datetime t = iTime(symbol, cfg.tf, shift);

      const bool isHighSweep = CRT_IsSweepHigh(h, range.rangeHigh, cfg.sweepTolerancePrice);
      const bool isLowSweep  = CRT_IsSweepLow(l, range.rangeLow, cfg.sweepTolerancePrice);

      bool bearishOk = false;
      bool bullishOk = false;
      SCRTKeyLevel klBear, klBull;
      CRT_KeyLevelClear(klBear);
      CRT_KeyLevelClear(klBull);
      string priLog = "";

      // §24: try same-candle confirmation FIRST (this candle is not "intervening")
      // B rules (confirm class only): key tap + close inside A + NOT traded 60% into A.
      if(!bearishDead && isHighSweep)
      {
         // Thorough: if this sweeper already traded 60% of A, sell bias is invalid.
         if(CRT_BearishBTradedPast60OfA(l, range.rangeHigh, range.rangeLow))
         {
            bearishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BEARISH B INVALID | traded to/through 60% of A before close | Low=" +
                    DoubleToString(l, _Digits) + " 60%=" +
                    DoubleToString(CRT_Bearish60OfA(range.rangeHigh, range.rangeLow), _Digits));
         }
         else
         {
            const bool tap = CRT_SelectKeyLevelForSweep(
               symbol, cfg.tf,
               keys, KEY_SIDE_BEARISH, t, h, l,
               range.rangeHigh, range.rangeLow,
               cfg.keyLevelTolerancePrice, cfg.requireKeyBeyondExtreme,
               klBear, priLog);
            const bool closeOk = CRT_BearishBodyCloseValid(c, range.rangeHigh, range.rangeLow);
            if(tap)
            {
               out.state = STATE_SWEEP_AND_KEY_LEVEL_FOUND;
               if(priLog != "")
                  CRT_Log(cfg.enableDebug, priLog);
            }
            if(tap && closeOk)
               bearishOk = true;
            else if(!tap)
               CRT_Log(cfg.enableDebug, "CRT NOT CONFIRMED — no valid bearish key level before sweep (beyond CRT high).");
         }
      }

      if(!bullishDead && isLowSweep)
      {
         // Thorough: if this sweeper already traded 60% of A, buy bias is invalid.
         if(CRT_BullishBTradedPast60OfA(h, range.rangeHigh, range.rangeLow))
         {
            bullishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BULLISH B INVALID | traded to/through 60% of A before close | High=" +
                    DoubleToString(h, _Digits) + " 60%=" +
                    DoubleToString(CRT_Bullish60OfA(range.rangeHigh, range.rangeLow), _Digits));
         }
         else
         {
            const bool tap = CRT_SelectKeyLevelForSweep(
               symbol, cfg.tf,
               keys, KEY_SIDE_BULLISH, t, h, l,
               range.rangeHigh, range.rangeLow,
               cfg.keyLevelTolerancePrice, cfg.requireKeyBeyondExtreme,
               klBull, priLog);
            const bool closeOk = CRT_BullishBodyCloseValid(c, range.rangeHigh, range.rangeLow);
            if(tap)
            {
               out.state = STATE_SWEEP_AND_KEY_LEVEL_FOUND;
               if(priLog != "")
                  CRT_Log(cfg.enableDebug, priLog);
            }
            if(tap && closeOk)
               bullishOk = true;
            else if(!tap)
               CRT_Log(cfg.enableDebug, "CRT NOT CONFIRMED — no valid bullish key level before sweep (beyond CRT low).");
         }
      }

      // If this candle confirms, do NOT treat its close as intervening invalidation
      if(bearishOk || bullishOk)
      {
         // fall through to conflict/confirm handling below
      }
      else
      {
         // Intervening: WICK through original A is OK. Only CLOSE beyond A kills.
         // Close below CRT Low → bullish dead. Close above CRT High → bearish dead.
         if(!bearishDead && CRT_BearishInvalidatedByClose(c, range.rangeHigh))
         {
            bearishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BEARISH CANDIDATE INVALIDATED | Close > CRT High (beyond A) | Close=" +
                    DoubleToString(c, _Digits) + " CRT High=" +
                    DoubleToString(range.rangeHigh, _Digits));
         }
         if(!bullishDead && CRT_BullishInvalidatedByClose(c, range.rangeLow))
         {
            bullishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BULLISH CANDIDATE INVALIDATED | Close < CRT Low (beyond A) | Close=" +
                    DoubleToString(c, _Digits) + " CRT Low=" +
                    DoubleToString(range.rangeLow, _Digits));
         }
      }

      if(isHighSweep) sweptHigh = true;
      if(isLowSweep)  sweptLow  = true;

      // Same candle satisfies both sides → conflict only.
      if(bearishOk && bullishOk)
      {
         out.bias = CRT_NONE;
         out.status = STATUS_CONFLICT;
         out.state = STATE_CONFLICT;
         out.confirmationClose = c;
         out.confirmationTime = t;
         out.reason = "Both bullish and bearish confirmation conditions satisfied. Bias suppressed.";
         CRT_Log(cfg.enableDebug, out.reason);
         return(false);
      }

      // Multi-candle CRT: later bars may WICK through original A. A stays the source.
      // Only CLOSE beyond A kills a side. Do NOT ambiguous-kill just because both
      // extremes were wicked — that was rejecting valid B (e.g. USDJPY D1).
      // Valid B: key tap + close back INSIDE original A.

      if(bearishOk)
      {
         CRT_FillConfirmed(out, CRT_BEARISH, range, cfg.tf, SWEEP_HIGH, klBear, o, h, l, c, t);
         CRT_Log(cfg.enableDebug, "BEARISH CRT CONFIRMED");
         return(true);
      }
      if(bullishOk)
      {
         CRT_FillConfirmed(out, CRT_BULLISH, range, cfg.tf, SWEEP_LOW, klBull, o, h, l, c, t);
         CRT_Log(cfg.enableDebug, "BULLISH CRT CONFIRMED");
         return(true);
      }

      if(bearishDead && bullishDead)
      {
         out.bias = CRT_NONE;
         out.status = STATUS_INVALIDATED;
         out.state = STATE_INVALIDATED;
         out.reason = "Both directional candidates invalidated by intervening close.";
         return(false);
      }
   }

   out.bias = CRT_NONE;
   if(bearishDead && bullishDead)
   {
      out.status = STATUS_INVALIDATED;
      out.state = STATE_INVALIDATED;
   }
   else
   {
      out.status = STATUS_WAITING;
      out.state = (sweptHigh || sweptLow) ? STATE_SWEEP_AND_KEY_LEVEL_FOUND
                                         : STATE_WAITING_FOR_SWEEP;
   }
   return(false);
}

// Bias clear after confirm — TP Hit / SL only (NOT mid, NOT near-TP edge).
//  1) TOUCHES full CRT target (TP Hit) — includes bar 0
//  2) RE-TOUCHES sweeper wick (SL-side) — includes bar 0
//  3) Closes beyond sweeper body — closed bars only (SL)
bool CRT_FindOppositeTargetCandle(const string symbol,
                                  const SCRTEngineConfig &cfg,
                                  const SCRTResult &r,
                                  datetime &outTime,
                                  double &outPrice,
                                  bool &outAbove)
{
   outTime = 0;
   outPrice = 0.0;
   outAbove = true;

   if(r.status != STATUS_CONFIRMED || r.bias == CRT_NONE || r.confirmationTime <= 0)
      return(false);

   const int bars = Bars(symbol, cfg.tf);
   const int maxShift = MathMin(cfg.maxBarsScan, bars - 1);
   const double bodyTop = MathMax(r.confirmationOpen, r.confirmationClose);
   const double bodyBot = MathMin(r.confirmationOpen, r.confirmationClose);
   const double sweeperHi = r.confirmationHigh;
   const double sweeperLo = r.confirmationLow;

   for(int shift = maxShift; shift >= 0; shift--)
   {
      const datetime t = iTime(symbol, cfg.tf, shift);
      if(t <= 0)
         continue;
      if(t <= r.confirmationTime)
         continue;

      const double h = iHigh(symbol, cfg.tf, shift);
      const double l = iLow(symbol, cfg.tf, shift);
      const double c = iClose(symbol, cfg.tf, shift);
      const bool forming = (shift == 0);

      // TP Hit: full CRT target touched
      if(r.bias == CRT_BULLISH &&
         CRT_IsSweepHigh(h, r.crtHigh, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = h;
         outAbove = true;
         CRT_Log(cfg.enableDebug,
                 "BULLISH BIAS CLEARED — TP Hit (CRT high) | CRT_H=" +
                 DoubleToString(r.crtHigh, _Digits));
         return(true);
      }
      if(r.bias == CRT_BEARISH &&
         CRT_IsSweepLow(l, r.crtLow, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = l;
         outAbove = false;
         CRT_Log(cfg.enableDebug,
                 "BEARISH BIAS CLEARED — TP Hit (CRT low) | CRT_L=" +
                 DoubleToString(r.crtLow, _Digits));
         return(true);
      }

      // SL: re-touch sweeper wick
      if(r.bias == CRT_BULLISH && sweeperLo > 0.0 &&
         CRT_IsSweepLow(l, sweeperLo, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = l;
         outAbove = false;
         CRT_Log(cfg.enableDebug,
                 "BULLISH BIAS CLEARED — SL (sweeper low) | SweeperL=" +
                 DoubleToString(sweeperLo, _Digits));
         return(true);
      }
      if(r.bias == CRT_BEARISH && sweeperHi > 0.0 &&
         CRT_IsSweepHigh(h, sweeperHi, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = h;
         outAbove = true;
         CRT_Log(cfg.enableDebug,
                 "BEARISH BIAS CLEARED — SL (sweeper high) | SweeperH=" +
                 DoubleToString(sweeperHi, _Digits));
         return(true);
      }

      // SL: body close beyond sweeper body — closed bars only
      if(forming)
         continue;

      if(r.bias == CRT_BULLISH && bodyBot > 0.0 && c < bodyBot)
      {
         outTime = t;
         outPrice = c;
         outAbove = false;
         return(true);
      }
      if(r.bias == CRT_BEARISH && bodyTop > 0.0 && c > bodyTop)
      {
         outTime = t;
         outPrice = c;
         outAbove = true;
         return(true);
      }
   }
   return(false);
}

bool CRT_ConfirmedBiasInvalidatedByOpposite(const string symbol,
                                            const SCRTEngineConfig &cfg,
                                            const SCRTResult &r)
{
   datetime tt;
   double tp;
   bool above;
   if(!CRT_FindOppositeTargetCandle(symbol, cfg, r, tt, tp, above))
      return(false);

   CRT_Log(cfg.enableDebug,
           (r.bias == CRT_BULLISH
            ? "BULLISH BIAS INVALIDATED @ "
            : "BEARISH BIAS INVALIDATED @ ") +
           TimeToString(tt, TIME_DATE|TIME_MINUTES));
   return(true);
}

void CRT_AttachLiveTarget(SCRTResult &r)
{
   if(r.status != STATUS_CONFIRMED || r.bias == CRT_NONE)
      return;
   r.hasTarget = true;
   r.targetTime = r.rangeTime;
   if(r.bias == CRT_BULLISH)
   {
      r.targetPrice = r.crtHigh;
      r.targetAbove = true;
   }
   else
   {
      r.targetPrice = r.crtLow;
      r.targetAbove = false;
   }
}

void CRT_RunEngine(const string symbol, const SCRTEngineConfig &cfg, SCRTResult &display)
{
   CRT_ResultClear(display);
   display.timeframe = cfg.tf;

   const int bars = Bars(symbol, cfg.tf);
   if(bars < 5)
   {
      display.status = STATUS_NONE;
      display.state = STATE_NONE;
      return;
   }

   SCRTKeyLevelSet keys;
   CRT_CollectKeyLevels(symbol, cfg.tf,
                        cfg.enableFVG, cfg.enableOrderBlock, cfg.enableBreaker,
                        cfg.enableSR, cfg.enableOC, cfg.enableATH,
                        cfg.maxBarsScan, cfg.srSwingStrength, keys);

   SCRTResult best;
   CRT_ResultClear(best);
   bool haveBest = false;
   bool bestAlive = false;

   // Strict: only MOST RECENT confirmation counts (no fallback to older CRT)
   const int maxRangeShift = MathMin(cfg.maxBarsScan, bars - 1);
   for(int rangeShift = maxRangeShift; rangeShift >= 2; rangeShift--)
   {
      SCRTRangeCandle range;
      if(!CRT_BuildRangeFromBar(symbol, cfg.tf, rangeShift, range))
         continue;

      if(cfg.enableDebug && rangeShift <= 8)
      {
         CRT_Log(true,
                 "Candidate range candle: Time=" + TimeToString(range.time, TIME_DATE|TIME_MINUTES) +
                 " High=" + DoubleToString(range.rangeHigh, _Digits) +
                 " Low=" + DoubleToString(range.rangeLow, _Digits) +
                 " BodyHigh=" + DoubleToString(range.rangeBodyHigh, _Digits) +
                 " BodyLow=" + DoubleToString(range.rangeBodyLow, _Digits) +
                 " valid=TRUE");
      }

      SCRTResult cand;
      if(!CRT_EvaluateCandidate(symbol, cfg, range, rangeShift, keys, cand))
         continue;

      if(haveBest && cand.confirmationTime < best.confirmationTime)
         continue;

      // Journal-spent (Full TP / SL logged) — never show again
      if(CRT_BiasIsSpent(symbol, cfg.tf, cand.confirmationTime))
         continue;

      datetime tt;
      double tp;
      bool above;
      // Clear only on TP Hit (full target) or SL — NOT mid / near-TP edge
      const bool killed = CRT_FindOppositeTargetCandle(symbol, cfg, cand, tt, tp, above);

      best = cand;
      haveBest = true;
      bestAlive = !killed;

      if(cfg.enableDebug)
         CRT_LogResult(true, cand);
   }

   if(haveBest && bestAlive)
   {
      CRT_AttachLiveTarget(best);
      display = best;
      return;
   }

   if(haveBest && !bestAlive)
   {
      // TP Hit or SL took this CRT — no live bias (stops excess stale bias)
      CRT_BiasMarkSpent(symbol, cfg.tf, best.confirmationTime);
      display.bias = CRT_NONE;
      display.status = STATUS_INVALIDATED;
      display.state = STATE_INVALIDATED;
      display.hasTarget = false;
      display.targetTime = 0;
      display.targetPrice = 0.0;
      display.reason = "Bias cleared (TP Hit or SL).";
      return;
   }

   display.bias = CRT_NONE;
   display.status = STATUS_NONE;
   display.state = STATE_NONE;
}

#endif
