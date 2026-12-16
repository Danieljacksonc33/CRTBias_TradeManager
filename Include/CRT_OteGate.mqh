#ifndef CRT_OTE_GATE_MQH
#define CRT_OTE_GATE_MQH

// Both EAs use the same gate even though they have different OTE magic numbers.
bool CRT_OteGateMagic(const long magic)
{
   return(magic == 880011 || magic == 880013);
}

bool CRT_OteGateCommentIsOte(const string comment)
{
   return(comment == "CRT OTE" || comment == "CRT OTE2" ||
          StringFind(comment, "CRT OTE|") == 0 ||
          StringFind(comment, "CRT OTE2|") == 0 ||
          StringFind(comment, "CRT OTE ") == 0 ||
          StringFind(comment, "CRT OTE2 ") == 0);
}

bool CRT_OteGateOwned(const long magic, const string comment)
{
   return(CRT_OteGateMagic(magic) && CRT_OteGateCommentIsOte(comment));
}

bool CRT_OteGateHedging()
{
#ifdef CRT_OTE_GATE_TEST_ACCOUNT
   return(true);
#endif
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      return(true);
   static bool logged = false;
   if(!logged)
   {
      Print("CRT OTE gate: entries disabled: a hedging account is required for independent OTE legs and manual trade isolation.");
      logged = true;
   }
   return(false);
}

bool CRT_OteGateCurrency(const string code)
{
   const string currencies[] = {"USD", "EUR", "GBP", "JPY", "AUD", "NZD",
                                "CAD", "CHF", "XAU", "XAG", "NOK", "SEK",
                                "DKK", "SGD", "HKD", "ZAR", "MXN", "TRY",
                                "PLN", "CZK", "HUF", "CNH", "CNY"};
   for(int i = 0; i < ArraySize(currencies); i++)
      if(code == currencies[i])
         return(true);
   return(false);
}

string CRT_OteGateBase(string symbol)
{
   StringToUpper(symbol);
   const string bases[] = {"EURUSD", "GBPUSD", "AUDUSD", "NZDUSD",
                           "XAUUSD", "XAGUSD", "NAS100", "US500", "US30"};
   for(int i = 0; i < ArraySize(bases); i++)
      if(StringFind(symbol, bases[i]) == 0)
         return(bases[i]);
   if(StringLen(symbol) >= 6 &&
      CRT_OteGateCurrency(StringSubstr(symbol, 0, 3)) &&
      CRT_OteGateCurrency(StringSubstr(symbol, 3, 3)))
      return(StringSubstr(symbol, 0, 6));
   return(symbol);
}

bool CRT_OteGateRelated(const string first, const string second)
{
   const string a = CRT_OteGateBase(first);
   const string b = CRT_OteGateBase(second);
   if(a == b)
      return(true);
   return((a == "EURUSD" && (b == "GBPUSD" || b == "AUDUSD")) ||
          (b == "EURUSD" && (a == "GBPUSD" || a == "AUDUSD")) ||
          (a == "AUDUSD" && b == "NZDUSD") ||
          (b == "AUDUSD" && a == "NZDUSD") ||
          (a == "XAUUSD" && b == "XAGUSD") ||
          (b == "XAUUSD" && a == "XAGUSD") ||
          ((a == "NAS100" || a == "US500" || a == "US30") &&
           (b == "NAS100" || b == "US500" || b == "US30")));
}

string CRT_OteGateComment(const string leg, const ENUM_TIMEFRAMES tf,
                          const datetime confirmation)
{
   return(leg + "|" + IntegerToString((int)tf) + "|" +
          IntegerToString((long)confirmation));
}

bool CRT_OteGateCommentMatches(const string comment, const string expected)
{
   if(comment == expected)
      return(true);
   if(StringFind(comment, expected) != 0 || StringLen(comment) <= StringLen(expected))
      return(false);
   const ushort next = StringGetCharacter(comment, StringLen(expected));
   return(next == ' ' || next == '[');
}

bool CRT_OteGateSameSetup(const string comment, const ENUM_TIMEFRAMES tf,
                          const datetime confirmation)
{
   return(CRT_OteGateCommentMatches(comment, CRT_OteGateComment("CRT OTE", tf, confirmation)) ||
          CRT_OteGateCommentMatches(comment, CRT_OteGateComment("CRT OTE2", tf, confirmation)));
}

bool CRT_OteGateLegBlocks(const string held, const string leg,
                          const ENUM_TIMEFRAMES tf, const datetime confirmation)
{
   const string requested = CRT_OteGateComment(leg, tf, confirmation);
   const string other = CRT_OteGateComment(leg == "CRT OTE" ? "CRT OTE2" : "CRT OTE",
                                           tf, confirmation);
   return(CRT_OteGateCommentMatches(held, requested) ||
          !CRT_OteGateCommentMatches(held, other));
}

bool CRT_OteGateParseSetupComment(const string comment, string &leg,
                                  ENUM_TIMEFRAMES &tf, datetime &confirmation)
{
   leg = "";
   tf = PERIOD_CURRENT;
   confirmation = 0;
   if(StringFind(comment, "CRT OTE2|") == 0)
      leg = "CRT OTE2";
   else if(StringFind(comment, "CRT OTE|") == 0)
      leg = "CRT OTE";
   else
      return(false);

   const int tfStart = StringLen(leg) + 1;
   const int separator = StringFind(comment, "|", tfStart);
   if(separator <= tfStart)
      return(false);
   const int timeStart = separator + 1;
   int end = timeStart;
   while(end < StringLen(comment))
   {
      const ushort c = StringGetCharacter(comment, end);
      if(c < '0' || c > '9')
         break;
      end++;
   }
   if(end == timeStart)
      return(false);
   tf = (ENUM_TIMEFRAMES)StringToInteger(StringSubstr(comment, tfStart,
                                                      separator - tfStart));
   confirmation = (datetime)StringToInteger(StringSubstr(comment, timeStart,
                                                         end - timeStart));
   return(tf != PERIOD_CURRENT && confirmation > 0 &&
          CRT_OteGateCommentMatches(comment, CRT_OteGateComment(leg, tf, confirmation)));
}

// 1: this leg was filled, 0: a different identifiable leg/setup, -1: ambiguous.
int CRT_OteGateHistoryDecision(const string dealComment, const bool orderAvailable,
                               const string orderComment, const ENUM_TIMEFRAMES tf,
                               const datetime confirmation, const string leg)
{
   string dealLeg = "", orderLeg = "";
   ENUM_TIMEFRAMES dealTf = PERIOD_CURRENT, orderTf = PERIOD_CURRENT;
   datetime dealTime = 0, orderTime = 0;
   const bool dealKnown = CRT_OteGateParseSetupComment(dealComment, dealLeg, dealTf, dealTime);
   const bool orderKnown = orderAvailable &&
                           CRT_OteGateParseSetupComment(orderComment, orderLeg, orderTf, orderTime);
   if(!dealKnown && !orderKnown)
      return(-1);
   if(dealKnown && orderKnown &&
      (dealLeg != orderLeg || dealTf != orderTf || dealTime != orderTime))
      return(-1);
   if(dealKnown)
      return(dealLeg == leg && dealTf == tf && dealTime == confirmation ? 1 : 0);
   return(orderLeg == leg && orderTf == tf && orderTime == confirmation ? 1 : 0);
}

bool CRT_OteGateHistoryEntry(const long entry)
{
   return(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT);
}

bool CRT_OteGateHistoryFailure(const string reason, const ulong ticket)
{
   PrintFormat("CRT OTE gate: broker history %s for #%I64u (error %d); entry blocked.",
               reason, ticket, GetLastError());
   return(false);
}

