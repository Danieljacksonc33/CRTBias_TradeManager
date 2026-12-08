//+------------------------------------------------------------------+
//| KeyLevel_SupportResistance.mqh                                   |
//| S/R = opposite-direction CLOSED pair at shared close→open level. |
//| Resistance (yellow): bullish close → next bearish open.          |
//| Support (white):     bearish close → next bullish open.          |
//| Forming candle never used. Unmitigated at selection.             |
//| swingStrength kept for API compat (unused — junction model).     |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_SUPPORTRESISTANCE_MQH
#define KEYLEVEL_SUPPORTRESISTANCE_MQH

#include "KeyLevel_FVG.mqh"
#include "KeyLevel_OpenClose.mqh"

void KeyLevel_SupportResistance_Detect(const string symbol,
                                       const ENUM_TIMEFRAMES tf,
                                       const int barsToScan,
                                       const int /*swingStrength*/,
                                       SCRTKeyLevelSet &set)
{
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return;

   const int bars = Bars(symbol, tf);
   const int limit = MathMin(barsToScan, bars - 2);
   for(int i = 1; i <= limit; i++)
   {
      const int newer = i;
      const int older = i + 1;

      const double o1 = iOpen(symbol, tf, older);
      const double c1 = iClose(symbol, tf, older);
      const double o2 = iOpen(symbol, tf, newer);
      const double c2 = iClose(symbol, tf, newer);
      if(o1 <= 0.0 || c1 <= 0.0 || o2 <= 0.0 || c2 <= 0.0)
         continue;
      if(!KeyLevel_JunctionSameLevel(c1, o2, point))
         continue;

      const datetime t = iTime(symbol, tf, newer);
      const double lvl = c1;

      // Resistance (yellow): bullish → bearish
      if(KeyLevel_CandleBull(o1, c1) && KeyLevel_CandleBear(o2, c2))
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_SUPPORT_RESISTANCE;
         kl.side = KEY_SIDE_BEARISH;
         kl.keyLevelHigh = lvl;
         kl.keyLevelLow  = lvl;
         kl.keyLevelMid  = lvl;
         kl.keyLevelTime = t;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }

      // Support (white): bearish → bullish
      if(KeyLevel_CandleBear(o1, c1) && KeyLevel_CandleBull(o2, c2))
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_SUPPORT_RESISTANCE;
         kl.side = KEY_SIDE_BULLISH;
         kl.keyLevelHigh = lvl;
         kl.keyLevelLow  = lvl;
         kl.keyLevelMid  = lvl;
         kl.keyLevelTime = t;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }
   }
}

#endif
