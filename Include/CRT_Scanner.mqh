//+------------------------------------------------------------------+
//| CRT_Scanner.mqh — multi-pair CRT bias (Buy/Sell only)            |
//+------------------------------------------------------------------+
#ifndef CRT_SCANNER_MQH
#define CRT_SCANNER_MQH

#include "CRT_Types.mqh"
#include "CRT_StateMachine.mqh"
#include "CRT_SweepDetector.mqh"

#define CRT_SCAN_MAX_PAIRS 64

struct SCRTScanHit
{
   string         symbol;
   ENUM_CRT_BIAS  bias;        // CRT_BULLISH or CRT_BEARISH only
   double         sweeperHigh; // confirmation candle high wick
   double         sweeperLow;  // confirmation candle low wick
   double         crtHigh;     // target for BUY / kill for SELL
   double         crtLow;      // target for SELL / kill for BUY
};

string CRT_TrimToken(string s)
{
   StringTrimLeft(s);
   StringTrimRight(s);
   return(s);
}

// Broker suffix from chart symbol (e.g. EURUSD.r → ".r", EURUSDm → "m")
string CRT_ChartSymbolSuffix()
{
   const string s = _Symbol;
   const int n = StringLen(s);
   if(n <= 6)
      return("");

   const string head6 = StringSubstr(s, 0, 6);
   if(SymbolSelect(head6, true))
      return(StringSubstr(s, 6));

   return(StringSubstr(s, 6));
}

bool CRT_SymbolReady(const string symbol, const ENUM_TIMEFRAMES tf)
{
   if(symbol == "")
      return(false);
   if(!SymbolSelect(symbol, true))
      return(false);
   // Force history for requested TF
   if(Bars(symbol, tf) < 5)
   {
      datetime t[];
      if(CopyTime(symbol, tf, 0, 20, t) < 5)
         return(false);
   }
   return(Bars(symbol, tf) >= 5);
}

// Existence check for watch-list resolve — MUST NOT use chart TF.
// Accept if the broker knows the symbol (SymbolSelect). Bar depth is
 // gated later in CRT_SymbolReady during scan for the active TF.
bool CRT_SymbolExists(const string symbol)
{
   if(symbol == "")
      return(false);

   // Already in Market Watch / terminal list
   if(SymbolInfoInteger(symbol, SYMBOL_EXIST))
   {
      SymbolSelect(symbol, true);
      return(true);
   }

   // Ask terminal to subscribe (downloads symbol spec even with 0 bars yet)
   if(SymbolSelect(symbol, true))
      return(true);

   return(false);
}

// Common broker aliases (Exness etc.) — tried after base name fails
string CRT_AliasForToken(const string token)
{
   string t = token;
   StringToUpper(t);
   if(t == "NAS100" || t == "NASDAQ" || t == "UT100")
      return("USTEC");
   if(t == "USOIL" || t == "WTI" || t == "XTIUSD")
      return("USOIL");
   if(t == "UKOIL" || t == "BRENT" || t == "XBRUSD")
      return("UKOIL");
   if(t == "GER40" || t == "GER30" || t == "DAX")
      return("DE40");
   if(t == "DJ30" || t == "DOW")
      return("US30");
   if(t == "SPX500" || t == "SP500")
      return("US500");
   return("");
}

string CRT_TryResolveOne(const string name)
{
   if(name == "")
      return("");
   if(CRT_SymbolExists(name))
      return(name);

   const string suf = CRT_ChartSymbolSuffix();
   if(suf != "")
   {
      const string withSuf = name + suf;
      if(CRT_SymbolExists(withSuf))
         return(withSuf);
   }
   return("");
}

string CRT_ResolvePairName(const string raw)
{
   string s = CRT_TrimToken(raw);
   if(s == "")
      return("");

   string resolved = CRT_TryResolveOne(s);
   if(resolved != "")
      return(resolved);

   const string alias = CRT_AliasForToken(s);
   if(alias != "" && alias != s)
   {
      resolved = CRT_TryResolveOne(alias);
      if(resolved != "")
         return(resolved);
   }
   return("");
}

