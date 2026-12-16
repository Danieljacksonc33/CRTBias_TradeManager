//+------------------------------------------------------------------+
//| CRT_Alerts.mqh — notify on NEW confirmed CRT bias                |
//+------------------------------------------------------------------+
// Rules (strict):
// - Bias TFs: H3, H4, H6, H8, H12, D1, W1, MN1 (no H2 / H1).
// - Alert ONLY on a NEW confirmed BUY/SELL (not every refresh).
// - Live-only: bias must confirm on the latest closed bar (no backlog dump).
// - CISD live-only: confirm close must be the latest closed CISD-TF bar.
// - EA restart / arm window seeds fingerprints silently (no spam).
// - ONE chart owns alerting (ChartID lock) — extra EA copies do not fire.
// - VPS-only option stops local+VPS double phone pushes.
// - Terminal-wide GlobalVariable fingerprint — same event never pushed twice.
// - Same message text is cooldown-blocked (stops popup+reload duplicates).
// - Channels: popup Alert(), push SendNotification(), email SendMail().
//+------------------------------------------------------------------+
#ifndef SANDBOX_CRT_ALERTS_MQH
#define SANDBOX_CRT_ALERTS_MQH

#include "CRT_Types.mqh"
#include "CRT_StateMachine.mqh"
#include "CRT_Scanner.mqh"

input group "=== CRT Alerts ==="
input bool InpCRTAlertEnable  = true;  // Master switch
input bool InpCRTAlertVpsOnly = true;  // Only fire on VPS (stops local+VPS doubles)
input bool InpCRTAlertPopup   = false; // MT5 Alert() popup (off = less double noise)
input bool InpCRTAlertPush    = true;  // Phone push (MetaQuotes ID)
input bool InpCRTAlertEmail   = false; // Email (Tools→Options→Email)
input bool InpCRTAlertSound   = false; // Play alert sound if popup is OFF

#define CRT_ALERT_TF_COUNT 8
#define CRT_ALERT_STATE_MAX 512
#define CRT_ALERT_OWNER_GV  "SBX_CRT_ALERT_OWNER_CHART"
#define CRT_ALERT_MSG_COOLDOWN_SEC 600

struct SCRTAlertMem
{
   string          symbol;
   ENUM_TIMEFRAMES tf;
   ENUM_CRT_BIAS   bias;
   datetime        confirmTime;
   bool            used;
};

SCRTAlertMem g_crtAlertMem[];
datetime     g_crtAlertLastBar[CRT_ALERT_TF_COUNT];
uint         g_crtAlertLastPollMs = 0;
bool         g_crtAlertSeeded   = false;
bool         g_crtAlertIsOwner  = false;
bool         g_crtSetupArmed    = false;
datetime     g_crtSetupArmAt    = 0;

ENUM_TIMEFRAMES CRT_AlertTfAt(const int idx)
{
   // H3 and higher only.
   switch(idx)
   {
      case 0: return(PERIOD_H3);
      case 1: return(PERIOD_H4);
      case 2: return(PERIOD_H6);
      case 3: return(PERIOD_H8);
      case 4: return(PERIOD_H12);
      case 5: return(PERIOD_D1);
      case 6: return(PERIOD_W1);
      case 7: return(PERIOD_MN1);
      default: return(PERIOD_H3);
   }
}

string CRT_AlertTfShort(const ENUM_TIMEFRAMES tf)
{
   if(tf == PERIOD_H1)  return("H1");
   if(tf == PERIOD_H2)  return("H2");
   if(tf == PERIOD_H3)  return("H3");
   if(tf == PERIOD_H4)  return("H4");
   if(tf == PERIOD_H6)  return("H6");
   if(tf == PERIOD_H8)  return("H8");
   if(tf == PERIOD_H12) return("H12");
   if(tf == PERIOD_D1)  return("D1");
   if(tf == PERIOD_W1)  return("W1");
   if(tf == PERIOD_MN1) return("MN1");
   return(EnumToString(tf));
}

