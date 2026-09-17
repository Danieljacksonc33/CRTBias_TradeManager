//+------------------------------------------------------------------+
//| CRTBias_TradeManager.mq5 — CRTBias+Trademanager                  |
//+------------------------------------------------------------------+
#property copyright "CRTBias+Trademanager"
#property link      ""
#property version   "1.45"
#property description "CRTBias+Trademanager — CRT bias + manual trade manager"

#include "Include/CRT_Types.mqh"
#include "Include/CRT_StateMachine.mqh"
#include "Include/CRT_Scanner.mqh"
#include "Include/CRT_Dashboard.mqh"
#include "Include/CRT_Logger.mqh"
#include "Include/CRT_Lines.mqh"
#include "Include/CRT_BarCountdown.mqh"   // first Inputs group (on/off)

#include "Include/MTA_Inputs.mqh"
#include "Include/MTA_Core.mqh"
#include "Include/CF_Ball.mqh"
#include "Include/CRT_PendingCancel.mqh"
#include "Include/CRT_Alerts.mqh"

input group "=== Pair list (scanner) ==="
// MT5 truncates input strings at 255 chars — full list is built-in (code), not here.
input bool   InpUseBuiltInWatch = true;  // majors/minors + metals + indices + BTC/ETH/oils
input string InpExtraPairs      = "";    // optional extras only (keep short)

input group "=== Key Level Detectors ==="
input bool EnableFVG               = true;
input bool EnableOrderBlock        = true;
input bool EnableBreakerBlock      = true;
input bool EnableSupportResistance = true;
input bool EnableOpenClose         = true;
input bool EnableAllTimeHigh       = true;
input int  SR_SwingStrength        = 2;
input int  KeyLevelScanBars        = 300;
input bool RequireKeyBeyondExtreme = true; // key must sit fully OUTSIDE CRT range

input group "=== CRT High / Low lines (chart symbol only) ==="
input bool  InpCRTLinesEnable = true;
input bool  InpCRTPriceLabels = true;   // H/L/key LEFT of B/S (lower-right)
input color InpCRTHighColor   = clrDodgerBlue;
input color InpCRTLowColor    = clrOrangeRed;
input int   InpCRTLineWidth   = 2;
input int   InpCRTLineExtendBars = 8;

input group "=== Tolerances (default 0) ==="
input int SweepTolerancePoints    = 0;
input int KeyLevelTolerancePoints = 0;

input group "=== Waiting (implementation control) ==="
input int MaxCRTAgeCandles = 0; // 0 = unlimited

input group "=== Debug ==="
input bool EnableDebug = false;

SCRTResult       g_crt;
datetime         g_lastCRTBar = 0;
SCRTEngineConfig g_cfg;
ENUM_TIMEFRAMES  g_lastTf = PERIOD_CURRENT;

string           g_watch[];
SCRTScanHit      g_hits[];

void CRT_LoadConfigBase()
{
   g_cfg.tf                      = (ENUM_TIMEFRAMES)Period();
   g_cfg.maxBarsScan             = MathMax(50, KeyLevelScanBars);
   g_cfg.maxCRTAgeCandles        = MathMax(0, MaxCRTAgeCandles);
   g_cfg.srSwingStrength         = MathMax(1, SR_SwingStrength);
   g_cfg.enableFVG               = EnableFVG;
   g_cfg.enableOrderBlock        = EnableOrderBlock;
   g_cfg.enableBreaker           = EnableBreakerBlock;
   g_cfg.enableSR                = EnableSupportResistance;
   g_cfg.enableOC                = EnableOpenClose;
   g_cfg.enableATH               = EnableAllTimeHigh;
   g_cfg.requireKeyBeyondExtreme = RequireKeyBeyondExtreme;
   g_cfg.enableDebug             = EnableDebug;
   CRT_ApplyTolerancesForSymbol(g_cfg, _Symbol, SweepTolerancePoints, KeyLevelTolerancePoints);
}

void CRT_Refresh()
{
   CRT_LoadConfigBase();

   CRT_RunEngine(_Symbol, g_cfg, g_crt);
   CRT_LinesUpdate(g_crt, g_cfg.tf, InpCRTLinesEnable, InpCRTHighColor, InpCRTLowColor,
                   InpCRTLineWidth, InpCRTLineExtendBars);

   CRT_ScanPairs(g_watch, g_cfg, SweepTolerancePoints, KeyLevelTolerancePoints, g_hits);
   CRT_SortHits(g_hits);

   CRT_DashboardUpdate(g_crt, g_cfg.tf, ArraySize(g_watch), g_hits,
                       InpCRTPriceLabels, InpCRTHighColor, InpCRTLowColor);

   // Pendings: judged by highest-TF CRT bias for that pair (D1 > H12 > H4 …)
   CRT_SyncPendingsWithBias(g_cfg, SweepTolerancePoints, KeyLevelTolerancePoints);

   if(EnableDebug)
   {
      CRT_LogResult(true, g_crt);
      Print("CRT scanner hits=", ArraySize(g_hits), " / watched=", ArraySize(g_watch));
   }
}

