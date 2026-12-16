#include "..\Include\CRT_OteGate.mqh"
#include "..\Include\CRT_OtePriceBand.mqh"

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
   CRT_OteGateZeroFillEvidence evidence;
   ZeroMemory(evidence);
   evidence.historyComplete = true;
   evidence.orderPresent = true;
   evidence.identityMatches = true;
   evidence.type = ORDER_TYPE_BUY_LIMIT;
   evidence.initialVolume = 1.0;
   evidence.currentVolume = 1.0;
   evidence.state = ORDER_STATE_PLACED;
   Check(!CRT_OteGateZeroFillProven(evidence),
         "active pending remains fenced");

   const datetime confirmation = D'2024.01.01 00:00';
   const string held = CRT_OteGateComment("CRT OTE2", PERIOD_H1, confirmation);
   Check(CRT_OteGateLegBlocks(held, "CRT OTE2", PERIOD_H1, confirmation),
         "same pending leg blocks duplicate");
   Check(!CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_PLACED, 123, 0) &&
         !CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_TIMEOUT, 0, 0),
         "placed and unknown ticket outcomes remain fenced");

   evidence.state = ORDER_STATE_EXPIRED;
   Check(CRT_OteGateZeroFillProven(evidence),
         "broker-proven unfilled expiry may settle");
   evidence.historyComplete = false;
   Check(!CRT_OteGateZeroFillProven(evidence),
         "incomplete history after restart remains fenced");
   evidence.historyComplete = true;
   Check(CRT_OteGateZeroFillProven(evidence),
         "reconstructed complete expiry evidence may settle");

   evidence.state = ORDER_STATE_FILLED;
   evidence.positionId = 42;
   evidence.currentVolume = 0.0;
   evidence.reportedDeal = 43;
   evidence.matchingDeals = 1;
   Check(!CRT_OteGateZeroFillProven(evidence),
         "fill before expiry is not a zero-fill outcome");
   evidence.state = ORDER_STATE_EXPIRED;
   evidence.currentVolume = 0.5;
   Check(!CRT_OteGateZeroFillProven(evidence),
         "partial fill followed by expiry is not zero-fill");

   PrintFormat("CRT OTE limit lifecycle: %d failure(s)", failures);
   return(failures);
}
