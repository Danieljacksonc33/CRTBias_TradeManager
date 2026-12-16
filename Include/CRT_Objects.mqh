//+------------------------------------------------------------------+
//| CRT_Objects.mqh — reusable CRT Bias objects                      |
//| CCRTEngine, CCRTStop, CCRTTrail, CCRTTarget, CCRTDashboard       |
//| Included after this EA's inputs. The math stays in the modules.  |
//+------------------------------------------------------------------+
#ifndef CRT_OBJECTS_MQH
#define CRT_OBJECTS_MQH

#include "CRT_Sheet.mqh"
#include "CRT_XmlLog.mqh"
#include "CRT_Entry.mqh"
#include "CRT_News.mqh"      // Economic Calendar HIGH / red-folder
#include "CRT_TradeTime.mqh" // London / LondonBreak / NewYork windows (NY clock)
#include "CRT_ModelOne.mqh"  // Model One: London / LondonBreak / NewYork sessions
// CRT_LiqTap removed — morning pine/LiqTap work wiped; start clean.

// Stop prices. Same ladder the trade manager already uses.
class CCRTStop
{
public:
   double AtRisk(const long type, const double entry, const double risk, const double rMult)
   {
      return(CF_SlAtRisk(type, entry, risk, rMult));
   }

   bool IsBetter(const long type, const double candidate, const double current, const double point)
   {
      return(CF_IsBetterSl(type, candidate, current, point));
   }

   void Raise(const long type, const double candidate, double &targetSl,
              const double point, bool &changed)
   {
      CF_RaiseSl(type, candidate, targetSl, point, changed);
   }
};

// M2 swing trail. Arms only after the target is touched.
class CCRTTrail
{
public:
   void SetDayDir(const int dayDir)
   {
      SwingTrailSetDayDir(dayDir);
   }

   int DayDir()
   {
      return(SwingTrailDayDir());
   }

   bool Suggest(const string symbol, const long type,
                const double currentSl, const double bid, const double ask,
                const double point, double &outSl, const datetime sinceTime)
   {
      return(SwingTrailSuggestSlForPosition(symbol, type, currentSl, bid, ask, point,
                                            outSl, sinceTime));
   }

   bool ConfirmApplied(const string symbol)
   {
      return(SwingTrailConfirmApplied(symbol));
   }
};

// Broker target. Touching it is what arms the trail.
class CCRTTarget
{
public:
   bool PriceAt(const long type, const double bid, const double ask,
                const double tp, const double point)
   {
      return(CF_PriceAtTp(type, bid, ask, tp, point));
   }

   bool Arm(const ulong ticket, const int idx, const long type,
            const double sl, const double tp,
            const double bid, const double ask,
            const double point, const int digits)
   {
      return(CF_ArmAtTp(ticket, idx, type, sl, tp, bid, ask, point, digits));
   }
};

// Owns one position pass: stop ladder, then target arm, then trail.
class CCRTTrade
{
public:
   CCRTStop   Stop;
   CCRTTrail  Trail;
   CCRTTarget Target;

   void Init()
   {
      CF_MTAInit();
   }

   void Deinit()
   {
      CF_MTADeinit();
   }

   void SetCrt(const SCRTResult &r)
   {
      int side = 0;
      double h = 0.0;
      double l = 0.0;
      if(r.status == STATUS_CONFIRMED)
      {
         if(r.bias == CRT_BULLISH)
            side = 1;
         else if(r.bias == CRT_BEARISH)
            side = -1;
         h = r.crtHigh;
         l = r.crtLow;
      }
      CF_SetCrtTarget(side, h, l);
   }

   void Manage()
   {
      CF_ManagePositions();
   }
};

// CRT confirmation for one symbol, plus the watch-list scan.
class CCRTEngine
{
public:
   SCRTResult       Result;
   SCRTEngineConfig Cfg;
   string           Watch[];
   SCRTScanHit      Hits[];
   datetime         LastBar;
   ENUM_TIMEFRAMES  LastTf;
   int              ScanAt;

   CCRTEngine()
   {
      CRT_ResultClear(Result);
      LastBar = 0;
      LastTf = PERIOD_CURRENT;
      ScanAt = -1;
   }

