//+------------------------------------------------------------------+
//| Sandbox.mq5 - Weekly CRT bias, London ladder, M1 alert, sessions |
//+------------------------------------------------------------------+
#property copyright "Sandbox"
#property version   "1.00"
#property description "Weekly-locked CRT Bias and Model One session EA"

#include <Trade/Trade.mqh>
#include "Include/TurtleBiasCopy/TurtleTypes.mqh"
#include "Include/SwingTrail.mqh"
#include "Include/CRT_OteMidStop.mqh"

enum ENUM_SANDBOX_MANUAL_SIDE
{
   SANDBOX_SIDE_BULLISH = 0,
   SANDBOX_SIDE_BEARISH = 1,
   SANDBOX_SIDE_OFF = 2
};

bool CRT_NewsBlocksTake(const string symbol)
{
   return(SandboxNewsBlocksEntry(symbol));
};

input group "=== Weekly CRT Bias ==="
input bool InpUseWeeklyBias = true; // Use active Bias; fall back to Ret Bias while Bias waits
input ENUM_SANDBOX_MANUAL_SIDE InpManualSide = SANDBOX_SIDE_BEARISH;
input bool InpShowBiasPanel = true;
input bool InpShowC1 = true;
input bool InpShowC1Mid = true;

input group "=== Model One: London 1/2/3 ==="
input bool InpShowGold = true;
input bool InpDoRotate = true;
input int InpH4Lookback = 64; // Bars scanned per source timeframe; clamped to 8..128
input color InpGoldBoxColor = C'255,165,0';
input color InpLiveLevelColor = clrLime;
input color InpLockedLevelColor = clrRed;
input color InpM1ConfirmColor = clrBlue;
input bool InpEnableM1Alert = true;

input group "=== EA Risk (Initial Deposit — strict) ==="
input double InpInitialDeposit = 1000.0; // Manual risk reference; never read from balance/equity

input group "=== CRT Entry (OTE) ==="
input bool InpEnableCrtEntry = false; // Separate toggle for the copied CRT Trade Manager entry
input bool InpEnableCrtEntryInTester = true; // Tester default; does not enable live CRT trading
input ENUM_TURTLE_BIAS_TF InpTurtleBiasTf = TURTLE_BIAS_TF_WEEKLY;

input group "=== Model 1 Entry (Sandbox London 1/2/3) ==="
input bool InpEnableModel1Entry = true;
input bool InpEnableModel1EntryInTester = true; // Tester default; Model 1 and OTE share the graph

bool SandboxCrtEntryEnabled()
{
   return((bool)MQLInfoInteger(MQL_TESTER) ?
          InpEnableCrtEntryInTester : InpEnableCrtEntry);
}

bool SandboxModel1EntryEnabled()
{
   return((bool)MQLInfoInteger(MQL_TESTER) ?
          InpEnableModel1EntryInTester : InpEnableModel1Entry);
}

input group "=== Sandbox News (Economic Calendar) ==="
input bool InpSandboxNewsEnable = true; // Block entries around HIGH-impact news
input int InpSandboxNewsMinutes = 30; // Block +/- minutes around HIGH-impact news
input bool InpSandboxNewsBeBefore = true; // Move open Sandbox SL to breakeven before news
input bool InpSandboxNewsAlert = true; // Alert once before HIGH-impact news

const bool EnableFVG = true;
const bool EnableOrderBlock = false;
const bool EnableBreakerBlock = false;
const bool EnableSupportResistance = true;
const bool EnableOpenClose = true;
const bool EnableAllTimeHigh = false;
const int SR_SwingStrength = 2;
const int KeyLevelScanBars = 150;
const bool RequireKeyBeyondExtreme = true;
const int MaxCRTAgeCandles = 0;
const int SweepTolerancePoints = 0;
const int KeyLevelTolerancePoints = 0;
const int InpSlippagePoints = 20;
const bool InpCRTLinesEnable = true;
const color InpCRTHighColor = clrDodgerBlue;
const color InpCRTLowColor = clrOrangeRed;
const int InpCRTLineWidth = 2;
const int InpCRTLineExtendBars = 8;
const ENUM_TIMEFRAMES InpSetupLineTf = PERIOD_H4;
const bool InpSetupLineEnable = false;
const int InpSetupLineLookback = 2;
const color InpSetupLineColor = clrAqua;
const int InpSetupLineWidth = 1;
const int InpSetupLineBars = 20;
const bool InpSetupLineLabel = true;
const bool InpCrtSheetEnable = false;
const string InpCrtSheetUrl = "";
const bool InpBallEnable = false;

input group "=== True Weekly Open filter ==="
input int InpQtoUtcOffsetHours = -5; // Matches CRT Bias Manager's weekly True Open time zone

input group "=== Sessions ==="
input bool InpShowSessions = true;
input bool InpShowSessionOpenClose = true;

input group "=== First Session ==="
input bool InpShowFirstSession = true;
input string InpFirstSessionName = "London: 1 AM / 2 AM CST";
input string InpFirstSessionTime = "0100-0300";
input string InpFirstSessionTimezone = "America/Chicago";
input color InpFirstSessionColor = C'126,87,194';

input group "=== Second Session ==="
input bool InpShowSecondSession = true;
input string InpSecondSessionName = "London Break: 4 AM / 5 AM / 6 AM CST";
input string InpSecondSessionTime = "0400-0700";
input string InpSecondSessionTimezone = "America/Chicago";
input color InpSecondSessionColor = C'255,152,0';

input group "=== Third Session ==="
input bool InpShowThirdSession = true;
input string InpThirdSessionName = "New York: 8 AM / 9 AM / 10 AM CST";
input string InpThirdSessionTime = "0800-1100";
input string InpThirdSessionTimezone = "America/Chicago";
input color InpThirdSessionColor = C'8,153,129';

#define SBX_MODEL1_MAGIC 880012
#define SBX_CRT_ENTRY_MAGIC 880013
#define CRT_TRADE_MAGIC SBX_CRT_ENTRY_MAGIC
bool g_sbxCrtEntryTakeTrades = false;
CTrade g_cf_trade;
bool SandboxCRTEntryPanelBiasAllows(const string symbol,
                                   const ENUM_TIMEFRAMES biasTf,
                                   const int side);

#define InpTakeTrades g_sbxCrtEntryTakeTrades
#include "Include/CRT_Types.mqh"
#include "Include/CRT_Risk.mqh"
#include "Include/Sandbox_CRT_Sheet.mqh"
#include "Include/Sandbox_CRT_XmlLog.mqh"
#include "Include/CRT_StateMachine.mqh"
#include "Include/CRT_Scanner.mqh"
#include "Include/Sandbox_CRT_Lines.mqh"
#include "Include/Sandbox_CRT_Alerts.mqh"
#include "Include/Sandbox_CRT_TurtleBiasWire.mqh"
#include "Include/Sandbox_CRT_Entry.mqh"
#undef InpTakeTrades
#undef CRT_TRADE_MAGIC

#define BIAS_NONE       0
#define BIAS_RET_BULL   1
#define BIAS_RET_BEAR   2
#define BIAS_BO_BULL    3
#define BIAS_BO_BEAR    4

#define SBX_PREFIX       "SBX_"
#define SBX_C1_BOX       "SBX_C1_BOX"
#define SBX_C1_MID       "SBX_C1_MID"
#define SBX_SWEEP        "SBX_SWEEP"
#define SBX_WEEKLY_TWO   "SBX_WEEKLY_TWO"
#define SBX_WEEKLY_TWO_LABEL "SBX_WEEKLY_TWO_LABEL"
#define SBX_PANEL_BG     "SBX_PANEL_BG"
#define SBX_PANEL_BIAS_L "SBX_PANEL_BIAS_L"
#define SBX_PANEL_BIAS_V "SBX_PANEL_BIAS_V"
#define SBX_PANEL_RET_L  "SBX_PANEL_RET_L"
#define SBX_PANEL_RET_V  "SBX_PANEL_RET_V"
#define SBX_PANEL_RISK_DIV "SBX_PANEL_RISK_DIV"
#define SBX_PANEL_MONEY  "SBX_PANEL_MONEY"
#define SBX_PANEL_ENTRY_RISK "SBX_PANEL_ENTRY_RISK"
#define SBX_PANEL_TOTAL_RISK "SBX_PANEL_TOTAL_RISK"
#define SBX_GOLD_BOX     "SBX_GOLD_BOX"
#define SBX_GOLD_LABEL   "SBX_GOLD_LABEL"
#define SBX_LEVEL1       "SBX_LEVEL_1"
#define SBX_LEVEL1_LBL   "SBX_LEVEL_1_LABEL"
#define SBX_LEVEL2       "SBX_LEVEL_2"
#define SBX_LEVEL2_LBL   "SBX_LEVEL_2_LABEL"
#define SBX_LEVEL3       "SBX_LEVEL_3"
#define SBX_LEVEL3_LBL   "SBX_LEVEL_3_LABEL"
#define SBX_CONFIRMED_LEVEL "SBX_CONFIRMED_LEVEL"
#define SBX_CONFIRMED_LEVEL_LBL "SBX_CONFIRMED_LEVEL_LABEL"
#define SBX_M1_LINE      "SBX_M1_LINE"
#define SBX_M1_LABEL     "SBX_M1_LABEL"
#define SBX_MODEL1_MAX_TP_RR 5.0
#define SBX_MODEL1_BREAK_EVEN_RR 3.0

struct SModelBar
{
   datetime openTime;
   datetime closeTime;
   double open;
   double high;
   double low;
   double close;
};

struct SLevel
{
   datetime time;
   double price;
};

struct SWeeklyDOLMark
{
   datetime time;
   double price;
};

struct SSessionTracker
{
   bool active;
   int dayKey;
   string boxName;
   string openName;
   string closeName;
   string avgName;
   string labelName;
   datetime firstBar;
   datetime lastBar;
   double openPrice;
   double closePrice;
   double high;
   double low;
   double sumClose;
   int bars;
   double currentBarClose;
};

double g_c1Open = 0.0;
double g_c1High = 0.0;
double g_c1Low = 0.0;
double g_c1Close = 0.0;
double g_c1Mid = 0.0;
datetime g_c1Time = 0;
int g_c1Side = 0;
int g_bias = BIAS_NONE;
int g_origin = BIAS_NONE;
double g_c2High = 0.0;
double g_c2Low = 0.0;
datetime g_c2Time = 0;
bool g_midReached = false;
bool g_await50 = false;
bool g_awaitResolved = false;
double g_sweepPrice = 0.0;
datetime g_sweepSweptTime = 0;
datetime g_lastWeeklyTime = 0;
int g_effectiveSide = 0;
datetime g_lastAlertTouch = 0;
datetime g_lastAlertBar = 0;
datetime g_lastChartBar = 0;
bool g_sessionsBuilt = false;
SSessionTracker g_sessions[3];
SModelBar g_m15[96];
int g_m15Count = 0;
CTrade g_trade;
CTrade g_biasExitTrade;
CCRTEntry g_sandboxCrtEntry;
SCRTEngineConfig g_sandboxCrtConfig;
string g_sandboxCrtWatch[];
datetime g_lastEntryProcessedM15 = 0;
datetime g_lastModel1SkipLogBar = 0;
datetime g_lastBEFailureLog = 0;
datetime g_sandboxNewsLastPoll = 0;
datetime g_sandboxNewsLastError = 0;
datetime g_lastBiasExitNotice = 0;

double BodyHigh(const double o, const double c) { return(MathMax(o, c)); }
double BodyLow(const double o, const double c) { return(MathMin(o, c)); }
bool HasC1() { return(g_c1Time > 0 && g_c1High >= g_c1Low); }
bool HasC2() { return(g_c2Time > g_c1Time && g_c1Time > 0 && g_c2High >= g_c2Low); }
bool IsRetBias() { return(g_bias == BIAS_RET_BULL || g_bias == BIAS_RET_BEAR); }

bool SandboxCRTEntryPanelBiasAllows(const string symbol,
                                   const ENUM_TIMEFRAMES biasTf,
                                   const int side)
{
   if(symbol != _Symbol || TurtleBiasTfNormalize(biasTf) != PERIOD_W1)
      return(true);

   int panelSide = 0;
   if(g_bias == BIAS_BO_BULL || g_bias == BIAS_RET_BULL)
      panelSide = 1;
   else if(g_bias == BIAS_BO_BEAR || g_bias == BIAS_RET_BEAR)
      panelSide = -1;
   return(panelSide != 0 && panelSide == side);
}

bool CloseInsideC1(const double c)
{
   return(HasC1() && c < g_c1High && c > g_c1Low);
}

bool ClosedBeyondC1(const double c)
{
   return(HasC1() && (c > g_c1High || c < g_c1Low));
}

bool BodyInsideC1(const double o, const double c)
{
   return(HasC1() && BodyHigh(o, c) < g_c1High && BodyLow(o, c) > g_c1Low);
}

bool CloseInsideC2(const double c)
{
   return(HasC2() && c < g_c2High && c > g_c2Low);
}

bool CloseInside1Or2(const double c)
{
   return(CloseInsideC1(c) || CloseInsideC2(c));
}

bool WickSweepHigh(const double o, const double h, const double c, const double level)
{
   return(level > 0.0 && h > level && BodyHigh(o, c) < level);
}

bool WickSweepLow(const double o, const double l, const double c, const double level)
{
   return(level > 0.0 && l < level && BodyLow(o, c) > level);
}

int NthSunday(const int year, const int month, const int n)
{
   MqlDateTime dt;
   ZeroMemory(dt);
   dt.year = year;
   dt.mon = month;
   dt.day = 1;
   datetime first = StructToTime(dt);
   TimeToStruct(first, dt);
   int firstSunday = (dt.day_of_week == 0 ? 1 : 8 - dt.day_of_week);
   return(firstSunday + (n - 1) * 7);
}

datetime MakeUtc(const int year, const int month, const int day,
                 const int hour, const int minute, const int second = 0)
{
   MqlDateTime dt;
   ZeroMemory(dt);
   dt.year = year;
   dt.mon = month;
   dt.day = day;
   dt.hour = hour;
   dt.min = minute;
   dt.sec = second;
   return(StructToTime(dt));
}

bool UsDaylightAtUtc(const datetime utc)
{
   MqlDateTime dt;
   TimeToStruct(utc, dt);
   datetime start = MakeUtc(dt.year, 3, NthSunday(dt.year, 3, 2), 7, 0);
   datetime finish = MakeUtc(dt.year, 11, NthSunday(dt.year, 11, 1), 6, 0);
   return(utc >= start && utc < finish);
}

bool CentralDaylightAtUtc(const datetime utc)
{
   MqlDateTime dt;
   TimeToStruct(utc, dt);
   datetime start = MakeUtc(dt.year, 3, NthSunday(dt.year, 3, 2), 8, 0);
   datetime finish = MakeUtc(dt.year, 11, NthSunday(dt.year, 11, 1), 7, 0);
   return(utc >= start && utc < finish);
}

int CentralOffset(const datetime utc)
{
   return(CentralDaylightAtUtc(utc) ? -5 * 3600 : -6 * 3600);
}

int EasternOffset(const datetime utc)
{
   return(UsDaylightAtUtc(utc) ? -4 * 3600 : -5 * 3600);
}

datetime BrokerToUtc(const datetime brokerTime)
{
   return(brokerTime - (TimeCurrent() - TimeGMT()));
}

datetime UtcToBroker(const datetime utc)
{
   return(utc + (TimeCurrent() - TimeGMT()));
}

string BiasWord()
{
   if(g_bias == BIAS_BO_BULL)
      return("Bullish");
   if(g_bias == BIAS_BO_BEAR)
      return("Bearish");
   return("Waiting");
}

