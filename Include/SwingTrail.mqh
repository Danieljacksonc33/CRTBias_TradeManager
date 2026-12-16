//+------------------------------------------------------------------+
//| SwingTrail.mqh — M2 BOS trail (Pine SwingWick pivots)            |
//|                                                                  |
//| Pivots: ta.pivothigh/low(len,len) wick tips on M2.               |
//|                                                                  |
//| STRICT trail (one rule for Musumari, Protected W/M, TradeManager)|
//|   Bullish: red = BOS. M2 candle BODY-CLOSES above red            |
//|            → green (prior swing low) = SL. Draw red+green.       |
//|   Bearish: green = BOS. M2 candle BODY-CLOSES below green        |
//|            → red (prior swing high) = SL. Draw green+red.        |
//|   Next BOS → old lines deleted, new pair drawn.                  |
//|   Never loosen. Level consumed once. Swings since position open. |
//|   Body-close only — wick through the level does NOT count.       |
//+------------------------------------------------------------------+
#ifndef SWING_TRAIL_MQH
#define SWING_TRAIL_MQH

#define SWING_TRAIL_MAX 256
#define ST_OBJ_BOS "ST_BOS_"
#define ST_OBJ_SL  "ST_SL_"

struct SSwingTrailLvl
{
   datetime time;       // wick candle open time
   double   price;      // wick tip (red high or green low)
   double   assoc;      // opposite swing that preceded this one
   bool     broken;     // consumed by a confirmed body-close BOS
};

ENUM_TIMEFRAMES g_st_tf      = PERIOD_M2;
int             g_st_len     = 2;
int             g_st_maxKeep = 150;
int             g_st_dayDir  = 0; // +1 bullish, -1 bearish, 0 = by position
string          g_st_sym     = "";

SSwingTrailLvl g_st_red[SWING_TRAIL_MAX];
SSwingTrailLvl g_st_blu[SWING_TRAIL_MAX];
int            g_st_nRed = 0;
int            g_st_nBlu = 0;

datetime g_st_lastBar    = 0;
datetime g_st_lastPhTime = 0;
datetime g_st_lastPlTime = 0;
double   g_st_lastBluPx  = 0.0;
double   g_st_lastRedPx  = 0.0;
datetime g_st_lastBluT   = 0;
datetime g_st_lastRedT   = 0;

// Active drawn BOS / SL (one pair — next BOS replaces).
double   g_st_drawBosPx = 0.0;
double   g_st_drawSlPx  = 0.0;
datetime g_st_drawBosT  = 0;
datetime g_st_drawSlT   = 0;
int      g_st_drawDir   = 0; // +1 bullish pair, -1 bearish pair

// Pending BOS→SL after body-close confirm. Retried until SL is placed.
// Lines are drawn ONLY after SwingTrailConfirmApplied (successful SL modify).
bool     g_st_pendOk    = false;
bool     g_st_pendDrawn = false;
string   g_st_pendSym   = "";
int      g_st_pendDir   = 0;
double   g_st_pendBos   = 0.0;
double   g_st_pendSl    = 0.0;
datetime g_st_pendBosT  = 0;
datetime g_st_pendSlT   = 0;

void SwingTrailClearPending()
{
   g_st_pendOk    = false;
   g_st_pendDrawn = false;
   g_st_pendSym   = "";
   g_st_pendDir   = 0;
   g_st_pendBos   = 0.0;
   g_st_pendSl    = 0.0;
   g_st_pendBosT  = 0;
   g_st_pendSlT   = 0;
}

void SwingTrailDeleteDraw()
{
   if(g_st_sym == "")
   {
      ObjectDelete(0, ST_OBJ_BOS + _Symbol);
      ObjectDelete(0, ST_OBJ_SL  + _Symbol);
   }
   else
   {
      ObjectDelete(0, ST_OBJ_BOS + g_st_sym);
      ObjectDelete(0, ST_OBJ_SL  + g_st_sym);
   }
   g_st_drawBosPx = 0.0;
   g_st_drawSlPx  = 0.0;
   g_st_drawBosT  = 0;
   g_st_drawSlT   = 0;
   g_st_drawDir   = 0;
}

void SwingTrailReset()
{
   SwingTrailDeleteDraw();
   SwingTrailClearPending();
   g_st_nRed = 0;
   g_st_nBlu = 0;
   g_st_lastBar    = 0;
   g_st_lastPhTime = 0;
   g_st_lastPlTime = 0;
   g_st_lastBluPx  = 0.0;
   g_st_lastRedPx  = 0.0;
   g_st_lastBluT   = 0;
   g_st_lastRedT   = 0;
   g_st_sym        = "";
   ZeroMemory(g_st_red);
   ZeroMemory(g_st_blu);
}

