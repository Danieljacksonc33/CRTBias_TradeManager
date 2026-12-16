struct TestDeal
{
   ulong order;
   ulong position;
   long magic;
   long entry;
   long type;
   datetime time;
   string symbol;
   string comment;
   double price;
   double volume;
};
struct TestOrder
{
   ulong ticket;
   long magic;
   string symbol;
   string comment;
   double sl;
};
struct TestPosition
{
   ulong ticket;
   ulong identifier;
   long magic;
   string symbol;
   string comment;
};
TestDeal g_testDeals[20];
TestOrder orders[10];
TestPosition g_testPositions[10];
int dealCount = 0, orderCount = 0, positionCount = 0, selectedPosition = -1;
int pendingCount = 0, selectedOrder = -1;
bool historyOk = true;
bool connected = true;
bool tester = false;
long testLogin = 12345;
string testServer = "TestServer";
long accountMode = ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
string sealPath = "", sealText = "";
bool sealExists = false, failSealWrite = false;
int sealError = 0;

void MockResetLastError() { sealError = 0; }
int MockGetLastError() { return(sealError); }
bool MockFileIsExist(const string path) { return(sealExists && path == sealPath); }
int MockFileOpen(const string path, const int flags)
{
   if((flags & FILE_WRITE) != 0)
   {
      if(sealExists && path != sealPath) return(INVALID_HANDLE);
      sealExists = true;
      sealPath = path;
      return(1);
   }
   return(sealExists && path == sealPath ? 1 : INVALID_HANDLE);
}
long MockFileSize(const int file) { return(StringLen(sealText)); }
uint MockFileWriteString(const int file, const string value)
{
   if(failSealWrite) { sealText = "partial"; sealError = 5001; return(0); }
   sealText = value;
   return((uint)StringLen(value));
}
string MockFileReadString(const int file)
{
   string value = sealText;
   StringTrimRight(value);
   return(value);
}
bool MockFileIsEnding(const int file) { return(true); }
void MockFileFlush(const int file) {}
void MockFileClose(const int file) {}