string RetWord()
{
   if(g_bias == BIAS_RET_BULL)
      return("Bullish");
   if(g_bias == BIAS_RET_BEAR)
      return("Bearish");
   return("Waiting");
}

color BiasColor()
{
   if(g_bias == BIAS_BO_BULL)
      return(clrLime);
   if(g_bias == BIAS_BO_BEAR)
      return(clrRed);
   return(clrGray);
}

color RetColor()
{
   if(g_bias == BIAS_RET_BULL)
      return(clrLime);
   if(g_bias == BIAS_RET_BEAR)
      return(clrRed);
   return(clrGray);
}

void DeleteObjectIfExists(const string name)
{
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);
}

void SetTrend(const string name, const datetime t1, const double p1,
              const datetime t2, const double p2, const color clr,
              const int width, const ENUM_LINE_STYLE style = STYLE_SOLID)
{
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2))
         return;
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   }
   ObjectMove(0, name, 0, t1, p1);
   ObjectMove(0, name, 1, t2, p2);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
}

void SetLabel(const string name, const string text, const color clr,
              const ENUM_BASE_CORNER corner, const int x, const int y,
              const int fontSize, const string font = "Arial")
{
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
         return;
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   }
   ObjectSetInteger(0, name, OBJPROP_CORNER, corner);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR,
                    corner == CORNER_RIGHT_UPPER ? ANCHOR_RIGHT_UPPER : ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void UpdateBiasPanel()
{
   // The Manager owns a separate upper-right card; avoid stacking both dashboards.
   if(!InpShowBiasPanel || ObjectFind(0, "CRT_TB_BG") >= 0)
   {
      DeleteObjectIfExists(SBX_PANEL_BG);
      DeleteObjectIfExists(SBX_PANEL_BIAS_L);
      DeleteObjectIfExists(SBX_PANEL_BIAS_V);
      DeleteObjectIfExists(SBX_PANEL_RET_L);
      DeleteObjectIfExists(SBX_PANEL_RET_V);
      DeleteObjectIfExists(SBX_PANEL_RISK_DIV);
      DeleteObjectIfExists(SBX_PANEL_MONEY);
      DeleteObjectIfExists(SBX_PANEL_ENTRY_RISK);
      DeleteObjectIfExists(SBX_PANEL_TOTAL_RISK);
      return;
   }
   if(ObjectFind(0, SBX_PANEL_BG) < 0)
   {
      ObjectCreate(0, SBX_PANEL_BG, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_XDISTANCE, 8);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_YDISTANCE, 30);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_XSIZE, 210);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_YSIZE, 142);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_BGCOLOR, C'16,20,24');
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_COLOR, C'16,20,24');
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_BACK, false);
   ObjectSetInteger(0, SBX_PANEL_BG, OBJPROP_ZORDER, 10);

   SetLabel(SBX_PANEL_BIAS_L, "Bias [W]", clrSilver, CORNER_RIGHT_UPPER, 92, 40, 9);
   SetLabel(SBX_PANEL_BIAS_V, BiasWord(), BiasColor(), CORNER_RIGHT_UPPER, 18, 40, 9);
   SetLabel(SBX_PANEL_RET_L, "Ret Bias [W]", clrSilver, CORNER_RIGHT_UPPER, 92, 62, 9);
   SetLabel(SBX_PANEL_RET_V, RetWord(), RetColor(), CORNER_RIGHT_UPPER, 18, 62, 9);

   SCRTDepositRisk risk;
   CRT_DepositRiskCalc(risk);
   SetLabel(SBX_PANEL_RISK_DIV, "· · · · · · · ·", clrDimGray,
            CORNER_RIGHT_UPPER, 18, 82, 9);
   SetLabel(SBX_PANEL_MONEY,
            StringFormat("Money  $%s  %s",
                         DoubleToString(risk.initialDeposit, 0),
                         CRT_RiskBracketLabel(risk.bracket)),
            C'235,242,255', CORNER_RIGHT_UPPER, 18, 100, 9);
   SetLabel(SBX_PANEL_ENTRY_RISK,
            "Entry  $" + DoubleToString(risk.riskPerEntry, 0),
            C'80,235,190', CORNER_RIGHT_UPPER, 18, 122, 9);
   SetLabel(SBX_PANEL_TOTAL_RISK,
            "Total  $" + DoubleToString(risk.totalRisk, 0),
            C'235,242,255', CORNER_RIGHT_UPPER, 18, 144, 9);
}

void ClearSandboxDashboard()
{
   DeleteObjectIfExists(SBX_PANEL_BG);
   DeleteObjectIfExists(SBX_PANEL_BIAS_L);
   DeleteObjectIfExists(SBX_PANEL_BIAS_V);
   DeleteObjectIfExists(SBX_PANEL_RET_L);
   DeleteObjectIfExists(SBX_PANEL_RET_V);
   DeleteObjectIfExists(SBX_PANEL_RISK_DIV);
   DeleteObjectIfExists(SBX_PANEL_MONEY);
   DeleteObjectIfExists(SBX_PANEL_ENTRY_RISK);
   DeleteObjectIfExists(SBX_PANEL_TOTAL_RISK);
   ChartRedraw(0);
}

void DrawWeeklyObjects()
{
   if(HasC1() && InpShowC1)
   {
      datetime endTime = g_c1Time + 7 * 86400;
      if(ObjectFind(0, SBX_C1_BOX) < 0)
      {
         ObjectCreate(0, SBX_C1_BOX, OBJ_RECTANGLE, 0, g_c1Time, g_c1High,
                      endTime, g_c1Low);
         ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_FILL, true);
         ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_BACK, true);
      }
      ObjectMove(0, SBX_C1_BOX, 0, g_c1Time, g_c1High);
      ObjectMove(0, SBX_C1_BOX, 1, endTime, g_c1Low);
      ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_COLOR, clrTeal);
      ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, SBX_C1_BOX, OBJPROP_TIMEFRAMES,
                       OBJ_PERIOD_H4 | OBJ_PERIOD_W1);
   }
   else
      DeleteObjectIfExists(SBX_C1_BOX);

   datetime c1End = g_c1Time + 7 * 86400;
   if(HasC1() && InpShowC1Mid && g_c1Mid > 0.0)
   {
      SetTrend(SBX_C1_MID, g_c1Time, g_c1Mid, c1End, g_c1Mid, clrOrange, 2);
      ObjectSetInteger(0, SBX_C1_MID, OBJPROP_TIMEFRAMES,
                       OBJ_PERIOD_H4 | OBJ_PERIOD_W1);
   }
   else
      DeleteObjectIfExists(SBX_C1_MID);

   if(HasC1() && g_sweepPrice > 0.0 && g_sweepSweptTime > 0 && HasC2())
      SetTrend(SBX_SWEEP, g_sweepSweptTime, g_sweepPrice, c1End,
               g_sweepPrice, clrRed, 2);
   else
      DeleteObjectIfExists(SBX_SWEEP);
}

bool ProcessWeeklyBar(const MqlRates &bar, const MqlRates &previous,
                      const bool redraw)
{
   datetime weeklyTime = bar.time;
   if(weeklyTime <= 0 || weeklyTime == g_lastWeeklyTime)
      return(false);

   g_lastWeeklyTime = weeklyTime;
   double o = bar.open;
   double h = bar.high;
   double l = bar.low;
   double c = bar.close;
   double prevH = previous.high;
   double prevL = previous.low;
   double c1BodyLo = BodyLow(g_c1Open, g_c1Close);
   double c1BodyHi = BodyHigh(g_c1Open, g_c1Close);

   bool tradesThroughBody =
      g_c1Side < 0 ? (HasC1() && c1BodyLo > 0.0 && l < c1BodyLo) :
      g_c1Side > 0 ? (HasC1() && c1BodyHi > 0.0 && h > c1BodyHi) : false;
   bool retArm = weeklyTime != g_c1Time && HasC1() && g_c1Side != 0 &&
      BodyInsideC1(o, c) &&
      (g_c1Side < 0 ? WickSweepLow(o, l, c, g_c1Low) :
       WickSweepHigh(o, h, c, g_c1High));
   bool hits50 = g_c1Mid > 0.0 &&
      (g_c1Side < 0 ? (h >= g_c1Mid || c >= g_c1Mid) :
       g_c1Side > 0 ? (l <= g_c1Mid || c <= g_c1Mid) : false);
   bool shouldAwait =
      g_c1Side < 0 ? (g_bias == BIAS_RET_BULL || g_bias == BIAS_BO_BEAR) :
      g_c1Side > 0 ? (g_bias == BIAS_RET_BEAR || g_bias == BIAS_BO_BULL) : false;
   bool startsBreaking =
      g_c1Side < 0 ? ((g_c1Low > 0.0 && l < g_c1Low) ||
                      (HasC2() && l < g_c2Low)) :
      g_c1Side > 0 ? ((g_c1High > 0.0 && h > g_c1High) ||
                      (HasC2() && h > g_c2High)) : false;

   if(!HasC1())
   {
      g_c1Open = o;
      g_c1High = h;
      g_c1Low = l;
      g_c1Close = c;
      g_c1Mid = l + (h - l) * 0.5;
      g_c1Time = weeklyTime;
      g_midReached = false;
      g_sweepPrice = 0.0;
      g_sweepSweptTime = 0;
      g_await50 = false;
      g_awaitResolved = false;
      g_c2Time = 0;
      g_c2High = 0.0;
      g_c2Low = 0.0;
      g_bias = BIAS_NONE;
      g_origin = BIAS_NONE;
      g_c1Side = (c > o ? 1 : c < o ? -1 : 0);
   }
   else
   {
      bool doCommit = false;

      if(g_bias == BIAS_NONE && g_await50)
      {
         if(ClosedBeyondC1(c))
            doCommit = true;
         else if(retArm)
         {
            if(g_c1Side < 0)
            {
               g_sweepPrice = g_c1Low;
               g_sweepSweptTime = g_c1Time;
               g_c2Time = weeklyTime;
               g_c2High = h;
               g_c2Low = l;
               g_origin = BIAS_BO_BEAR;
               g_bias = BIAS_RET_BULL;
            }
            else if(g_c1Side > 0)
            {
               g_sweepPrice = g_c1High;
               g_sweepSweptTime = g_c1Time;
               g_c2Time = weeklyTime;
               g_c2High = h;
               g_c2Low = l;
               g_origin = BIAS_BO_BULL;
               g_bias = BIAS_RET_BEAR;
            }
            g_await50 = false;
         }
         else if(tradesThroughBody || startsBreaking ||
                 ((h > g_c1High || l < g_c1Low) && CloseInsideC1(c)))
         {
            if(g_c1Side < 0)
            {
               g_bias = BIAS_BO_BEAR;
               g_origin = BIAS_BO_BEAR;
            }
            else if(g_c1Side > 0)
            {
               g_bias = BIAS_BO_BULL;
               g_origin = BIAS_BO_BULL;
            }
            g_await50 = false;
            g_awaitResolved = true;
         }
      }
      else if(retArm &&
              (g_bias == BIAS_NONE || g_bias == BIAS_BO_BEAR || g_bias == BIAS_BO_BULL))
      {
         if(g_c1Side < 0)
         {
            g_sweepPrice = g_c1Low;
            g_sweepSweptTime = g_c1Time;
            g_c2Time = weeklyTime;
            g_c2High = h;
            g_c2Low = l;
            g_origin = BIAS_BO_BEAR;
            g_bias = BIAS_RET_BULL;
         }
         else if(g_c1Side > 0)
         {
            g_sweepPrice = g_c1High;
            g_sweepSweptTime = g_c1Time;
            g_c2Time = weeklyTime;
            g_c2High = h;
            g_c2Low = l;
            g_origin = BIAS_BO_BULL;
            g_bias = BIAS_RET_BEAR;
         }
      }
      else if(g_bias == BIAS_NONE)
      {
         if(ClosedBeyondC1(c))
            doCommit = true;
         else if(tradesThroughBody)
         {
            if(g_c1Side < 0)
            {
               g_bias = BIAS_BO_BEAR;
               g_origin = BIAS_BO_BEAR;
            }
            else if(g_c1Side > 0)
            {
               g_bias = BIAS_BO_BULL;
               g_origin = BIAS_BO_BULL;
            }
         }
      }
      else if(IsRetBias())
      {
         if(ClosedBeyondC1(c))
            doCommit = true;
         else if(tradesThroughBody || startsBreaking)
         {
            if(g_c1Side < 0)
            {
               g_bias = BIAS_BO_BEAR;
               g_origin = BIAS_BO_BEAR;
            }
            else if(g_c1Side > 0)
            {
               g_bias = BIAS_BO_BULL;
               g_origin = BIAS_BO_BULL;
            }
         }
         else if(shouldAwait && hits50)
         {
            if(!g_awaitResolved)
            {
               g_bias = BIAS_NONE;
               g_await50 = true;
               g_midReached = true;
               g_origin = (g_c1Side < 0 ? BIAS_BO_BEAR :
                           g_c1Side > 0 ? BIAS_BO_BULL : g_origin);
            }
         }
         else if(CloseInside1Or2(c))
         {
            if(g_bias == BIAS_RET_BULL && g_c1Side < 0)
            {
               if(WickSweepHigh(o, h, c, g_c1High))
               {
                  g_sweepPrice = g_c1High;
                  g_sweepSweptTime = g_c1Time;
                  g_bias = BIAS_BO_BEAR;
                  g_origin = BIAS_BO_BEAR;
               }
               else if(HasC2() && WickSweepHigh(o, h, c, g_c2High))
               {
                  g_sweepPrice = g_c2High;
                  g_sweepSweptTime = g_c2Time;
                  g_bias = BIAS_BO_BEAR;
                  g_origin = BIAS_BO_BEAR;
               }
            }
            else if(g_bias == BIAS_RET_BEAR && g_c1Side > 0)
            {
               if(WickSweepLow(o, l, c, g_c1Low))
               {
                  g_sweepPrice = g_c1Low;
                  g_sweepSweptTime = g_c1Time;
                  g_bias = BIAS_BO_BULL;
                  g_origin = BIAS_BO_BULL;
               }
               else if(HasC2() && WickSweepLow(o, l, c, g_c2Low))
               {
                  g_sweepPrice = g_c2Low;
                  g_sweepSweptTime = g_c2Time;
                  g_bias = BIAS_BO_BULL;
                  g_origin = BIAS_BO_BULL;
               }
            }
         }
      }
      else if(g_bias == BIAS_BO_BEAR || g_bias == BIAS_BO_BULL)
      {
         if(ClosedBeyondC1(c))
            doCommit = true;
         else if(tradesThroughBody)
         {
            if(g_c1Side < 0)
            {
               g_bias = BIAS_BO_BEAR;
               g_origin = BIAS_BO_BEAR;
            }
            else if(g_c1Side > 0)
            {
               g_bias = BIAS_BO_BULL;
               g_origin = BIAS_BO_BULL;
            }
         }
         else if(shouldAwait && hits50)
         {
            if(!g_awaitResolved)
            {
               g_bias = BIAS_NONE;
               g_await50 = true;
               g_midReached = true;
               g_origin = (g_c1Side < 0 ? BIAS_BO_BEAR :
                           g_c1Side > 0 ? BIAS_BO_BULL : g_origin);
            }
         }
      }

      if(g_await50 && g_bias == BIAS_NONE)
      {
         if(ClosedBeyondC1(c))
            doCommit = true;
         else if(retArm)
         {
            if(g_c1Side < 0)
            {
               g_sweepPrice = g_c1Low;
               g_sweepSweptTime = g_c1Time;
               g_c2Time = weeklyTime;
               g_c2High = h;
               g_c2Low = l;
               g_origin = BIAS_BO_BEAR;
               g_bias = BIAS_RET_BULL;
            }
            else if(g_c1Side > 0)
            {
               g_sweepPrice = g_c1High;
               g_sweepSweptTime = g_c1Time;
               g_c2Time = weeklyTime;
               g_c2High = h;
               g_c2Low = l;
               g_origin = BIAS_BO_BULL;
               g_bias = BIAS_RET_BEAR;
            }
            g_await50 = false;
         }
         else if(tradesThroughBody || startsBreaking ||
                 ((h > g_c1High || l < g_c1Low) && CloseInsideC1(c)))
         {
            if(g_c1Side < 0)
            {
               g_bias = BIAS_BO_BEAR;
               g_origin = BIAS_BO_BEAR;
            }
            else if(g_c1Side > 0)
            {
               g_bias = BIAS_BO_BULL;
               g_origin = BIAS_BO_BULL;
            }
            g_await50 = false;
            g_awaitResolved = true;
         }
      }

      if(doCommit)
      {
         g_c1Open = o;
         g_c1High = h;
         g_c1Low = l;
         g_c1Close = c;
         g_c1Mid = l + (h - l) * 0.5;
         g_c1Time = weeklyTime;
         g_midReached = false;
         g_sweepPrice = 0.0;
         g_sweepSweptTime = 0;
         g_await50 = false;
         g_awaitResolved = false;
         g_c2Time = 0;
         g_c2High = 0.0;
         g_c2Low = 0.0;
         int newSide = 0;
         if(prevH >= prevL && prevL > 0.0)
         {
            if(c > prevH)
               newSide = 1;
            else if(c < prevL)
               newSide = -1;
         }
         if(newSide == 0)
            newSide = (c > o ? 1 : c < o ? -1 : 0);
         g_c1Side = newSide;
         if(newSide > 0)
         {
            g_bias = BIAS_BO_BULL;
            g_origin = BIAS_BO_BULL;
         }
         else if(newSide < 0)
         {
            g_bias = BIAS_BO_BEAR;
            g_origin = BIAS_BO_BEAR;
         }
      }

      if(!g_midReached && weeklyTime != g_c1Time && g_c1Mid > 0.0 &&
         l <= g_c1Mid && h >= g_c1Mid)
         g_midReached = true;

      if(retArm && g_bias != BIAS_NONE && weeklyTime != g_c1Time &&
         BodyInsideC1(o, c))
      {
         g_c2Time = weeklyTime;
         g_c2High = h;
         g_c2Low = l;
      }
   }

   if(redraw)
   {
      DrawWeeklyObjects();
      UpdateBiasPanel();
   }
   return(true);
}