// Built-in list lives in code (NOT input string) — MT5 truncates input strings at 255 chars.
string CRT_BuiltInWatchList()
{
   return
      "EURUSD,GBPUSD,USDJPY,USDCHF,AUDUSD,USDCAD,NZDUSD,"
      "EURGBP,EURJPY,GBPJPY,AUDJPY,CADJPY,CHFJPY,"
      "EURAUD,EURCAD,EURNZD,GBPAUD,GBPCAD,GBPNZD,"
      "AUDCAD,AUDCHF,AUDNZD,CADCHF,NZDCAD,NZDCHF,"
      "EURCHF,GBPCHF,NZDJPY,"
      "XAUUSD,XAGUSD,USTEC,US30,US500,DE30,"
      "DE40,UK100,JP225,FR40,HK50,AUS200,"
      "USOIL,UKOIL,BTCUSD,ETHUSD";
}

// Parse "EURUSD, GBPUSD XAUUSD;USDJPY" → unique resolved symbols
int CRT_ParsePairList(const string rawList, string &symbols[])
{
   ArrayResize(symbols, 0);
   if(rawList == "")
      return(0);

   string work = rawList;
   StringReplace(work, "\r", ",");
   StringReplace(work, "\n", ",");
   StringReplace(work, ";", ",");
   StringReplace(work, "\t", ",");
   StringReplace(work, "|", ",");
   StringReplace(work, " ", ",");

   string parts[];
   const int n = StringSplit(work, ',', parts);
   if(n <= 0)
      return(0);

   int skipped = 0;
   for(int i = 0; i < n; i++)
   {
      const string token = CRT_TrimToken(parts[i]);
      if(token == "")
         continue;

      const string resolved = CRT_ResolvePairName(token);
      if(resolved == "")
      {
         skipped++;
         PrintFormat("CRT watch skip (not on broker): %s", token);
         continue;
      }

      bool dup = false;
      for(int j = 0; j < ArraySize(symbols); j++)
      {
         if(symbols[j] == resolved)
         {
            dup = true;
            break;
         }
      }
      if(dup)
         continue;

      const int sz = ArraySize(symbols);
      if(sz >= CRT_SCAN_MAX_PAIRS)
      {
         PrintFormat("CRT watch cap %d reached — remaining pairs ignored", CRT_SCAN_MAX_PAIRS);
         break;
      }
      ArrayResize(symbols, sz + 1);
      symbols[sz] = resolved;
   }
   if(skipped > 0)
      PrintFormat("CRT watch: %d token(s) skipped (unavailable on this account)", skipped);
   return(ArraySize(symbols));
}

// Built-in (+ optional extras). Avoids MT5's 255-char input string cap.
int CRT_BuildWatchList(const bool useBuiltIn, const string extraPairs, string &symbols[])
{
   string list = "";
   if(useBuiltIn)
      list = CRT_BuiltInWatchList();
   if(extraPairs != "")
   {
      if(list != "")
         list += ",";
      list += extraPairs;
      if(StringLen(extraPairs) >= 250)
         Print("CRT WARNING: InpExtraPairs is near/over MT5's 255-char input limit — trim it");
   }
   PrintFormat("CRT watch source: built-in=%s | extra_len=%d | total_len=%d",
               (useBuiltIn ? "YES" : "NO"),
               StringLen(extraPairs),
               StringLen(list));
   return(CRT_ParsePairList(list, symbols));
}

void CRT_ApplyTolerancesForSymbol(SCRTEngineConfig &cfg,
                                  const string symbol,
                                  const int sweepPts,
                                  const int keyPts)
{
   double pt = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = _Point;
   cfg.sweepTolerancePrice    = (double)sweepPts * pt;
   cfg.keyLevelTolerancePrice = (double)keyPts * pt;
}

// Run CRT on each pair; keep ONLY live confirmed Buy/Sell (no NONE).
int CRT_ScanPairs(string &symbols[],
                  SCRTEngineConfig &cfg,
                  const int sweepPts,
                  const int keyPts,
                  SCRTScanHit &hits[])
{
   ArrayResize(hits, 0);
   const int n = ArraySize(symbols);
   const ENUM_TIMEFRAMES tf = cfg.tf;

   for(int i = 0; i < n; i++)
   {
      const string sym = symbols[i];
      if(!CRT_SymbolReady(sym, tf))
         continue;

      CRT_ApplyTolerancesForSymbol(cfg, sym, sweepPts, keyPts);

      SCRTResult r;
      CRT_RunEngine(sym, cfg, r);

      if(r.status != STATUS_CONFIRMED)
         continue;
      if(r.bias != CRT_BULLISH && r.bias != CRT_BEARISH)
         continue;

      const int h = ArraySize(hits);
      ArrayResize(hits, h + 1);
      hits[h].symbol      = sym;
      hits[h].bias        = r.bias;
      hits[h].sweeperHigh = r.confirmationHigh;
      hits[h].sweeperLow  = r.confirmationLow;
      hits[h].crtHigh     = r.crtHigh;
      hits[h].crtLow      = r.crtLow;
   }
   return(ArraySize(hits));
}

