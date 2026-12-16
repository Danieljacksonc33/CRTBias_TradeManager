#include "..\Include\CRT_OteFresh.mqh"
#include "..\Include\CRT_OteRisk.mqh"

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
   Check(CRT_OteSweeperExpectedClose(D'2024.02.01 00:00', PERIOD_MN1) ==
         D'2024.03.01 00:00', "leap-month close follows the calendar");
   Check(CRT_OteSweeperExpectedClose(D'2024.12.01 00:00', PERIOD_MN1) ==
         D'2025.01.01 00:00', "monthly close crosses the year");
   Check(CRT_OteFreshSweeper(100, 200, 150, 200, 200, 100),
         "sweeper closes after startup with a fresh quote");
   Check(CRT_OteFreshSweeper(100, 200, 150, 201, 200, 100),
         "next-second scan is permitted");
   Check(!CRT_OteFreshSweeper(100, 200, 200, 200, 200, 100),
         "startup at or after close is not fresh");
   Check(!CRT_OteFreshSweeper(100, 200, 150, 202, 202, 100),
         "late scan cannot enter");
   Check(!CRT_OteFreshSweeper(100, 200, 150, 200, 199, 100),
         "stale symbol quote cannot enter");
   Check(!CRT_OteFreshSweeper(100, 200, 150, 200, 200, 99),
         "different closed bar cannot enter");
   Check(!CRT_OteFreshSweeper(100, 200, 150, 199, 199, 100),
         "forming sweeper cannot enter");
   Check(CRT_OteBothMidRrQualified(true, 100, 100, 90, 120),
         "both buy legs at 2R qualify");
   Check(!CRT_OteBothMidRrQualified(true, 105, 100, 90, 120),
         "insufficient OTE1 blocks a qualifying OTE2");
   Check(!CRT_OteBothMidRrQualified(true, 100, 105, 90, 120),
         "insufficient OTE2 blocks a qualifying OTE1");
   Check(CRT_OteBothMidRrQualified(false, 100, 100, 110, 80),
         "both sell legs at 2R qualify");
   Check(!CRT_OteBothMidRrQualified(false, 95, 100, 110, 80),
         "insufficient sell OTE1 blocks the setup");
   Check(!CRT_OteMidRrQualified(false, 1.19996, 1.20191, 1.19956),
         "AUDNZD setup below 2R to midpoint is rejected");
   Check(CRT_OteMidRrQualified(false, 1.19996, 1.20000, 1.19988),
         "decimal-price sell at exactly 2R qualifies");
   Check(!CRT_OteMidRrQualified(true, 2.0, 1.0, 3.9999999999995) &&
         !CRT_OteMidRrQualified(false, 2.0, 3.0, 0.0000000000005),
         "even a small shortfall is not rounded up to 2R");
   bool checked = true, qualified = true;
   double reference = 100.0;
   CRT_OteRecordActualFill(true, 105, 90, 120, checked, qualified, reference);
   Check(checked && !qualified && reference == 105,
         "actual sub-2R buy fill overrides a qualifying quote");
   CRT_OteRecordActualFill(false, 95, 110, 80, checked, qualified, reference);
   Check(checked && !qualified && reference == 95,
         "actual sub-2R sell fill overrides a qualifying quote");
   CRT_OteRecordActualFill(false, 100, 110, 80, checked, qualified, reference);
   Check(checked && qualified && reference == 100,
         "actual exact-2R sell fill remains qualified");
   CRT_OteRecordActualFill(true, 0, 90, 120, checked, qualified, reference);
   Check(checked && !qualified,
         "missing actual fill fails closed");
   PrintFormat("CRT OTE freshness: %d failure(s)", failures);
   return(failures);
}
