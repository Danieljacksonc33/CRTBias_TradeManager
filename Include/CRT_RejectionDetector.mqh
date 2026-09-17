//+------------------------------------------------------------------+
//| CRT_RejectionDetector.mqh — body-close rules                     |
//+------------------------------------------------------------------+
#ifndef CRT_REJECTION_DETECTOR_MQH
#define CRT_REJECTION_DETECTOR_MQH

bool CRT_BearishBodyCloseValid(const double confirmationClose,
                               const double rangeBodyHigh)
{
   return(confirmationClose <= rangeBodyHigh);
}

bool CRT_BullishBodyCloseValid(const double confirmationClose,
                               const double rangeBodyLow)
{
   return(confirmationClose >= rangeBodyLow);
}

bool CRT_BearishInvalidatedByClose(const double candleClose,
                                   const double rangeBodyHigh)
{
   return(candleClose > rangeBodyHigh);
}

bool CRT_BullishInvalidatedByClose(const double candleClose,
                                   const double rangeBodyLow)
{
   return(candleClose < rangeBodyLow);
}

#endif
