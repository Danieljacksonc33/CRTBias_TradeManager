//+------------------------------------------------------------------+
//| CRTBias_TradeManager.mq5 — CRTBias+Trademanager                  |
//+------------------------------------------------------------------+
#property copyright "CRTBias+Trademanager"
#property link      ""
#property version   "3.08"
#property description "CRTBias+Trademanager — CRT bias + manual trade manager"

#include "Include/CRT_Types.mqh"
#include "Include/CRT_StateMachine.mqh"
#include "Include/CRT_Scanner.mqh"
#include "Include/CRT_Dashboard.mqh"
#include "Include/CRT_Logger.mqh"
#include "Include/CRT_Lines.mqh"
#include "Include/CRT_BarCountdown.mqh"   // first Inputs group (on/off)

#include "Include/MTA_Inputs.mqh"
#define CRT_TRADE_MAGIC 880011
#include "Include/MTA_Core.mqh"
#include "Include/CF_Ball.mqh"
#include "Include/CRT_PendingCancel.mqh"
#include "Include/CRT_Alerts.mqh"

input group "=== EA Risk (Initial Deposit — strict) ==="
// Manual reference ONLY. Never auto from balance/equity/profit/loss.
input double InpInitialDeposit = 1000.0; // InitialDeposit ($) — change manually to update risk

input group "=== Take trade ==="
input bool InpTakeTrades = false; // Live OTE entry gate; keep off unless intentionally trading live
input bool InpTesterTakeTrades = true; // Tester-only OTE entry gate; does not enable live trading
input bool InpForceCloseMisalignedOte = true; // Close CRT OTE positions when active Bias/Ret no longer allows their side

#include "Include/CRT_Risk.mqh"
#include "Include/CRT_TurtleBiasWire.mqh"

input group "=== Turtle Bias (copy) ==="
input ENUM_TURTLE_BIAS_TF InpTurtleBiasTf = TURTLE_BIAS_TF_WEEKLY; // Bias TF (Weekly / Monthly / Daily)

input group "=== Pair list (scanner) ==="
// MT5 truncates input strings at 255 chars — full list is built-in (code), not here.
input bool   InpUseBuiltInWatch = true;  // majors/minors + metals + indices + BTC/ETH/oils
input string InpExtraPairs      = "";    // optional extras only (keep short)

input group "=== Key Level Detectors ==="
input bool EnableFVG               = true;
input bool EnableOrderBlock        = false; // stub detector — leave off (speed)
input bool EnableBreakerBlock      = false; // stub detector — leave off (speed)
input bool EnableSupportResistance = true;
input bool EnableOpenClose         = true;
input bool EnableAllTimeHigh       = false; // full-history ATH — heavy; off by default
input int  SR_SwingStrength        = 2;
input int  KeyLevelScanBars        = 150;   // was 300 — lighter chart/TF refresh
input bool RequireKeyBeyondExtreme = true; // key must sit fully OUTSIDE CRT range

input group "=== CRT High / Low lines (chart symbol only) ==="
input bool  InpCRTLinesEnable = true;
input bool  InpCRTPriceLabels = true;   // H/L/key LEFT of B/S (lower-right)
input color InpCRTHighColor   = clrDodgerBlue;
input color InpCRTLowColor    = clrOrangeRed;
input int   InpCRTLineWidth   = 2;
input int   InpCRTLineExtendBars = 8;

// 12:00 AM Central CLOCK arms monitor; Turtle Setup Line = Pine port on setup TF.
enum ENUM_CRT_SETUP_LINE_TF
{
   SETUP_LINE_H1  = PERIOD_H1,  // 1 Hour
   SETUP_LINE_H3  = PERIOD_H3,  // 3 Hours
   SETUP_LINE_H4  = PERIOD_H4,  // 4 Hours (default)
   SETUP_LINE_H6  = PERIOD_H6,  // 6 Hours
   SETUP_LINE_H8  = PERIOD_H8,  // 8 Hours
   SETUP_LINE_H12 = PERIOD_H12, // 12 Hours
   SETUP_LINE_D1  = PERIOD_D1,  // Daily
   SETUP_LINE_W1  = PERIOD_W1   // Weekly
};

