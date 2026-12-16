#include "..\Include\CRT_OteMidStop.mqh"

int failures = 0;

void Check(const bool condition, const string description)
{
   if(!condition)
   {
      failures++;
      Print("FAIL: ", description);
   }
}

int OnStart()
{
   double target = 0.0;
   Check(CRT_OteMidStopTarget(POSITION_TYPE_BUY, 100.12, 0.25, 2, 99.0, target) &&
         MathAbs(target - 100.25) < 1e-8, "buy rounds up to tick");
   Check(CRT_OteMidStopTarget(POSITION_TYPE_SELL, 100.12, 0.25, 2, 101.0, target) &&
         MathAbs(target - 100.0) < 1e-8, "sell rounds down to tick");
   Check(!CRT_OteMidStopTarget(POSITION_TYPE_BUY, 100.12, 0.25, 2, 101.0, target),
         "do not loosen buy stop");
   Check(!CRT_OteMidStopTarget(POSITION_TYPE_SELL, 100.12, 0.25, 2, 99.0, target),
         "do not loosen sell stop");
   Check(!CRT_OteMidStopTarget(POSITION_TYPE_BUY, 100.0, 0.0, 2, 99.0, target),
         "reject unavailable tick size");
   PrintFormat("CRT OTE midpoint stop: %d failure(s)", failures);
   return(failures);
}