// Chart TF follow — must not wait for a tick (weekend / quiet symbols looked "stuck").
bool CRT_SyncChartTimeframe()
{
   const ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf == g_lastTf)
      return(false);

   g_lastTf = tf;
   g_lastCRTBar = 0;
   CRT_LinesDelete();
   CRT_Refresh();
   g_lastCRTBar = iTime(_Symbol, tf, 1);
   return(true);
}

int OnInit()
{
   Print("CRTBias+Trademanager v1.45 | alerts H4+ | TM=", (InpMTAEnable ? "ON" : "OFF"));

   ArrayResize(g_watch, 0);
   ArrayResize(g_hits, 0);
   const int n = CRT_BuildWatchList(InpUseBuiltInWatch, InpExtraPairs, g_watch);
   PrintFormat("Pair list resolved: %d symbol(s)", n);

   CF_MTAInit();
   CF_BallInit();

   CRT_ResultClear(g_crt);
   CRT_LinesDelete();
   CRT_Refresh();

   CRT_AlertInit(g_watch, g_cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
   CRT_BarCountdownUpdate();

   // Ball uses ms timer; if ball is off, keep a 1s timer for TF sync + countdown + alerts
   if(!InpBallEnable)
      EventSetTimer(1);

   g_lastTf = (ENUM_TIMEFRAMES)Period();
   g_lastCRTBar = iTime(_Symbol, g_lastTf, 1);

   PrintFormat("Ready | TF=%s | chart=%s | hits=%d",
               EnumToString(g_lastTf),
               CRT_BiasToString(g_crt.bias),
               ArraySize(g_hits));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   CRT_BarCountdownDelete();
   CRT_AlertDeinit();
   CF_BallDeinit();
   CF_MTADeinit();
   CRT_LinesDelete();
   CRT_DashboardClear();
}

void OnTimer()
{
   // Follow chart TF even when no ticks arrive
   if(CRT_SyncChartTimeframe())
   {
      CRT_BarCountdownUpdate();
      return;
   }

   CF_BallOnTimer();
   CRT_BarCountdownOnTimer();
   CRT_AlertOnTimer(g_watch, g_cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      CRT_SyncChartTimeframe();
      CRT_BarCountdownUpdate();
   }
}

void OnTick()
{
   // Trade manager first — independent of CRT refresh cadence
   CF_ManagePositions();

   // Pending align must not wait only for this chart's new bar (higher TF can die sooner)
   if(InpCancelPendingOnBiasLoss && InpMTAEnable && OrdersTotal() > 0)
   {
      SCRTEngineConfig cfgPend = g_cfg;
      cfgPend.enableDebug = false;
      CRT_SyncPendingsWithBias(cfgPend, SweepTolerancePoints, KeyLevelTolerancePoints);
   }

   if(CRT_SyncChartTimeframe())
      return;

   const ENUM_TIMEFRAMES tf = g_lastTf;

   // Immediate clear: sweeper wick OR target touched (no close needed)
   bool touchKill = false;
   CRT_ApplyTolerancesForSymbol(g_cfg, _Symbol, SweepTolerancePoints, KeyLevelTolerancePoints);
   if(g_crt.status == STATUS_CONFIRMED &&
      CRT_BiasTouchClearedNow(_Symbol, tf, g_crt.bias,
                              g_crt.confirmationHigh, g_crt.confirmationLow,
                              g_crt.crtHigh, g_crt.crtLow,
                              g_cfg.sweepTolerancePrice))
      touchKill = true;

   if(!touchKill)
   {
      for(int i = 0; i < ArraySize(g_hits); i++)
      {
         double pt = SymbolInfoDouble(g_hits[i].symbol, SYMBOL_POINT);
         if(pt <= 0.0) pt = _Point;
         const double tol = (double)SweepTolerancePoints * pt;
         if(CRT_BiasTouchClearedNow(g_hits[i].symbol, tf, g_hits[i].bias,
                                    g_hits[i].sweeperHigh, g_hits[i].sweeperLow,
                                    g_hits[i].crtHigh, g_hits[i].crtLow, tol))
         {
            touchKill = true;
            break;
         }
      }
   }

   const datetime closedBar = iTime(_Symbol, tf, 1);
   const bool newBar = (closedBar != 0 && closedBar != g_lastCRTBar);

   if(touchKill || newBar)
   {
      if(newBar)
         g_lastCRTBar = closedBar;
      CRT_Refresh();
   }
}