bool CRT_AlertChartExists(const long chartId)
{
   long cid = ChartFirst();
   while(cid >= 0)
   {
      if(cid == chartId)
         return(true);
      cid = ChartNext(cid);
   }
   return(false);
}

// Exactly one attached EA copy may fire alerts.
bool CRT_AlertClaimOwner()
{
   const long me = ChartID();
   if(!GlobalVariableCheck(CRT_ALERT_OWNER_GV))
   {
      GlobalVariableSet(CRT_ALERT_OWNER_GV, (double)me);
      GlobalVariableTemp(CRT_ALERT_OWNER_GV); // die with terminal session
      return(true);
   }

   const long owner = (long)GlobalVariableGet(CRT_ALERT_OWNER_GV);
   if(owner == me)
      return(true);

   if(!CRT_AlertChartExists(owner))
   {
      GlobalVariableSet(CRT_ALERT_OWNER_GV, (double)me);
      GlobalVariableTemp(CRT_ALERT_OWNER_GV);
      return(true);
   }
   return(false);
}

void CRT_AlertReleaseOwner()
{
   if(!GlobalVariableCheck(CRT_ALERT_OWNER_GV))
      return;
   const long owner = (long)GlobalVariableGet(CRT_ALERT_OWNER_GV);
   if(owner == ChartID())
      GlobalVariableDel(CRT_ALERT_OWNER_GV);
}

bool CRT_AlertHostAllowed()
{
   if(!InpCRTAlertVpsOnly)
      return(true);
   // TERMINAL_VPS is true only when this EA is running on the hosted terminal.
   return((bool)TerminalInfoInteger(TERMINAL_VPS));
}

string CRT_AlertSymKey(const string symbol)
{
   string sym = symbol;
   StringReplace(sym, ".", "");
   StringReplace(sym, "#", "");
   StringReplace(sym, " ", "");
   StringToUpper(sym);
   // Collapse Exness-style suffixes so EURUSD / EURUSDm share one fingerprint.
   const int n = StringLen(sym);
   if(n > 1)
   {
      const ushort last = StringGetCharacter(sym, n - 1);
      if(last == 'M' || last == 'C' || last == 'I')
         sym = StringSubstr(sym, 0, n - 1);
   }
   if(StringLen(sym) > 10)
      sym = StringSubstr(sym, 0, 10);
   return(sym);
}

// Fingerprint shared by ALL EA copies in this terminal (blocks 3x push).
string CRT_AlertFingerprint(const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const datetime confT,
                            const ENUM_CRT_BIAS bias)
{
   // Must stay <= 63 chars (MT5 GlobalVariable name limit). Use I64 for confT.
   string fp = StringFormat("SBXA_%s_%d_%I64d_%d",
                            CRT_AlertSymKey(symbol),
                            (int)tf,
                            (long)confT,
                            (int)bias);
   if(StringLen(fp) > 63)
      fp = StringFormat("SBXA_%d_%I64d_%d", (int)tf, (long)confT, (int)bias);
   return(fp);
}

string CRT_AlertMsgKey(const string msg)
{
   // Short stable key from message text for cooldown GV names.
   ulong h = 14695981039346656037;
   const int n = StringLen(msg);
   for(int i = 0; i < n; i++)
   {
      h ^= (ulong)StringGetCharacter(msg, i);
      h *= 1099511628211;
   }
   return(StringFormat("SBXM_%I64u", h));
}

bool CRT_AlertAlreadySent(const string fp)
{
   return(GlobalVariableCheck(fp));
}

void CRT_AlertMarkSent(const string fp)
{
   if(fp == "" || StringLen(fp) > 63)
      return;
   GlobalVariableSet(fp, (double)TimeCurrent());
   GlobalVariableTemp(fp);
}

string CRT_SetupFingerprint(const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const datetime confT)
{
   string fp = StringFormat("SBXS_%s_%d_%I64d", CRT_AlertSymKey(symbol), (int)tf, (long)confT);
   if(StringLen(fp) > 63)
      fp = StringFormat("SBXS_%d_%I64d", (int)tf, (long)confT);
   return(fp);
}