void SwingTrailSetDayDir(const int dayDir)
{
   if(dayDir > 0)
      g_st_dayDir = 1;
   else if(dayDir < 0)
      g_st_dayDir = -1;
   else
      g_st_dayDir = 0;
}

int SwingTrailDayDir()
{
   return(g_st_dayDir);
}

int SwingTrailResolveDir(const long positionType)
{
   const bool isBuy = (positionType == POSITION_TYPE_BUY);
   if(g_st_dayDir > 0)
      return(isBuy ? 1 : 0);
   if(g_st_dayDir < 0)
      return(isBuy ? 0 : -1);
   return(isBuy ? 1 : -1);
}

bool SwingTrailInit(const ENUM_TIMEFRAMES tf = PERIOD_M2,
                    const int len = 2,
                    const int maxKeep = 150)
{
   g_st_tf = (tf == PERIOD_CURRENT) ? PERIOD_M2 : tf;
   g_st_len = (len < 1) ? 2 : len;
   g_st_maxKeep = (maxKeep < 10) ? 10 : maxKeep;
   if(g_st_maxKeep > SWING_TRAIL_MAX)
      g_st_maxKeep = SWING_TRAIL_MAX;
   SwingTrailReset();
   return(true);
}

void SwingTrailDeinit()
{
   SwingTrailReset();
}

bool SwingTrailIsPivotHigh(const string sym, const int shift)
{
   const int len = g_st_len;
   if(shift < len)
      return(false);
   const int bars = iBars(sym, g_st_tf);
   if(bars <= shift + len)
      return(false);

   const double p = iHigh(sym, g_st_tf, shift);
   if(p <= 0.0)
      return(false);

   for(int k = 1; k <= len; k++)
   {
      const double newer = iHigh(sym, g_st_tf, shift - k);
      const double older = iHigh(sym, g_st_tf, shift + k);
      if(newer <= 0.0 || older <= 0.0)
         return(false);
      if(newer >= p || older >= p)
         return(false);
   }
   return(true);
}

bool SwingTrailIsPivotLow(const string sym, const int shift)
{
   const int len = g_st_len;
   if(shift < len)
      return(false);
   const int bars = iBars(sym, g_st_tf);
   if(bars <= shift + len)
      return(false);

   const double p = iLow(sym, g_st_tf, shift);
   if(p <= 0.0)
      return(false);

   for(int k = 1; k <= len; k++)
   {
      const double newer = iLow(sym, g_st_tf, shift - k);
      const double older = iLow(sym, g_st_tf, shift + k);
      if(newer <= 0.0 || older <= 0.0)
         return(false);
      if(newer <= p || older <= p)
         return(false);
   }
   return(true);
}

void SwingTrailPushRed(const datetime t, const double price, const double assocBlu)
{
   if(t <= 0 || price <= 0.0)
      return;
   if(g_st_nRed >= g_st_maxKeep)
   {
      for(int i = 1; i < g_st_nRed; i++)
         g_st_red[i - 1] = g_st_red[i];
      g_st_nRed--;
   }
   const int i = g_st_nRed++;
   g_st_red[i].time   = t;
   g_st_red[i].price  = price;
   g_st_red[i].assoc  = assocBlu;
   g_st_red[i].broken = false;
}

void SwingTrailPushBlu(const datetime t, const double price, const double assocRed)
{
   if(t <= 0 || price <= 0.0)
      return;
   if(g_st_nBlu >= g_st_maxKeep)
   {
      for(int i = 1; i < g_st_nBlu; i++)
         g_st_blu[i - 1] = g_st_blu[i];
      g_st_nBlu--;
   }
   const int i = g_st_nBlu++;
   g_st_blu[i].time   = t;
   g_st_blu[i].price  = price;
   g_st_blu[i].assoc  = assocRed;
   g_st_blu[i].broken = false;
}