bool UpdateWeeklyBias()
{
   MqlRates weekly[];
   ArraySetAsSeries(weekly, true);
   int copied = CopyRates(_Symbol, PERIOD_W1, 0, 3, weekly);
   if(copied < 3)
      return(false);
   return(ProcessWeeklyBar(weekly[1], weekly[2], true));
}

void InitializeWeeklyHistory()
{
   MqlRates weekly[];
   ArraySetAsSeries(weekly, true);
   int copied = CopyRates(_Symbol, PERIOD_W1, 0, 2000, weekly);
   if(copied < 3)
      return;
   MqlRates empty;
   ZeroMemory(empty);
   for(int sh = copied - 1; sh >= 1; sh--)
   {
      MqlRates previous = empty;
      if(sh + 1 < copied)
         previous = weekly[sh + 1];
      ProcessWeeklyBar(weekly[sh], previous, false);
   }
   DrawWeeklyObjects();
   UpdateBiasPanel();
}

int BoundedLevelLookback()
{
   return(MathMax(8, MathMin(128, InpH4Lookback)));
}

int ZoneOffset(const datetime utc, const string timezone)
{
   if(StringFind(timezone, "Chicago") >= 0)
      return(CentralOffset(utc));
   if(StringFind(timezone, "New_York") >= 0)
      return(EasternOffset(utc));
   if(StringFind(timezone, "GMT") == 0 && StringLen(timezone) > 3)
      return((int)StringToInteger(StringSubstr(timezone, 3)) * 3600);
   return(0);
}

bool IsSupportedTimezone(const string timezone)
{
   if(timezone == "America/Chicago" || timezone == "America/New_York")
      return(true);
   if(StringFind(timezone, "GMT") == 0 && StringLen(timezone) >= 4)
   {
      string value = StringSubstr(timezone, 3);
      int firstDigit = 0;
      ushort firstChar = StringGetCharacter(value, 0);
      if(firstChar == '+' || firstChar == '-')
         firstDigit = 1;
      if(firstDigit >= StringLen(value))
         return(false);
      for(int i = firstDigit; i < StringLen(value); i++)
      {
         ushort c = StringGetCharacter(value, i);
         if(c < '0' || c > '9')
            return(false);
      }
      int offset = (int)StringToInteger(value);
      return(offset >= -14 && offset <= 14);
   }
   return(false);
}

datetime WallToUtc(const int year, const int month, const int day,
                   const int hour, const int minute, const string timezone)
{
   datetime wall = MakeUtc(year, month, day, hour, minute);
   datetime utc = wall - ZoneOffset(wall, timezone);
   utc = wall - ZoneOffset(utc, timezone);
   return(utc);
}

bool LocalDateTime(const datetime brokerTime, const string timezone,
                   MqlDateTime &local)
{
   if(brokerTime <= 0)
      return(false);
   datetime utc = BrokerToUtc(brokerTime);
   TimeToStruct(utc + ZoneOffset(utc, timezone), local);
   return(true);
}

bool IsGoldM15(const datetime brokerTime)
{
   MqlDateTime c;
   return(LocalDateTime(brokerTime, "America/Chicago", c) &&
          c.hour == 0 && c.min == 45);
}

bool IsWatchM15(const datetime brokerTime);

int SelectedModelSide()
{
   if(InpUseWeeklyBias)
   {
      if(g_bias == BIAS_BO_BULL || g_bias == BIAS_RET_BULL)
         return(1);
      if(g_bias == BIAS_BO_BEAR || g_bias == BIAS_RET_BEAR)
         return(-1);
      return(0);
   }
   if(InpManualSide == SANDBOX_SIDE_BULLISH)
      return(1);
   if(InpManualSide == SANDBOX_SIDE_BEARISH)
      return(-1);
   return(0);
}

int SelectedCrtEntrySide()
{
   int biasDir = 0;
   int retDir = 0;
   CCRTTurtleBias panel;
   panel.Dirs(_Symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf, biasDir, retDir);
   int side = (biasDir != 0 ? biasDir : retDir);
   if(side != 0 &&
      !SandboxCRTEntryPanelBiasAllows(_Symbol,
                                      (ENUM_TIMEFRAMES)InpTurtleBiasTf,
                                      side))
      return(0);
   return(side);
}

void ManageBiasFlipExits()
{
   const int model1Side = SelectedModelSide();
   const int crtEntrySide = SelectedCrtEntrySide();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket) ||
         PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;

      const long magic = PositionGetInteger(POSITION_MAGIC);
      int allowedSide = 0;
      string strategy = "";
      if(magic == SBX_MODEL1_MAGIC)
      {
         allowedSide = model1Side;
         strategy = "Model 1";
      }
      else if(magic == SBX_CRT_ENTRY_MAGIC)
      {
         allowedSide = crtEntrySide;
         strategy = "CRT Entry";
      }
      if(allowedSide == 0)
         continue;

      const ENUM_POSITION_TYPE type =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      const int positionSide = (type == POSITION_TYPE_BUY ? 1 : -1);
      if(positionSide == allowedSide)
         continue;

      const double floatingProfit = PositionGetDouble(POSITION_PROFIT) +
                                    PositionGetDouble(POSITION_SWAP);
      if(floatingProfit <= 0.0)
      {
         const datetime now = TimeCurrent();
         if(g_lastBiasExitNotice == 0 || now - g_lastBiasExitNotice >= 60)
         {
            PrintFormat("Sandbox bias changed to %s; keeping losing %s position #%I64u open (floating P/L %.2f) until its existing stop/target closes it.",
                        (allowedSide > 0 ? "Bullish" : "Bearish"),
                        strategy, ticket, floatingProfit);
            g_lastBiasExitNotice = now;
         }
         continue;
      }

      g_biasExitTrade.SetExpertMagicNumber((ulong)magic);
      g_biasExitTrade.SetDeviationInPoints(20);
      g_biasExitTrade.SetTypeFillingBySymbol(_Symbol);
      const bool sent = g_biasExitTrade.PositionClose(ticket);
      const uint retcode = g_biasExitTrade.ResultRetcode();
      if(!sent || (retcode != TRADE_RETCODE_DONE &&
                   retcode != TRADE_RETCODE_DONE_PARTIAL))
      {
         const datetime now = TimeCurrent();
         if(g_lastBiasExitNotice == 0 || now - g_lastBiasExitNotice >= 5)
         {
            PrintFormat("Sandbox bias reversal close failed for %s position #%I64u: retcode=%u (%s).",
                        strategy, ticket, retcode,
                        g_biasExitTrade.ResultRetcodeDescription());
            g_lastBiasExitNotice = now;
         }
         continue;
      }

      PrintFormat("Sandbox bias changed to %s; closed profitable %s position #%I64u (floating P/L %.2f).",
                  (allowedSide > 0 ? "Bullish" : "Bearish"),
                  strategy, ticket, floatingProfit);
   }
}

void ResetModelDrawing()
{
   DeleteObjectIfExists(SBX_GOLD_BOX);
   DeleteObjectIfExists(SBX_GOLD_LABEL);
   DeleteObjectIfExists(SBX_LEVEL1);
   DeleteObjectIfExists(SBX_LEVEL1_LBL);
   DeleteObjectIfExists(SBX_LEVEL2);
   DeleteObjectIfExists(SBX_LEVEL2_LBL);
   DeleteObjectIfExists(SBX_LEVEL3);
   DeleteObjectIfExists(SBX_LEVEL3_LBL);
   DeleteObjectIfExists(SBX_CONFIRMED_LEVEL);
   DeleteObjectIfExists(SBX_CONFIRMED_LEVEL_LBL);
   DeleteObjectIfExists(SBX_M1_LINE);
   DeleteObjectIfExists(SBX_M1_LABEL);
}

void LoadModelHistory()
{
   g_m15Count = 0;

   MqlRates m15Rates[];
   ArraySetAsSeries(m15Rates, true);
   int m15Copied = CopyRates(_Symbol, PERIOD_M15, 0, 160, m15Rates);
   int m15Oldest = MathMin(m15Copied - 1, 96);
   for(int sh = m15Oldest; sh >= 1 && g_m15Count < 96; sh--)
   {
      SModelBar b;
      b.openTime = m15Rates[sh].time;
      b.closeTime = b.openTime + 15 * 60;
      b.open = m15Rates[sh].open;
      b.high = m15Rates[sh].high;
      b.low = m15Rates[sh].low;
      b.close = m15Rates[sh].close;
      g_m15[g_m15Count++] = b;
   }
}

bool FindOldLiquidityLevel(const datetime referenceTime,
                           const double referencePrice, const int side,
                           const bool firstLevel, datetime &levelTime,
                           double &levelPrice, ENUM_TIMEFRAMES &levelTf)
{
   levelTime = 0;
   levelPrice = 0.0;
   levelTf = PERIOD_CURRENT;
   if(referenceTime <= 0 || referencePrice <= 0.0 || side == 0)
      return(false);

   const ENUM_TIMEFRAMES sourceTimeframes[] = {
      PERIOD_H4, PERIOD_D1, PERIOD_MN1
   };
   for(int timeframeIndex = 0;
       timeframeIndex < ArraySize(sourceTimeframes);
       timeframeIndex++)
   {
      ENUM_TIMEFRAMES timeframe = sourceTimeframes[timeframeIndex];
      MqlRates rates[];
      ArraySetAsSeries(rates, true);
      int copied = CopyRates(_Symbol, timeframe, 1, BoundedLevelLookback(), rates);
      for(int barIndex = 0; barIndex < copied; barIndex++)
      {
         datetime barOpenTime = rates[barIndex].time;
         datetime barCloseTime = (barIndex == 0 ?
            iTime(_Symbol, timeframe, 0) : rates[barIndex - 1].time);
         if(barOpenTime <= 0 || barCloseTime <= 0 ||
            barOpenTime >= referenceTime || barCloseTime > referenceTime)
            continue;

         double extreme = (side > 0 ? rates[barIndex].low : rates[barIndex].high);
         bool qualifies = (side > 0 ?
            (firstLevel ? extreme <= referencePrice : extreme < referencePrice) :
            (firstLevel ? extreme >= referencePrice : extreme > referencePrice));
         if(extreme <= 0.0 || !qualifies || barOpenTime <= levelTime)
            continue;

         levelTime = barOpenTime;
         levelPrice = extreme;
         levelTf = timeframe;
      }
   }
   return(levelTime > 0 && levelPrice > 0.0);
}

bool FindFirstOldLiquidityLevel(const datetime goldTime, const double goldExtreme,
                                const int side, datetime &levelTime,
                                double &levelPrice, ENUM_TIMEFRAMES &levelTf)
{
   return(FindOldLiquidityLevel(goldTime, goldExtreme, side, true,
                                levelTime, levelPrice, levelTf));
}

bool FindNextOldLiquidityLevel(const datetime previousTime,
                               const double previousPrice, const int side,
                               datetime &levelTime, double &levelPrice,
                               ENUM_TIMEFRAMES &levelTf)
{
   return(FindOldLiquidityLevel(previousTime, previousPrice, side, false,
                                levelTime, levelPrice, levelTf));
}

bool TouchesLevel(const double high, const double low, const double level,
                  const int side)
{
   if(level <= 0.0)
      return(false);
   return(side < 0 ? high >= level : low <= level);
}

bool EngulfsTap(const double close, const double tapHigh, const double tapLow,
                const int side)
{
   if(tapHigh <= 0.0 || tapLow <= 0.0)
      return(false);
   return(side < 0 ? close < tapLow : close > tapHigh);
}

int FindM15Bar(const datetime openTime)
{
   for(int i = 0; i < g_m15Count; i++)
      if(g_m15[i].openTime == openTime)
         return(i);
   return(-1);
}

double Model1RiskMoney()
{
   return(CRT_RiskPerEntry());
}

int Model1VolumeDigits(const double step)
{
   int digits = 0;
   double probe = step;
   while(digits < 8 && MathAbs(probe - MathRound(probe)) > 1.0e-8)
   {
      probe *= 10.0;
      digits++;
   }
   return(digits);
}

bool CalculateModel1Lots(const bool isBuy, const double entryPrice,
                         const double stopPrice, double &lotsOut)
{
   lotsOut = 0.0;
   double riskMoney = Model1RiskMoney();
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(riskMoney <= 0.0 || point <= 0.0 ||
      MathAbs(entryPrice - stopPrice) < point * 2.0)
      return(false);

   double lossPerLot = 0.0;
   ENUM_ORDER_TYPE orderType = (isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   if(!OrderCalcProfit(orderType, _Symbol, 1.0, entryPrice, stopPrice, lossPerLot))
      return(false);
   lossPerLot = MathAbs(lossPerLot);
   if(lossPerLot <= 0.0)
      return(false);

   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0.0 || minLot <= 0.0 || maxLot < minLot)
      return(false);

   double lots = MathFloor(riskMoney / lossPerLot / step + 1.0e-8) * step;
   lots = MathMin(lots, maxLot);
   lots = NormalizeDouble(lots, Model1VolumeDigits(step));
   if(lots < minLot)
      return(false);

   double actualLoss = 0.0;
   if(!OrderCalcProfit(orderType, _Symbol, lots, entryPrice, stopPrice, actualLoss))
      return(false);
   actualLoss = MathAbs(actualLoss);
   if(actualLoss <= 0.0 || actualLoss > riskMoney + 0.01)
      return(false);

   lotsOut = lots;
   return(true);
}

