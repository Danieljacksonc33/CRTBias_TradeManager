//+------------------------------------------------------------------+
//| MTA_Core.mqh — open-trade management. Does NOT open trades.      |
//| 1R breakeven. TP stays at CRT high (buy) or CRT low (sell).      |
//| Take it only when that distance is at least 3R plus spread.     |
//| One pip before that target, SwingTrail runs and the target is off.|
//+------------------------------------------------------------------+
#ifndef MTA_CORE_MQH
#define MTA_CORE_MQH

#include <Trade\Trade.mqh>
#include "SwingTrail.mqh"
#include "CRT_OteMidStop.mqh"

#define CF_MAX_TRACK 128

struct SCFTrack
{
   ulong  ticket;
   double risk;          // original |entry-SL|
   double orig_sl;       // original SL price (for half-SL)
   double orig_tp;       // first seen TP (for arm-after-TP-touch)
   bool   half_done;
   bool   be_done;
   bool   lock05_done;    // 2R → +0.5R
   bool   lock80_done;    // 2.5R, no TP → +0.80R
   bool   lock100_done;   // 3R, no TP → +1R
   bool   runner;         // 1 pip before CRT target → SwingTrail armed
};

int    g_cf_crtSide = 0;
double g_cf_crtHigh = 0.0;
double g_cf_crtLow  = 0.0;

void CF_SetCrtTarget(const int side, const double crtHigh, const double crtLow)
{
   g_cf_crtSide = side;
   g_cf_crtHigh = crtHigh;
   g_cf_crtLow  = crtLow;
}

double CF_Spread(const string symbol)
{
   const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask < bid)
      return(0.0);
   return(ask - bid);
}

double CF_Pip(const string symbol)
{
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return(0.0);
   const int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(digits == 3 || digits == 5)
      return(point * 10.0);
   return(point);
}

double CF_CrtTarget(const long type, const double entry)
{
   if(entry <= 0.0)
      return(0.0);
   if(type == POSITION_TYPE_BUY)
   {
      if(g_cf_crtSide != 1 || g_cf_crtHigh <= entry)
         return(0.0);
      return(g_cf_crtHigh);
   }
   if(g_cf_crtSide != -1 || g_cf_crtLow <= 0.0 || g_cf_crtLow >= entry)
      return(0.0);
   return(g_cf_crtLow);
}

bool CF_RewardAtTarget(const long type, const double entry, const double risk,
                       const double spread, const double target)
{
   if(entry <= 0.0 || risk <= 0.0 || spread < 0.0)
      return(false);
   if(target <= 0.0)
      return(false);
   const double reward = (type == POSITION_TYPE_BUY) ? (target - entry) : (entry - target);
   const double need = risk * 3.0 + spread;
   return(reward >= need);
}

// Buy: CRT high is at least 3R plus spread. Sell: CRT low, same distance.
bool CF_RewardOk(const long type, const double entry, const double risk, const double spread)
{
   return(CF_RewardAtTarget(type, entry, risk, spread, CF_CrtTarget(type, entry)));
}

// Bullish buy: the CRT high itself. Bearish sell: the CRT low itself.
double CF_DefaultTp(const long type, const double entry, const double risk, const double spread)
{
   if(!CF_RewardOk(type, entry, risk, spread))
      return(0.0);
   return(CF_CrtTarget(type, entry));
}

bool CF_OnePipBeforeTarget(const long type, const double bid, const double ask,
                           const double target, const double pip)
{
   if(target <= 0.0 || pip <= 0.0 || bid <= 0.0 || ask <= 0.0)
      return(false);
   if(type == POSITION_TYPE_BUY)
      return(bid >= target - pip);
   return(ask <= target + pip);
}

CTrade   g_cf_trade;
SCFTrack g_cf_track[CF_MAX_TRACK];
int      g_cf_track_count = 0;

int CF_FindTrack(const ulong ticket)
{
   for(int i = 0; i < g_cf_track_count; i++)
      if(g_cf_track[i].ticket == ticket)
         return(i);
   return(-1);
}

