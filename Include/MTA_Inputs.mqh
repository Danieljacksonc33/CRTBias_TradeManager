//+------------------------------------------------------------------+
//| MTA_Inputs.mqh — CRTBias+Trademanager inputs                     |
//+------------------------------------------------------------------+
#ifndef MTA_INPUTS_MQH
#define MTA_INPUTS_MQH

input group "=== CRTBias+Trademanager (RR steps) ==="
input double InpHalfSlTriggerR  = 1.0;   // At 1R → move SL halfway to entry
input double InpBeTriggerR      = 1.5;   // At 1.5R → break even
input double InpLock05TriggerR  = 2.0;   // At 2R → lock +0.5R (profit in the bag)
input double InpLock05SlR       = 0.5;   // SL at +0.5R (e.g. risk $100 → lock ~$50)
input double InpTrailTriggerR   = 3.0;   // At 3R → check momentum / trail

input group "=== CRTBias+Trademanager (Momentum) ==="
input int    InpMomLookback    = 12;
input double InpMaxRetracePct  = 0.20;  // Max pullback from extreme
input int    InpMomMinCloses   = 2;
input double InpMomMinBodyFrac = 0.45;

input group "=== CRTBias+Trademanager (Swing trail) ==="
input ENUM_TIMEFRAMES InpTrailTF = PERIOD_M2;
input int    InpSwingBars      = 2;
input int    InpSwingBufferPts = 20;
input int    InpSwingLookback  = 80;

input group "=== CRTBias+Trademanager (Filters) ==="
input bool   InpMTAEnable         = true;  // Enable trade manager
input bool   InpOnlyChartSymbol   = false; // false = manage any pair
input bool   InpUseMagicFilter    = false;
input ulong  InpMagic             = 0;
input bool   InpShowComment       = false; // false keeps CRT Comment dashboard
input int    InpSlippagePoints    = 20;

input group "=== CRTBias+Trademanager (Alerts) ==="
input bool InpAlertPopup = true;
input bool InpAlertPush  = true;
input bool InpAlertEmail = false;

input group "=== CRTBias+Trademanager (Active ball) ==="
input bool InpBallEnable   = true;
input int  InpBallCornerX  = 28;
input int  InpBallCornerY  = 36;
input int  InpBallSize     = 22;
input int  InpBallBouncePx = 18;
input int  InpBallDriftPx  = 10;
input int  InpBallTimerMs  = 50;

#endif
