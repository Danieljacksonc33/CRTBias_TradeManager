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
   int deviation = -1;
   double worst = 0.0;
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108, 100,
                          130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         deviation == 8 && worst == 110,
         "buy deviation ends exactly at 2R");
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_INSTANT, false, 122, 130,
                          100, 90, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         deviation == 8 && worst == 120,
         "sell deviation ends exactly at 2R");
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_INSTANT, true, 100.5, 100,
                          130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         deviation == 1,
         "buy band cannot touch stop");
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, false, 129.5, 130,
                          100, 90, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         deviation == 1,
         "sell band cannot touch stop");
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 110, 100,
                          130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         deviation == 0,
         "exact 2R permits zero deviation only");
   Check(CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108, 100,
                          130, 140, 0, 0.25, 0.5, 2, 3, deviation, worst) &&
         deviation == 3,
         "configured deviation is an upper bound");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_MARKET, true, 108, 100,
                           130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         !CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_EXCHANGE, false, 122, 130,
                           100, 90, 0, 0.25, 0.5, 2, 20, deviation, worst),
         "market and exchange execution rejected");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108.25, 100,
                           130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst),
         "off-tick requested price rejected");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108, 100.25,
                           130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst),
         "off-tick stop rejected");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 110.5, 100,
                           130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         !CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, false, 119.5, 130,
                           100, 90, 0, 0.25, 0.5, 2, 20, deviation, worst),
         "worse than 2R rejected");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 100, 100,
                           130, 140, 0, 0.25, 0.5, 2, 20, deviation, worst) &&
         !CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_INSTANT, false, 130, 130,
                           100, 90, 0, 0.25, 0.5, 2, 20, deviation, worst),
         "entry at stop rejected");
   Check(!CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108, 100,
                           130, 140, 0, 0.25, 0, 2, 20, deviation, worst) &&
         !CRT_OtePriceBand(SYMBOL_TRADE_EXECUTION_REQUEST, true, 108, 100,
                           130, 140, 0, 0.25, 0.5, 2, -1, deviation, worst),
         "invalid tick and deviation rejected");
   Check(CRT_OteReportedFillValid(true, 108, 110, 0.5, 1, 100, 130, 140,
                                  0, 0.25, 8),
         "partial fill at protected boundary");
   Check(!CRT_OteReportedFillValid(true, 108, 110.25, 1, 1, 100, 130, 140,
                                   0, 0.25, 8) &&
         !CRT_OteReportedFillValid(false, 122, 119.75, 1, 1, 130, 100, 90,
                                   0, 0.25, 8),
         "out-of-band buy and sell fills rejected");
   Check(!CRT_OteReportedFillValid(true, 108, 108, 0, 1, 100, 130, 140,
                                   0, 0.25, 8) &&
         !CRT_OteReportedFillValid(true, 108, 108, 2, 1, 100, 130, 140,
                                   0, 0.25, 8),
         "missing and excessive fill volume rejected");
   double limit = 0.0;
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_EXCHANGE, true, 110, 100,
                           135, 150, 0, 0.5, 2, limit) && limit == 110,
         "exchange buy at 2.5R boundary");
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_EXCHANGE, false, 120, 130,
                           95, 80, 0, 0.5, 2, limit) && limit == 120,
         "exchange sell at 2.5R boundary");
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_MARKET, true, 110, 100,
                           135, 150, 0, 0.5, 2, limit) && limit == 109.5,
         "market buy limit below ask");
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_MARKET, false, 120, 130,
                           95, 80, 0, 0.5, 2, limit) && limit == 120.5,
         "market sell limit above bid");
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_EXCHANGE, true, 110, 100,
                           134, 150, 0, 0.5, 2, limit) && limit == 109.5,
         "buy threshold rounds down");
   Check(CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_EXCHANGE, false, 120, 130,
                           96, 80, 0, 0.5, 2, limit) && limit == 120.5,
         "sell threshold rounds up");
   Check(!CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_REQUEST, true, 110, 100,
                            135, 150, 0, 0.5, 2, limit),
         "limit path rejects request execution");
   Check(!CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_MARKET, true, 100.5, 100,
                            135, 150, 0, 0.5, 2, limit) &&
         !CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_MARKET, false, 129.5, 130,
                            95, 80, 0, 0.5, 2, limit),
         "no limit can be placed beyond the stop");
   Check(!CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_MARKET, true, 110, 100,
                            135, 150, 0, 0, 2, limit) &&
         !CRT_OteLimitPrice(SYMBOL_TRADE_EXECUTION_EXCHANGE, true, 110, 100.25,
                            135, 150, 0, 0.5, 2, limit),
         "invalid tick and off-grid stop rejected");
   Check(CRT_OteLimitCapabilities(SYMBOL_ORDER_LIMIT | SYMBOL_ORDER_SL | SYMBOL_ORDER_TP,
                                  SYMBOL_EXPIRATION_SPECIFIED) &&
         !CRT_OteLimitCapabilities(SYMBOL_ORDER_LIMIT | SYMBOL_ORDER_SL,
                                   SYMBOL_EXPIRATION_SPECIFIED) &&
         !CRT_OteLimitCapabilities(SYMBOL_ORDER_LIMIT | SYMBOL_ORDER_SL | SYMBOL_ORDER_TP, 0),
         "limit, SL, TP and timed expiration required");
   Check(CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_REJECT, 0, 0) &&
         CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_INVALID_EXPIRATION, 0, 0),
         "definitive rejection without tickets");
   Check(!CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_TIMEOUT, 0, 0) &&
         !CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_PLACED, 1, 0) &&
         !CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_DONE_PARTIAL, 1, 2) &&
         !CRT_OteLimitDefinitivelyRejected(TRADE_RETCODE_REJECT, 1, 0),
         "timeout, working order, partial fill or ticket remains fenced");
   Check(CRT_OteReadyOrderAccepted(true, TRADE_RETCODE_PLACED, 1, 0) &&
         CRT_OteReadyOrderAccepted(true, TRADE_RETCODE_DONE_PARTIAL, 0, 2),
         "accepted pending and partial fills can notify");
   Check(!CRT_OteReadyOrderAccepted(false, TRADE_RETCODE_PLACED, 1, 0) &&
         !CRT_OteReadyOrderAccepted(true, TRADE_RETCODE_REJECT, 0, 0) &&
         !CRT_OteReadyOrderAccepted(true, TRADE_RETCODE_TIMEOUT, 0, 0) &&
         !CRT_OteReadyOrderAccepted(true, TRADE_RETCODE_DONE, 0, 0),
         "rejected, uncertain and unidentified orders cannot notify");
   PrintFormat("CRT OTE price band: %d failure(s)", failures);
   return(failures);
}