int WeeklyDOLSide()
{
   if(g_c1Side != 0)
      return(g_c1Side);
   if(g_origin == BIAS_BO_BULL)
      return(1);
   if(g_origin == BIAS_BO_BEAR)
      return(-1);
   if(g_c1Close > g_c1Open)
      return(1);
   if(g_c1Close < g_c1Open)
      return(-1);
   return(0);
}

bool FindWeeklyDOLNext(const datetime previousTime, const double previousPrice,
                       const int side, SWeeklyDOLMark &out)
{
   out.time = 0;
   out.price = 0.0;
   if(previousTime <= 0 || previousPrice <= 0.0 || side == 0)
      return(false);

   int seconds = PeriodSeconds(PERIOD_W1);
   if(seconds <= 0)
      return(false);
   int previousShift = iBarShift(_Symbol, PERIOD_W1, previousTime, false);
   if(previousShift < 0)
      previousShift = iBarShift(_Symbol, PERIOD_W1, previousTime, true);
   if(previousShift < 0)
      return(false);
   datetime previousOpen = iTime(_Symbol, PERIOD_W1, previousShift);
   if(previousOpen <= 0)
      return(false);

   int bars = Bars(_Symbol, PERIOD_W1);
   int oldest = MathMin(bars - 1, 128);
   for(int shift = previousShift + 1; shift <= oldest; shift++)
   {
      datetime openTime = iTime(_Symbol, PERIOD_W1, shift);
      if(openTime <= 0)
         continue;
      datetime closeTime = openTime + seconds;
      if(closeTime > previousOpen || TimeCurrent() < closeTime)
         continue;

      if(side > 0)
      {
         double high = iHigh(_Symbol, PERIOD_W1, shift);
         if(high > previousPrice)
         {
            out.time = openTime;
            out.price = high;
            return(true);
         }
      }
      else
      {
         double low = iLow(_Symbol, PERIOD_W1, shift);
         if(low > 0.0 && low < previousPrice)
         {
            out.time = openTime;
            out.price = low;
            return(true);
         }
      }
   }
   return(false);
}

bool WeeklyDOLTouchedAfter(const datetime afterTime, const double level,
                           const int side)
{
   if(afterTime <= 0 || level <= 0.0 || side == 0)
      return(false);
   int afterShift = iBarShift(_Symbol, PERIOD_W1, afterTime, false);
   if(afterShift < 0)
      return(false);
   for(int shift = afterShift - 1; shift >= 0; shift--)
   {
      double high = iHigh(_Symbol, PERIOD_W1, shift);
      double low = iLow(_Symbol, PERIOD_W1, shift);
      if(high <= 0.0 || low <= 0.0)
         continue;
      if(side > 0 ? high >= level : low <= level)
         return(true);
   }
   return(false);
}

datetime CRT_QtoGmtFromParts(const int year, const int mon, const int day,
                             const int hour, const int minute)
{
   MqlDateTime d;
   ZeroMemory(d);
   d.year = year;
   d.mon  = mon;
   d.day  = day;
   d.hour = hour;
   d.min  = minute;
   d.sec  = 0;
   return(StructToTime(d));
}

int CRT_QtoTzSeconds()
{
   return(InpQtoUtcOffsetHours * 3600);
}

datetime CRT_QtoWallToBroker(const int year, const int mon, const int day,
                             const int hour, const int minute)
{
   const datetime gmt = CRT_QtoGmtFromParts(year, mon, day, hour, minute) - CRT_QtoTzSeconds();
   return(gmt + (TimeCurrent() - TimeGMT()));
}

void CRT_QtoGmtToWall(const datetime gmt, MqlDateTime &wall)
{
   TimeToStruct(gmt + CRT_QtoTzSeconds(), wall);
}

datetime CRT_QtoBrokerToGmt(const datetime broker)
{
   return(broker - (TimeCurrent() - TimeGMT()));
}

bool CRT_QtoOpenAt(const datetime brokerTime, double &outPrice, datetime &outBarTime)
{
   outPrice = 0.0;
   outBarTime = 0;
   if(brokerTime <= 0)
      return(false);

   const ENUM_TIMEFRAMES tfs[] = {
      PERIOD_M1, PERIOD_M5, PERIOD_M15, PERIOD_H1, PERIOD_H4,
      (ENUM_TIMEFRAMES)Period()
   };
   for(int i = 0; i < ArraySize(tfs); i++)
   {
      const ENUM_TIMEFRAMES tf = tfs[i];
      if(iBars(_Symbol, tf) < 1)
         continue;
      const int sh = iBarShift(_Symbol, tf, brokerTime, true);
      if(sh < 0)
         continue;
      outBarTime = iTime(_Symbol, tf, sh);
      outPrice = iOpen(_Symbol, tf, sh);
      if(outBarTime == brokerTime && outPrice > 0.0)
         return(true);
   }
   return(false);
}

datetime CRT_QtoTWO(const int year, const int mon, const int dayMon)
{
   return(CRT_QtoWallToBroker(year, mon, dayMon, 18, 0));
}

bool SandboxWeeklyTrueOpen(double &price, datetime &barTime)
{
   price = 0.0;
   barTime = 0;
   const datetime gmtNow = TimeGMT();
   MqlDateTime nowW;
   CRT_QtoGmtToWall(gmtNow, nowW);

   const datetime gmtFrom = gmtNow - (datetime)8 * 86400;
   MqlDateTime fromW;
   CRT_QtoGmtToWall(gmtFrom, fromW);

   datetime dayGmt = CRT_QtoGmtFromParts(fromW.year, fromW.mon, fromW.day, 12, 0);
   const datetime endGmt =
      CRT_QtoGmtFromParts(nowW.year, nowW.mon, nowW.day, 12, 0) + 86400;
   datetime latestWeeklyOpen = 0;
   while(dayGmt <= endGmt)
   {
      MqlDateTime dw;
      CRT_QtoGmtToWall(dayGmt, dw);
      if(dw.day_of_week == 1)
      {
         const datetime candidate = CRT_QtoTWO(dw.year, dw.mon, dw.day);
         if(CRT_QtoBrokerToGmt(candidate) <= gmtNow &&
            candidate > latestWeeklyOpen)
            latestWeeklyOpen = candidate;
      }
      dayGmt += 86400;
   }

   return(CRT_QtoOpenAt(latestWeeklyOpen, price, barTime));
}

void DrawWeeklyTrueOpenLine()
{
   if(_Period != PERIOD_M15)
   {
      DeleteObjectIfExists(SBX_WEEKLY_TWO);
      DeleteObjectIfExists(SBX_WEEKLY_TWO_LABEL);
      return;
   }

   int side = SelectedModelSide();
   MqlTick tick;
   double price = 0.0;
   datetime openBarTime = 0;
   if(side == 0 || !SymbolInfoTick(_Symbol, tick) ||
      tick.bid <= 0.0 || tick.ask < tick.bid ||
      !SandboxWeeklyTrueOpen(price, openBarTime) || openBarTime <= 0)
   {
      DeleteObjectIfExists(SBX_WEEKLY_TWO);
      DeleteObjectIfExists(SBX_WEEKLY_TWO_LABEL);
      return;
   }

   bool eligible = (side > 0 ? tick.ask < price : tick.bid > price);
   if(!eligible)
   {
      DeleteObjectIfExists(SBX_WEEKLY_TWO);
      DeleteObjectIfExists(SBX_WEEKLY_TWO_LABEL);
      return;
   }

   datetime endTime = TimeCurrent();
   if(endTime <= openBarTime)
      endTime = openBarTime + PeriodSeconds(PERIOD_M15);
   SetTrend(SBX_WEEKLY_TWO, openBarTime, price, endTime, price,
            clrDeepSkyBlue, 2, STYLE_SOLID);
   ObjectSetInteger(0, SBX_WEEKLY_TWO, OBJPROP_TIMEFRAMES, OBJ_PERIOD_M15);

   if(ObjectFind(0, SBX_WEEKLY_TWO_LABEL) < 0)
   {
      ObjectCreate(0, SBX_WEEKLY_TWO_LABEL, OBJ_TEXT, 0, endTime, price);
      ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_TIMEFRAMES, OBJ_PERIOD_M15);
   }
   ObjectMove(0, SBX_WEEKLY_TWO_LABEL, 0, endTime, price);
   ObjectSetString(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_TEXT, " Weekly True Open");
   ObjectSetInteger(0, SBX_WEEKLY_TWO_LABEL, OBJPROP_COLOR, clrDeepSkyBlue);
}

double WeeklyDOL1()
{
   if(!HasC1())
      return(0.0);

   double history[];
   CopyClose(_Symbol, PERIOD_W1, 0, 128, history);
   int side = WeeklyDOLSide();
   if(side == 0)
      return(0.0);
   int c1Shift = iBarShift(_Symbol, PERIOD_W1, g_c1Time, false);
   int bars = Bars(_Symbol, PERIOD_W1);
   if(c1Shift < 0 || bars <= c1Shift)
      return(0.0);

   SWeeklyDOLMark dol1, dol2, dol3;
   dol1.time = g_c1Time;
   dol1.price = (side > 0 ? g_c1High : g_c1Low);
   dol2.time = 0;
   dol2.price = 0.0;
   dol3.time = 0;
   dol3.price = 0.0;
   for(int shift = c1Shift; shift >= 0; shift--)
   {
      if(side > 0)
      {
         double high = iHigh(_Symbol, PERIOD_W1, shift);
         if(high > dol1.price)
         {
            dol1.price = high;
            dol1.time = iTime(_Symbol, PERIOD_W1, shift);
         }
      }
      else
      {
         double low = iLow(_Symbol, PERIOD_W1, shift);
         if(low > 0.0 && low < dol1.price)
         {
            dol1.price = low;
            dol1.time = iTime(_Symbol, PERIOD_W1, shift);
         }
      }
   }

   FindWeeklyDOLNext(dol1.time, dol1.price, side, dol2);
   if(dol2.time > 0)
      FindWeeklyDOLNext(dol2.time, dol2.price, side, dol3);

   int rotations = 0;
   while(rotations++ < 64 && dol1.time > 0 && dol2.time > 0 &&
         WeeklyDOLTouchedAfter(dol1.time, dol1.price, side))
   {
      dol1 = dol2;
      if(!FindWeeklyDOLNext(dol1.time, dol1.price, side, dol2))
      {
         dol2.time = 0;
         dol2.price = 0.0;
         dol3.time = 0;
         dol3.price = 0.0;
         break;
      }
      dol3.time = 0;
      dol3.price = 0.0;
      FindWeeklyDOLNext(dol2.time, dol2.price, side, dol3);
   }
   return(dol1.price);
}

bool HasOpenModel1Position()
{
   bool hedging =
      (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      long magic = PositionGetInteger(POSITION_MAGIC);
      if(magic == SBX_MODEL1_MAGIC || magic == SBX_CRT_ENTRY_MAGIC || !hedging)
         return(true);
   }
   return(false);
}

double Model1PipSize()
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   return((digits == 3 || digits == 5) ? point * 10.0 : point);
}

string Model1StateKey(const string field)
{
   return("SBX_M1_" + _Symbol + "_" + IntegerToString(SBX_MODEL1_MAGIC) +
          "_" + field);
}

bool Model1HasPersistedState()
{
   return(GlobalVariableCheck(Model1StateKey("STOP")) &&
          GlobalVariableCheck(Model1StateKey("TARGET")) &&
          GlobalVariableCheck(Model1StateKey("LAST_BAR")) &&
          GlobalVariableCheck(Model1StateKey("CHECKPOINT")) &&
          GlobalVariableCheck(Model1StateKey("RUNNER")) &&
          GlobalVariableCheck(Model1StateKey("CREATED")));
}

bool SaveModel1State(const double initialStop, const double structuralTarget,
                     const datetime lastProcessedBar, const bool checkpoint,
                     const bool runner, const datetime created)
{
   ResetLastError();
   bool ok = GlobalVariableSet(Model1StateKey("STOP"), initialStop) > 0;
   ok = (GlobalVariableSet(Model1StateKey("TARGET"), structuralTarget) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("LAST_BAR"),
                           (double)lastProcessedBar) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("CHECKPOINT"),
                           (checkpoint ? 1.0 : 0.0)) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RUNNER"),
                           (runner ? 1.0 : 0.0)) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("CREATED"),
                           (double)created) > 0) && ok;
   if(!ok)
      PrintFormat("Model1 state persistence failed for %s: error=%d",
                  _Symbol, GetLastError());
   return(ok);
}

void ClearModel1State()
{
   GlobalVariableDel(Model1StateKey("STOP"));
   GlobalVariableDel(Model1StateKey("TARGET"));
   GlobalVariableDel(Model1StateKey("LAST_BAR"));
   GlobalVariableDel(Model1StateKey("CHECKPOINT"));
   GlobalVariableDel(Model1StateKey("RUNNER"));
   GlobalVariableDel(Model1StateKey("CREATED"));
}

bool Model1HasRetryContext()
{
   return(GlobalVariableCheck(Model1StateKey("RETRY_SIDE")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_HIGH")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_LOW")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_SIGNAL")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_ATTEMPT")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_ARMED")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_INITIAL_SL_ACTIVE")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_EXIT")) &&
          GlobalVariableCheck(Model1StateKey("RETRY_LAST_BAR")));
}

bool SaveModel1RetryContext(const int side, const double tapHigh,
                            const double tapLow, const datetime signalTime,
                            const int attempt, const bool armed,
                            const bool initialStopActive,
                            const datetime exitTime, const datetime lastBar)
{
   ResetLastError();
   bool ok = GlobalVariableSet(Model1StateKey("RETRY_SIDE"), (double)side) > 0;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_HIGH"), tapHigh) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_LOW"), tapLow) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_SIGNAL"),
                           (double)signalTime) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_ATTEMPT"),
                           (double)attempt) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_ARMED"),
                           (armed ? 1.0 : 0.0)) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_INITIAL_SL_ACTIVE"),
                           (initialStopActive ? 1.0 : 0.0)) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_EXIT"),
                           (double)exitTime) > 0) && ok;
   ok = (GlobalVariableSet(Model1StateKey("RETRY_LAST_BAR"),
                           (double)lastBar) > 0) && ok;
   if(!ok)
      PrintFormat("Model1 retry-state persistence failed for %s: error=%d",
                  _Symbol, GetLastError());
   return(ok);
}

void ClearModel1RetryContext()
{
   GlobalVariableDel(Model1StateKey("RETRY_SIDE"));
   GlobalVariableDel(Model1StateKey("RETRY_HIGH"));
   GlobalVariableDel(Model1StateKey("RETRY_LOW"));
   GlobalVariableDel(Model1StateKey("RETRY_SIGNAL"));
   GlobalVariableDel(Model1StateKey("RETRY_ATTEMPT"));
   GlobalVariableDel(Model1StateKey("RETRY_ARMED"));
   GlobalVariableDel(Model1StateKey("RETRY_INITIAL_SL_ACTIVE"));
   GlobalVariableDel(Model1StateKey("RETRY_EXIT"));
   GlobalVariableDel(Model1StateKey("RETRY_LAST_BAR"));
}

void SetModel1InitialStopInactive()
{
   if(!Model1HasRetryContext())
      return;
   int side = (int)GlobalVariableGet(Model1StateKey("RETRY_SIDE"));
   double tapHigh = GlobalVariableGet(Model1StateKey("RETRY_HIGH"));
   double tapLow = GlobalVariableGet(Model1StateKey("RETRY_LOW"));
   datetime signalTime =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_SIGNAL"));
   int attempt = (int)GlobalVariableGet(Model1StateKey("RETRY_ATTEMPT"));
   bool armed = (GlobalVariableGet(Model1StateKey("RETRY_ARMED")) > 0.5);
   datetime exitTime =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_EXIT"));
   datetime lastBar =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_LAST_BAR"));
   SaveModel1RetryContext(side, tapHigh, tapLow, signalTime, attempt, armed,
                          false, exitTime, lastBar);
}

