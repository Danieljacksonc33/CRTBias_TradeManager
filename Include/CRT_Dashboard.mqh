//+------------------------------------------------------------------+
//| CRT_Dashboard.mqh — scanner list + chart bias letter + price HUD |
//+------------------------------------------------------------------+
#ifndef CRT_DASHBOARD_MQH
#define CRT_DASHBOARD_MQH

#include "CRT_Types.mqh"
#include "CRT_Scanner.mqh"
#include "CRT_Lines.mqh"

// Defined in CRT_Risk.mqh (included after InpInitialDeposit in the .mq5).
void CRT_RiskDashUpdate();
void CRT_RiskDashClear();

#define CRT_BIAS_LETTER "CRT_BIAS_LETTER"
#define CRT_BIAS_SUB    "CRT_BIAS_SUB"

string CRT_BuildChartDetail(const SCRTResult &r, const ENUM_TIMEFRAMES tf)
{
   if(r.status != STATUS_CONFIRMED || r.bias == CRT_NONE)
      return("Chart " + _Symbol + ": no live CRT\n");

   // CRT range side is setup geometry — not the Turtle Bias panel.
   return(
      "Chart " + _Symbol + " CRT: " + CRT_BiasSideText(r.bias) + "\n"
      "Range: " + TimeToString(r.rangeTime, TIME_DATE|TIME_MINUTES) + "\n"
      "Key: " + r.keyName + "\n"
   );
}

void CRT_BiasLetterClear()
{
   ObjectDelete(0, CRT_BIAS_LETTER);
   ObjectDelete(0, CRT_BIAS_SUB);
}

// Letter = Turtle Bias only (Bias, else Ret). Never CRT-structure / zigzag.
void CRT_BiasLetterUpdate(const int turtleBiasDir, const int turtleRetDir)
{
   string letter = "—";
   string sub = "NONE";
   color clr = clrGray;

   const int side = (turtleBiasDir != 0 ? turtleBiasDir : turtleRetDir);
   if(side > 0)
   {
      letter = "B";
      sub = (turtleBiasDir > 0 ? "BIAS" : "RET");
      clr = clrLime;
   }
   else if(side < 0)
   {
      letter = "S";
      sub = (turtleBiasDir < 0 ? "BIAS" : "RET");
      clr = clrRed;
   }

   if(ObjectFind(0, CRT_BIAS_LETTER) < 0)
   {
      ObjectCreate(0, CRT_BIAS_LETTER, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_HIDDEN, true);
      ObjectSetString(0, CRT_BIAS_LETTER, OBJPROP_FONT, "Arial Black");
   }
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_BACK, false);
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_ZORDER, CRT_BIAS_ZORDER);
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_XDISTANCE, CRT_BIAS_X);
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_YDISTANCE, CRT_BIAS_Y);
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_FONTSIZE, CRT_BIAS_FONT);
   ObjectSetInteger(0, CRT_BIAS_LETTER, OBJPROP_COLOR, clr);
   ObjectSetString(0, CRT_BIAS_LETTER, OBJPROP_TEXT, letter);

   if(ObjectFind(0, CRT_BIAS_SUB) < 0)
   {
      ObjectCreate(0, CRT_BIAS_SUB, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_HIDDEN, true);
      ObjectSetString(0, CRT_BIAS_SUB, OBJPROP_FONT, "Arial");
   }
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_BACK, false);
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_ZORDER, CRT_BIAS_ZORDER);
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_XDISTANCE, CRT_SUB_X);
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_YDISTANCE, CRT_SUB_Y);
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_FONTSIZE, CRT_SUB_FONT);
   ObjectSetInteger(0, CRT_BIAS_SUB, OBJPROP_COLOR, clr);
   ObjectSetString(0, CRT_BIAS_SUB, OBJPROP_TEXT, sub);
}

void CRT_DashboardUpdate(const SCRTResult &chartResult,
                         const ENUM_TIMEFRAMES tf,
                         const int watchedCount,
                         SCRTScanHit &hits[],
                         const bool showPriceLabels,
                         const color clrHigh,
                         const color clrLow,
                         const int turtleBiasDir = 0,
                         const int turtleRetDir = 0)
{
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i);
      if(StringFind(name, "CRT_SCAN_") == 0)
         ObjectDelete(0, name);
   }

   const string body =
      CRT_BuildScannerText(tf, watchedCount, hits) +
      "\n" +
      CRT_BuildChartDetail(chartResult, tf);

   Comment(body);

   // Letter = Turtle Bias/Ret only — not CRT-structure B/S.
   CRT_BiasLetterUpdate(turtleBiasDir, turtleRetDir);
   CRT_PriceHudUpdate(chartResult, clrHigh, clrLow, showPriceLabels);
   CRT_RiskDashUpdate(); // Money avail + Risk/entry (InitialDeposit)
   ChartRedraw(0);
}

void CRT_DashboardClear()
{
   Comment("");
   CRT_BiasLetterClear();
   CRT_HudLabelDeleteAll();
   CRT_RiskDashClear();
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i);
      if(StringFind(name, "CRT_SCAN_") == 0)
         ObjectDelete(0, name);
   }
}

#endif
