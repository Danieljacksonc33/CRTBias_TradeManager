//+------------------------------------------------------------------+
//| CRT_Logger.mqh                                                   |
//+------------------------------------------------------------------+
#ifndef CRT_LOGGER_MQH
#define CRT_LOGGER_MQH

#include "CRT_Types.mqh"

void CRT_Log(const bool enable, const string msg)
{
   if(enable)
      Print("CRT DEBUG | ", msg);
}

void CRT_LogResult(const bool enable, const SCRTResult &r)
{
   if(!enable)
      return;
   Print("========== CRT DEBUG ==========");
   Print("State: ", CRT_StateToString(r.state));
   Print("Bias: ", CRT_BiasToString(r.bias));
   Print("Status: ", CRT_StatusToString(r.status));
   Print("Range: ", TimeToString(r.rangeTime, TIME_DATE|TIME_MINUTES));
   Print("CRT High: ", DoubleToString(r.crtHigh, _Digits));
   Print("CRT Low: ", DoubleToString(r.crtLow, _Digits));
   Print("Body High: ", DoubleToString(r.rangeBodyHigh, _Digits));
   Print("Body Low: ", DoubleToString(r.rangeBodyLow, _Digits));
   Print("Key: ", r.keyName, " H=", DoubleToString(r.keyLevelHigh, _Digits),
         " L=", DoubleToString(r.keyLevelLow, _Digits));
   Print("Sweep: ", CRT_SweepToString(r.sweep));
   Print("Key tap: ", (r.keyLevelTap ? "YES" : "NO"));
   Print("Conf close: ", DoubleToString(r.confirmationClose, _Digits));
   if(r.reason != "")
      Print("Reason: ", r.reason);
   Print("===============================");
}

#endif
