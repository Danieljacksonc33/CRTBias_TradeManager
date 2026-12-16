#ifndef CRT_JOURNAL_LEG_MATH_MQH
#define CRT_JOURNAL_LEG_MATH_MQH

// Inputs must come from the complete broker deal history for one leg, not
// the chart's virtual retest or target prices. Different initial stops cannot
// be reduced to one entry-to-stop risk without losing information.
struct SCRTJournalLeg
{
   double entryVolume;
   double entryValue;
   double exitVolume;
   double exitValue;
   double initialStop;
   int    direction;             // +1 buy, -1 sell
   bool   invalid;
};

void CRT_JournalLegInit(SCRTJournalLeg &leg)
{
   leg.entryVolume = 0.0;
   leg.entryValue = 0.0;
   leg.exitVolume = 0.0;
   leg.exitValue = 0.0;
   leg.initialStop = 0.0;
   leg.direction = 0;
   leg.invalid = false;
}

void CRT_JournalLegEntry(SCRTJournalLeg &leg, const double price,
                         const double volume, const double initialStop,
                         const int direction)
{
   if(!MathIsValidNumber(price) || !MathIsValidNumber(volume) ||
      !MathIsValidNumber(initialStop) ||
      price <= 0.0 || volume <= 0.0 || initialStop <= 0.0 ||
      (direction != 1 && direction != -1) ||
      (leg.direction != 0 && leg.direction != direction) ||
      (leg.initialStop > 0.0 && leg.initialStop != initialStop))
   {
      leg.invalid = true;
      return;
   }
   leg.direction = direction;
   leg.initialStop = initialStop;
   leg.entryVolume += volume;
   leg.entryValue += price * volume;
   if(!MathIsValidNumber(leg.entryVolume) || !MathIsValidNumber(leg.entryValue))
      leg.invalid = true;
}

void CRT_JournalLegExit(SCRTJournalLeg &leg, const double price,
                        const double volume)
{
   if(!MathIsValidNumber(price) || !MathIsValidNumber(volume) ||
      price <= 0.0 || volume <= 0.0)
   {
      leg.invalid = true;
      return;
   }
   leg.exitVolume += volume;
   leg.exitValue += price * volume;
   if(!MathIsValidNumber(leg.exitVolume) || !MathIsValidNumber(leg.exitValue))
      leg.invalid = true;
}

bool CRT_JournalLegResult(const SCRTJournalLeg &leg, const bool positionOpen,
                          double &rr)
{
   rr = 0.0;
   if(leg.invalid || positionOpen || leg.entryVolume <= 0.0 ||
      leg.exitVolume <= 0.0 || leg.initialStop <= 0.0 ||
      (leg.direction != 1 && leg.direction != -1))
      return(false);
   const double tolerance = MathMax(1e-10, leg.entryVolume * 1e-8);
   if(MathAbs(leg.entryVolume - leg.exitVolume) > tolerance)
      return(false);
   const double entry = leg.entryValue / leg.entryVolume;
   const double exit = leg.exitValue / leg.exitVolume;
   const double risk = leg.direction * (entry - leg.initialStop);
   if(risk <= 0.0)
      return(false);
   rr = leg.direction * (exit - entry) / risk;
   return(MathIsValidNumber(rr));
}

#endif