string SandboxNewsStripSymbol(const string symbol)
{
   string s = symbol;
   StringToUpper(s);
   string suffixes[] = {"M", ".PRO", ".RAW", ".E", ".A", ".B", ".", "#", "_i", "MICRO"};
   for(int i = 0; i < ArraySize(suffixes); i++)
   {
      int suffixLength = StringLen(suffixes[i]);
      int start = StringLen(s) - suffixLength;
      if(suffixLength > 0 && start > 0 &&
         StringFind(s, suffixes[i], start) == start)
      {
         s = StringSubstr(s, 0, start);
         break;
      }
   }
   if(StringLen(s) >= 7)
   {
      ushort last = StringGetCharacter(s, StringLen(s) - 1);
      if(last == 'M' || last == 'm')
         s = StringSubstr(s, 0, StringLen(s) - 1);
   }
   return(s);
}

bool SandboxNewsPairCurrencies(const string symbol, string &base, string &quote)
{
   base = "";
   quote = "";
   string s = SandboxNewsStripSymbol(symbol);
   if(StringLen(s) < 6)
      return(false);
   if(StringFind(s, "XAU") == 0 || StringFind(s, "XAG") == 0)
   {
      base = StringSubstr(s, 0, 3);
      quote = StringSubstr(s, 3, 3);
      return(quote != "");
   }
   base = StringSubstr(s, 0, 3);
   quote = StringSubstr(s, 3, 3);
   return(StringLen(base) == 3 && StringLen(quote) == 3);
}

bool SandboxNewsIsHigh(const ulong eventId)
{
   if(eventId == 0)
      return(false);
   MqlCalendarEvent event;
   return(CalendarEventById(eventId, event) &&
          event.importance == CALENDAR_IMPORTANCE_HIGH);
}

string SandboxNewsEventName(const ulong eventId)
{
   MqlCalendarEvent event;
   if(CalendarEventById(eventId, event) && event.name != "")
      return(event.name);
   return("News");
}

void SandboxNewsLogCalendarError(const int error)
{
   datetime now = TimeCurrent();
   if(g_sandboxNewsLastError == 0 || now - g_sandboxNewsLastError >= 60)
   {
      g_sandboxNewsLastError = now;
      PrintFormat("Sandbox news calendar query failed: error=%d; entry filtering may be unavailable.",
                  error);
   }
}

datetime SandboxNewsNextHighForCurrency(const string currency,
                                        const datetime fromTime,
                                        const datetime toTime,
                                        ulong &eventIdOut, string &nameOut)
{
   eventIdOut = 0;
   nameOut = "";
   if(currency == "" || toTime <= fromTime)
      return(0);

   MqlCalendarValue values[];
   ResetLastError();
   int count = CalendarValueHistory(values, fromTime, toTime + 1, NULL, currency);
   if(count < 0)
   {
      SandboxNewsLogCalendarError(GetLastError());
      return(0);
   }

   datetime bestTime = 0;
   for(int i = 0; i < count; i++)
   {
      if(!SandboxNewsIsHigh(values[i].event_id))
         continue;
      datetime eventTime = values[i].time;
      if(eventTime < fromTime || eventTime > toTime)
         continue;
      if(bestTime == 0 || eventTime < bestTime)
      {
         bestTime = eventTime;
         eventIdOut = values[i].event_id;
         nameOut = SandboxNewsEventName(eventIdOut);
      }
   }
   return(bestTime);
}

bool SandboxNewsFindInWindow(const string symbol, const int windowMinutes,
                             datetime &eventTimeOut, string &eventNameOut,
                             ulong &eventIdOut)
{
   eventTimeOut = 0;
   eventNameOut = "";
   eventIdOut = 0;
   if(!InpSandboxNewsEnable || windowMinutes <= 0)
      return(false);

   string base, quote;
   if(!SandboxNewsPairCurrencies(symbol, base, quote))
      return(false);

   datetime now = TimeTradeServer();
   int windowSeconds = windowMinutes * 60;
   ulong baseId = 0, quoteId = 0;
   string baseName = "", quoteName = "";
   datetime baseTime = SandboxNewsNextHighForCurrency(
      base, now - (datetime)windowSeconds, now + (datetime)windowSeconds,
      baseId, baseName);
   datetime quoteTime = SandboxNewsNextHighForCurrency(
      quote, now - (datetime)windowSeconds, now + (datetime)windowSeconds,
      quoteId, quoteName);

   datetime selectedTime = 0;
   if(baseTime > 0)
   {
      selectedTime = baseTime;
      eventIdOut = baseId;
      eventNameOut = baseName;
   }
   if(quoteTime > 0 &&
      (selectedTime == 0 ||
       MathAbs((long)(quoteTime - now)) < MathAbs((long)(selectedTime - now))))
   {
      selectedTime = quoteTime;
      eventIdOut = quoteId;
      eventNameOut = quoteName;
   }
   if(selectedTime <= 0 ||
      MathAbs((long)(selectedTime - now)) > windowSeconds)
      return(false);
   eventTimeOut = selectedTime;
   return(true);
}

bool SandboxNewsFindUpcoming(const string symbol, const int windowMinutes,
                             datetime &eventTimeOut, string &eventNameOut,
                             ulong &eventIdOut)
{
   eventTimeOut = 0;
   eventNameOut = "";
   eventIdOut = 0;
   if(!InpSandboxNewsEnable || windowMinutes <= 0)
      return(false);

   string base, quote;
   if(!SandboxNewsPairCurrencies(symbol, base, quote))
      return(false);
   datetime now = TimeTradeServer();
   datetime endTime = now + (datetime)(windowMinutes * 60);
   ulong baseId = 0, quoteId = 0;
   string baseName = "", quoteName = "";
   datetime baseTime = SandboxNewsNextHighForCurrency(
      base, now, endTime, baseId, baseName);
   datetime quoteTime = SandboxNewsNextHighForCurrency(
      quote, now, endTime, quoteId, quoteName);

   datetime selectedTime = 0;
   if(baseTime > 0)
   {
      selectedTime = baseTime;
      eventIdOut = baseId;
      eventNameOut = baseName;
   }
   if(quoteTime > 0 && (selectedTime == 0 || quoteTime < selectedTime))
   {
      selectedTime = quoteTime;
      eventIdOut = quoteId;
      eventNameOut = quoteName;
   }
   if(selectedTime <= now)
      return(false);
   eventTimeOut = selectedTime;
   return(true);
}

bool SandboxNewsBlocksEntry(const string symbol)
{
   if(!InpSandboxNewsEnable)
      return(false);
   datetime eventTime = 0;
   string eventName = "";
   ulong eventId = 0;
   if(!SandboxNewsFindInWindow(symbol, InpSandboxNewsMinutes,
                               eventTime, eventName, eventId))
      return(false);
   PrintFormat("Model1 entry blocked: HIGH-impact %s event within +/- %d minutes for %s.",
               eventName, InpSandboxNewsMinutes, symbol);
   return(true);
}

string SandboxNewsCentralTime(const datetime serverTime)
{
   datetime utc = serverTime - (TimeTradeServer() - TimeGMT());
   bool daylight = CentralDaylightAtUtc(utc);
   MqlDateTime central;
   TimeToStruct(utc + (daylight ? -5 * 3600 : -6 * 3600), central);
   int hour12 = central.hour % 12;
   if(hour12 == 0)
      hour12 = 12;
   string ampm = (central.hour < 12 ? "am" : "pm");
   return(StringFormat("%d:%02d%s %s", hour12, central.min, ampm,
                       (daylight ? "CDT" : "CST")));
}

void SandboxNewsFireAlert(const string currency, const string eventName,
                          const datetime eventTime, const ulong eventId)
{
   if(!InpSandboxNewsAlert || eventId == 0 || eventTime <= 0 ||
      !SandboxNewsIsHigh(eventId))
      return;
   string key = "SBX_NEWS_EVT_" + IntegerToString((long)eventId);
   if(StringLen(key) <= 63 && GlobalVariableCheck(key))
      return;

   string pair = SandboxNewsStripSymbol(_Symbol);
   string when = SandboxNewsCentralTime(eventTime);
   string name = (eventName != "" ? eventName : "News");
   Alert(StringFormat("%s - %s %s @ %s. no trade B/A news",
                      pair, currency, name, when));
   if(StringLen(key) <= 63)
   {
      GlobalVariableSet(key, (double)TimeCurrent());
      GlobalVariableTemp(key);
   }
}

void SandboxNewsScanAlerts()
{
   if(!InpSandboxNewsEnable || !InpSandboxNewsAlert)
      return;
   string base, quote;
   if(!SandboxNewsPairCurrencies(_Symbol, base, quote))
      return;

   datetime now = TimeTradeServer();
   int leadMinutes = MathMax(1, InpSandboxNewsMinutes);
   datetime endTime = now + (datetime)(leadMinutes * 60 + 90);
   ulong baseId = 0, quoteId = 0;
   string baseName = "", quoteName = "";
   datetime baseTime = SandboxNewsNextHighForCurrency(
      base, now, endTime, baseId, baseName);
   datetime quoteTime = SandboxNewsNextHighForCurrency(
      quote, now, endTime, quoteId, quoteName);
   if(baseTime > now && baseId > 0 &&
      (int)MathRound((double)(baseTime - now) / 60.0) <= leadMinutes)
      SandboxNewsFireAlert(base, baseName, baseTime, baseId);
   if(quoteTime > now && quoteId > 0 &&
      (int)MathRound((double)(quoteTime - now) / 60.0) <= leadMinutes)
      SandboxNewsFireAlert(quote, quoteName, quoteTime, quoteId);
}

void SandboxNewsManageOpenBreakeven()
{
   if(!InpSandboxNewsEnable || !InpSandboxNewsBeBefore)
      return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 ||
         PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != SBX_MODEL1_MAGIC)
         continue;

      datetime eventTime = 0;
      string eventName = "";
      ulong eventId = 0;
      if(!SandboxNewsFindUpcoming(_Symbol, InpSandboxNewsMinutes,
                                  eventTime, eventName, eventId))
         continue;

      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double stop = PositionGetDouble(POSITION_SL);
      double target = PositionGetDouble(POSITION_TP);
      double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(entry <= 0.0 || point <= 0.0)
         continue;
      ENUM_POSITION_TYPE type =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool alreadyAtOrBeyondBreakeven = (type == POSITION_TYPE_BUY ?
         stop >= entry - point * 0.5 :
         (stop > 0.0 && stop <= entry + point * 0.5));
      if(alreadyAtOrBeyondBreakeven)
      {
         SetModel1InitialStopInactive();
         continue;
      }

      int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      bool modified = g_trade.PositionModify(
         ticket, NormalizeDouble(entry, digits), target);
      uint retcode = g_trade.ResultRetcode();
      if(modified && (retcode == TRADE_RETCODE_DONE ||
                      retcode == TRADE_RETCODE_NO_CHANGES))
      {
         SetModel1InitialStopInactive();
         PrintFormat("Sandbox news protection: moved %s position SL to breakeven before %s.",
                     _Symbol, eventName);
      }
      else
      {
         PrintFormat("Sandbox news breakeven failed for %s: retcode=%u (%s).",
                     _Symbol, retcode, g_trade.ResultRetcodeDescription());
      }
   }
}

void SandboxNewsPoll()
{
   if(!InpSandboxNewsEnable)
      return;
   datetime now = TimeCurrent();
   if(g_sandboxNewsLastPoll > 0 && now - g_sandboxNewsLastPoll < 15)
      return;
   g_sandboxNewsLastPoll = now;
   SandboxNewsManageOpenBreakeven();
   SandboxNewsScanAlerts();
}

void LogModel1SkipOnce(const datetime signalBar, const string reason)
{
   if(signalBar <= 0 || signalBar == g_lastModel1SkipLogBar)
      return;
   g_lastModel1SkipLogBar = signalBar;
   PrintFormat("Model1 M15 confirmation %s not traded: %s",
               TimeToString(signalBar, TIME_DATE|TIME_MINUTES), reason);
}

void TryModel1Entry(const int side, const datetime touchTime,
                    const double tapHigh, const double tapLow,
                    const datetime confirmBarTime, const bool retryEntry)
{
   if(side == 0 || touchTime <= 0 || tapHigh <= 0.0 ||
      tapLow <= 0.0 || confirmBarTime <= 0)
      return;
   if(!SandboxModel1EntryEnabled())
   {
      LogModel1SkipOnce(confirmBarTime, "Model 1 Entry input is OFF.");
      return;
   }

   datetime latestClosedM15 = iTime(_Symbol, PERIOD_M15, 1);
   if(latestClosedM15 <= 0)
   {
      LogModel1SkipOnce(confirmBarTime, "latest closed M15 bar is unavailable.");
      return;
   }
   if(retryEntry)
   {
      if(confirmBarTime != latestClosedM15)
      {
         LogModel1SkipOnce(confirmBarTime,
                           "retry confirmation is not the latest closed M15 bar.");
         return;
      }
   }
   else if(g_lastEntryProcessedM15 == 0)
   {
      g_lastEntryProcessedM15 = latestClosedM15;
      LogModel1SkipOnce(confirmBarTime,
                        "EA startup initializes the M15 guard; past signals are not replayed.");
      return;
   }
   else if(confirmBarTime != latestClosedM15)
   {
      LogModel1SkipOnce(confirmBarTime,
                        "blue M1 line is from a historical confirmation, not the current M15 close.");
      return;
   }
   else if(latestClosedM15 <= g_lastEntryProcessedM15)
   {
      LogModel1SkipOnce(confirmBarTime,
                        "this M15 close was already processed (often after EA start/reload).");
      return;
   }

   g_lastEntryProcessedM15 = latestClosedM15;
   if(SandboxNewsBlocksEntry(_Symbol))
      return;
   if(HasOpenModel1Position())
   {
      Print("Model1 entry skipped: this EA already has an open position on ", _Symbol);
      return;
   }

   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0 || tick.ask <= tick.bid)
   {
      Print("Model1 entry skipped: no valid quote for ", _Symbol);
      return;
   }

   bool isBuy = (side > 0);
   double pipSize = Model1PipSize();
   if(pipSize <= 0.0)
   {
      Print("Model1 entry skipped: invalid pip size for ", _Symbol);
      return;
   }

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double entryPrice = (isBuy ? tick.ask : tick.bid);
   double weeklyTrueOpen = 0.0;
   datetime weeklyTrueOpenBar = 0;
   if(!SandboxWeeklyTrueOpen(weeklyTrueOpen, weeklyTrueOpenBar) ||
      weeklyTrueOpenBar <= 0)
   {
      Print("Model1 entry skipped: weekly True Open could not be calculated for ", _Symbol);
      return;
   }
   if((isBuy && entryPrice >= weeklyTrueOpen) ||
      (!isBuy && entryPrice <= weeklyTrueOpen))
   {
      PrintFormat("Model1 entry skipped: %s price %.*f is on the wrong side of weekly True Open %.*f.",
                  (isBuy ? "BUY" : "SELL"), digits, entryPrice,
                  digits, weeklyTrueOpen);
      return;
   }

   double stopPrice = (isBuy ? tapLow - 2.0 * pipSize :
                               tapHigh + 2.0 * pipSize);
   double targetPrice = (IsRetBias() ? g_c1Mid : WeeklyDOL1());
   stopPrice = NormalizeDouble(stopPrice, digits);
   targetPrice = NormalizeDouble(targetPrice, digits);
   double initialRisk = MathAbs(entryPrice - stopPrice);
   double maxRewardPrice = initialRisk * SBX_MODEL1_MAX_TP_RR;
   double tpCap = (isBuy ? entryPrice + maxRewardPrice :
                           entryPrice - maxRewardPrice);
   bool checkpointRequired =
      (isBuy ? targetPrice >= tpCap : targetPrice <= tpCap);
   double orderTP = (checkpointRequired ? 0.0 : targetPrice);

   if(targetPrice <= 0.0 ||
      (isBuy && (stopPrice >= entryPrice || targetPrice <= entryPrice)) ||
      (!isBuy && (stopPrice <= entryPrice || targetPrice >= entryPrice)))
   {
      PrintFormat("Model1 entry skipped: invalid SL/TP geometry. Entry=%.*f SL=%.*f TP=%.*f",
                  digits, entryPrice, digits, stopPrice, digits, targetPrice);
      return;
   }

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDistance = (stopsLevel > 0 ? stopsLevel * point : 0.0);
   if((isBuy && (entryPrice - stopPrice < minDistance ||
                 (orderTP > 0.0 && orderTP - entryPrice < minDistance))) ||
      (!isBuy && (stopPrice - entryPrice < minDistance ||
                  (orderTP > 0.0 && entryPrice - orderTP < minDistance))))
   {
      Print("Model1 entry skipped: requested SL or TP is inside the broker stop distance.");
      return;
   }

   double lots = 0.0;
   if(!CalculateModel1Lots(isBuy, entryPrice, stopPrice, lots))
   {
      Print("Model1 entry skipped: risk-based lot calculation failed for ", _Symbol);
      return;
   }

   if(!SaveModel1RetryContext(side, tapHigh, tapLow, touchTime,
                              (retryEntry ? 2 : 1), false, true, 0,
                              latestClosedM15))
      return;
   datetime created = TimeCurrent();
   if(!SaveModel1State(stopPrice, targetPrice, latestClosedM15,
                       checkpointRequired, false, created))
   {
      ClearModel1RetryContext();
      return;
   }

   bool sent = (isBuy ?
      g_trade.Buy(lots, _Symbol, 0.0, stopPrice, orderTP, "Model1 blue-line entry") :
      g_trade.Sell(lots, _Symbol, 0.0, stopPrice, orderTP, "Model1 blue-line entry"));
   uint retcode = g_trade.ResultRetcode();
   if(!sent || (retcode != TRADE_RETCODE_DONE &&
                retcode != TRADE_RETCODE_DONE_PARTIAL &&
                retcode != TRADE_RETCODE_PLACED))
   {
      ClearModel1State();
      ClearModel1RetryContext();
      PrintFormat("Model1 order failed for %s: retcode=%u (%s)",
                  _Symbol, retcode,
                  g_trade.ResultRetcodeDescription());
      return;
   }

   if(checkpointRequired)
      PrintFormat("Model1 5R checkpoint armed; structural target=%.*f",
                  digits, targetPrice);
   PrintFormat("Model1 %s request accepted: lots=%.*f entry=%.*f SL=%.*f TP=%.*f",
               (isBuy ? "BUY" : "SELL"),
               Model1VolumeDigits(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP)),
               lots, digits, entryPrice, digits, stopPrice, digits, orderTP);
}