// History is consulted while the caller still owns the entry gate.
bool CRT_OteGateHistoryLegExists(const string symbol, const ENUM_TIMEFRAMES tf,
                                 const datetime confirmation, const string leg,
                                 bool &exists)
{
   exists = true;
   if(!(bool)MQLInfoInteger(MQL_TESTER) &&
      !(bool)TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      Print("CRT OTE gate: broker history unavailable while disconnected; entry blocked.");
      return(false);
   }
   const datetime current = TimeCurrent();
   const datetime server = TimeTradeServer();
   const datetime until = (current > server ? current : server);
   if(until < confirmation)
   {
      Print("CRT OTE gate: broker time predates the setup; entry blocked.");
      return(false);
   }
   ResetLastError();
   if(!HistorySelect(confirmation, until + 60))
   {
      PrintFormat("CRT OTE gate: unable to select broker history (error %d); entry blocked.",
                  GetLastError());
      return(false);
   }
   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      const ulong ticket = HistoryDealGetTicket(i);
      string dealSymbol = "", dealComment = "";
      long type = 0, entry = 0, dealMagic = 0, orderNumber = 0;
      if(ticket == 0 || !HistoryDealGetString(ticket, DEAL_SYMBOL, dealSymbol))
         return(CRT_OteGateHistoryFailure("deal unavailable", ticket));
      if(CRT_OteGateBase(dealSymbol) != CRT_OteGateBase(symbol))
         continue;
      if(!HistoryDealGetInteger(ticket, DEAL_TYPE, type) ||
         !HistoryDealGetInteger(ticket, DEAL_ENTRY, entry))
         return(CRT_OteGateHistoryFailure("deal type unavailable", ticket));
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL)
         continue;
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
         continue;
      if(!CRT_OteGateHistoryEntry(entry))
      {
         PrintFormat("CRT OTE gate: unknown entry type for deal #%I64u; entry blocked.", ticket);
         return(false);
      }
      if(!HistoryDealGetInteger(ticket, DEAL_MAGIC, dealMagic) ||
         !HistoryDealGetInteger(ticket, DEAL_ORDER, orderNumber) ||
         !HistoryDealGetString(ticket, DEAL_COMMENT, dealComment))
         return(CRT_OteGateHistoryFailure("deal identity unavailable", ticket));

      bool orderAvailable = false;
      string orderComment = "", orderSymbol = "";
      long orderMagic = 0;
      const ulong order = (ulong)orderNumber;
      if(order != 0 && HistoryOrderSelect(order))
      {
         if(!HistoryOrderGetInteger(order, ORDER_MAGIC, orderMagic) ||
            !HistoryOrderGetString(order, ORDER_COMMENT, orderComment) ||
            !HistoryOrderGetString(order, ORDER_SYMBOL, orderSymbol))
            return(CRT_OteGateHistoryFailure("order identity unavailable", order));
         orderAvailable = true;
      }
      else if(order != 0 && OrderSelect(order))
      {
         if(!OrderGetInteger(ORDER_MAGIC, orderMagic) ||
            !OrderGetString(ORDER_COMMENT, orderComment) ||
            !OrderGetString(ORDER_SYMBOL, orderSymbol))
            return(CRT_OteGateHistoryFailure("active order identity unavailable", order));
         orderAvailable = true;
      }
      if(!CRT_OteGateMagic(dealMagic) && !CRT_OteGateMagic(orderMagic))
         continue;
      if(orderAvailable &&
         (CRT_OteGateBase(orderSymbol) != CRT_OteGateBase(dealSymbol) ||
          (dealMagic != 0 && orderMagic != 0 && dealMagic != orderMagic)))
      {
         PrintFormat("CRT OTE gate: inconsistent order/deal identity for #%I64u; entry blocked.",
                     ticket);
         return(false);
      }
      const int decision = CRT_OteGateHistoryDecision(dealComment, orderAvailable,
                                                       orderComment, tf, confirmation, leg);
      if(decision < 0)
      {
         PrintFormat("CRT OTE gate: ambiguous history for deal #%I64u %s; entry blocked.",
                     ticket, dealSymbol);
         return(false);
      }
      if(decision > 0)
         return(true);
   }
   exists = false;
   return(true);
}

// Caller holds the gate mutex; false means the scan failed, not "not found".
bool CRT_OteGateLegExists(const string symbol, const ENUM_TIMEFRAMES tf,
                          const datetime confirmation, const string leg,
                          bool &exists)
{
   exists = true;
   if(symbol == "" || tf == PERIOD_CURRENT || confirmation <= 0 ||
      (leg != "CRT OTE" && leg != "CRT OTE2"))
      return(false);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         return(false);
      const string held = PositionGetString(POSITION_COMMENT);
      if(CRT_OteGateOwned(PositionGetInteger(POSITION_MAGIC), held) &&
         CRT_OteGateBase(PositionGetString(POSITION_SYMBOL)) == CRT_OteGateBase(symbol) &&
         CRT_OteGateLegBlocks(held, leg, tf, confirmation))
         return(true);
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         return(false);
      const string held = OrderGetString(ORDER_COMMENT);
      if(CRT_OteGateOwned(OrderGetInteger(ORDER_MAGIC), held) &&
         CRT_OteGateBase(OrderGetString(ORDER_SYMBOL)) == CRT_OteGateBase(symbol) &&
         CRT_OteGateLegBlocks(held, leg, tf, confirmation))
         return(true);
   }
   return(CRT_OteGateHistoryLegExists(symbol, tf, confirmation, leg, exists));
}

string CRT_OteGateHex(const string value)
{
   string encoded = "";
   for(int i = 0; i < StringLen(value); i++)
      encoded += StringFormat("%04X", (uint)StringGetCharacter(value, i));
   return(encoded);
}

string CRT_OteGateLegacyDiscardPathFor(const long login, const string server,
                                       const string symbol, const ENUM_TIMEFRAMES tf,
                                       const datetime confirmation)
{
   if(login <= 0 || server == "" || symbol == "" ||
      tf == PERIOD_CURRENT || confirmation <= 0)
      return("");
   const string encodedServer = CRT_OteGateHex(server);
   string path = "CRT_OTE_Discard\\" + IntegerToString(login) + "\\";
   for(int i = 0; i < StringLen(encodedServer); i += 48)
      path += StringSubstr(encodedServer, i, 48) + "\\";
   return(path + CRT_OteGateHex(symbol) + "_" + IntegerToString((int)tf) + "_" +
          IntegerToString((long)confirmation) + ".blocked");
}

string CRT_OteGateDigest(const string value)
{
   uint a = 2166136261, b = 5381;
   for(int i = 0; i < StringLen(value); i++)
   {
      const uint c = (uint)StringGetCharacter(value, i);
      a = (a ^ c) * 16777619;
      b = b * 33 + c;
   }
   return(StringFormat("%08X%08X", a, b));
}

string CRT_OteGateDiscardPathFor(const long login, const string server,
                                 const string symbol, const ENUM_TIMEFRAMES tf,
                                 const datetime confirmation)
{
   if(login <= 0 || server == "" || symbol == "" ||
      tf == PERIOD_CURRENT || confirmation <= 0)
      return("");
   return("CG\\" + IntegerToString(login) + "\\" + CRT_OteGateDigest(server) + "\\" +
          CRT_OteGateDigest(symbol) + "_" + IntegerToString((int)tf) + "_" +
          IntegerToString((long)confirmation) + ".b");
}

string CRT_OteGateDiscardPath(const string symbol, const ENUM_TIMEFRAMES tf,
                              const datetime confirmation)
{
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   string server = AccountInfoString(ACCOUNT_SERVER);
   bool testAccount = (bool)MQLInfoInteger(MQL_TESTER);
#ifdef CRT_OTE_GATE_TEST_ACCOUNT
   testAccount = true;
#endif
   if(testAccount)
   {
      if(login <= 0)
         login = 1;
      if(server == "")
         server = "StrategyTester";
   }
   return(CRT_OteGateDiscardPathFor(login, server, symbol, tf, confirmation));
}