int CF_EnsureTrack(const ulong ticket, const double risk, const double origSl)
{
   int idx = CF_FindTrack(ticket);
   if(idx >= 0)
   {
      if(g_cf_track[idx].risk <= 0.0 && risk > 0.0)
         g_cf_track[idx].risk = risk;
      if(g_cf_track[idx].orig_sl <= 0.0 && origSl > 0.0)
         g_cf_track[idx].orig_sl = origSl;
      return(idx);
   }
   if(g_cf_track_count >= CF_MAX_TRACK)
      return(-1);

   idx = g_cf_track_count;
   g_cf_track[idx].ticket        = ticket;
   g_cf_track[idx].risk          = risk;
   g_cf_track[idx].orig_sl       = origSl;
   g_cf_track[idx].orig_tp       = 0.0;
   g_cf_track[idx].half_done     = false;
   g_cf_track[idx].be_done       = false;
   g_cf_track[idx].lock05_done   = false;
   g_cf_track[idx].lock80_done   = false;
   g_cf_track[idx].lock100_done  = false;
   g_cf_track[idx].runner        = false;
   g_cf_track_count++;
   return(idx);
}

bool CF_Modify(const ulong ticket, const double newSl, const double newTp,
               const int digits, const string note);

string CF_RunKey(const ulong ticket)
{
   return("CF_RUN_" + IntegerToString((long)ticket));
}

string CF_OrigTpKey(const ulong ticket)
{
   return("CF_OTP_" + IntegerToString((long)ticket));
}

void CF_RememberOrigTp(const ulong ticket, const int idx, const double liveTp)
{
   if(idx < 0 || ticket == 0)
      return;
   if(liveTp > 0.0)
   {
      g_cf_track[idx].orig_tp = liveTp;
      GlobalVariableSet(CF_OrigTpKey(ticket), liveTp);
      return;
   }
   if(g_cf_track[idx].orig_tp > 0.0)
      return;
   if(GlobalVariableCheck(CF_OrigTpKey(ticket)))
   {
      const double saved = GlobalVariableGet(CF_OrigTpKey(ticket));
      if(saved > 0.0)
         g_cf_track[idx].orig_tp = saved;
   }
}

bool CF_PriceAtTp(const long type, const double bid, const double ask,
                  const double tpLevel, const double point)
{
   if(tpLevel <= 0.0 || point <= 0.0 || bid <= 0.0 || ask <= 0.0)
      return(false);
   if(type == POSITION_TYPE_BUY)
      return(bid + point * 0.5 >= tpLevel);
   return(ask - point * 0.5 <= tpLevel);
}

// Arm runner only after TP touch; clear broker TP before arm (strict).
bool CF_ArmAtTp(const ulong ticket, const int idx, const long type,
                const double sl, const double tp,
                const double bid, const double ask, const double point, const int digits)
{
   if(g_cf_track[idx].runner || GlobalVariableCheck(CF_RunKey(ticket)))
   {
      g_cf_track[idx].runner = true;
      if(tp > 0.0)
         CF_Modify(ticket, sl, 0.0, digits, "runner: clear leftover TP");
      return(true);
   }

   CF_RememberOrigTp(ticket, idx, tp);
   const double tpLevel = (tp > 0.0) ? tp : g_cf_track[idx].orig_tp;
   if(!CF_PriceAtTp(type, bid, ask, tpLevel, point))
      return(false);

   if(tp > 0.0)
   {
      if(!CF_Modify(ticket, sl, 0.0, digits, "TP reached — trail armed"))
         return(false);
   }

   g_cf_track[idx].runner = true;
   GlobalVariableSet(CF_RunKey(ticket), 1.0);
   return(true);
}

void CF_PruneClosed()
{
   for(int i = g_cf_track_count - 1; i >= 0; i--)
   {
      if(PositionSelectByTicket(g_cf_track[i].ticket))
         continue;
      const ulong t = g_cf_track[i].ticket;
      GlobalVariableDel(CF_RunKey(t));
      GlobalVariableDel(CF_OrigTpKey(t));
      for(int j = i; j < g_cf_track_count - 1; j++)
         g_cf_track[j] = g_cf_track[j + 1];
      g_cf_track_count--;
   }
}

