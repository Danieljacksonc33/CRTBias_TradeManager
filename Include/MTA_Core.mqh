//+------------------------------------------------------------------+
//| MTA_Core.mqh — My Trade Assistant management logic (unchanged)   |
//| Does NOT open trades. Manages open positions by RR steps.        |
//+------------------------------------------------------------------+
#ifndef MTA_CORE_MQH
#define MTA_CORE_MQH

#include <Trade\Trade.mqh>

#define CF_MAX_TRACK 128

struct SCFTrack
{
   ulong  ticket;
   double risk;          // original |entry-SL|
   double orig_sl;       // original SL price (for half-SL)
   bool   half_done;
   bool   be_done;
   bool   lock05_done;    // 2R → +0.5R
   bool   trail_checked;  // 3R momentum check done
   bool   runner;         // swing trail forever
};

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
      if(risk > g_cf_track[idx].risk)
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
   g_cf_track[idx].half_done     = false;
   g_cf_track[idx].be_done       = false;
   g_cf_track[idx].lock05_done   = false;
   g_cf_track[idx].trail_checked = false;
   g_cf_track[idx].runner        = false;
   g_cf_track_count++;
   return(idx);
}

void CF_PruneClosed()
{
   for(int i = g_cf_track_count - 1; i >= 0; i--)
   {
      if(PositionSelectByTicket(g_cf_track[i].ticket))
         continue;
      for(int j = i; j < g_cf_track_count - 1; j++)
         g_cf_track[j] = g_cf_track[j + 1];
      g_cf_track_count--;
   }
}

bool CF_PositionMatchesFilters(const string symbol, const ulong magic)
{
   if(InpOnlyChartSymbol && symbol != _Symbol)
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

   if(!g_cf_trade.PositionModify(ticket, slNorm, tpNorm))
   {
      PrintFormat("CRTBias+Trademanager: modify fail #%I64u %u %s | %s",
                  ticket, g_cf_trade.ResultRetcode(),
                  g_cf_trade.ResultRetcodeDescription(), note);
      return(false);
   }
   PrintFormat("CRTBias+Trademanager: #%I64u %s SL=%.5f TP=%.5f",
               ticket, note, slNorm, tpNorm);
   return(true);
}

void CF_Notify(const string msg)
{
   if(InpAlertPopup)
      Alert(msg);
   if(InpAlertPush)
   {
      if(!SendNotification(msg))
         Print("CRTBias+Trademanager: SendNotification failed");
   }
   if(InpAlertEmail)
   {
      if(!SendMail("CRTBias+Trademanager", msg))
         Print("CRTBias+Trademanager: SendMail failed");
   }
}

bool CF_HasStrongMomentum(const string symbol, const long type, const double entry)
{
   int lb = InpMomLookback;
   if(lb < 4) lb = 4;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(symbol, InpTrailTF, 0, lb + 1, rates) < lb)
      return(false);

   int need = InpMomMinCloses;
   if(need < 1) need = 1;
   int streak = 0;
   for(int i = 1; i <= need && i < lb; i++)
   {
      if(type == POSITION_TYPE_BUY && rates[i - 1].close > rates[i].close)
         streak++;
      else if(type == POSITION_TYPE_SELL && rates[i - 1].close < rates[i].close)
         streak++;
      else
         break;
   }
   if(streak < need)
      return(false);

   double o = rates[1].open, h = rates[1].high, l = rates[1].low, c = rates[1].close;
   double range = h - l;
   if(range <= 0.0) return(false);
   if(MathAbs(c - o) / range < InpMomMinBodyFrac) return(false);
   if(type == POSITION_TYPE_BUY && c <= o) return(false);
   if(type == POSITION_TYPE_SELL && c >= o) return(false);

   if(type == POSITION_TYPE_BUY)
   {
      double extreme = rates[0].high;
      for(int i = 1; i < lb; i++)
         if(rates[i].high > extreme) extreme = rates[i].high;
      double impulse = extreme - entry;
      if(impulse <= 0.0) return(false);
      double pullback = extreme - rates[0].close;
      if(pullback < 0.0) pullback = 0.0;
      return(pullback / impulse <= InpMaxRetracePct);
   }

   double extreme = rates[0].low;
   for(int i = 1; i < lb; i++)
      if(rates[i].low < extreme) extreme = rates[i].low;
   double impulse = entry - extreme;
   if(impulse <= 0.0) return(false);
   double pullback = rates[0].close - extreme;
   if(pullback < 0.0) pullback = 0.0;
   return(pullback / impulse <= InpMaxRetracePct);
}

