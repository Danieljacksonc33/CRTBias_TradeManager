#define CRT_OTE_GATE_TEST_ACCOUNT
#include "..\Include\CRT_OteGate.mqh"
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

void TestHistoryIdentity(const datetime setup)
{
   const string ote1 = CRT_OteGateComment("CRT OTE", PERIOD_H4, setup);
   const string ote2 = CRT_OteGateComment("CRT OTE2", PERIOD_H4, setup);
   Check(CRT_OteGateHistoryEntry(DEAL_ENTRY_IN), "partial entry deals are considered");
   Check(!CRT_OteGateHistoryEntry(DEAL_ENTRY_OUT), "closing deals are ignored");
   Check(CRT_OteGateHistoryDecision(ote2, false, "", PERIOD_H4, setup, "CRT OTE2") == 1,
         "closed OTE2 remains found after slot reconstruction");
   Check(CRT_OteGateHistoryDecision(ote1, true, ote1, PERIOD_H4, setup, "CRT OTE2") == 0,
         "historical OTE1 does not block OTE2");
   Check(CRT_OteGateHistoryDecision(ote2, true, ote2, PERIOD_H4, setup, "CRT OTE") == 0,
         "historical OTE2 does not block OTE1");
   Check(CRT_OteGateHistoryDecision("rewritten", true, ote2, PERIOD_H4, setup, "CRT OTE2") == 1,
         "original order identifies broker-rewritten deal comment");
   Check(CRT_OteGateHistoryDecision(ote2 + " [broker]", true, "rewritten",
                                    PERIOD_H4, setup, "CRT OTE2") == 1,
         "deal identifies broker-rewritten order comment");
   Check(CRT_OteGateHistoryDecision("rewritten", true, ote1, PERIOD_H4, setup, "CRT OTE2") == 0,
         "rewritten deal for other identifiable leg remains allowed");
   Check(CRT_OteGateHistoryDecision("rewritten", true, "rewritten",
                                    PERIOD_H4, setup, "CRT OTE2") == -1,
         "both rewritten comments fail closed");
   Check(CRT_OteGateHistoryDecision("CRT OTE2", false, "",
                                    PERIOD_H4, setup, "CRT OTE2") == -1,
         "legacy identity without order history fails closed");
   Check(CRT_OteGateHistoryDecision(ote1, true, ote2, PERIOD_H4, setup, "CRT OTE2") == -1,
         "conflicting broker evidence fails closed");
   Check(CRT_OteGateHistoryDecision(ote2, true, ote2, PERIOD_H1, setup, "CRT OTE2") == 0,
         "different setup timeframe is not a matching leg");
}

void RemoveIfPresent(const string path)
{
   if(FileIsExist(path))
      Check(FileDelete(path), "remove contender test artifact");
}

void CleanRequest(const double token)
{
   const string request = CRT_OteGateRequestPath(token);
   RemoveIfPresent(request + ".yes");
   RemoveIfPresent(request + ".no");
   RemoveIfPresent(request + ".tickets");
   RemoveIfPresent(request);
}

