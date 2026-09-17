//+------------------------------------------------------------------+
//| CF_Ball.mqh — heartbeat ball while position OR pending is open   |
//+------------------------------------------------------------------+
#ifndef CF_BALL_MQH
#define CF_BALL_MQH

#define CF_BALL_OBJ "CRT_TM_BALL"
#define CF_BALL_TAG "CRT_TM_BALL_TAG"

void CF_BallDelete()
{
   ObjectDelete(0, CF_BALL_OBJ);
   ObjectDelete(0, CF_BALL_TAG);
}

color CF_BallColor(const int idx)
{
   color palette[8] =
   {
      clrGold, clrLime, clrDeepSkyBlue, clrMagenta,
      clrOrange, clrSpringGreen, clrHotPink, clrAqua
   };
   return(palette[idx % 8]);
}

bool CF_BallEnsure()
{
   if(ObjectFind(0, CF_BALL_OBJ) < 0)
   {
      if(!ObjectCreate(0, CF_BALL_OBJ, OBJ_LABEL, 0, 0, 0))
         return(false);
      ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_CORNER, CORNER_LEFT_LOWER);
      ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_ANCHOR, ANCHOR_CENTER);
      ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_HIDDEN, true);
      ObjectSetString(0, CF_BALL_OBJ, OBJPROP_FONT, "Wingdings");
      ObjectSetString(0, CF_BALL_OBJ, OBJPROP_TEXT, "l"); // filled circle
   }

   if(ObjectFind(0, CF_BALL_TAG) < 0)
   {
      if(!ObjectCreate(0, CF_BALL_TAG, OBJ_LABEL, 0, 0, 0))
         return(false);
      ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_CORNER, CORNER_LEFT_LOWER);
      ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_HIDDEN, true);
      ObjectSetString(0, CF_BALL_TAG, OBJPROP_FONT, "Tahoma");
      ObjectSetString(0, CF_BALL_TAG, OBJPROP_TEXT, "CRTBias+TM");
   }
   return(true);
}

void CF_BallDraw()
{
   // Active while enabled AND (open position OR pending order) exists
   if(!InpBallEnable || !InpMTAEnable || CF_CountMatchingActive() <= 0)
   {
      CF_BallDelete();
      return;
   }
   if(!CF_BallEnsure())
      return;

   ulong t = GetTickCount();
   int colorIdx = (int)((t / 180) % 8);
   int bounceY  = (int)(MathAbs(MathSin(t / 220.0)) * InpBallBouncePx);
   int driftX   = (int)(MathSin(t / 900.0) * InpBallDriftPx);

   color clr = CF_BallColor(colorIdx);
   int x = InpBallCornerX + driftX;
   int y = InpBallCornerY + bounceY;

   ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_FONTSIZE, InpBallSize);
   ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, CF_BALL_OBJ, OBJPROP_ZORDER, 10);

   ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_XDISTANCE, x + InpBallSize / 2 + 6);
   ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, CF_BALL_TAG, OBJPROP_ZORDER, 10);

   ChartRedraw(0);
}

bool CF_BallInit()
{
   CF_BallDelete();
   if(!InpBallEnable)
      return(true);

   EventSetMillisecondTimer(InpBallTimerMs);
   CF_BallDraw();
   Print("CRTBias+Trademanager: ball armed (blinks on open position OR pending order)");
   return(true);
}

void CF_BallDeinit()
{
   EventKillTimer();
   CF_BallDelete();
}

void CF_BallOnTimer()
{
   CF_BallDraw();
}

#endif
