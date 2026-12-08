//+------------------------------------------------------------------+
//| CRT_SweepDetector.mqh                                            |
//+------------------------------------------------------------------+
#ifndef CRT_SWEEP_DETECTOR_MQH
#define CRT_SWEEP_DETECTOR_MQH

bool CRT_IsSweepHigh(const double candleHigh, const double crtHigh,
                     const double sweepTolerancePrice)
{
   return(candleHigh >= (crtHigh - sweepTolerancePrice));
}

bool CRT_IsSweepLow(const double candleLow, const double crtLow,
                    const double sweepTolerancePrice)
{
   return(candleLow <= (crtLow + sweepTolerancePrice));
}

// Buy resistance nearest the CRT high: bearish candle open and bullish candle close.
// Sell support nearest the CRT low: bullish candle open and bearish candle close.
double CRT_NearTargetEdge(const ENUM_CRT_BIAS bias,
                          const double rangeOpen, const double rangeClose,
                          const double confOpen, const double confClose,
                          const double crtHigh, const double crtLow)
{
   if(rangeOpen <= 0.0 || rangeClose <= 0.0 || confOpen <= 0.0 || confClose <= 0.0)
      return(0.0);
   if(crtHigh <= crtLow)
      return(0.0);

   if(bias == CRT_BULLISH)
   {
      if(!(rangeClose < rangeOpen && confClose > confOpen))
         return(0.0);
      double level = 0.0;
      if(rangeOpen < crtHigh)
         level = rangeOpen;
      if(confClose < crtHigh && confClose > level)
         level = confClose;
      return(level);
   }

   if(bias == CRT_BEARISH)
   {
      if(!(rangeClose > rangeOpen && confClose < confOpen))
         return(0.0);
      double level = 0.0;
      if(rangeOpen > crtLow)
         level = rangeOpen;
      if(confClose > crtLow && (level <= 0.0 || confClose < level))
         level = confClose;
      return(level);
   }
   return(0.0);
}

#endif