void TestZeroFill(const datetime setup)
{
   const string comment = CRT_OteGateComment("CRT OTE2", PERIOD_H4, setup);
   Check(CRT_OteGateZeroFillIdentityMatches("EURUSD.a", PERIOD_H4, setup, "EURUSD.a",
                                            comment, 880011, setup + 1, setup + 2, setup + 3),
         "matching broker order identity");
   Check(!CRT_OteGateZeroFillIdentityMatches("EURUSD.a", PERIOD_H4, setup, "EURUSD.b",
                                             comment, 880011, setup + 1, setup + 2, setup + 3),
         "different broker symbol fails closed");
   Check(!CRT_OteGateZeroFillIdentityMatches("EURUSD.a", PERIOD_H4, setup, "EURUSD.a",
                                             "rewritten", 880011, setup + 1, setup + 2, setup + 3),
         "rewritten broker identity fails closed");
   Check(!CRT_OteGateZeroFillIdentityMatches("EURUSD.a", PERIOD_H4, setup, "EURUSD.a",
                                             comment, 0, setup + 1, setup + 2, setup + 3),
         "manual order identity fails closed");
   Check(!CRT_OteGateZeroFillIdentityMatches("EURUSD.a", PERIOD_H4, setup, "EURUSD.a",
                                             comment, 880011, setup - 1, setup + 2, setup + 3),
         "order predating setup fails closed");
   CRT_OteGateZeroFillEvidence evidence;
   ZeroMemory(evidence);
   evidence.historyComplete = true;
   evidence.orderPresent = true;
   evidence.identityMatches = true;
   evidence.state = ORDER_STATE_CANCELED;
   evidence.type = ORDER_TYPE_BUY_LIMIT;
   evidence.initialVolume = 1.0;
   evidence.currentVolume = 1.0;
   Check(CRT_OteGateZeroFillProven(evidence), "canceled zero-fill evidence");
   evidence.state = ORDER_STATE_EXPIRED;
   Check(CRT_OteGateZeroFillProven(evidence), "expired zero-fill evidence");
   evidence.state = ORDER_STATE_REJECTED;
   Check(CRT_OteGateZeroFillProven(evidence), "rejected zero-fill evidence");
   evidence.state = ORDER_STATE_CANCELED;
   evidence.historyComplete = false;
   Check(!CRT_OteGateZeroFillProven(evidence), "unavailable history fails closed");
   evidence.historyComplete = true;
   evidence.orderPresent = false;
   Check(!CRT_OteGateZeroFillProven(evidence), "missing order fails closed");
   evidence.orderPresent = true;
   evidence.identityMatches = false;
   Check(!CRT_OteGateZeroFillProven(evidence), "wrong order identity fails closed");
   evidence.identityMatches = true;
   evidence.matchingDeals = 1;
   Check(!CRT_OteGateZeroFillProven(evidence), "partial deal fails closed");
   evidence.matchingDeals = 0;
   evidence.currentVolume = 0.5;
   Check(!CRT_OteGateZeroFillProven(evidence), "reduced volume fails closed");
   evidence.currentVolume = 1.0;
   evidence.positionId = 123;
   Check(!CRT_OteGateZeroFillProven(evidence), "position id fails closed");
   evidence.positionId = 0;
   evidence.reportedDeal = 123;
   Check(!CRT_OteGateZeroFillProven(evidence), "reported deal fails closed");
   evidence.reportedDeal = 0;
   evidence.state = ORDER_STATE_PLACED;
   Check(!CRT_OteGateZeroFillProven(evidence), "live order fails closed");
   evidence.state = ORDER_STATE_CANCELED;
   evidence.type = ORDER_TYPE_BUY;
   Check(!CRT_OteGateZeroFillProven(evidence), "market order fails closed");
   evidence.type = ORDER_TYPE_SELL_LIMIT;
   Check(CRT_OteGateZeroFillProven(evidence), "sell limit zero-fill evidence");

   const string suffix = ".zerofill" + IntegerToString((long)GetTickCount64());
   const string symbol = "EURUSD" + suffix;
   const string candidate = "GBPUSD" + suffix;
   double owner = 0.0, contender = 0.0;
   Check(CRT_OteGateAcquire(symbol, PERIOD_H4, setup, owner), "zero-fill owner acquired");
   CRT_OteGateFinish(owner, true, 987654321012346, 0);
   Check(!CRT_OteGatePoll(symbol), "unresolved pending order stays fenced");
   Check(!CRT_OteGateAcquire(candidate, PERIOD_H1, setup, contender),
         "zero-fill candidate recorded");
   evidence.historyComplete = false;
   Check(!CRT_OteGateSettleZeroFill(owner, evidence), "missing history retains owner");
   Check(!CRT_OteGateResolveContenders(candidate, PERIOD_H1, setup),
         "missing history retains contender");
   evidence.historyComplete = true;
   evidence.matchingDeals = 1;
   Check(!CRT_OteGateSettleZeroFill(owner, evidence), "partial fill retains owner");
   evidence.matchingDeals = 0;
   evidence.state = ORDER_STATE_EXPIRED;
   Check(CRT_OteGateSettleZeroFill(owner, evidence), "zero fill settled");
   Check(CRT_OteGatePoll(symbol), "settled group can be polled idle");
   Check(CRT_OteGateAcquire(candidate, PERIOD_H1, setup, contender),
         "zero-fill contender not discarded");
   bool discarded = true;
   Check(CRT_OteGateIsDiscarded(candidate, PERIOD_H1, setup, discarded) && !discarded,
         "zero-fill contender has no loser marker");
   CRT_OteGateRelease(contender);
   CleanRequest(owner);
   CleanRequest(contender);
   RemoveIfPresent(CRT_OteGateDiscardPath(symbol, PERIOD_H4, setup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup) + ".id");

   Check(CRT_OteGateAcquire(symbol, PERIOD_H4, setup + 1, owner),
         "conflicting outcome owner acquired");
   Check(!CRT_OteGateAcquire(candidate, PERIOD_H1, setup + 1, contender),
         "filled pending order has contender");
   Check(CRT_OteGateRecordOutcome(owner, true), "persist known fill");
   Check(!CRT_OteGateSettleZeroFill(owner, evidence), "known fill cannot become zero-fill");
   Check(!FileIsExist(CRT_OteGateRequestPath(owner) + ".no"),
         "no contradictory zero-fill outcome written");
   CRT_OteGateUnlock(owner);
   Check(!CRT_OteGateAcquire(candidate, PERIOD_H1, setup + 1, contender),
         "filled-before-expiry contender stays discarded");
   CleanRequest(owner);
   RemoveIfPresent(CRT_OteGateDiscardPath(symbol, PERIOD_H4, setup + 1) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup + 1));
   RemoveIfPresent(CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup + 1) + ".id");

   Check(CRT_OteGateAcquire(symbol, PERIOD_H4, setup + 2, owner),
         "rejected ticket owner acquired");
   CRT_OteGateFinishResult(owner, TRADE_RETCODE_REJECT, 987654321012347, 0);
   Check(!FileIsExist(CRT_OteGateRequestPath(owner) + ".no") &&
         !CRT_OteGatePoll(symbol), "rejection with order ticket requires history");
   evidence.state = ORDER_STATE_REJECTED;
   Check(CRT_OteGateSettleZeroFill(owner, evidence), "rejected zero-fill ticket settled");
   CleanRequest(owner);
   RemoveIfPresent(CRT_OteGateDiscardPath(symbol, PERIOD_H4, setup + 2) + ".id");
}