bool CRT_OteGateEnsureIdentity(const string symbol, const ENUM_TIMEFRAMES tf,
                               const datetime confirmation)
{
   const string path = CRT_OteGateDiscardPath(symbol, tf, confirmation);
   if(path == "")
      return(false);
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   string server = AccountInfoString(ACCOUNT_SERVER);
   bool testAccount = (bool)MQLInfoInteger(MQL_TESTER);
#ifdef CRT_OTE_GATE_TEST_ACCOUNT
   testAccount = true;
#endif
   if(testAccount)
   {
      if(login <= 0) login = 1;
      if(server == "") server = "StrategyTester";
   }
   const string identity = IntegerToString(login) + "|" + CRT_OteGateHex(server) +
                           "|" + CRT_OteGateHex(symbol) + "|" +
                           IntegerToString((int)tf) + "|" +
                           IntegerToString((long)confirmation);
   const bool existed = FileIsExist(path + ".id");
   const int file = FileOpen(path + ".id", FILE_READ | FILE_WRITE | FILE_TXT | FILE_UNICODE);
   if(file == INVALID_HANDLE)
   {
      Print("CRT OTE gate: cannot verify setup identity.");
      return(false);
   }
   bool ok = false;
   // FILE_UNICODE may create a two-byte BOM before any identity is written.
   if(FileSize(file) <= 2 && !existed)
   {
      ResetLastError();
      const uint written = FileWriteString(file, identity + "\r\n");
      FileFlush(file);
      ok = written > 0 && GetLastError() == 0;
   }
   else if(FileSize(file) > 0)
      ok = FileReadString(file) == identity;
   FileClose(file);
   if(!ok)
      Print("CRT OTE gate: setup identity collision or incomplete record; entries blocked.");
   return(ok);
}

// Both functions return false on storage/identity failure; callers must fail closed.
bool CRT_OteGateIsDiscarded(const string symbol, const ENUM_TIMEFRAMES tf,
                            const datetime confirmation, bool &discarded)
{
   discarded = true;
   const string path = CRT_OteGateDiscardPath(symbol, tf, confirmation);
   if(path == "")
   {
      Print("CRT OTE gate: cannot read discarded setup: invalid account or setup identity.");
      return(false);
   }
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   string server = AccountInfoString(ACCOUNT_SERVER);
   bool testAccount = (bool)MQLInfoInteger(MQL_TESTER);
#ifdef CRT_OTE_GATE_TEST_ACCOUNT
   testAccount = true;
#endif
   if(testAccount)
   {
      if(login <= 0) login = 1;
      if(server == "") server = "StrategyTester";
   }
   const string legacy = CRT_OteGateLegacyDiscardPathFor(login, server, symbol, tf, confirmation);
   ResetLastError();
   if(legacy != "" && FileIsExist(legacy))
      return(true);
   const int oldError = GetLastError();
   if(oldError != 0 && oldError != 5003 && oldError != 5019 && oldError != 5022)
   {
      PrintFormat("CRT OTE gate: cannot check legacy discard (error %d): %s", oldError, legacy);
      return(false);
   }
   if(!CRT_OteGateEnsureIdentity(symbol, tf, confirmation))
      return(false);
   ResetLastError();
   if(FileIsExist(path))
      return(true);
   const int error = GetLastError();
   if(error != 0 && error != 5019 && error != 5022)
   {
      PrintFormat("CRT OTE gate: cannot read discarded setup (error %d): %s", error, path);
      return(false);
   }
   discarded = false;
   return(true);
}

bool CRT_OteGateDiscard(const string symbol, const ENUM_TIMEFRAMES tf,
                        const datetime confirmation)
{
   const string path = CRT_OteGateDiscardPath(symbol, tf, confirmation);
   if(path == "")
   {
      Print("CRT OTE gate: cannot persist discarded setup: invalid account or setup identity.");
      return(false);
   }
   if(!CRT_OteGateEnsureIdentity(symbol, tf, confirmation))
      return(false);
   ResetLastError();
   const int file = FileOpen(path, FILE_READ | FILE_WRITE | FILE_BIN);
   if(file == INVALID_HANDLE)
   {
      PrintFormat("CRT OTE gate: cannot persist discarded setup (error %d): %s",
                  GetLastError(), path);
      return(false);
   }
   ResetLastError();
   FileFlush(file);
   const int flushError = GetLastError();
   FileClose(file);
   if(flushError != 0)
   {
      PrintFormat("CRT OTE gate: cannot flush discarded setup (error %d): %s",
                  flushError, path);
      return(false);
   }
   ResetLastError();
   if(!FileIsExist(path))
   {
      PrintFormat("CRT OTE gate: cannot verify discarded setup (error %d): %s",
                  GetLastError(), path);
      return(false);
   }
   return(true);
}

string CRT_OteGateRequestPath(const double token)
{
   return(CRT_OteGateDiscardPath("_request_" + DoubleToString(token, 0), PERIOD_M1, 1));
}

bool CRT_OteGateTouch(const string path)
{
   if(path == "")
      return(false);
   ResetLastError();
   const int file = FileOpen(path, FILE_READ | FILE_WRITE | FILE_BIN);
   if(file == INVALID_HANDLE)
   {
      PrintFormat("CRT OTE gate: cannot persist %s (error %d)", path, GetLastError());
      return(false);
   }
   ResetLastError();
   FileFlush(file);
   const int error = GetLastError();
   FileClose(file);
   if(error != 0 || !FileIsExist(path))
   {
      PrintFormat("CRT OTE gate: cannot verify %s (error %d)", path, error);
      return(false);
   }
   return(true);
}

bool CRT_OteGateWriteRequest(const double token, const string symbol,
                             const ENUM_TIMEFRAMES tf, const datetime confirmation)
{
   const string path = CRT_OteGateRequestPath(token);
   ResetLastError();
   const int file = FileOpen(path, FILE_WRITE | FILE_CSV | FILE_UNICODE);
   if(file == INVALID_HANDLE)
   {
      PrintFormat("CRT OTE gate: cannot persist request identity (error %d)", GetLastError());
      return(false);
   }
   ResetLastError();
   const string signature = DoubleToString(token, 0) + "|" + CRT_OteGateHex(symbol) + "|" +
                            IntegerToString((int)tf) + "|" +
                            IntegerToString((long)confirmation);
   const uint written = FileWrite(file, symbol, (int)tf, (long)confirmation, signature);
   FileFlush(file);
   const int error = GetLastError();
   FileClose(file);
   if(written == 0 || error != 0)
      PrintFormat("CRT OTE gate: incomplete request identity (error %d)", error);
   return(written != 0 && error == 0);
}

bool CRT_OteGateReadRequest(const double token, string &symbol,
                            ENUM_TIMEFRAMES &tf, datetime &confirmation)
{
   const int file = FileOpen(CRT_OteGateRequestPath(token), FILE_READ | FILE_CSV | FILE_UNICODE);
   if(file == INVALID_HANDLE)
      return(false);
   symbol = FileReadString(file);
   tf = (ENUM_TIMEFRAMES)StringToInteger(FileReadString(file));
   confirmation = (datetime)StringToInteger(FileReadString(file));
   const string signature = FileReadString(file);
   FileClose(file);
   return(symbol != "" && tf != PERIOD_CURRENT && confirmation > 0 &&
          signature == DoubleToString(token, 0) + "|" + CRT_OteGateHex(symbol) + "|" + IntegerToString((int)tf) +
                       "|" + IntegerToString((long)confirmation));
}

string CRT_OteGateCandidateLock(const string path)
{
   uint a = 2166136261, b = 5381;
   for(int i = 0; i < StringLen(path); i++)
   {
      const uint c = (uint)StringGetCharacter(path, i);
      a = (a ^ c) * 16777619;
      b = b * 33 + c;
   }
   return("CRT.OTE.C." + IntegerToString((long)a) + "." + IntegerToString((long)b));
}

bool CRT_OteGateCandidateEnter(const string path, string &key)
{
   key = CRT_OteGateCandidateLock(path);
   if(!GlobalVariableCheck(key) && !GlobalVariableTemp(key) && !GlobalVariableCheck(key))
      return(false);
   for(int i = 0; i < 1000; i++)
   {
      if(GlobalVariableSetOnCondition(key, 1.0, 0.0))
         return(true);
      Sleep(1);
   }
   return(false);
}

void CRT_OteGateCandidateLeave(const string key)
{
   GlobalVariableSetOnCondition(key, 0.0, 1.0);
}

bool CRT_OteGateCandidateUncertain(const string path, const string reason)
{
   Print("CRT OTE gate: uncertain contender: ", reason, "; manual reconciliation required.");
   if(!CRT_OteGateTouch(path + ".unknown"))
      Print("CRT OTE gate: could not persist uncertainty; keep trading disabled.");
   return(false);
}

