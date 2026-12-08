//+------------------------------------------------------------------+
//| CRT_Sheet.mqh — Google Sheet mirror: CRT Journal only            |
//+------------------------------------------------------------------+
#ifndef CRT_SHEET_MQH
#define CRT_SHEET_MQH

datetime g_crtLiveAt = 0;

void CRT_SheetArm()
{
   if(g_crtLiveAt == 0)
      g_crtLiveAt = TimeCurrent();
}

string CRT_SheetEsc(const string s)
{
   string t = s;
   StringReplace(t, "\\", "\\\\");
   StringReplace(t, "\"", "\\\"");
   StringReplace(t, "\r", " ");
   StringReplace(t, "\n", " ");
   return(t);
}

string CRT_SheetHeaderValue(const string headers, const string name)
{
   string h = headers;
   StringToLower(h);
   string key = name;
   StringToLower(key);
   key += ":";
   int p = StringFind(h, key);
   if(p < 0)
      return("");
   string line = StringSubstr(headers, p + StringLen(key));
   int eol = StringFind(line, "\r");
   if(eol < 0)
      eol = StringFind(line, "\n");
   if(eol >= 0)
      line = StringSubstr(line, 0, eol);
   StringTrimLeft(line);
   StringTrimRight(line);
   return(line);
}

bool CRT_SheetHttpPost(const string url, const string body)
{
   if(url == "" || body == "")
      return(false);

   char data[];
   char result[];
   string result_headers;
   const int n = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
   if(n <= 1)
      return(false);
   ArrayResize(data, n - 1);

   const string headers = "Content-Type: application/json\r\n";
   ResetLastError();
   const int code = WebRequest("POST", url, headers, 8000, data, result, result_headers);
   if(code == -1)
   {
      static datetime s_lastFail = 0;
      const datetime now = TimeCurrent();
      if(s_lastFail == 0 || (now - s_lastFail) >= 30)
      {
         s_lastFail = now;
         Print("CRT sheet — WebRequest fail err=", GetLastError(),
               " — allow https://script.google.com");
      }
      return(false);
   }

   string resp = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   if(code == 301 || code == 302 || code == 303 || code == 307)
   {
      const string loc = CRT_SheetHeaderValue(result_headers, "Location");
      if(StringFind(loc, "http") != 0)
         return(false);
      char empty[];
      ArrayResize(empty, 0);
      ArrayResize(result, 0);
      result_headers = "";
      const int code2 = WebRequest("GET", loc, "", 8000, empty, result, result_headers);
      if(code2 == -1)
         return(false);
      resp = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
      return(code2 >= 200 && code2 < 300 && StringFind(resp, "\"ok\":true") >= 0);
   }
   return(code >= 200 && code < 300 && StringFind(resp, "\"ok\":true") >= 0);
}

// Disabled — spreadsheet keeps CRT Journal only (no RatPoison / CRT / Missed tabs).
bool CRT_SheetPush(const string pair, const string side,
                   const string structure, const string trend,
                   const string biasTf, const string confirmTf,
                   const string entry, const string sl, const string tp,
                   const string id)
{
   return(true);
}

// Wipe crt_journal tab to header only (start afresh).
bool CRT_JournalSheetReset()
{
   if(!InpCrtSheetEnable || MQLInfoInteger(MQL_TESTER))
      return(true);
   if(InpCrtSheetUrl == "" || StringFind(InpCrtSheetUrl, "http") != 0)
      return(false);
   const string body = "{\"action\":\"crt_journal_reset\"}";
   const bool ok = CRT_SheetHttpPost(InpCrtSheetUrl, body);
   if(ok)
      Print("CRT journal sheet — START FRESH (cleared)");
   return(ok);
}

// Delete every sheet except CRT Journal.
bool CRT_JournalSheetOnly()
{
   if(!InpCrtSheetEnable || MQLInfoInteger(MQL_TESTER))
      return(true);
   if(InpCrtSheetUrl == "" || StringFind(InpCrtSheetUrl, "http") != 0)
      return(false);
   const string body = "{\"action\":\"crt_journal_only\"}";
   const bool ok = CRT_SheetHttpPost(InpCrtSheetUrl, body);
   if(ok)
      Print("CRT sheet — kept CRT Journal only (other tabs removed)");
   return(ok);
}

// Id has pair+TF. Row: Side(Buy/Sell), Bias(D1), Ret Bias(H4), …
bool CRT_JournalSheetPush(const string id,
                          const string bias, const string structure, const string trend,
                          const string turtleSoup, const string cisdYn,
                          const string cisdTf, const string cisdConfirmed,
                          const string keyLvl, const string outcome,
                          const string entryUtc, const string comment)
{
   if(!InpCrtSheetEnable || MQLInfoInteger(MQL_TESTER))
      return(true);
   if(InpCrtSheetUrl == "" || StringFind(InpCrtSheetUrl, "http") != 0)
      return(false);

   const string when = TimeToString(TimeGMT(), TIME_DATE | TIME_SECONDS);
   const string body = StringFormat(
      "{\"action\":\"crt_journal\",\"row\":[\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\",\"%s\"]}",
      CRT_SheetEsc(when),
      CRT_SheetEsc(id),
      CRT_SheetEsc(bias),
      CRT_SheetEsc(structure),
      CRT_SheetEsc(trend),
      CRT_SheetEsc(turtleSoup),
      CRT_SheetEsc(cisdYn),
      CRT_SheetEsc(cisdTf),
      CRT_SheetEsc(cisdConfirmed),
      CRT_SheetEsc(keyLvl),
      CRT_SheetEsc(outcome),
      CRT_SheetEsc(entryUtc),
      CRT_SheetEsc(comment));

   const bool ok = CRT_SheetHttpPost(InpCrtSheetUrl, body);
   if(ok)
      Print("CRT journal sheet — ", id, " ", outcome);
   return(ok);
}

// Disabled — Missed tab removed; journal only.
bool CRT_MissedPush(const string pair, const string side,
                    const string biasTf, const string entryTf,
                    const string entry, const string target, const string id)
{
   return(true);
}

#endif