// One CISD alert per symbol + bias TF + confirmation. Owner chart only.
// recentConfirm=true → wait for arm instead of permanently silencing.
void CRT_SetupNotify(const string msg, const string symbol,
                     const ENUM_TIMEFRAMES tf, const datetime confT,
                     const bool recentConfirm = true)
{
   const string fp = CRT_SetupFingerprint(symbol, tf, confT);

   if(!g_crtSetupArmed)
   {
      // Old backlog: fingerprint silent. Fresh fractal CISD: defer until armed.
      if(!recentConfirm && g_crtAlertIsOwner)
         CRT_AlertMarkSent(fp);
      return;
   }
   if(!g_crtAlertIsOwner || CRT_AlertAlreadySent(fp))
      return;
   CRT_AlertMarkSent(fp);
   CRT_AlertFire(msg);
}

void CRT_SetupMarkSilent(const string symbol,
                         const ENUM_TIMEFRAMES tf,
                         const datetime confT)
{
   if(!g_crtAlertIsOwner)
      return;
   CRT_AlertMarkSent(CRT_SetupFingerprint(symbol, tf, confT));
}

void CRT_TradeReadyNotify(const string msg, const string symbol,
                          const ENUM_TIMEFRAMES tf, const datetime confT)
{
   if(!InpCRTAlertEnable || !CRT_AlertHostAllowed())
      return;
   const string fp = CRT_SetupFingerprint(symbol, tf, confT);
   if(StringLen(fp) > 63 ||
      (!GlobalVariableCheck(fp) && !GlobalVariableTemp(fp)) ||
      !GlobalVariableSetOnCondition(fp, (double)MathMax(1, TimeCurrent()), 0.0))
      return;
   CRT_AlertFire(msg);
}

void CRT_SetupArm()
{
   const datetime now = TimeCurrent();
   // Longer quiet window so restart does not dump backlog CISD alerts.
   if(g_crtSetupArmAt == 0)
      g_crtSetupArmAt = now + 45;
   if(!g_crtSetupArmed && now >= g_crtSetupArmAt)
      g_crtSetupArmed = true;
}

void CRT_AlertMemClear()
{
   ArrayResize(g_crtAlertMem, 0);
}

int CRT_AlertMemFind(const string symbol, const ENUM_TIMEFRAMES tf)
{
   for(int i = 0; i < ArraySize(g_crtAlertMem); i++)
   {
      if(g_crtAlertMem[i].used &&
         g_crtAlertMem[i].symbol == symbol &&
         g_crtAlertMem[i].tf == tf)
         return(i);
   }
   return(-1);
}

void CRT_AlertMemSet(const string symbol,
                     const ENUM_TIMEFRAMES tf,
                     const ENUM_CRT_BIAS bias,
                     const datetime confirmTime)
{
   int idx = CRT_AlertMemFind(symbol, tf);
   if(idx < 0)
   {
      for(int i = 0; i < ArraySize(g_crtAlertMem); i++)
      {
         if(!g_crtAlertMem[i].used)
         {
            idx = i;
            break;
         }
      }
   }
   if(idx < 0)
   {
      if(ArraySize(g_crtAlertMem) >= CRT_ALERT_STATE_MAX)
         return;
      idx = ArraySize(g_crtAlertMem);
      ArrayResize(g_crtAlertMem, idx + 1);
   }
   g_crtAlertMem[idx].symbol      = symbol;
   g_crtAlertMem[idx].tf          = tf;
   g_crtAlertMem[idx].bias        = bias;
   g_crtAlertMem[idx].confirmTime = confirmTime;
   g_crtAlertMem[idx].used        = true;
}

void CRT_AlertMemClearSlot(const string symbol, const ENUM_TIMEFRAMES tf)
{
   const int idx = CRT_AlertMemFind(symbol, tf);
   if(idx >= 0)
      g_crtAlertMem[idx].used = false;
}

