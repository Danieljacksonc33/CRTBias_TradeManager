//+------------------------------------------------------------------+
//| CRT_XmlLog.mqh — VPS journal CSV: bias / CISD / TP / fail         |
//| File: Terminal Common\Files\<InpCrtXmlFile> (FILE_COMMON)        |
//+------------------------------------------------------------------+
#ifndef CRT_XML_LOG_MQH
#define CRT_XML_LOG_MQH

#include "CRT_Types.mqh"
#include "CRT_JournalSeal.mqh"

string CRT_ChartSymbolSuffix();

input group "=== CRT CSV journal (VPS) ==="
input bool   InpCrtXmlLog    = true;                  // Write CRT_Bias_Journal.csv
input string InpCrtXmlFile   = "CRT_Bias_Journal.csv"; // Common\Files name (Excel)
input int    InpCrtXmlBatch  = 10;                    // Summary every N closed setups
input bool   InpCrtJournalSheet = true;               // Push rows to Google Sheet (view on PC)
input bool   InpCrtXmlVpsOnly = true;                 // ONLY VPS writes journal+sheet (PC never)
input bool   InpCrtJournalFresh = false;              // true = wipe journal once per terminal start
input bool   InpCrtJournalAutoSealExclusive = false;  // Confirm all OTE senders use this gate; other terminals fenced

#define CRT_XML_MAX 256
#define CRT_XML_OWNER_GV   "CRT_XML_OWNER_CHART"
#define CRT_XML_VER_GV     "CRT_XML_EA_VERSION"
#define CRT_XML_ATTACH_GV  "CRT_XML_ATTACH_WIPED"   // once per terminal session
#define CRT_XML_EA_VER     2.50                       // bump with #property version

struct SCRTXmlTrade
{
   string   id;
   string   pair;
   string   timeframe;
   string   bias;          // Buy / Sell (CRT side) — journal column "Side"
   string   structure;     // D1 Bias Bullish/Bearish/Waiting
   string   trend;         // H4 Ret Bias Bullish/Bearish/Waiting
   string   turtleSoup;    // Blue / Black — turtle-soup (liq sweep) candle colour
   datetime biasTime;
   double   crtHigh;
   double   crtLow;
   bool     cisd;          // CISD candle found
   string   cisdTf;        // M5 / M15 / … (journal "CISD" column)
   datetime cisdTime;
   bool     cisdConfirmed; // later close beyond CISD (internal)
   datetime cisdConfirmTime;
   string   keyLvl;        // FVG / S/R / O/C / … that formed the CRT
   string   comment;       // plain-English note (TP W/CISD, No CISD, …)
   bool     hitTp;         // TP1 or Full TP
   bool     failed;
   // open | TP Hit - NRR | BE -M1A-1:X,M1B-1:Y | SL Hit | …
   string   outcome;
   datetime closedTime;
   datetime entryTime;     // retest/fill time (broker) → EntryCST on sheet
   double   entryPrice;
   double   slPrice;
   string   brokerAccount;
   string   brokerSymbol;
   int      brokerMask;
   bool     brokerUncertain;
   bool     brokerEvidenceKnown;
   ulong    brokerPos1, brokerOrder1, brokerPos2, brokerOrder2;
   bool     used;
};

SCRTXmlTrade g_crtXml[];
int          g_crtXmlCount = 0;
int          g_crtXmlClosedSinceSummary = 0;
int          g_crtXmlTotalClosed = 0;
bool         g_crtXmlLoaded = false;
bool         g_crtXmlIsWriter = false;
string       g_crtXmlSummaries = "";
datetime     g_crtXmlLastHeartbeat = 0;
bool         g_crtXmlBrokerDirty = true;

string CRT_XmlTurtleSoupColour(const double open, const double close)
{
   // Turtle-soup candle colour: Blue = bullish, Black = bearish (flat = Blue).
   if(open <= 0.0 || close <= 0.0)
      return("");
   if(close >= open)
      return("Blue");
   return("Black");
}

string CRT_XmlUtcStamp(const datetime brokerTime)
{
   if(brokerTime <= 0)
      return("");
   const datetime utc = brokerTime - (TimeCurrent() - TimeGMT());
   return(TimeToString(utc, TIME_DATE | TIME_SECONDS));
}

// SL = (range/2)/3 → mid≈3R, full≈6R. Prefer live entry/SL when set.
double CRT_XmlRrToPrice(const SCRTXmlTrade &t, const double tpPrice)
{
   if(tpPrice <= 0.0)
      return(0.0);
   double risk = 0.0;
   double entry = t.entryPrice;
   if(entry > 0.0 && t.slPrice > 0.0)
      risk = MathAbs(entry - t.slPrice);
   else if(t.crtHigh > t.crtLow && t.crtLow > 0.0)
   {
      risk = ((t.crtHigh - t.crtLow) / 2.0) / 3.0;
      if(entry <= 0.0)
      {
         // Break-side provisional entry for RR when fill not stored yet
         const bool isBuy = (t.bias == "Buy" || t.bias == "BUY" ||
                             t.bias == "Bullish");
         entry = isBuy ? t.crtLow : t.crtHigh;
      }
   }
   if(risk <= 0.0 || entry <= 0.0)
      return(0.0);
   return(MathAbs(tpPrice - entry) / risk);
}

string CRT_XmlTpOutcome(const string base, const double rr)
{
   if(rr <= 0.0)
      return(base);
   const int n = (int)MathRound(rr);
   if(n <= 0)
      return(base);
   return(base + " - " + IntegerToString(n) + "RR");
}

void CRT_XmlMirrorSheet(const SCRTXmlTrade &t)
{
   if(!InpCrtJournalSheet || !InpCrtSheetEnable || t.brokerAccount == "")
      return;
   // Id already has pair+TF — no separate Pair/TF columns.
   CRT_JournalSheetPush(t.id, t.bias, t.structure, t.trend,
                        t.turtleSoup, CRT_XmlYesNo(t.cisd), t.cisdTf,
                        CRT_XmlYesNo(t.cisdConfirmed), t.keyLvl, t.outcome,
                        CRT_XmlUtcStamp(t.entryTime), t.comment);
}

