#include "..\Include\CRT_OteGate.mqh"

struct TestOrder
{
   ulong ticket;
   long magic;
   long type;
   string symbol;
   string comment;
};
struct TestPosition
{
   ulong ticket;
   long magic;
   long type;
   string symbol;
   string comment;
};
TestOrder orders[4];
TestPosition positions[4];
int mockOrderCount = 0, positionCount = 0, selectedOrder = -1, selectedPosition = -1;
int selects = 0, cancelRequests = 0, failures = 0;
ulong clockMs = 100;
bool vanishOnReselect = false, positionReadFails = false;
bool removeOnSend = false;
uint cancelResult = TRADE_RETCODE_DONE;

int MockOrdersTotal() { return(mockOrderCount); }
ulong MockOrderGetTicket(const int index) { return(orders[index].ticket); }
bool MockOrderSelect(const ulong ticket)
{
   selects++;
   if(vanishOnReselect && selects == 2)
   {
      mockOrderCount = 0;
      return(false);
   }
   for(int i = 0; i < mockOrderCount; i++)
      if(orders[i].ticket == ticket) { selectedOrder = i; return(true); }
   return(false);
}
bool MockOrderGetInteger(const ENUM_ORDER_PROPERTY_INTEGER prop, long &value)
{
   value = (prop == ORDER_MAGIC ? orders[selectedOrder].magic : orders[selectedOrder].type);
   return(true);
}
bool MockOrderGetString(const ENUM_ORDER_PROPERTY_STRING prop, string &value)
{
   value = (prop == ORDER_SYMBOL ? orders[selectedOrder].symbol : orders[selectedOrder].comment);
   return(true);
}
int MockPositionsTotal() { return(positionCount); }
ulong MockPositionGetTicket(const int index) { return(positions[index].ticket); }
bool MockPositionSelectByTicket(const ulong ticket)
{
   if(positionReadFails) return(false);
   for(int i = 0; i < positionCount; i++)
      if(positions[i].ticket == ticket) { selectedPosition = i; return(true); }
   return(false);
}
bool MockPositionGetInteger(const ENUM_POSITION_PROPERTY_INTEGER prop, long &value)
{
   value = (prop == POSITION_MAGIC ? positions[selectedPosition].magic : positions[selectedPosition].type);
   return(true);
}
bool MockPositionGetString(const ENUM_POSITION_PROPERTY_STRING prop, string &value)
{
   value = (prop == POSITION_SYMBOL ? positions[selectedPosition].symbol : positions[selectedPosition].comment);
   return(true);
}
ulong MockGetTickCount64() { return(clockMs); }
bool MockOrderSend(const MqlTradeRequest &request, MqlTradeResult &result)
{
   if(request.action != TRADE_ACTION_REMOVE || request.order != orders[selectedOrder].ticket)
      failures++;
   cancelRequests++;
   result.retcode = cancelResult;
   if(removeOnSend)
      mockOrderCount = 0;
   return(cancelResult == TRADE_RETCODE_DONE);
}

#define OrdersTotal MockOrdersTotal
#define OrderGetTicket MockOrderGetTicket
#define OrderSelect MockOrderSelect
#define OrderGetInteger MockOrderGetInteger
#define OrderGetString MockOrderGetString
#define PositionsTotal MockPositionsTotal
#define PositionGetTicket MockPositionGetTicket
#define PositionSelectByTicket MockPositionSelectByTicket
#define PositionGetInteger MockPositionGetInteger
#define PositionGetString MockPositionGetString
#define GetTickCount64 MockGetTickCount64
#define OrderSend MockOrderSend
#include "..\Include\CRT_OtePendingGuard.mqh"
#undef OrdersTotal
#undef OrderGetTicket
#undef OrderSelect
#undef OrderGetInteger
#undef OrderGetString
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionSelectByTicket
#undef PositionGetInteger
#undef PositionGetString
#undef GetTickCount64
#undef OrderSend

void Check(const bool condition, const string description)
{
   if(!condition) { failures++; Print("FAIL: ", description); }
}

