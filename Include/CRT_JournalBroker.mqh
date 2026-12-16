#ifndef CRT_JOURNAL_BROKER_MQH
#define CRT_JOURNAL_BROKER_MQH

#include "CRT_JournalLegMath.mqh"

#define CRT_JOURNAL_POSITIONS_MAX 64

struct SCRTJournalSnapshot
{
   SCRTJournalLeg leg[2];
   bool activated[2];
   bool running[2];
   bool pending;
   bool historyReady;
   bool ambiguous;
   datetime lastExitTime;
   ulong entryOrder[2];
   ulong positionId[2];
   int entryDirection[2];
   double filledVolume[2];
   double filledValue[2];
};

struct SCRTJournalPosition
{
   ulong id;
   int leg;
};

bool CRT_JournalAccountIdentity(long &login, string &server)
{
   login = AccountInfoInteger(ACCOUNT_LOGIN);
   server = AccountInfoString(ACCOUNT_SERVER);
   if((bool)MQLInfoInteger(MQL_TESTER))
   {
      if(login <= 0) login = 1;
      if(server == "") server = "StrategyTester";
   }
   return(login > 0 && server != "");
}

string CRT_JournalAccountKey()
{
   long login = 0;
   string server = "";
   if(!CRT_JournalAccountIdentity(login, server))
      return("");
   const string value = IntegerToString(login) + "|" + server;
   uint a = 2166136261, b = 5381;
   for(int i = 0; i < StringLen(value); i++)
   {
      const uint c = (uint)StringGetCharacter(value, i);
      a = (a ^ c) * 16777619;
      b = b * 33 + c;
   }
   return(StringFormat("%08X%08X", a, b));
}

string CRT_JournalHex(const string value)
{
   string encoded = "";
   for(int i = 0; i < StringLen(value); i++)
      encoded += StringFormat("%04X", (uint)StringGetCharacter(value, i));
   return(encoded);
}

bool CRT_JournalUnhex(const string encoded, string &value)
{
   value = "";
   if(encoded == "" || StringLen(encoded) % 4 != 0)
      return(false);
   for(int i = 0; i < StringLen(encoded); i += 4)
   {
      int number = 0;
      for(int j = 0; j < 4; j++)
      {
         const ushort c = StringGetCharacter(encoded, i + j);
         const int digit = c >= '0' && c <= '9' ? c - '0' :
                           (c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1);
         if(digit < 0)
            return(false);
         number = number * 16 + digit;
      }
      if(number == 0)
         return(false);
      value += ShortToString((ushort)number);
   }
   return(true);
}

string CRT_JournalMarkerAccount(const string comment, int &mask, string &symbol)
{
   mask = 0;
   symbol = "";
   string prefix = " [CRT-BROKER-v2:";
   int at = StringFind(comment, prefix);
   if(at < 0)
   {
      prefix = " [CRT-BROKER-v1:";
      at = StringFind(comment, prefix);
   }
   if(at < 0)
      return("");
   const int start = at + StringLen(prefix);
   if(StringLen(comment) < start + 19 ||
      StringSubstr(comment, start + 16, 1) != ":" ||
      StringSubstr(comment, start + 18, 1) != ":")
      return("");
   const string savedMask = StringSubstr(comment, start + 17, 1);
   if(savedMask != "0" && savedMask != "1" && savedMask != "2" && savedMask != "3")
      return("");
   const int symbolStart = start + 19;
   const int symbolEnd = StringFind(comment, ":", symbolStart);
   if(symbolEnd < symbolStart ||
      !CRT_JournalUnhex(StringSubstr(comment, symbolStart, symbolEnd - symbolStart), symbol))
      return("");
   mask = (int)StringToInteger(savedMask);
   return(StringSubstr(comment, start, 16));
}