void TestNonBlockingPoll(const datetime setup)
{
   const string symbol = "USDJPY.poll" + IntegerToString((long)GetTickCount64());
   const string name = CRT_OteGateMutexName(CRT_OteGateGroup(symbol));
   Check(CRT_OteGateInit(name), "initialize nonblocking poll fixture");
   Check(GlobalVariableSetOnCondition(name + ".I", 1.0, 0.0),
         "hold initializer lock");
   Check(!CRT_OteGatePoll(symbol), "poll skips busy initializer");
   double failure = -1.0;
   Check(GlobalVariableGet(name + ".F", failure) && failure == 0.0,
         "busy initializer does not latch failure");
   Check(GlobalVariableSetOnCondition(name + ".I", 0.0, 1.0),
         "release initializer lock");
   Check(CRT_OteGateCoordinatorEnter(name), "hold poll coordinator");
   Check(!CRT_OteGatePoll(symbol), "poll skips busy coordinator");
   Check(GlobalVariableGet(name + ".F", failure) && failure == 0.0,
         "busy coordinator does not latch failure");
   CRT_OteGateCoordinatorLeave(name);

   double owner = 0.0;
   Check(CRT_OteGateAcquire(symbol, PERIOD_H4, setup, owner),
         "nonblocking outcome owner acquired");
   Check(CRT_OteGateCoordinatorEnter(name), "hold outcome coordinator");
   Check(!CRT_OteGateRecordOutcome(owner, false, false),
         "nonblocking outcome skips busy coordinator");
   CRT_OteGateUnlock(owner, false);
   double current = 0.0;
   Check(GlobalVariableGet(name, current) && current == owner &&
         !FileIsExist(CRT_OteGateRequestPath(owner) + ".no"),
         "busy nonblocking recovery leaves owner and outcome unchanged");
   CRT_OteGateCoordinatorLeave(name);
   CRT_OteGateRelease(owner);
   CleanRequest(owner);
   RemoveIfPresent(CRT_OteGateDiscardPath(symbol, PERIOD_H4, setup) + ".id");
}

void TestMaintenance(const datetime setup)
{
   const string suffix = ".maintenance" + IntegerToString((long)GetTickCount64());
   const string symbol = "EURUSD" + suffix;
   const string candidate = "GBPUSD" + suffix;
   const string unrelated = "XAUUSD" + suffix;
   const string candidatePath = CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup);
   double owner = 0.0, other = 0.0;
   Check(CRT_OteGateMaintenanceAcquire(symbol, owner), "idle maintenance acquisition");
   Check(owner > 0.0, "maintenance returns owner token");
   const double maintenanceToken = owner;
   Check(!CRT_OteGatePoll(symbol), "poll leaves maintenance owner untouched");
   Check(!CRT_OteGateMaintenanceAcquire(candidate, other),
         "second maintenance cannot enter same group");
   Check(!CRT_OteGateAcquire(candidate, PERIOD_H1, setup, other),
         "sender cannot enter maintenance group");
   Check(!FileIsExist(candidatePath + ".waiting") && !FileIsExist(candidatePath),
         "maintenance contention creates no contender or loser");
   Check(CRT_OteGateAcquire(unrelated, PERIOD_H1, setup, other),
         "other group can send during maintenance");
   CRT_OteGateRelease(other);
   CleanRequest(other);
   Check(CRT_OteGateMaintenanceRelease(owner), "maintenance releases ownership");
   bool maintenance = false;
   Check(CRT_OteGateMaintenanceOwner(owner, maintenance) && maintenance,
         "maintenance identity survives release for delayed observers");
   Check(!FileIsExist(CRT_OteGateRequestPath(owner) + ".yes") &&
         !FileIsExist(CRT_OteGateRequestPath(owner) + ".no"),
         "maintenance release records no order outcome");
   Check(!CRT_OteGateMaintenanceRelease(owner), "stale maintenance release refused");
   Check(CRT_OteGateAcquire(candidate, PERIOD_H1, setup, other),
         "sender remains eligible after maintenance");
   Check(!CRT_OteGateMaintenanceRelease(other), "cannot release sender as maintenance");
   Check(!CRT_OteGateMaintenanceAcquire(symbol, owner),
         "maintenance refuses in-flight sender");
   CRT_OteGateFinishResult(other, TRADE_RETCODE_TIMEOUT, 0, 0);
   Check(!CRT_OteGateMaintenanceAcquire(symbol, owner),
         "maintenance refuses uncertain request");
   Check(CRT_OteGateTouch(CRT_OteGateRequestPath(other) + ".no"),
         "reconcile simulated sender");
   CRT_OteGateUnlock(other);
   CleanRequest(other);
   RemoveIfPresent(candidatePath + ".id");
   // No observer remains in this single-threaded fixture.
   RemoveIfPresent(CRT_OteGateRequestPath(maintenanceToken) + ".maintenance");
}

