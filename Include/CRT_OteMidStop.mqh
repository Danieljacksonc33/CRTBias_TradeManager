#ifndef CRT_OTE_MID_STOP_MQH
#define CRT_OTE_MID_STOP_MQH

#include <Trade\Trade.mqh>

string CRT_OteMidStopKey(const ulong positionId)
{
   string server = AccountInfoString(ACCOUNT_SERVER);
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   if(MQLInfoInteger(MQL_TESTER))
   {
      if(login <= 0)
         login = 1;
      if(server == "")
         server = "StrategyTester";
   }
   if(positionId == 0 || login <= 0 || server == "")
      return("");
   uint hash = 2166136261;
   for(int i = 0; i < StringLen(server); i++)
      hash = (hash ^ (uint)StringGetCharacter(server, i)) * 16777619;
   return(StringFormat("CM.%d.%08X.%I64d.%I64u",
                       MQLInfoInteger(MQL_TESTER) ? 1 : 0, hash,
                       login, positionId));
}

bool CRT_OteMidStopTarget(const long type, const double midpoint,
                          const double tickSize, const int digits,
                          const double currentStop, double &target)
{
   target = 0.0;
   if((type != POSITION_TYPE_BUY && type != POSITION_TYPE_SELL) ||
      !MathIsValidNumber(midpoint) || !MathIsValidNumber(tickSize) ||
      midpoint <= 0.0 || tickSize <= 0.0)
      return(false);
   target = NormalizeDouble((type == POSITION_TYPE_BUY
      ? MathCeil(midpoint / tickSize - 1e-10)
      : MathFloor(midpoint / tickSize + 1e-10)) * tickSize, digits);
   if(target <= 0.0)
      return(false);
   return(type == POSITION_TYPE_BUY
      ? currentStop <= 0.0 || currentStop < target
      : currentStop <= 0.0 || currentStop > target);
}

bool CRT_OteSaveMidStop(const ulong positionId, const double midpoint)
{
   if(!MathIsValidNumber(midpoint) || midpoint <= 0.0)
      return(false);
   const string key = CRT_OteMidStopKey(positionId);
   if(key == "")
      return(false);
   double saved = 0.0;
   if(GlobalVariableGet(key, saved))
   {
      if(saved == midpoint)
         return(true);
      PrintFormat("CRT midpoint stop: conflicting midpoint for position #%I64u",
                  positionId);
      return(false);
   }
   ResetLastError();
   if(GlobalVariableSet(key, midpoint) == 0)
   {
      PrintFormat("CRT midpoint stop: cannot persist position #%I64u, error=%d",
                  positionId, GetLastError());
      return(false);
   }
   GlobalVariablesFlush();
   return(true);
}

void CRT_OteRetryMidStop(const ulong ticket, CTrade &trade)
{
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return;
   const ulong positionId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   const string key = CRT_OteMidStopKey(positionId);
   double midpoint = 0.0;
   if(key == "" || !GlobalVariableGet(key, midpoint))
      return;
   const string symbol = PositionGetString(POSITION_SYMBOL);
   const long type = PositionGetInteger(POSITION_TYPE);
   const double currentStop = PositionGetDouble(POSITION_SL);
   const double tp = PositionGetDouble(POSITION_TP);
   const double tick = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   const int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double target = 0.0;
   if(!CRT_OteMidStopTarget(type, midpoint, tick, digits, currentStop, target))
      return;
   const double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   const double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   const long stops = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   const long freeze = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   const double minimumDistance = MathMax(stops, freeze) * point;
   if(bid <= 0.0 || ask <= 0.0 || point <= 0.0 ||
      (type == POSITION_TYPE_BUY && target >= bid - minimumDistance) ||
      (type == POSITION_TYPE_SELL && target <= ask + minimumDistance))
      return;
   trade.SetTypeFillingBySymbol(symbol);
   const bool modified = trade.PositionModify(ticket, target, tp);
   const uint retcode = trade.ResultRetcode();
   if(!modified || (retcode != TRADE_RETCODE_DONE &&
                    retcode != TRADE_RETCODE_NO_CHANGES))
      PrintFormat("CRT midpoint stop: modify failed ticket #%I64u: %u %s",
                  ticket, retcode, trade.ResultRetcodeDescription());
}

#endif