   void LoadConfig()
   {
      Cfg.tf                      = (ENUM_TIMEFRAMES)Period();
      Cfg.maxBarsScan             = MathMax(50, KeyLevelScanBars);
      Cfg.maxCRTAgeCandles        = MathMax(0, MaxCRTAgeCandles);
      Cfg.srSwingStrength         = MathMax(1, SR_SwingStrength);
      Cfg.enableFVG               = EnableFVG;
      Cfg.enableOrderBlock        = EnableOrderBlock;
      Cfg.enableBreaker           = EnableBreakerBlock;
      Cfg.enableSR                = EnableSupportResistance;
      Cfg.enableOC                = EnableOpenClose;
      Cfg.enableATH               = EnableAllTimeHigh;
      Cfg.requireKeyBeyondExtreme = RequireKeyBeyondExtreme;
      Cfg.enableDebug             = EnableDebug;
      CRT_ApplyTolerancesForSymbol(Cfg, _Symbol, SweepTolerancePoints, KeyLevelTolerancePoints);
   }

   int BuildWatch()
   {
      ArrayResize(Watch, 0);
      ArrayResize(Hits, 0);
      return(CRT_BuildWatchList(InpUseBuiltInWatch, InpExtraPairs, Watch));
   }

   void RunChart()
   {
      CRT_RunEngine(_Symbol, Cfg, Result);
   }

   void StartScan()
   {
      ArrayResize(Hits, 0);
      ScanAt = 0;
   }

   // One short slice so a timeframe change can be drawn before the rest of the list.
   bool SliceScan(const uint budgetMs)
   {
      const int n = ArraySize(Watch);
      if(ScanAt < 0)
         return(true);
      if(n < 1)
      {
         ScanAt = -1;
         return(true);
      }
      // Abort if the chart TF changed mid-scan — caller will rebuild Cfg.
      if((ENUM_TIMEFRAMES)Period() != Cfg.tf)
      {
         ScanAt = -1;
         ArrayResize(Hits, 0);
         return(true);
      }

      const uint t0 = GetTickCount();
      while(ScanAt < n)
      {
         if((ENUM_TIMEFRAMES)Period() != Cfg.tf)
         {
            ScanAt = -1;
            ArrayResize(Hits, 0);
            return(true);
         }
         if(!CRT_ScanAppend(Watch[ScanAt], Cfg, SweepTolerancePoints, KeyLevelTolerancePoints, Hits))
            return(false);
         ScanAt++;
         if((GetTickCount() - t0) >= budgetMs)
            break;
      }

      if(ScanAt >= n)
      {
         ScanAt = -1;
         CRT_SortHits(Hits);
         return(true);
      }
      return(false);
   }

   void SyncPendings()
   {
      CRT_SyncPendingsWithBias(Cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
   }

   bool ChartTouchCleared()
   {
      if(Result.status != STATUS_CONFIRMED)
         return(false);
      return(CRT_BiasTouchClearedNow(_Symbol, LastTf, Result.bias,
                                     Result.confirmationHigh, Result.confirmationLow,
                                     Result.crtHigh, Result.crtLow,
                                     CRT_NearTargetEdge(Result.bias, Result.rangeOpen, Result.rangeClose,
                                                        Result.confirmationOpen, Result.confirmationClose,
                                                        Result.crtHigh, Result.crtLow),
                                     Cfg.sweepTolerancePrice));
   }

   bool AnyHitTouchCleared()
   {
      for(int i = 0; i < ArraySize(Hits); i++)
      {
         double pt = SymbolInfoDouble(Hits[i].symbol, SYMBOL_POINT);
         if(pt <= 0.0)
            pt = _Point;
         const double tol = (double)SweepTolerancePoints * pt;
         if(CRT_BiasTouchClearedNow(Hits[i].symbol, LastTf, Hits[i].bias,
                                    Hits[i].sweeperHigh, Hits[i].sweeperLow,
                                    Hits[i].crtHigh, Hits[i].crtLow, Hits[i].edge, tol))
            return(true);
      }
      return(false);
   }
};

// Scanner comment, bias letter, and the range lines.
class CCRTDashboard
{
public:
   void Update(const SCRTResult &chartResult, const ENUM_TIMEFRAMES tf,
               const int watchedCount, SCRTScanHit &hits[])
   {
      CRT_DashboardUpdate(chartResult, tf, watchedCount, hits,
                          InpCRTPriceLabels, InpCRTHighColor, InpCRTLowColor);
   }

