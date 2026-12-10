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

// Chart risk panel — sits below Turtle Bias/TF card (yTop 78, height 100).
#define CRT_RISK_BG   "CRT_RISK_BG"
#define CRT_RISK_TTL  "CRT_RISK_TTL"
#define CRT_RISK_L1   "CRT_RISK_L1"
#define CRT_RISK_L2   "CRT_RISK_L2"
#define CRT_RISK_L3   "CRT_RISK_L3"

void CRT_RiskDashLabel(const string name, const int x, const int y,
                       const int fontSz, const string text, const color clr)
{
   if(ObjectFind(0, name) < 0)
   {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   }
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 20);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSz);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
}

void CRT_RiskDashClear()
{
   ObjectDelete(0, CRT_RISK_BG);
   ObjectDelete(0, CRT_RISK_TTL);
   ObjectDelete(0, CRT_RISK_L1);
   ObjectDelete(0, CRT_RISK_L2);
   ObjectDelete(0, CRT_RISK_L3);
   ObjectDelete(0, "CRT_ZZ_N4");
   ObjectDelete(0, "CRT_ZZ_N5");
}

// Risk rows now live on the Turtle Bias dark card (below TF).
// Keep this as a cleanup hook so old floating CRT_RISK_* junk is wiped.
void CRT_RiskDashUpdate()
{
   CRT_RiskDashClear();
}

#endif