// A contender records the request it observed even if that request finishes
// before this file is written. Its eventual outcome is resolved on retry.
bool CRT_OteGateRememberContender(const string symbol, const ENUM_TIMEFRAMES tf,
                                  const datetime confirmation, const double winner)
{
   const string path = CRT_OteGateDiscardPath(symbol, tf, confirmation);
   if(path == "")
      return(false);
   string key;
   if(!CRT_OteGateCandidateEnter(path, key))
      return(CRT_OteGateCandidateUncertain(path, "contender journal busy"));
   if(!CRT_OteGateEnsureIdentity(symbol, tf, confirmation))
   {
      CRT_OteGateCandidateLeave(key);
      return(CRT_OteGateCandidateUncertain(path, "cannot verify contender identity"));
   }
   const int file = FileOpen(path + ".waiting", FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
   {
      CRT_OteGateCandidateLeave(key);
      return(CRT_OteGateCandidateUncertain(path, "cannot open contender journal"));
   }
   ResetLastError();
   const string id = DoubleToString(winner, 0);
   const string record = id + ":" + id;
   while(!FileIsEnding(file))
   {
      if(FileReadString(file) == record)
      {
         FileClose(file);
         CRT_OteGateCandidateLeave(key);
         return(true);
      }
   }
   ResetLastError();
   const bool seek = FileSeek(file, 0, SEEK_END);
   const string line = record + "\r\n";
   const uint written = seek ? FileWriteString(file, line) : 0;
   FileFlush(file);
   const int error = GetLastError();
   FileClose(file);
   CRT_OteGateCandidateLeave(key);
   if(!seek || written != (uint)StringLen(line) || error != 0)
      return(CRT_OteGateCandidateUncertain(path, "cannot persist contender"));
   return(true);
}

// False means pending/uncertain or a storage error, never permission to trade.
bool CRT_OteGateResolveContenders(const string symbol, const ENUM_TIMEFRAMES tf,
                                   const datetime confirmation)
{
   const string path = CRT_OteGateDiscardPath(symbol, tf, confirmation);
   if(path == "" || FileIsExist(path + ".unknown"))
   {
      Print("CRT OTE gate: unresolved contender requires manual reconciliation.");
      return(false);
   }
   string key;
   if(!CRT_OteGateCandidateEnter(path, key))
      return(CRT_OteGateCandidateUncertain(path, "contender journal busy"));
   if(!CRT_OteGateEnsureIdentity(symbol, tf, confirmation))
   {
      CRT_OteGateCandidateLeave(key);
      return(CRT_OteGateCandidateUncertain(path, "cannot verify contender identity"));
   }
   if(!FileIsExist(path + ".waiting"))
   {
      CRT_OteGateCandidateLeave(key);
      return(true);
   }
   const int file = FileOpen(path + ".waiting", FILE_READ | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
   {
      CRT_OteGateCandidateLeave(key);
      return(CRT_OteGateCandidateUncertain(path, "cannot read contender journal"));
   }
   bool pending = false, lost = false, bad = false;
   while(!FileIsEnding(file))
   {
      const string line = FileReadString(file);
      if(line == "")
         continue;
      const int separator = StringFind(line, ":");
      if(separator <= 0 ||
         StringSubstr(line, 0, separator) != StringSubstr(line, separator + 1))
      {
         bad = true;
         break;
      }
      const string id = StringSubstr(line, 0, separator);
      const double winner = StringToDouble(id);
      if(winner <= 0.0 || DoubleToString(winner, 0) != id)
      {
         bad = true;
         break;
      }
      const string request = CRT_OteGateRequestPath(winner);
      string winnerSymbol = "";
      ENUM_TIMEFRAMES winnerTf = PERIOD_CURRENT;
      datetime winnerTime = 0;
      if(winner <= 0.0 || !CRT_OteGateReadRequest(winner, winnerSymbol, winnerTf, winnerTime))
      {
         pending = true;
         continue;
      }
      const bool accepted = FileIsExist(request + ".yes");
      const bool rejected = FileIsExist(request + ".no");
      if(accepted && rejected)
      {
         bad = true;
         break;
      }
      if(rejected)
         continue;
      if(!CRT_OteGateBlocks(symbol, tf, confirmation, winnerSymbol,
                            CRT_OteGateComment("CRT OTE", winnerTf, winnerTime)))
         continue;
      if(accepted)
         lost = true;
      else if(!rejected)
         pending = true;
   }
   FileClose(file);
   if(lost && !CRT_OteGateDiscard(symbol, tf, confirmation))
      bad = true;
   if(!bad && (lost || !pending) && !FileDelete(path + ".waiting"))
      bad = true;
   CRT_OteGateCandidateLeave(key);
   if(bad)
      return(CRT_OteGateCandidateUncertain(path, "cannot reconcile contender"));
   if(pending && !lost)
      Print("CRT OTE gate: contender waits for an unresolved in-flight request.");
   return(!lost && !pending);
}

bool CRT_OteGateBlocks(const string symbol, const ENUM_TIMEFRAMES tf,
                       const datetime confirmation, const string heldSymbol,
                       const string heldComment)
{
   if(!CRT_OteGateRelated(symbol, heldSymbol))
      return(false);
   return(CRT_OteGateBase(symbol) != CRT_OteGateBase(heldSymbol) ||
          !CRT_OteGateSameSetup(heldComment, tf, confirmation));
}

bool CRT_OteGateExposureBlocks(const string symbol, const ENUM_TIMEFRAMES tf,
                               const datetime confirmation, const string heldSymbol,
                               const long heldMagic, const string heldComment)
{
   if(!CRT_OteGateMagic(heldMagic) || !CRT_OteGateRelated(symbol, heldSymbol))
      return(false);
   if(!CRT_OteGateCommentIsOte(heldComment))
      return(true);
   return(CRT_OteGateBlocks(symbol, tf, confirmation, heldSymbol, heldComment));
}

bool CRT_OteGateCheck(const string symbol, const ENUM_TIMEFRAMES tf,
                      const datetime confirmation, bool &blocked)
{
   blocked = true;
   if(!CRT_OteGateHedging() || symbol == "" ||
      tf == PERIOD_CURRENT || confirmation <= 0)
      return(false);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         return(false);
      const long magic = PositionGetInteger(POSITION_MAGIC);
      const string comment = PositionGetString(POSITION_COMMENT);
      if(CRT_OteGateExposureBlocks(symbol, tf, confirmation,
                                   PositionGetString(POSITION_SYMBOL), magic, comment))
      {
         if(!CRT_OteGateCommentIsOte(comment))
            Print("CRT OTE gate: related position has an unrecognized comment; entry blocked.");
         return(true);
      }
   }
   // A market request can be accepted as PLACED before a position exists.
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         return(false);
      const long magic = OrderGetInteger(ORDER_MAGIC);
      const string comment = OrderGetString(ORDER_COMMENT);
      if(CRT_OteGateExposureBlocks(symbol, tf, confirmation,
                                   OrderGetString(ORDER_SYMBOL), magic, comment))
      {
         if(!CRT_OteGateCommentIsOte(comment))
            Print("CRT OTE gate: related order has an unrecognized comment; entry blocked.");
         return(true);
      }
   }
   blocked = false;
   return(true);
}

bool CRT_OteGateBlocked(const string symbol, const ENUM_TIMEFRAMES tf,
                        const datetime confirmation)
{
   bool blocked = true;
   return(!CRT_OteGateCheck(symbol, tf, confirmation, blocked) || blocked);
}

uint CRT_OteGateGroup(const string symbol)
{
   const string base = CRT_OteGateBase(symbol);
   if(base == "EURUSD" || base == "GBPUSD" || base == "AUDUSD" || base == "NZDUSD")
      return(1);
   if(base == "XAUUSD" || base == "XAGUSD")
      return(2);
   if(base == "NAS100" || base == "US500" || base == "US30")
      return(3);
   uint hash = 2166136261;
   for(int i = 0; i < StringLen(base); i++)
      hash = (hash ^ (uint)StringGetCharacter(base, i)) * 16777619;
   return(4 + hash % 65532);
}