void SwingTrailUpdate(const string sym)
{
   if(sym == "" || g_st_len < 1)
      return;

   if(g_st_sym != sym)
   {
      const int keepDay = g_st_dayDir;
      SwingTrailReset();
      g_st_dayDir = keepDay;
      g_st_sym = sym;
   }

   const int need = g_st_len * 2 + 3;
   if(iBars(sym, g_st_tf) < need)
      return;

   const datetime bar0 = iTime(sym, g_st_tf, 0);
   if(bar0 <= 0)
      return;

   if(g_st_lastBar == 0)
   {
      const int oldest = MathMin(iBars(sym, g_st_tf) - g_st_len - 1, g_st_maxKeep * 3);
      for(int sh = oldest; sh >= g_st_len; sh--)
      {
         const datetime t = iTime(sym, g_st_tf, sh);
         if(t <= 0)
            continue;
         if(SwingTrailIsPivotLow(sym, sh))
         {
            const double px = iLow(sym, g_st_tf, sh);
            SwingTrailPushBlu(t, px, g_st_lastRedPx);
            g_st_lastBluPx = px;
            g_st_lastBluT  = t;
            g_st_lastPlTime = t;
         }
         if(SwingTrailIsPivotHigh(sym, sh))
         {
            const double px = iHigh(sym, g_st_tf, sh);
            SwingTrailPushRed(t, px, g_st_lastBluPx);
            g_st_lastRedPx = px;
            g_st_lastRedT  = t;
            g_st_lastPhTime = t;
         }
      }
      g_st_lastBar = bar0;
      return;
   }

   if(bar0 == g_st_lastBar)
      return;
   g_st_lastBar = bar0;

   const int sh = g_st_len;
   const datetime t = iTime(sym, g_st_tf, sh);
   if(t <= 0)
      return;

   if(SwingTrailIsPivotLow(sym, sh) && t != g_st_lastPlTime)
   {
      const double px = iLow(sym, g_st_tf, sh);
      SwingTrailPushBlu(t, px, g_st_lastRedPx);
      g_st_lastBluPx = px;
      g_st_lastBluT  = t;
      g_st_lastPlTime = t;
   }
   if(SwingTrailIsPivotHigh(sym, sh) && t != g_st_lastPhTime)
   {
      const double px = iHigh(sym, g_st_tf, sh);
      SwingTrailPushRed(t, px, g_st_lastBluPx);
      g_st_lastRedPx = px;
      g_st_lastRedT  = t;
      g_st_lastPhTime = t;
   }
}

// Strict body-close BOS up through level on last CLOSED M2 candle (shift 1).
// Wick-only (high > level, close <= level) = false.
// Requires: prior close at/under level; this close beyond; body crossed or gapped.
bool SwingTrailBodyCloseBrokeUp(const string sym, const double level)
{
   if(level <= 0.0)
      return(false);
   const double o  = iOpen(sym, g_st_tf, 1);
   const double c  = iClose(sym, g_st_tf, 1);
   const double c2 = iClose(sym, g_st_tf, 2);
   if(o <= 0.0 || c <= 0.0 || c2 <= 0.0)
      return(false);
   if(!(c2 <= level))
      return(false);
   if(!(c > level))
      return(false); // must CLOSE beyond — not wick

   const double bodyLo = MathMin(o, c);
   const double bodyHi = MathMax(o, c);
   if(bodyHi <= level)
      return(false); // impossible if c > level, guard anyway

   // Body crossed the level, or entire body gapped beyond after prior close under.
   if(bodyLo <= level)
      return(true);
   if(o > level && c > level)
      return(true);
   return(false);
}

bool SwingTrailBodyCloseBrokeDn(const string sym, const double level)
{
   if(level <= 0.0)
      return(false);
   const double o  = iOpen(sym, g_st_tf, 1);
   const double c  = iClose(sym, g_st_tf, 1);
   const double c2 = iClose(sym, g_st_tf, 2);
   if(o <= 0.0 || c <= 0.0 || c2 <= 0.0)
      return(false);
   if(!(c2 >= level))
      return(false);
   if(!(c < level))
      return(false); // must CLOSE beyond — not wick

   const double bodyLo = MathMin(o, c);
   const double bodyHi = MathMax(o, c);
   if(bodyLo >= level)
      return(false);

   if(bodyHi >= level)
      return(true);
   if(o < level && c < level)
      return(true);
   return(false);
}

void SwingTrailDrawLine(const string name, const datetime t1, const double price,
                        const datetime t2, const color clr, const int width)
{
   if(t1 <= 0 || t2 <= t1 || price <= 0.0)
      return;

   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price))
         return;
   }
   else
   {
      ObjectMove(0, name, 0, t1, price);
      ObjectMove(0, name, 1, t2, price);
   }

   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