// Exactly one EA chart may write the shared journal (stops 5004 + wipe races).
// With InpCrtXmlVpsOnly: LOCAL never claims — VPS is always the source of truth.
bool CRT_XmlClaimWriter()
{
   if(InpCrtXmlVpsOnly && !TerminalInfoInteger(TERMINAL_VPS))
      return(false);

   const long me = ChartID();
   if(!GlobalVariableCheck(CRT_XML_OWNER_GV))
   {
      GlobalVariableSet(CRT_XML_OWNER_GV, (double)me);
      GlobalVariableTemp(CRT_XML_OWNER_GV);
      return(true);
   }
   const long owner = (long)GlobalVariableGet(CRT_XML_OWNER_GV);
   if(owner == me)
      return(true);

   // Steal if owner chart is gone.
   long cid = ChartFirst();
   bool alive = false;
   while(cid >= 0)
   {
      if(cid == owner)
      {
         alive = true;
         break;
      }
      cid = ChartNext(cid);
   }
   if(!alive)
   {
      GlobalVariableSet(CRT_XML_OWNER_GV, (double)me);
      GlobalVariableTemp(CRT_XML_OWNER_GV);
      return(true);
   }
   return(false);
}

void CRT_XmlReleaseWriter()
{
   if(!GlobalVariableCheck(CRT_XML_OWNER_GV))
      return;
   const long owner = (long)GlobalVariableGet(CRT_XML_OWNER_GV);
   if(owner == ChartID())
      GlobalVariableDel(CRT_XML_OWNER_GV);
   g_crtXmlIsWriter = false;
   g_crtXmlLoaded = false;
}

void CRT_XmlDeinit()
{
   CRT_XmlReleaseWriter();
}

bool CRT_XmlCanWrite()
{
   return(InpCrtXmlLog && g_crtXmlLoaded && g_crtXmlIsWriter);
}

// Always CSV — old chart inputs may still say .xml
string CRT_XmlFileName()
{
   string f = InpCrtXmlFile;
   StringTrimLeft(f);
   StringTrimRight(f);
   if(f == "" || StringFind(f, ".xml") >= 0)
      return("CRT_Bias_Journal.csv");
   if(StringFind(f, ".csv") < 0)
      f += ".csv";
   return(f);
}

string CRT_XmlEsc(const string s)
{
   // CSV field: quote if needed
   string t = s;
   StringReplace(t, "\"", "\"\"");
   if(StringFind(t, ",") >= 0 || StringFind(t, "\"") >= 0 ||
      StringFind(t, "\n") >= 0 || StringFind(t, " ") >= 0)
      return("\"" + t + "\"");
   return(t);
}

string CRT_XmlYesNo(const bool v)
{
   return(v ? "yes" : "no");
}

// Still running: "open" or mid-state "M1A SL | M1B open" (1A died, 1B live).
bool CRT_XmlIsLiveOutcome(const string outcome)
{
   if(outcome == "open")
      return(true);
   if(StringFind(outcome, "M1A SL") == 0)
      return(true);
   return(false);
}

string CRT_XmlTime(const datetime t)
{
   if(t <= 0)
      return("");
   return(TimeToString(t, TIME_DATE | TIME_SECONDS));
}

string CRT_XmlPrice(const double v, const int digits)
{
   if(v <= 0.0)
      return("");
   return(DoubleToString(v, digits));
}

int CRT_XmlFind(const string id)
{
   const string account = CRT_JournalAccountKey();
   for(int i = 0; i < g_crtXmlCount; i++)
   {
      if(g_crtXml[i].used && g_crtXml[i].id == id)
      {
         if(g_crtXml[i].brokerAccount != "" && g_crtXml[i].brokerAccount != account)
            continue;
         return(i);
      }
   }
   return(-1);
}

string CRT_XmlMakeId(const string pair, const string tf, const datetime confT)
{
   return(StringFormat("%s_%s_%I64d", pair, tf, (long)confT));
}

void CRT_XmlEnsureArray()
{
   if(ArraySize(g_crtXml) < CRT_XML_MAX)
      ArrayResize(g_crtXml, CRT_XML_MAX);
}

int CRT_XmlOpenWrite()
{
   int h = INVALID_HANDLE;
   for(int attempt = 0; attempt < 5; attempt++)
   {
      ResetLastError();
      const string fname = CRT_XmlFileName();
      h = FileOpen(fname,
                   FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON |
                   FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h != INVALID_HANDLE)
         return(h);
      Sleep(30);
   }
   Print("CRT CSV — FileOpen failed err=", GetLastError(), " file=", CRT_XmlFileName());
   return(INVALID_HANDLE);
}

int CRT_XmlOpenRead()
{
   ResetLastError();
   const string fname = CRT_XmlFileName();
   if(!FileIsExist(fname, FILE_COMMON))
      return(INVALID_HANDLE);
   return(FileOpen(fname,
                   FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON |
                   FILE_SHARE_READ | FILE_SHARE_WRITE));
}

// Split one CSV line into fields (supports quoted commas).
int CRT_XmlSplitCsv(const string line, string &parts[])
{
   ArrayResize(parts, 0);
   const int n = StringLen(line);
   string cur = "";
   bool inQ = false;
   for(int i = 0; i < n; i++)
   {
      const ushort ch = StringGetCharacter(line, i);
      if(ch == '"')
      {
         if(inQ && i + 1 < n && StringGetCharacter(line, i + 1) == '"')
         {
            cur += "\"";
            i++;
         }
         else
            inQ = !inQ;
         continue;
      }
      if(ch == ',' && !inQ)
      {
         const int k = ArraySize(parts);
         ArrayResize(parts, k + 1);
         parts[k] = cur;
         cur = "";
         continue;
      }
      cur += ShortToString(ch);
   }
   const int k = ArraySize(parts);
   ArrayResize(parts, k + 1);
   parts[k] = cur;
   return(ArraySize(parts));
}

datetime CRT_XmlParseTime(const string s)
{
   if(s == "")
      return(0);
   return(StringToTime(s));
}

void CRT_XmlClearMemory()
{
   CRT_XmlEnsureArray();
   for(int i = 0; i < ArraySize(g_crtXml); i++)
      g_crtXml[i].used = false;
   g_crtXmlCount = 0;
   g_crtXmlClosedSinceSummary = 0;
   g_crtXmlTotalClosed = 0;
   g_crtXmlSummaries = "";
}