long MockMQLInfoInteger(const ENUM_MQL_INFO_INTEGER property) { return(tester ? 1 : 0); }
long MockTerminalInfoInteger(const ENUM_TERMINAL_INFO_INTEGER property) { return(connected ? 1 : 0); }
long MockAccountInfoInteger(const ENUM_ACCOUNT_INFO_INTEGER property)
{
   return(property == ACCOUNT_MARGIN_MODE ? accountMode : testLogin);
}
string MockAccountInfoString(const ENUM_ACCOUNT_INFO_STRING property) { return(testServer); }
int MockPositionsTotal() { return(positionCount); }
ulong MockPositionGetTicket(const int index) { return(g_testPositions[index].ticket); }
bool MockPositionSelectByTicket(const ulong ticket)
{
   for(int i = 0; i < positionCount; i++)
      if(g_testPositions[i].ticket == ticket) { selectedPosition = i; return(true); }
   return(false);
}
long MockPositionGetInteger(const ENUM_POSITION_PROPERTY_INTEGER property)
{
   if(property == POSITION_IDENTIFIER) return((long)g_testPositions[selectedPosition].identifier);
   if(property == POSITION_MAGIC) return(g_testPositions[selectedPosition].magic);
   return(0);
}
string MockPositionGetString(const ENUM_POSITION_PROPERTY_STRING property)
{
   return(property == POSITION_SYMBOL ? g_testPositions[selectedPosition].symbol : g_testPositions[selectedPosition].comment);
}
int MockOrdersTotal() { return(pendingCount); }
ulong MockOrderGetTicket(const int index) { return(orders[index].ticket); }
bool MockOrderSelect(const ulong ticket)
{
   for(int i = 0; i < pendingCount; i++)
      if(orders[i].ticket == ticket) { selectedOrder = i; return(true); }
   return(false);
}
long MockOrderGetInteger(const ENUM_ORDER_PROPERTY_INTEGER property)
{
   return(property == ORDER_MAGIC ? orders[selectedOrder].magic : 0);
}
string MockOrderGetString(const ENUM_ORDER_PROPERTY_STRING property)
{
   return(property == ORDER_SYMBOL ? orders[selectedOrder].symbol : orders[selectedOrder].comment);
}
bool MockHistorySelect(const datetime from, const datetime to) { return(historyOk); }
int MockHistoryDealsTotal() { return(dealCount); }
ulong MockHistoryDealGetTicket(const int index) { return((ulong)(index + 1)); }
long MockHistoryDealGetInteger(const ulong ticket, const ENUM_DEAL_PROPERTY_INTEGER property)
{
   const int i = (int)ticket - 1;
   if(property == DEAL_ORDER) return((long)g_testDeals[i].order);
   if(property == DEAL_POSITION_ID) return((long)g_testDeals[i].position);
   if(property == DEAL_MAGIC) return(g_testDeals[i].magic);
   if(property == DEAL_ENTRY) return(g_testDeals[i].entry);
   if(property == DEAL_TYPE) return(g_testDeals[i].type);
   if(property == DEAL_TIME) return((long)g_testDeals[i].time);
   return(0);
}
string MockHistoryDealGetString(const ulong ticket, const ENUM_DEAL_PROPERTY_STRING property)
{
   const int i = (int)ticket - 1;
   return(property == DEAL_SYMBOL ? g_testDeals[i].symbol : g_testDeals[i].comment);
}
double MockHistoryDealGetDouble(const ulong ticket, const ENUM_DEAL_PROPERTY_DOUBLE property)
{
   const int i = (int)ticket - 1;
   return(property == DEAL_PRICE ? g_testDeals[i].price : g_testDeals[i].volume);
}
int TestOrderIndex(const ulong ticket)
{
   for(int i = 0; i < orderCount; i++)
      if(orders[i].ticket == ticket) return(i);
   return(-1);
}
long MockHistoryOrderGetInteger(const ulong ticket, const ENUM_ORDER_PROPERTY_INTEGER property)
{
   const int i = TestOrderIndex(ticket);
   return(i >= 0 && property == ORDER_MAGIC ? orders[i].magic : 0);
}
string MockHistoryOrderGetString(const ulong ticket, const ENUM_ORDER_PROPERTY_STRING property)
{
   const int i = TestOrderIndex(ticket);
   if(i < 0) return("");
   return(property == ORDER_SYMBOL ? orders[i].symbol : orders[i].comment);
}
double MockHistoryOrderGetDouble(const ulong ticket, const ENUM_ORDER_PROPERTY_DOUBLE property)
{
   const int i = TestOrderIndex(ticket);
   return(i >= 0 ? orders[i].sl : 0.0);
}
datetime MockTimeCurrent() { return(D'2026.01.02 00:00'); }

#define AccountInfoInteger MockAccountInfoInteger
#define AccountInfoString MockAccountInfoString
#define MQLInfoInteger MockMQLInfoInteger
#define TerminalInfoInteger MockTerminalInfoInteger
#define PositionsTotal MockPositionsTotal
#define PositionGetTicket MockPositionGetTicket
#define PositionSelectByTicket MockPositionSelectByTicket
#define PositionGetInteger MockPositionGetInteger
#define PositionGetString MockPositionGetString
#define OrdersTotal MockOrdersTotal
#define OrderGetTicket MockOrderGetTicket
#define OrderSelect MockOrderSelect
#define OrderGetInteger MockOrderGetInteger
#define OrderGetString MockOrderGetString
#define HistorySelect MockHistorySelect
#define HistoryDealsTotal MockHistoryDealsTotal
#define HistoryDealGetTicket MockHistoryDealGetTicket
#define HistoryDealGetInteger MockHistoryDealGetInteger
#define HistoryDealGetString MockHistoryDealGetString
#define HistoryDealGetDouble MockHistoryDealGetDouble
#define HistoryOrderGetInteger MockHistoryOrderGetInteger
#define HistoryOrderGetString MockHistoryOrderGetString
#define HistoryOrderGetDouble MockHistoryOrderGetDouble
#define TimeCurrent MockTimeCurrent
#define ResetLastError MockResetLastError
#define GetLastError MockGetLastError
#define FileIsExist MockFileIsExist
#define FileOpen MockFileOpen
#define FileSize MockFileSize
#define FileWriteString MockFileWriteString
#define FileReadString MockFileReadString
#define FileIsEnding MockFileIsEnding
#define FileFlush MockFileFlush
#define FileClose MockFileClose
#include "..\Include\CRT_JournalSeal.mqh"