// Draw / replace the active BOS + SL pair. Old pair is removed first.
// Bullish: BOS=red, SL=green. Bearish: BOS=green, SL=red.
void SwingTrailDrawActive(const string sym, const int dir,
                          const double bosPx, const datetime bosT,
                          const double slPx, const datetime slT)
{
   if(sym == "" || (dir != 1 && dir != -1))
      return;
   if(bosPx <= 0.0 || slPx <= 0.0 || bosT <= 0)
      return;

   ObjectDelete(0, ST_OBJ_BOS + sym);
   ObjectDelete(0, ST_OBJ_SL  + sym);

   const datetime tEnd = iTime(sym, g_st_tf, 0);
   datetime t2 = (tEnd > bosT) ? tEnd : (bosT + PeriodSeconds(g_st_tf) * 6);
   if(t2 <= bosT)
      t2 = bosT + 120;

   datetime slT1 = (slT > 0) ? slT : bosT;
   datetime slT2 = t2;
   if(slT2 <= slT1)
      slT2 = slT1 + 120;

   if(dir > 0)
   {
      // Bullish: broken red BOS + green SL
      SwingTrailDrawLine(ST_OBJ_BOS + sym, bosT, bosPx, t2, clrRed, 2);
      SwingTrailDrawLine(ST_OBJ_SL  + sym, slT1, slPx, slT2, clrLime, 2);
   }
   else
   {
      // Bearish: broken green BOS + red SL
      SwingTrailDrawLine(ST_OBJ_BOS + sym, bosT, bosPx, t2, clrLime, 2);
      SwingTrailDrawLine(ST_OBJ_SL  + sym, slT1, slPx, slT2, clrRed, 2);
   }

   g_st_drawBosPx = bosPx;
   g_st_drawSlPx  = slPx;
   g_st_drawBosT  = bosT;
   g_st_drawSlT   = slT1;
   g_st_drawDir   = dir;
}

datetime SwingTrailFindAssocTime(const int dir, const double assocPx, const double point)
{
   if(assocPx <= 0.0 || point <= 0.0)
      return(0);
   if(dir > 0)
   {
      for(int j = g_st_nBlu - 1; j >= 0; j--)
      {
         if(MathAbs(g_st_blu[j].price - assocPx) <= point * 0.5)
            return(g_st_blu[j].time);
      }
      return(g_st_lastBluT);
   }
   for(int j = g_st_nRed - 1; j >= 0; j--)
   {
      if(MathAbs(g_st_red[j].price - assocPx) <= point * 0.5)
         return(g_st_red[j].time);
   }
   return(g_st_lastRedT);
}

bool SwingTrailSlUsable(const int dir, const double slPx,
                        const double currentSl, const double bid,
                        const double ask, const double point)
{
   if(slPx <= 0.0 || point <= 0.0)
      return(false);
   if(dir > 0)
   {
      if(slPx >= bid - point * 0.5)
         return(false);
      if(currentSl > 0.0 && slPx <= currentSl + point * 0.5)
         return(false);
      return(true);
   }
   if(slPx <= ask + point * 0.5)
      return(false);
   if(currentSl > 0.0 && slPx >= currentSl - point * 0.5)
      return(false);
   return(true);
}

bool SwingTrailPendingTighter(const int dir, const double candidate, const double point)
{
   if(!g_st_pendOk || g_st_pendDir != dir || g_st_pendSl <= 0.0)
      return(true);
   if(dir > 0)
      return(candidate > g_st_pendSl + point * 0.5);
   return(candidate < g_st_pendSl - point * 0.5);
}

void SwingTrailSetPending(const string sym, const int dir,
                          const double bosPx, const datetime bosT,
                          const double slPx, const datetime slT)
{
   g_st_pendOk    = true;
   g_st_pendDrawn = false;
   g_st_pendSym   = sym;
   g_st_pendDir   = dir;
   g_st_pendBos   = bosPx;
   g_st_pendSl    = slPx;
   g_st_pendBosT  = bosT;
   g_st_pendSlT   = slT;
}

// Call ONLY after broker SL was successfully moved to the suggested level.
// Draws broken BOS + SL pair; replaces any previous pair.
bool SwingTrailConfirmApplied(const string sym)
{
   if(!g_st_pendOk || sym == "" || g_st_pendSym != sym)
      return(false);
   if(g_st_pendBos <= 0.0 || g_st_pendSl <= 0.0)
      return(false);

   SwingTrailDrawActive(sym, g_st_pendDir, g_st_pendBos, g_st_pendBosT,
                        g_st_pendSl, g_st_pendSlT);
   g_st_pendDrawn = true;
   // Keep pending until a tighter BOS replaces it; SuggestSl drops it once SL matches.
   return(true);
}

