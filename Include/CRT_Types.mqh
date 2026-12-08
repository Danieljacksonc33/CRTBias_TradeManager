//+------------------------------------------------------------------+
//| CRT_Types.mqh                                                    |
//+------------------------------------------------------------------+
// SOURCE:
// CRT rules derived from supplied transcript.
//
// SOURCE-DEFINED:
// Range candle, key level concept, sweep, key-level interaction,
// rejection, body-close requirement, delayed sweep possibility,
// intervening close invalidation, equal-close validity.
//
// IMPLEMENTATION-DEFINED:
// Key-level detector mathematics, key-level priority, zero tolerance
// default, optional MaxCRTAgeCandles, same-candle confirmation
// requirement (Version 1).
//
// IMPORTANT:
// Implementation-defined rules must not be represented as direct
// quotes or direct claims from the transcript.
//+------------------------------------------------------------------+
#ifndef CRT_TYPES_MQH
#define CRT_TYPES_MQH

enum ENUM_CRT_BIAS
{
   CRT_NONE    = 0,
   CRT_BULLISH = 1,
   CRT_BEARISH = -1
};

enum ENUM_CRT_STATUS
{
   STATUS_NONE        = 0,
   STATUS_WAITING     = 1,
   STATUS_CONFIRMED   = 2,
   STATUS_INVALIDATED = 3,
   STATUS_AMBIGUOUS   = 4,
   STATUS_CONFLICT    = 5
};

// CRT bias only on H3 and higher (no H2 / H1 / lower).
bool CRT_BiasTfAllowed(const ENUM_TIMEFRAMES tf)
{
   if(tf == PERIOD_CURRENT)
      return(false);
   const int sec = PeriodSeconds(tf);
   return(sec >= 3 * 3600); // H3 = 10800s
}

enum ENUM_CRT_STATE
{
   STATE_NONE                     = 0,
   STATE_RANGE_FOUND              = 1,
   STATE_WAITING_FOR_SWEEP        = 2,
   STATE_SWEEP_AND_KEY_LEVEL_FOUND= 3,
   STATE_CONFIRMED_BULLISH        = 4,
   STATE_CONFIRMED_BEARISH        = 5,
   STATE_INVALIDATED              = 6,
   STATE_AMBIGUOUS                = 7,
   STATE_CONFLICT                 = 8
};

enum ENUM_CRT_KEY_TYPE
{
   KEY_NONE          = 0,
   KEY_FVG           = 1,
   KEY_ORDER_BLOCK   = 2,
   KEY_BREAKER       = 3,
   KEY_SUPPORT_RESISTANCE = 4,
   KEY_OPEN_CLOSE    = 5,
   KEY_ALL_TIME_HIGH = 6
};

enum ENUM_CRT_KEY_SIDE
{
   KEY_SIDE_BULLISH = 1,
   KEY_SIDE_BEARISH = -1
};

enum ENUM_CRT_SWEEP
{
   SWEEP_NONE = 0,
   SWEEP_HIGH = 1,
   SWEEP_LOW  = 2
};

struct SCRTKeyLevel
{
   bool              valid;
   ENUM_CRT_KEY_TYPE type;
   ENUM_CRT_KEY_SIDE side;
   double            keyLevelHigh;
   double            keyLevelLow;
   double            keyLevelMid;
   datetime          keyLevelTime;
   bool              isZone;
};

struct SCRTRangeCandle
{
   datetime time;
   double   rangeOpen;
   double   rangeHigh;
   double   rangeLow;
   double   rangeClose;
   double   rangeBodyHigh;
   double   rangeBodyLow;
   int      shift;
};

struct SCRTResult
{
   ENUM_CRT_BIAS   bias;
   ENUM_CRT_STATUS status;
   ENUM_CRT_STATE  state;

   ENUM_TIMEFRAMES timeframe;
   datetime        rangeTime;
   double          crtHigh;
   double          crtLow;
   double          rangeOpen;
   double          rangeClose;
   double          rangeBodyHigh;
   double          rangeBodyLow;

   ENUM_CRT_KEY_TYPE keyType;
   double            keyLevelHigh;
   double            keyLevelLow;
   datetime          keyLevelTime;
   string            keyName;

   ENUM_CRT_SWEEP sweep;
   bool           keyLevelTap;
   double         confirmationClose;
   datetime       confirmationTime;
   datetime       sweepTime;
   double         confirmationOpen;  // sweep candle open
   double         confirmationHigh;  // kept for wick refs if needed
   double         confirmationLow;

   // Opposite-CRT "target" (live = opposite extreme; after kill = tap candle)
   bool           hasTarget;
   datetime       targetTime;
   double         targetPrice;
   bool           targetAbove; // true = label above high (bullish CRT kill / bull target)

   string         reason;
};

string CRT_BiasToString(const ENUM_CRT_BIAS bias)
{
   if(bias == CRT_BULLISH) return("BULLISH");
   if(bias == CRT_BEARISH) return("BEARISH");
   return("NONE");
}

string CRT_StatusToString(const ENUM_CRT_STATUS status)
{
   switch(status)
   {
      case STATUS_WAITING:     return("WAITING");
      case STATUS_CONFIRMED:   return("CONFIRMED");
      case STATUS_INVALIDATED: return("INVALIDATED");
      case STATUS_AMBIGUOUS:   return("AMBIGUOUS");
      case STATUS_CONFLICT:    return("CONFLICT");
      default:                 return("NO VALID CRT");
   }
}

