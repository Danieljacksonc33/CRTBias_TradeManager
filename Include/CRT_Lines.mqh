//+------------------------------------------------------------------+
//| CRT_Lines.mqh — CRT range lines + yellow key + price HUD helpers |
//+------------------------------------------------------------------+
// Price HUD rules (strict):
// - Shown ONLY when chart has live confirmed CRT bias AND labels enabled.
// - Never drawn on the CRT/key lines.
// - Lower-RIGHT corner, LEFT of the B/S letter (shared layout constants).
// - Drawn AFTER the B/S letter (caller order) so the letter cannot cover it.
// - Cleared when bias gone / labels off.
//+------------------------------------------------------------------+
#ifndef CRT_LINES_MQH
#define CRT_LINES_MQH

#include "CRT_Types.mqh"

#define CRT_LINE_HIGH    "CRT_H_LINE"
#define CRT_LINE_LOW     "CRT_L_LINE"
#define CRT_LINE_BOX     "CRT_RANGE_BOX"
#define CRT_HIGH_LABEL   "CRT_H_LABEL"
#define CRT_LOW_LABEL    "CRT_L_LABEL"
#define CRT_KEY_LINE     "CRT_KEY_LINE"
#define CRT_KEY_LABEL    "CRT_KEY_LABEL"
#define CRT_TARGET_LABEL "CRT_TARGET_LABEL"
#define CRT_KEY_BOX      "CRT_KEY_BOX"
// Bias CRT H/L that follows you onto the CISD LTF (all periods).
#define CRT_SETUP_HIGH   "CRT_SETUP_H"
#define CRT_SETUP_LOW    "CRT_SETUP_L"
#define CRT_SETUP_BOX    "CRT_SETUP_BOX"
#define CRT_SETUP_LINE_PFX "CRT_SETUP_LINE" // midnight / Turtle setup stubs
#define CRT_TURTLE_SETUP     "CRT_SETUP_LINE_TS"
#define CRT_TURTLE_SETUP_L   "CRT_SETUP_LINE_TS_L"
#define CRT_TURTLE_SETUP_BOX "CRT_SETUP_LINE_TS_BOX"

// Shared lower-right layout (CORNER_RIGHT_LOWER, ANCHOR_RIGHT_LOWER).
// Larger X = further LEFT from the right edge.
// B/S letter sits near the right edge; price HUD sits clearly LEFT of it.
#define CRT_BIAS_X       14
#define CRT_BIAS_Y       50
#define CRT_BIAS_FONT    56
#define CRT_SUB_X        14
#define CRT_SUB_Y        18
#define CRT_SUB_FONT     12

#define CRT_HUD_X        200   // left of B (B width ~70px at font 56 → left edge ~84)
#define CRT_HUD_Y0       142   // H
#define CRT_HUD_Y1       108   // L  (+34px gap)
#define CRT_HUD_Y2       74    // key (+34px gap)
#define CRT_HUD_FONT_SZ  10
#define CRT_HUD_ZORDER   100
#define CRT_BIAS_ZORDER  0

string CRT_FmtPrice(const double price)
{
   const int digs = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   return(DoubleToString(price, digs));
}

// Same key price used by the yellow line (proximal edge for zones).
bool CRT_KeyPriceFromResult(const SCRTResult &r, double &keyPrice)
{
   keyPrice = 0.0;
   if(r.keyLevelHigh <= 0.0 || r.keyLevelLow <= 0.0 || r.confirmationTime <= 0)
      return(false);

   const double topK = MathMax(r.keyLevelHigh, r.keyLevelLow);
   const double botK = MathMin(r.keyLevelHigh, r.keyLevelLow);
   const bool isZone = (MathAbs(topK - botK) >= _Point * 0.5);

   keyPrice = topK;
   if(isZone)
      keyPrice = (r.bias == CRT_BEARISH) ? botK : topK;

   return(keyPrice > 0.0);
}

void CRT_HudLabelDeleteAll()
{
   ObjectDelete(0, CRT_HIGH_LABEL);
   ObjectDelete(0, CRT_LOW_LABEL);
   ObjectDelete(0, CRT_KEY_LABEL);
}

void CRT_LinesDeleteRange()
{
   ObjectDelete(0, CRT_LINE_HIGH);
   ObjectDelete(0, CRT_LINE_LOW);
   ObjectDelete(0, CRT_LINE_BOX);
   ObjectDelete(0, CRT_KEY_LINE);
   ObjectDelete(0, "CRT_KEY_HI");
   ObjectDelete(0, "CRT_KEY_LO");
   ObjectDelete(0, CRT_KEY_BOX);
}

