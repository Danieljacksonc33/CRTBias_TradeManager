#ifndef CRT_OTE_RISK_MQH
#define CRT_OTE_RISK_MQH

bool CRT_OteMidRrQualified(const bool isBuy, const double entry,
                           const double stop, const double midpoint)
{
   if(!MathIsValidNumber(entry) || !MathIsValidNumber(stop) ||
      !MathIsValidNumber(midpoint) ||
      entry <= 0.0 || stop <= 0.0 || midpoint <= 0.0)
      return(false);
   if(isBuy ? (stop >= entry || midpoint <= entry)
            : (stop <= entry || midpoint >= entry))
      return(false);
   const double risk = MathAbs(entry - stop);
   const double reward = MathAbs(midpoint - entry);
   const double scale = MathMax(MathAbs(entry), MathMax(MathAbs(stop), MathAbs(midpoint)));
   const double rounding = 4.0 * DBL_EPSILON * scale;
   if(risk <= 16.0 * rounding)
      return(false);
   return(reward + rounding >= 2.0 * risk);
}

bool CRT_OteBothMidRrQualified(const bool isBuy, const double ote1,
                               const double ote2, const double stop,
                               const double midpoint)
{
   return(CRT_OteMidRrQualified(isBuy, ote1, stop, midpoint) &&
          CRT_OteMidRrQualified(isBuy, ote2, stop, midpoint));
}

void CRT_OteRecordActualFill(const bool isBuy, const double entry,
                             const double stop, const double midpoint,
                             bool &checked, bool &qualified, double &reference)
{
   reference = entry;
   checked = true;
   qualified = CRT_OteMidRrQualified(isBuy, entry, stop, midpoint);
}

#endif
