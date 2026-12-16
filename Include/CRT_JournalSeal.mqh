#ifndef CRT_JOURNAL_SEAL_MQH
#define CRT_JOURNAL_SEAL_MQH

#include "CRT_JournalBroker.mqh"

// Terminal-local storage is shared by charts but isolated from other terminals.
// The caller must coordinate every sender, including any other terminal.
string CRT_JournalSealPath(const string symbol, const ENUM_TIMEFRAMES tf,
                           const datetime confirmation, const long magic)
{
   const string account = CRT_JournalAccountKey();
   if(account == "" || symbol == "" || tf == PERIOD_CURRENT ||
      confirmation <= 0 || magic <= 0)
      return("");
   return("CRT_JournalSeals\\" + (MQLInfoInteger(MQL_TESTER) ? "Tester\\" : "Live\\") +
          account + "\\" + CRT_JournalHex(symbol) + "_" +
          IntegerToString((int)tf) + "_" + IntegerToString((long)confirmation) + ".seal");
}

string CRT_JournalSealRecord(const string symbol, const ENUM_TIMEFRAMES tf,
                             const datetime confirmation, const long magic,
                             const SCRTJournalSnapshot &s)
{
   long login = 0;
   string server = "";
   if(!CRT_JournalAccountIdentity(login, server))
      return("");
   string record = "CRTJS1|" + IntegerToString(login) +
                   "|" + CRT_JournalHex(server) +
                   "|" + CRT_JournalHex(symbol) + "|" + IntegerToString((int)tf) +
                   "|" + IntegerToString((long)confirmation) + "|" + IntegerToString(magic);
   for(int i = 0; i < 2; i++)
   {
      record += "|" + IntegerToString((long)s.positionId[i]) +
                "|" + IntegerToString((long)s.entryOrder[i]) +
                "|" + (s.leg[i].invalid ? "1" : "0") +
                "|" + DoubleToString(s.leg[i].entryVolume, 16) +
                "|" + DoubleToString(s.leg[i].entryValue, 16) +
                "|" + DoubleToString(s.leg[i].initialStop, 16) +
                "|" + IntegerToString(s.leg[i].direction) +
                "|" + DoubleToString(s.filledVolume[i], 16) +
                "|" + DoubleToString(s.filledValue[i], 16) +
                "|" + IntegerToString(s.entryDirection[i]);
   }
   return(record + "|END");
}

// 1 = valid seal, 0 = definitely absent, -1 = unknown or corrupt. A caller
// deciding whether to send must treat -1 as blocked, never as absent.
int CRT_JournalSealRead(const string symbol, const ENUM_TIMEFRAMES tf,
                        const datetime confirmation, const long magic, string &record)
{
   record = "";
   const string path = CRT_JournalSealPath(symbol, tf, confirmation, magic);
   if(path == "")
      return(-1);
   ResetLastError();
   if(!FileIsExist(path))
   {
      const int error = GetLastError();
      return(error == 0 || error == 5019 || error == 5022 ? 0 : -1);
   }
   const int file = FileOpen(path, FILE_READ | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
      return(-1);
   ResetLastError();
   const string text = FileReadString(file);
   const int error = GetLastError();
   const bool ending = FileIsEnding(file);
   FileClose(file);
   if(error != 0 || !ending)
      return(-1);
   long login = 0;
   string server = "";
   if(!CRT_JournalAccountIdentity(login, server))
      return(-1);
   string fields[];
   if(StringSplit(text, '|', fields) != 28 || fields[0] != "CRTJS1" ||
      fields[1] != IntegerToString(login) ||
      fields[2] != CRT_JournalHex(server) ||
      fields[3] != CRT_JournalHex(symbol) ||
      fields[4] != IntegerToString((int)tf) ||
      fields[5] != IntegerToString((long)confirmation) ||
      fields[6] != IntegerToString(magic) || fields[27] != "END")
      return(-1);
   record = text;
   return(1);
}

// Entry gate API: invoke under the SAME cross-chart exclusion used by every
// sender, immediately before sending. On false OR sealed=true, do not send.
bool CRT_JournalSealReadState(const string symbol, const ENUM_TIMEFRAMES tf,
                              const datetime confirmation, const long magic,
                              bool &sealed)
{
   sealed = true;
   string record = "";
   const int state = CRT_JournalSealRead(symbol, tf, confirmation, magic, record);
   if(state < 0)
      return(false);
   sealed = (state == 1);
   return(true);
}

// Caller MUST hold the same exclusive entry gate, have drained every accepted
// or uncertain request, and permanently prohibit ALL future sends for this
// setup under that gate. Every sender must already use SealReadState under the
// gate; otherwise this function must not be called. IDs must be broker position
// identifiers, not tickets, virtual retests, or entry-manager "taken" flags.
// If this fails, keep the setup fenced and retry; never infer a successful seal.
bool CRT_JournalSealSetupUnderExclusiveGate(const string symbol, const ENUM_TIMEFRAMES tf,
                                            const datetime confirmation, const long magic,
                                            const bool everySenderFenced,
                                            const bool noRequestInFlight,
                                            const ulong ote1PositionId,
                                            const ulong ote2PositionId,
                                            const string observedRecord = "")
{
   const string path = CRT_JournalSealPath(symbol, tf, confirmation, magic);
   if(!everySenderFenced || !noRequestInFlight || path == "" ||
      (ote1PositionId == 0 && ote2PositionId == 0) ||
      (ote1PositionId != 0 && ote1PositionId == ote2PositionId))
      return(false);
   SCRTJournalSnapshot s;
   CRT_JournalInspect(symbol, (int)tf, confirmation, magic, s);
   if(!s.historyReady || s.ambiguous || s.pending || s.running[0] || s.running[1] ||
      s.lastExitTime < confirmation ||
      s.positionId[0] != ote1PositionId || s.positionId[1] != ote2PositionId ||
      s.activated[0] != (ote1PositionId != 0) || s.activated[1] != (ote2PositionId != 0) ||
      (ote1PositionId != 0 && s.entryOrder[0] == 0) ||
      (ote2PositionId != 0 && s.entryOrder[1] == 0))
      return(false);
   for(int i = 0; i < 2; i++)
   {
      if(!s.activated[i])
         continue;
      const double tolerance = MathMax(1e-10, s.filledVolume[i] * 1e-8);
      if(s.filledVolume[i] <= 0.0 ||
         MathAbs(s.filledVolume[i] - s.leg[i].exitVolume) > tolerance)
         return(false);
   }
   const string expected = CRT_JournalSealRecord(symbol, tf, confirmation, magic, s);
   if(observedRecord != "" && observedRecord != expected)
      return(false);
   string existing = "";
   const int state = CRT_JournalSealRead(symbol, tf, confirmation, magic, existing);
   if(state == 1)
      return(existing == expected);
   if(state != 0)
      return(false);

   const int file = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(file == INVALID_HANDLE)
      return(false);
   if(FileSize(file) != 0)
   {
      FileClose(file);
      return(false);
   }
   ResetLastError();
   const uint written = FileWriteString(file, expected + "\r\n");
   const int writeError = GetLastError();
   ResetLastError();
   FileFlush(file);
   const int flushError = GetLastError();
   FileClose(file);
   if(written == 0 || writeError != 0 || flushError != 0)
      return(false); // Leave any partial record in place: it blocks entries.
   existing = "";
   return(CRT_JournalSealRead(symbol, tf, confirmation, magic, existing) == 1 &&
          existing == expected);
}

#endif
