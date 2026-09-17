//+------------------------------------------------------------------+
//| KeyLevel_FVG.mqh                                                 |
//| IMPLEMENTATION-DEFINED: classic 3-candle imbalance gap.          |
//| Not a direct transcript formula.                                 |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_FVG_MQH
#define KEYLEVEL_FVG_MQH

#include "CRT_Types.mqh"

#define CRT_MAX_KEYS 1024

struct SCRTKeyLevelSet
{
   SCRTKeyLevel items[CRT_MAX_KEYS];
   int          count;
};

void CRT_KeySetClear(SCRTKeyLevelSet &set) { set.count = 0; }

bool CRT_KeySetAdd(SCRTKeyLevelSet &set, const SCRTKeyLevel &kl)
{
   if(!kl.valid || set.count >= CRT_MAX_KEYS)
      return(false);
   set.items[set.count++] = kl;
   return(true);
}

void KeyLevel_FVG_Detect(const string symbol, const ENUM_TIMEFRAMES tf,
                         const int barsToScan, SCRTKeyLevelSet &set)
{
   const int bars = Bars(symbol, tf);
   const int limit = MathMin(barsToScan, bars - 3);
   for(int i = 1; i <= limit; i++)
   {
      const double high0 = iHigh(symbol, tf, i);
      const double low0  = iLow(symbol, tf, i);
      const double high2 = iHigh(symbol, tf, i + 2);
      const double low2  = iLow(symbol, tf, i + 2);
      const datetime t   = iTime(symbol, tf, i); // known when candle i closed

      if(low0 > high2)
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_FVG;
         kl.side = KEY_SIDE_BULLISH;
         kl.keyLevelHigh = low0;
         kl.keyLevelLow  = high2;
         kl.keyLevelMid  = 0.5 * (kl.keyLevelHigh + kl.keyLevelLow);
         kl.keyLevelTime = t;
         kl.isZone = true;
         CRT_KeySetAdd(set, kl);
      }
      if(high0 < low2)
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_FVG;
         kl.side = KEY_SIDE_BEARISH;
         kl.keyLevelHigh = low2;
         kl.keyLevelLow  = high0;
         kl.keyLevelMid  = 0.5 * (kl.keyLevelHigh + kl.keyLevelLow);
         kl.keyLevelTime = t;
         kl.isZone = true;
         CRT_KeySetAdd(set, kl);
      }
   }
}

#endif