// Wipe every chart object / leftover GV from this EA (including old experimental builds).
// Keep CRT_CISD_* and CRT_SETUP_* — stick through TF switches until TP/SL.
void CRT_WipeAllResiduals()
{
   const int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i, -1, -1);
      if(name == "")
         continue;
      if(StringFind(name, "CRT_") != 0)
         continue;
      if(StringFind(name, "CRT_CISD_") == 0)
         continue;
      if(StringFind(name, "CRT_SETUP_") == 0)
         continue;
      if(StringFind(name, "CRT_QTO_") == 0)
         continue; // Quarterly True Opens — redrawn separately
      ObjectDelete(0, name);
   }

   // Experimental kill-locks + version stamp GVs from modified builds
   const int gvTotal = GlobalVariablesTotal();
   for(int g = gvTotal - 1; g >= 0; g--)
   {
      const string gv = GlobalVariableName(g);
      if(gv == "")
         continue;
      if(StringFind(gv, "CRT_DEAD_") == 0 ||
         StringFind(gv, "CRT_EA_") == 0)
         GlobalVariableDel(gv);
   }

   ObjectDelete(0, "CRT_EA_VERSION");
   ChartRedraw(0);
}

void CRT_LinesDelete()
{
   CRT_WipeAllResiduals();
   CRT_LinesDeleteRange();
   ObjectDelete(0, CRT_TARGET_LABEL);
   CRT_HudLabelDeleteAll();
}

// EA remove / chart detach: force-delete EVERY CRT visual (esp. CISD arrows).
// ObjectsDeleteAll(prefix) is the reliable path — manual loops miss hidden/TF-filtered objs.
void CRT_WipeEverythingOnRemove()
{
   const long cid = ChartID();

   // Prefix wipes — CISD arrow/box/text/TP/SL first, then all CRT_*.
   ObjectsDeleteAll(cid, "CRT_CISD_");
   ObjectsDeleteAll(cid, "CRT_SETUP_");
   ObjectsDeleteAll(cid, "CRT_QTO_");
   ObjectsDeleteAll(cid, "CRT_");

   // Arrow/text passes: only CRT_/CISD names (never wipe user drawings).
   for(int pass = 0; pass < 4; pass++)
   {
      const int total = ObjectsTotal(cid, -1, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         const string name = ObjectName(cid, i, -1, -1);
         if(name == "")
            continue;
         if(StringFind(name, "CRT_") == 0 || StringFind(name, "CISD") >= 0)
            ObjectDelete(cid, name);
      }
      // Explicit CISD arrow type scan by name.
      const int nArr = ObjectsTotal(cid, -1, OBJ_ARROW);
      for(int a = nArr - 1; a >= 0; a--)
      {
         const string an = ObjectName(cid, a, -1, OBJ_ARROW);
         if(an != "" && (StringFind(an, "CRT_") == 0 || StringFind(an, "CISD") >= 0))
            ObjectDelete(cid, an);
      }
   }

   // Named helpers (no-op if already gone).
   CRT_CisdMarkClearAll();
   CRT_LinesDeleteRange();
   CRT_SetupLinesClear();
   CRT_SetupMidnightLineClear();
   ObjectDelete(cid, CRT_TARGET_LABEL);
   CRT_HudLabelDeleteAll();
   ObjectDelete(cid, "CRT_EA_VERSION");

   const int gvTotal = GlobalVariablesTotal();
   for(int g = gvTotal - 1; g >= 0; g--)
   {
      const string gv = GlobalVariableName(g);
      if(gv == "")
         continue;
      if(StringFind(gv, "CRT_DEAD_") == 0 ||
         StringFind(gv, "CRT_EA_") == 0 ||
         StringFind(gv, "CRT_XML_") == 0 ||
         StringFind(gv, "CRT_ALERT_") == 0)
         GlobalVariableDel(gv);
   }
   Comment("");
   ChartRedraw(cid);
}

void CRT_LinesEnsure(const string name, const datetime t0, const double price,
                     const datetime t1, const color clr, const int width)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_TREND, 0, t0, price, t1, price);
      ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectMove(0, name, 0, t0, price);
   ObjectMove(0, name, 1, t1, price);
}