   void Lines(const SCRTResult &chartResult, const ENUM_TIMEFRAMES tf)
   {
      CRT_LinesUpdate(chartResult, tf, InpCRTLinesEnable, InpCRTHighColor, InpCRTLowColor,
                      InpCRTLineWidth, InpCRTLineExtendBars);
   }

   void Clear()
   {
      CRT_DashboardClear();
   }

   void DeleteLines()
   {
      CRT_LinesDelete();
   }
};

// The EA. Creates the objects and runs them in the same order as before.
class CCRTApp
{
public:
   CCRTEngine      Engine;
   CCRTDashboard   Dash;
   CCRTTrade       Trade;
   CCRTEntry       Entry;
   CCRTTurtleBias  TurtleBias; // Turtle Bias/Ret Bias copy (originals untouched)
   CCRTTradeTime   TradeTime;  // London / LondonBreak / NewYork windows (NY time)
   CCRTModelOne    ModelOne;   // Model One: LondonSession → Break → NY

   // Wipe leftover LiqTap / morning-session objects from the chart.
   void WipeLiqTapResiduals()
   {
      const int total = ObjectsTotal(0, -1, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         const string n = ObjectName(0, i, -1, -1);
         if(n != "" && StringFind(n, "CRT_LT_") == 0)
            ObjectDelete(0, n);
      }
   }

   // Wipe leftover Zigzag Bias/Ret Bias panel objects.
   void WipeZigzagResiduals()
   {
      const int total = ObjectsTotal(0, -1, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         const string n = ObjectName(0, i, -1, -1);
         if(n != "" && StringFind(n, "CRT_ZZ_") == 0)
            ObjectDelete(0, n);
      }
   }

   // Turtle Bias copy → same hooks Entry used for Zigzag Bias/Ret Bias.
   ENUM_CRT_BIAS ZigzagPanelBias() const
   {
      const int b = TurtleBias.BiasDir();
      if(b > 0)
         return(CRT_BULLISH);
      if(b < 0)
         return(CRT_BEARISH);
      return(CRT_NONE);
   }

   ENUM_CRT_BIAS ZigzagRetBias() const
   {
      const int t = TurtleBias.RetBiasDir();
      if(t > 0)
         return(CRT_BULLISH);
      if(t < 0)
         return(CRT_BEARISH);
      return(CRT_NONE);
   }

   ENUM_CRT_BIAS ZigzagTrendBias() const { return(ZigzagPanelBias()); }

   void TurtleBiasTick()
   {
      TurtleBias.Update(_Symbol, (ENUM_TIMEFRAMES)InpTurtleBiasTf);
   }

   // On 12AM Central setup-candle close: kick watch scan (all pairs). Non-gating.
   void KickMidnightMonitorIfArmed()
   {
      if(!Entry.PollMidnightMonitorArm((ENUM_TIMEFRAMES)InpSetupLineTf))
         return;

      if(ArraySize(Engine.Watch) < 1)
         Engine.BuildWatch();

      if(ArraySize(Engine.Watch) > 0)
      {
         Engine.StartScan();
         Engine.SliceScan(50);
      }

      Print("CRT — 12AM Central setup candle closed; monitoring armed; scanning ",
            IntegerToString(ArraySize(Engine.Watch)), " pair(s)");
   }

   void FinishRefresh()
   {
      Dash.Update(Engine.Result, Engine.Cfg.tf, ArraySize(Engine.Watch), Engine.Hits);
      TurtleBiasTick();
      Engine.SyncPendings();

      if(EnableDebug)
      {
         CRT_LogResult(true, Engine.Result);
         Print("CRT scanner hits=", ArraySize(Engine.Hits), " / watched=", ArraySize(Engine.Watch));
      }
   }

   // Chart symbol only — lines + bias letter. No multi-pair scan (that blocked TF changes).
   void RefreshChartFast()
   {
      Engine.LoadConfig();
      CRT_ShowScannerPeriod(Engine.Cfg.tf);
      if((ENUM_TIMEFRAMES)Period() != Engine.Cfg.tf)
         return;

      // No CRT on H2 / H1 / lower — clear chart CRT visuals.
      if(!CRT_BiasTfAllowed(Engine.Cfg.tf))
      {
         CRT_ResultClear(Engine.Result);
         Dash.DeleteLines();
         TurtleBiasTick();
         ChartRedraw(0);
         return;
      }

      Engine.RunChart();
      if((ENUM_TIMEFRAMES)Period() != Engine.Cfg.tf)
         return;

      Dash.Lines(Engine.Result, Engine.Cfg.tf);
      TurtleBiasTick();
      ChartRedraw(0);
   }

