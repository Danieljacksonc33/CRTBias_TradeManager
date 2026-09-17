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
      if(!bearishDead && isHighSweep)
      {
         const bool tap = CRT_SelectKeyLevelForSweep(
            symbol, cfg.tf,
            keys, KEY_SIDE_BEARISH, t, h, l,
            range.rangeHigh, range.rangeLow,
            cfg.keyLevelTolerancePrice, cfg.requireKeyBeyondExtreme,
            klBear, priLog);
         const bool bodyOk = CRT_BearishBodyCloseValid(c, range.rangeBodyHigh);
         if(tap)
         {
            out.state = STATE_SWEEP_AND_KEY_LEVEL_FOUND;
            if(priLog != "")
               CRT_Log(cfg.enableDebug, priLog);
         }
         if(tap && bodyOk)
            bearishOk = true;
         else if(!tap)
            CRT_Log(cfg.enableDebug, "CRT NOT CONFIRMED — no valid bearish key level before sweep (beyond CRT high).");
      }

      if(!bullishDead && isLowSweep)
      {
         const bool tap = CRT_SelectKeyLevelForSweep(
            symbol, cfg.tf,
            keys, KEY_SIDE_BULLISH, t, h, l,
            range.rangeHigh, range.rangeLow,
            cfg.keyLevelTolerancePrice, cfg.requireKeyBeyondExtreme,
            klBull, priLog);
         const bool bodyOk = CRT_BullishBodyCloseValid(c, range.rangeBodyLow);
         if(tap)
         {
            out.state = STATE_SWEEP_AND_KEY_LEVEL_FOUND;
            if(priLog != "")
               CRT_Log(cfg.enableDebug, priLog);
         }
         if(tap && bodyOk)
            bullishOk = true;
         else if(!tap)
            CRT_Log(cfg.enableDebug, "CRT NOT CONFIRMED — no valid bullish key level before sweep (beyond CRT low).");
      }

      // If this candle confirms, do NOT treat its close as intervening invalidation
      if(bearishOk || bullishOk)
      {
         // fall through to conflict/confirm handling below
      }
      else
      {
         // §18 intervening invalidation — only when this candle did not confirm
         if(!bearishDead && CRT_BearishInvalidatedByClose(c, range.rangeBodyHigh))
         {
            bearishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BEARISH CANDIDATE INVALIDATED | Close > RangeBodyHigh | Close=" +
                    DoubleToString(c, _Digits) + " BodyHigh=" +
                    DoubleToString(range.rangeBodyHigh, _Digits));
         }
         if(!bullishDead && CRT_BullishInvalidatedByClose(c, range.rangeBodyLow))
         {
            bullishDead = true;
            CRT_Log(cfg.enableDebug,
                    "BULLISH CANDIDATE INVALIDATED | Close < RangeBodyLow | Close=" +
                    DoubleToString(c, _Digits) + " BodyLow=" +
                    DoubleToString(range.rangeBodyLow, _Digits));
         }
      }

      if(isHighSweep) sweptHigh = true;
      if(isLowSweep)  sweptLow  = true;

      // §26 conflict before ambiguous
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

      // Strict: both extremes swept ⇒ AMBIGUOUS (never confirm this candidate)
      if((bearishOk || bullishOk) && sweptHigh && sweptLow)
      {
         out.bias = CRT_NONE;
         out.status = STATUS_AMBIGUOUS;
         out.state = STATE_AMBIGUOUS;
         out.reason = "Both CRT_HIGH and CRT_LOW swept before unambiguous confirmation.";
         CRT_Log(cfg.enableDebug, out.reason);
         return(false);
      }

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

      // §25 both sides swept with no confirmation
      if(sweptHigh && sweptLow)
      {
         out.bias = CRT_NONE;
         out.status = STATUS_AMBIGUOUS;
         out.state = STATE_AMBIGUOUS;
         out.reason = "Both CRT_HIGH and CRT_LOW swept before unambiguous confirmation.";
         CRT_Log(cfg.enableDebug, out.reason);
         return(false);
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

// After confirm, bias dies on earliest later candle that either:
//  1) TOUCHES the target (opposite CRT extreme) — no close; includes bar 0
//     BUY → CRT high; SELL → CRT low
//  2) closes beyond sweep candle body (closed bar only)
//  3) RE-TOUCHES the SWEEPER candle wick — no close; includes bar 0
//     BUY → sweeper low; SELL → sweeper high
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

      // Rule A: target touched (opposite CRT extreme) — touch only
      if(r.bias == CRT_BULLISH &&
         CRT_IsSweepHigh(h, r.crtHigh, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = h;
         outAbove = true;
         CRT_Log(cfg.enableDebug,
                 "BULLISH BIAS CLEARED — target (CRT high) touched | CRT_H=" +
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
                 "BEARISH BIAS CLEARED — target (CRT low) touched | CRT_L=" +
                 DoubleToString(r.crtLow, _Digits));
         return(true);
      }

      // Rule C: re-touch sweeper wick — touch only
      if(r.bias == CRT_BULLISH && sweeperLo > 0.0 &&
         CRT_IsSweepLow(l, sweeperLo, cfg.sweepTolerancePrice))
      {
         outTime = t;
         outPrice = l;
         outAbove = false;
         CRT_Log(cfg.enableDebug,
                 "BULLISH BIAS CLEARED — sweeper low wick touched | SweeperL=" +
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
                 "BEARISH BIAS CLEARED — sweeper high wick touched | SweeperH=" +
                 DoubleToString(sweeperHi, _Digits));
         return(true);
      }

      // Rule B: body close beyond sweeper body — closed bars only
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
            ? "BULLISH BIAS INVALIDATED — opposite CRT high tapped @ "
            : "BEARISH BIAS INVALIDATED — opposite CRT low tapped @ ") +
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

      datetime tt;
      double tp;
      bool above;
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
      // Most recent CRT killed — NONE, no target residue
      display.bias = CRT_NONE;
      display.status = STATUS_INVALIDATED;
      display.state = STATE_INVALIDATED;
      display.hasTarget = false;
      display.targetTime = 0;
      display.targetPrice = 0.0;
      display.reason = "Bias cleared (opposite CRT / sweep takeout).";
      return;
   }

   display.bias = CRT_NONE;
   display.status = STATUS_NONE;
   display.state = STATE_NONE;
}

#endif
