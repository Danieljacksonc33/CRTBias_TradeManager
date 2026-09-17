//+------------------------------------------------------------------+
//| CRT_BarCountdown.mqh — bar-close countdown (EA-embedded)         |
//| Display only. Does not touch CRT / TM / alert logic.             |
//+------------------------------------------------------------------+
#ifndef CRT_BAR_COUNTDOWN_MQH
#define CRT_BAR_COUNTDOWN_MQH

input group "=== Bar countdown ==="
input bool  InpBarCountdown     = true;           // Show countdown to bar close
input int   InpBarCountdownX    = 10;             // X offset (px from corner)
input int   InpBarCountdownY    = 48;             // Y offset (px — higher = lower)
input int   InpBarCountdownFont = 12;             // Font size
input color InpBarCountdownClr  = clrDodgerBlue;  // Color

#define CRT_BAR_CD_LABEL "CRT_BAR_CD_LABEL"

string CRT_BarCdFormat(const int sec)
{
   int s = sec;
   if(s < 0)
      s = 0;

   const int days = s / 86400;
   s %= 86400;
   const int hours = s / 3600;
   s %= 3600;
   const int mins = s / 60;
   s %= 60;

   if(days > 0)
      return(StringFormat("%dd %02d:%02d:%02d", days, hours, mins, s));
   if(hours > 0)
      return(StringFormat("%02d:%02d:%02d", hours, mins, s));
   return(StringFormat("%02d:%02d", mins, s));
}

void CRT_BarCountdownDelete()
{
   ObjectDelete(0, CRT_BAR_CD_LABEL);
}

void CRT_BarCountdownUpdate()
{
   if(!InpBarCountdown)
   {
      CRT_BarCountdownDelete();
      return;
   }

   const ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   const int periodSec = (int)PeriodSeconds(tf);
   if(periodSec <= 0)
      return;

   const datetime barOpen = iTime(_Symbol, tf, 0);
   if(barOpen <= 0)
      return;

   const datetime barClose = barOpen + (datetime)periodSec;
   const int remain = (int)(barClose - TimeCurrent());
   const string text = CRT_BarCdFormat(remain);

   if(ObjectFind(0, CRT_BAR_CD_LABEL) < 0)
   {
      ObjectCreate(0, CRT_BAR_CD_LABEL, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_HIDDEN, true);
      ObjectSetString(0, CRT_BAR_CD_LABEL, OBJPROP_FONT, "Arial");
   }

   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_XDISTANCE, InpBarCountdownX);
   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_YDISTANCE, InpBarCountdownY);
   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_FONTSIZE, InpBarCountdownFont);
   ObjectSetInteger(0, CRT_BAR_CD_LABEL, OBJPROP_COLOR, InpBarCountdownClr);
   ObjectSetString(0, CRT_BAR_CD_LABEL, OBJPROP_TEXT, text);
}

// Call from EA OnTimer — updates at most once per second.
void CRT_BarCountdownOnTimer()
{
   static datetime s_lastSec = 0;
   const datetime now = TimeCurrent();
   if(now == s_lastSec)
      return;
   s_lastSec = now;
   CRT_BarCountdownUpdate();
}

#endif