// Load existing Common\Files CSV into memory so attach does not wipe history.
bool CRT_XmlLoadFromDisk()
{
   CRT_XmlClearMemory();
   const int h = CRT_XmlOpenRead();
   if(h == INVALID_HANDLE)
      return(false);

   bool headerDone = false;
   int loaded = 0;
   while(!FileIsEnding(h))
   {
      string line = FileReadString(h);
      StringTrimLeft(line);
      StringTrimRight(line);
      if(line == "")
         continue;
      if(StringFind(line, "SUMMARY") == 0 || StringFind(line, "#") == 0)
      {
         if(StringFind(line, "SUMMARY,") == 0 && StringFind(line, "trades") < 0)
            g_crtXmlSummaries += line + "\n";
         continue;
      }
      if(!headerDone)
      {
         headerDone = true;
         if(StringFind(line, "Id,") == 0 || StringFind(line, "\"Id\"") == 0)
            continue;
      }

      string p[];
      const int n = CRT_XmlSplitCsv(line, p);
      if(n < 11)
         continue;

      if(g_crtXmlCount >= CRT_XML_MAX)
         break;

      const int idx = g_crtXmlCount;
      g_crtXmlCount++;
      g_crtXml[idx].used = true;
      g_crtXml[idx].id = p[0];
      g_crtXml[idx].pair = "";
      g_crtXml[idx].timeframe = "";
      g_crtXml[idx].bias = (n > 1 ? p[1] : "");
      g_crtXml[idx].structure = (n > 2 ? p[2] : "");
      g_crtXml[idx].trend = (n > 3 ? p[3] : "");
      g_crtXml[idx].turtleSoup = (n > 4 ? p[4] : "");
      g_crtXml[idx].biasTime = (n > 5 ? CRT_XmlParseTime(p[5]) : 0);
      g_crtXml[idx].crtHigh = 0.0;
      g_crtXml[idx].crtLow = 0.0;
      g_crtXml[idx].cisd = (n > 6 && p[6] == "yes");
      g_crtXml[idx].cisdTf = (n > 7 ? p[7] : "");
      g_crtXml[idx].cisdTime = 0;
      g_crtXml[idx].cisdConfirmed = (n > 8 && p[8] == "yes");
      g_crtXml[idx].cisdConfirmTime = 0;
      g_crtXml[idx].keyLvl = (n > 9 ? p[9] : "");
      g_crtXml[idx].outcome = (n > 10 ? p[10] : "open");
      // New: EntryCST before Comment; old files: Comment then ClosedTime
      const bool hasEntryCol = (n > 13);
      g_crtXml[idx].entryTime = (hasEntryCol ? CRT_XmlParseTime(p[11]) : 0);
      g_crtXml[idx].comment = (hasEntryCol ? (n > 12 ? p[12] : "") : (n > 11 ? p[11] : ""));
      g_crtXml[idx].closedTime = (hasEntryCol ? (n > 13 ? CRT_XmlParseTime(p[13]) : 0)
                                              : (n > 12 ? CRT_XmlParseTime(p[12]) : 0));
      g_crtXml[idx].entryPrice = 0.0;
      g_crtXml[idx].slPrice = 0.0;
      g_crtXml[idx].brokerAccount = CRT_JournalMarkerAccount(g_crtXml[idx].comment,
                                         g_crtXml[idx].brokerMask, g_crtXml[idx].brokerSymbol);
      g_crtXml[idx].brokerUncertain = false;
      g_crtXml[idx].brokerEvidenceKnown = CRT_JournalMarkerEvidence(g_crtXml[idx].comment,
         g_crtXml[idx].brokerMask, g_crtXml[idx].brokerPos1, g_crtXml[idx].brokerOrder1,
         g_crtXml[idx].brokerPos2, g_crtXml[idx].brokerOrder2);
      g_crtXml[idx].hitTp = false;
      g_crtXml[idx].failed = false;
      if(g_crtXml[idx].outcome == "")
         g_crtXml[idx].outcome = "open";
      // Legacy: SL Hit + TP1/BE runner comment → rewrite as BE (keep RR if still in comment).
      if(g_crtXml[idx].brokerAccount == "" && StringFind(g_crtXml[idx].outcome, "SL Hit") == 0)
      {
         const string cmt = g_crtXml[idx].comment;
         if(StringFind(cmt, "SL after TP1") >= 0 ||
            StringFind(cmt, "BE after TP1") >= 0 ||
            StringFind(cmt, "runner stopped") >= 0)
         {
            g_crtXml[idx].outcome = CRT_XmlBeOutcomeFromComment(cmt);
            g_crtXml[idx].failed = false;
            g_crtXml[idx].comment = g_crtXml[idx].outcome + " — runner stopped at entry";
         }
      }
      else if(g_crtXml[idx].brokerAccount == "" && g_crtXml[idx].outcome == "BE")
      {
         // Upgrade bare BE if RR tags survived in Comment.
         const string beFull = CRT_XmlBeOutcomeFromComment(g_crtXml[idx].comment);
         if(beFull != "BE")
            g_crtXml[idx].outcome = beFull;
      }
      if(g_crtXml[idx].outcome != "open")
         g_crtXmlTotalClosed++;
      if(StringFind(g_crtXml[idx].outcome, "SL Hit") == 0)
         g_crtXml[idx].failed = true;
      if(StringFind(g_crtXml[idx].outcome, "TP1 Hit") == 0 ||
         StringFind(g_crtXml[idx].outcome, "Full TP") == 0 ||
         StringFind(g_crtXml[idx].outcome, "TP Hit") == 0)
         g_crtXml[idx].hitTp = true;

      // Recover pair/tf from Id = PAIR_TF_confT when possible.
      const string id = g_crtXml[idx].id;
      const int u1 = StringFind(id, "_");
      if(u1 > 0)
      {
         g_crtXml[idx].pair = StringSubstr(id, 0, u1);
         const int u2 = StringFind(id, "_", u1 + 1);
         if(u2 > u1)
            g_crtXml[idx].timeframe = StringSubstr(id, u1 + 1, u2 - u1 - 1);
      }
      loaded++;
   }
   FileClose(h);
   PrintFormat("CRT CSV loaded %d row(s) from Common\\Files\\%s", loaded, CRT_XmlFileName());
   return(loaded >= 0);
}

