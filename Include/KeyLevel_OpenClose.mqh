//+------------------------------------------------------------------+
//| KeyLevel_OpenClose.mqh                                           |
//| O/C = same-direction CLOSED pair at shared close→open level.     |
//| Bearish O/C: bearish close → next bearish open (red on chart).   |
//| Bullish O/C: bullish close → next bullish open.                  |
//| Forming candle (shift 0) never used. Unmitigated at selection.   |
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_OPENCLOSE_MQH
#define KEYLEVEL_OPENCLOSE_MQH

#include "KeyLevel_FVG.mqh"

bool KeyLevel_JunctionSameLevel(const double a, const double b, const double point)
{
   if(point <= 0.0)
      return(false);
   return(MathAbs(a - b) <= point);
}

bool KeyLevel_CandleBull(const double o, const double c) { return(c > o); }
bool KeyLevel_CandleBear(const double o, const double c) { return(c < o); }

void KeyLevel_OpenClose_Detect(const string symbol,
                               const ENUM_TIMEFRAMES tf,
                               const int barsToScan,
                               SCRTKeyLevelSet &set)
{
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return;

   const int bars = Bars(symbol, tf);
   // newer=i, older=i+1 — both established (shift >= 1)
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

      const datetime t = iTime(symbol, tf, newer); // confirmed when 2nd candle closed
      const double lvl = c1;

      // Bearish O/C (red): bearish → bearish
      if(KeyLevel_CandleBear(o1, c1) && KeyLevel_CandleBear(o2, c2))
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_OPEN_CLOSE;
         kl.side = KEY_SIDE_BEARISH;
         kl.keyLevelHigh = lvl;
         kl.keyLevelLow  = lvl;
         kl.keyLevelMid  = lvl;
         kl.keyLevelTime = t;
         kl.isZone = false;
         CRT_KeySetAdd(set, kl);
      }

      // Bullish O/C: bullish → bullish
      if(KeyLevel_CandleBull(o1, c1) && KeyLevel_CandleBull(o2, c2))
      {
         SCRTKeyLevel kl;
         CRT_KeyLevelClear(kl);
         kl.valid = true;
         kl.type = KEY_OPEN_CLOSE;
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