bool CF_PositionMatchesFilters(const string symbol, const ulong magic)
{
   if(symbol != _Symbol)
      return(false);
   if(InpUseMagicFilter && magic != InpMagic)
      return(false);
   return(true);
}

// Open positions the manager will handle (any pair unless chart-only filter on)
int CF_CountMatchingPositions()
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      string symbol = PositionGetString(POSITION_SYMBOL);
      ulong magic = (ulong)PositionGetInteger(POSITION_MAGIC);
      if(!CF_PositionMatchesFilters(symbol, magic))
         continue;
      n++;
   }
   return(n);
}

// Pending orders matching the same filters (any pair unless chart-only)
int CF_CountMatchingPendings()
{
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         continue;
      string symbol = OrderGetString(ORDER_SYMBOL);
      ulong magic = (ulong)OrderGetInteger(ORDER_MAGIC);
      if(!CF_PositionMatchesFilters(symbol, magic))
         continue;
      n++;
   }
   return(n);
}

// Ball / "manager active": live position OR pending order
int CF_CountMatchingActive()
{
   return(CF_CountMatchingPositions() + CF_CountMatchingPendings());
}

bool CF_IsBetterSl(const long type, const double newSl, const double curSl,
                   const double point)
{
   if(type == POSITION_TYPE_BUY)
      return(newSl > curSl + point * 0.5);
   return(curSl == 0.0 || newSl < curSl - point * 0.5);
}

bool CF_Modify(const ulong ticket, const double newSl, const double newTp,
               const int digits, const string note)
{
   double slNorm = NormalizeDouble(newSl, digits);
   double tpNorm = (newTp > 0.0) ? NormalizeDouble(newTp, digits) : 0.0;

   const bool modified = g_cf_trade.PositionModify(ticket, slNorm, tpNorm);
   const uint retcode = g_cf_trade.ResultRetcode();
   if(!modified || (retcode != TRADE_RETCODE_DONE &&
                    retcode != TRADE_RETCODE_NO_CHANGES))
   {
      PrintFormat("CRTBias+Trademanager: modify fail #%I64u %u %s | %s",
                  ticket, retcode,
                  g_cf_trade.ResultRetcodeDescription(), note);
      return(false);
   }
   PrintFormat("CRTBias+Trademanager: #%I64u %s SL=%.5f TP=%.5f",
               ticket, note, slNorm, tpNorm);
   return(true);
}

void CF_Notify(const string msg)
{
   // Trail, breakeven, and pending-cancel stay in the Experts log. No popup or push.
   Print(msg);
}

// M2 SwingTrail — same body-close BOS rule as RatPoison (Musumari / W/M).
bool CF_SwingTrailSl(const string symbol, const long type,
                     const double currentSl, const double bid, const double ask,
                     const double point, double &outSl, const datetime sinceTime,
                     const bool retainApplied = false)
{
   return(SwingTrailSuggestSlForPosition(symbol, type, currentSl, bid, ask, point,
                                         outSl, sinceTime, retainApplied));
}

double CF_SlAtRisk(const long type, const double entry, const double risk, const double rMult)
{
   if(type == POSITION_TYPE_BUY)
      return(entry + rMult * risk);
   return(entry - rMult * risk);
}

void CF_RaiseSl(const long type, const double candidate, double &targetSl,
                const double point, bool &changed)
{
   if(candidate <= 0.0)
      return;
   if(CF_IsBetterSl(type, candidate, targetSl, point))
   {
      targetSl = candidate;
      changed = true;
   }
}

void CF_MarkSlReached(bool &flag, const long type, const double candidate,
                      const double curSl, const double point)
{
   if(flag || candidate <= 0.0)
      return;
   if(!CF_IsBetterSl(type, candidate, curSl, point))
      flag = true;
}

