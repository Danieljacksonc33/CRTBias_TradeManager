//+------------------------------------------------------------------+
//| MTA_Inputs.mqh — TradeManager inputs (standalone)                |
//+------------------------------------------------------------------+
#ifndef MTA_INPUTS_MQH
#define MTA_INPUTS_MQH

input group "=== TradeManager (RR steps) ==="
input double InpHalfSlTriggerR  = 1.0;   // At 1R → move SL halfway to entry
input double InpBeTriggerR      = 1.5;   // At 1.5R → break even
input double InpLock05TriggerR  = 2.0;   // At 2R → lock +0.5R (risk $100 → keep $50)
input double InpLock05SlR       = 0.5;   // Locked profit at 2R, in R
input double InpLock80TriggerR  = 2.5;   // At 2.5R, no TP → lock +0.80R
input double InpLock80SlR       = 0.80;  // Locked profit at 2.5R (risk $100 → keep $80)
input double InpLock100TriggerR = 3.0;   // At 3R, no TP → lock +1R
input double InpLock100SlR      = 1.0;   // Locked profit at 3R (risk $100 → keep $100)
input double InpTrailTriggerR   = 1.0;   // Legacy (SwingTrail now arms at TP touch)

input group "=== TradeManager (Momentum) ==="
input int    InpMomLookback    = 12;
input double InpMaxRetracePct  = 0.20;  // Max pullback from extreme
input int    InpMomMinCloses   = 2;
input double InpMomMinBodyFrac = 0.45;

input group "=== TradeManager (Swing trail) ==="
input ENUM_TIMEFRAMES InpTrailTF = PERIOD_M2;
input int    InpSwingBars      = 2;
input int    InpSwingBufferPts = 20;
input int    InpSwingLookback  = 80;

input group "=== TradeManager (Filters) ==="
input bool   InpMTAEnable         = true;  // Enable trade manager
input bool   InpOnlyChartSymbol   = true;  // chart symbol only (always on)
input bool   InpUseMagicFilter    = false;
input ulong  InpMagic             = 0;
input bool   InpShowComment       = true;  // status Comment on chart
input int    InpSlippagePoints    = 20;

input group "=== TradeManager (Alerts) ==="
input bool InpAlertPopup = true;
input bool InpAlertPush  = true;
input bool InpAlertEmail = false;

input group "=== TradeManager (Active ball) ==="
input bool InpBallEnable   = true;
input int  InpBallCornerX  = 28;
input int  InpBallCornerY  = 36;
input int  InpBallSize     = 22;
input int  InpBallBouncePx = 18;
input int  InpBallDriftPx  = 10;
input int  InpBallTimerMs  = 50;

#endif
