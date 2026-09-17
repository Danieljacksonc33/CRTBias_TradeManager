//+------------------------------------------------------------------+
//| CRT_Alerts.mqh — notify on NEW confirmed CRT bias (H4 and up)    |
//+------------------------------------------------------------------+
// Rules (strict):
// - Only TFs >= H4: H4, H6, H8, H12, D1, W1, MN1.
// - Alert ONLY on a NEW confirmed BUY/SELL (not every refresh).
// - EA restart seeds current biases silently (no spam).
// - ONE chart owns alerting (ChartID lock) — extra EA copies do not fire.
// - Terminal-wide GlobalVariable fingerprint — same bias never pushed twice.
// - Channels: popup Alert(), push SendNotification(), email SendMail().
//+------------------------------------------------------------------+
#ifndef CRT_ALERTS_MQH
#define CRT_ALERTS_MQH

#include "CRT_Types.mqh"
#include "CRT_StateMachine.mqh"
#include "CRT_Scanner.mqh"

input group "=== CRT Alerts (H4+) ==="
input bool InpCRTAlertEnable = true;   // Master switch
input bool InpCRTAlertPopup  = true;   // MT5 Alert() popup + Journal
input bool InpCRTAlertPush   = true;   // Phone push (MetaQuotes ID)
input bool InpCRTAlertEmail  = false;  // Email (Tools→Options→Email)
input bool InpCRTAlertSound  = true;   // Play alert sound if popup is OFF

#define CRT_ALERT_TF_COUNT 7
#define CRT_ALERT_STATE_MAX 512
#define CRT_ALERT_OWNER_GV  "CRT_ALERT_OWNER_CHART"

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
datetime     g_crtAlertLastPoll = 0;
bool         g_crtAlertSeeded   = false;
bool         g_crtAlertIsOwner  = false;

ENUM_TIMEFRAMES CRT_AlertTfAt(const int idx)
{
   switch(idx)
   {
      case 0: return(PERIOD_H4);
      case 1: return(PERIOD_H6);
      case 2: return(PERIOD_H8);
      case 3: return(PERIOD_H12);
      case 4: return(PERIOD_D1);
      case 5: return(PERIOD_W1);
      case 6: return(PERIOD_MN1);
      default: return(PERIOD_H4);
   }
}