string CRT_StateToString(const ENUM_CRT_STATE state)
{
   switch(state)
   {
      case STATE_RANGE_FOUND:               return("RANGE_FOUND");
      case STATE_WAITING_FOR_SWEEP:         return("WAITING_FOR_SWEEP");
      case STATE_SWEEP_AND_KEY_LEVEL_FOUND: return("SWEEP_AND_KEY_LEVEL_FOUND");
      case STATE_CONFIRMED_BULLISH:         return("CONFIRMED_BULLISH");
      case STATE_CONFIRMED_BEARISH:         return("CONFIRMED_BEARISH");
      case STATE_INVALIDATED:               return("INVALIDATED");
      case STATE_AMBIGUOUS:                 return("AMBIGUOUS");
      case STATE_CONFLICT:                  return("CONFLICT");
      default:                              return("NONE");
   }
}

string CRT_KeyTypeToString(const ENUM_CRT_KEY_TYPE t)
{
   switch(t)
   {
      case KEY_FVG:                return("FVG");
      case KEY_ORDER_BLOCK:        return("OB");
      case KEY_BREAKER:            return("BRK");
      case KEY_SUPPORT_RESISTANCE: return("S/R");
      case KEY_OPEN_CLOSE:         return("O/C");
      case KEY_ALL_TIME_HIGH:      return("ATH");
      default:                     return("NONE");
   }
}

string CRT_SweepToString(const ENUM_CRT_SWEEP s)
{
   if(s == SWEEP_HIGH) return("HIGH");
   if(s == SWEEP_LOW)  return("LOW");
   return("NONE");
}

// Implementation priority rank (lower = higher priority). §10
// Implementation priority rank (lower = higher priority).
// O/C preferred over S/R so body levels beat floating wick pivots.
int CRT_KeyTypePriorityRank(const ENUM_CRT_KEY_TYPE t)
{
   switch(t)
   {
      case KEY_FVG:                return(1);
      case KEY_ORDER_BLOCK:        return(2);
      case KEY_BREAKER:            return(3);
      case KEY_OPEN_CLOSE:         return(4);
      case KEY_SUPPORT_RESISTANCE: return(5);
      case KEY_ALL_TIME_HIGH:      return(6);
      default:                     return(100);
   }
}

void CRT_KeyLevelClear(SCRTKeyLevel &kl)
{
   kl.valid = false;
   kl.type = KEY_NONE;
   kl.side = KEY_SIDE_BULLISH;
   kl.keyLevelHigh = 0.0;
   kl.keyLevelLow = 0.0;
   kl.keyLevelMid = 0.0;
   kl.keyLevelTime = 0;
   kl.isZone = false;
}

void CRT_ResultClear(SCRTResult &r)
{
   r.bias = CRT_NONE;
   r.status = STATUS_NONE;
   r.state = STATE_NONE;
   r.timeframe = PERIOD_CURRENT;
   r.rangeTime = 0;
   r.crtHigh = 0.0;
   r.crtLow = 0.0;
   r.rangeOpen = 0.0;
   r.rangeClose = 0.0;
   r.rangeBodyHigh = 0.0;
   r.rangeBodyLow = 0.0;
   r.keyType = KEY_NONE;
   r.keyLevelHigh = 0.0;
   r.keyLevelLow = 0.0;
   r.keyLevelTime = 0;
   r.keyName = "";
   r.sweep = SWEEP_NONE;
   r.keyLevelTap = false;
   r.confirmationClose = 0.0;
   r.confirmationTime = 0;
   r.sweepTime = 0;
   r.confirmationOpen = 0.0;
   r.confirmationHigh = 0.0;
   r.confirmationLow = 0.0;
   r.hasTarget = false;
   r.targetTime = 0;
   r.targetPrice = 0.0;
   r.targetAbove = true;
   r.reason = "";
}

// Bias must NOT clear on mid/target/edge/sweep touch.
// Only Full TP or SL (trade outcome) marks a confirmation spent.
struct SCRTSpentBias
{
   string          symbol;
   ENUM_TIMEFRAMES tf;
   datetime        confirmTime;
};

SCRTSpentBias g_crtSpentBias[];

bool CRT_BiasIsSpent(const string symbol, const ENUM_TIMEFRAMES tf, const datetime confirmTime)
{
   if(symbol == "" || confirmTime <= 0)
      return(false);
   const int n = ArraySize(g_crtSpentBias);
   for(int i = 0; i < n; i++)
   {
      if(g_crtSpentBias[i].confirmTime == confirmTime &&
         g_crtSpentBias[i].tf == tf &&
         g_crtSpentBias[i].symbol == symbol)
         return(true);
   }
   return(false);
}

// Call on Full TP or SL Hit only (not TP1 — runner keeps the same bias).
void CRT_BiasMarkSpent(const string symbol, const ENUM_TIMEFRAMES tf, const datetime confirmTime)
{
   if(symbol == "" || confirmTime <= 0)
      return;
   if(CRT_BiasIsSpent(symbol, tf, confirmTime))
      return;
   const int n = ArraySize(g_crtSpentBias);
   ArrayResize(g_crtSpentBias, n + 1);
   g_crtSpentBias[n].symbol = symbol;
   g_crtSpentBias[n].tf = tf;
   g_crtSpentBias[n].confirmTime = confirmTime;
}

#endif
