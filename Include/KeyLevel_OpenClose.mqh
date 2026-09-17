//+------------------------------------------------------------------+
//| KeyLevel_OpenClose.mqh                                           |
//| Body open/close levels: Max(O,C)=resistance, Min(O,C)=support.   |
//| Unmitigated filter applied at selection time.                    |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_OPENCLOSE_MQH
#define KEYLEVEL_OPENCLOSE_MQH

#include "KeyLevel_FVG.mqh"

void KeyLevel_OpenClose_Detect(const string symbol,
                               const ENUM_TIMEFRAMES tf,
                               const int barsToScan,
                               SCRTKeyLevelSet &set)
{
   const int bars = Bars(symbol, tf);
   const int limit = MathMin(barsToScan, bars - 1);
   for(int i = 1; i <= limit; i++)
   {
      const double o = iOpen(symbol, tf, i);
      const double c = iClose(symbol, tf, i);
      if(o <= 0.0 || c <= 0.0)
         continue;

      const double bodyHi = MathMax(o, c);
      const double bodyLo = MathMin(o, c);
      const datetime t = iTime(symbol, tf, i);

      // Resistance candidate — tap from below on sweep high
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_OPEN_CLOSE;
         kl.side = KEY_SIDE_BEARISH;
         kl.keyLevelHigh = bodyHi;
         kl.keyLevelLow  = bodyHi;
         kl.keyLevelMid  = bodyHi;
         kl.keyLevelTime = t;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }

      // Support candidate — tap from above on sweep low
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_OPEN_CLOSE;
         kl.side = KEY_SIDE_BULLISH;
         kl.keyLevelHigh = bodyLo;
         kl.keyLevelLow  = bodyLo;
         kl.keyLevelMid  = bodyLo;
         kl.keyLevelTime = t;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }
   }
}

#endif