int OnStart()
{
   const long magic = 880011;
   const datetime setup = D'2024.01.01 00:00';
   const string ote1 = CRT_OteGateComment("CRT OTE", PERIOD_H1, setup);
   const string ote2 = CRT_OteGateComment("CRT OTE2", PERIOD_H1, setup);
   mockOrderCount = 1;
   orders[0].ticket = 100;
   orders[0].magic = magic;
   orders[0].type = ORDER_TYPE_BUY_LIMIT;
   orders[0].symbol = "EURUSD";
   orders[0].comment = ote1;
   positionCount = 1;
   positions[0].ticket = 200;
   positions[0].magic = magic;
   positions[0].type = POSITION_TYPE_BUY;
   positions[0].symbol = "EURUSD";
   positions[0].comment = ote2;
   CCRT_OtePendingGuard guard;
   Check(guard.HasOte2("EURUSD", magic, true, PERIOD_H1, setup), "matching parent eligible");
   guard.Scan(magic, true);
   Check(cancelRequests == 0, "matching parent leaves pending active");

   positions[0].comment = CRT_OteGateComment("CRT OTE2", PERIOD_H1, setup + 60);
   Check(!guard.HasOte2("EURUSD", magic, true, PERIOD_H1, setup), "unrelated setup not eligible");
   Check(!guard.HasOte2("EURUSD", magic, true, PERIOD_H4, setup), "other timeframe not eligible");
   Check(!guard.HasOte2("GBPUSD", magic, true, PERIOD_H1, setup), "other symbol not eligible");
   Check(!guard.HasOte2("EURUSD", 880013, true, PERIOD_H1, setup), "other magic not eligible");
   guard.Scan(magic, true);
   Check(cancelRequests == 1, "parent closed triggers cancel despite unrelated position");
   guard.Scan(magic, true);
   Check(cancelRequests == 1, "repeated transaction throttles unresolved cancel");
   cancelResult = TRADE_RETCODE_TIMEOUT;
   clockMs += 1000;
   guard.Scan(magic);
   Check(cancelRequests == 2, "uncertain cancellation retried while pending");
   CCRT_OtePendingGuard restarted;
   restarted.Scan(magic, true);
   Check(cancelRequests == 3, "restart scans pending without in-memory slot");

   orders[0].ticket = 101;
   positions[0].comment = ote2;
   positions[0].type = POSITION_TYPE_SELL;
   Check(guard.HasOte2("EURUSD", magic, false, PERIOD_H1, setup), "sell parent is eligible for sell only");
   restarted.Scan(magic, true);
   Check(cancelRequests == 4, "opposite side is not the parent");
   orders[0].ticket = 102;
   positions[0].type = POSITION_TYPE_BUY;
   positionReadFails = true;
   restarted.Scan(magic, true);
   Check(cancelRequests == 5, "uncertain position scan cancels conservatively");
   positionReadFails = false;

   orders[0].ticket = 103;
   orders[0].comment = ote2;
   restarted.Scan(magic, true);
   Check(cancelRequests == 5, "identified OTE2 limit is not canceled");
   orders[0].comment = "broker rewritten";
   restarted.Scan(magic, true);
   Check(cancelRequests == 6, "unidentified same-magic limit canceled conservatively");

   orders[0].ticket = 104;
   orders[0].comment = ote1;
   positionCount = 0;
   selects = 0;
   vanishOnReselect = true;
   restarted.Scan(magic, true);
   Check(cancelRequests == 6, "fill or expiry before reselect sends no cancel");
   vanishOnReselect = false;
   removeOnSend = true;
   for(int race = 0; race < 3; race++)
   {
      orders[0].ticket = 110 + race;
      mockOrderCount = 1;
      cancelResult = (race == 0 ? TRADE_RETCODE_DONE :
                      (race == 1 ? TRADE_RETCODE_TIMEOUT : TRADE_RETCODE_ORDER_CHANGED));
      restarted.Scan(magic, true);
      restarted.Scan(magic, true);
      Check(cancelRequests == 7 + race && mockOrderCount == 0,
            "cancel, expiry or fill racing request leaves no repeated removal");
   }
   removeOnSend = false;
   CRT_OteGateZeroFillEvidence evidence;
   ZeroMemory(evidence);
   evidence.historyComplete = true;
   evidence.orderPresent = true;
   evidence.identityMatches = true;
   evidence.type = ORDER_TYPE_BUY_LIMIT;
   evidence.initialVolume = 1.0;
   evidence.currentVolume = 1.0;
   evidence.state = ORDER_STATE_PLACED;
   Check(!CRT_OteGateZeroFillProven(evidence), "active or uncertain cancel stays fenced");
   evidence.state = ORDER_STATE_CANCELED;
   Check(CRT_OteGateZeroFillProven(evidence), "confirmed zero-fill cancellation may settle");
   evidence.state = ORDER_STATE_EXPIRED;
   Check(CRT_OteGateZeroFillProven(evidence), "confirmed zero-fill expiry may settle");
   evidence.state = ORDER_STATE_FILLED;
   evidence.currentVolume = 0.0;
   evidence.positionId = 200;
   evidence.reportedDeal = 300;
   evidence.matchingDeals = 1;
   Check(!CRT_OteGateZeroFillProven(evidence), "fill race is not zero-fill cancellation");
   evidence.state = ORDER_STATE_CANCELED;
   evidence.currentVolume = 0.5;
   Check(!CRT_OteGateZeroFillProven(evidence), "partial fill and cancellation remains nonzero");

   Check(CRT_OteLimitHistoryBlocks(magic, "EURUSD", ORDER_TYPE_BUY_LIMIT, "rewritten",
                                    magic, "EURUSD", PERIOD_H1, setup, "CRT OTE"),
         "rewritten history blocks repeat");
   Check(CRT_OteLimitHistoryBlocks(magic, "EURUSD", ORDER_TYPE_BUY_LIMIT, ote1,
                                    magic, "EURUSD", PERIOD_H1, setup, "CRT OTE"),
         "same setup and leg blocks repeat");
   Check(!CRT_OteLimitHistoryBlocks(magic, "EURUSD", ORDER_TYPE_BUY_LIMIT, ote2,
                                     magic, "EURUSD", PERIOD_H1, setup, "CRT OTE"),
         "identified other leg does not block");
   Check(!CRT_OteLimitHistoryBlocks(magic, "EURUSD", ORDER_TYPE_BUY_LIMIT,
                                     CRT_OteGateComment("CRT OTE", PERIOD_H1, setup + 60),
                                     magic, "EURUSD", PERIOD_H1, setup, "CRT OTE"),
         "identified unrelated setup does not block");
   Check(!CRT_OteLimitHistoryBlocks(magic, "GBPUSD", ORDER_TYPE_BUY_LIMIT, "rewritten",
                                     magic, "EURUSD", PERIOD_H1, setup, "CRT OTE"),
         "unrelated symbol does not block");
   PrintFormat("CRT OTE pending guard: %d failure(s)", failures);
   return(failures);
}