string CRT_OteGateMutexName(const uint group)
{
   const string server = AccountInfoString(ACCOUNT_SERVER);
   uint hash = 2166136261;
   for(int i = 0; i < StringLen(server); i++)
      hash = (hash ^ (uint)StringGetCharacter(server, i)) * 16777619;
   return("CRT.OTE.G3." + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) +
          "." + IntegerToString((long)hash) + "." + IntegerToString((long)group));
}

bool CRT_OteGateLegacyClear()
{
   const string server = AccountInfoString(ACCOUNT_SERVER);
   uint hash = 2166136261;
   for(int i = 0; i < StringLen(server); i++)
      hash = (hash ^ (uint)StringGetCharacter(server, i)) * 16777619;
   const string old = "CRT.OTE.G2." + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) +
                      "." + IntegerToString((long)hash);
   if(!GlobalVariableCheck(old))
      return(true);
   double value = 0.0;
   if(GlobalVariableGet(old, value) && value == 0.0)
      return(true);
   Print("CRT OTE gate: unresolved legacy request; reconcile the old G2 lock before enabling entries.");
   return(false);
}

string CRT_OteGateTokenName(const double token)
{
   return(CRT_OteGateMutexName((uint)((ulong)token & 65535)));
}

string CRT_OteGateActivePath(const double token)
{
   const uint group = (uint)((ulong)token & 65535);
   return(CRT_OteGateDiscardPath("_group_" + IntegerToString((long)group),
                                  PERIOD_M1, 1) + ".active");
}

uint CRT_OteGateNameGroup(const string name)
{
   int lastDot = -1;
   for(int i = 0; i < StringLen(name); i++)
      if(StringGetCharacter(name, i) == '.')
         lastDot = i;
   return(lastDot < 0 ? 0 : (uint)StringToInteger(StringSubstr(name, lastDot + 1)));
}

string CRT_OteGateFailurePath(const string name)
{
   return(CRT_OteGateDiscardPath("_group_" + IntegerToString((long)CRT_OteGateNameGroup(name)),
                                  PERIOD_M1, 1) + ".failure");
}

void CRT_OteGateSetFailure(const string name)
{
   const bool fileSaved = CRT_OteGateTouch(CRT_OteGateFailurePath(name));
   const bool variableSaved = GlobalVariableSet(name + ".F", 1.0) != 0;
   if(!fileSaved || !variableSaved)
      Print("CRT OTE gate: CRITICAL: cannot persist group failure; disable entries.");
   GlobalVariablesFlush();
}

