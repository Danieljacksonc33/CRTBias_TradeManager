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

void CRT_LinesDelete()
{
   CRT_LinesDeleteRange();
   ObjectDelete(0, CRT_TARGET_LABEL);
   CRT_HudLabelDeleteAll();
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

#endif