input group "=== Turtle Setup Line (12 AM Central) ==="
input bool                   InpSetupLineEnable   = false;         // Draw Turtle Setup Line (off)
input ENUM_CRT_SETUP_LINE_TF InpSetupLineTf       = SETUP_LINE_H4; // TF (first Chicago-day bar)
input int                    InpSetupLineLookback = 2;             // Days on chart (1=today, 2=+yesterday)
input color                  InpSetupLineColor    = clrAqua;       // Line color
input int                    InpSetupLineWidth    = 1;             // Line width (Pine default 1)
input int                    InpSetupLineBars     = 20;            // (kept) unused by Turtle line
input bool                   InpSetupLineLabel    = true;          // Show "Turtle Setup" name (no price)
// 12AM Central clock → arm/scan. Line: day-open high, then lowest high above price.

input group "=== Quarterly TOs [Dango-style] ==="
input bool  InpQtoEnable         = true;   // Draw True Opens
input bool  InpQtoShowAll        = false;  // Show All Lines (history); off = latest only
input bool  InpQtoShowYear       = false;  // True Yearly Open
input bool  InpQtoShowMonth      = true;   // True Monthly Open
input bool  InpQtoShowWeek       = true;   // True Weekly Open
input bool  InpQtoShowDay        = false;  // True Daily Open
input bool  InpQtoShowLondon     = false;  // True London Open
input bool  InpQtoShowNyAm       = false;  // True NY AM Open
input bool  InpQtoShowNyPm       = false;  // True NY PM Open
input int   InpQtoLookbackDays   = 90;     // History window when Show All is on
input int   InpQtoMaxDaily       = 12;     // Max daily stubs if Show All on
input int   InpQtoWidth          = 2;      // Line Width
input int   InpQtoLineBars       = 20;     // Custom Line Length (bars)
input bool  InpQtoShowLabels     = true;   // Show Labels
input int   InpQtoUtcOffsetHours = -5;     // Time Zone hours (Dango UTC-5)
input color InpQtoClrYear        = clrGray;
input color InpQtoClrMonth       = clrPurple;     // monthly (purple)
input color InpQtoClrWeek        = clrDodgerBlue; // weekly (blue)
input color InpQtoClrDay         = clrDarkOrange; // orange
input color InpQtoClrLondon      = clrGold;
input color InpQtoClrNyAm        = clrGold;
input color InpQtoClrNyPm        = clrGold;

#include "Include/CRT_TrueOpens.mqh"

input group "=== Tolerances (default 0) ==="
input int SweepTolerancePoints    = 0;
input int KeyLevelTolerancePoints = 0;

input group "=== Waiting (implementation control) ==="
input int MaxCRTAgeCandles = 0; // 0 = unlimited

input group "=== Debug ==="
input bool EnableDebug = false;

input group "=== CRT sheet ==="
input bool   InpCrtSheetEnable = true; // Log a live entry tag on the CRT page
input string InpCrtSheetUrl    =
   "";

#include "Include/CRT_Objects.mqh"

CCRTApp g_crtApp;

int OnInit()
{
   g_crtApp.Entry.ProtectOte1Pending();
   // Clear stuck CISD arrows/lines from a prior attach that failed to wipe.
   CRT_WipeEverythingOnRemove();
   return(g_crtApp.OnInit());
}

void OnDeinit(const int reason)
{
   // Wipe CISD arrows FIRST — before any other deinit can skip/fail.
   CRT_WipeEverythingOnRemove();
   g_crtApp.OnDeinit(reason);
   CRT_WipeEverythingOnRemove(); // second pass after nested cleanup
}

void OnTimer()
{
   g_crtApp.OnTimer();
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   CRT_XmlTradeChanged();
   g_crtApp.Entry.ProtectOte1Pending();
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   g_crtApp.OnChartEvent(id, lparam, dparam, sparam);
}

void OnTick()
{
   g_crtApp.OnTick();
}