string CRT_AlertTfShort(const ENUM_TIMEFRAMES tf)
{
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

// Fingerprint shared by ALL EA copies in this terminal (blocks 3x push).
string CRT_AlertFingerprint(const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const datetime confT,
                            const ENUM_CRT_BIAS bias)
{
   // Must stay <= 63 chars (MT5 GlobalVariable name limit)
   return(StringFormat("CRTA_%s_%d_%d_%d",
                       symbol,
                       (int)tf,
                       (int)confT,
                       (int)bias));
}

bool CRT_AlertAlreadySent(const string fp)
{
   return(GlobalVariableCheck(fp));
}

void CRT_AlertMarkSent(const string fp)
{
   GlobalVariableSet(fp, (double)TimeCurrent());
   GlobalVariableTemp(fp);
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

// Scan one TF across watch list. fireAlerts=false → seed memory only.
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

   const int n = ArraySize(symbols);
   for(int i = 0; i < n; i++)
   {
      const string sym = symbols[i];
      // Do NOT clear memory on a temporary SymbolReady miss — that caused false re-alerts.
      if(!CRT_SymbolReady(sym, tf))
         continue;

      CRT_ApplyTolerancesForSymbol(cfg, sym, sweepPts, keyPts);

      SCRTResult r;
      CRT_RunEngine(sym, cfg, r);

      const bool live = (r.status == STATUS_CONFIRMED &&
                         (r.bias == CRT_BULLISH || r.bias == CRT_BEARISH));

      if(!live)
      {
         CRT_AlertMemClearSlot(sym, tf);
         continue;
      }

      const datetime confT = (r.confirmationTime > 0 ? r.confirmationTime : r.rangeTime);
      const string fp = CRT_AlertFingerprint(sym, tf, confT, r.bias);

      const int memIdx = CRT_AlertMemFind(sym, tf);
      bool isNew = true;
      if(memIdx >= 0 && g_crtAlertMem[memIdx].used)
      {
         isNew = (g_crtAlertMem[memIdx].bias != r.bias ||
                  g_crtAlertMem[memIdx].confirmTime != confT);
      }

      if(fireAlerts && isNew)
      {
         // Terminal-wide lock: first copy wins, others skip (fixes 3x spam).
         if(!CRT_AlertAlreadySent(fp))
         {
            CRT_AlertMarkSent(fp);
            const string side = CRT_BiasSideText(r.bias);
            const string msg = StringFormat("CRT %s %s %s",
                                            side,
                                            CRT_AlertTfShort(tf),
                                            sym);
            CRT_AlertFire(msg);
         }
      }
      else if(!fireAlerts)
      {
         // Seed: mark as already-known so no copy can spam existing biases.
         CRT_AlertMarkSent(fp);
      }

      CRT_AlertMemSet(sym, tf, r.bias, confT);
   }
}

void CRT_AlertSeedAll(string &symbols[],
                      SCRTEngineConfig &baseCfg,
                      const int sweepPts,
                      const int keyPts)
{
   CRT_AlertMemClear();
   for(int t = 0; t < CRT_ALERT_TF_COUNT; t++)
   {
      const ENUM_TIMEFRAMES tf = CRT_AlertTfAt(t);
      g_crtAlertLastBar[t] = iTime(_Symbol, tf, 1);
      CRT_AlertScanTf(symbols, baseCfg, sweepPts, keyPts, tf, false);
   }
   g_crtAlertSeeded = true;
   PrintFormat("CRT alerts seeded (silent) | H4+ | states=%d | ownerChart=%s",
               ArraySize(g_crtAlertMem), IntegerToString(ChartID()));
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

   // New closed bar on any H4+ TF → rescan that TF only
   for(int t = 0; t < CRT_ALERT_TF_COUNT; t++)
   {
      const ENUM_TIMEFRAMES tf = CRT_AlertTfAt(t);
      const datetime closed = iTime(_Symbol, tf, 1);
      if(closed <= 0)
         continue;
      if(closed == g_crtAlertLastBar[t])
         continue;

      g_crtAlertLastBar[t] = closed;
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
   g_crtAlertLastPoll = 0;
   ArrayInitialize(g_crtAlertLastBar, 0);

   if(!InpCRTAlertEnable)
   {
      Print("CRT alerts OFF");
      return;
   }

   g_crtAlertIsOwner = CRT_AlertClaimOwner();
   if(!g_crtAlertIsOwner)
   {
      // Standby: do NOT run heavy H4+ seed on every chart copy.
      PrintFormat("CRT alerts STANDBY (%s) — owner chart handles alerts",
                  IntegerToString(ChartID()));
      return;
   }

   // Ensure a 1s timer if the ball is not driving a timer
   if(!InpBallEnable)
      EventSetTimer(1);

   CRT_AlertSeedAll(symbols, baseCfg, sweepPts, keyPts);
   Print("CRT alerts ON | H4+ | single-owner");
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
   if(!InpCRTAlertEnable)
      return;

   // Non-owner: silent unless previous owner chart closed
   if(!g_crtAlertIsOwner)
   {
      if(CRT_AlertClaimOwner())
      {
         g_crtAlertIsOwner = true;
         CRT_AlertSeedAll(symbols, baseCfg, sweepPts, keyPts);
         PrintFormat("CRT alerts: chart %s took over as owner", IntegerToString(ChartID()));
      }
      else
         return;
   }

   if(!g_crtAlertSeeded)
      return;

   // Throttle: ball may fire OnTimer many times per second
   const datetime now = TimeCurrent();
   if(g_crtAlertLastPoll != 0 && (now - g_crtAlertLastPoll) < 10)
      return;
   g_crtAlertLastPoll = now;

   CRT_AlertPoll(symbols, baseCfg, sweepPts, keyPts);
}

#endif