bool CF_IsSwingHigh(const MqlRates &rates[], const int i, const int wings, const int total)
{
   if(i < wings || i + wings >= total) return(false);
   for(int k = 1; k <= wings; k++)
   {
      if(rates[i].high <= rates[i - k].high) return(false);
      if(rates[i].high <= rates[i + k].high) return(false);
   }
   return(true);
}

bool CF_IsSwingLow(const MqlRates &rates[], const int i, const int wings, const int total)
{
   if(i < wings || i + wings >= total) return(false);
   for(int k = 1; k <= wings; k++)
   {
      if(rates[i].low >= rates[i - k].low) return(false);
      if(rates[i].low >= rates[i + k].low) return(false);
   }
   return(true);
}

bool CF_LastSwingLow(const string symbol, double &swingPrice)
{
   swingPrice = 0.0;
   int wings = MathMax(1, InpSwingBars);
   int need = MathMax(InpSwingLookback, wings * 2 + 5);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int n = CopyRates(symbol, InpTrailTF, 0, need, rates);
   if(n < wings * 2 + 3) return(false);
   for(int i = wings; i < n - wings; i++)
   {
      if(CF_IsSwingLow(rates, i, wings, n))
      {
         swingPrice = rates[i].low;
         return(true);
      }
   }
   return(false);
}

bool CF_LastSwingHigh(const string symbol, double &swingPrice)
{
   swingPrice = 0.0;
   int wings = MathMax(1, InpSwingBars);
   int need = MathMax(InpSwingLookback, wings * 2 + 5);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int n = CopyRates(symbol, InpTrailTF, 0, need, rates);
   if(n < wings * 2 + 3) return(false);
   for(int i = wings; i < n - wings; i++)
   {
      if(CF_IsSwingHigh(rates, i, wings, n))
      {
         swingPrice = rates[i].high;
         return(true);
      }
   }
   return(false);
}

