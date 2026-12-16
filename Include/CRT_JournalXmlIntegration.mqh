#ifndef CRT_JOURNAL_XML_INTEGRATION_MQH
#define CRT_JOURNAL_XML_INTEGRATION_MQH

#include "CRT_JournalAutoSeal.mqh"

bool CRT_XmlBrokerEvidenceMatches(const int idx, const SCRTJournalSnapshot &s)
{
   const int mask = g_crtXml[idx].brokerMask;
   if(!g_crtXml[idx].brokerEvidenceKnown)
      return(false);
   if((mask & 1) != 0 &&
      (!s.activated[0] || g_crtXml[idx].brokerPos1 == 0 ||
       s.positionId[0] != g_crtXml[idx].brokerPos1 ||
       (g_crtXml[idx].brokerOrder1 != 0 && s.entryOrder[0] != g_crtXml[idx].brokerOrder1)))
      return(false);
   if((mask & 2) != 0 &&
      (!s.activated[1] || g_crtXml[idx].brokerPos2 == 0 ||
       s.positionId[1] != g_crtXml[idx].brokerPos2 ||
       (g_crtXml[idx].brokerOrder2 != 0 && s.entryOrder[1] != g_crtXml[idx].brokerOrder2)))
      return(false);
   return(true);
}

void CRT_XmlBrokerRememberEvidence(const int idx, const SCRTJournalSnapshot &s)
{
   if(!g_crtXml[idx].brokerEvidenceKnown || s.ambiguous)
      return;
   if(s.activated[0])
   {
      if(s.positionId[0] == 0)
         g_crtXml[idx].brokerEvidenceKnown = false;
      else
      {
         g_crtXml[idx].brokerPos1 = s.positionId[0];
         if(s.entryOrder[0] != 0) g_crtXml[idx].brokerOrder1 = s.entryOrder[0];
      }
   }
   if(s.activated[1])
   {
      if(s.positionId[1] == 0)
         g_crtXml[idx].brokerEvidenceKnown = false;
      else
      {
         g_crtXml[idx].brokerPos2 = s.positionId[1];
         if(s.entryOrder[1] != 0) g_crtXml[idx].brokerOrder2 = s.entryOrder[1];
      }
   }
}