#define CRT_OTE_GATE_MQH
bool maintenanceAvailable = true, maintenanceHeld = false, openOnAcquire = false;
int maintenanceAttempts = 0;
bool CRT_OteGateMaintenanceAcquire(const string symbol, double &token)
{
   maintenanceAttempts++;
   if(!maintenanceAvailable) return(false);
   maintenanceHeld = true;
   token = 42;
   if(openOnAcquire)
   {
      positionCount = 1;
      g_testPositions[0].ticket = 602;
      g_testPositions[0].identifier = 502;
      g_testPositions[0].magic = 880011;
      g_testPositions[0].symbol = "EURUSD.x";
      g_testPositions[0].comment = orders[1].comment;
   }
   return(true);
}
bool CRT_OteGateMaintenanceRelease(const double token)
{
   maintenanceHeld = false;
   return(true);
}
#include "..\Include\CRT_JournalAutoSeal.mqh"

int failures = 0;
void Check(const bool condition, const string description)
{
   if(!condition) { failures++; Print("FAIL: ", description); }
}

void AddOrder(const ulong ticket, const string comment, const double sl)
{
   const int i = orderCount++;
   orders[i].ticket = ticket;
   orders[i].magic = 880011;
   orders[i].symbol = "EURUSD.x";
   orders[i].comment = comment;
   orders[i].sl = sl;
}
void AddDeal(const ulong order, const ulong position, const long magic, const long entry,
             const long type, const double price, const double volume)
{
   const int i = dealCount++;
   g_testDeals[i].order = order;
   g_testDeals[i].position = position;
   g_testDeals[i].magic = magic;
   g_testDeals[i].entry = entry;
   g_testDeals[i].type = type;
   g_testDeals[i].time = D'2026.01.01 02:00';
   g_testDeals[i].symbol = "EURUSD.x";
   g_testDeals[i].comment = "";
   g_testDeals[i].price = price;
   g_testDeals[i].volume = volume;
}
void AddPosition(const ulong ticket, const ulong identifier, const string comment)
{
   const int i = positionCount++;
   g_testPositions[i].ticket = ticket;
   g_testPositions[i].identifier = identifier;
   g_testPositions[i].magic = 880011;
   g_testPositions[i].symbol = "EURUSD.x";
   g_testPositions[i].comment = comment;
}