   // New closed bar: chart first, then queue the watch scan for the timer.
   void Refresh()
   {
      RefreshChartFast();
      if((ENUM_TIMEFRAMES)Period() != Engine.Cfg.tf)
         return;
      if(!CRT_BiasTfAllowed(Engine.Cfg.tf))
         return;

      if(ArraySize(Engine.Watch) > 0)
      {
         Engine.StartScan();
         Engine.SliceScan(15); // tiny first slice; rest on OnTimer
      }
      FinishRefresh(); // chart bias now; watch hits fill as slices finish
   }

   bool SyncChartTimeframe()
   {
      const ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
      if(tf == Engine.LastTf)
         return(false);

      Engine.LastTf = tf;
      Engine.LastBar = 0;
      Engine.ScanAt = -1;          // abort in-flight watch scan
      ArrayResize(Engine.Hits, 0);
      Dash.DeleteLines();
      RefreshChartFast();          // TF switch must not wait on 40+ pairs
      Engine.LastBar = iTime(_Symbol, tf, 1);
      return(true);
   }

   int OnInit()
   {
      SCRTDepositRisk riskInit;
      CRT_DepositRiskCalc(riskInit);
      Print("CRTBias+Trademanager v3.08 | Turtle Bias copy | Take=", (CRT_TakeTradesEnabled() ? "ON" : "OFF"),
            " | InitialDeposit=$", DoubleToString(riskInit.initialDeposit, 2),
            " ", CRT_RiskBracketLabel(riskInit.bracket),
            " TotalRisk=$", DoubleToString(riskInit.totalRisk, 2),
            " RiskPerEntry=$", DoubleToString(riskInit.riskPerEntry, 2),
            " | CRT OTE/OTE2 | TM=", (InpMTAEnable ? "ON" : "OFF"));

      const int n = Engine.BuildWatch();
      PrintFormat("Pair list resolved: %d symbol(s)", n);

      Trade.Init();
      CF_BallInit();

      CRT_ResultClear(Engine.Result);
      Dash.DeleteLines();
      Dash.Clear();
      CRT_SetupMidnightLineClear(); // wipe old setup stubs so new candle mark is obvious
      WipeLiqTapResiduals();        // clear morning LiqTap lines/labels
      WipeZigzagResiduals();        // clear old zigzag panel labels
      TurtleBias.WipeResiduals();
      TurtleBias.Init((ENUM_TIMEFRAMES)InpTurtleBiasTf);
      TradeTime.Init();
      ModelOne.Init(_Symbol);
      CRT_BarCountdownDelete();
      Comment("");
      ChartRedraw(0);

      // Chart bias immediately — watch scan + alert seed deferred to timer.
      RefreshChartFast();
      Engine.LastTf = (ENUM_TIMEFRAMES)Period();
      Engine.LastBar = iTime(_Symbol, Engine.LastTf, 1);
      if(n > 0)
         Engine.StartScan();

      CRT_AlertInit(Engine.Watch, Engine.Cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
      CRT_NewsInit();
      CRT_XmlInit();
      CRT_BarCountdownUpdate();
      CRT_QtoUpdate(true);
      TurtleBiasTick();
      ModelOne.Update(_Symbol, TurtleBias.BiasDir(), TurtleBias.RetBiasDir());
      Entry.Update(Engine.Watch, Engine.Cfg, ZigzagTrendBias());
      KickMidnightMonitorIfArmed();

      EventSetTimer(1);

      PrintFormat("Ready | TF=%s | chart=%s | hits=%d | residuals wiped",
                  EnumToString(Engine.LastTf),
                  CRT_BiasToString(Engine.Result.bias),
                  ArraySize(Engine.Hits));
      return(INIT_SUCCEEDED);
   }

   void OnDeinit(const int reason)
   {
      CRT_BarCountdownDelete();
      CRT_QtoDeleteAll();
      CRT_SetupMidnightLineClear();
      WipeLiqTapResiduals();
      WipeZigzagResiduals();
      ModelOne.Delete();
      TradeTime.Deinit();
      TurtleBias.Delete();
      CRT_NewsDeinit();
      CRT_AlertDeinit();
      CRT_XmlDeinit();
      CF_BallDeinit();
      Trade.Deinit();
      Dash.DeleteLines();
      Dash.Clear();
      // Force-clear CISD arrows/lines/setup stubs that WipeResiduals used to keep.
      CRT_WipeEverythingOnRemove();
   }

   void OnTimer()
   {
      if(SyncChartTimeframe())
      {
         // TF drop to CISD LTF — re-snap markers to the candle immediately.
         CRT_BarCountdownUpdate();
         TurtleBiasTick();
         Entry.Update(Engine.Watch, Engine.Cfg, ZigzagTrendBias());
         return;
      }

      // Always keep CISD / TP-SL / alerts alive — do not starve them during pair scan.
      CF_BallOnTimer();
      TurtleBiasTick();
      Entry.Update(Engine.Watch, Engine.Cfg, ZigzagTrendBias());
      KickMidnightMonitorIfArmed();
      CRT_BarCountdownOnTimer();
      CRT_QtoUpdate();
      ModelOne.Update(_Symbol, TurtleBias.BiasDir(), TurtleBias.RetBiasDir());
      TradeTime.UpdateShades(); // visual-only NY session bands — no take gate
      CRT_AlertOnTimer(Engine.Watch, Engine.Cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
      CRT_NewsOnTimer(Engine.Watch);
      CRT_XmlHeartbeat();

      if(Engine.ScanAt >= 0)
      {
         if(Engine.SliceScan(40))
            FinishRefresh();
      }
   }

   void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
   {
      if(id == CHARTEVENT_CHART_CHANGE)
      {
         SyncChartTimeframe();
         CRT_BarCountdownUpdate();
         TurtleBiasTick();
         Entry.Update(Engine.Watch, Engine.Cfg, ZigzagTrendBias()); // re-snap CISD to LTF candle
         TradeTime.UpdateShades(true); // visual-only — refresh shade height to view
      }
   }

   void OnTick()
   {
      int dayDir = 0;
      if(Engine.Result.status == STATUS_CONFIRMED)
      {
         if(Engine.Result.bias == CRT_BULLISH)
            dayDir = 1;
         else if(Engine.Result.bias == CRT_BEARISH)
            dayDir = -1;
      }
      Trade.Trail.SetDayDir(dayDir);
      Trade.SetCrt(Engine.Result);
      Trade.Manage();
      TurtleBiasTick();
      Entry.Update(Engine.Watch, Engine.Cfg, ZigzagTrendBias());
      KickMidnightMonitorIfArmed();
      ModelOne.Update(_Symbol, TurtleBias.BiasDir(), TurtleBias.RetBiasDir());
      // Tick-driven bias alert — catch H3+ close within ~1s, not after a 10s poll.
      CRT_AlertOnTimer(Engine.Watch, Engine.Cfg, SweepTolerancePoints, KeyLevelTolerancePoints);
      CRT_NewsOnTimer(Engine.Watch);

      if(InpCancelPendingOnBiasLoss && InpMTAEnable && OrdersTotal() > 0)
      {
         SCRTEngineConfig cfgPend = Engine.Cfg;
         cfgPend.enableDebug = false;
         CRT_SyncPendingsWithBias(cfgPend, SweepTolerancePoints, KeyLevelTolerancePoints);
      }

      if(SyncChartTimeframe())
         return;

      // Live clear: TP Hit (full target) or SL (sweeper) — not mid
      bool touchKill = false;
      CRT_ApplyTolerancesForSymbol(Engine.Cfg, _Symbol, SweepTolerancePoints, KeyLevelTolerancePoints);
      if(Engine.ChartTouchCleared())
         touchKill = true;
      if(!touchKill && Engine.AnyHitTouchCleared())
         touchKill = true;

      if(Engine.Result.status == STATUS_CONFIRMED &&
         CRT_BiasIsSpent(_Symbol, Engine.LastTf, Engine.Result.confirmationTime))
      {
         CRT_ResultClear(Engine.Result);
         Dash.DeleteLines();
         // Spent bias: wipe CISD/lines only when Entry has nothing left to paint.
         if(!Entry.HasLiveChartVisuals())
            CRT_ClearInvalidBiasResidues();
         TurtleBiasTick();
         ChartRedraw(0);
      }

      const datetime closedBar = iTime(_Symbol, Engine.LastTf, 1);
      const bool newBar = (closedBar != 0 && closedBar != Engine.LastBar);

      if(touchKill || newBar)
      {
         if(newBar)
            Engine.LastBar = closedBar;
         Refresh();
      }
   }
};

#endif
