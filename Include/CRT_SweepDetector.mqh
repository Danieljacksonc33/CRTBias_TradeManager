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

#endif