// dir: +1 bullish, -1 bearish. sinceTime = position open (ignore earlier swings).
// Body-close BOS only. Does NOT draw — call SwingTrailConfirmApplied after SL modify OK.
// Pending retries survive failed modifies / new bars.
bool SwingTrailSuggestSl(const string sym,
                         const int dir,
                         const double currentSl,
                         const double bid,
                         const double ask,
                         const double point,
                         double &outSl,
                         const datetime sinceTime = 0,
                         const bool retainApplied = false)
{
   outSl = currentSl;
   if(sym == "" || point <= 0.0)
      return(false);
   if(dir != 1 && dir != -1)
      return(false);
   if(bid <= 0.0 || ask <= 0.0 || ask < bid)
      return(false);

   SwingTrailUpdate(sym);

   // Drop stale pending for other symbol/dir.
   if(g_st_pendOk && (g_st_pendSym != sym || g_st_pendDir != dir))
      SwingTrailClearPending();

   // Scan for NEW body-close BOS on last closed M2.
   if(dir > 0)
   {
      for(int i = 0; i < g_st_nRed; i++)
      {
         if(g_st_red[i].broken)
            continue;
         if(g_st_red[i].price <= 0.0)
            continue;
         if(sinceTime > 0 && g_st_red[i].time < sinceTime)
            continue;
         if(!SwingTrailBodyCloseBrokeUp(sym, g_st_red[i].price))
            continue;

         const double green = g_st_red[i].assoc;
         // Consume only when we can arm a placeable SL (or no assoc at all).
         if(green <= 0.0)
         {
            g_st_red[i].broken = true;
            continue;
         }
         if(!SwingTrailSlUsable(dir, green, currentSl, bid, ask, point))
            continue; // retry while same closed bar; next bar drops via c2 check
         if(!SwingTrailPendingTighter(dir, green, point))
         {
            g_st_red[i].broken = true; // weaker than pending — consume
            continue;
         }

         g_st_red[i].broken = true;
         SwingTrailSetPending(sym, dir, g_st_red[i].price, g_st_red[i].time,
                              green, SwingTrailFindAssocTime(dir, green, point));
      }
   }
   else
   {
      for(int i = 0; i < g_st_nBlu; i++)
      {
         if(g_st_blu[i].broken)
            continue;
         if(g_st_blu[i].price <= 0.0)
            continue;
         if(sinceTime > 0 && g_st_blu[i].time < sinceTime)
            continue;
         if(!SwingTrailBodyCloseBrokeDn(sym, g_st_blu[i].price))
            continue;

         const double red = g_st_blu[i].assoc;
         if(red <= 0.0)
         {
            g_st_blu[i].broken = true;
            continue;
         }
         if(!SwingTrailSlUsable(dir, red, currentSl, bid, ask, point))
            continue;
         if(!SwingTrailPendingTighter(dir, red, point))
         {
            g_st_blu[i].broken = true;
            continue;
         }

         g_st_blu[i].broken = true;
         SwingTrailSetPending(sym, dir, g_st_blu[i].price, g_st_blu[i].time,
                              red, SwingTrailFindAssocTime(dir, red, point));
      }
   }

   // Pending already applied (SL at/beyond) — ensure lines exist, then clear.
   if(g_st_pendOk && g_st_pendSym == sym && g_st_pendDir == dir)
   {
      if(retainApplied && sinceTime > 0 && g_st_pendBosT < sinceTime)
         return(false);
      const bool alreadyOn =
         (dir > 0 && currentSl > 0.0 &&
          currentSl + point * 0.5 >= g_st_pendSl) ||
         (dir < 0 && currentSl > 0.0 &&
          currentSl - point * 0.5 <= g_st_pendSl);

      if(alreadyOn)
      {
         if(!g_st_pendDrawn)
            SwingTrailConfirmApplied(sym);
         if(!retainApplied)
            SwingTrailClearPending();
         return(false);
      }

      if(SwingTrailSlUsable(dir, g_st_pendSl, currentSl, bid, ask, point))
      {
         outSl = g_st_pendSl;
         return(true);
      }

      // Price invalidated pending SL — drop (do not draw).
      SwingTrailClearPending();
   }

   return(false);
}

bool SwingTrailSuggestSlForPosition(const string sym,
                                    const long positionType,
                                    const double currentSl,
                                    const double bid,
                                    const double ask,
                                    const double point,
                                    double &outSl,
                                    const datetime sinceTime = 0,
                                    const bool retainApplied = false)
{
   const int dir = SwingTrailResolveDir(positionType);
   if(dir == 0)
   {
      outSl = currentSl;
      return(false);
   }
   return(SwingTrailSuggestSl(sym, dir, currentSl, bid, ask, point, outSl,
                              sinceTime, retainApplied));
}

#endif // SWING_TRAIL_MQH