void CRT_AlertFire(const string msg)
{
   if(msg == "" || !CRT_AlertHostAllowed())
      return;

   // Same text within cooldown = ignore (covers reload / local+channels noise).
   const string mk = CRT_AlertMsgKey(msg);
   if(StringLen(mk) <= 63 && GlobalVariableCheck(mk))
   {
      const datetime prev = (datetime)GlobalVariableGet(mk);
      if(prev > 0 && (TimeCurrent() - prev) < CRT_ALERT_MSG_COOLDOWN_SEC)
      {
         Print("CRT ALERT suppressed (cooldown): ", msg);
         return;
      }
   }
   if(StringLen(mk) <= 63)
   {
      GlobalVariableSet(mk, (double)TimeCurrent());
      GlobalVariableTemp(mk);
   }

   Print("CRT ALERT: ", msg);

   if(InpCRTAlertPopup)
      Alert(msg);
   else if(InpCRTAlertSound)
      PlaySound("alert.wav");

   if(InpCRTAlertPush)
   {
      if(!SendNotification(msg))
         Print("CRT ALERT push failed — enable MetaQuotes ID in Tools→Options→Notifications");
   }

   if(InpCRTAlertEmail)
   {
      if(!SendMail("CRT Bias", msg))
         Print("CRT ALERT email failed — configure Tools→Options→Email");
   }
}

// Fire the second a CRT confirms on the just-closed H3/H4/H12… candle.
// Called from Entry Upsert (same moment journal opens) — not waiting for poll.
void CRT_BiasNotifyLive(const string symbol,
                        const ENUM_TIMEFRAMES tf,
                        const SCRTResult &r)
{
   if(!InpCRTAlertEnable || !CRT_AlertHostAllowed() || !g_crtAlertIsOwner)
      return;
   if(!CRT_BiasTfAllowed(tf))
      return;
   if(r.status != STATUS_CONFIRMED)
      return;
   if(r.bias != CRT_BULLISH && r.bias != CRT_BEARISH)
      return;

   const datetime confT = (r.confirmationTime > 0 ? r.confirmationTime : r.rangeTime);
   if(confT <= 0)
      return;

   // Only the candle that just closed on this TF (bar 1).
   const datetime bar1 = iTime(symbol, tf, 1);
   if(bar1 <= 0 || confT < bar1)
      return;

   const string fp = CRT_AlertFingerprint(symbol, tf, confT, r.bias);
   CRT_AlertMemSet(symbol, tf, r.bias, confT);
   if(CRT_AlertAlreadySent(fp))
      return;

   CRT_AlertMarkSent(fp);
   const string side = CRT_BiasSideText(r.bias);
   const int digs = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   const double pt = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double klPrice = MathMax(r.keyLevelHigh, r.keyLevelLow);
   if(pt > 0.0 && MathAbs(r.keyLevelHigh - r.keyLevelLow) >= pt * 0.5)
      klPrice = (r.bias == CRT_BEARISH)
                ? MathMin(r.keyLevelHigh, r.keyLevelLow)
                : MathMax(r.keyLevelHigh, r.keyLevelLow);
   const string msg = StringFormat("BIAS %s %s %s H=%s L=%s KL=%s",
                                   symbol,
                                   side,
                                   CRT_AlertTfShort(tf),
                                   DoubleToString(r.crtHigh, digs),
                                   DoubleToString(r.crtLow, digs),
                                   DoubleToString(klPrice, digs));
   CRT_AlertFire(msg);
}

