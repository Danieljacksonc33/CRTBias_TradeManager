//+------------------------------------------------------------------+
//| CRT_RangeDetector.mqh — source-defined range candle              |
//+------------------------------------------------------------------+
#ifndef CRT_RANGE_DETECTOR_MQH
#define CRT_RANGE_DETECTOR_MQH

#include "CRT_Types.mqh"

bool CRT_IsValidRangeCandle(const double open, const double high,
                            const double low, const double close)
{
   const double bodyHigh = MathMax(open, close);
   const double bodyLow  = MathMin(open, close);
   // Upper wick > 0 AND Lower wick > 0
   return(high > bodyHigh && low < bodyLow);
}

bool CRT_BuildRangeFromBar(const string symbol, const ENUM_TIMEFRAMES tf,
                           const int shift, SCRTRangeCandle &out)
{
   if(shift < 1)
      return(false); // never use forming bar

   const double o = iOpen(symbol, tf, shift);
   const double h = iHigh(symbol, tf, shift);
   const double l = iLow(symbol, tf, shift);
   const double c = iClose(symbol, tf, shift);
   if(h <= 0.0 || l <= 0.0)
      return(false);
   if(!CRT_IsValidRangeCandle(o, h, l, c))
      return(false);

   out.time          = iTime(symbol, tf, shift);
   out.rangeOpen     = o;
   out.rangeHigh     = h;
   out.rangeLow      = l;
   out.rangeClose    = c;
   out.rangeBodyHigh = MathMax(o, c);
   out.rangeBodyLow  = MathMin(o, c);
   out.shift         = shift;
   return(true);
}

#endif