void CRT_HudLabelEnsure(const string name,
                        const string text,
                        const color clr,
                        const int xDist,
                        const int yDist)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   }
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, CRT_HUD_ZORDER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, xDist);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, yDist);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, CRT_HUD_FONT_SZ);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
}

// Must be called AFTER CRT_BiasLetterUpdate so B/S cannot paint over these.
void CRT_PriceHudUpdate(const SCRTResult &r,
                        const color clrHigh,
                        const color clrLow,
                        const bool show)
{
   if(!show ||
      r.status != STATUS_CONFIRMED ||
      r.bias == CRT_NONE ||
      r.crtHigh <= 0.0 ||
      r.crtLow <= 0.0)
   {
      CRT_HudLabelDeleteAll();
      return;
   }

   CRT_HudLabelEnsure(CRT_HIGH_LABEL,
                      "H " + CRT_FmtPrice(r.crtHigh),
                      clrHigh, CRT_HUD_X, CRT_HUD_Y0);
   CRT_HudLabelEnsure(CRT_LOW_LABEL,
                      "L " + CRT_FmtPrice(r.crtLow),
                      clrLow, CRT_HUD_X, CRT_HUD_Y1);

   double keyPrice = 0.0;
   if(CRT_KeyPriceFromResult(r, keyPrice))
   {
      string keyTag = r.keyName;
      if(keyTag == "")
         keyTag = "KEY";
      CRT_HudLabelEnsure(CRT_KEY_LABEL,
                         keyTag + " " + CRT_FmtPrice(keyPrice),
                         clrGold, CRT_HUD_X, CRT_HUD_Y2);
   }
   else
   {
      ObjectDelete(0, CRT_KEY_LABEL);
   }
}

void CRT_TargetLabelUpdate(const SCRTResult &r)
{
   if(r.status != STATUS_CONFIRMED || r.bias == CRT_NONE ||
      !r.hasTarget || r.targetTime <= 0 || r.targetPrice <= 0.0)
   {
      ObjectDelete(0, CRT_TARGET_LABEL);
      return;
   }

   const color col = clrOrange;
   if(ObjectFind(0, CRT_TARGET_LABEL) < 0)
   {
      ObjectCreate(0, CRT_TARGET_LABEL, OBJ_TEXT, 0, r.targetTime, r.targetPrice);
      ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_BACK, true);
      ObjectSetString(0, CRT_TARGET_LABEL, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_FONTSIZE, 8);
   }
   ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_COLOR, col);
   ObjectSetInteger(0, CRT_TARGET_LABEL, OBJPROP_ANCHOR,
                    r.targetAbove ? ANCHOR_LOWER : ANCHOR_UPPER);
   ObjectSetString(0, CRT_TARGET_LABEL, OBJPROP_TEXT, "target");
   ObjectMove(0, CRT_TARGET_LABEL, 0, r.targetTime, r.targetPrice);
}

void CRT_LinesUpdate(const SCRTResult &r, const ENUM_TIMEFRAMES crtTf,
                     const bool enable,
                     const color clrHigh, const color clrLow, const int width,
                     const int extendBars)
{
   if(!enable)
   {
      CRT_LinesDeleteRange();
      ObjectDelete(0, CRT_TARGET_LABEL);
      return;
   }

   const bool live = (r.status == STATUS_CONFIRMED && r.bias != CRT_NONE &&
                      r.rangeTime > 0 && r.crtHigh > 0.0 && r.crtLow > 0.0);

   if(!live)
   {
      CRT_LinesDeleteRange();
   }
   else
   {
      const datetime t0 = r.rangeTime;
      const double wickH = r.crtHigh;
      const double wickL = r.crtLow;
      const int bars = MathMax(1, extendBars);
      const datetime t1 = t0 + (datetime)PeriodSeconds(crtTf) * bars;
      const datetime tCandleEnd = t0 + (datetime)PeriodSeconds(crtTf);

      CRT_LinesEnsure(CRT_LINE_HIGH, t0, wickH, t1, clrHigh, width);
      CRT_LinesEnsure(CRT_LINE_LOW,  t0, wickL, t1, clrLow,  width);

      if(ObjectFind(0, CRT_LINE_BOX) < 0)
      {
         ObjectCreate(0, CRT_LINE_BOX, OBJ_RECTANGLE, 0, t0, wickH, tCandleEnd, wickL);
         ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_FILL, false);
         ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_BACK, true);
         ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_STYLE, STYLE_DOT);
      }
      ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_COLOR, clrHigh);
      ObjectSetInteger(0, CRT_LINE_BOX, OBJPROP_WIDTH, 1);
      ObjectMove(0, CRT_LINE_BOX, 0, t0, wickH);
      ObjectMove(0, CRT_LINE_BOX, 1, tCandleEnd, wickL);

      ObjectDelete(0, CRT_KEY_BOX);
      double keyPrice = 0.0;
      if(CRT_KeyPriceFromResult(r, keyPrice))
      {
         datetime tKey = r.keyLevelTime;
         if(tKey <= 0)
            tKey = r.rangeTime;
         datetime tLeft  = tKey;
         datetime tRight = r.confirmationTime;
         if(tLeft > tRight)
         {
            datetime tmp = tLeft;
            tLeft = tRight;
            tRight = tmp;
         }
         tRight = tRight + (datetime)PeriodSeconds(crtTf);

         CRT_LinesEnsure(CRT_KEY_LINE, tLeft, keyPrice, tRight, clrGold, 2);
         ObjectSetInteger(0, CRT_KEY_LINE, OBJPROP_STYLE, STYLE_SOLID);
      }
      else
      {
         ObjectDelete(0, CRT_KEY_LINE);
      }
   }

   CRT_TargetLabelUpdate(r);
}