bool CRT_JournalMarkerEvidence(const string comment, const int mask,
                               ulong &pos1, ulong &order1, ulong &pos2, ulong &order2)
{
   pos1 = 0; order1 = 0; pos2 = 0; order2 = 0;
   const string prefix = " [CRT-BROKER-v2:";
   const int at = StringFind(comment, prefix);
   if(at < 0)
      return(mask == 0);
   const int symbolStart = at + StringLen(prefix) + 19;
   const int symbolEnd = StringFind(comment, ":", symbolStart);
   if(symbolEnd < 0)
      return(false);
   string fields[];
   if(StringSplit(StringSubstr(comment, symbolEnd + 1), ':', fields) < 6 ||
      fields[0] != "1")
      return(false);
   pos1 = (ulong)StringToInteger(fields[1]);
   order1 = (ulong)StringToInteger(fields[2]);
   pos2 = (ulong)StringToInteger(fields[3]);
   order2 = (ulong)StringToInteger(fields[4]);
   if(fields[1] != IntegerToString((long)pos1) || fields[2] != IntegerToString((long)order1) ||
      fields[3] != IntegerToString((long)pos2) || fields[4] != IntegerToString((long)order2))
      return(false);
   return(((mask & 1) == 0 || pos1 != 0) && ((mask & 2) == 0 || pos2 != 0));
}

string CRT_JournalCommentBase(const string comment)
{
   int at = StringFind(comment, " [CRT-BROKER-v2:");
   if(at < 0)
      at = StringFind(comment, " [CRT-BROKER-v1:");
   return(at < 0 ? comment : StringSubstr(comment, 0, at));
}

int CRT_JournalTf(const string tf)
{
   if(tf == "MN") return(PERIOD_MN1);
   if(tf == "W") return(PERIOD_W1);
   if(tf == "D") return(PERIOD_D1);
   if(tf == "12hr") return(PERIOD_H12);
   if(tf == "8hr") return(PERIOD_H8);
   if(tf == "6hr") return(PERIOD_H6);
   if(tf == "4hr") return(PERIOD_H4);
   if(tf == "3hr") return(PERIOD_H3);
   if(tf == "2hr") return(PERIOD_H2);
   if(tf == "1hr") return(PERIOD_H1);
   if(tf == "30m") return(PERIOD_M30);
   if(tf == "15m") return(PERIOD_M15);
   if(tf == "5m") return(PERIOD_M5);
   if(tf == "3m") return(PERIOD_M3);
   if(tf == "1m") return(PERIOD_M1);
   return(0);
}

// Parse from the right: broker symbols themselves may contain underscores.
bool CRT_JournalIdentity(const string id, string &pair, int &tf, datetime &time)
{
   int last = -1, previous = -1;
   for(int i = 0; i < StringLen(id); i++)
      if(StringGetCharacter(id, i) == '_')
      {
         previous = last;
         last = i;
      }
   if(previous <= 0 || last <= previous + 1)
      return(false);
   pair = StringSubstr(id, 0, previous);
   tf = CRT_JournalTf(StringSubstr(id, previous + 1, last - previous - 1));
   const string stamp = StringSubstr(id, last + 1);
   time = (datetime)StringToInteger(stamp);
   return(tf != 0 && time > 0 && stamp == IntegerToString((long)time));
}

int CRT_JournalCommentLeg(const string comment, const int tf, const datetime time)
{
   const string suffix = "|" + IntegerToString(tf) + "|" + IntegerToString((long)time);
   const string first = "CRT OTE" + suffix;
   const string second = "CRT OTE2" + suffix;
   string expected = first;
   int leg = 0;
   if(StringFind(comment, second) == 0)
   {
      expected = second;
      leg = 1;
   }
   if(StringFind(comment, expected) != 0)
      return(-1);
   if(StringLen(comment) > StringLen(expected))
   {
      const ushort c = StringGetCharacter(comment, StringLen(expected));
      if(c != ' ' && c != '[')
         return(-1);
   }
   return(leg);
}