bool CRT_OteGateStoreActive(const double token)
{
   const string path = CRT_OteGateActivePath(token);
   const int file = FileOpen(path, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
      return(false);
   const string id = DoubleToString(token, 0);
   const string line = id + ":" + id + "\r\n";
   ResetLastError();
   const uint written = FileWriteString(file, line);
   FileFlush(file);
   const int error = GetLastError();
   FileClose(file);
   return(written == (uint)StringLen(line) && error == 0);
}

bool CRT_OteGateReadActive(const uint group, bool &present, double &token)
{
   const string path = CRT_OteGateDiscardPath("_group_" + IntegerToString((long)group),
                                               PERIOD_M1, 1) + ".active";
   ResetLastError();
   present = FileIsExist(path);
   token = 0.0;
   if(!present)
   {
      const int error = GetLastError();
      return(error == 0 || error == 5019 || error == 5022);
   }
   const int file = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
      return(false);
   const string line = FileReadString(file);
   FileClose(file);
   const int split = StringFind(line, ":");
   if(split <= 0 || StringSubstr(line, 0, split) != StringSubstr(line, split + 1))
      return(false);
   const string id = StringSubstr(line, 0, split);
   token = StringToDouble(id);
   return(token > 0.0 && DoubleToString(token, 0) == id &&
          (uint)((ulong)token & 65535) == group);
}

// Initialize persistent variables under a terminal-local temporary mutex.
bool CRT_OteGateInit(const string name, const bool wait = true)
{
   const string init = name + ".I";
   if(!GlobalVariableCheck(init) && !GlobalVariableTemp(init) && !GlobalVariableCheck(init))
      return(false);
   bool locked = false;
   for(int attempt = 0; attempt < (wait ? 1000 : 1) && !locked; attempt++)
   {
      locked = GlobalVariableSetOnCondition(init, 1.0, 0.0);
      if(!locked && wait)
         Sleep(1);
   }
   if(!locked)
      return(false);
   const string suffixes[] = {"", ".S", ".R", ".O0", ".O1", ".D0", ".D1", ".F"};
   bool ok = true;
   for(int i = 0; i < ArraySize(suffixes); i++)
   {
      const string key = name + suffixes[i];
      if(!GlobalVariableCheck(key))
      {
         double value = 0.0;
         if(i == 0)
         {
            const uint group = CRT_OteGateNameGroup(name);
            const string active = CRT_OteGateDiscardPath("_group_" + IntegerToString((long)group),
                                                         PERIOD_M1, 1) + ".active";
            if(FileIsExist(active))
            {
               const int file = FileOpen(active, FILE_READ | FILE_TXT | FILE_ANSI);
               if(file == INVALID_HANDLE)
                  ok = false;
               else
               {
                  const string line = FileReadString(file);
                  FileClose(file);
                  const int split = StringFind(line, ":");
                  if(split <= 0 ||
                     StringSubstr(line, 0, split) != StringSubstr(line, split + 1))
                     ok = false;
                  else
                  {
                     const string id = StringSubstr(line, 0, split);
                     value = StringToDouble(id);
                     if(value <= 0.0 || DoubleToString(value, 0) != id ||
                        (uint)((ulong)value & 65535) != group)
                        ok = false;
                  }
               }
            }
         }
         if(ok && GlobalVariableSet(key, value) == 0)
            ok = false;
      }
   }
   if(FileIsExist(CRT_OteGateFailurePath(name)) &&
      GlobalVariableSet(name + ".F", 1.0) == 0)
      ok = false;
   GlobalVariablesFlush();
   GlobalVariableSetOnCondition(init, 0.0, 1.0);
   return(ok);
}

bool CRT_OteGateCoordinatorEnter(const string name, const bool wait = true)
{
   const string key = name + ".C";
   if(GlobalVariableCheck(key) || GlobalVariableTemp(key) || GlobalVariableCheck(key))
      for(int i = 0; i < (wait ? 1000 : 1); i++)
      {
         if(GlobalVariableSetOnCondition(key, 1.0, 0.0))
            return(true);
         if(wait)
            Sleep(1);
      }
   if(!wait)
      return(false);
   CRT_OteGateSetFailure(name);
   Print("CRT OTE gate: coordinator unavailable; group locked for manual reconciliation.");
   return(false);
}

void CRT_OteGateCoordinatorLeave(const string name)
{
   GlobalVariableSetOnCondition(name + ".C", 0.0, 1.0);
}

// Caller holds the short coordinator lock.
bool CRT_OteGateCurrentOwner(const string name, const uint group, double &current)
{
   if(!GlobalVariableGet(name, current))
      return(false);
   bool activePresent = false;
   double activeToken = 0.0;
   if(!CRT_OteGateReadActive(group, activePresent, activeToken) ||
      (activePresent && current != 0.0 && current != activeToken))
   {
      CRT_OteGateSetFailure(name);
      Print("CRT OTE gate: inconsistent active request; group locked for reconciliation.");
      return(false);
   }
   if(activePresent && current == 0.0)
   {
      if(!GlobalVariableSetOnCondition(name, activeToken, 0.0))
      {
         CRT_OteGateSetFailure(name);
         return(false);
      }
      current = activeToken;
      GlobalVariablesFlush();
   }
   return(true);
}

bool CRT_OteGateMaintenanceOwner(const double token, bool &maintenance)
{
   ResetLastError();
   maintenance = FileIsExist(CRT_OteGateRequestPath(token) + ".maintenance");
   if(maintenance)
      return(true);
   const int error = GetLastError();
   return(error == 0 || error == 5019 || error == 5022);
}

// Caller holds the coordinator; reserve a never-reused account/group token.
bool CRT_OteGateAllocateToken(const string name, const uint group, double &token)
{
   token = 0.0;
   double sequence = 0.0;
   if(!GlobalVariableGet(name + ".S", sequence) ||
      sequence >= 137438953471.0)
      return(false);
   double next = MathMax(sequence + 1.0, (double)TimeLocal() * 32.0);
   bool available = false;
   for(int i = 0; i < 10000 && next <= 137438953471.0; i++, next++)
   {
      const string request = CRT_OteGateRequestPath(next * 65536.0 + group);
      const string suffixes[] = {"", ".maintenance", ".yes", ".no", ".tickets"};
      bool used = false;
      for(int j = 0; j < ArraySize(suffixes); j++)
      {
         ResetLastError();
         const bool found = FileIsExist(request + suffixes[j]);
         const int error = GetLastError();
         if(!found && error != 0 && error != 5019 && error != 5022)
            return(false);
         if(found)
         {
            used = true;
            break;
         }
      }
      if(!used)
      {
         available = true;
         break;
      }
   }
   if(!available || next > 137438953471.0 ||
      !GlobalVariableSetOnCondition(name + ".S", next, sequence))
      return(false);
   token = next * 65536.0 + group;
   return(true);
}

void CRT_OteGateUnlock(const double token, const bool wait = true)
{
   if(token == 0.0)
      return;
   const string name = CRT_OteGateTokenName(token);
   if(!CRT_OteGateCoordinatorEnter(name, wait))
      return;
   double owner = 0.0;
   if(GlobalVariableGet(name, owner) && owner == token)
   {
      const string active = CRT_OteGateActivePath(token);
      if(FileIsExist(active) && !FileDelete(active))
         Print("CRT OTE gate: cannot remove settled request marker; group remains locked.");
      else if(GlobalVariableSetOnCondition(name, 0.0, token))
         GlobalVariablesFlush();
   }
   CRT_OteGateCoordinatorLeave(name);
}

// Serialize opposing outcomes so an uncertain observation cannot replace a fill.
bool CRT_OteGateRecordOutcome(const double token, const bool filled, const bool wait = true)
{
   const string name = CRT_OteGateTokenName(token);
   if(token <= 0.0 || !CRT_OteGateCoordinatorEnter(name, wait))
      return(false);
   double owner = 0.0;
   const string path = CRT_OteGateRequestPath(token);
   bool ok = GlobalVariableGet(name, owner) && owner == token;
   ResetLastError();
   const bool opposite = FileIsExist(path + (filled ? ".no" : ".yes"));
   const int error = GetLastError();
   if(!opposite && error != 0 && error != 5019 && error != 5022)
      ok = false;
   if(opposite)
      ok = false;
   if(ok)
      ok = CRT_OteGateTouch(path + (filled ? ".yes" : ".no"));
   CRT_OteGateCoordinatorLeave(name);
   if(!ok)
      Print("CRT OTE gate: conflicting or unavailable request outcome; lock retained.");
   return(ok);
}

// Used before sending, e.g. when the same leg was found after locking.
void CRT_OteGateRelease(const double token)
{
   if(token == 0.0)
      return;
   if(!CRT_OteGateRecordOutcome(token, false))
   {
      Print("CRT OTE gate: cannot persist unsent request outcome; lock retained.");
      return;
   }
   CRT_OteGateUnlock(token);
}

bool CRT_OteGateSetTicket(const string name, const string kind, const ulong ticket)
{
   return(GlobalVariableSet(name + kind + "0", (double)(uint)ticket) != 0 &&
          GlobalVariableSet(name + kind + "1", (double)(uint)(ticket >> 32)) != 0);
}

bool CRT_OteGateGetTicket(const string name, const string kind, ulong &ticket)
{
   double low = 0.0, high = 0.0;
   if(!GlobalVariableGet(name + kind + "0", low) ||
      !GlobalVariableGet(name + kind + "1", high))
      return(false);
   ticket = ((ulong)(uint)high << 32) | (ulong)(uint)low;
   return(true);
}

bool CRT_OteGateStoreTickets(const double token, const ulong order, const ulong deal)
{
   const string path = CRT_OteGateRequestPath(token) + ".tickets";
   const int file = FileOpen(path, FILE_WRITE | FILE_CSV | FILE_UNICODE);
   if(file == INVALID_HANDLE)
      return(false);
   const string a = IntegerToString((long)(uint)order);
   const string b = IntegerToString((long)(uint)(order >> 32));
   const string c = IntegerToString((long)(uint)deal);
   const string d = IntegerToString((long)(uint)(deal >> 32));
   const string signature = DoubleToString(token, 0) + "|" + a + "|" + b + "|" + c + "|" + d;
   ResetLastError();
   const uint written = FileWrite(file, a, b, c, d, signature);
   FileFlush(file);
   const int error = GetLastError();
   FileClose(file);
   return(written > 0 && error == 0);
}

bool CRT_OteGateReadTickets(const double token, ulong &order, ulong &deal)
{
   const int file = FileOpen(CRT_OteGateRequestPath(token) + ".tickets",
                             FILE_READ | FILE_CSV | FILE_UNICODE);
   if(file == INVALID_HANDLE)
      return(false);
   const string a = FileReadString(file), b = FileReadString(file);
   const string c = FileReadString(file), d = FileReadString(file);
   const string signature = FileReadString(file);
   FileClose(file);
   if(a == "" || b == "" || c == "" || d == "" ||
      signature != DoubleToString(token, 0) + "|" + a + "|" + b + "|" + c + "|" + d)
      return(false);
   order = ((ulong)(uint)StringToInteger(b) << 32) | (ulong)(uint)StringToInteger(a);
   deal = ((ulong)(uint)StringToInteger(d) << 32) | (ulong)(uint)StringToInteger(c);
   return(true);
}

bool CRT_OteGatePositionClosed(const long positionId)
{
   if(positionId <= 0 || !HistorySelectByPosition((ulong)positionId))
      return(false);
   double opened = 0.0, closed = 0.0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         return(false);
      const long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      const double volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
      if(entry == DEAL_ENTRY_IN)
         opened += volume;
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
         closed += volume;
      else if(entry == DEAL_ENTRY_INOUT)
         return(false);
   }
   return(opened > 0.0 && closed >= opened);
}

struct CRT_OteGateZeroFillEvidence
{
   bool historyComplete;
   bool orderPresent;
   bool identityMatches;
   long state;
   long type;
   long positionId;
   double initialVolume;
   double currentVolume;
   ulong reportedDeal;
   int matchingDeals;
};

bool CRT_OteGateZeroFillProven(const CRT_OteGateZeroFillEvidence &evidence)
{
   return(evidence.historyComplete && evidence.orderPresent && evidence.identityMatches &&
          (evidence.state == ORDER_STATE_CANCELED ||
           evidence.state == ORDER_STATE_EXPIRED ||
           evidence.state == ORDER_STATE_REJECTED) &&
          (evidence.type == ORDER_TYPE_BUY_LIMIT || evidence.type == ORDER_TYPE_SELL_LIMIT) &&
          evidence.positionId == 0 && evidence.reportedDeal == 0 &&
          MathIsValidNumber(evidence.initialVolume) &&
          MathIsValidNumber(evidence.currentVolume) &&
          evidence.initialVolume > 0.0 && evidence.currentVolume == evidence.initialVolume &&
          evidence.matchingDeals == 0);
}

bool CRT_OteGateZeroFillIdentityMatches(const string requestedSymbol,
                                        const ENUM_TIMEFRAMES tf,
                                        const datetime confirmation,
                                        const string orderSymbol, const string comment,
                                        const long magic, const long setup,
                                        const long done, const datetime until)
{
   return(requestedSymbol != "" && orderSymbol == requestedSymbol &&
          CRT_OteGateMagic(magic) && CRT_OteGateSameSetup(comment, tf, confirmation) &&
          confirmation > 0 && setup >= (long)confirmation && done >= setup &&
          done <= (long)until + 60);
}