// One symbol on one TF — fire immediately when liveNew.
void CRT_AlertScanOne(const string sym,
                      SCRTEngineConfig &cfg,
                      const int sweepPts,
                      const int keyPts,
                      const ENUM_TIMEFRAMES tf,
                      const bool fireAlerts)
{
   if(sym == "" || !CRT_SymbolReady(sym, tf))
      return;

   CRT_ApplyTolerancesForSymbol(cfg, sym, sweepPts, keyPts);

   SCRTResult r;
   CRT_RunEngine(sym, cfg, r);

   const bool live = (r.status == STATUS_CONFIRMED &&
                      (r.bias == CRT_BULLISH || r.bias == CRT_BEARISH));
   if(!live)
      return;

   const datetime confT = (r.confirmationTime > 0 ? r.confirmationTime : r.rangeTime);
   const string fp = CRT_AlertFingerprint(sym, tf, confT, r.bias);

   const int memIdx = CRT_AlertMemFind(sym, tf);
   bool isNew = true;
   if(memIdx >= 0 && g_crtAlertMem[memIdx].used)
   {
      isNew = (g_crtAlertMem[memIdx].bias != r.bias ||
               g_crtAlertMem[memIdx].confirmTime != confT);
   }

   if(isNew)
   {
      // Live-only: confirmed on the latest closed bar.
      const datetime bar1 = iTime(sym, tf, 1);
      const bool liveNew = (fireAlerts && bar1 > 0 && confT >= bar1);

      if(liveNew && !CRT_AlertAlreadySent(fp))
      {
         CRT_AlertMarkSent(fp);
         const string side = CRT_BiasSideText(r.bias);
         const int digs = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
         const double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
         double klPrice = MathMax(r.keyLevelHigh, r.keyLevelLow);
         if(pt > 0.0 && MathAbs(r.keyLevelHigh - r.keyLevelLow) >= pt * 0.5)
            klPrice = (r.bias == CRT_BEARISH)
                      ? MathMin(r.keyLevelHigh, r.keyLevelLow)
                      : MathMax(r.keyLevelHigh, r.keyLevelLow);
         const string msg = StringFormat("BIAS %s %s %s H=%s L=%s KL=%s",
                                         sym,
                                         side,
                                         CRT_AlertTfShort(tf),
                                         DoubleToString(r.crtHigh, digs),
                                         DoubleToString(r.crtLow, digs),
                                         DoubleToString(klPrice, digs));
         CRT_AlertFire(msg);
      }
      else
      {
         CRT_AlertMarkSent(fp);
      }
   }

   CRT_AlertMemSet(sym, tf, r.bias, confT);
}

// Scan one TF across watch list. Chart symbol first (instant), then the rest.
// fireAlerts=false → seed memory only.
void CRT_AlertScanTf(string &symbols[],
                     SCRTEngineConfig &baseCfg,
                     const int sweepPts,
                     const int keyPts,
                     const ENUM_TIMEFRAMES tf,
                     const bool fireAlerts)
{
   SCRTEngineConfig cfg = baseCfg;
   cfg.tf = tf;
   cfg.enableDebug = false;

   // Chart pair first so a just-closed H4 confirms → alert in the same pass.
   CRT_AlertScanOne(_Symbol, cfg, sweepPts, keyPts, tf, fireAlerts);

   const int n = ArraySize(symbols);
   for(int i = 0; i < n; i++)
   {
      const string sym = symbols[i];
      if(sym == _Symbol)
         continue;
      CRT_AlertScanOne(sym, cfg, sweepPts, keyPts, tf, fireAlerts);
   }
}

void CRT_AlertSeedAll(string &symbols[],
                      SCRTEngineConfig &baseCfg,
                      const int sweepPts,
                      const int keyPts)
{
   // Fast seed: chart symbol only across bias TFs.
   // Full-watch × 10 TFs used to freeze OnInit / TF changes for seconds.
   CRT_AlertMemClear();
   string chartOnly[1];
   chartOnly[0] = _Symbol;
   for(int t = 0; t < CRT_ALERT_TF_COUNT; t++)
   {
      const ENUM_TIMEFRAMES tf = CRT_AlertTfAt(t);
      g_crtAlertLastBar[t] = iTime(_Symbol, tf, 1);
      CRT_AlertScanTf(chartOnly, baseCfg, sweepPts, keyPts, tf, false);
   }
   // Mark remaining watch symbols as "known empty" without running CRT_RunEngine.
   // First real closed bar on each TF will scan the full list via CRT_AlertPoll.
   g_crtAlertSeeded = true;
   PrintFormat("CRT alerts seeded fast (chart only) | H3 H4 H6 H8 H12 D1 W1 MN1 | states=%d | ownerChart=%s | watch=%d",
               ArraySize(g_crtAlertMem), IntegerToString(ChartID()), ArraySize(symbols));
}