void TestGateLifecycle(const datetime setup)
{
   const string suffix = ".unit" + IntegerToString((long)GetTickCount64());
   const string winner = "EURUSD" + suffix;
   const string loser = "GBPUSD" + suffix;
   const string unrelated = "USDJPY" + suffix;
   double first = 0.0, second = 0.0;
   Check(CRT_OteGateAcquire(winner, PERIOD_H4, setup, first), "acquire winning request");
   Check(!CRT_OteGateAcquire(loser, PERIOD_H1, setup, second), "record in-flight contender");
   CRT_OteGateFinishResult(first, TRADE_RETCODE_DONE, 0, 0);
   // No order was sent in this fixture; simulate its already-closed position.
   CRT_OteGateUnlock(first);
   Check(!CRT_OteGateAcquire(loser, PERIOD_H1, setup, second),
         "accepted and already closed winner still blocks contender");
   bool discarded = false;
   Check(CRT_OteGateIsDiscarded(loser, PERIOD_H1, setup, discarded) && discarded,
         "accepted in-flight loser persisted");
   CleanRequest(first);
   RemoveIfPresent(CRT_OteGateDiscardPath(loser, PERIOD_H1, setup));
   RemoveIfPresent(CRT_OteGateDiscardPath(loser, PERIOD_H1, setup) + ".id");

   const datetime failedSetup = setup + 1;
   Check(CRT_OteGateAcquire(winner, PERIOD_H4, failedSetup, first), "acquire rejected request");
   Check(!CRT_OteGateAcquire(loser, PERIOD_H1, failedSetup, second), "contend with rejected request");
   CRT_OteGateFinishResult(first, TRADE_RETCODE_REJECT, 0, 0);
   Check(CRT_OteGateAcquire(loser, PERIOD_H1, failedSetup, second),
         "rejected request leaves contender eligible");
   CRT_OteGateRelease(second);
   CleanRequest(first);
   CleanRequest(second);
   RemoveIfPresent(CRT_OteGateDiscardPath(loser, PERIOD_H1, failedSetup) + ".id");

   const datetime sameSetup = setup + 2;
   Check(CRT_OteGateAcquire(winner, PERIOD_H4, sameSetup, first), "acquire first leg");
   Check(!CRT_OteGateAcquire(winner, PERIOD_H4, sameSetup, second), "queue same setup other leg");
   CRT_OteGateFinishResult(first, TRADE_RETCODE_DONE, 0, 0);
   CRT_OteGateUnlock(first);
   Check(CRT_OteGateAcquire(winner, PERIOD_H4, sameSetup, second), "same setup remains eligible");
   CRT_OteGateRelease(second);
   CleanRequest(first);
   CleanRequest(second);
   RemoveIfPresent(CRT_OteGateDiscardPath(winner, PERIOD_H4, sameSetup) + ".id");

   const datetime unknownSetup = setup + 3;
   Check(CRT_OteGateAcquire(winner, PERIOD_H4, unknownSetup, first), "acquire uncertain request");
   Check(CRT_OteGateAcquire(unrelated, PERIOD_H1, unknownSetup, second),
         "unrelated group is not globally blocked");
   CRT_OteGateRelease(second);
   CleanRequest(second);
   CRT_OteGateFinishResult(first, TRADE_RETCODE_TIMEOUT, 0, 0);
   Check(!CRT_OteGateAcquire(loser, PERIOD_H1, unknownSetup, second),
         "unknown request cannot release correlated contender");
   // Fixture has never submitted an order: explicitly reconcile it as rejected.
   Check(CRT_OteGateTouch(CRT_OteGateRequestPath(first) + ".no"), "fixture reconciliation");
   CRT_OteGateUnlock(first);
   Check(CRT_OteGateAcquire(loser, PERIOD_H1, unknownSetup, second),
         "reconciled rejected request releases contender");
   CRT_OteGateRelease(second);
   CleanRequest(first);
   CleanRequest(second);
   RemoveIfPresent(CRT_OteGateDiscardPath(winner, PERIOD_H4, setup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(winner, PERIOD_H4, failedSetup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(winner, PERIOD_H4, unknownSetup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(loser, PERIOD_H1, unknownSetup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath(unrelated, PERIOD_H1, unknownSetup) + ".id");
}

void TestContenders(const datetime setup)
{
   const string unique = IntegerToString((long)GetTickCount64());
   const string winnerSymbol = "EURUSD.test" + unique;
   const string candidate = "GBPUSD.test" + unique;
   const string unrelated = "USDJPY.test" + unique;
   const string same = "EURUSD.same" + unique;
   const double id = (double)(GetTickCount64() % 1000000000 + 100000000);
   const string request = CRT_OteGateRequestPath(id);
   const string candidatePath = CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup);
   const string unrelatedPath = CRT_OteGateDiscardPath(unrelated, PERIOD_H1, setup);
   const string samePath = CRT_OteGateDiscardPath(same, PERIOD_H4, setup);
   Check(CRT_OteGateWriteRequest(id, winnerSymbol, PERIOD_H4, setup), "write request");
   Check(CRT_OteGateRememberContender(candidate, PERIOD_H1, setup, id), "remember contender");
   Check(!CRT_OteGateResolveContenders(candidate, PERIOD_H1, setup),
         "unknown winner fails closed");
   Check(CRT_OteGateRememberContender(unrelated, PERIOD_H1, setup, id), "remember unrelated");
   Check(CRT_OteGateResolveContenders(unrelated, PERIOD_H1, setup),
         "unrelated request is not discarded");
   Check(CRT_OteGateRememberContender(same, PERIOD_H4, setup, id), "remember same setup");
   Check(CRT_OteGateResolveContenders(same, PERIOD_H4, setup),
         "other leg of same setup is not discarded");
   Check(CRT_OteGateTouch(request + ".yes"), "persist accepted outcome");
   Check(!CRT_OteGateResolveContenders(candidate, PERIOD_H1, setup),
         "accepted winner blocks after it closes");
   bool discarded = false;
   Check(CRT_OteGateIsDiscarded(candidate, PERIOD_H1, setup, discarded) && discarded,
         "loser survives fresh persisted read");
   RemoveIfPresent(candidatePath);
   RemoveIfPresent(candidatePath + ".waiting");
   RemoveIfPresent(unrelatedPath + ".waiting");
   RemoveIfPresent(samePath + ".waiting");
   RemoveIfPresent(request + ".yes");
   RemoveIfPresent(request);

   const double failed = id + 1;
   const string failedRequest = CRT_OteGateRequestPath(failed);
   Check(CRT_OteGateWriteRequest(failed, winnerSymbol, PERIOD_H4, setup), "write failed request");
   Check(CRT_OteGateRememberContender(candidate, PERIOD_H1, setup, failed), "remember failed contender");
   Check(CRT_OteGateTouch(failedRequest + ".no"), "persist rejected outcome");
   Check(CRT_OteGateResolveContenders(candidate, PERIOD_H1, setup),
         "rejected winner does not discard contender");
   Check(CRT_OteGateIsDiscarded(candidate, PERIOD_H1, setup, discarded) && !discarded,
         "rejected contender remains eligible");
   RemoveIfPresent(candidatePath + ".waiting");
   RemoveIfPresent(candidatePath + ".id");
   RemoveIfPresent(unrelatedPath + ".id");
   RemoveIfPresent(samePath + ".id");
   RemoveIfPresent(failedRequest + ".no");
   RemoveIfPresent(failedRequest);
}

void TestRestart(const datetime setup)
{
   const string control = "CRT_OTE_TestRestart_v3.txt";
   if(!FileIsExist(control))
   {
      const double id = (double)(GetTickCount64() % 1000000000 + 300000000);
      const string candidate = "GBPUSD.restart" + DoubleToString(id, 0);
      Check(CRT_OteGateWriteRequest(id, "EURUSD.restart", PERIOD_H4, setup),
            "restart request persisted");
      Check(CRT_OteGateRememberContender(candidate, PERIOD_H1, setup, id),
            "restart contender persisted");
      Check(CRT_OteGateTouch(CRT_OteGateRequestPath(id) + ".yes"),
            "restart accepted outcome persisted");
      double owner = 0.0;
      Check(CRT_OteGateAcquire("EURUSD.restart", PERIOD_H4, setup + 100, owner),
            "restart in-flight owner acquired");
      if(owner != 0.0)
         CRT_OteGateFinishResult(owner, TRADE_RETCODE_TIMEOUT, 0, 0);
      double maintenance = 0.0;
      Check(CRT_OteGateMaintenanceAcquire("XAUUSD.restart", maintenance),
            "restart maintenance owner acquired");
      double zeroOwner = 0.0, zeroContender = 0.0;
      Check(CRT_OteGateAcquire("US30.restart", PERIOD_H4, setup, zeroOwner),
            "restart zero-fill owner acquired");
      Check(!CRT_OteGateAcquire("NAS100.restart", PERIOD_H1, setup, zeroContender),
            "restart zero-fill contender recorded");
      if(zeroOwner != 0.0)
         CRT_OteGateFinish(zeroOwner, true, 987654321012345, 0);
      const int file = FileOpen(control, FILE_WRITE | FILE_TXT | FILE_ANSI);
      Check(file != INVALID_HANDLE, "restart control created");
      if(file != INVALID_HANDLE)
      {
         FileWriteString(file, DoubleToString(id, 0) + "\r\n" +
                               DoubleToString(owner, 0) + "\r\n" +
                               DoubleToString(maintenance, 0) + "\r\n" +
                               DoubleToString(zeroOwner, 0) + "\r\n");
         FileClose(file);
      }
      Print("CRT OTE gate restart test: phase 1 ready; restart isolated terminal.");
      return;
   }
   const int file = FileOpen(control, FILE_READ | FILE_TXT | FILE_ANSI);
   Check(file != INVALID_HANDLE, "restart control opened");
   if(file == INVALID_HANDLE)
      return;
   const double id = StringToDouble(FileReadString(file));
   const double owner = StringToDouble(FileReadString(file));
   const double maintenance = StringToDouble(FileReadString(file));
   const double zeroOwner = StringToDouble(FileReadString(file));
   FileClose(file);
   const string zeroName = CRT_OteGateTokenName(zeroOwner);
   Check(zeroOwner > 0.0 && GlobalVariableDel(zeroName),
         "simulate expired zero-fill owner global");
   Check(CRT_OteGateInit(zeroName), "restore zero-fill owner from disk");
   double restoredZero = 0.0;
   Check(GlobalVariableGet(zeroName, restoredZero) && restoredZero == zeroOwner,
         "zero-fill request remains locked after restart");
   Check(!CRT_OteGatePoll("US30.restart"), "poll keeps unresolved restored request fenced");
   ulong savedOrder = 0, savedDeal = 0;
   Check(CRT_OteGateReadTickets(zeroOwner, savedOrder, savedDeal) &&
         savedOrder == 987654321012345 && savedDeal == 0,
         "zero-fill broker ticket persisted across restart");
   CRT_OteGateZeroFillEvidence restarted;
   ZeroMemory(restarted);
   restarted.historyComplete = true;
   restarted.orderPresent = true;
   restarted.identityMatches = true;
   restarted.state = ORDER_STATE_EXPIRED;
   restarted.type = ORDER_TYPE_SELL_LIMIT;
   restarted.initialVolume = 1.0;
   restarted.currentVolume = 1.0;
   Check(CRT_OteGateSettleZeroFill(zeroOwner, restarted),
         "zero-fill history settles restored request");
   double zeroContender = 0.0;
   Check(CRT_OteGateAcquire("NAS100.restart", PERIOD_H1, setup, zeroContender),
         "restored zero-fill contender remains eligible");
   CRT_OteGateRelease(zeroContender);
   CleanRequest(zeroOwner);
   CleanRequest(zeroContender);
   RemoveIfPresent(CRT_OteGateDiscardPath("US30.restart", PERIOD_H4, setup) + ".id");
   RemoveIfPresent(CRT_OteGateDiscardPath("NAS100.restart", PERIOD_H1, setup) + ".id");
   const string maintenanceName = CRT_OteGateTokenName(maintenance);
   Check(maintenance > 0.0, "restart maintenance token saved");
   Check(GlobalVariableDel(maintenanceName), "simulate expired maintenance global");
   Check(CRT_OteGateInit(maintenanceName), "restore maintenance owner from disk");
   double restoredMaintenance = 0.0, blocked = 0.0;
   Check(GlobalVariableGet(maintenanceName, restoredMaintenance) &&
         restoredMaintenance == maintenance, "maintenance remains locked after restart");
   Check(!CRT_OteGateAcquire("XAGUSD.restart", PERIOD_H1, setup, blocked),
         "restored maintenance prevents send");
   Check(CRT_OteGateMaintenanceRelease(maintenance), "release restored maintenance");
   RemoveIfPresent(CRT_OteGateRequestPath(maintenance) + ".maintenance");
   RemoveIfPresent(CRT_OteGateDiscardPath("XAGUSD.restart", PERIOD_H1, setup) + ".id");
   const string ownerName = CRT_OteGateTokenName(owner);
   Check(owner > 0.0, "restart owner token saved");
   Check(GlobalVariableDel(ownerName), "simulate expired terminal global");
   Check(CRT_OteGateInit(ownerName), "restore active owner from disk");
   double restored = 0.0;
   Check(GlobalVariableGet(ownerName, restored) && restored == owner,
         "unknown request remains locked after restart");
   Check(!CRT_OteGateRecover(ownerName, owner), "unknown-ticket request stays locked");
   // The restart fixture never sent an order; reconcile and remove its lock.
   Check(CRT_OteGateTouch(CRT_OteGateRequestPath(owner) + ".no"),
         "reconcile restart fixture");
   CRT_OteGateUnlock(owner);
   CleanRequest(owner);
   RemoveIfPresent(CRT_OteGateDiscardPath("EURUSD.restart", PERIOD_H4, setup + 100) + ".id");
   const string candidate = "GBPUSD.restart" + DoubleToString(id, 0);
   Check(!CRT_OteGateResolveContenders(candidate, PERIOD_H1, setup),
         "accepted contender stays blocked after restart");
   bool discarded = false;
   Check(CRT_OteGateIsDiscarded(candidate, PERIOD_H1, setup, discarded) && discarded,
         "restart persisted loser");
   TestHistoryIdentity(setup);
   RemoveIfPresent(CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup));
   RemoveIfPresent(CRT_OteGateDiscardPath(candidate, PERIOD_H1, setup) + ".id");
   RemoveIfPresent(CRT_OteGateRequestPath(id) + ".yes");
   RemoveIfPresent(CRT_OteGateRequestPath(id));
   RemoveIfPresent(control);
   Print("CRT OTE gate restart test: phase 2 complete.");
}

int OnStart()
{
   Check(CRT_OteMidRrQualified(true, 100, 90, 120), "buy 1:2 accepted");
   Check(!CRT_OteMidRrQualified(true, 100, 90, 119), "buy below 1:2 rejected");
   Check(CRT_OteMidRrQualified(true, 100, 90, 150), "buy above 1:4 accepted");
   Check(CRT_OteMidRrQualified(false, 100, 110, 80), "sell 1:2 accepted");
   Check(!CRT_OteMidRrQualified(false, 100, 110, 81), "sell below 1:2 rejected");
   Check(CRT_OteMidRrQualified(false, 100, 110, 50), "sell above 1:4 accepted");
   Check(!CRT_OteMidRrQualified(true, 100, 100, 120), "zero risk rejected");
   Check(!CRT_OteMidRrQualified(true, 100, 110, 120), "buy stop on wrong side");
   Check(!CRT_OteMidRrQualified(false, 100, 110, 120), "sell midpoint on wrong side");
   const string left[]  = {"EURUSD", "AUDUSD", "EURUSD", "XAUUSD",
                           "NAS100", "NAS100", "US500"};
   const string right[] = {"GBPUSD", "NZDUSD", "AUDUSD", "XAGUSD",
                           "US500", "US30", "US30"};
   for(int i = 0; i < ArraySize(left); i++)
   {
      Check(CRT_OteGateRelated(left[i] + ".a", right[i] + "m"), "pair forward");
      Check(CRT_OteGateRelated(right[i] + "m", left[i] + ".a"), "pair reverse");
   }
   Check(!CRT_OteGateRelated("GBPUSD", "AUDUSD"), "no transitive exclusion");
   Check(!CRT_OteGateRelated("EURUSD", "USDJPY"), "no shared-currency exclusion");
   Check(!CRT_OteGateRelated("EURJPY", "GBPJPY"), "unlisted currencies");
   Check(CRT_OteGateRelated("eurusd.m", "EURUSD"), "same symbol with suffix");
   Check(CRT_OteGateRelated("USDJPY", "USDJPY"), "same unlisted symbol");
   Check(CRT_OteGateRelated("USDJPY.a", "USDJPYm"), "same unlisted symbol with suffixes");

   const datetime setup = D'2026.01.01 00:00';
   TestHistoryIdentity(setup);
   const string first = CRT_OteGateComment("CRT OTE", PERIOD_H4, setup);
   const string second = CRT_OteGateComment("CRT OTE2", PERIOD_H4, setup);
   Check(!CRT_OteGateBlocks("EURUSD", PERIOD_H4, setup, "EURUSD.a", first),
         "same setup OTE");
   Check(!CRT_OteGateBlocks("EURUSD", PERIOD_H4, setup, "EURUSD.a", second),
         "same setup OTE2");
   Check(CRT_OteGateBlocks("EURUSD", PERIOD_H1, setup, "EURUSD", first),
         "different timeframe");
   Check(CRT_OteGateBlocks("EURUSD", PERIOD_H4, setup + 1, "EURUSD", first),
         "different setup");
   Check(CRT_OteGateBlocks("GBPUSD", PERIOD_H4, setup, "EURUSD", first),
         "correlated symbol");
   Check(CRT_OteGateBlocks("EURUSD", PERIOD_H4, setup, "EURUSD", "CRT OTE"),
         "legacy setup fails closed");
   Check(!CRT_OteGateBlocks("USDJPY", PERIOD_H4, setup, "EURUSD", first),
         "unrelated symbol");
   Check(CRT_OteGateMagic(880011) && CRT_OteGateMagic(880013), "OTE magics");
   Check(!CRT_OteGateMagic(0) && !CRT_OteGateMagic(880012), "manual and Model1");
   Check(CRT_OteGateOwned(880011, first), "manager OTE comment");
   Check(CRT_OteGateOwned(880013, second), "sandbox OTE2 comment");
   Check(CRT_OteGateOwned(880011, "CRT OTE"), "legacy OTE comment");
   Check(CRT_OteGateOwned(880011, first + " [broker]"), "broker comment suffix");
   Check(!CRT_OteGateOwned(880011, "unrelated"), "same magic unrelated comment");
   Check(!CRT_OteGateOwned(880011, "CRT OTEHER"), "comment prefix boundary");
   Check(CRT_OteGateExposureBlocks("XAGUSDm", PERIOD_H4, setup, "XAUUSDm",
                                    880011, "broker rewrote comment"),
         "unknown related position identity fails closed");
   Check(CRT_OteGateExposureBlocks("AUDNZDm", PERIOD_H4, setup, "AUDNZDm",
                                    880013, ""),
         "unknown same-symbol order identity fails closed");
   Check(!CRT_OteGateExposureBlocks("EURUSD", PERIOD_H4, setup, "EURUSD.a",
                                     880011, second),
         "identified other leg of same setup remains allowed");
   Check(!CRT_OteGateExposureBlocks("AUDNZDm", PERIOD_H4, setup, "EURUSDm",
                                     880011, "broker rewrote comment") &&
         !CRT_OteGateExposureBlocks("XAGUSDm", PERIOD_H4, setup, "XAUUSDm",
                                     0, "broker rewrote comment"),
         "unrelated symbols and foreign magics remain unblocked");
   Check(!CRT_OteGateOwned(0, first), "manual with OTE comment");
   Check(!CRT_OteGateOwned(880012, second), "Model1 with OTE comment");
   Check(CRT_OteGateLegBlocks(first, "CRT OTE", PERIOD_H4, setup),
         "existing OTE1 blocks OTE1");
   Check(!CRT_OteGateLegBlocks(first, "CRT OTE2", PERIOD_H4, setup),
         "existing OTE1 allows OTE2");
   Check(CRT_OteGateLegBlocks(second + " [broker]", "CRT OTE2", PERIOD_H4, setup),
         "existing OTE2 with broker suffix blocks OTE2");
   Check(!CRT_OteGateLegBlocks(second, "CRT OTE", PERIOD_H4, setup),
         "existing OTE2 allows OTE1");
   Check(CRT_OteGateLegBlocks("CRT OTE", "CRT OTE2", PERIOD_H4, setup),
         "ambiguous legacy leg blocks");
   Check(!CRT_OteGateSameSetup(first + "0", PERIOD_H4, setup),
         "confirmation timestamp boundary");

   const string path = CRT_OteGateDiscardPathFor(123, "server/a", "EURUSD.x", PERIOD_H4, setup);
   Check(path != "", "valid discard identity");
   Check(path != CRT_OteGateDiscardPathFor(124, "server/a", "EURUSD.x", PERIOD_H4, setup),
         "discard account isolation");
   Check(path != CRT_OteGateDiscardPathFor(123, "server/b", "EURUSD.x", PERIOD_H4, setup),
         "discard server isolation");
   Check(path != CRT_OteGateDiscardPathFor(123, "server/a", "GBPUSD.x", PERIOD_H4, setup),
         "discard symbol isolation");
   Check(path != CRT_OteGateDiscardPathFor(123, "server/a", "EURUSD.x", PERIOD_H1, setup),
         "discard timeframe isolation");
   Check(path != CRT_OteGateDiscardPathFor(123, "server/a", "EURUSD.x", PERIOD_H4, setup + 1),
         "discard confirmation isolation");
   Check(CRT_OteGateDiscardPathFor(0, "server/a", "EURUSD.x", PERIOD_H4, setup) == "",
         "invalid discard identity");
   if(CRT_OteGateDiscardPath("CRT_TEST", PERIOD_H4, setup) != "")
   {
      const string testSymbol = "CRT_TEST_" + IntegerToString((long)GetTickCount64());
      bool discarded = true;
      Check(CRT_OteGateIsDiscarded(testSymbol, PERIOD_H4, setup, discarded) && !discarded,
            "new setup is not discarded");
      Check(CRT_OteGateDiscard(testSymbol, PERIOD_H4, setup), "persist discard");
      Check(CRT_OteGateIsDiscarded(testSymbol, PERIOD_H4, setup, discarded) && discarded,
            "discard survives a fresh read");
      Check(FileDelete(CRT_OteGateDiscardPath(testSymbol, PERIOD_H4, setup)),
            "remove test discard");
      RemoveIfPresent(CRT_OteGateDiscardPath(testSymbol, PERIOD_H4, setup) + ".id");
      TestContenders(setup);
      if(FileIsExist("CRT_OTE_TestRestart_v3.txt"))
      {
         TestRestart(setup);
         TestMaintenance(setup);
         TestZeroFill(setup);
         TestNonBlockingPoll(setup);
         TestGateLifecycle(setup);
      }
      else
      {
         TestMaintenance(setup);
         TestZeroFill(setup);
         TestNonBlockingPoll(setup);
         TestGateLifecycle(setup);
         TestRestart(setup);
      }
   }
   PrintFormat("CRT OTE gate tests: %d failure(s)", failures);
   return(failures);
}
