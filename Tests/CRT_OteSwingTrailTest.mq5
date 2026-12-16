#include "..\Include\SwingTrail.mqh"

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
   const string symbol = "__CRT_TRAIL_TEST__";
   g_st_sym = symbol;
   SwingTrailSetPending(symbol, 1, 105.0, 1000, 100.0, 900);
   g_st_pendDrawn = true;
   double target = 0.0;
   Check(!SwingTrailSuggestSl(symbol, 1, 100.0, 110.0, 110.1, 0.01,
                              target, 800, true), "first leg already protected");
   Check(SwingTrailSuggestSl(symbol, 1, 95.0, 110.0, 110.1, 0.01,
                             target, 800, true) && MathAbs(target - 100.0) < 1e-8,
         "second leg receives the same trail");
   Check(!SwingTrailSuggestSl(symbol, 1, 95.0, 110.0, 110.1, 0.01,
                              target, 1100, true), "ignore BOS before position opened");
   Check(!SwingTrailSuggestSl(symbol, 1, 100.0, 110.0, 110.1, 0.01,
                              target, 800) && !g_st_pendOk,
         "ordinary trail still consumes applied level");
   PrintFormat("CRT OTE swing trail: %d failure(s)", failures);
   return(failures);
}
