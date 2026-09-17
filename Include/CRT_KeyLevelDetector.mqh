//+------------------------------------------------------------------+
//| CRT_KeyLevelDetector.mqh — collect + tap + priority select       |
//| Strict: key must be OUTSIDE CRT range + UNMITIGATED until sweep. |
//+------------------------------------------------------------------+
#ifndef CRT_KEY_LEVEL_DETECTOR_MQH
#define CRT_KEY_LEVEL_DETECTOR_MQH

#include "KeyLevel_FVG.mqh"
#include "KeyLevel_OrderBlock.mqh"
#include "KeyLevel_Breaker.mqh"
#include "KeyLevel_SupportResistance.mqh"
#include "KeyLevel_OpenClose.mqh"
#include "KeyLevel_AllTimeHigh.mqh"

bool CRT_KeyLevelIntersectsCandle(const SCRTKeyLevel &kl,
                                  const double candleHigh,
                                  const double candleLow,
                                  const double tolerancePrice)
{
   if(!kl.valid)
      return(false);

   const double top = MathMax(kl.keyLevelHigh, kl.keyLevelLow) + tolerancePrice;
   const double bot = MathMin(kl.keyLevelHigh, kl.keyLevelLow) - tolerancePrice;

   // CandleHigh >= KeyLevelLow AND CandleLow <= KeyLevelHigh
   return(candleHigh >= bot && candleLow <= top);
}

void CRT_CollectKeyLevels(const string symbol,
                          const ENUM_TIMEFRAMES tf,
                          const bool enableFVG,
                          const bool enableOrderBlock,
                          const bool enableBreaker,
                          const bool enableSR,
                          const bool enableOC,
                          const bool enableATH,
                          const int barsToScan,
                          const int srSwingStrength,
                          SCRTKeyLevelSet &set)
{
   CRT_KeySetClear(set);
   if(enableFVG)
      KeyLevel_FVG_Detect(symbol, tf, barsToScan, set);
   if(enableOrderBlock)
      KeyLevel_OrderBlock_Detect(set);
   if(enableBreaker)
      KeyLevel_Breaker_Detect(set);
   if(enableSR)
      KeyLevel_SupportResistance_Detect(symbol, tf, barsToScan, srSwingStrength, set);
   if(enableOC)
      KeyLevel_OpenClose_Detect(symbol, tf, barsToScan, set);
   if(enableATH)
      KeyLevel_AllTimeHigh_Detect(symbol, tf, set);
}

// STRICT: entire key must sit OUTSIDE the CRT range (not inside / overlapping).
// Bearish: bottom of key > CRT high. Bullish: top of key < CRT low.
bool CRT_KeyLevelBeyondExtreme(const SCRTKeyLevel &kl,
                               const ENUM_CRT_KEY_SIDE side,
                               const double crtHigh,
                               const double crtLow,
                               const double tolerancePrice)
{
   const double top = MathMax(kl.keyLevelHigh, kl.keyLevelLow);
   const double bot = MathMin(kl.keyLevelHigh, kl.keyLevelLow);
   if(side == KEY_SIDE_BEARISH)
      return(bot > (crtHigh + tolerancePrice));
   if(side == KEY_SIDE_BULLISH)
      return(top < (crtLow - tolerancePrice));
   return(false);
}

// Unmitigated = no CLOSED candle AFTER the origin bar and BEFORE the sweep
// has already traded into the key. Sweep candle is the first valid tap.
// Uses exact=false on iBarShift so off-by-time bars still resolve.
bool CRT_KeyLevelUnmitigated(const string symbol,
                             const ENUM_TIMEFRAMES tf,
                             const SCRTKeyLevel &kl,
                             const datetime sweepTime,
                             const double tolerancePrice)
{
   if(!kl.valid || kl.keyLevelTime <= 0 || sweepTime <= kl.keyLevelTime)
      return(false);

   const int sweepShift = iBarShift(symbol, tf, sweepTime, false);
   const int keyShift   = iBarShift(symbol, tf, kl.keyLevelTime, false);
   if(sweepShift < 0 || keyShift < 0)
      return(false);
   if(keyShift <= sweepShift)
      return(false);

   // Bars strictly between origin and sweep
   for(int s = keyShift - 1; s > sweepShift; s--)
   {
      if(s < 1)
         break;
      if(CRT_KeyLevelIntersectsCandle(kl, iHigh(symbol, tf, s), iLow(symbol, tf, s),
                                      tolerancePrice))
         return(false);
   }
   return(true);
}

// Prefer type priority (FVG/O/C over floating S/R), then most recent.
bool CRT_SelectKeyLevelForSweep(const string symbol,
                                const ENUM_TIMEFRAMES tf,
                                const SCRTKeyLevelSet &set,
                                const ENUM_CRT_KEY_SIDE requiredSide,
                                const datetime sweepTime,
                                const double candleHigh,
                                const double candleLow,
                                const double crtHigh,
                                const double crtLow,
                                const double tolerancePrice,
                                const bool requireBeyondExtreme,
                                SCRTKeyLevel &out,
                                string &selectLog)
{
   CRT_KeyLevelClear(out);
   selectLog = "";

   bool found = false;
   SCRTKeyLevel best;
   CRT_KeyLevelClear(best);

   for(int i = 0; i < set.count; i++)
   {
      SCRTKeyLevel kl = set.items[i];
      if(!kl.valid)
         continue;
      if(kl.side != requiredSide)
         continue;
      if(kl.keyLevelTime >= sweepTime)
         continue;
      if(requireBeyondExtreme &&
         !CRT_KeyLevelBeyondExtreme(kl, requiredSide, crtHigh, crtLow, tolerancePrice))
         continue;
      if(!requireBeyondExtreme)
      {
         const double top = MathMax(kl.keyLevelHigh, kl.keyLevelLow);
         const double bot = MathMin(kl.keyLevelHigh, kl.keyLevelLow);
         if(bot < crtHigh && top > crtLow)
            continue;
      }
      if(!CRT_KeyLevelUnmitigated(symbol, tf, kl, sweepTime, tolerancePrice))
         continue;
      if(!CRT_KeyLevelIntersectsCandle(kl, candleHigh, candleLow, tolerancePrice))
         continue;

      if(!found)
      {
         best = kl;
         found = true;
         continue;
      }

      const int rankNew = CRT_KeyTypePriorityRank(kl.type);
      const int rankBest = CRT_KeyTypePriorityRank(best.type);
      // Type priority first (O/C beats S/R), then newer origin
      if(rankNew < rankBest)
      {
         best = kl;
         continue;
      }
      if(rankNew == rankBest && kl.keyLevelTime > best.keyLevelTime)
         best = kl;
   }

   if(!found)
      return(false);

   out = best;
   selectLog = "KEY LEVEL SELECTED (unmitigated + outside CRT).";
   return(true);
}

#endif