void CF_ManagePositions()
{
   if(!InpMTAEnable)
      return;

   CF_PruneClosed();

   int managed = 0;
   int runners = 0;
   string lastNote = "—";

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;

      string symbol = PositionGetString(POSITION_SYMBOL);
      ulong magic = (ulong)PositionGetInteger(POSITION_MAGIC);
#ifdef CRT_TRADE_MAGIC
      const ulong positionId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      const bool savedMid = magic == (ulong)CRT_TRADE_MAGIC && positionId != 0 &&
                            GlobalVariableCheck(CRT_OteMidStopKey(positionId));
      if(savedMid && !GlobalVariableCheck(CF_RunKey(ticket)) &&
         GlobalVariableSet(CF_RunKey(ticket), 1.0) == 0)
         PrintFormat("CRT OTE trail: cannot recover runner ticket #%I64u", ticket);
#endif
      if(!CF_PositionMatchesFilters(symbol, magic))
      {
#ifdef CRT_TRADE_MAGIC
         if(magic != (ulong)CRT_TRADE_MAGIC ||
            StringFind(PositionGetString(POSITION_COMMENT), "OTE") < 0 ||
            !GlobalVariableCheck(CF_RunKey(ticket)))
            continue;
#else
         continue;
#endif
      }

      managed++;

#ifdef CRT_TRADE_MAGIC
      if(magic == (ulong)CRT_TRADE_MAGIC)
      {
         CRT_OteRetryMidStop(ticket, g_cf_trade);
         if(!PositionSelectByTicket(ticket))
            continue;
      }
#endif
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl    = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      long   type  = PositionGetInteger(POSITION_TYPE);
      if(entry <= 0.0 || sl <= 0.0)
      {
         lastNote = "need SL";
         continue;
      }

      double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      int digits   = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      if(point <= 0.0)
         continue;

      double liveRisk = MathAbs(entry - sl);
      int idx = CF_EnsureTrack(ticket, liveRisk, sl);
      if(idx < 0)
         continue;

      // Freeze original risk from first SL (before we move it)
      double risk = g_cf_track[idx].risk;
      if(risk <= point * 2.0)
         continue;
      if(g_cf_track[idx].orig_sl <= 0.0)
         g_cf_track[idx].orig_sl = sl;

      double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
      double profitDist = (type == POSITION_TYPE_BUY) ? (bid - entry) : (entry - ask);
      double profitR = profitDist / risk;

      bool preserveCrtTp = false;
#ifdef CRT_TRADE_MAGIC
      preserveCrtTp = (magic == (ulong)CRT_TRADE_MAGIC && tp > 0.0);
#endif
      bool wasRunner = g_cf_track[idx].runner;
      bool wasBe     = g_cf_track[idx].be_done;

      CF_RememberOrigTp(ticket, idx, tp);
      if(GlobalVariableCheck(CF_RunKey(ticket)))
         g_cf_track[idx].runner = true;

      const double spread = CF_Spread(symbol);
      // CRT entries carry their own setup-specific TP, which may differ from the chart's current CRT.
      const double crtTarget = (preserveCrtTp ? tp : CF_CrtTarget(type, entry));
      const bool rewardOk = (preserveCrtTp ?
                             CF_RewardAtTarget(type, entry, risk, spread, crtTarget) :
                             CF_RewardOk(type, entry, risk, spread));
      if(rewardOk && CF_OnePipBeforeTarget(type, bid, ask, crtTarget, CF_Pip(symbol)))
      {
         g_cf_track[idx].runner = true;
         GlobalVariableSet(CF_RunKey(ticket), 1.0);
      }

      const bool trailing = g_cf_track[idx].runner;

      double stepSl = sl;
      bool stepChanged = false;
      if(profitR >= 1.0)
         CF_RaiseSl(type, entry, stepSl, point, stepChanged);

      double targetSl = stepSl;
      bool slChanged = stepChanged;
      bool trailPending = false;

      if(trailing)
      {
         const datetime opened = (datetime)PositionGetInteger(POSITION_TIME);
         double trail = targetSl;
         const int savedDir = SwingTrailDayDir();
         bool oteRunner = false;
#ifdef CRT_TRADE_MAGIC
         if(magic == (ulong)CRT_TRADE_MAGIC &&
            StringFind(PositionGetString(POSITION_COMMENT), "OTE") >= 0)
         {
            SwingTrailSetDayDir(0);
            oteRunner = true;
         }
#endif
         const bool trailReady = CF_SwingTrailSl(symbol, type, targetSl, bid, ask,
                                                 point, trail, opened, oteRunner);
         SwingTrailSetDayDir(savedDir);
         if(trailReady)
         {
            CF_RaiseSl(type, trail, targetSl, point, slChanged);
            trailPending = true;
         }
      }

      double useTp = tp;
      bool tpChanged = false;
      if(trailing)
      {
         if(tp > 0.0)
         {
            useTp = 0.0;
            tpChanged = true;
         }
      }
      else
      {
         const double wantTp = (preserveCrtTp ? tp :
                                CF_DefaultTp(type, entry, risk, spread));
         if(wantTp > 0.0 && MathAbs(wantTp - tp) > point * 0.5)
         {
            useTp = wantTp;
            tpChanged = true;
         }
      }

      if(slChanged || tpChanged)
      {
         string note = "TP set";
         if(trailPending)
            note = StringFormat("SwingTrail BOS @ %.2fR", profitR);
         else if(trailing)
            note = "1 pip before TP — trail on";
         else if(slChanged)
            note = "1:1 breakeven";
         bool ok = CF_Modify(ticket, targetSl, useTp, digits, note);
         if(!ok && trailPending && targetSl != stepSl)
         {
            ok = CF_Modify(ticket, stepSl, useTp, digits, "breakeven, trail pending");
            if(ok)
            {
               targetSl = stepSl;
               trailPending = false;
            }
         }
         if(ok)
         {
            sl = targetSl;
            tp = useTp;
            if(trailPending)
               SwingTrailConfirmApplied(symbol);
         }
      }

      if(profitR >= 1.0)
         CF_MarkSlReached(g_cf_track[idx].be_done, type, entry, sl, point);

      if(g_cf_track[idx].runner)
         runners++;

      if(!wasRunner && g_cf_track[idx].runner)
      {
         lastNote = "trail ON";
         CF_Notify(StringFormat(
            "CRTBias+Trademanager — #%I64u 1 pip before TP: SwingTrail on",
            ticket));
      }
      else if(!wasBe && g_cf_track[idx].be_done)
      {
         lastNote = "1:1 BE";
         CF_Notify(StringFormat(
            "CRTBias+Trademanager — #%I64u 1:1: stop at entry",
            ticket));
      }
      else if(g_cf_track[idx].runner)
         lastNote = StringFormat("trail %.2fR", profitR);
      else
         lastNote = StringFormat("%.2fR", profitR);
   }

   if(InpShowComment)
   {
      Comment(StringFormat(
         "CRTBias+Trademanager v1.86\n"
         "1:1 breakeven | TP CRT high/low if 3R+spread | trail 1 pip before TP\n"
         "Managed: %d | Runners: %d | dayDir=%d | %s",
         managed, runners, SwingTrailDayDir(), lastNote));
   }
}

void CF_MTAInit()
{
   g_cf_track_count = 0;
   g_cf_trade.SetExpertMagicNumber((int)InpMagic);
   g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
   g_cf_trade.SetTypeFillingBySymbol(_Symbol);
   SwingTrailInit(PERIOD_M2, 2, 150);
   SwingTrailSetDayDir(0); // CRTBias OnTick sets from live CRT bias
   Print("CRTBias+Trademanager — 1:1 breakeven | TP CRT high/low if 3R+spread | trail 1 pip before TP");
}

void CF_MTADeinit()
{
   SwingTrailDeinit();
   g_cf_track_count = 0;
}

#endif