// Require the broker's complete selected history to contain the exact order,
// with no associated deals and an unchanged unexecuted volume.
bool CRT_OteGateCollectZeroFill(const double token, const ulong order, const ulong deal,
                                CRT_OteGateZeroFillEvidence &evidence)
{
   ZeroMemory(evidence);
   evidence.reportedDeal = deal;
   if(order == 0 || deal != 0 ||
      (!(bool)MQLInfoInteger(MQL_TESTER) &&
       !(bool)TerminalInfoInteger(TERMINAL_CONNECTED)))
      return(false);
   string requestSymbol = "";
   ENUM_TIMEFRAMES tf = PERIOD_CURRENT;
   datetime confirmation = 0;
   if(!CRT_OteGateReadRequest(token, requestSymbol, tf, confirmation))
      return(false);
   const datetime current = TimeCurrent();
   const datetime server = TimeTradeServer();
   const datetime until = (datetime)MathMax((double)current, (double)server);
   if(until <= 0 || until < confirmation || !HistorySelect(0, until + 60))
      return(false);
   const int orderCount = HistoryOrdersTotal();
   for(int i = 0; i < orderCount; i++)
   {
      const ulong item = HistoryOrderGetTicket(i);
      if(item == 0)
         return(false);
      if(item == order)
         evidence.orderPresent = true;
   }
   if(!evidence.orderPresent)
      return(false);
   string symbol = "", comment = "";
   long magic = 0, setup = 0, done = 0;
   if(!HistoryOrderGetString(order, ORDER_SYMBOL, symbol) ||
      !HistoryOrderGetString(order, ORDER_COMMENT, comment) ||
      !HistoryOrderGetInteger(order, ORDER_MAGIC, magic) ||
      !HistoryOrderGetInteger(order, ORDER_STATE, evidence.state) ||
      !HistoryOrderGetInteger(order, ORDER_TYPE, evidence.type) ||
      !HistoryOrderGetInteger(order, ORDER_POSITION_ID, evidence.positionId) ||
      !HistoryOrderGetInteger(order, ORDER_TIME_SETUP, setup) ||
      !HistoryOrderGetInteger(order, ORDER_TIME_DONE, done) ||
      !HistoryOrderGetDouble(order, ORDER_VOLUME_INITIAL, evidence.initialVolume) ||
      !HistoryOrderGetDouble(order, ORDER_VOLUME_CURRENT, evidence.currentVolume))
      return(false);
   evidence.identityMatches = CRT_OteGateZeroFillIdentityMatches(requestSymbol, tf, confirmation,
                                                                  symbol, comment, magic,
                                                                  setup, done, until);
   const int dealCount = HistoryDealsTotal();
   for(int i = 0; i < dealCount; i++)
   {
      const ulong item = HistoryDealGetTicket(i);
      long dealOrder = 0;
      if(item == 0 || !HistoryDealGetInteger(item, DEAL_ORDER, dealOrder))
         return(false);
      if((ulong)dealOrder == order)
         evidence.matchingDeals++;
   }
   evidence.historyComplete = true;
   return(true);
}

bool CRT_OteGateSettleZeroFill(const double token,
                               const CRT_OteGateZeroFillEvidence &evidence,
                               const bool wait = true)
{
   if(!CRT_OteGateZeroFillProven(evidence) || !CRT_OteGateRecordOutcome(token, false, wait))
      return(false);
   CRT_OteGateUnlock(token, wait);
   return(true);
}

// Release only after a final order is represented by its own open position,
// or history proves its position was completely closed.
bool CRT_OteGateRecover(const string name, const double token, const bool wait = true)
{
   double ready = 0.0;
   ulong order = 0, deal = 0;
   if(token == 0.0)
      return(false);
   const bool inMemory = GlobalVariableGet(name + ".R", ready) && ready == token &&
                         CRT_OteGateGetTicket(name, ".O", order) &&
                         CRT_OteGateGetTicket(name, ".D", deal);
   if(!inMemory && !CRT_OteGateReadTickets(token, order, deal))
   {
      Print("CRT OTE gate: request outcome/tickets unknown after interruption; group remains locked. Reconcile manually.");
      return(false);
   }
   if(order == 0 && deal != 0 && HistoryDealSelect(deal))
      order = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
   if(order == 0)
   {
      Print("CRT OTE gate: request ticket unavailable; group remains locked. Reconcile manually.");
      return(false);
   }
   if(OrderSelect(order) || !HistoryOrderSelect(order))
      return(false);
   if(!CRT_OteGateOwned(HistoryOrderGetInteger(order, ORDER_MAGIC),
                        HistoryOrderGetString(order, ORDER_COMMENT)))
      return(false);
   const long state = HistoryOrderGetInteger(order, ORDER_STATE);
   if(state != ORDER_STATE_FILLED && state != ORDER_STATE_CANCELED &&
      state != ORDER_STATE_EXPIRED && state != ORDER_STATE_REJECTED)
      return(false);
   const long positionId = HistoryOrderGetInteger(order, ORDER_POSITION_ID);
   if(positionId == 0)
   {
      CRT_OteGateZeroFillEvidence evidence;
      if(CRT_OteGateCollectZeroFill(token, order, deal, evidence) &&
         CRT_OteGateSettleZeroFill(token, evidence, wait))
         return(true);
      Print("CRT OTE gate: zero-fill order history incomplete or ambiguous; group remains locked.");
      return(false);
   }
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         return(false);
      if(PositionGetInteger(POSITION_IDENTIFIER) == positionId)
      {
         if(!CRT_OteGateOwned(PositionGetInteger(POSITION_MAGIC),
                              PositionGetString(POSITION_COMMENT)))
            return(false);
         if(!CRT_OteGateRecordOutcome(token, true, wait))
            return(false);
         CRT_OteGateUnlock(token, wait);
         return(true);
      }
   }
   if(!CRT_OteGatePositionClosed(positionId))
      return(false);
   if(!CRT_OteGateRecordOutcome(token, true, wait))
      return(false);
   CRT_OteGateUnlock(token, wait);
   return(true);
}

// Maintenance shares the senders' group lock but never creates an order outcome.
bool CRT_OteGateMaintenanceAcquire(const string symbol, double &token)
{
   token = 0.0;
   if(symbol == "" || !CRT_OteGateLegacyClear())
      return(false);
   const uint group = CRT_OteGateGroup(symbol);
   const string name = CRT_OteGateMutexName(group);
   if(!CRT_OteGateInit(name))
   {
      CRT_OteGateSetFailure(name);
      Print("CRT OTE gate: maintenance initialization failed; group locked for reconciliation.");
      return(false);
   }
   if(!CRT_OteGateCoordinatorEnter(name))
      return(false);
   double failure = 0.0, current = 0.0;
   if(!GlobalVariableGet(name + ".F", failure) || failure != 0.0 ||
      !CRT_OteGateCurrentOwner(name, group, current))
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance cannot inspect group; reconciliation required.");
      return(false);
   }
   if(current != 0.0)
   {
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   double proposed = 0.0;
   if(!CRT_OteGateAllocateToken(name, group, proposed))
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance token allocation failed.");
      return(false);
   }
   if(!CRT_OteGateTouch(CRT_OteGateRequestPath(proposed) + ".maintenance"))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: cannot persist maintenance identity; group locked.");
      return(false);
   }
   if(!GlobalVariableSetOnCondition(name, proposed, 0.0) ||
      !CRT_OteGateStoreActive(proposed))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: cannot persist maintenance ownership; group locked.");
      return(false);
   }
   GlobalVariablesFlush();
   token = proposed;
   CRT_OteGateCoordinatorLeave(name);
   return(true);
}

bool CRT_OteGateMaintenanceRelease(const double token)
{
   if(token <= 0.0)
      return(false);
   const string name = CRT_OteGateTokenName(token);
   if(!CRT_OteGateCoordinatorEnter(name))
      return(false);
   bool maintenance = false, present = false;
   double current = 0.0, active = 0.0;
   const uint group = (uint)((ulong)token & 65535);
   if(!CRT_OteGateMaintenanceOwner(token, maintenance) ||
      !GlobalVariableGet(name, current))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance ownership cannot be read; group locked.");
      return(false);
   }
   if(!maintenance || current != token)
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance release refused; ownership is not verified.");
      return(false);
   }
   if(!CRT_OteGateReadActive(group, present, active) || !present || active != token)
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance active marker inconsistent; group locked.");
      return(false);
   }
   if(!FileDelete(CRT_OteGateActivePath(token)) ||
      !GlobalVariableSetOnCondition(name, 0.0, token))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: maintenance release failed; group locked for reconciliation.");
      return(false);
   }
   GlobalVariablesFlush();
   CRT_OteGateCoordinatorLeave(name);
   return(true);
}