#include "CRT_JournalXmlIntegration.mqh"

bool CRT_XmlRewrite()
{
   if(!CRT_XmlCanWrite())
      return(false);

   CRT_XmlBrokerRefreshAll();
   const int h = CRT_XmlOpenWrite();
   if(h == INVALID_HANDLE)
      return(false);

   // Outcomes include RR, e.g. TP1 Hit - 3RR | Full TP - 6RR | SL Hit
   FileWriteString(h,
      "Id,Side,Bias,RetBias,Turtlesouper,Time,CISD,CISD_TF,CISDConfirmed,KeyLvl,Outcome,EntryTime,Comment,ClosedTime\n");

   for(int i = 0; i < g_crtXmlCount; i++)
   {
      if(!g_crtXml[i].used)
         continue;
      const SCRTXmlTrade t = g_crtXml[i];
      FileWriteString(h, CRT_XmlEsc(t.id)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.bias)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.structure)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.trend)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.turtleSoup)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(CRT_XmlTime(t.biasTime))); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlYesNo(t.cisd)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.cisdTf)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlYesNo(t.cisdConfirmed)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.keyLvl)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.outcome)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(CRT_XmlTime(t.entryTime))); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(t.comment)); FileWriteString(h, ",");
      FileWriteString(h, CRT_XmlEsc(CRT_XmlTime(t.closedTime)));
      FileWriteString(h, "\n");
   }

   if(g_crtXmlSummaries != "")
   {
      FileWriteString(h, "\n");
      FileWriteString(h, "SUMMARY,trades,TP1,Full,SL,NoCISD,NoConfirm,at\n");
      FileWriteString(h, g_crtXmlSummaries);
   }

   FileWriteString(h, "\n# closedTotal=");
   FileWriteString(h, IntegerToString(g_crtXmlTotalClosed));
   FileWriteString(h, " pendingBatch=");
   FileWriteString(h, IntegerToString(g_crtXmlClosedSinceSummary));
   FileWriteString(h, " updated=");
   FileWriteString(h, CRT_XmlTime(TimeCurrent()));
   FileWriteString(h, "\n");
   FileClose(h);
   return(true);
}

void CRT_XmlMaybeSummary()
{
   const int batch = MathMax(1, InpCrtXmlBatch);
   if(g_crtXmlClosedSinceSummary < batch)
      return;

   int tp1N = 0;
   int fullN = 0;
   int slN = 0;

   // Count only the batch that just completed (tracked via closedSince counter reset).
   // Re-scan the most recent `batch` closed rows by closedTime.
   datetime times[];
   string outcomes[];
   ArrayResize(times, 0);
   ArrayResize(outcomes, 0);
   for(int i = 0; i < g_crtXmlCount; i++)
   {
      if(!g_crtXml[i].used || CRT_XmlIsLiveOutcome(g_crtXml[i].outcome) ||
         g_crtXml[i].closedTime <= 0)
         continue;
      const int n = ArraySize(times);
      ArrayResize(times, n + 1);
      ArrayResize(outcomes, n + 1);
      times[n] = g_crtXml[i].closedTime;
      outcomes[n] = g_crtXml[i].outcome;
   }

   const int nAll = ArraySize(times);
   for(int a = 0; a < nAll; a++)
   {
      for(int b = a + 1; b < nAll; b++)
      {
         if(times[b] > times[a])
         {
            const datetime td = times[a];
            times[a] = times[b];
            times[b] = td;
            const string od = outcomes[a];
            outcomes[a] = outcomes[b];
            outcomes[b] = od;
         }
      }
   }

   int noCisdN = 0;
   int noConfN = 0;
   int beN = 0;
   int counted = 0;
   for(int i = 0; i < nAll && counted < batch; i++)
   {
      if(StringFind(outcomes[i], "TP1 Hit") == 0)
         tp1N++;
      else if(StringFind(outcomes[i], "Full TP") == 0)
         fullN++;
      else if(StringFind(outcomes[i], "TP Hit") == 0)
         fullN++; // TP Hit - NRR (full or mid W/O CISD counted as TP)
      else if(StringFind(outcomes[i], "BE") == 0)
         beN++;
      else if(StringFind(outcomes[i], "SL Hit") == 0)
         slN++;
      else if(outcomes[i] == "No CISD")
         noCisdN++;
      else if(outcomes[i] == "No confirm")
         noConfN++;
      // legacy rows
      else if(outcomes[i] == "Invalid")
         noConfN++;
      counted++;
   }

   g_crtXmlClosedSinceSummary = 0;
   g_crtXmlSummaries += StringFormat(
      "SUMMARY,%d,%d,%d,%d,%d,%d,%d,%s\n",
      counted, tp1N, fullN, slN, beN, noCisdN, noConfN, CRT_XmlTime(TimeCurrent()));

   PrintFormat("CRT CSV SUMMARY (last %d) | TP1=%d Full=%d SL=%d BE=%d NoCISD=%d NoConfirm=%d | file=%s",
               counted, tp1N, fullN, slN, beN, noCisdN, noConfN, CRT_XmlFileName());
   CRT_XmlRewrite();
}