// Called only by the journal writer; other charts cannot mutate its memory.
bool CRT_XmlBrokerRefreshOne(const int idx)
{
   if(idx < 0 || idx >= g_crtXmlCount || !g_crtXml[idx].used)
      return(false);
   const bool wasLive = CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome);
   if(!wasLive && g_crtXml[idx].brokerAccount == "")
      return(false);
   const string account = CRT_JournalAccountKey();
   if(g_crtXml[idx].brokerAccount != "" &&
      g_crtXml[idx].brokerAccount != account)
      return(false); // A FILE_COMMON journal can contain another account's rows.

   string pair = "";
   int tf = 0;
   datetime confirmation = 0;
   SCRTJournalSnapshot s;
   CRT_JournalSnapshotInit(s);
   const bool identity = CRT_JournalIdentity(g_crtXml[idx].id, pair, tf, confirmation);
   const bool managed = g_crtXml[idx].brokerAccount != "";
   string symbol = g_crtXml[idx].brokerSymbol;
   if(!managed)
      symbol = pair + CRT_ChartSymbolSuffix();
   if(identity && symbol != "" && account != "" &&
      SymbolInfoInteger(symbol, SYMBOL_EXIST))
   {
      CRT_JournalInspect(symbol, tf, confirmation, CRT_TRADE_MAGIC, s);
      if(managed && !CRT_XmlBrokerEvidenceMatches(idx, s))
         s.ambiguous = true;
      if(managed)
      {
         CRT_XmlBrokerRememberEvidence(idx, s);
         if(!g_crtXml[idx].brokerEvidenceKnown)
            s.ambiguous = true;
      }
      const bool fenced = (bool)MQLInfoInteger(MQL_TESTER) || InpCrtJournalAutoSealExclusive;
      if(managed && CRT_JournalTryAutoSeal(symbol, (ENUM_TIMEFRAMES)tf, confirmation,
                                           CRT_TRADE_MAGIC, fenced, s))
      {
         CRT_JournalInspect(symbol, tf, confirmation, CRT_TRADE_MAGIC, s);
         if(!CRT_XmlBrokerEvidenceMatches(idx, s))
            s.ambiguous = true;
      }
   }
   else
      s.ambiguous = true;

   const int observed = (s.activated[0] ? 1 : 0) | (s.activated[1] ? 2 : 0);
   const string oldComment = g_crtXml[idx].comment;
   const string oldOutcome = g_crtXml[idx].outcome;
   if(!managed)
   {
      // Old CSV rows have no account or exact-symbol identity. Never assign
      // their broker deals retroactively, even if a setup key happens to match.
      g_crtXml[idx].brokerUncertain = (observed != 0 || s.pending ||
                                        !s.historyReady || s.ambiguous);
      if(g_crtXml[idx].brokerUncertain &&
         StringFind(g_crtXml[idx].comment, " [broker attribution unavailable]") < 0)
         g_crtXml[idx].comment += " [broker attribution unavailable]";
      return(oldComment != g_crtXml[idx].comment);
   }

   const int oldMask = g_crtXml[idx].brokerMask;
   g_crtXml[idx].brokerMask |= observed;
   if((oldMask & ~observed) != 0)
      s.ambiguous = true;
   if((g_crtXml[idx].brokerMask & 1) != 0) s.activated[0] = true;
   if((g_crtXml[idx].brokerMask & 2) != 0) s.activated[1] = true;

   bool sealed = false;
   string sealRecord = "";
   if(identity && symbol != "" && account != "")
   {
      const int sealState = CRT_JournalSealRead(symbol, (ENUM_TIMEFRAMES)tf,
                                                confirmation, CRT_TRADE_MAGIC, sealRecord);
      if(sealState < 0)
         s.ambiguous = true;
      else if(sealState == 1)
      {
         sealed = s.historyReady && !s.ambiguous &&
                  sealRecord == CRT_JournalSealRecord(symbol, (ENUM_TIMEFRAMES)tf,
                                                       confirmation, CRT_TRADE_MAGIC, s);
         if(!sealed)
            s.ambiguous = true;
      }
   }
   bool finalized = sealed && !s.pending && !s.running[0] && !s.running[1] &&
                    (s.activated[0] || s.activated[1]) && s.lastExitTime > 0;
   for(int leg = 0; leg < 2 && finalized; leg++)
   {
      double rr = 0.0;
      if(s.activated[leg] && !CRT_JournalLegResult(s.leg[leg], false, rr))
         finalized = false;
   }
   g_crtXml[idx].brokerUncertain = (!s.historyReady || s.ambiguous || s.pending);
   if(finalized)
   {
      g_crtXml[idx].outcome = "Broker closed";
      g_crtXml[idx].closedTime = s.lastExitTime;
      g_crtXml[idx].hitTp = false;
      g_crtXml[idx].failed = false;
      if(wasLive)
      {
         g_crtXmlTotalClosed++;
         g_crtXmlClosedSinceSummary++;
      }
   }
   else if(!wasLive && (g_crtXml[idx].brokerMask != 0 || s.pending))
   {
      g_crtXml[idx].outcome = "open";
      g_crtXml[idx].closedTime = 0;
      g_crtXml[idx].hitTp = false;
      g_crtXml[idx].failed = false;
      if(g_crtXmlTotalClosed > 0) g_crtXmlTotalClosed--;
      if(g_crtXmlClosedSinceSummary > 0) g_crtXmlClosedSinceSummary--;
   }
   else if(wasLive && g_crtXml[idx].brokerMask != 0)
      g_crtXml[idx].outcome = "open";

   string base = CRT_JournalCommentBase(g_crtXml[idx].comment);
   const string prefix = "setup observation (not a broker result): ";
   if(g_crtXml[idx].brokerMask != 0 && StringFind(base, prefix) != 0)
      base = prefix + base;
   string description = "no broker fills observed";
   if(g_crtXml[idx].brokerMask != 0 || g_crtXml[idx].brokerUncertain)
      description = CRT_JournalDescribe(s, finalized);
   g_crtXml[idx].comment = base + " [CRT-BROKER-v2:" + account + ":" +
                           IntegerToString(g_crtXml[idx].brokerMask) + ":" +
                           CRT_JournalHex(symbol) + ":" +
                           (g_crtXml[idx].brokerEvidenceKnown ? "1" : "0") + ":" +
                           IntegerToString((long)g_crtXml[idx].brokerPos1) + ":" +
                           IntegerToString((long)g_crtXml[idx].brokerOrder1) + ":" +
                           IntegerToString((long)g_crtXml[idx].brokerPos2) + ":" +
                           IntegerToString((long)g_crtXml[idx].brokerOrder2) + ":" +
                           description + "]";
   return(oldComment != g_crtXml[idx].comment || oldOutcome != g_crtXml[idx].outcome);
}

void CRT_XmlBrokerRefreshAll()
{
   for(int i = 0; i < g_crtXmlCount; i++)
      if(CRT_XmlBrokerRefreshOne(i))
         CRT_XmlMirrorSheet(g_crtXml[i]);
}

#endif
