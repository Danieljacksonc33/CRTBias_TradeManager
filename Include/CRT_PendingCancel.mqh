//+------------------------------------------------------------------+
//| CRT_PendingCancel.mqh — cancel pendings vs HIGHEST-TF CRT bias   |
//| Example: D1 BUY + H12 SELL → BUY pending judged by D1.           |
//| If D1 gone and only H12 SELL left → judge by H12 (cancel BUYs).  |
//+------------------------------------------------------------------+
#ifndef CRT_PENDING_CANCEL_MQH
#define CRT_PENDING_CANCEL_MQH

#include "CRT_Types.mqh"
#include "CRT_StateMachine.mqh"
#include "CRT_Scanner.mqh"

input group "=== CRTBias+Trademanager (Pending cancel) ==="
input bool InpCancelPendingOnBiasLoss = true; // Align pendings to highest-TF CRT bias

#define CRT_PEND_SYNC_GV     "CRT_TM_PEND_SYNC_TS"
#define CRT_PEND_SYNC_MIN_SEC 2

// Highest → lowest. First confirmed CRT wins as authority for that symbol.
ENUM_TIMEFRAMES CRT_PendingBiasTfLadder(const int idx)
{
   switch(idx)
   {
      case 0:  return(PERIOD_MN1);
      case 1:  return(PERIOD_W1);
      case 2:  return(PERIOD_D1);
      case 3:  return(PERIOD_H12);
      case 4:  return(PERIOD_H8);
      case 5:  return(PERIOD_H6);
      case 6:  return(PERIOD_H4);
      case 7:  return(PERIOD_H3);
      case 8:  return(PERIOD_H2);
      case 9:  return(PERIOD_H1);
      case 10: return(PERIOD_M30);
      case 11: return(PERIOD_M15);
      case 12: return(PERIOD_M5);
      default: return(PERIOD_CURRENT);
   }
}

#define CRT_PENDING_TF_LADDER_COUNT 13

bool CRT_PendingIsBuyOrder(const long orderType)
{
   return(orderType == ORDER_TYPE_BUY_LIMIT ||
          orderType == ORDER_TYPE_BUY_STOP ||
          orderType == ORDER_TYPE_BUY_STOP_LIMIT);
}

bool CRT_PendingIsSellOrder(const long orderType)
{
   return(orderType == ORDER_TYPE_SELL_LIMIT ||
          orderType == ORDER_TYPE_SELL_STOP ||
          orderType == ORDER_TYPE_SELL_STOP_LIMIT);
}

bool CRT_PendingSymbolAlreadyListed(const string &list[], const string symbol)
{
   for(int i = 0; i < ArraySize(list); i++)
      if(list[i] == symbol)
         return(true);
   return(false);
}

void CRT_PendingCollectSymbols(string &symbols[])
{
   ArrayResize(symbols, 0);
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         continue;

      const string symbol = OrderGetString(ORDER_SYMBOL);
      if(symbol == "")
         continue;

      const ulong magic = (ulong)OrderGetInteger(ORDER_MAGIC);
      if(InpUseMagicFilter && magic != InpMagic)
         continue;

      if(CRT_PendingSymbolAlreadyListed(symbols, symbol))
         continue;

      const int n = ArraySize(symbols);
      ArrayResize(symbols, n + 1);
      symbols[n] = symbol;
   }
}

// Highest TF with a live confirmed CRT bias for symbol. Returns false if none.
bool CRT_PendingFindHighestTfBias(const string symbol,
                                  const SCRTEngineConfig &baseCfg,
                                  const int sweepPts,
                                  const int keyPts,
                                  ENUM_TIMEFRAMES &outTf,
                                  ENUM_CRT_BIAS &outBias)
{
   outTf = PERIOD_CURRENT;
   outBias = CRT_NONE;

   if(symbol == "" || !SymbolSelect(symbol, true))
      return(false);

   for(int i = 0; i < CRT_PENDING_TF_LADDER_COUNT; i++)
   {
      const ENUM_TIMEFRAMES tf = CRT_PendingBiasTfLadder(i);
      if(tf == PERIOD_CURRENT)
         continue;
      if(Bars(symbol, tf) < 5)
         continue;

      SCRTEngineConfig cfg = baseCfg;
      cfg.tf = tf;
      cfg.enableDebug = false;
      CRT_ApplyTolerancesForSymbol(cfg, symbol, sweepPts, keyPts);

      SCRTResult r;
      CRT_RunEngine(symbol, cfg, r);
      if(r.status == STATUS_CONFIRMED && r.bias != CRT_NONE)
      {
         outTf = tf;
         outBias = r.bias;
         return(true);
      }
   }
   return(false);
}