bool CRT_JournalCommentOtherSetup(const string comment, const int tf, const datetime time)
{
   const int first = StringFind(comment, "|");
   const int second = first < 0 ? -1 : StringFind(comment, "|", first + 1);
   if(first < 0 || second <= first + 1)
      return(false);
   int end = second + 1;
   while(end < StringLen(comment))
   {
      const ushort c = StringGetCharacter(comment, end);
      if(c < '0' || c > '9') break;
      end++;
   }
   if(end == second + 1)
      return(false);
   const string tfText = StringSubstr(comment, first + 1, second - first - 1);
   const string timeText = StringSubstr(comment, second + 1, end - second - 1);
   const int otherTf = (int)StringToInteger(tfText);
   const datetime otherTime = (datetime)StringToInteger(timeText);
   if(otherTf <= 0 || otherTime <= 0 ||
      tfText != IntegerToString(otherTf) || timeText != IntegerToString((long)otherTime))
      return(false);
   return((otherTf != tf || otherTime != time) &&
          CRT_JournalCommentLeg(comment, otherTf, otherTime) >= 0);
}

int CRT_JournalFindPosition(SCRTJournalPosition &positions[], const int count, const ulong id)
{
   for(int i = 0; i < count; i++)
      if(positions[i].id == id)
         return(i);
   return(-1);
}

void CRT_JournalAddPosition(SCRTJournalPosition &positions[], int &count,
                            const ulong id, const int leg, SCRTJournalSnapshot &s)
{
   if(id == 0)
   {
      s.ambiguous = true;
      return;
   }
   if(s.positionId[leg] != 0 && s.positionId[leg] != id)
      s.ambiguous = true;
   s.positionId[leg] = id;
   const int at = CRT_JournalFindPosition(positions, count, id);
   if(at >= 0)
   {
      if(positions[at].leg != leg)
         s.ambiguous = true;
      return;
   }
   if(count >= CRT_JOURNAL_POSITIONS_MAX)
   {
      s.ambiguous = true;
      return;
   }
   for(int i = 0; i < count; i++)
      if(positions[i].leg == leg)
         s.ambiguous = true;
   positions[count].id = id;
   positions[count].leg = leg;
   count++;
}

void CRT_JournalSnapshotInit(SCRTJournalSnapshot &s)
{
   for(int i = 0; i < 2; i++)
   {
      CRT_JournalLegInit(s.leg[i]);
      s.activated[i] = false;
      s.running[i] = false;
      s.entryOrder[i] = 0;
      s.positionId[i] = 0;
      s.entryDirection[i] = 0;
      s.filledVolume[i] = 0.0;
      s.filledValue[i] = 0.0;
   }
   s.pending = false;
   s.historyReady = false;
   s.ambiguous = false;
   s.lastExitTime = 0;
}