void CRT_XmlCloseTrade(const int idx, const string outcome, const string comment = "")
{
   if(idx < 0 || idx >= g_crtXmlCount || !g_crtXml[idx].used)
      return;
   if(!CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;

   CRT_XmlBrokerRefreshOne(idx);
   if(g_crtXml[idx].brokerMask != 0 || g_crtXml[idx].brokerUncertain)
   {
      CRT_XmlRewrite();
      CRT_XmlMirrorSheet(g_crtXml[idx]);
      return;
   }
   g_crtXml[idx].outcome = outcome;
   g_crtXml[idx].closedTime = TimeCurrent();
   if(comment != "")
      g_crtXml[idx].comment = comment;
   if(g_crtXml[idx].brokerAccount != "")
      g_crtXml[idx].comment = "setup observation (not a broker result): " + g_crtXml[idx].comment;
   if(StringFind(outcome, "SL Hit") == 0)
      g_crtXml[idx].failed = true;
   // "BE -M1A-…" is break-even stop after TP1 — not failed, not a TP close.
   if(StringFind(outcome, "TP1 Hit") == 0 ||
      StringFind(outcome, "Full TP") == 0 ||
      StringFind(outcome, "TP Hit") == 0)
      g_crtXml[idx].hitTp = true;

   g_crtXmlClosedSinceSummary++;
   g_crtXmlTotalClosed++;
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
   CRT_XmlMaybeSummary();
}

void CRT_XmlTradeChanged()
{
   g_crtXmlBrokerDirty = true;
}

// Call from timer: keep CSV fresh on the writer host; remind where the file lives.
void CRT_XmlHeartbeat()
{
   if(!CRT_XmlCanWrite())
      return;
   const datetime now = TimeCurrent();
   if(!g_crtXmlBrokerDirty && g_crtXmlLastHeartbeat != 0 && (now - g_crtXmlLastHeartbeat) < 120)
      return;
   g_crtXmlBrokerDirty = false;
   g_crtXmlLastHeartbeat = now;
   CRT_XmlRewrite();
   CRT_XmlMaybeSummary();
   PrintFormat("CRT CSV heartbeat | rows=%d | Common\\Files\\%s | host=%s",
               g_crtXmlCount, CRT_XmlFileName(),
               (TerminalInfoInteger(TERMINAL_VPS) ? "VPS (not on your PC folder)" : "LOCAL"));
}

bool CRT_XmlVersionChanged()
{
   if(!GlobalVariableCheck(CRT_XML_VER_GV))
      return(true);
   const double prev = GlobalVariableGet(CRT_XML_VER_GV);
   return(MathAbs(prev - CRT_XML_EA_VER) > 1.0e-9);
}

void CRT_XmlStoreVersion()
{
   GlobalVariableSet(CRT_XML_VER_GV, CRT_XML_EA_VER);
   GlobalVariableTemp(CRT_XML_VER_GV);
}

bool CRT_XmlSessionAlreadyWiped()
{
   if(!GlobalVariableCheck(CRT_XML_ATTACH_GV))
      return(false);
   return(MathAbs(GlobalVariableGet(CRT_XML_ATTACH_GV) - CRT_XML_EA_VER) < 1.0e-9);
}

void CRT_XmlMarkSessionWiped()
{
   GlobalVariableSet(CRT_XML_ATTACH_GV, CRT_XML_EA_VER);
   GlobalVariableTemp(CRT_XML_ATTACH_GV); // dies when terminal closes
}

void CRT_XmlWipeAll(const string reason)
{
   CRT_XmlClearMemory();
   ArrayResize(g_crtSpentBias, 0); // drop spent bias flags — full fresh start
   CRT_XmlRewrite();
   Print("CRT CSV journal WIPED (", reason, ") | ", CRT_XmlFileName());
   if(InpCrtJournalSheet)
   {
      CRT_JournalSheetOnly();
      CRT_JournalSheetReset();
   }
   CRT_XmlStoreVersion();
   CRT_XmlMarkSessionWiped();
}

void CRT_XmlInit()
{
   CRT_XmlEnsureArray();
   CRT_XmlClearMemory();
   g_crtXmlLoaded = false;
   g_crtXmlIsWriter = false;

   if(!InpCrtXmlLog)
   {
      Print("CRT CSV journal OFF");
      return;
   }

   g_crtXmlIsWriter = CRT_XmlClaimWriter();
   if(!g_crtXmlIsWriter)
   {
      if(InpCrtXmlVpsOnly && !TerminalInfoInteger(TERMINAL_VPS))
         Print("CRT CSV STANDBY — VPS-only journal (this PC does not write). Source = VPS + Google Sheet.");
      else
         PrintFormat("CRT CSV STANDBY (%s) — writer chart owns journal", IntegerToString(ChartID()));
      return;
   }

   g_crtXmlLoaded = true;

   // Wipe only when Fresh=ON (once per terminal session). Never wipe on refresh
   // or version bump alone — keeps history for improvement analysis.
   const bool sessionWiped = CRT_XmlSessionAlreadyWiped();
   const bool wipe = (InpCrtJournalFresh && !sessionWiped);

   if(wipe)
   {
      CRT_XmlWipeAll("Fresh=ON (once per terminal start)");
   }
   else
   {
      if(!CRT_XmlLoadFromDisk())
      {
         CRT_XmlClearMemory();
         CRT_XmlRewrite();
         Print("CRT CSV journal NEW file | ", CRT_XmlFileName());
      }
      else
      {
         CRT_XmlRewrite();
         PrintFormat("CRT CSV journal KEEP HISTORY | rows=%d | %s",
                     g_crtXmlCount, CRT_XmlFileName());
      }
      if(InpCrtJournalSheet)
         CRT_JournalSheetOnly();
      CRT_XmlStoreVersion();
   }

   if(TerminalInfoInteger(TERMINAL_VPS))
      Print("CRT CSV journal WRITER=VPS | Common\\Files\\", CRT_XmlFileName(),
            " | Sheet mirror=", (InpCrtJournalSheet ? "ON (view on PC)" : "OFF"),
            " | PC folder is NOT updated — use Google Sheet as PC source.");
   else
      Print("CRT CSV journal LOCAL writer | Common\\Files\\", CRT_XmlFileName(),
            " (batch every ", IntegerToString(MathMax(1, InpCrtXmlBatch)), ")");
}

void CRT_XmlBiasOpen(const string pair, const string tfSpoken,
                     const string biasSide, const datetime confT,
                     const double crtHigh, const double crtLow,
                     const double sweepOpen = 0.0, const double sweepClose = 0.0,
                     const string structure = "", const string trend = "",
                     const string keyLvl = "", const string brokerSymbol = "")
{
   if(!CRT_XmlCanWrite() || pair == "" || confT <= 0)
      return;

   CRT_XmlEnsureArray();
   const string id = CRT_XmlMakeId(pair, tfSpoken, confT);
   if(CRT_XmlFind(id) >= 0)
      return;

   if(g_crtXmlCount >= CRT_XML_MAX)
   {
      // Drop oldest closed to make room
      for(int i = 0; i < g_crtXmlCount; i++)
      {
         if(g_crtXml[i].used && !CRT_XmlIsLiveOutcome(g_crtXml[i].outcome))
         {
            g_crtXml[i].used = false;
            break;
         }
      }
   }

   int idx = -1;
   for(int i = 0; i < g_crtXmlCount; i++)
   {
      if(!g_crtXml[i].used)
      {
         idx = i;
         break;
      }
   }
   if(idx < 0)
   {
      if(g_crtXmlCount >= CRT_XML_MAX)
         return;
      idx = g_crtXmlCount;
      g_crtXmlCount++;
   }

   g_crtXml[idx].used = true;
   g_crtXml[idx].id = id;
   g_crtXml[idx].pair = pair;
   g_crtXml[idx].timeframe = tfSpoken;
   g_crtXml[idx].bias = biasSide;
   g_crtXml[idx].structure = (structure != "" ? structure : "Waiting");
   g_crtXml[idx].trend = (trend != "" ? trend : "Waiting");
   g_crtXml[idx].turtleSoup = CRT_XmlTurtleSoupColour(sweepOpen, sweepClose);
   g_crtXml[idx].biasTime = confT;
   g_crtXml[idx].crtHigh = crtHigh;
   g_crtXml[idx].crtLow = crtLow;
   g_crtXml[idx].cisd = false;
   g_crtXml[idx].cisdTf = "";
   g_crtXml[idx].cisdTime = 0;
   g_crtXml[idx].cisdConfirmed = false;
   g_crtXml[idx].cisdConfirmTime = 0;
   g_crtXml[idx].keyLvl = keyLvl;
   // Sweeper already carries CISD+confirm path — never "waiting CISD".
   g_crtXml[idx].comment = "Ready to enter";
   g_crtXml[idx].hitTp = false;
   g_crtXml[idx].failed = false;
   g_crtXml[idx].outcome = "open";
   g_crtXml[idx].closedTime = 0;
   g_crtXml[idx].entryTime = 0;
   g_crtXml[idx].entryPrice = 0.0;
   g_crtXml[idx].slPrice = 0.0;
   g_crtXml[idx].brokerAccount = CRT_JournalAccountKey();
   g_crtXml[idx].brokerSymbol = (brokerSymbol != "" ? brokerSymbol : pair + CRT_ChartSymbolSuffix());
   g_crtXml[idx].brokerMask = 0;
   g_crtXml[idx].brokerUncertain = false;
   g_crtXml[idx].brokerEvidenceKnown = true;
   g_crtXml[idx].brokerPos1 = 0; g_crtXml[idx].brokerOrder1 = 0;
   g_crtXml[idx].brokerPos2 = 0; g_crtXml[idx].brokerOrder2 = 0;
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

// Retest/fill — EntryCST column (sheet converts UTC → America/Chicago).
void CRT_XmlSetEntry(const string pair, const string tfSpoken, const datetime confT,
                     const datetime entryTime, const double entryPrice, const double slPrice)
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !g_crtXml[idx].used)
      return;
   bool changed = false;
   if(entryTime > 0 && (g_crtXml[idx].entryTime <= 0 || entryTime < g_crtXml[idx].entryTime))
   {
      g_crtXml[idx].entryTime = entryTime;
      changed = true;
   }
   if(entryPrice > 0.0)
   {
      g_crtXml[idx].entryPrice = entryPrice;
      changed = true;
   }
   if(slPrice > 0.0)
   {
      g_crtXml[idx].slPrice = slPrice;
      changed = true;
   }
   if(!changed)
      return;
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

void CRT_XmlSetCisd(const string pair, const string tfSpoken, const datetime confT,
                    const string cisdTf, const datetime cisdTime)
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(g_crtXml[idx].cisd)
      return;
   g_crtXml[idx].cisd = true;
   g_crtXml[idx].cisdTf = cisdTf;
   g_crtXml[idx].cisdTime = cisdTime;
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

void CRT_XmlSetCisdConfirm(const string pair, const string tfSpoken, const datetime confT,
                           const datetime passTime)
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(g_crtXml[idx].cisdConfirmed)
      return;
   g_crtXml[idx].cisd = true;
   g_crtXml[idx].cisdConfirmed = true;
   g_crtXml[idx].cisdConfirmTime = passTime;
   // Drop "waiting to be tagged" once CISD confirm (= tagged) lands.
   if(StringFind(g_crtXml[idx].comment, "waiting to be tagged") >= 0 ||
      g_crtXml[idx].comment == "" ||
      StringFind(g_crtXml[idx].comment, "setup Complete") >= 0)
      g_crtXml[idx].comment = "tagged";
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

// Round RR for comment tags like M1A:1:3
int CRT_XmlRrTag(const double entry, const double sl, const double tp)
{
   if(entry <= 0.0 || sl <= 0.0 || tp <= 0.0)
      return(0);
   const double risk = MathAbs(entry - sl);
   if(risk <= 0.0)
      return(0);
   const int n = (int)MathRound(MathAbs(tp - entry) / risk);
   return(n > 0 ? n : 0);
}

string CRT_XmlDualTp1Comment(const double entry, const double slA, const double slB, const double mid)
{
   const int rrA = CRT_XmlRrTag(entry, slA, mid);
   const int rrB = CRT_XmlRrTag(entry, slB, mid);
   return(StringFormat("TP1 hit[M1A:1:%d,M1B:1:%d] -sl > entry, runner to full TP",
                       rrA, rrB));
}

string CRT_XmlDualFullTpComment(const double entry, const double slA, const double slB,
                                const double full, const bool hadTp1)
{
   const int rrA = CRT_XmlRrTag(entry, slA, full);
   const int rrB = CRT_XmlRrTag(entry, slB, full);
   const string body = StringFormat("Full TP hit[M1A:1:%d,M1B:1:%d]", rrA, rrB);
   if(hadTp1)
      return(body + " after TP1");
   return(body);
}

// Runner stopped at entry after TP1 — Outcome column (not SL).
string CRT_XmlDualBeOutcome(const double entry, const double slA, const double slB,
                            const double mid)
{
   const int rrA = CRT_XmlRrTag(entry, slA, mid);
   const int rrB = CRT_XmlRrTag(entry, slB, mid);
   return(StringFormat("BE -M1A-1:%d,M1B-1:%d", rrA, rrB));
}

string CRT_XmlOteTp1Comment(const double entry, const double sl, const double mid)
{
   return("TP1 hit (chart observation)");
}

string CRT_XmlOteFullTpComment(const double entry, const double sl,
                               const double full, const bool hadTp1)
{
   const string body = "Full TP hit (chart observation)";
   return(hadTp1 ? body + " after TP1" : body);
}

string CRT_XmlOteBeOutcome(const double entry, const double sl, const double mid)
{
   return("Midpoint stop (chart observation)");
}

// Recover BE -M1A-1:X,M1B-1:Y from a TP1/Full comment that still has tags.
string CRT_XmlBeOutcomeFromComment(const string comment)
{
   int pOte = StringFind(comment, "OTE:1:");
   int offset = 6;
   if(pOte < 0)
   {
      pOte = StringFind(comment, "OTE-1:");
      offset = 6;
   }
   if(pOte >= 0)
   {
      const int rr = (int)StringToInteger(StringSubstr(comment, pOte + offset, 4));
      if(rr > 0)
         return(StringFormat("BE -OTE-1:%d", rr));
   }

   // TP1 hit[M1A:1:2,M1B:1:1] …  or  Full TP hit[M1A:1:…]  or  BE -M1A-1:2,M1B-1:1
   int pA = StringFind(comment, "M1A:1:");
   int pB = StringFind(comment, "M1B:1:");
   if(pA < 0)
   {
      pA = StringFind(comment, "M1A-1:");
      pB = StringFind(comment, "M1B-1:");
      if(pA >= 0 && pB > pA)
      {
         const int a = (int)StringToInteger(StringSubstr(comment, pA + 6, 4));
         const int b = (int)StringToInteger(StringSubstr(comment, pB + 6, 4));
         if(a > 0 && b > 0)
            return(StringFormat("BE -M1A-1:%d,M1B-1:%d", a, b));
      }
      return("BE");
   }
   if(pB <= pA)
      return("BE");
   const int a = (int)StringToInteger(StringSubstr(comment, pA + 6, 4));
   const int b = (int)StringToInteger(StringSubstr(comment, pB + 6, 4));
   if(a <= 0 || b <= 0)
      return("BE");
   return(StringFormat("BE -M1A-1:%d,M1B-1:%d", a, b));
}

// TP1 banked — journal stays open; runner aims at Full TP (SL→entry).
// commentOverride: dual-leg text from Entry (preferred). Empty → build from stored entry/SL.
void CRT_XmlMarkTp1Banked(const string pair, const string tfSpoken, const datetime confT,
                          const string commentOverride = "")
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(!g_crtXml[idx].cisdConfirmed)
      return;
   if(StringFind(g_crtXml[idx].comment, "TP1 hit") >= 0 ||
      StringFind(g_crtXml[idx].comment, "Full TP hit") >= 0)
      return;
   if(commentOverride != "")
      g_crtXml[idx].comment = commentOverride;
   else
   {
      const double mid = (g_crtXml[idx].crtHigh > g_crtXml[idx].crtLow)
                         ? (g_crtXml[idx].crtLow + (g_crtXml[idx].crtHigh - g_crtXml[idx].crtLow) * 0.5)
                         : 0.0;
      g_crtXml[idx].comment = CRT_XmlOteTp1Comment(g_crtXml[idx].entryPrice,
                                                   g_crtXml[idx].slPrice, mid);
   }
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

void CRT_XmlMarkTpFull(const string pair, const string tfSpoken, const datetime confT,
                       const string commentOverride = "")
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(!g_crtXml[idx].cisdConfirmed)
      return;
   const bool hadTp1 = (StringFind(g_crtXml[idx].comment, "TP1 hit") >= 0);
   const bool hadM1aSl = (StringFind(g_crtXml[idx].outcome, "M1A SL") == 0);
   const bool isBuy = (g_crtXml[idx].bias == "Buy" || g_crtXml[idx].bias == "BUY" ||
                       g_crtXml[idx].bias == "Bullish");
   const double full = isBuy ? g_crtXml[idx].crtHigh : g_crtXml[idx].crtLow;
   const double rr = CRT_XmlRrToPrice(g_crtXml[idx], full);
   const string tpOut = CRT_XmlTpOutcome("TP Hit", rr);
   string note = commentOverride;
   if(note == "")
      note = CRT_XmlOteFullTpComment(g_crtXml[idx].entryPrice,
                                     g_crtXml[idx].slPrice, full, hadTp1);
   if(hadM1aSl && StringFind(note, "M1A SL") < 0)
      note = note + " (M1A SL earlier, M1B runner)";
   CRT_XmlCloseTrade(idx, tpOut, note);
}