double CF_SwingTrailSl(const string symbol, const long type, const double point)
{
   double swing = 0.0;
   double buf = (double)InpSwingBufferPts * point;
   if(type == POSITION_TYPE_BUY)
   {
      if(!CF_LastSwingLow(symbol, swing)) return(0.0);
      return(swing - buf);
   }
   if(!CF_LastSwingHigh(symbol, swing)) return(0.0);
   return(swing + buf);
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
      if(!CF_PositionMatchesFilters(symbol, magic))
         continue;

      managed++;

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

      // --- Runner: trail forever ---
      if(g_cf_track[idx].runner)
      {
         runners++;
         double trail = CF_SwingTrailSl(symbol, type, point);
         if(trail > 0.0)
         {
            // Floor trail at +0.5R lock (keep profit in bag)
            double floorSl = (type == POSITION_TYPE_BUY)
                             ? (entry + InpLock05SlR * risk)
                             : (entry - InpLock05SlR * risk);
            if(type == POSITION_TYPE_BUY && trail < floorSl) trail = floorSl;
            if(type == POSITION_TYPE_SELL && trail > floorSl) trail = floorSl;

            if(CF_IsBetterSl(type, trail, sl, point) || tp > 0.0)
            {
               double useSl = CF_IsBetterSl(type, trail, sl, point) ? trail : sl;
               if(CF_Modify(ticket, useSl, 0.0, digits,
                            StringFormat("trail forever @ %.2fR", profitR)))
                  lastNote = StringFormat("trail %.2fR", profitR);
            }
            else
               lastNote = StringFormat("runner %.2fR", profitR);
         }
         continue;
      }

      // --- 1R: move SL halfway between original SL and entry ---
      if(!g_cf_track[idx].half_done && profitR >= InpHalfSlTriggerR)
      {
         double halfSl = (entry + g_cf_track[idx].orig_sl) * 0.5;
         if(CF_IsBetterSl(type, halfSl, sl, point))
         {
            if(CF_Modify(ticket, halfSl, tp, digits, "1R → half SL (risk cut 50%)"))
            {
               g_cf_track[idx].half_done = true;
               sl = halfSl;
               lastNote = "1R half SL";
            }
         }
         else
            g_cf_track[idx].half_done = true;
      }

      // --- 1.5R: break even ---
      if(!g_cf_track[idx].be_done && profitR >= InpBeTriggerR)
      {
         double be = entry;
         if(CF_IsBetterSl(type, be, sl, point))
         {
            if(CF_Modify(ticket, be, tp, digits, "1.5R break even"))
            {
               g_cf_track[idx].be_done = true;
               sl = be;
               lastNote = "1.5R BE";
            }
         }
         else
            g_cf_track[idx].be_done = true;
      }

      // --- 2R: lock +0.5R (e.g. risk $100 → ~$50 locked + capital safe) ---
      if(!g_cf_track[idx].lock05_done && profitR >= InpLock05TriggerR)
      {
         double lockSl = (type == POSITION_TYPE_BUY)
                         ? (entry + InpLock05SlR * risk)
                         : (entry - InpLock05SlR * risk);
         if(CF_IsBetterSl(type, lockSl, sl, point))
         {
            if(CF_Modify(ticket, lockSl, tp, digits,
                         StringFormat("2R lock +%.1fR (profit in bag)", InpLock05SlR)))
            {
               g_cf_track[idx].lock05_done = true;
               sl = lockSl;
               lastNote = "2R → +0.5R";
               CF_Notify(StringFormat(
                  "CRTBias+Trademanager — #%I64u 2R: SL locked at +%.1fR",
                  ticket, InpLock05SlR));
            }
         }
         else
            g_cf_track[idx].lock05_done = true;
      }

      // --- 3R: if momentum → remove TP, trail forever ---
      if(!g_cf_track[idx].trail_checked && profitR >= InpTrailTriggerR)
      {
         g_cf_track[idx].trail_checked = true;
         if(CF_HasStrongMomentum(symbol, type, entry))
         {
            double trail = CF_SwingTrailSl(symbol, type, point);
            double floorSl = (type == POSITION_TYPE_BUY)
                             ? (entry + InpLock05SlR * risk)
                             : (entry - InpLock05SlR * risk);
            double useSl = sl;
            if(trail > 0.0)
            {
               if(type == POSITION_TYPE_BUY && trail < floorSl) trail = floorSl;
               if(type == POSITION_TYPE_SELL && trail > floorSl) trail = floorSl;
               if(CF_IsBetterSl(type, trail, sl, point))
                  useSl = trail;
            }

            if(CF_Modify(ticket, useSl, 0.0, digits, "3R momentum → trail forever"))
            {
               g_cf_track[idx].runner = true;
               runners++;
               lastNote = "trail ON";
               CF_Notify(StringFormat(
                  "CRTBias+Trademanager — #%I64u 3R momentum → swing trail forever",
                  ticket));
            }
         }
         else
            lastNote = "3R no momentum";
         continue;
      }

      if(g_cf_track[idx].lock05_done)
         lastNote = StringFormat("%.2fR (wait 3R)", profitR);
      else if(g_cf_track[idx].be_done)
         lastNote = StringFormat("%.2fR (wait 2R)", profitR);
      else if(g_cf_track[idx].half_done)
         lastNote = StringFormat("%.2fR (wait 1.5R)", profitR);
      else
         lastNote = StringFormat("%.2fR", profitR);
   }

   if(InpShowComment)
   {
      Comment(StringFormat(
         "CRTBias+Trademanager v1.25\n"
         "1R half-SL | 1.5R BE | 2R lock +%.1fR | 3R mom→%s trail forever\n"
         "Managed: %d | Runners: %d | %s",
         InpLock05SlR, EnumToString(InpTrailTF), managed, runners, lastNote));
   }
}

void CF_MTAInit()
{
   g_cf_track_count = 0;
   g_cf_trade.SetExpertMagicNumber((int)InpMagic);
   g_cf_trade.SetDeviationInPoints(InpSlippagePoints);
   g_cf_trade.SetTypeFillingBySymbol(_Symbol);
   Print("CRTBias+Trademanager — trade manager | any-pair | no auto-entry");
}

void CF_MTADeinit()
{
   g_cf_track_count = 0;
}

#endif