// Reads account history only. It never uses the virtual entry or chart prices.
void CRT_JournalInspect(const string symbol, const int tf, const datetime time,
                        const long magic, SCRTJournalSnapshot &s)
{
   CRT_JournalSnapshotInit(s);
   if(!MQLInfoInteger(MQL_TESTER) && !TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      s.ambiguous = true;
      return;
   }
   SCRTJournalPosition positions[CRT_JOURNAL_POSITIONS_MAX];
   int count = 0;
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      s.ambiguous = true;

   for(int i = 0; i < PositionsTotal(); i++)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
      {
         s.ambiguous = true;
         continue;
      }
      if(PositionGetString(POSITION_SYMBOL) != symbol)
         continue;
      const long positionMagic = PositionGetInteger(POSITION_MAGIC);
      const string positionComment = PositionGetString(POSITION_COMMENT);
      if(positionMagic != magic)
      {
         if((positionMagic == 880011 || positionMagic == 880013) &&
            !CRT_JournalCommentOtherSetup(positionComment, tf, time))
            s.ambiguous = true;
         continue;
      }
      const int leg = CRT_JournalCommentLeg(positionComment, tf, time);
      if(leg < 0)
      {
         if(!CRT_JournalCommentOtherSetup(positionComment, tf, time))
            s.ambiguous = true;
         continue;
      }
      s.activated[leg] = true;
      s.running[leg] = true;
      CRT_JournalAddPosition(positions, count,
                             (ulong)PositionGetInteger(POSITION_IDENTIFIER), leg, s);
   }
   for(int i = 0; i < OrdersTotal(); i++)
   {
      const ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
      {
         s.ambiguous = true;
         continue;
      }
      if(OrderGetString(ORDER_SYMBOL) == symbol)
      {
         const long orderMagic = OrderGetInteger(ORDER_MAGIC);
         const string comment = OrderGetString(ORDER_COMMENT);
         if(orderMagic != magic)
         {
            if((orderMagic == 880011 || orderMagic == 880013) &&
               !CRT_JournalCommentOtherSetup(comment, tf, time))
               s.ambiguous = true;
         }
         else if(CRT_JournalCommentLeg(comment, tf, time) >= 0)
            s.pending = true;
         else if(!CRT_JournalCommentOtherSetup(comment, tf, time))
            s.ambiguous = true;
      }
   }

   if(!HistorySelect(time, TimeCurrent() + 60))
      return;
   s.historyReady = true;
   const int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
      {
         s.historyReady = false;
         return;
      }
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != symbol ||
         HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN)
         continue;
      const long dealMagic = HistoryDealGetInteger(deal, DEAL_MAGIC);
      const ulong order = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
      const string orderComment = HistoryOrderGetString(order, ORDER_COMMENT);
      if(dealMagic != magic)
      {
         if((dealMagic == 880011 || dealMagic == 880013) &&
            !CRT_JournalCommentOtherSetup(orderComment, tf, time))
            s.ambiguous = true;
         continue;
      }
      int leg = CRT_JournalCommentLeg(orderComment, tf, time);
      if(leg < 0)
      {
         leg = CRT_JournalCommentLeg(HistoryDealGetString(deal, DEAL_COMMENT), tf, time);
         if(leg < 0)
         {
            if(!CRT_JournalCommentOtherSetup(orderComment, tf, time) &&
               !CRT_JournalCommentOtherSetup(HistoryDealGetString(deal, DEAL_COMMENT), tf, time))
               s.ambiguous = true;
            continue;
         }
         s.ambiguous = true;
      }
      s.activated[leg] = true;
      if(s.entryOrder[leg] != 0 && s.entryOrder[leg] != order)
         s.ambiguous = true;
      s.entryOrder[leg] = order;
      const ulong position = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      CRT_JournalAddPosition(positions, count, position, leg, s);
      const long type = HistoryDealGetInteger(deal, DEAL_TYPE);
      const int direction = type == DEAL_TYPE_BUY ? 1 : (type == DEAL_TYPE_SELL ? -1 : 0);
      const double price = HistoryDealGetDouble(deal, DEAL_PRICE);
      const double volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
      if(direction == 0 || !MathIsValidNumber(price) || !MathIsValidNumber(volume) ||
         price <= 0.0 || volume <= 0.0 ||
         (s.entryDirection[leg] != 0 && s.entryDirection[leg] != direction))
         s.ambiguous = true;
      else
      {
         s.entryDirection[leg] = direction;
         s.filledVolume[leg] += volume;
         s.filledValue[leg] += price * volume;
         if(!MathIsValidNumber(s.filledVolume[leg]) || !MathIsValidNumber(s.filledValue[leg]))
            s.ambiguous = true;
      }
      const double sl = HistoryOrderGetDouble(order, ORDER_SL);
      if(order == 0 || HistoryOrderGetInteger(order, ORDER_MAGIC) != magic ||
         HistoryOrderGetString(order, ORDER_SYMBOL) != symbol)
         s.ambiguous = true;
      CRT_JournalLegEntry(s.leg[leg], price, volume, sl, direction);
   }

   // Position identifiers, not close-deal magic or comments, link manual closes.
   for(int i = 0; i < deals; i++)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
      {
         s.historyReady = false;
         return;
      }
      const ulong id = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      const int at = CRT_JournalFindPosition(positions, count, id);
      if(at < 0)
         continue;
      const int leg = positions[at].leg;
      const long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != symbol)
         s.ambiguous = true;
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
      {
         const long type = HistoryDealGetInteger(deal, DEAL_TYPE);
         if(s.entryDirection[leg] == 0 ||
            (s.entryDirection[leg] == 1 && type != DEAL_TYPE_SELL) ||
            (s.entryDirection[leg] == -1 && type != DEAL_TYPE_BUY))
            s.ambiguous = true;
         CRT_JournalLegExit(s.leg[leg], HistoryDealGetDouble(deal, DEAL_PRICE),
                            HistoryDealGetDouble(deal, DEAL_VOLUME));
         const datetime exitTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         if(exitTime <= 0)
            s.ambiguous = true;
         else if(exitTime > s.lastExitTime)
            s.lastExitTime = exitTime;
      }
      else if(entry == DEAL_ENTRY_IN)
      {
         const ulong order = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
         if(HistoryDealGetInteger(deal, DEAL_MAGIC) != magic ||
            CRT_JournalCommentLeg(HistoryOrderGetString(order, ORDER_COMMENT), tf, time) != leg)
            s.ambiguous = true;
      }
      else
         s.ambiguous = true;
   }

   // An open position can have a broker-rewritten comment; its identifier is
   // sufficient once the original entry order has been identified above.
   for(int i = 0; i < PositionsTotal(); i++)
   {
      const ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
      {
         s.ambiguous = true;
         continue;
      }
      const int at = CRT_JournalFindPosition(positions, count,
                          (ulong)PositionGetInteger(POSITION_IDENTIFIER));
      if(at >= 0)
         s.running[positions[at].leg] = true;
   }
   if(s.entryDirection[0] != 0 && s.entryDirection[1] != 0 &&
      s.entryDirection[0] != s.entryDirection[1])
      s.ambiguous = true;
}

