#include "..\Include\CRT_JournalLegMath.mqh"

int failures = 0;

void Check(const bool condition, const string description)
{
   if(!condition)
   {
      failures++;
      Print("FAIL: ", description);
   }
}

bool Near(const double actual, const double expected)
{
   return(MathAbs(actual - expected) < 1e-8);
}

int OnStart()
{
   SCRTJournalLeg a, b;
   double ar = 0.0, br = 0.0;
   CRT_JournalLegInit(a);
   CRT_JournalLegInit(b);
   CRT_JournalLegEntry(a, 100, 1, 90, 1);
   CRT_JournalLegExit(a, 120, 1);
   CRT_JournalLegEntry(b, 100, 1, 90, 1);
   CRT_JournalLegExit(b, 130, 1);
   Check(CRT_JournalLegResult(a, false, ar) && Near(ar, 2), "OTE1 2R");
   Check(CRT_JournalLegResult(b, false, br) && Near(br, 3), "OTE2 3R");
   Check(Near(ar + br, 5), "unweighted leg sum");
   Check(!CRT_JournalLegResult(b, true, br), "position still open");

   CRT_JournalLegInit(b);
   CRT_JournalLegEntry(b, 100, 1, 110, -1);
   CRT_JournalLegExit(b, 105, 1);
   Check(CRT_JournalLegResult(b, false, br) && Near(br, -0.5), "signed sell loss");
   CRT_JournalLegInit(b);
   Check(!CRT_JournalLegResult(b, false, br), "missing leg");
   CRT_JournalLegEntry(b, 100, 1, 0, 1);
   CRT_JournalLegExit(b, 110, 1);
   Check(!CRT_JournalLegResult(b, false, br), "missing stop");

   CRT_JournalLegInit(b);
   CRT_JournalLegEntry(b, 100, 1, 90, 1);
   CRT_JournalLegEntry(b, 104, 3, 90, 1);
   CRT_JournalLegExit(b, 113, 1);
   Check(!CRT_JournalLegResult(b, false, br), "partial close");
   CRT_JournalLegExit(b, 123, 3);
   Check(CRT_JournalLegResult(b, false, br) && Near(br, 17.5 / 13.0),
         "independent entry and exit VWAP");
   CRT_JournalLegEntry(b, 104, 1, 91, 1);
   Check(!CRT_JournalLegResult(b, false, br), "different stops unavailable");

   PrintFormat("CRT journal leg math: %d failure(s)", failures);
   return(failures);
}
