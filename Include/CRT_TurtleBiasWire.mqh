//+------------------------------------------------------------------+
//| CRT_TurtleBiasWire.mqh — Turtle Bias/Ret Bias copy wired to CRT  |
//| Turtle originals untouched. Logic lives in TurtleBiasCopy/.      |
//+------------------------------------------------------------------+
#ifndef CRT_TURTLE_BIAS_WIRE_MQH
#define CRT_TURTLE_BIAS_WIRE_MQH

#include "TurtleBiasCopy/TurtleTypes.mqh"
#include "TurtleBiasCopy/TurtleBiasEngine.mqh"

#define CRT_TB_BG  "CRT_TB_BG"
#define CRT_TB_N1  "CRT_TB_N1"
#define CRT_TB_V1  "CRT_TB_V1"
#define CRT_TB_N2  "CRT_TB_N2"
#define CRT_TB_V2  "CRT_TB_V2"
#define CRT_TB_N3  "CRT_TB_N3"
#define CRT_TB_V3  "CRT_TB_V3"
#define CRT_TB_N_TK "CRT_TB_N_TK"
#define CRT_TB_V_TK "CRT_TB_V_TK"
#define CRT_TB_SEP "CRT_TB_SEP"
#define CRT_TB_N4  "CRT_TB_N4"
#define CRT_TB_V4  "CRT_TB_V4"
#define CRT_TB_N5  "CRT_TB_N5"
#define CRT_TB_V5  "CRT_TB_V5"
#define CRT_TB_N6  "CRT_TB_N6"
#define CRT_TB_V6  "CRT_TB_V6"
#define CRT_TB_N7  "CRT_TB_N7"
#define CRT_TB_V7  "CRT_TB_V7"

class CCRTTurtleBias
{
private:
   CTurtleBiasEngine m_eng;
   STurtleContext    m_ctx;
   ENUM_TIMEFRAMES   m_tf;
   bool              m_inited;

   string Word(const int side) const
   {
      if(side > 0)
         return("Bullish");
      if(side < 0)
         return("Bearish");
      return("Waiting");
   }

   color ColorOf(const int side) const
   {
      if(side > 0)
         return(C'80,220,150');
      if(side < 0)
         return(C'255,100,115');
      return(C'232,238,248');
   }

   int BiasSide() const
   {
      if(m_ctx.bias == TURTLE_BIAS_BUY)
         return(1);
      if(m_ctx.bias == TURTLE_BIAS_SELL)
         return(-1);
      return(0);
   }

   int RetSide() const
   {
      if(m_ctx.retKind == TURTLE_KIND_RET_BULL)
         return(1);
      if(m_ctx.retKind == TURTLE_KIND_RET_BEAR)
         return(-1);
      return(0);
   }

   string BiasTfShort(const ENUM_TIMEFRAMES tf) const
   {
      const ENUM_TIMEFRAMES t = TurtleBiasTfNormalize(tf);
      if(t == PERIOD_MN1)
         return("MN");
      if(t == PERIOD_D1)
         return("D");
      return("W");
   }