bool HasOpenModel1MagicPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0 &&
         PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == SBX_MODEL1_MAGIC)
         return(true);
   }
   return(false);
}

void TryModel1RetryEntry()
{
   if(!SandboxModel1EntryEnabled() || !Model1HasRetryContext() ||
      GlobalVariableGet(Model1StateKey("RETRY_ATTEMPT")) != 1.0 ||
      GlobalVariableGet(Model1StateKey("RETRY_ARMED")) < 0.5 ||
      HasOpenModel1Position())
      return;

   datetime latestClosedM15 = iTime(_Symbol, PERIOD_M15, 1);
   datetime lastProcessedBar =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_LAST_BAR"));
   if(latestClosedM15 <= 0 || latestClosedM15 <= lastProcessedBar)
      return;

   int side = (int)GlobalVariableGet(Model1StateKey("RETRY_SIDE"));
   double tapHigh = GlobalVariableGet(Model1StateKey("RETRY_HIGH"));
   double tapLow = GlobalVariableGet(Model1StateKey("RETRY_LOW"));
   datetime signalTime =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_SIGNAL"));
   datetime exitTime =
      (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_EXIT"));
   int periodSeconds = PeriodSeconds(PERIOD_M15);
   datetime barCloseTime = latestClosedM15 + periodSeconds;
   double close = iClose(_Symbol, PERIOD_M15, 1);
   bool closedBeyondTap = (side > 0 ? close > tapHigh : close < tapLow);

   if(!SaveModel1RetryContext(side, tapHigh, tapLow, signalTime, 1, true,
                              false, exitTime, latestClosedM15))
      return;
   if(barCloseTime <= exitTime || !closedBeyondTap)
      return;

   Print("Model1 stop-out retry condition confirmed on M15 for ", _Symbol);
   TryModel1Entry(side, signalTime, tapHigh, tapLow, latestClosedM15, true);
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   CRT_XmlTradeChanged();
   g_sandboxCrtEntry.ProtectOte1Pending();
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0 ||
      !HistoryDealSelect(trans.deal))
      return;

   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol ||
      HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != SBX_MODEL1_MAGIC)
      return;

   ENUM_DEAL_ENTRY entry =
      (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;
   if(HasOpenModel1MagicPosition())
      return;

   ENUM_DEAL_REASON reason =
      (ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON);
   int attempt = (Model1HasRetryContext() ?
      (int)GlobalVariableGet(Model1StateKey("RETRY_ATTEMPT")) : 0);
   if(reason == DEAL_REASON_SL && attempt == 1 &&
      GlobalVariableGet(Model1StateKey("RETRY_INITIAL_SL_ACTIVE")) > 0.5)
   {
      int side = (int)GlobalVariableGet(Model1StateKey("RETRY_SIDE"));
      double tapHigh = GlobalVariableGet(Model1StateKey("RETRY_HIGH"));
      double tapLow = GlobalVariableGet(Model1StateKey("RETRY_LOW"));
      datetime signalTime =
         (datetime)(long)GlobalVariableGet(Model1StateKey("RETRY_SIGNAL"));
      datetime exitTime =
         (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);
      datetime lastClosedM15 = iTime(_Symbol, PERIOD_M15, 1);
      ClearModel1State();
      if(SaveModel1RetryContext(side, tapHigh, tapLow, signalTime, 1, true,
                                false, exitTime, lastClosedM15))
         Print("Model1 stop loss hit; waiting for a fresh M15 close beyond the stabber for one retry.");
      return;
   }

   ClearModel1State();
   ClearModel1RetryContext();
}

bool CloseModel1Position(const ulong ticket, const string reason)
{
   bool sent = g_trade.PositionClose(ticket);
   uint retcode = g_trade.ResultRetcode();
   if(sent && (retcode == TRADE_RETCODE_DONE ||
               retcode == TRADE_RETCODE_DONE_PARTIAL) &&
      !PositionSelectByTicket(ticket))
   {
      Print("Model1 position closed: ", reason);
      ClearModel1State();
      ClearModel1RetryContext();
      return(true);
   }

   datetime now = TimeCurrent();
   if(g_lastBEFailureLog == 0 || now - g_lastBEFailureLog >= 30)
   {
      g_lastBEFailureLog = now;
      PrintFormat("Model1 close failed (%s): retcode=%u (%s)",
                  reason, retcode, g_trade.ResultRetcodeDescription());
   }
   return(false);
}

bool ApplyModel1RunnerUpdate(const ulong ticket, const bool isBuy,
                             const double proposedStop, const double target,
                             const MqlTick &tick)
{
   if(!PositionSelectByTicket(ticket))
      return(false);

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double currentStop = PositionGetDouble(POSITION_SL);
   double currentTarget = PositionGetDouble(POSITION_TP);
   double nextStop = currentStop;
   bool tightenStop = (isBuy ?
      (currentStop <= 0.0 || proposedStop > currentStop + point * 0.5) :
      (currentStop <= 0.0 || proposedStop < currentStop - point * 0.5));
   if(tightenStop)
      nextStop = NormalizeDouble(proposedStop, digits);

   bool setTarget = (currentTarget <= 0.0 ||
                     MathAbs(currentTarget - target) > point * 0.5);
   if(!tightenStop && !setTarget)
      return(true);

   if((isBuy && tick.bid >= target) || (!isBuy && tick.ask <= target))
      return(CloseModel1Position(ticket, "structural DOL/C1 target reached"));

   if(tightenStop)
   {
      long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
      double minDistance = (stopsLevel > 0 ? stopsLevel * point : 0.0);
      bool stopAlreadyCrossed = (isBuy ? tick.bid <= nextStop : tick.ask >= nextStop);
      if(stopAlreadyCrossed)
         return(CloseModel1Position(ticket, "M15 trailing stop was crossed"));
      if((isBuy && tick.bid - nextStop < minDistance) ||
         (!isBuy && nextStop - tick.ask < minDistance))
      {
         datetime now = TimeCurrent();
         if(g_lastBEFailureLog == 0 || now - g_lastBEFailureLog >= 30)
         {
            g_lastBEFailureLog = now;
            Print("Model1 trailing stop is inside the broker stop distance; retrying.");
         }
         return(false);
      }
   }

   bool modified = g_trade.PositionModify(ticket, nextStop, target);
   uint retcode = g_trade.ResultRetcode();
   if(modified && (retcode == TRADE_RETCODE_DONE ||
                   retcode == TRADE_RETCODE_NO_CHANGES))
   {
      if(tightenStop)
      {
         SetModel1InitialStopInactive();
         PrintFormat("Model1 runner updated: SL=%.*f TP=%.*f",
                     digits, nextStop, digits, target);
      }
      return(true);
   }

   datetime now = TimeCurrent();
   if(g_lastBEFailureLog == 0 || now - g_lastBEFailureLog >= 30)
   {
      g_lastBEFailureLog = now;
      PrintFormat("Model1 runner update failed: retcode=%u (%s)",
                  retcode, g_trade.ResultRetcodeDescription());
   }
   return(false);
}

bool Model1M15Momentum(const int shift, const bool isBuy)
{
   double open = iOpen(_Symbol, PERIOD_M15, shift);
   double close = iClose(_Symbol, PERIOD_M15, shift);
   double previousHigh = iHigh(_Symbol, PERIOD_M15, shift + 1);
   double previousLow = iLow(_Symbol, PERIOD_M15, shift + 1);
   if(open <= 0.0 || close <= 0.0 ||
      previousHigh <= 0.0 || previousLow <= 0.0)
      return(false);
   return(isBuy ? (close > open && close > previousHigh) :
                  (close < open && close < previousLow));
}

void ManageModel1BreakEven()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0 || tick.ask <= tick.bid)
      return;

   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   bool foundPosition = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 ||
         PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != SBX_MODEL1_MAGIC)
         continue;
      foundPosition = true;

      ENUM_POSITION_TYPE type =
         (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool isBuy = (type == POSITION_TYPE_BUY);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentStop = PositionGetDouble(POSITION_SL);
      double currentTarget = PositionGetDouble(POSITION_TP);
      if(!Model1HasPersistedState())
      {
         bool stopStillInitial = (isBuy ?
            currentStop < entry - point * 0.5 :
            currentStop > entry + point * 0.5);
         bool targetIsRecoverable = (currentTarget > 0.0 &&
            (isBuy ? currentTarget > entry : currentTarget < entry));
         datetime baseline = iTime(_Symbol, PERIOD_M15, 1);
         if(entry <= 0.0 || !stopStillInitial || !targetIsRecoverable ||
            baseline <= 0)
         {
            datetime now = TimeCurrent();
            if(g_lastBEFailureLog == 0 || now - g_lastBEFailureLog >= 30)
            {
               g_lastBEFailureLog = now;
               Print("Model1 state is missing and its original risk cannot be recovered; preserving broker SL/TP and pausing runner automation.");
            }
            continue;
         }
         if(!SaveModel1State(currentStop, currentTarget, baseline,
                             false, false, TimeCurrent()))
            continue;
         Print("Model1 recovered its initial risk from the unchanged broker SL/TP.");
         continue;
      }

      double initialStop = GlobalVariableGet(Model1StateKey("STOP"));
      double structuralTarget = GlobalVariableGet(Model1StateKey("TARGET"));
      datetime lastProcessedBar =
         (datetime)(long)GlobalVariableGet(Model1StateKey("LAST_BAR"));
      bool checkpoint =
         (GlobalVariableGet(Model1StateKey("CHECKPOINT")) > 0.5);
      bool runner = (GlobalVariableGet(Model1StateKey("RUNNER")) > 0.5);
      datetime created =
         (datetime)(long)GlobalVariableGet(Model1StateKey("CREATED"));
      double initialRisk = MathAbs(entry - initialStop);
      if(entry <= 0.0 || initialStop <= 0.0 || structuralTarget <= 0.0 ||
         initialRisk < point * 2.0)
         continue;

      bool reachedBreakEven = (isBuy ?
         tick.bid >= entry + initialRisk * SBX_MODEL1_BREAK_EVEN_RR :
         tick.ask <= entry - initialRisk * SBX_MODEL1_BREAK_EVEN_RR);
      bool alreadyAtBreakEven = (isBuy ?
         currentStop >= entry - point * 0.5 :
         currentStop <= entry + point * 0.5);
      if(reachedBreakEven && !alreadyAtBreakEven)
      {
         bool modified = g_trade.PositionModify(ticket, entry, currentTarget);
         uint retcode = g_trade.ResultRetcode();
         if(modified && (retcode == TRADE_RETCODE_DONE ||
                         retcode == TRADE_RETCODE_NO_CHANGES))
         {
            SetModel1InitialStopInactive();
            Print("Model1 stop moved to break-even at 3R for ", _Symbol);
         }
         else
         {
            datetime now = TimeCurrent();
            if(g_lastBEFailureLog == 0 || now - g_lastBEFailureLog >= 30)
            {
               g_lastBEFailureLog = now;
               PrintFormat("Model1 break-even update failed for %s: retcode=%u (%s)",
                           _Symbol, retcode,
                           g_trade.ResultRetcodeDescription());
            }
         }
      }

      datetime latestClosedBar = iTime(_Symbol, PERIOD_M15, 1);
      if(latestClosedBar <= lastProcessedBar)
         continue;
      int lastShift = iBarShift(_Symbol, PERIOD_M15, lastProcessedBar, false);
      if(lastShift < 1)
      {
         Print("Model1 M15 management history no longer contains its last checkpoint bar.");
         continue;
      }

      bool retryCurrentBar = false;
      for(int shift = lastShift - 1; shift >= 1; shift--)
      {
         datetime barTime = iTime(_Symbol, PERIOD_M15, shift);
         if(barTime <= lastProcessedBar)
            continue;

         double barHigh = iHigh(_Symbol, PERIOD_M15, shift);
         double barLow = iLow(_Symbol, PERIOD_M15, shift);
         if(barHigh <= 0.0 || barLow <= 0.0)
            continue;

         if(checkpoint)
         {
            double fiveR = initialRisk * SBX_MODEL1_MAX_TP_RR;
            bool reachedFiveR = (isBuy ?
               barHigh >= entry + fiveR : barLow <= entry - fiveR);
            if(reachedFiveR)
            {
               if(!Model1M15Momentum(shift, isBuy))
               {
                  if(CloseModel1Position(ticket, "5R reached without M15 momentum"))
                     return;
                  retryCurrentBar = true;
                  break;
               }
               checkpoint = false;
               runner = true;
               if(!SaveModel1State(initialStop, structuralTarget,
                                   lastProcessedBar, checkpoint, runner, created))
               {
                  retryCurrentBar = true;
                  break;
               }
               Print("Model1 momentum confirmed at 5R; trailing toward structural target.");
            }
         }

         if(runner)
         {
            double proposedStop = (isBuy ? barLow : barHigh);
            if(!ApplyModel1RunnerUpdate(ticket, isBuy, proposedStop,
                                        structuralTarget, tick))
            {
               retryCurrentBar = true;
               break;
            }
         }

         lastProcessedBar = barTime;
         if(!SaveModel1State(initialStop, structuralTarget, lastProcessedBar,
                             checkpoint, runner, created))
         {
            retryCurrentBar = true;
            break;
         }
      }
      if(retryCurrentBar)
         continue;
   }

   if(!foundPosition && GlobalVariableCheck(Model1StateKey("CREATED")))
   {
      datetime created =
         (datetime)(long)GlobalVariableGet(Model1StateKey("CREATED"));
      if(TimeCurrent() - created >= 60)
         ClearModel1State();
   }
}