int CRT_CancelPendingsOnSymbolByBias(const string symbol, const ENUM_CRT_BIAS keepBias,
                                     const ENUM_TIMEFRAMES authorityTf)
{
   if(symbol == "")
      return(0);

   int cancelled = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      const ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         continue;
      if(OrderGetString(ORDER_SYMBOL) != symbol)
         continue;

      const ulong magic = (ulong)OrderGetInteger(ORDER_MAGIC);
      if(InpUseMagicFilter && magic != InpMagic)
         continue;

      const long otype = OrderGetInteger(ORDER_TYPE);
      bool remove = false;
      string why = "";

      if(keepBias == CRT_NONE)
      {
         remove = true;
         why = "no CRT bias on any TF";
      }
      else if(keepBias == CRT_BULLISH && CRT_PendingIsSellOrder(otype))
      {
         remove = true;
         why = "highest TF bias is BUY";
      }
      else if(keepBias == CRT_BEARISH && CRT_PendingIsBuyOrder(otype))
      {
         remove = true;
         why = "highest TF bias is SELL";
      }

      if(!remove)
         continue;

      if(!g_cf_trade.OrderDelete(ticket))
      {
         PrintFormat("CRTBias+Trademanager: pending cancel fail #%I64u %s | %u %s",
                     ticket, symbol,
                     g_cf_trade.ResultRetcode(),
                     g_cf_trade.ResultRetcodeDescription());
         continue;
      }

      cancelled++;
      PrintFormat("CRTBias+Trademanager: cancelled pending #%I64u on %s (%s | authority %s)",
                  ticket, symbol, why, EnumToString(authorityTf));
      if(InpAlertPopup || InpAlertPush || InpAlertEmail)
         CF_Notify(StringFormat(
            "CRTBias+Trademanager — cancelled pending #%I64u on %s (%s)",
            ticket, symbol, why));
   }
   return(cancelled);
}

bool CRT_PendingSyncThrottleOk()
{
   const datetime now = TimeCurrent();
   if(!GlobalVariableCheck(CRT_PEND_SYNC_GV))
   {
      GlobalVariableSet(CRT_PEND_SYNC_GV, (double)now);
      return(true);
   }
   const datetime last = (datetime)GlobalVariableGet(CRT_PEND_SYNC_GV);
   if(now - last < CRT_PEND_SYNC_MIN_SEC)
      return(false);
   GlobalVariableSet(CRT_PEND_SYNC_GV, (double)now);
   return(true);
}

// Judges each pending symbol by its highest-TF CRT (independent of chart TF).
void CRT_SyncPendingsWithBias(const SCRTEngineConfig &baseCfg,
                              const int sweepPts,
                              const int keyPts)
{
   if(!InpCancelPendingOnBiasLoss)
      return;
   if(!InpMTAEnable)
      return;
   if(OrdersTotal() <= 0)
      return;
   // Avoid multi-chart stampede (same logic on every TF chart)
   if(!CRT_PendingSyncThrottleOk())
      return;

   string symbols[];
   CRT_PendingCollectSymbols(symbols);
   if(ArraySize(symbols) <= 0)
      return;

   for(int s = 0; s < ArraySize(symbols); s++)
   {
      const string symbol = symbols[s];
      ENUM_TIMEFRAMES authTf = PERIOD_CURRENT;
      ENUM_CRT_BIAS authBias = CRT_NONE;

      if(!CRT_PendingFindHighestTfBias(symbol, baseCfg, sweepPts, keyPts, authTf, authBias))
      {
         // No live CRT on any ladder TF → cancel all pendings on this symbol
         CRT_CancelPendingsOnSymbolByBias(symbol, CRT_NONE, PERIOD_CURRENT);
         continue;
      }

      // Keep pendings that match highest-TF bias; cancel opposite side
      CRT_CancelPendingsOnSymbolByBias(symbol, authBias, authTf);
   }
}

#endif