// Close open CRT before CISD confirm — never uses outcome "Invalid".
// Prefer TP W/O CISD if price already tagged mid/full; else No CISD / No confirm.
void CRT_XmlMarkInvalid(const string pair, const string tfSpoken, const datetime confT,
                        const string comment = "")
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || g_crtXml[idx].outcome != "open")
      return;
   if(g_crtXml[idx].cisdConfirmed)
      return;

   const string note = (comment != "" ? comment : "CRT ended before CISD confirm");
   if(g_crtXml[idx].cisd)
      CRT_XmlCloseTrade(idx, "No confirm", "No CISD confirm — " + note);
   else
      CRT_XmlCloseTrade(idx, "No CISD", "No CISD — " + note);
}

// Close with TP evidence before CISD (caller supplies bias TF + side).
void CRT_XmlMarkTpWithoutCisd(const string pair, const string tfSpoken, const datetime confT,
                              const bool fullTp, const string note = "")
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || g_crtXml[idx].outcome != "open")
      return;
   if(g_crtXml[idx].cisdConfirmed)
      return;
   const double mid = (g_crtXml[idx].crtHigh > g_crtXml[idx].crtLow)
                      ? (g_crtXml[idx].crtLow + (g_crtXml[idx].crtHigh - g_crtXml[idx].crtLow) * 0.5)
                      : 0.0;
   const bool isBuy = (g_crtXml[idx].bias == "Buy" || g_crtXml[idx].bias == "BUY" ||
                       g_crtXml[idx].bias == "Bullish");
   const double full = isBuy ? g_crtXml[idx].crtHigh : g_crtXml[idx].crtLow;
   // Untagged path: never "W/O CISD" — setup completed without a tag then hit TP.
   const string untagged = "CRT completed > was not tagged > TP hit";
   if(fullTp)
   {
      const double rr = CRT_XmlRrToPrice(g_crtXml[idx], full);
      CRT_XmlCloseTrade(idx, CRT_XmlTpOutcome("TP Hit", rr),
                        (note != "" ? note : untagged));
   }
   else
   {
      const double rr = CRT_XmlRrToPrice(g_crtXml[idx], mid);
      CRT_XmlCloseTrade(idx, CRT_XmlTpOutcome("TP Hit", rr),
                        (note != "" ? note : untagged));
   }
}