void DrawLevel(const string lineName, const string labelName,
               const datetime startTime, const datetime endTime,
               const double price, const string text, const color clr,
               const int width)
{
   if(startTime <= 0 || endTime <= startTime || price <= 0.0)
   {
      DeleteObjectIfExists(lineName);
      DeleteObjectIfExists(labelName);
      return;
   }
   SetTrend(lineName, startTime, price, endTime, price, clr, width);
   if(ObjectFind(0, labelName) < 0)
   {
      ObjectCreate(0, labelName, OBJ_TEXT, 0, startTime, price);
      ObjectSetInteger(0, labelName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, labelName, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, labelName, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, 10);
      ObjectSetString(0, labelName, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, labelName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   }
   ObjectMove(0, labelName, 0, endTime, price);
   ObjectSetString(0, labelName, OBJPROP_TEXT, text);
   ObjectSetInteger(0, labelName, OBJPROP_COLOR, clr);
}

string LiquidityTimeframeLabel(const ENUM_TIMEFRAMES timeframe)
{
   if(timeframe == PERIOD_H4)
      return("4HR");
   if(timeframe == PERIOD_D1)
      return("DAILY");
   if(timeframe == PERIOD_MN1)
      return("MONTHLY");
   return("");
}

void DrawGoldMarker(const datetime goldTime, const double goldHigh,
                    const double goldLow)
{
   if(!InpShowGold || goldTime <= 0 || goldHigh <= 0.0 || goldLow <= 0.0)
   {
      DeleteObjectIfExists(SBX_GOLD_BOX);
      DeleteObjectIfExists(SBX_GOLD_LABEL);
      return;
   }
   datetime endTime = goldTime + 15 * 60;
   if(ObjectFind(0, SBX_GOLD_BOX) < 0)
   {
      ObjectCreate(0, SBX_GOLD_BOX, OBJ_RECTANGLE, 0, goldTime, goldHigh,
                   endTime, goldLow);
      ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_FILL, true);
      ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_BACK, true);
      ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   }
   ObjectMove(0, SBX_GOLD_BOX, 0, goldTime, goldHigh);
   ObjectMove(0, SBX_GOLD_BOX, 1, endTime, goldLow);
   ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_COLOR, InpGoldBoxColor);
   ObjectSetInteger(0, SBX_GOLD_BOX, OBJPROP_WIDTH, 2);

   datetime labelTime = goldTime + 450;
   if(ObjectFind(0, SBX_GOLD_LABEL) < 0)
   {
      ObjectCreate(0, SBX_GOLD_LABEL, OBJ_TEXT, 0, labelTime, goldHigh);
      ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_ANCHOR, ANCHOR_LOWER);
      ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, SBX_GOLD_LABEL, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   }
   ObjectMove(0, SBX_GOLD_LABEL, 0, labelTime, goldHigh);
   ObjectSetString(0, SBX_GOLD_LABEL, OBJPROP_TEXT, "0:45 CST/CDT");
   ObjectSetInteger(0, SBX_GOLD_LABEL, OBJPROP_COLOR, InpGoldBoxColor);
}