// True if price re-touches the SWEEPER candle wick (no close needed).
// BUY  → touch sweeper low wick
// SELL → touch sweeper high wick
bool CRT_SweeperWickRetouchedNow(const string symbol,
                                 const ENUM_TIMEFRAMES tf,
                                 const ENUM_CRT_BIAS bias,
                                 const double sweeperHigh,
                                 const double sweeperLow,
                                 const double sweepTol)
{
   if(bias != CRT_BULLISH && bias != CRT_BEARISH)
      return(false);
   if(sweeperHigh <= 0.0 || sweeperLow <= 0.0)
      return(false);

   const double h0 = iHigh(symbol, tf, 0);
   const double l0 = iLow(symbol, tf, 0);
   if(h0 <= 0.0 || l0 <= 0.0)
      return(false);

   if(bias == CRT_BULLISH)
      return(CRT_IsSweepLow(l0, sweeperLow, sweepTol));
   return(CRT_IsSweepHigh(h0, sweeperHigh, sweepTol));
}

// True if price touches the CRT target (opposite extreme) — no close needed.
// BUY  → touch CRT high (target)
// SELL → touch CRT low  (target)
bool CRT_TargetTouchedNow(const string symbol,
                          const ENUM_TIMEFRAMES tf,
                          const ENUM_CRT_BIAS bias,
                          const double crtHigh,
                          const double crtLow,
                          const double sweepTol)
{
   if(bias != CRT_BULLISH && bias != CRT_BEARISH)
      return(false);
   if(crtHigh <= 0.0 || crtLow <= 0.0)
      return(false);

   const double h0 = iHigh(symbol, tf, 0);
   const double l0 = iLow(symbol, tf, 0);
   if(h0 <= 0.0 || l0 <= 0.0)
      return(false);

   if(bias == CRT_BULLISH)
      return(CRT_IsSweepHigh(h0, crtHigh, sweepTol));
   return(CRT_IsSweepLow(l0, crtLow, sweepTol));
}

bool CRT_BiasTouchClearedNow(const string symbol,
                             const ENUM_TIMEFRAMES tf,
                             const ENUM_CRT_BIAS bias,
                             const double sweeperHigh,
                             const double sweeperLow,
                             const double crtHigh,
                             const double crtLow,
                             const double sweepTol)
{
   return(CRT_SweeperWickRetouchedNow(symbol, tf, bias, sweeperHigh, sweeperLow, sweepTol) ||
          CRT_TargetTouchedNow(symbol, tf, bias, crtHigh, crtLow, sweepTol));
}

string CRT_BiasSideText(const ENUM_CRT_BIAS bias)
{
   if(bias == CRT_BULLISH) return("BUY");
   if(bias == CRT_BEARISH) return("SELL");
   return("");
}

// BUY group first, then SELL; alphabetical within each group
void CRT_SortHits(SCRTScanHit &hits[])
{
   const int n = ArraySize(hits);
   for(int i = 0; i < n; i++)
   {
      for(int j = i + 1; j < n; j++)
      {
         const bool iBuy = (hits[i].bias == CRT_BULLISH);
         const bool jBuy = (hits[j].bias == CRT_BULLISH);
         bool swap = false;
         if(iBuy != jBuy)
            swap = (!iBuy && jBuy); // BUY before SELL
         else if(hits[i].symbol > hits[j].symbol)
            swap = true;
         if(swap)
         {
            SCRTScanHit tmp = hits[i];
            hits[i] = hits[j];
            hits[j] = tmp;
         }
      }
   }
}

string CRT_BuildScannerText(const ENUM_TIMEFRAMES tf,
                            const int watchedCount,
                            SCRTScanHit &hits[])
{
   string out = "CRT SCANNER | " + EnumToString(tf) + "\n";
   out += "Watching: " + IntegerToString(watchedCount) + " pair(s)\n";
   out += "----------------------------\n";

   const int n = ArraySize(hits);
   if(n <= 0)
   {
      out += "No CRT bias in list\n";
      return(out);
   }

   for(int i = 0; i < n; i++)
   {
      out += CRT_BiasSideText(hits[i].bias);
      out += "  ";
      out += hits[i].symbol;
      out += "\n";
   }
   return(out);
}

#endif
