//+------------------------------------------------------------------+
//| KeyLevel_SupportResistance.mqh                                   |
//| Swing pivot S/R locked to pivot candle BODY (O/C), not wick tip. |
//| keyLevelTime = pivot bar (mitigation starts after that bar).     |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_SUPPORTRESISTANCE_MQH
#define KEYLEVEL_SUPPORTRESISTANCE_MQH

#include "KeyLevel_FVG.mqh"

void KeyLevel_SupportResistance_Detect(const string symbol,
                                       const ENUM_TIMEFRAMES tf,
                                       const int barsToScan,
                                       const int swingStrength,
                                       SCRTKeyLevelSet &set)
{
   if(swingStrength < 1)
      return;

   const int bars = Bars(symbol, tf);
   const int start = swingStrength + 1;
   const int end   = MathMin(barsToScan, bars - swingStrength - 1);
   for(int i = start; i <= end; i++)
   {
      const double hi = iHigh(symbol, tf, i);
      const double lo = iLow(symbol, tf, i);
      const double o  = iOpen(symbol, tf, i);
      const double c  = iClose(symbol, tf, i);
      if(o <= 0.0 || c <= 0.0)
         continue;

      // Lock S/R to body O/C of the pivot (not wick tip)
      const double bodyHi = MathMax(o, c);
      const double bodyLo = MathMin(o, c);

      bool isRes = true;
      bool isSup = true;
      for(int k = 1; k <= swingStrength; k++)
      {
         if(hi <= iHigh(symbol, tf, i - k) || hi <= iHigh(symbol, tf, i + k))
            isRes = false;
         if(lo >= iLow(symbol, tf, i - k) || lo >= iLow(symbol, tf, i + k))
            isSup = false;
      }

      // Must be confirmed (right-side bars exist). Origin = pivot bar time.
      const datetime pivotTime = iTime(symbol, tf, i);

      if(isRes)
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_SUPPORT_RESISTANCE;
         kl.side = KEY_SIDE_BEARISH; // resistance = body high of swing high
         kl.keyLevelHigh = bodyHi;
         kl.keyLevelLow  = bodyHi;
         kl.keyLevelMid  = bodyHi;
         kl.keyLevelTime = pivotTime;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }
      if(isSup)
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_SUPPORT_RESISTANCE;
         kl.side = KEY_SIDE_BULLISH; // support = body low of swing low
         kl.keyLevelHigh = bodyLo;
         kl.keyLevelLow  = bodyLo;
         kl.keyLevelMid  = bodyLo;
         kl.keyLevelTime = pivotTime;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }
   }
}

#endif