// SL Hit only after CISD confirmed.
// After TP1 (SL→entry): Outcome = BE -M1A-1:X,M1B-1:Y (not SL). Row data kept.
// outcomeOverride / commentOverride: dual-leg tags from Entry (preferred).
void CRT_XmlMarkFail(const string pair, const string tfSpoken, const datetime confT,
                     const string outcomeOverride = "",
                     const string commentOverride = "")
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(!g_crtXml[idx].cisdConfirmed)
   {
      CRT_XmlMarkInvalid(pair, tfSpoken, confT, "price hit stop area before CISD confirm");
      return;
   }
   const bool hadM1aSl = (StringFind(g_crtXml[idx].outcome, "M1A SL") == 0);
   const bool hadTp1 = (StringFind(g_crtXml[idx].comment, "TP1 hit") >= 0);
   if(hadTp1)
   {
      // Prefer live dual RR from Entry; else parse tags from the TP1 comment
      // BEFORE we overwrite it (old code wiped RR by replacing the comment).
      string beOut = outcomeOverride;
      if(beOut == "" || beOut == "BE")
      {
         const string fromCmt = CRT_XmlBeOutcomeFromComment(g_crtXml[idx].comment);
         if(fromCmt != "BE")
            beOut = fromCmt;
      }
      if(beOut == "" || beOut == "BE")
      {
         const double mid = (g_crtXml[idx].crtHigh > g_crtXml[idx].crtLow)
            ? (g_crtXml[idx].crtLow + (g_crtXml[idx].crtHigh - g_crtXml[idx].crtLow) * 0.5)
            : 0.0;
         beOut = CRT_XmlOteBeOutcome(g_crtXml[idx].entryPrice,
                                     g_crtXml[idx].slPrice, mid);
      }
      // Keep RR in Comment so a later rewrite never loses it again.
      string note = commentOverride;
      if(note == "" || (StringFind(note, "OTE") < 0 && StringFind(note, "M1A") < 0))
         note = beOut + " — runner stopped at entry";
      CRT_XmlCloseTrade(idx, beOut, note);
      return;
   }
   string slNote = commentOverride;
   if(slNote == "")
      slNote = (hadM1aSl ? "M1A SL then M1B SL W/CISD" : "OTE SL Hit W/CISD");
   CRT_XmlCloseTrade(idx, "SL Hit", slNote);
}

