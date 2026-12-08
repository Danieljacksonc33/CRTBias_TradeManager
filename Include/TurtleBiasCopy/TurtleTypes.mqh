//+------------------------------------------------------------------+
//| TurtleTypes.mqh — shared enums / structs for Turtle EA           |
//+------------------------------------------------------------------+
#ifndef TURTLE_TYPES_MQH
#define TURTLE_TYPES_MQH

enum ENUM_TURTLE_BIAS
{
   TURTLE_BIAS_NONE = 0,
   TURTLE_BIAS_BUY  = 1,
   TURTLE_BIAS_SELL = -1
};

// Mirrors CBias BiasType for chart HUD (Turtle only).
enum ENUM_TURTLE_BIAS_KIND
{
   TURTLE_KIND_NONE = 0,
   TURTLE_KIND_RET_BULL,
   TURTLE_KIND_RET_BEAR,
   TURTLE_KIND_BO_BULL,
   TURTLE_KIND_BO_BEAR
};

// Bias TF choices only — Weekly default.
enum ENUM_TURTLE_BIAS_TF
{
   TURTLE_BIAS_TF_WEEKLY  = PERIOD_W1,
   TURTLE_BIAS_TF_MONTHLY = PERIOD_MN1,
   TURTLE_BIAS_TF_DAILY   = PERIOD_D1
};

inline ENUM_TIMEFRAMES TurtleBiasTfNormalize(const ENUM_TIMEFRAMES tf)
{
   if(tf == PERIOD_W1 || tf == PERIOD_MN1 || tf == PERIOD_D1)
      return(tf);
   return(PERIOD_W1);
}

enum ENUM_TURTLE_STATE
{
   TURTLE_STATE_IDLE = 0,
   TURTLE_STATE_BIAS,
   TURTLE_STATE_ENTRY,
   TURTLE_STATE_IN_TRADE,
   TURTLE_STATE_DONE
};

// CRT Trade Manager TP model (strict):
// TP1 = CRT mid (50%). At TP1 → bank 50% volume + SL→entry.
// TP2 = full CRT extreme. Order TP = TP2. Runner after TP1.
// SL dist = (CRT range / 2) / 3 = range/6 from entry.

struct STurtleContext
{
   string            symbol;
   ENUM_TIMEFRAMES   biasTf;
   ENUM_TURTLE_BIAS      bias;
   ENUM_TURTLE_BIAS_KIND biasKind;  // main: BO / RET / NONE
   ENUM_TURTLE_BIAS_KIND retKind;   // ret overlay (50%); may differ from main
   ENUM_TURTLE_STATE     state;
   datetime          biasTime;
   double            crtHigh;
   double            crtLow;
   double            entry;       // plan / retest entry
   double            fillPrice;   // live fill (BE after TP1)
   double            sl;          // initial risk stop
   double            tp1;         // CRT mid
   double            tp2;         // full CRT (buy high / sell low)
   string            keyLvl;
   string            comment;
   bool              cisdReady;
   bool              taken;
   bool              tp1Done;
   datetime          tp1Time;     // BE SL arms from here
   datetime          retestTime;  // TP/SL arm clock
   ulong             ticket;
};

void TurtleContextClear(STurtleContext &ctx)
{
   ctx.symbol = "";
   ctx.biasTf = PERIOD_W1;
   ctx.bias = TURTLE_BIAS_NONE;
   ctx.biasKind = TURTLE_KIND_NONE;
   ctx.retKind = TURTLE_KIND_NONE;
   ctx.state = TURTLE_STATE_IDLE;
   ctx.biasTime = 0;
   ctx.crtHigh = 0.0;
   ctx.crtLow = 0.0;
   ctx.entry = 0.0;
   ctx.fillPrice = 0.0;
   ctx.sl = 0.0;
   ctx.tp1 = 0.0;
   ctx.tp2 = 0.0;
   ctx.keyLvl = "";
   ctx.comment = "";
   ctx.cisdReady = false;
   ctx.taken = false;
   ctx.tp1Done = false;
   ctx.tp1Time = 0;
   ctx.retestTime = 0;
   ctx.ticket = 0;
}

#endif
