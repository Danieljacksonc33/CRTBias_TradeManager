#ifndef CRT_OTE_FRESH_MQH
#define CRT_OTE_FRESH_MQH

datetime CRT_OteSweeperExpectedClose(const datetime opened, const ENUM_TIMEFRAMES tf)
{
   if(opened <= 0)
      return(0);
   if(tf == PERIOD_MN1)
   {
      MqlDateTime parts;
      if(!TimeToStruct(opened, parts))
         return(0);
      parts.mon++;
      if(parts.mon > 12)
      {
         parts.mon = 1;
         parts.year++;
      }
      parts.day = 1;
      return(StructToTime(parts));
   }
   const int seconds = PeriodSeconds(tf);
   return(seconds > 0 ? opened + (datetime)seconds : 0);
}

// Permit only the closing second and the following second for the first scan.
bool CRT_OteFreshSweeper(const datetime opened, const datetime closed,
                         const datetime started, const datetime now,
                         const datetime quoteTime, const datetime lastClosedBar)
{
   return(opened > 0 && closed > opened && started > 0 && closed > started &&
          now >= closed && now - closed <= 1 &&
          quoteTime >= closed && quoteTime <= now && lastClosedBar == opened);
}

#endif