int OnStart()
{
   const datetime setup = D'2026.01.01 00:00';
   const string suffix = "|16388|" + IntegerToString((long)setup);
   AddOrder(101, "CRT OTE" + suffix, 90);
   AddOrder(102, "CRT OTE2" + suffix, 90);
   AddDeal(101, 501, 880011, DEAL_ENTRY_IN, DEAL_TYPE_BUY, 100, 1);
   AddDeal(102, 502, 880011, DEAL_ENTRY_IN, DEAL_TYPE_BUY, 100, 1);
   AddDeal(201, 501, 0, DEAL_ENTRY_OUT, DEAL_TYPE_SELL, 120, 1);
   AddDeal(202, 502, 0, DEAL_ENTRY_OUT, DEAL_TYPE_SELL, 130, 1);

   SCRTJournalSnapshot s, afterRestart;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(s.activated[0] && s.activated[1] && !s.running[0] && !s.running[1], "two broker legs closed");
   Check(StringFind(CRT_JournalDescribe(s, true), "OTE1:2RR + OTE2:3RR = 5RR") >= 0, "arithmetic total");
   Check(StringFind(CRT_JournalDescribe(s), "total unavailable") >= 0, "no lifecycle witness");
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, afterRestart);
   Check(CRT_JournalDescribe(s) == CRT_JournalDescribe(afterRestart), "restart reconstruction");
   g_testDeals[2].price = 90;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(StringFind(CRT_JournalDescribe(s, true), "OTE1:-1RR + OTE2:3RR = 2RR") >= 0,
         "signed combined loss and gain");
   g_testDeals[2].price = 120;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   bool sealed = true;
   Check(CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && !sealed,
         "absent seal permits gate decision");
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 false, true, 501, 502), "missing fence attestation");
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 true, false, 501, 502), "inflight request");
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 true, true, 501, 999), "wrong broker position");
   Check(CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                true, true, 501, 502), "persist seal");
   Check(CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && sealed,
         "restart reads seal");
   string record = "";
   Check(CRT_JournalSealRead("EURUSD.x", PERIOD_H4, setup, 880011, record) == 1 &&
         record == CRT_JournalSealRecord("EURUSD.x", PERIOD_H4, setup, 880011, afterRestart),
         "seal matches reconstructed broker history");
   Check(!CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880013, sealed) && sealed,
         "other EA magic fails closed on same setup");
   sealText = "partial";
   Check(!CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && sealed,
         "corrupt seal fails closed");
   sealExists = false;
   sealText = "";
   failSealWrite = true;
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 true, true, 501, 502) &&
         !CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && sealed,
         "partial write remains blocking");
   sealExists = false;
   sealText = "";
   failSealWrite = false;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(!CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, false, s) &&
         maintenanceAttempts == 0, "automatic seal requires sender attestation");
   maintenanceAvailable = false;
   Check(!CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, true, s) &&
         !sealExists, "in-flight request prevents maintenance lock");
   maintenanceAvailable = true;
   openOnAcquire = true;
   Check(!CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, true, s) &&
         !sealExists && !maintenanceHeld, "broker rechecked under lock");
   openOnAcquire = false;
   positionCount = 0;
   Check(CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, true, s) &&
         sealExists && !maintenanceHeld, "maintenance-guarded automatic seal");
   sealExists = false;
   sealText = "";

   dealCount = 3;
   AddPosition(602, 502, "broker changed this comment");
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(s.running[1] && StringFind(CRT_JournalDescribe(s), "OTE2 Running") >= 0, "position identifier and one running");
   Check(StringFind(CRT_JournalDescribe(s, true), " = ") < 0, "no running total");
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 true, true, 501, 502), "open position cannot be sealed");

   historyOk = false;
   g_testPositions[0].comment = "CRT OTE2" + suffix;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(s.running[1] && StringFind(CRT_JournalDescribe(s), "unavailable") >= 0, "offline running, no invented result");
   historyOk = true;
   connected = false;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(!s.running[1] && s.ambiguous, "disconnected cached position is not running evidence");
   connected = true;
   positionCount = 0;

   dealCount = 0;
   AddDeal(101, 501, 880011, DEAL_ENTRY_IN, DEAL_TYPE_BUY, 100, 1);
   AddDeal(101, 501, 880011, DEAL_ENTRY_IN, DEAL_TYPE_BUY, 104, 3);
   AddDeal(201, 501, 0, DEAL_ENTRY_OUT, DEAL_TYPE_SELL, 113, 1);
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(StringFind(CRT_JournalDescribe(s), "status unavailable") >= 0, "partial close without live position");
   AddDeal(202, 501, 0, DEAL_ENTRY_OUT, DEAL_TYPE_SELL, 123, 3);
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   double rr = 0;
   Check(CRT_JournalLegResult(s.leg[0], false, rr) && MathAbs(rr - 17.5 / 13.0) < 1e-8, "partial fill and exit VWAP");
   Check(StringFind(CRT_JournalDescribe(s), "OTE2 not observed") >= 0, "unfilled second leg");
   pendingCount = 1;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(s.pending && StringFind(CRT_JournalDescribe(s, true), " = ") < 0, "pending order blocks total");
   Check(!CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                 true, true, 501, 0), "pending order cannot be sealed");
   pendingCount = 0;
   orders[0].sl = 0;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(StringFind(CRT_JournalDescribe(s), "original stop") >= 0, "missing original stop");
   accountMode = ACCOUNT_MARGIN_MODE_RETAIL_NETTING;
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(StringFind(CRT_JournalDescribe(s), "identity") >= 0, "netting is ambiguous");

   string pair = "", decoded = "";
   int tf = 0, mask = 0;
   datetime when = 0;
   Check(CRT_JournalIdentity("EUR_USD_4hr_" + IntegerToString((long)setup), pair, tf, when) &&
         pair == "EUR_USD" && tf == PERIOD_H4 && when == setup, "id with symbol underscore");
   Check(CRT_JournalUnhex(CRT_JournalHex("EURUSD.x"), decoded) && decoded == "EURUSD.x", "symbol marker round trip");
   const string marker = "note [CRT-BROKER-v1:0123456789ABCDEF:3:" + CRT_JournalHex("EURUSD.x") + ":x]";
   Check(CRT_JournalMarkerAccount(marker, mask, decoded) == "0123456789ABCDEF" &&
         mask == 3 && decoded == "EURUSD.x", "account and activation marker");
   ulong pos1 = 0, order1 = 0, pos2 = 0, order2 = 0;
   Check(!CRT_JournalMarkerEvidence(marker, mask, pos1, order1, pos2, order2),
         "legacy activated marker has no restart evidence");
   Check(CRT_JournalMarkerEvidence(marker, 0, pos1, order1, pos2, order2),
         "legacy empty marker can migrate");
   const string marker2 = "note [CRT-BROKER-v2:0123456789ABCDEF:3:" +
                         CRT_JournalHex("EURUSD.x") + ":1:501:101:502:102:running]";
   Check(CRT_JournalMarkerAccount(marker2, mask, decoded) == "0123456789ABCDEF" &&
         CRT_JournalMarkerEvidence(marker2, mask, pos1, order1, pos2, order2) &&
         pos1 == 501 && order1 == 101 && pos2 == 502 && order2 == 102,
         "durable broker identifiers round trip");
   const string incomplete = "note [CRT-BROKER-v2:0123456789ABCDEF:3:" +
                            CRT_JournalHex("EURUSD.x") + ":1:0:101:502:102:running]";
   Check(!CRT_JournalMarkerEvidence(incomplete, 3, pos1, order1, pos2, order2),
         "missing activated position evidence fails closed");
   Check(CRT_JournalCommentOtherSetup("CRT OTE2|16388|" + IntegerToString((long)setup + 1),
                                      PERIOD_H4, setup), "distinct setup identified");
   Check(!CRT_JournalCommentOtherSetup("CRT OTE2|16388|broken", PERIOD_H4, setup),
         "truncated setup stays ambiguous");
   testLogin = 0;
   testServer = "";
   tester = false;
   Check(CRT_JournalAccountKey() == "" &&
         !CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && sealed,
         "missing live account identity fails closed");
   tester = true;
   accountMode = ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   orders[0].sl = 90;
   Check(CRT_JournalAccountKey() != "" &&
         CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && !sealed,
         "tester account fallback permits absent seal");
   Check(CRT_JournalSealSetupUnderExclusiveGate("EURUSD.x", PERIOD_H4, setup, 880011,
                                                true, true, 501, 0) &&
         CRT_JournalSealReadState("EURUSD.x", PERIOD_H4, setup, 880011, sealed) && sealed,
         "tester fallback persists and reads seal");
   sealExists = false;
   sealText = "";
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(!CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, true, s),
         "OTE1 alone cannot end possible OTE2 activation");
   dealCount = 0;
   AddDeal(102, 502, 880011, DEAL_ENTRY_IN, DEAL_TYPE_BUY, 100, 1);
   AddDeal(202, 502, 0, DEAL_ENTRY_OUT, DEAL_TYPE_SELL, 130, 1);
   CRT_JournalInspect("EURUSD.x", PERIOD_H4, setup, 880011, s);
   Check(CRT_JournalTryAutoSeal("EURUSD.x", PERIOD_H4, setup, 880011, true, s) &&
         StringFind(CRT_JournalDescribe(s, true), "OTE2:3RR = 3RR") >= 0,
         "closed OTE2 permits one-leg final");
   PrintFormat("CRT journal broker: %d failure(s)", failures);
   return(failures);
}
