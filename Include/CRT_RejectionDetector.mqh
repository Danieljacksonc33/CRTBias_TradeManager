//+------------------------------------------------------------------+
//| CRT_RejectionDetector.mqh — A/B reclaim across CRT High/Low      |
//| Candle A = CRT range (wick high/low). Candle B = sweeper.        |
//| Valid B: wick takes CRT extreme, close comes BACK INSIDE A,      |
//|          and B has NOT traded 60% into A before close.           |
//| Invalid B: close beyond A, OR B traded to/through 60% of A.      |
//| Scope: confirmation only — do not use for Entry TP1 (50%).       |
//+------------------------------------------------------------------+
#ifndef CRT_REJECTION_DETECTOR_MQH
#define CRT_REJECTION_DETECTOR_MQH

#define CRT_B_MAX_DEPTH_INTO_A  0.60

// Close must finish inside Candle A's CRT range [Low, High].
bool CRT_CloseInsideCRT(const double confirmationClose,
                        const double crtHigh,
                        const double crtLow)
{
   return(confirmationClose <= crtHigh && confirmationClose >= crtLow);
}

// Sell sweeper: swept CRT High, close back inside A (at/below High, at/above Low).
bool CRT_BearishBodyCloseValid(const double confirmationClose,
                               const double crtHigh,
                               const double crtLow)
{
   return(CRT_CloseInsideCRT(confirmationClose, crtHigh, crtLow));
}

// Buy sweeper: swept CRT Low, close back inside A (at/above Low, at/below High).
bool CRT_BullishBodyCloseValid(const double confirmationClose,
                               const double crtHigh,
                               const double crtLow)
{
   return(CRT_CloseInsideCRT(confirmationClose, crtHigh, crtLow));
}

// Sell: 60% of A measured from CRT High down toward CRT Low.
double CRT_Bearish60OfA(const double crtHigh, const double crtLow)
{
   const double span = crtHigh - crtLow;
   if(span <= 0.0)
      return(crtHigh);
   return(crtHigh - span * CRT_B_MAX_DEPTH_INTO_A);
}

// Buy: 60% of A measured from CRT Low up toward CRT High.
double CRT_Bullish60OfA(const double crtHigh, const double crtLow)
{
   const double span = crtHigh - crtLow;
   if(span <= 0.0)
      return(crtLow);
   return(crtLow + span * CRT_B_MAX_DEPTH_INTO_A);
}

// Sell B invalid if its low has already traded to/through 60% of A before close.
bool CRT_BearishBTradedPast60OfA(const double candleLow,
                                 const double crtHigh,
                                 const double crtLow)
{
   if(crtHigh <= crtLow)
      return(true);
   return(candleLow <= CRT_Bearish60OfA(crtHigh, crtLow));
}

// Buy B invalid if its high has already traded to/through 60% of A before close.
bool CRT_BullishBTradedPast60OfA(const double candleHigh,
                                 const double crtHigh,
                                 const double crtLow)
{
   if(crtHigh <= crtLow)
      return(true);
   return(candleHigh >= CRT_Bullish60OfA(crtHigh, crtLow));
}

// Sell path dies if a later candle closes above CRT High (no reclaim).
bool CRT_BearishInvalidatedByClose(const double candleClose,
                                   const double crtHigh)
{
   return(candleClose > crtHigh);
}

// Buy path dies if a later candle closes below CRT Low (no reclaim).
bool CRT_BullishInvalidatedByClose(const double candleClose,
                                   const double crtLow)
{
   return(candleClose < crtLow);
}

#endif
