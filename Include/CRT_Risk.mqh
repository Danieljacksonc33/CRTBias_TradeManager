//+------------------------------------------------------------------+
//| CRT_Risk.mqh — InitialDeposit three-bracket risk (strict)        |
//| Never uses account balance/equity. Manual InpInitialDeposit only.|
//| TotalRisk split equally → RiskPerEntry for Model 1A + 1B.        |
//+------------------------------------------------------------------+
#ifndef CRT_RISK_MQH
#define CRT_RISK_MQH

#ifndef INP_CRT_INITIAL_DEPOSIT_DEFINED
#define INP_CRT_INITIAL_DEPOSIT_DEFINED
// Declared in CRTBias_TradeManager.mq5 — keep single input definition there.
#endif

struct SCRTDepositRisk
{
   int    bracket;          // 1 / 2 / 3
   double initialDeposit;
   double calculationBase;
   double totalRisk;        // full risk for the setup (both legs)
   double riskPerEntry;     // TotalRisk / 2 — one Model 1 leg
};

// Strict brackets from InitialDeposit only.
void CRT_DepositRiskCalc(SCRTDepositRisk &out)
{
   out.initialDeposit = MathMax(0.0, InpInitialDeposit);
   out.bracket = 1;
   out.calculationBase = 0.0;
   out.totalRisk = 0.0;
   out.riskPerEntry = 0.0;

   if(out.initialDeposit <= 0.0)
      return;

   // BRACKET 1: below $2,000
   if(out.initialDeposit < 2000.0)
   {
      out.bracket = 1;
      out.calculationBase = out.initialDeposit;
      out.totalRisk = out.calculationBase / 20.0;
   }
   // BRACKET 2: $2,000 up to but not including $5,000
   else if(out.initialDeposit < 5000.0)
   {
      out.bracket = 2;
      out.calculationBase = out.initialDeposit * 0.10;
      out.totalRisk = out.calculationBase / 10.0;
   }
   // BRACKET 3: $5,000 or higher
   else
   {
      out.bracket = 3;
      out.calculationBase = out.initialDeposit * 0.10;
      out.totalRisk = out.calculationBase / 20.0;
   }

   out.riskPerEntry = out.totalRisk / 2.0;
}

// Total $ risk for the CRT setup (both entries combined).
double CRT_RiskMoneyTarget()
{
   SCRTDepositRisk r;
   CRT_DepositRiskCalc(r);
   return(r.totalRisk);
}

// $ risk allocated to ONE entry (Model 1A or 1B).
double CRT_RiskPerEntry()
{
   SCRTDepositRisk r;
   CRT_DepositRiskCalc(r);
   return(r.riskPerEntry);
}

string CRT_RiskBracketLabel(const int bracket)
{
   if(bracket == 1)
      return("B1");
   if(bracket == 2)
      return("B2");
   if(bracket == 3)
      return("B3");
   return("B?");
}

// Full single-line dashboard rows (avoids name/value column overlap on long strings).
string CRT_RiskDashMoneyLine()
{
   SCRTDepositRisk r;
   CRT_DepositRiskCalc(r);
   return(StringFormat("Money avail = $%.2f %s", r.initialDeposit, CRT_RiskBracketLabel(r.bracket)));
}

string CRT_RiskDashPerEntryLine()
{
   SCRTDepositRisk r;
   CRT_DepositRiskCalc(r);
   return(StringFormat("Risk/entry = $%.2f * 2 = $%.2f", r.riskPerEntry, r.totalRisk));
}

#endif