void CRT_XmlMarkRuleClose(const string pair, const string tfSpoken,
                          const datetime confT)
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   CRT_XmlCloseTrade(idx, "Bias Rule Close",
                     "Closed because active Bias/Ret no longer allowed its direction");
}

// M1A stop hit while M1B still live — update Outcome, keep row open for M1B.
void CRT_XmlMarkM1aStopped(const string pair, const string tfSpoken, const datetime confT)
{
   if(!CRT_XmlCanWrite())
      return;
   const int idx = CRT_XmlFind(CRT_XmlMakeId(pair, tfSpoken, confT));
   if(idx < 0 || !CRT_XmlIsLiveOutcome(g_crtXml[idx].outcome))
      return;
   if(!g_crtXml[idx].cisdConfirmed)
      return;
   if(StringFind(g_crtXml[idx].outcome, "M1A SL") == 0)
      return;
   g_crtXml[idx].outcome = "M1A SL | M1B open";
   g_crtXml[idx].comment = "M1A SL hit — M1B still open";
   g_crtXml[idx].closedTime = 0;
   CRT_XmlRewrite();
   CRT_XmlMirrorSheet(g_crtXml[idx]);
}

bool CRT_XmlHitTpNow(const string symbol, const ENUM_TIMEFRAMES biasTf,
                     const ENUM_CRT_BIAS bias, const datetime confT,
                     const double crtHigh, const double crtLow)
{
   if(confT <= 0 || crtHigh <= crtLow)
      return(false);
   if(bias != CRT_BULLISH && bias != CRT_BEARISH)
      return(false);

   const int bars = iBars(symbol, biasTf);
   if(bars < 2)
      return(false);

   int from = iBarShift(symbol, biasTf, confT, false);
   if(from < 0)
      from = MathMin(bars - 1, 50);
   if(from > 80)
      from = 80;

   for(int shift = from; shift >= 0; shift--)
   {
      const datetime t = iTime(symbol, biasTf, shift);
      if(t < confT)
         continue;
      const double h = iHigh(symbol, biasTf, shift);
      const double l = iLow(symbol, biasTf, shift);
      if(bias == CRT_BULLISH && h >= crtHigh)
         return(true);
      if(bias == CRT_BEARISH && l <= crtLow)
         return(true);
   }
   return(false);
}

// SL hit after the CISD candle (buy: trade through stop below; sell: through stop above).
bool CRT_XmlHitSlNow(const string symbol, const ENUM_TIMEFRAMES tf,
                     const ENUM_CRT_BIAS bias, const datetime since,
                     const double sl)
{
   if(since <= 0 || sl <= 0.0 || tf == PERIOD_CURRENT)
      return(false);
   if(bias != CRT_BULLISH && bias != CRT_BEARISH)
      return(false);

   const int bars = iBars(symbol, tf);
   if(bars < 2)
      return(false);

   int from = iBarShift(symbol, tf, since, false);
   if(from < 0)
      from = MathMin(bars - 1, 80);
   if(from > 120)
      from = 120;

   for(int shift = from; shift >= 0; shift--)
   {
      const datetime t = iTime(symbol, tf, shift);
      // Strictly after `since` — never count the CISD/confirm bar that set the clock.
      if(t <= since)
         continue;
      const double h = iHigh(symbol, tf, shift);
      const double l = iLow(symbol, tf, shift);
      if(bias == CRT_BULLISH && l > 0.0 && l <= sl)
         return(true);
      if(bias == CRT_BEARISH && h > 0.0 && h >= sl)
         return(true);
   }
   return(false);
}

#endif