// Poll without becoming a contender. Never recover a maintenance owner.
bool CRT_OteGatePoll(const string symbol)
{
   if(symbol == "" || !CRT_OteGateLegacyClear())
      return(false);
   const uint group = CRT_OteGateGroup(symbol);
   const string name = CRT_OteGateMutexName(group);
   if(!CRT_OteGateInit(name, false))
      return(false);
   if(!CRT_OteGateCoordinatorEnter(name, false))
      return(false);
   double failure = 0.0, current = 0.0;
   if(!GlobalVariableGet(name + ".F", failure) || failure != 0.0 ||
      !CRT_OteGateCurrentOwner(name, group, current))
   {
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   bool maintenance = false;
   if(current != 0.0 && !CRT_OteGateMaintenanceOwner(current, maintenance))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: polling cannot identify owner; group locked.");
      return(false);
   }
   CRT_OteGateCoordinatorLeave(name);
   if(current == 0.0)
      return(true);
   if(maintenance || !CRT_OteGateRecover(name, current, false))
      return(false);
   double remaining = 0.0;
   return(GlobalVariableGet(name, remaining) && remaining == 0.0);
}

// Hold this mutex over both the final account scan and the synchronous send.
bool CRT_OteGateAcquire(const string symbol, const ENUM_TIMEFRAMES tf,
                        const datetime confirmation, double &token)
{
   token = 0.0;
   if(!CRT_OteGateHedging() || !CRT_OteGateLegacyClear() || symbol == "" ||
      tf == PERIOD_CURRENT || confirmation <= 0)
      return(false);
   const uint group = CRT_OteGateGroup(symbol);
   const string name = CRT_OteGateMutexName(group);
   double observed = 0.0;
   GlobalVariableGet(name, observed);
   if(!CRT_OteGateInit(name))
   {
      CRT_OteGateSetFailure(name);
      Print("CRT OTE gate: initialization contention; group locked for manual reconciliation.");
      return(false);
   }
   if(!CRT_OteGateCoordinatorEnter(name))
      return(false);
   double failure = 0.0;
   if(!GlobalVariableGet(name + ".F", failure) || failure != 0.0)
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: contender persistence failure; group locked for manual reconciliation.");
      return(false);
   }
   double current = 0.0;
   if(!CRT_OteGateCurrentOwner(name, group, current))
   {
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   if(observed != 0.0 || current != 0.0)
   {
      bool observedMaintenance = false, currentMaintenance = false;
      if((observed != 0.0 &&
          !CRT_OteGateMaintenanceOwner(observed, observedMaintenance)) ||
         (current != 0.0 &&
          !CRT_OteGateMaintenanceOwner(current, currentMaintenance)))
      {
         CRT_OteGateSetFailure(name);
         CRT_OteGateCoordinatorLeave(name);
         Print("CRT OTE gate: cannot identify group owner; entries blocked.");
         return(false);
      }
      bool saved = true;
      if(observed != 0.0 && !observedMaintenance)
         saved = CRT_OteGateRememberContender(symbol, tf, confirmation, observed);
      if(saved && current != 0.0 && current != observed && !currentMaintenance)
         saved = CRT_OteGateRememberContender(symbol, tf, confirmation, current);
      if(!saved)
      {
         CRT_OteGateSetFailure(name);
         CRT_OteGateCoordinatorLeave(name);
         return(false);
      }
      CRT_OteGateCoordinatorLeave(name);
      if(current != 0.0 && !currentMaintenance)
         CRT_OteGateRecover(name, current);
      return(false);
   }
   if(!CRT_OteGateResolveContenders(symbol, tf, confirmation))
   {
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   double proposed = 0.0;
   if(!CRT_OteGateAllocateToken(name, group, proposed))
   {
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   if(!GlobalVariableSetOnCondition(name, proposed, 0.0))
   {
      CRT_OteGateSetFailure(name);
      CRT_OteGateCoordinatorLeave(name);
      return(false);
   }
   if(GlobalVariableSet(name + ".R", 0.0) == 0)
   {
      CRT_OteGateCoordinatorLeave(name);
      CRT_OteGateRelease(proposed);
      return(false);
   }
   GlobalVariablesFlush();
   token = proposed;
   if(!CRT_OteGateWriteRequest(token, symbol, tf, confirmation))
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: request identity unavailable; group locked for reconciliation.");
      token = 0.0;
      return(false);
   }
   if(!CRT_OteGateStoreActive(token))
   {
      CRT_OteGateCoordinatorLeave(name);
      Print("CRT OTE gate: cannot persist active request; group locked for reconciliation.");
      token = 0.0;
      return(false);
   }
   GlobalVariablesFlush();
   CRT_OteGateCoordinatorLeave(name);
   bool discarded = true;
   if(!CRT_OteGateIsDiscarded(symbol, tf, confirmation, discarded))
   {
      Print("CRT OTE gate: storage check failed; entries remain locked. Reconcile manually.");
      token = 0.0;
      return(false);
   }
   if(discarded)
   {
      CRT_OteGateRelease(token);
      token = 0.0;
      return(false);
   }
   bool blocked = true;
   if(!CRT_OteGateCheck(symbol, tf, confirmation, blocked))
   {
      CRT_OteGateRelease(token);
      token = 0.0;
      return(false);
   }
   if(blocked)
   {
      if(!CRT_OteGateDiscard(symbol, tf, confirmation))
      {
         Print("CRT OTE gate: losing setup could not be persisted; entries remain locked. Reconcile manually.");
         token = 0.0;
         return(false);
      }
      Print("CRT OTE correlation loser: ", symbol, " ",
            EnumToString(tf), " blocked by an open same-symbol or listed correlated setup");
      CRT_OteGateRelease(token);
      token = 0.0;
      return(false);
   }
   return(true);
}

// Persist accepted requests until subsequent scans can prove they settled.
void CRT_OteGateFinish(const double token, const bool accepted,
                       const ulong order, const ulong deal)
{
   if(token == 0.0)
      return;
   if(!accepted && order == 0 && deal == 0)
   {
      CRT_OteGateRelease(token);
      return;
   }
   const string name = CRT_OteGateTokenName(token);
   double owner = 0.0;
   if(!GlobalVariableGet(name, owner) || owner != token)
      return;
   if(!CRT_OteGateStoreTickets(token, order, deal) ||
      !CRT_OteGateSetTicket(name, ".O", order) ||
      !CRT_OteGateSetTicket(name, ".D", deal) ||
      GlobalVariableSet(name + ".R", token) == 0)
   {
      Print("CRT OTE gate: cannot persist accepted order; entries remain locked. Reconcile manually.");
      return;
   }
   GlobalVariablesFlush();
   if(!CRT_OteGateRecover(name, token))
      Print("CRT OTE gate: accepted order not yet settled; entries remain locked and will be rechecked on later attempts.");
}

// Prefer this overload: DONE/PARTIAL are definitive fills; PLACED and transport
// errors remain uncertain until order/deal history proves the outcome.
void CRT_OteGateFinishResult(const double token, const uint retcode,
                             const ulong order, const ulong deal)
{
   if(token == 0.0)
      return;
   const bool filled = retcode == TRADE_RETCODE_DONE ||
                       retcode == TRADE_RETCODE_DONE_PARTIAL;
   const bool uncertain = retcode == TRADE_RETCODE_PLACED || retcode == 0 ||
                          retcode == TRADE_RETCODE_TIMEOUT ||
                          retcode == TRADE_RETCODE_CONNECTION ||
                          retcode == TRADE_RETCODE_ERROR;
   if(filled && !CRT_OteGateRecordOutcome(token, true))
   {
      Print("CRT OTE gate: cannot persist fill outcome; group locked for reconciliation.");
      return;
   }
   CRT_OteGateFinish(token, filled || uncertain, order, deal);
}

#endif
