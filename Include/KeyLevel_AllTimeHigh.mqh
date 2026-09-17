//+------------------------------------------------------------------+
//| KeyLevel_AllTimeHigh.mqh — highest high in loaded CRT-TF data    |
//| Source mentions ATH as possible key level; math is implementation|
//+------------------------------------------------------------------+
#ifndef KEYLEVEL_ALLTIMEHIGH_MQH
#define KEYLEVEL_ALLTIMEHIGH_MQH

#include "KeyLevel_FVG.mqh"

void KeyLevel_AllTimeHigh_Detect(const string symbol,
                                 const ENUM_TIMEFRAMES tf,
                                 SCRTKeyLevelSet &set)
{
   const int bars = Bars(symbol, tf);
   if(bars < 2)
      return;

   double ath = 0.0;
   datetime athTime = 0;
   for(int i = 1; i < bars; i++)
   {
      const double h = iHigh(symbol, tf, i);
      if(h > ath)
      {
         ath = h;
         athTime = iTime(symbol, tf, i);
      }
   }
   if(ath <= 0.0)
      return;

   SCRTKeyLevel kl;
   CRT_KeyLevelClear(kl);
   kl.valid = true;
   kl.type = KEY_ALL_TIME_HIGH;
   kl.side = KEY_SIDE_BEARISH;
   kl.keyLevelHigh = ath;
   kl.keyLevelLow  = ath;
   kl.keyLevelMid  = ath;
   kl.keyLevelTime = athTime;
   kl.isZone = false;
   CRT_KeySetAdd(set, kl);
}

#endif