// Bias CRT high/low — visible on every TF so they stay when you drop to CISD LTF.
void CRT_SetupLinesClear()
{
   ObjectDelete(0, CRT_SETUP_HIGH);
   ObjectDelete(0, CRT_SETUP_LOW);
   ObjectDelete(0, CRT_SETUP_BOX);
}

void CRT_SetupMidnightLineClear()
{
   // Legacy single-line names + indexed history + Turtle Setup Line
   ObjectDelete(0, "CRT_SETUP_LINE");
   ObjectDelete(0, "CRT_SETUP_LINE_L");
   ObjectDelete(0, CRT_TURTLE_SETUP);
   ObjectDelete(0, CRT_TURTLE_SETUP_L);
   ObjectDelete(0, CRT_TURTLE_SETUP_BOX);
   const int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i, -1, -1);
      if(name != "" && StringFind(name, CRT_SETUP_LINE_PFX) == 0)
         ObjectDelete(0, name);
   }
}

// Turtle Setup Line: name only (no price). Today = solid + name; history = dotted.
void CRT_TurtleSetupLineDraw(const string tag,
                             const datetime setupBarT,
                             const double setupPrice,
                             const datetime tEnd,
                             const color clr,
                             const int width,
                             const bool showLabel,
                             const bool isToday,
                             const string labelName = "Turtle Setup")
{
   const string line = (tag == "" || tag == "0") ? CRT_TURTLE_SETUP
                                                 : (CRT_TURTLE_SETUP + "_" + tag);
   const string txt  = line + "_L";
   const string box  = line + "_B";

   // No price box / no price text.
   ObjectDelete(0, box);

   if(setupBarT <= 0 || setupPrice <= 0.0 || tEnd <= 0)
   {
      ObjectDelete(0, line);
      ObjectDelete(0, txt);
      return;
   }

   const int w = MathMax(1, width);
   datetime t1 = tEnd;
   if(t1 < setupBarT)
      t1 = setupBarT;

   CRT_LinesEnsure(line, setupBarT, setupPrice, t1, clr, w);
   ObjectSetInteger(0, line, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, line, OBJPROP_STYLE, isToday ? STYLE_SOLID : STYLE_DOT);
   ObjectSetInteger(0, line, OBJPROP_WIDTH, isToday ? MathMax(2, w) : w);
   ObjectSetInteger(0, line, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, line, OBJPROP_BACK, false);
   ObjectSetInteger(0, line, OBJPROP_ZORDER, 25);
   ObjectSetInteger(0, line, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, line, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, line, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectMove(0, line, 0, setupBarT, setupPrice);
   ObjectMove(0, line, 1, t1, setupPrice);

   // Name on today's line only (history stays unlabeled).
   if(!showLabel || !isToday || labelName == "")
   {
      ObjectDelete(0, txt);
      return;
   }

   if(ObjectFind(0, txt) < 0)
   {
      ObjectCreate(0, txt, OBJ_TEXT, 0, t1, setupPrice);
      ObjectSetInteger(0, txt, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, txt, OBJPROP_HIDDEN, true);
      ObjectSetString(0, txt, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, txt, OBJPROP_FONTSIZE, 9);
   }
   ObjectSetInteger(0, txt, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetString(0, txt, OBJPROP_TEXT, labelName);
   ObjectSetInteger(0, txt, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, txt, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, txt, OBJPROP_ZORDER, 26);
   ObjectMove(0, txt, 0, t1, setupPrice);
}

void CRT_TurtleSetupLineDeleteTag(const string tag)
{
   const string line = (tag == "" || tag == "0") ? CRT_TURTLE_SETUP
                                                 : (CRT_TURTLE_SETUP + "_" + tag);
   ObjectDelete(0, line);
   ObjectDelete(0, line + "_L");
   ObjectDelete(0, line + "_B");
}

// One stub on the TF candle open (barT). Updates in place — no delete/recreate flicker.
void CRT_SetupMidnightLineDrawOne(const string tag,
                                  const ENUM_TIMEFRAMES tf,
                                  const datetime barT,
                                  const double px,
                                  const color clr,
                                  const int width,
                                  const int extendBars,
                                  const bool showLabel,
                                  const string labelText)
{
   if(tf == PERIOD_CURRENT || barT <= 0 || px <= 0.0 || tag == "")
      return;

   const int sec = PeriodSeconds(tf);
   if(sec <= 0)
      return;

   const string line = CRT_SETUP_LINE_PFX + "_" + tag;
   const string txt  = line + "_L";
   const int bars = MathMax(1, extendBars);
   const datetime t0 = barT;
   const datetime t1 = t0 + (datetime)sec * bars;

   CRT_LinesEnsure(line, t0, px, t1, clr, width);
   ObjectSetInteger(0, line, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, line, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, line, OBJPROP_WIDTH, MathMax(2, width));
   ObjectSetInteger(0, line, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, line, OBJPROP_BACK, true);
   ObjectSetInteger(0, line, OBJPROP_ZORDER, 5);

   if(!showLabel || labelText == "")
   {
      ObjectDelete(0, txt);
      return;
   }

   if(ObjectFind(0, txt) < 0)
   {
      ObjectCreate(0, txt, OBJ_TEXT, 0, t1, px);
      ObjectSetInteger(0, txt, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, txt, OBJPROP_HIDDEN, true);
      ObjectSetString(0, txt, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, txt, OBJPROP_FONTSIZE, 9);
   }
   ObjectSetInteger(0, txt, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetString(0, txt, OBJPROP_TEXT, labelText);
   ObjectSetInteger(0, txt, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, txt, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, txt, OBJPROP_ZORDER, 5);
   ObjectMove(0, txt, 0, t1, px);
}

void CRT_SetupMidnightLineDeleteTag(const string tag)
{
   if(tag == "")
      return;
   const string line = CRT_SETUP_LINE_PFX + "_" + tag;
   ObjectDelete(0, line);
   ObjectDelete(0, line + "_L");
}

void CRT_SetupLinesUpdate(const ENUM_TIMEFRAMES biasTf,
                          const datetime anchorTime,
                          const double crtHigh,
                          const double crtLow,
                          const bool enable,
                          const color clrHigh,
                          const color clrLow,
                          const int width,
                          const int extendBars)
{
   if(!enable || anchorTime <= 0 ||
      crtHigh <= 0.0 || crtLow <= 0.0 || crtHigh <= crtLow ||
      biasTf == PERIOD_CURRENT)
   {
      CRT_SetupLinesClear();
      return;
   }

   const int sec = PeriodSeconds(biasTf);
   if(sec <= 0)
   {
      CRT_SetupLinesClear();
      return;
   }

   const int bars = MathMax(1, extendBars);
   const datetime t0 = anchorTime;
   const datetime t1 = t0 + (datetime)sec * bars;
   const datetime tCandleEnd = t0 + (datetime)sec;

   CRT_LinesEnsure(CRT_SETUP_HIGH, t0, crtHigh, t1, clrHigh, width);
   CRT_LinesEnsure(CRT_SETUP_LOW,  t0, crtLow,  t1, clrLow,  width);
   ObjectSetInteger(0, CRT_SETUP_HIGH, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, CRT_SETUP_LOW,  OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, CRT_SETUP_HIGH, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, CRT_SETUP_LOW,  OBJPROP_STYLE, STYLE_SOLID);

   if(ObjectFind(0, CRT_SETUP_BOX) < 0)
   {
      ObjectCreate(0, CRT_SETUP_BOX, OBJ_RECTANGLE, 0, t0, crtHigh, tCandleEnd, crtLow);
      ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_FILL, false);
      ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_BACK, true);
      ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_STYLE, STYLE_DOT);
   }
   ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_COLOR, clrHigh);
   ObjectSetInteger(0, CRT_SETUP_BOX, OBJPROP_WIDTH, 1);
   ObjectMove(0, CRT_SETUP_BOX, 0, t0, crtHigh);
   ObjectMove(0, CRT_SETUP_BOX, 1, tCandleEnd, crtLow);
}

