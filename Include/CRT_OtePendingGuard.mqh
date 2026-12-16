#ifndef CRT_OTE_PENDING_GUARD_MQH
#define CRT_OTE_PENDING_GUARD_MQH

#include "CRT_OteGate.mqh"

bool CRT_OteLimitHistoryBlocks(const long orderMagic, const string orderSymbol,
                               const long type, const string comment,
                               const long magic, const string symbol,
                               const ENUM_TIMEFRAMES tf, const datetime confirmation,
                               const string requestedLeg)
{
   if(orderMagic != magic || orderSymbol != symbol ||
      (type != ORDER_TYPE_BUY_LIMIT && type != ORDER_TYPE_SELL_LIMIT))
      return(false);
   string leg;
   ENUM_TIMEFRAMES orderTf;
   datetime orderTime;
   if(!CRT_OteGateParseSetupComment(comment, leg, orderTf, orderTime))
      return(true);
   return(leg == requestedLeg && orderTf == tf && orderTime == confirmation);
}

class CCRT_OtePendingGuard
{
private:
   ulong m_tickets[128];
   ulong m_attempts[128];
   int m_next;
   ulong m_lastScan;
   bool m_scanned;

   bool CanCancel(const ulong ticket, const ulong now)
   {
      for(int i = 0; i < 128; i++)
         if(m_tickets[i] == ticket)
         {
            if(now >= m_attempts[i] && now - m_attempts[i] < 1000)
               return(false);
            m_attempts[i] = now;
            return(true);
         }
      m_tickets[m_next] = ticket;
      m_attempts[m_next] = now;
      m_next = (m_next + 1) % 128;
      return(true);
   }

   bool HasParent(const string symbol, const long magic, const long orderType,
                  const ENUM_TIMEFRAMES tf, const datetime confirmation,
                  bool &known) const
   {
      known = false;
      const string expected = CRT_OteGateComment("CRT OTE2", tf, confirmation);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = PositionGetTicket(i);
         long heldMagic = 0, type = 0;
         string heldSymbol = "", comment = "";
         if(ticket == 0 || !PositionSelectByTicket(ticket) ||
            !PositionGetInteger(POSITION_MAGIC, heldMagic) ||
            !PositionGetInteger(POSITION_TYPE, type) ||
            !PositionGetString(POSITION_SYMBOL, heldSymbol) ||
            !PositionGetString(POSITION_COMMENT, comment))
            return(false);
         if(heldMagic == magic && heldSymbol == symbol &&
            type == (orderType == ORDER_TYPE_BUY_LIMIT ? POSITION_TYPE_BUY : POSITION_TYPE_SELL) &&
            CRT_OteGateCommentMatches(comment, expected))
         {
            known = true;
            return(true);
         }
      }
      known = true;
      return(false);
   }

public:
   bool HasOte2(const string symbol, const long magic, const bool isBuy,
                const ENUM_TIMEFRAMES tf, const datetime confirmation) const
   {
      bool known = false;
      return(HasParent(symbol, magic, isBuy ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT,
                       tf, confirmation, known));
   }

   CCRT_OtePendingGuard()
   {
      ArrayInitialize(m_tickets, 0);
      ArrayInitialize(m_attempts, 0);
      m_next = 0;
      m_lastScan = 0;
      m_scanned = false;
   }

   void Scan(const long magic, const bool force = false)
   {
      const ulong now = GetTickCount64();
      if(!force && m_scanned && now >= m_lastScan && now - m_lastScan < 1000)
         return;
      m_lastScan = now;
      m_scanned = true;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         const ulong ticket = OrderGetTicket(i);
         long heldMagic = 0, type = 0;
         string symbol = "", comment = "";
         if(ticket == 0 || !OrderSelect(ticket) ||
            !OrderGetInteger(ORDER_MAGIC, heldMagic) ||
            !OrderGetInteger(ORDER_TYPE, type) ||
            !OrderGetString(ORDER_SYMBOL, symbol) ||
            !OrderGetString(ORDER_COMMENT, comment))
            continue;
         if(heldMagic != magic || symbol == "" ||
            (type != ORDER_TYPE_BUY_LIMIT && type != ORDER_TYPE_SELL_LIMIT))
            continue;

         string leg;
         ENUM_TIMEFRAMES tf;
         datetime confirmation;
         const bool identified = CRT_OteGateParseSetupComment(comment, leg, tf, confirmation);
         if(identified && leg != "CRT OTE")
            continue;
         bool known = false;
         if(identified && HasParent(symbol, magic, type, tf, confirmation, known))
            continue;

         // The order can fill or expire between this scan and the server's removal.
         if(!OrderSelect(ticket))
            continue;
         long checkMagic = 0, checkType = 0;
         string checkSymbol = "", checkComment = "";
         if(!OrderGetInteger(ORDER_MAGIC, checkMagic) ||
            !OrderGetInteger(ORDER_TYPE, checkType) ||
            !OrderGetString(ORDER_SYMBOL, checkSymbol) ||
            !OrderGetString(ORDER_COMMENT, checkComment) ||
            checkMagic != heldMagic || checkType != type ||
            checkSymbol != symbol || checkComment != comment || !CanCancel(ticket, now))
            continue;

         MqlTradeRequest request = {};
         MqlTradeResult result = {};
         request.action = TRADE_ACTION_REMOVE;
         request.order = ticket;
         request.symbol = symbol;
         request.magic = magic;
         const bool sent = OrderSend(request, result);
         PrintFormat("CRT OTE1 pending #%I64u %s: cancel requested (%s), sent=%d ret=%u. Fill/expiry can race cancellation; gate stays fenced until broker reconciliation.",
                     ticket, symbol, !identified ? "unrecognized setup" :
                     (!known ? "parent state uncertain" : "OTE2 closed"),
                     (int)sent, result.retcode);
      }
   }
};

#endif