string CRT_JournalRr(const double rr)
{
   if(MathAbs(rr) < 0.005)
      return("0RR");
   string value = DoubleToString(rr, 2);
   while(StringLen(value) > 0 && StringSubstr(value, StringLen(value) - 1) == "0")
      value = StringSubstr(value, 0, StringLen(value) - 1);
   if(StringLen(value) > 0 && StringSubstr(value, StringLen(value) - 1) == ".")
      value = StringSubstr(value, 0, StringLen(value) - 1);
   return(value + "RR");
}

// sealed must mean that no future entry request for this setup can succeed.
string CRT_JournalDescribe(const SCRTJournalSnapshot &s, const bool sealed = false)
{
   string text = "";
   if(s.running[0] && s.running[1])
      text = "OTE1 + OTE2 Running";
   else
   {
      for(int i = 0; i < 2; i++)
      {
         if(i > 0) text += "; ";
         const string name = i == 0 ? "OTE1" : "OTE2";
         if(s.running[i])
            text += name + " Running";
         else if(s.activated[i])
         {
            const double tolerance = MathMax(1e-10, s.leg[i].entryVolume * 1e-8);
            const bool closed = s.historyReady && !s.ambiguous &&
                                s.leg[i].entryVolume > 0.0 &&
                                MathAbs(s.leg[i].entryVolume - s.leg[i].exitVolume) <= tolerance;
            text += name + (closed ? " Closed" : " status unavailable");
         }
         else
            text += name + " not observed";
      }
   }
   if(s.pending)
      text += "; order pending";
   if(!s.historyReady || s.ambiguous)
      return(text + "; result unavailable (broker history or identity)");
   if(s.running[0] || s.running[1] || s.pending)
      return(text);
   string results = "";
   double total = 0.0;
   for(int i = 0; i < 2; i++)
   {
      if(!s.activated[i])
         continue;
      double rr = 0.0;
      if(!CRT_JournalLegResult(s.leg[i], false, rr))
         return(text + "; result unavailable (incomplete fills or original stop)");
      if(results != "") results += " + ";
      results += (i == 0 ? "OTE1:" : "OTE2:") + CRT_JournalRr(rr);
      total += rr;
   }
   if(results != "")
      text += "; " + results;
   if(sealed && (s.activated[0] || s.activated[1]))
      return(text + " = " + CRT_JournalRr(total));
   return(text + "; total unavailable (setup lifecycle unconfirmed)");
}

#endif