void CRT_AlertPoll(string &symbols[],
                   SCRTEngineConfig &baseCfg,
                   const int sweepPts,
                   const int keyPts)
{
   if(!InpCRTAlertEnable)
      return;
   if(!g_crtAlertSeeded || !g_crtAlertIsOwner)
      return;
   if(ArraySize(symbols) <= 0)
      return;

   // Re-claim if previous owner chart was closed
   if(!CRT_AlertClaimOwner())
   {
      g_crtAlertIsOwner = false;
      return;
   }
   g_crtAlertIsOwner = true;

   // New closed bar on any bias TF → rescan that TF only
   for(int t = 0; t < CRT_ALERT_TF_COUNT; t++)
   {
      const ENUM_TIMEFRAMES tf = CRT_AlertTfAt(t);
      const datetime closed = iTime(_Symbol, tf, 1);
      if(closed <= 0)
         continue;
      if(closed == g_crtAlertLastBar[t])
         continue;

      g_crtAlertLastBar[t] = closed;
      // Alert type 1: new confirmed bias. Type 2 (CISD complete) is CRT_SetupNotify.
      CRT_AlertScanTf(symbols, baseCfg, sweepPts, keyPts, tf, true);
   }
}

void CRT_AlertInit(string &symbols[],
                   SCRTEngineConfig &baseCfg,
                   const int sweepPts,
                   const int keyPts)
{
   g_crtAlertSeeded  = false;
   g_crtAlertIsOwner = false;
   g_crtAlertLastPollMs = 0;
   ArrayInitialize(g_crtAlertLastBar, 0);

   if(!InpCRTAlertEnable)
   {
      Print("CRT alerts OFF");
      return;
   }

   if(!CRT_AlertHostAllowed())
   {
      g_crtAlertIsOwner = false;
      Print("CRT alerts SILENT on this terminal (VPS-only mode) — pushes come from VPS");
      return;
   }

   g_crtAlertIsOwner = CRT_AlertClaimOwner();
   if(!g_crtAlertIsOwner)
   {
      // Standby: do NOT run the bias seed on every chart copy.
      PrintFormat("CRT alerts STANDBY (%s) — owner chart handles alerts",
                  IntegerToString(ChartID()));
      return;
   }

   // Ensure a 1s timer if the ball is not driving a timer
   if(!InpBallEnable)
      EventSetTimer(1);

   g_crtAlertSeeded = true;
   Print("CRT ready-trade and news alerts ON | VPS-only=",
         (InpCRTAlertVpsOnly ? "YES" : "NO"));
}

void CRT_AlertDeinit()
{
   CRT_AlertReleaseOwner();
}

void CRT_AlertOnTimer(string &symbols[],
                      SCRTEngineConfig &baseCfg,
                      const int sweepPts,
                      const int keyPts)
{
   if(!InpCRTAlertEnable || !CRT_AlertHostAllowed())
      return;

   // Non-owner: silent unless previous owner chart closed
   if(!g_crtAlertIsOwner)
   {
      if(CRT_AlertClaimOwner())
      {
         g_crtAlertIsOwner = true;
         g_crtAlertSeeded = true;
         PrintFormat("CRT alerts: chart %s took over as owner", IntegerToString(ChartID()));
      }
      else
         return;
   }

   if(!g_crtAlertSeeded)
      return;

   // Sub-second: catch TF close even if Upsert path has not run yet.
   const uint nowMs = GetTickCount();
   if(g_crtAlertLastPollMs != 0 && (nowMs - g_crtAlertLastPollMs) < 200)
      return;
   g_crtAlertLastPollMs = nowMs;

   // Setup and bias observations are not ready-to-enter alerts.
}

#endif