//--- CISD candle pointer: stays on the locked CISD bar until TP or SL resolves.
string CRT_CisdMarkTag(const string symbol, const ENUM_TIMEFRAMES biasTf)
{
   string tag = symbol + "_" + IntegerToString((int)biasTf);
   StringReplace(tag, ".", "_");
   StringReplace(tag, " ", "_");
   return(tag);
}

void CRT_CisdMarkClear(const string symbol, const ENUM_TIMEFRAMES biasTf)
{
   const string tag = CRT_CisdMarkTag(symbol, biasTf);
   ObjectDelete(0, "CRT_CISD_BOX_" + tag);
   ObjectDelete(0, "CRT_CISD_ARR_" + tag);
   ObjectDelete(0, "CRT_CISD_TXT_" + tag);
   ObjectDelete(0, "CRT_CISD_TP_" + tag);   // legacy single-TP
   ObjectDelete(0, "CRT_CISD_TP1_" + tag);
   ObjectDelete(0, "CRT_CISD_TP2_" + tag);
   ObjectDelete(0, "CRT_CISD_SL_" + tag);
   ObjectDelete(0, "CRT_CISD_SLB_" + tag);
   ObjectDelete(0, "CRT_CISD_OTE1_" + tag);
   ObjectDelete(0, "CRT_CISD_OTE1_LBL_" + tag);
   ObjectDelete(0, "CRT_CISD_OTE2_" + tag);
   ObjectDelete(0, "CRT_CISD_OTE2_LBL_" + tag);
}