   void EnsureLabel(const string name) const
   {
      if(ObjectFind(0, name) < 0)
      {
         ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      }
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_ZORDER, 20);
   }

   void PlaceLabel(const string name, const int x, const int y,
                   const color clr, const string text) const
   {
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
   }

   void DrawPanel()
   {
      // One dark card. Risk rows = single full lines (no stacked name/value collide).
      const int xRight = 10;
      const int yTop   = 78;
      const int width  = 210;
      const int row    = 28;   // fixed pitch — keeps every line clear
      const int height = 16 + row * 9 + 16; // 9 rows + padding
      const color nameClr = C'210,218,232';
      const color muteClr = C'120,132,150';
      const color mintClr = C'80,235,190';
      const color cyanClr = C'70,190,255';
      const color softClr = C'235,242,255';
      const color takeOn  = C'80,220,150';
      const color takeOff = C'255,100,115';

      if(ObjectFind(0, CRT_TB_BG) < 0)
      {
         ObjectCreate(0, CRT_TB_BG, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, CRT_TB_BG, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
         ObjectSetInteger(0, CRT_TB_BG, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, CRT_TB_BG, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, CRT_TB_BG, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      }
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_XDISTANCE, xRight);
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_YDISTANCE, yTop);
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_XSIZE, width);
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_YSIZE, height);
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_BGCOLOR, C'12,16,24');
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_COLOR, C'40,170,160');
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_BACK, false);
      ObjectSetInteger(0, CRT_TB_BG, OBJPROP_ZORDER, 10);

      const int nameX = xRight + 118;
      const int valX  = xRight + 10;
      const int biasSide = BiasSide();
      const int retSide  = RetSide();
      int y = yTop + 12;

      EnsureLabel(CRT_TB_N1);
      PlaceLabel(CRT_TB_N1, nameX, y, nameClr, "Bias");
      EnsureLabel(CRT_TB_V1);
      PlaceLabel(CRT_TB_V1, valX, y, ColorOf(biasSide), Word(biasSide));
      y += row;

      EnsureLabel(CRT_TB_N2);
      PlaceLabel(CRT_TB_N2, nameX, y, nameClr, "Ret Bias");
      EnsureLabel(CRT_TB_V2);
      PlaceLabel(CRT_TB_V2, valX, y, ColorOf(retSide), Word(retSide));
      y += row;

      EnsureLabel(CRT_TB_N3);
      PlaceLabel(CRT_TB_N3, nameX, y, nameClr, "TF");
      EnsureLabel(CRT_TB_V3);
      PlaceLabel(CRT_TB_V3, valX, y, cyanClr, BiasTfShort(m_ctx.biasTf));
      y += row;

      EnsureLabel(CRT_TB_N_TK);
      PlaceLabel(CRT_TB_N_TK, nameX, y, nameClr, "Take");
      EnsureLabel(CRT_TB_V_TK);
      PlaceLabel(CRT_TB_V_TK, valX, y,
                (InpTakeTrades ? takeOn : takeOff),
                (InpTakeTrades ? "On" : "Off"));
      y += row;

      EnsureLabel(CRT_TB_SEP);
      PlaceLabel(CRT_TB_SEP, valX, y, muteClr, "· · · · · · · ·");
      // Hide old dual-column risk name labels (were colliding with values).
      ObjectDelete(0, CRT_TB_N4);
      ObjectDelete(0, CRT_TB_N5);
      ObjectDelete(0, CRT_TB_N6);
      ObjectDelete(0, CRT_TB_N7);
      ObjectDelete(0, CRT_TB_V4);
      y += row;

      SCRTDepositRisk risk;
      CRT_DepositRiskCalc(risk);

      EnsureLabel(CRT_TB_V5);
      PlaceLabel(CRT_TB_V5, valX, y, softClr,
                StringFormat("Money  $%s  %s",
                             DoubleToString(risk.initialDeposit, 0),
                             CRT_RiskBracketLabel(risk.bracket)));
      y += row;

      EnsureLabel(CRT_TB_V6);
      PlaceLabel(CRT_TB_V6, valX, y, mintClr,
                "Entry  $" + DoubleToString(risk.riskPerEntry, 0));
      y += row;

      EnsureLabel(CRT_TB_V7);
      PlaceLabel(CRT_TB_V7, valX, y, softClr,
                "Total  $" + DoubleToString(risk.totalRisk, 0));
   }

