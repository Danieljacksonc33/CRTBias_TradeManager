//+------------------------------------------------------------------+
//| TradeManager.mq5 — standalone RR trade manager (no auto-entry)   |
//| Same logic as CRTBias+Trademanager MTA: 1R / 1.5R / 2R / 3R.     |
//+------------------------------------------------------------------+
#property copyright "TradeManager"
#property link      ""
#property version   "1.04"
#property description "Standalone trade manager — manages open positions only (no entries)"

#include "TradeManager/Include/MTA_Inputs.mqh"
#include "TradeManager/Include/MTA_Core.mqh"
#include "TradeManager/Include/CF_Ball.mqh"

int OnInit()
{
   Print("TradeManager v1.04 | RR locks + SwingTrail from TP | TM=", (InpMTAEnable ? "ON" : "OFF"));
   CF_MTAInit();
   CF_BallInit();
   if(!InpBallEnable)
      EventSetTimer(1);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   CF_BallDeinit();
   CF_MTADeinit();
   Comment("");
}

void OnTimer()
{
   CF_BallOnTimer();
}

void OnTick()
{
   CF_ManagePositions();
}