// Delete every CISD box/arrow/TP/SL residue on the chart (all pairs/TFs).
void CRT_CisdMarkClearAll()
{
   const int total = ObjectsTotal(0, -1, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      const string name = ObjectName(0, i, -1, -1);
      if(name != "" && StringFind(name, "CRT_CISD_") == 0)
         ObjectDelete(0, name);
   }
}

// Bias/trade invalid: wipe CISD marks + CRT range lines/labels for this chart.
// Does NOT touch midnight setup lines (CRT_SETUP_LINE_*) or QTO.
// No ChartRedraw here — callers redraw once; avoids blink from redraw storms.
void CRT_ClearInvalidBiasResidues()
{
   CRT_CisdMarkClearAll();
   CRT_LinesDeleteRange();
   CRT_SetupLinesClear();
   ObjectDelete(0, CRT_TARGET_LABEL);
   CRT_HudLabelDeleteAll();
}

void CRT_CisdMarkBind(const string name)
{
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   // Visible on every chart period — sticks when you drop to the CISD LTF.
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
}

void CRT_CisdMarkUpdate(const string symbol,
                        const ENUM_TIMEFRAMES biasTf,
                        const ENUM_TIMEFRAMES cisdTf,
                        const datetime cisdTime,
                        const ENUM_CRT_BIAS bias,
                        const double cisdHigh,
                        const double cisdLow,
                        const double tp1Price,
                        const double tp2Price,
                        const double slPrice,
                        const double slBPrice,
                        const double ote1Price,
                        const double ote2Price,
                        const bool active)
{
   // Only paint on the chart that matches this pair.
   if(symbol != _Symbol || !active || cisdTime <= 0 ||
      (bias != CRT_BULLISH && bias != CRT_BEARISH))
   {
      CRT_CisdMarkClear(symbol, biasTf);
      return;
   }

   int sec = PeriodSeconds(cisdTf);
   if(sec <= 0 || cisdTf == PERIOD_CURRENT)
      sec = PeriodSeconds(PERIOD_M5);
   if(sec <= 0)
      sec = 300;

   // Pull LTF history so bar snap works after TF switches / thin cache.
   datetime tmp[];
   CopyTime(symbol, cisdTf, 0, 50, tmp);

   int sh = iBarShift(symbol, cisdTf, cisdTime, true);
   if(sh < 0)
      sh = iBarShift(symbol, cisdTf, cisdTime, false);

   datetime t0 = cisdTime;
   datetime t1 = cisdTime + (datetime)sec;
   double hi = cisdHigh;
   double lo = cisdLow;

   if(sh >= 0)
   {
      const datetime bt = iTime(symbol, cisdTf, sh);
      if(bt > 0)
         t0 = bt;
      if(sh > 0)
      {
         const datetime nxt = iTime(symbol, cisdTf, sh - 1);
         if(nxt > t0)
            t1 = nxt;
         else
            t1 = t0 + (datetime)sec;
      }
      else
         t1 = t0 + (datetime)sec;

      const double barH = iHigh(symbol, cisdTf, sh);
      const double barL = iLow(symbol, cisdTf, sh);
      if(barH > 0.0 && barL > 0.0 && barH >= barL)
      {
         hi = barH;
         lo = barL;
      }
   }

   // Never silent-fail: locked CISD H/L is enough to draw the arrow.
   if(hi <= 0.0 || lo <= 0.0)
   {
      hi = cisdHigh;
      lo = cisdLow;
   }
   if(hi <= 0.0 || lo <= 0.0 || hi < lo)
      return;

   const string tag = CRT_CisdMarkTag(symbol, biasTf);
   const string box = "CRT_CISD_BOX_" + tag;
   const string arr = "CRT_CISD_ARR_" + tag;
   const string txt = "CRT_CISD_TXT_" + tag;
   const string tp1N = "CRT_CISD_TP1_" + tag;
   const string tp2N = "CRT_CISD_TP2_" + tag;
   const string slN = "CRT_CISD_SL_" + tag;
   const string slBN = "CRT_CISD_SLB_" + tag;
   const string ote1N = "CRT_CISD_OTE1_" + tag;
   const string ote1Lbl = "CRT_CISD_OTE1_LBL_" + tag;
   const string ote2N = "CRT_CISD_OTE2_" + tag;
   const string ote2Lbl = "CRT_CISD_OTE2_LBL_" + tag;
   ObjectDelete(0, "CRT_CISD_TP_" + tag); // drop legacy single-TP ray

   const datetime tMid = t0 + (datetime)((t1 - t0) / 2);
   const datetime tRay = TimeCurrent() + (datetime)sec * 8;
   const bool buy = (bias == CRT_BULLISH);
   const color markCol = buy ? clrDodgerBlue : clrRed; // sell = red arrow
   const color tp1Col = clrLime;
   const color tp2Col = clrAqua;
   const color slCol = clrRed;

   if(ObjectFind(0, box) < 0)
   {
      ObjectCreate(0, box, OBJ_RECTANGLE, 0, t0, hi, t1, lo);
      ObjectSetInteger(0, box, OBJPROP_BACK, true);
   }
   CRT_CisdMarkBind(box);
   ObjectSetInteger(0, box, OBJPROP_BACK, true);
   ObjectSetInteger(0, box, OBJPROP_FILL, false);
   ObjectSetInteger(0, box, OBJPROP_COLOR, markCol);
   ObjectSetInteger(0, box, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, box, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, box, OBJPROP_ZORDER, 10);
   ObjectMove(0, box, 0, t0, hi);
   ObjectMove(0, box, 1, t1, lo);

   const double tip = buy ? lo : hi;
   const int arrowCode = buy ? 233 : 234; // Wingdings up / down
   if(ObjectFind(0, arr) < 0)
      ObjectCreate(0, arr, OBJ_ARROW, 0, tMid, tip);
   CRT_CisdMarkBind(arr);
   ObjectSetInteger(0, arr, OBJPROP_ARROWCODE, arrowCode);
   ObjectSetInteger(0, arr, OBJPROP_COLOR, markCol);
   ObjectSetInteger(0, arr, OBJPROP_WIDTH, 5);
   ObjectSetInteger(0, arr, OBJPROP_BACK, false);
   ObjectSetInteger(0, arr, OBJPROP_ZORDER, 20);
   ObjectSetInteger(0, arr, OBJPROP_ANCHOR, buy ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetInteger(0, arr, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectMove(0, arr, 0, tMid, tip);

   if(ObjectFind(0, txt) < 0)
   {
      ObjectCreate(0, txt, OBJ_TEXT, 0, tMid, tip);
      ObjectSetString(0, txt, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, txt, OBJPROP_FONTSIZE, 9);
   }
   CRT_CisdMarkBind(txt);
   ObjectSetInteger(0, txt, OBJPROP_COLOR, markCol);
   ObjectSetInteger(0, txt, OBJPROP_BACK, false);
   ObjectSetInteger(0, txt, OBJPROP_ZORDER, 21);
   ObjectSetInteger(0, txt, OBJPROP_ANCHOR, buy ? ANCHOR_UPPER : ANCHOR_LOWER);
   ObjectSetString(0, txt, OBJPROP_TEXT, "CISD");
   ObjectSetInteger(0, txt, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectMove(0, txt, 0, tMid, tip);

   // TP1 = CRT mid (50%). TP2 = full CRT extreme. Both always drawn when set.
   if(tp1Price > 0.0)
   {
      CRT_LinesEnsure(tp1N, t0, tp1Price, tRay, tp1Col, 1);
      ObjectSetInteger(0, tp1N, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      ObjectSetInteger(0, tp1N, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, tp1N, OBJPROP_WIDTH, 1);
   }
   else
      ObjectDelete(0, tp1N);

   if(tp2Price > 0.0)
   {
      CRT_LinesEnsure(tp2N, t0, tp2Price, tRay, tp2Col, 2);
      ObjectSetInteger(0, tp2N, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      ObjectSetInteger(0, tp2N, OBJPROP_STYLE, STYLE_DASH);
      ObjectSetInteger(0, tp2N, OBJPROP_WIDTH, 2);
   }
   else
      ObjectDelete(0, tp2N);

   if(slPrice > 0.0)
   {
      CRT_LinesEnsure(slN, t0, slPrice, tRay, slCol, 1);
      ObjectSetInteger(0, slN, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      ObjectSetInteger(0, slN, OBJPROP_STYLE, STYLE_DOT);
   }
   else
      ObjectDelete(0, slN);

   // Model 1B sweeper SL (orange dotted).
   if(slBPrice > 0.0)
   {
      CRT_LinesEnsure(slBN, t0, slBPrice, tRay, clrOrange, 1);
      ObjectSetInteger(0, slBN, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      ObjectSetInteger(0, slBN, OBJPROP_STYLE, STYLE_DOT);
   }
   else
      ObjectDelete(0, slBN);

   if(ote1Price > 0.0)
   {
      CRT_LinesEnsure(ote1N, t0, ote1Price, tRay, clrGold, 2);
      CRT_CisdMarkBind(ote1N);
      ObjectSetInteger(0, ote1N, OBJPROP_STYLE, STYLE_DASHDOT);
      if(ObjectFind(0, ote1Lbl) < 0)
      {
         ObjectCreate(0, ote1Lbl, OBJ_TEXT, 0, tRay, ote1Price);
         ObjectSetString(0, ote1Lbl, OBJPROP_FONT, "Arial Bold");
         ObjectSetInteger(0, ote1Lbl, OBJPROP_FONTSIZE, 8);
      }
      CRT_CisdMarkBind(ote1Lbl);
      ObjectSetInteger(0, ote1Lbl, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
      ObjectSetInteger(0, ote1Lbl, OBJPROP_COLOR, clrGold);
      ObjectSetString(0, ote1Lbl, OBJPROP_TEXT,
                      "OTE1 " + DoubleToString(ote1Price,
                          (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS)));
      ObjectMove(0, ote1Lbl, 0, tRay, ote1Price);
   }
   else
   {
      ObjectDelete(0, ote1N);
      ObjectDelete(0, ote1Lbl);
   }

   if(ote2Price > 0.0)
   {
      CRT_LinesEnsure(ote2N, t0, ote2Price, tRay, clrMagenta, 2);
      CRT_CisdMarkBind(ote2N);
      ObjectSetInteger(0, ote2N, OBJPROP_STYLE, STYLE_DASHDOT);
      if(ObjectFind(0, ote2Lbl) < 0)
      {
         ObjectCreate(0, ote2Lbl, OBJ_TEXT, 0, tRay, ote2Price);
         ObjectSetString(0, ote2Lbl, OBJPROP_FONT, "Arial Bold");
         ObjectSetInteger(0, ote2Lbl, OBJPROP_FONTSIZE, 8);
      }
      CRT_CisdMarkBind(ote2Lbl);
      ObjectSetInteger(0, ote2Lbl, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
      ObjectSetInteger(0, ote2Lbl, OBJPROP_COLOR, clrMagenta);
      ObjectSetString(0, ote2Lbl, OBJPROP_TEXT,
                      "OTE2 " + DoubleToString(ote2Price,
                          (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS)));
      ObjectMove(0, ote2Lbl, 0, tRay, ote2Price);
   }
   else
   {
      ObjectDelete(0, ote2N);
      ObjectDelete(0, ote2Lbl);
   }

   ChartRedraw(0);
}

#endif