void DrawModelOne()
{
   int side = SelectedModelSide();
   g_effectiveSide = side;
   if(side == 0)
   {
      ResetModelDrawing();
      return;
   }

   LoadModelHistory();
   MqlRates goldRates[];
   ArraySetAsSeries(goldRates, true);
   int goldCopied = CopyRates(_Symbol, PERIOD_M15, 0, 160, goldRates);
   datetime goldTime = 0;
   double goldHigh = 0.0;
   double goldLow = 0.0;
   for(int sh = 0; sh < goldCopied; sh++)
   {
      if(IsGoldM15(goldRates[sh].time))
      {
         goldTime = goldRates[sh].time;
         goldHigh = goldRates[sh].high;
         goldLow = goldRates[sh].low;
         break;
      }
   }
   if(goldTime <= 0 || goldHigh <= 0.0 || goldLow <= 0.0)
   {
      ResetModelDrawing();
      return;
   }

   DrawGoldMarker(goldTime, goldHigh, goldLow);
   double goldExtreme = (side > 0 ? goldLow : goldHigh);
   datetime t1 = 0, t2 = 0, t3 = 0;
   double x1 = 0.0, x2 = 0.0, x3 = 0.0;
   ENUM_TIMEFRAMES tf1 = PERIOD_CURRENT;
   ENUM_TIMEFRAMES tf2 = PERIOD_CURRENT;
   ENUM_TIMEFRAMES tf3 = PERIOD_CURRENT;
   FindFirstOldLiquidityLevel(goldTime, goldExtreme, side, t1, x1, tf1);
   if(t1 > 0)
      FindNextOldLiquidityLevel(t1, x1, side, t2, x2, tf2);
   if(t2 > 0)
      FindNextOldLiquidityLevel(t2, x2, side, t3, x3, tf3);

   bool confirmed = false;
   datetime confirmedLevelTime = 0;
   double confirmedLevelPrice = 0.0;
   ENUM_TIMEFRAMES confirmedLevelTf = PERIOD_CURRENT;
   datetime confirmTouchTime = 0;
   datetime confirmBarTime = 0;
   double confirmPrice = 0.0;
   double confirmTapHigh = 0.0;
   double confirmTapLow = 0.0;
   if(InpDoRotate && t1 > 0 && x1 > 0.0)
   {
      datetime touchTime = 0;
      for(int i = 0; i < g_m15Count; i++)
      {
         SModelBar bar = g_m15[i];
         if(bar.openTime < goldTime)
            continue;
         // The stabber must be in a watch window; its immediate next M15 bar may confirm outside.
         bool barInSession = IsWatchM15(bar.openTime);

         if(touchTime > 0 && bar.openTime > touchTime)
         {
            int priorTapIndex = FindM15Bar(touchTime);
            if(priorTapIndex < 0 ||
               bar.openTime != g_m15[priorTapIndex].openTime + 15 * 60)
               touchTime = 0;
         }

         if(touchTime == 0)
         {
            if(barInSession && TouchesLevel(bar.high, bar.low, x1, side))
               touchTime = bar.openTime;
            continue;
         }
         if(bar.openTime <= touchTime)
            continue;

         int tapIndex = FindM15Bar(touchTime);
         if(tapIndex < 0)
         {
            touchTime = 0;
            continue;
         }
         if(EngulfsTap(bar.close, g_m15[tapIndex].high,
                       g_m15[tapIndex].low, side))
         {
            confirmed = true;
            confirmedLevelTime = t1;
            confirmedLevelPrice = x1;
            confirmedLevelTf = tf1;
            confirmTouchTime = touchTime;
            confirmPrice = (side < 0 ? g_m15[tapIndex].low : g_m15[tapIndex].high);
            confirmTapHigh = g_m15[tapIndex].high;
            confirmTapLow = g_m15[tapIndex].low;
            confirmBarTime = bar.openTime;
            TryModel1Entry(side, confirmTouchTime, confirmTapHigh, confirmTapLow,
                           confirmBarTime, false);
            FindNextOldLiquidityLevel(confirmedLevelTime, confirmedLevelPrice,
                                      side, t1, x1, tf1);
            t2 = 0;
            x2 = 0.0;
            tf2 = PERIOD_CURRENT;
            t3 = 0;
            x3 = 0.0;
            tf3 = PERIOD_CURRENT;
            if(t1 > 0)
               FindNextOldLiquidityLevel(t1, x1, side, t2, x2, tf2);
            if(t2 > 0)
               FindNextOldLiquidityLevel(t2, x2, side, t3, x3, tf3);
            touchTime = 0;
            continue;
         }

         if(t2 <= 0 || x2 <= 0.0)
         {
            t1 = 0; x1 = 0.0;
            t2 = 0; x2 = 0.0;
            t3 = 0; x3 = 0.0;
            break;
         }

         t1 = t2;
         x1 = x2;
         tf1 = tf2;
         t2 = t3;
         x2 = x3;
         tf2 = tf3;
         t3 = 0;
         x3 = 0.0;
         tf3 = PERIOD_CURRENT;
         if(t1 > 0)
            FindNextOldLiquidityLevel(t1, x1, side, t2, x2, tf2);
         if(t2 > 0)
            FindNextOldLiquidityLevel(t2, x2, side, t3, x3, tf3);
         touchTime = 0;
         if(barInSession && TouchesLevel(bar.high, bar.low, x1, side))
            touchTime = bar.openTime;
      }
   }

   datetime projectionEnd = iTime(_Symbol, PERIOD_M15, 0) + 15 * 60;
   if(projectionEnd <= TimeCurrent())
      projectionEnd = TimeCurrent();
   datetime end1 = (t1 > 0 ? projectionEnd : 0);
   datetime end2 = (t2 > 0 ? projectionEnd : 0);
   datetime end3 = (t3 > 0 ? projectionEnd : 0);
   DrawLevel(SBX_LEVEL1, SBX_LEVEL1_LBL, t1, end1, x1,
             LiquidityTimeframeLabel(tf1),
             InpLiveLevelColor, 2);
   DrawLevel(SBX_LEVEL2, SBX_LEVEL2_LBL, t2, end2, x2,
             LiquidityTimeframeLabel(tf2), InpLiveLevelColor, 2);
   DrawLevel(SBX_LEVEL3, SBX_LEVEL3_LBL, t3, end3, x3,
             LiquidityTimeframeLabel(tf3), InpLiveLevelColor, 2);

   if(confirmed && confirmTouchTime > 0 && confirmBarTime > 0 && confirmPrice > 0.0)
   {
      DrawLevel(SBX_CONFIRMED_LEVEL, SBX_CONFIRMED_LEVEL_LBL,
                confirmedLevelTime, confirmBarTime + 45 * 60,
                confirmedLevelPrice,
                "Confirmed " + LiquidityTimeframeLabel(confirmedLevelTf),
                InpLockedLevelColor, 3);
      datetime endM1 = confirmBarTime + 45 * 60;
      SetTrend(SBX_M1_LINE, confirmTouchTime, confirmPrice,
               endM1, confirmPrice, InpM1ConfirmColor, 3);
      if(ObjectFind(0, SBX_M1_LABEL) < 0)
      {
         ObjectCreate(0, SBX_M1_LABEL, OBJ_TEXT, 0, endM1, confirmPrice);
         ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_ANCHOR, ANCHOR_LEFT);
         ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_FONTSIZE, 10);
         ObjectSetString(0, SBX_M1_LABEL, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, SBX_M1_LABEL, 0, endM1, confirmPrice);
      ObjectSetString(0, SBX_M1_LABEL, OBJPROP_TEXT, "M1");
      ObjectSetInteger(0, SBX_M1_LABEL, OBJPROP_COLOR, InpM1ConfirmColor);

      datetime newestClosedM15 = (g_m15Count > 0 ?
                                  g_m15[g_m15Count - 1].openTime : 0);
      if(InpEnableM1Alert && confirmBarTime == newestClosedM15 &&
         (confirmTouchTime != g_lastAlertTouch || confirmBarTime != g_lastAlertBar))
      {
         g_lastAlertTouch = confirmTouchTime;
         g_lastAlertBar = confirmBarTime;
         string direction = (side < 0 ? "SELLING" : "BUYING");
         Alert("CRT ", _Symbol, " - ", direction, " - Blue Line / M1 Confirmed");
      }
   }
   else
   {
      DeleteObjectIfExists(SBX_CONFIRMED_LEVEL);
      DeleteObjectIfExists(SBX_CONFIRMED_LEVEL_LBL);
      DeleteObjectIfExists(SBX_M1_LINE);
      DeleteObjectIfExists(SBX_M1_LABEL);
   }
}

         bool ParseSession(const string session, int &startMinute, int &endMinute)
         {
            if(StringLen(session) < 9 || StringSubstr(session, 4, 1) != "-")
               return(false);
            string startText = StringSubstr(session, 0, 4);
            string endText = StringSubstr(session, 5, 4);
            int startHour = (int)StringToInteger(StringSubstr(startText, 0, 2));
            int startMin = (int)StringToInteger(StringSubstr(startText, 2, 2));
            int endHour = (int)StringToInteger(StringSubstr(endText, 0, 2));
            int endMin = (int)StringToInteger(StringSubstr(endText, 2, 2));
            if(startHour < 0 || startHour > 23 || startMin < 0 || startMin > 59 ||
               endHour < 0 || endHour > 23 || endMin < 0 || endMin > 59)
               return(false);
            startMinute = startHour * 60 + startMin;
            endMinute = endHour * 60 + endMin;
            return(true);
         }

         bool SessionConfig(const int index, bool &enabled, string &name,
                            string &session, string &timezone, color &clr)
         {
            if(index == 0)
            {
               enabled = InpShowFirstSession;
               name = InpFirstSessionName;
               session = InpFirstSessionTime;
               timezone = InpFirstSessionTimezone;
               clr = InpFirstSessionColor;
               return(true);
            }
            if(index == 1)
            {
               enabled = InpShowSecondSession;
               name = InpSecondSessionName;
               session = InpSecondSessionTime;
               timezone = InpSecondSessionTimezone;
               clr = InpSecondSessionColor;
               return(true);
            }
            if(index == 2)
            {
               enabled = InpShowThirdSession;
               name = InpThirdSessionName;
               session = InpThirdSessionTime;
               timezone = InpThirdSessionTimezone;
               clr = InpThirdSessionColor;
               return(true);
            }
            return(false);
         }

         int SessionDayKey(const MqlDateTime &local, const bool previousDay)
         {
            datetime day = MakeUtc(local.year, local.mon, local.day, 0, 0);
            if(previousDay)
               day -= 86400;
            MqlDateTime date;
            TimeToStruct(day, date);
            return(date.year * 10000 + date.mon * 100 + date.day);
         }

         bool SessionStateForBar(const datetime brokerTime, const string session,
                                 const string timezone, bool &inside, int &dayKey)
         {
            int startMinute, endMinute;
            if(!ParseSession(session, startMinute, endMinute))
               return(false);
            MqlDateTime local;
            if(!LocalDateTime(brokerTime, timezone, local))
               return(false);
            int minute = local.hour * 60 + local.min;
            bool overnight = (endMinute <= startMinute);
            inside = (overnight ?
               (minute >= startMinute || minute < endMinute) :
               (minute >= startMinute && minute < endMinute));
            dayKey = SessionDayKey(local, overnight && minute < endMinute);
            return(true);
         }

         bool IsWatchM15(const datetime brokerTime)
         {
            string sessions[3];
            string timezones[3];
            sessions[0] = InpFirstSessionTime;
            sessions[1] = InpSecondSessionTime;
            sessions[2] = InpThirdSessionTime;
            timezones[0] = InpFirstSessionTimezone;
            timezones[1] = InpSecondSessionTimezone;
            timezones[2] = InpThirdSessionTimezone;

            for(int i = 0; i < 3; i++)
            {
               bool inside = false;
               int dayKey = 0;
               if(SessionStateForBar(brokerTime, sessions[i], timezones[i],
                                     inside, dayKey) && inside)
                  return(true);
            }
            return(false);
         }

         string SessionObjectBase(const int index, const int dayKey)
         {
            return("SBX_SES_" + IntegerToString(index + 1) + "_" +
                   IntegerToString(dayKey));
         }

         void DrawSessionTracker(const int index)
         {
            if(index < 0 || index >= 3 || !g_sessions[index].active)
               return;
            bool enabled;
            string name, session, timezone;
            color clr;
            SessionConfig(index, enabled, name, session, timezone, clr);
            string base = SessionObjectBase(index, g_sessions[index].dayKey);
            string boxName = base + "_BOX";
            string openName = base + "_OPEN";
            string closeName = base + "_CLOSE";
            string avgName = base + "_AVG";
            string labelName = base + "_LABEL";
            int seconds = PeriodSeconds(_Period);
            if(seconds <= 0)
               seconds = 60;
            datetime endTime = g_sessions[index].lastBar + seconds;

            if(ObjectFind(0, boxName) < 0)
            {
               ObjectCreate(0, boxName, OBJ_RECTANGLE, 0, g_sessions[index].firstBar,
                            g_sessions[index].high, endTime, g_sessions[index].low);
               ObjectSetInteger(0, boxName, OBJPROP_SELECTABLE, false);
               ObjectSetInteger(0, boxName, OBJPROP_HIDDEN, true);
               ObjectSetInteger(0, boxName, OBJPROP_FILL, true);
               ObjectSetInteger(0, boxName, OBJPROP_BACK, true);
               ObjectSetInteger(0, boxName, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
            }
            ObjectMove(0, boxName, 0, g_sessions[index].firstBar, g_sessions[index].high);
            ObjectMove(0, boxName, 1, endTime, g_sessions[index].low);
            ObjectSetInteger(0, boxName, OBJPROP_COLOR, clr);
            ObjectSetInteger(0, boxName, OBJPROP_WIDTH, 1);

            if(InpShowSessionOpenClose)
               SetTrend(openName, g_sessions[index].firstBar, g_sessions[index].openPrice,
                        endTime, g_sessions[index].openPrice, clr, 1, STYLE_DASH);
            else
               DeleteObjectIfExists(openName);
            if(InpShowSessionOpenClose)
               SetTrend(closeName, g_sessions[index].firstBar, g_sessions[index].closePrice,
                        endTime, g_sessions[index].closePrice, clr, 1, STYLE_DASH);
            else
               DeleteObjectIfExists(closeName);
            DeleteObjectIfExists(avgName);
            DeleteObjectIfExists(labelName);
         }

         void BeginSessionTracker(const int index, const MqlRates &bar, const int dayKey)
         {
            string name, session, timezone;
            bool enabled;
            color clr;
            SessionConfig(index, enabled, name, session, timezone, clr);
            g_sessions[index].active = true;
            g_sessions[index].dayKey = dayKey;
            g_sessions[index].boxName = SessionObjectBase(index, dayKey) + "_BOX";
            g_sessions[index].openName = SessionObjectBase(index, dayKey) + "_OPEN";
            g_sessions[index].closeName = SessionObjectBase(index, dayKey) + "_CLOSE";
            g_sessions[index].avgName = SessionObjectBase(index, dayKey) + "_AVG";
            g_sessions[index].labelName = SessionObjectBase(index, dayKey) + "_LABEL";
            g_sessions[index].firstBar = bar.time;
            g_sessions[index].lastBar = bar.time;
            g_sessions[index].openPrice = bar.open;
            g_sessions[index].closePrice = bar.close;
            g_sessions[index].high = bar.high;
            g_sessions[index].low = bar.low;
            g_sessions[index].sumClose = bar.close;
            g_sessions[index].bars = 1;
            g_sessions[index].currentBarClose = bar.close;
         }

         void ProcessSessionBar(const int index, const MqlRates &bar,
                                const int currentDayKey)
         {
            bool enabled;
            string name, session, timezone;
            color clr;
            SessionConfig(index, enabled, name, session, timezone, clr);
            bool inside = false;
            int dayKey = 0;
            if(enabled && InpShowSessions)
               SessionStateForBar(bar.time, session, timezone, inside, dayKey);
            if(dayKey != currentDayKey)
               inside = false;

            if(!inside || (g_sessions[index].active &&
                           g_sessions[index].dayKey != dayKey))
            {
               if(g_sessions[index].active)
               {
                  DrawSessionTracker(index);
                  g_sessions[index].active = false;
               }
            }
            if(!inside)
               return;
            if(!g_sessions[index].active)
               BeginSessionTracker(index, bar, dayKey);
            else
            {
               if(g_sessions[index].lastBar != bar.time)
               {
                  g_sessions[index].bars++;
                  g_sessions[index].sumClose += bar.close;
                  g_sessions[index].lastBar = bar.time;
               }
               else
                  g_sessions[index].sumClose += bar.close - g_sessions[index].currentBarClose;
               g_sessions[index].currentBarClose = bar.close;
               g_sessions[index].closePrice = bar.close;
               g_sessions[index].high = MathMax(g_sessions[index].high, bar.high);
               g_sessions[index].low = MathMin(g_sessions[index].low, bar.low);
            }
         }

         void DeleteSessionObjects()
         {
            for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
            {
               string name = ObjectName(0, i, -1, -1);
               if(StringFind(name, "SBX_SES_") == 0)
                  ObjectDelete(0, name);
            }
         }

         void BuildSessions()
         {
            DeleteSessionObjects();
            ZeroMemory(g_sessions);
            g_sessionsBuilt = true;
            int seconds = PeriodSeconds(_Period);
            if(!InpShowSessions || seconds <= 0 || seconds >= 86400)
            {
               g_lastChartBar = iTime(_Symbol, _Period, 0);
               return;
            }

            int available = Bars(_Symbol, _Period);
            int count = MathMin(available, 5000);
            if(count <= 0)
               return;
            MqlRates rates[];
            ArraySetAsSeries(rates, true);
            int copied = CopyRates(_Symbol, _Period, 0, count, rates);
            if(copied <= 0)
               return;
            int currentDayKeys[3];
            ArrayInitialize(currentDayKeys, 0);
            datetime now = TimeCurrent();
            for(int s = 0; s < 3; s++)
            {
               bool enabled, inside;
               string name, session, timezone;
               color clr;
               int dayKey = 0;
               if(SessionConfig(s, enabled, name, session, timezone, clr) &&
                  enabled && InpShowSessions &&
                  SessionStateForBar(now, session, timezone, inside, dayKey))
                  currentDayKeys[s] = dayKey;
            }
            for(int i = copied - 1; i >= 0; i--)
               for(int s = 0; s < 3; s++)
                  ProcessSessionBar(s, rates[i], currentDayKeys[s]);
            for(int s = 0; s < 3; s++)
               DrawSessionTracker(s);
            g_lastChartBar = iTime(_Symbol, _Period, 0);
         }

         void UpdateLiveSessionBar()
         {
            if(!InpShowSessions || PeriodSeconds(_Period) <= 0 ||
               PeriodSeconds(_Period) >= 86400)
               return;
            MqlRates current[];
            ArraySetAsSeries(current, true);
            if(CopyRates(_Symbol, _Period, 0, 1, current) != 1)
               return;
            for(int s = 0; s < 3; s++)
            {
               bool enabled;
               string name, session, timezone;
               color clr;
               SessionConfig(s, enabled, name, session, timezone, clr);
               bool inside = false;
               int dayKey = 0;
               if(!enabled || !SessionStateForBar(current[0].time, session, timezone,
                                                  inside, dayKey) || !inside)
                  continue;
               if(!g_sessions[s].active || g_sessions[s].dayKey != dayKey ||
                  g_sessions[s].lastBar != current[0].time)
                  continue;
               g_sessions[s].sumClose += current[0].close - g_sessions[s].currentBarClose;
               g_sessions[s].currentBarClose = current[0].close;
               g_sessions[s].closePrice = current[0].close;
               g_sessions[s].high = MathMax(g_sessions[s].high, current[0].high);
               g_sessions[s].low = MathMin(g_sessions[s].low, current[0].low);
               DrawSessionTracker(s);
            }
         }

         void DeleteSandboxObjects()
         {
            for(int i = ObjectsTotal(0, -1, -1) - 1; i >= 0; i--)
            {
               string name = ObjectName(0, i, -1, -1);
               if(StringFind(name, SBX_PREFIX) == 0)
                  ObjectDelete(0, name);
            }
         }

         void ManageSandboxOteTrail()
         {
            for(int i = PositionsTotal() - 1; i >= 0; i--)
            {
               const ulong ticket = PositionGetTicket(i);
               if(ticket == 0 || !PositionSelectByTicket(ticket))
                  continue;
               if((ulong)PositionGetInteger(POSITION_MAGIC) != SBX_CRT_ENTRY_MAGIC ||
                  StringFind(PositionGetString(POSITION_COMMENT), "OTE") < 0)
                  continue;
               const string runKey = "CF_RUN_" + IntegerToString((long)ticket);
               const ulong positionId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
               if(!GlobalVariableCheck(runKey))
               {
                  if(positionId == 0 || !GlobalVariableCheck(CRT_OteMidStopKey(positionId)))
                     continue;
                  if(GlobalVariableSet(runKey, 1.0) == 0)
                  {
                     PrintFormat("Sandbox OTE trail: cannot recover runner ticket #%I64u", ticket);
                     continue;
                  }
               }

               CRT_OteRetryMidStop(ticket, g_cf_trade);
               if(!PositionSelectByTicket(ticket))
                  continue;
               const string symbol = PositionGetString(POSITION_SYMBOL);
               const long type = PositionGetInteger(POSITION_TYPE);
               const double sl = PositionGetDouble(POSITION_SL);
               const double tp = PositionGetDouble(POSITION_TP);
               const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
               const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
               const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
               const datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
               double trail = sl;
               if(!SwingTrailSuggestSlForPosition(symbol, type, sl, bid, ask, point,
                                                   trail, opened, true))
                  continue;
               g_cf_trade.SetExpertMagicNumber(SBX_CRT_ENTRY_MAGIC);
               g_cf_trade.SetTypeFillingBySymbol(symbol);
               const bool modified = g_cf_trade.PositionModify(ticket, trail, tp);
               const uint retcode = g_cf_trade.ResultRetcode();
               if(modified && (retcode == TRADE_RETCODE_DONE ||
                               retcode == TRADE_RETCODE_NO_CHANGES))
                  SwingTrailConfirmApplied(symbol);
               else
                  PrintFormat("Sandbox OTE trail — modify failed ticket #%I64u: %u %s",
                              ticket, retcode, g_cf_trade.ResultRetcodeDescription());
            }
         }

         void RefreshSandbox()
         {
            SandboxNewsPoll();
            if(g_lastWeeklyTime == 0)
               InitializeWeeklyHistory();
            else
               UpdateWeeklyBias();
            UpdateBiasPanel();
            ManageBiasFlipExits();
            g_sbxCrtEntryTakeTrades = SandboxCrtEntryEnabled();
            g_sandboxCrtEntry.Update(g_sandboxCrtWatch, g_sandboxCrtConfig, CRT_NONE);
            ManageSandboxOteTrail();
            CRT_AlertOnTimer(g_sandboxCrtWatch, g_sandboxCrtConfig,
                             SweepTolerancePoints, KeyLevelTolerancePoints);
            CRT_XmlHeartbeat();
            ManageModel1BreakEven();
            DrawModelOne();
            DrawWeeklyTrueOpenLine();
            TryModel1RetryEntry();
            datetime chartBar = iTime(_Symbol, _Period, 0);
            if(!g_sessionsBuilt || chartBar != g_lastChartBar)
               BuildSessions();
            else
               UpdateLiveSessionBar();
            ChartRedraw(0);
         }

         int OnInit()
         {
            g_sandboxCrtEntry.ProtectOte1Pending();
            ClearSandboxDashboard();
            CRT_WipeEverythingOnRemove();
            if(!IsSupportedTimezone(InpFirstSessionTimezone) ||
               !IsSupportedTimezone(InpSecondSessionTimezone) ||
               !IsSupportedTimezone(InpThirdSessionTimezone))
            {
               Print("Sandbox EA supports America/Chicago, America/New_York, and fixed GMT hour offsets.");
               return(INIT_PARAMETERS_INCORRECT);
            }
            g_trade.SetExpertMagicNumber(SBX_MODEL1_MAGIC);
            g_trade.SetDeviationInPoints(20);
            g_trade.SetTypeFillingBySymbol(_Symbol);
            ArrayResize(g_sandboxCrtWatch, 1);
            g_sandboxCrtWatch[0] = _Symbol;
            g_sandboxCrtConfig.tf = PERIOD_CURRENT;
            g_sandboxCrtConfig.sweepTolerancePrice = 0.0;
            g_sandboxCrtConfig.keyLevelTolerancePrice = 0.0;
            g_sandboxCrtConfig.maxBarsScan = MathMax(50, KeyLevelScanBars);
            g_sandboxCrtConfig.maxCRTAgeCandles = MathMax(0, MaxCRTAgeCandles);
            g_sandboxCrtConfig.srSwingStrength = MathMax(1, SR_SwingStrength);
            g_sandboxCrtConfig.enableFVG = EnableFVG;
            g_sandboxCrtConfig.enableOrderBlock = EnableOrderBlock;
            g_sandboxCrtConfig.enableBreaker = EnableBreakerBlock;
            g_sandboxCrtConfig.enableSR = EnableSupportResistance;
            g_sandboxCrtConfig.enableOC = EnableOpenClose;
            g_sandboxCrtConfig.enableATH = EnableAllTimeHigh;
            g_sandboxCrtConfig.requireKeyBeyondExtreme = RequireKeyBeyondExtreme;
            g_sandboxCrtConfig.enableDebug = false;
            CRT_AlertInit(g_sandboxCrtWatch, g_sandboxCrtConfig,
                          SweepTolerancePoints, KeyLevelTolerancePoints);
            CRT_XmlInit();
            SwingTrailInit(PERIOD_M2, 2, 150);
            PrintFormat("Sandbox entry switches: Model1=%s, CRT Entry (OTE)=%s",
                        (SandboxModel1EntryEnabled() ? "ON" : "OFF"),
                        (SandboxCrtEntryEnabled() ? "ON" : "OFF"));
            if(InpSandboxNewsEnable)
               Print("Sandbox news enabled: HIGH-impact +/- ", InpSandboxNewsMinutes,
                     "m entry block | pre-news breakeven=",
                     (InpSandboxNewsBeBefore ? "ON" : "OFF"),
                     " | alert=", (InpSandboxNewsAlert ? "ON" : "OFF"));
            g_lastEntryProcessedM15 = iTime(_Symbol, PERIOD_M15, 1);
            InitializeWeeklyHistory();
            DrawModelOne();
            BuildSessions();
            EventSetTimer(1);
            return(INIT_SUCCEEDED);
         }

         void OnDeinit(const int reason)
         {
            EventKillTimer();
            SwingTrailDeinit();
            g_sbxCrtEntryTakeTrades = false;
            CRT_AlertDeinit();
            CRT_XmlDeinit();
            ClearSandboxDashboard();
            CRT_WipeEverythingOnRemove();
            DeleteSandboxObjects();
         }

         void OnTick()
         {
            RefreshSandbox();
         }

         void OnTimer()
         {
            RefreshSandbox();
         }