public:
   CCRTTurtleBias()
   {
      m_tf = PERIOD_W1;
      m_inited = false;
      TurtleContextClear(m_ctx);
   }

   void Init(const ENUM_TIMEFRAMES biasTf)
   {
      m_tf = TurtleBiasTfNormalize(biasTf);
      TurtleContextClear(m_ctx);
      m_ctx.symbol = _Symbol;
      m_ctx.biasTf = m_tf;
      m_eng.Init();
      m_inited = true;
   }

   void Update(const string symbol, const ENUM_TIMEFRAMES biasTf)
   {
      if(!m_inited)
         Init(biasTf);

      m_tf = TurtleBiasTfNormalize(biasTf);
      m_ctx.symbol = (symbol == "" ? _Symbol : symbol);
      m_ctx.biasTf = m_tf;
      m_eng.Update(m_ctx);
      DrawPanel();
   }

   void Delete()
   {
      m_eng.Deinit();
      ObjectDelete(0, CRT_TB_BG);
      ObjectDelete(0, CRT_TB_N1);
      ObjectDelete(0, CRT_TB_V1);
      ObjectDelete(0, CRT_TB_N2);
      ObjectDelete(0, CRT_TB_V2);
      ObjectDelete(0, CRT_TB_N3);
      ObjectDelete(0, CRT_TB_V3);
      ObjectDelete(0, CRT_TB_N_TK);
      ObjectDelete(0, CRT_TB_V_TK);
      ObjectDelete(0, CRT_TB_SEP);
      ObjectDelete(0, CRT_TB_N4);
      ObjectDelete(0, CRT_TB_V4);
      ObjectDelete(0, CRT_TB_N5);
      ObjectDelete(0, CRT_TB_V5);
      ObjectDelete(0, CRT_TB_N6);
      ObjectDelete(0, CRT_TB_V6);
      ObjectDelete(0, CRT_TB_N7);
      ObjectDelete(0, CRT_TB_V7);
      CRT_RiskDashClear(); // wipe old floating risk card leftovers
   }

   void WipeResiduals()
   {
      const int total = ObjectsTotal(0, -1, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         const string n = ObjectName(0, i, -1, -1);
         if(n != "" && StringFind(n, "CRT_TB_") == 0)
            ObjectDelete(0, n);
      }
   }

   int BiasDir() const { return(BiasSide()); }
   int RetBiasDir() const { return(RetSide()); }

   void Words(const string symbol, const ENUM_TIMEFRAMES biasTf,
              string &biasOut, string &retBiasOut)
   {
      biasOut = "Waiting";
      retBiasOut = "Waiting";
      // Same chart object names as the live engine — must stay silent or
      // Init/Update/Deinit wipe C1/DOL/sweep for the chart symbol.
      STurtleContext tmp;
      TurtleContextClear(tmp);
      tmp.symbol = symbol;
      tmp.biasTf = TurtleBiasTfNormalize(biasTf);
      CTurtleBiasEngine eng;
      eng.SetDrawVisuals(false);
      eng.Init();
      eng.Update(tmp);
      if(tmp.bias == TURTLE_BIAS_BUY)
         biasOut = "Bullish";
      else if(tmp.bias == TURTLE_BIAS_SELL)
         biasOut = "Bearish";
      if(tmp.retKind == TURTLE_KIND_RET_BULL)
         retBiasOut = "Bullish";
      else if(tmp.retKind == TURTLE_KIND_RET_BEAR)
         retBiasOut = "Bearish";
      eng.Deinit();
   }

   // Silent per-symbol Bias/Ret dirs for Take gate (+1 bull, -1 bear, 0 Waiting).
   void Dirs(const string symbol, const ENUM_TIMEFRAMES biasTf,
             int &biasDir, int &retDir)
   {
      biasDir = 0;
      retDir = 0;
      STurtleContext tmp;
      TurtleContextClear(tmp);
      tmp.symbol = symbol;
      tmp.biasTf = TurtleBiasTfNormalize(biasTf);
      CTurtleBiasEngine eng;
      eng.SetDrawVisuals(false);
      eng.Init();
      eng.Update(tmp);
      if(tmp.bias == TURTLE_BIAS_BUY)
         biasDir = 1;
      else if(tmp.bias == TURTLE_BIAS_SELL)
         biasDir = -1;
      if(tmp.retKind == TURTLE_KIND_RET_BULL)
         retDir = 1;
      else if(tmp.retKind == TURTLE_KIND_RET_BEAR)
         retDir = -1;
      eng.Deinit();
   }

   // Hard Take rule (Turtle Bias / Ret only — never CRT structure alone):
   // 1) Bias and Ret both Waiting (0) → NO take.
   // 2) Setup BUY only if Bias is bullish OR Ret Bias is bullish.
   // 3) Setup SELL only if Bias is bearish OR Ret Bias is bearish.
   // Returns false + reason when blocked.
   bool AllowsSetupSide(const string symbol, const ENUM_TIMEFRAMES biasTf,
                        const bool setupIsBuy, string &reasonOut)
   {
      reasonOut = "";
      int biasDir = 0, retDir = 0;
      Dirs(symbol, biasTf, biasDir, retDir);

      if(biasDir == 0 && retDir == 0)
      {
         reasonOut = "Bias and Ret Bias Waiting — no take";
         return(false);
      }

      const int need = setupIsBuy ? 1 : -1;
      const bool biasOk = (biasDir == need);
      const bool retOk  = (retDir == need);
      if(biasOk || retOk)
         return(true);

      reasonOut = StringFormat(
         "setup %s not in Bias(%s) or Ret Bias(%s) direction",
         (setupIsBuy ? "BUY" : "SELL"),
         Word(biasDir),
         Word(retDir));
      return(false);
   }
};

#endif
//+------------------------------------------------------------------+
