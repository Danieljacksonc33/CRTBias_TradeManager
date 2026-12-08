//+------------------------------------------------------------------+
//| CRT_Setup.mqh — CCRTSetup                                        |
//| Arm at 12 AM Central CLOCK (DST-safe, any broker).               |
//| Turtle Setup Line (Pine port):                                   |
//|  • Prefer TF candle that CLOSES at 12 AM Central → line = high   |
//|  • If that candle is still forming when we arm:                  |
//|      line starts on nearest HIGH above price (by price)          |
//|  • Once locked: never-swept candle owns the line (its high)      |
//|  • After lock: close through line → jump to next lowest high     |
//+------------------------------------------------------------------+
#ifndef CRT_SETUP_MQH
#define CRT_SETUP_MQH

class CCRTSetup
{
private:
   long           m_armedDayKey;   // Central YYYMMDD of armed midnight
   bool           m_armed;
   ENUM_CRT_BIAS  m_bias;          // panel Bias (H4) — stored for future entry; Turtle is high-only
   long           m_loggedDayKey;  // one 12AM verify print per Central day
   string         m_paintSig;      // skip redraw when nothing changed (no flicker)

   int CentralOffSec(const datetime utc) const
   {
      return(CRT_CentralIsDaylight(utc) ? -5 * 3600 : -6 * 3600);
   }

   // Stable broker←UTC offset (refresh at most once per server second).
   int BrokerUtcOffsetSec() const
   {
      static int s_off = 0;
      static datetime s_sec = 0;
      const datetime sec = TimeCurrent();
      if(sec != s_sec)
      {
         s_sec = sec;
         s_off = (int)(TimeCurrent() - TimeGMT());
      }
      return(s_off);
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + BrokerUtcOffsetSec());
   }

   long CentralDayKeyFromUtc(const datetime utcMid) const
   {
      MqlDateTime w;
      TimeToStruct(utcMid + CentralOffSec(utcMid), w);
      return((long)w.year * 10000L + (long)w.mon * 100L + (long)w.day);
   }

   long CentralDayKeyFromBroker(const datetime brokerMid) const
   {
      return(CentralDayKeyFromUtc(CRT_BrokerToUtc(brokerMid)));
   }

   // Most recent 12:00:00 AM America/Chicago as UTC (hour 0 Central — not noon).
   datetime LatestCentralMidnightUtc() const
   {
      const datetime utcNow = TimeGMT();
      int off = CentralOffSec(utcNow);
      MqlDateTime w;
      TimeToStruct(utcNow + off, w);
      datetime utcMid = utcNow - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      // DST at the midnight instant may differ from "now".
      const int offMid = CentralOffSec(utcMid);
      if(offMid != off)
      {
         TimeToStruct(utcNow + offMid, w);
         utcMid = utcNow - (datetime)(w.hour * 3600 + w.min * 60 + w.sec);
      }

      // Hard snap: Central wall at utcMid must be 00:00:00 (AM).
      TimeToStruct(utcMid + CentralOffSec(utcMid), w);
      if(w.hour != 0 || w.min != 0 || w.sec != 0)
         utcMid -= (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      return(utcMid);
   }

   // 12 AM Central, N calendar days before the latest one → broker time.
   datetime CentralMidnightBrokerDaysAgo(const int daysAgo) const
   {
      datetime utcMid = LatestCentralMidnightUtc() - (datetime)MathMax(0, daysAgo) * 86400;

      // Re-snap to 00:00 Central on that local date (DST-safe).
      MqlDateTime w;
      TimeToStruct(utcMid + CentralOffSec(utcMid), w);
      if(w.hour != 0 || w.min != 0 || w.sec != 0)
         utcMid -= (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      // Final snap to exact 00:00 Central after DST adjust.
      TimeToStruct(utcMid + CentralOffSec(utcMid), w);
      if(w.hour != 0 || w.min != 0 || w.sec != 0)
         utcMid -= (datetime)(w.hour * 3600 + w.min * 60 + w.sec);

      return(UtcToBroker(utcMid));
   }

   bool EnsureTfBars(const ENUM_TIMEFRAMES useTf, const int need) const
   {
      if(iBars(_Symbol, useTf) >= need)
         return(true);
      SymbolSelect(_Symbol, true);
      double dummy[];
      const int got = CopyClose(_Symbol, useTf, 0, MathMax(need, 64), dummy);
      return(got >= need || iBars(_Symbol, useTf) >= need);
   }

   bool BarClosed(const ENUM_TIMEFRAMES useTf, const int sh) const
   {
      if(sh < 0)
         return(false);
      if(sh >= 1)
         return(true);
      const datetime tOpen = iTime(_Symbol, useTf, 0);
      const int sec = PeriodSeconds(useTf);
      if(tOpen <= 0 || sec <= 0)
         return(false);
      return(TimeCurrent() >= tOpen + (datetime)sec);
   }

   bool TfAllowed(const ENUM_TIMEFRAMES useTf) const
   {
      return(useTf == PERIOD_H1 || useTf == PERIOD_H3 || useTf == PERIOD_H4 ||
             useTf == PERIOD_H6 || useTf == PERIOD_H8 || useTf == PERIOD_H12 ||
             useTf == PERIOD_D1 || useTf == PERIOD_W1);
   }

   // First bar of a Chicago calendar day on TF (Pine: dayofmonth change in tz).
   int FindFirstBarOfCentralDay(const ENUM_TIMEFRAMES tf, const long dayKey) const
   {
      if(dayKey <= 0)
         return(-1);
      const int bars = iBars(_Symbol, tf);
      const int lim = MathMin(bars - 1, 800);
      for(int sh = 0; sh < lim; sh++)
      {
         const datetime t = iTime(_Symbol, tf, sh);
         const datetime tPrev = iTime(_Symbol, tf, sh + 1);
         if(t <= 0 || tPrev <= 0)
            continue;
         const long key = CentralDayKeyFromBroker(t);
         const long keyPrev = CentralDayKeyFromBroker(tPrev);
         if(key == dayKey && key != keyPrev)
            return(sh);
      }
      return(-1);
   }

   // Previous Central trading day key (skip Sat/Sun unless crypto).
   long PrevCentralTradingDayKey(const long dayKey, const bool crypto) const
   {
      if(dayKey <= 0)
         return(0);
      for(int ago = 1; ago <= 10; ago++)
      {
         const datetime tMid = CentralMidnightBrokerDaysAgo(ago);
         if(tMid <= 0)
            continue;
         const long key = CentralDayKeyFromBroker(tMid);
         if(key <= 0 || key >= dayKey)
            continue;
         if(!crypto)
         {
            const int dow = CentralWeekdayOfBrokerMidnight(tMid);
            if(dow == 0 || dow == 6)
               continue;
         }
         return(key);
      }
      return(0);
   }

   // Crypto trades through the weekend; FX/metals/indices do not.
   bool IsCryptoSymbol(const string symbol) const
   {
      if(symbol == "")
         return(false);

      string path = "";
      SymbolInfoString(symbol, SYMBOL_PATH, path);
      string pathU = path;
      StringToUpper(pathU);
      if(StringFind(pathU, "CRYPTO") >= 0)
         return(true);

      string u = symbol;
      StringToUpper(u);
      // Common broker names: BTCUSD, BTCUSDm, ETHUSD, …
      if(StringFind(u, "BTC") >= 0) return(true);
      if(StringFind(u, "ETH") >= 0) return(true);
      if(StringFind(u, "XRP") >= 0) return(true);
      if(StringFind(u, "LTC") >= 0) return(true);
      if(StringFind(u, "BNB") >= 0) return(true);
      if(StringFind(u, "SOL") >= 0) return(true);
      if(StringFind(u, "ADA") >= 0) return(true);
      if(StringFind(u, "DOGE") >= 0) return(true);
      if(StringFind(u, "DOT") >= 0) return(true);
      if(StringFind(u, "AVAX") >= 0) return(true);
      if(StringFind(u, "LINK") >= 0) return(true);
      return(false);
   }

   // Central weekday of a broker-time 12AM instant. 0=Sun … 6=Sat.
   int CentralWeekdayOfBrokerMidnight(const datetime brokerMid) const
   {
      const datetime utc = CRT_BrokerToUtc(brokerMid);
      MqlDateTime c;
      TimeToStruct(utc + CentralOffSec(utc), c);
      return(c.day_of_week);
   }

   string MonthShort(const int mon) const
   {
      switch(mon)
      {
         case 1:  return("Jan");
         case 2:  return("Feb");
         case 3:  return("Mar");
         case 4:  return("Apr");
         case 5:  return("May");
         case 6:  return("Jun");
         case 7:  return("Jul");
         case 8:  return("Aug");
         case 9:  return("Sep");
         case 10: return("Oct");
         case 11: return("Nov");
         case 12: return("Dec");
      }
      return("?");
   }

   // Short: "3 Dec 08:00/00:00" = day(CST) MT5/CST of the 12AM instant.
   string SetupLabelShort(const datetime brokerMidnight) const
   {
      MqlDateTime mt5;
      TimeToStruct(brokerMidnight, mt5);

      const datetime utc = CRT_BrokerToUtc(brokerMidnight);
      MqlDateTime cst;
      TimeToStruct(utc + CentralOffSec(utc), cst);

      return(IntegerToString(cst.day) + " " + MonthShort(cst.mon) + " " +
             StringFormat("%02d:%02d", mt5.hour, mt5.min) + "/" +
             StringFormat("%02d:%02d", cst.hour, cst.min));
   }

public:
   CCRTSetup()
   {
      m_armedDayKey = 0;
      m_armed = false;
      m_bias = CRT_NONE;
      m_loggedDayKey = 0;
      m_paintSig = "";
   }

   // Stored panel Bias (H4). Turtle line itself is Pine high-only.
   ENUM_CRT_BIAS ActiveBias() const { return(m_bias); }

   bool Qualifies(const SCRTEntrySlot &s, const double tp) const
   {
      // Always Model 1A + 1B — both SLs must sit on the correct side of entry.
      if(s.entry <= 0.0 || s.sl <= 0.0 || s.slB <= 0.0 || tp <= 0.0)
         return(false);

      if(s.bias == CRT_BULLISH)
         return(s.sl < s.entry && s.slB < s.entry && tp > s.entry);
      if(s.bias == CRT_BEARISH)
         return(s.sl > s.entry && s.slB > s.entry && tp < s.entry);
      return(false);
   }

   void ClearLines() const { CRT_SetupLinesClear(); }
   void ClearMidnightLine() const { CRT_SetupMidnightLineClear(); }
   bool MonitoringArmed() const { return(m_armed); }
   long ArmedCentralDayKey() const { return(m_armedDayKey); }

   void PaintLines(const SCRTEntrySlot &s,
                   const bool enable,
                   const color clrHigh,
                   const color clrLow,
                   const int width,
                   const int extendBars) const
   {
      if(s.symbol != _Symbol)
         return;
      if(s.xmlDone || s.confirmTime <= 0 ||
         (s.bias != CRT_BULLISH && s.bias != CRT_BEARISH) ||
         s.crtHigh <= 0.0 || s.crtLow <= 0.0 || s.crtHigh <= s.crtLow)
         return;
      const int biasSec = PeriodSeconds(s.biasTf);
      datetime anchor = s.confirmTime;
      if(biasSec > 0)
      {
         const int sh = iBarShift(s.symbol, s.biasTf, s.confirmTime, false);
         if(sh >= 0)
         {
            const datetime confOpen = iTime(s.symbol, s.biasTf, sh);
            if(confOpen > 0)
               anchor = confOpen;
            if(sh + 1 < iBars(s.symbol, s.biasTf))
            {
               const datetime rangeT = iTime(s.symbol, s.biasTf, sh + 1);
               if(rangeT > 0)
                  anchor = rangeT;
            }
         }
      }
      CRT_SetupLinesUpdate(s.biasTf, anchor, s.crtHigh, s.crtLow,
                           enable, clrHigh, clrLow, width, extendBars);
   }

   // Prefer MT5 bar that CLOSES at 12:00 AM Central; else bar that CONTAINS it.
   bool FindSetupBarForCentralMidnight(const ENUM_TIMEFRAMES tf,
                                       const datetime tMidBroker,
                                       int &shOut,
                                       datetime &barOpenOut,
                                       bool &exactCloseOut) const
   {
      shOut = -1;
      barOpenOut = 0;
      exactCloseOut = false;
      const int sec = PeriodSeconds(tf);
      if(tMidBroker <= 0 || sec <= 0)
         return(false);

      const datetime wantOpen = tMidBroker - (datetime)sec;
      int sh = iBarShift(_Symbol, tf, wantOpen, true);
      if(sh < 0)
         sh = iBarShift(_Symbol, tf, wantOpen, false);
      if(sh >= 0)
      {
         const datetime barT = iTime(_Symbol, tf, sh);
         if(barT > 0 && barT == wantOpen && barT + (datetime)sec == tMidBroker)
         {
            shOut = sh;
            barOpenOut = barT;
            exactCloseOut = true;
            return(true);
         }
      }

      sh = iBarShift(_Symbol, tf, tMidBroker, false);
      if(sh < 0)
         return(false);
      const datetime barT = iTime(_Symbol, tf, sh);
      if(barT <= 0)
         return(false);
      if(tMidBroker < barT || tMidBroker >= barT + (datetime)sec)
         return(false);

      shOut = sh;
      barOpenOut = barT;
      exactCloseOut = false;
      return(true);
   }

   // Bear path: lowest high above ref. Bull path: highest low below ref.
   bool LowestHighAbove(const ENUM_TIMEFRAMES tf,
                        const int shNewest,
                        const int shOldest,
                        const double refPrice,
                        double &outHigh,
                        datetime &outBarT) const
   {
      outHigh = 0.0;
      outBarT = 0;
      if(refPrice <= 0.0 || shNewest < 0 || shOldest < shNewest)
         return(false);

      bool have = false;
      for(int i = shNewest; i <= shOldest; i++)
      {
         const double hi = iHigh(_Symbol, tf, i);
         if(hi > refPrice)
         {
            if(!have || hi < outHigh)
            {
               outHigh = hi;
               outBarT = iTime(_Symbol, tf, i);
               have = true;
            }
         }
      }
      return(have);
   }

   bool HighestLowBelow(const ENUM_TIMEFRAMES tf,
                        const int shNewest,
                        const int shOldest,
                        const double refPrice,
                        double &outLow,
                        datetime &outBarT) const
   {
      outLow = 0.0;
      outBarT = 0;
      if(refPrice <= 0.0 || shNewest < 0 || shOldest < shNewest)
         return(false);

      bool have = false;
      for(int i = shNewest; i <= shOldest; i++)
      {
         const double lo = iLow(_Symbol, tf, i);
         if(lo < refPrice && lo > 0.0)
         {
            if(!have || lo > outLow)
            {
               outLow = lo;
               outBarT = iTime(_Symbol, tf, i);
               have = true;
            }
         }
      }
      return(have);
   }

   // Bear: close through setup high → next lowest high above.
   // Bull: close through setup low  → next highest low below.
   // Never search older than the 12AM seed bar (keeps level in this session).
   void RatchetAfterSeed(const ENUM_TIMEFRAMES tf,
                         const int shSeed,
                         const int shNewest,
                         const int /*shOldestScan*/,
                         const bool bullish,
                         double &setupPrice,
                         datetime &setupBarT) const
   {
      if(setupPrice <= 0.0 || shSeed < 0)
         return;
      const int stop = MathMax(1, shNewest);
      if(shSeed <= stop)
         return;

      for(int sh = shSeed - 1; sh >= stop; sh--)
      {
         const double c = iClose(_Symbol, tf, sh);
         if(c <= 0.0)
            continue;
         if(bullish)
         {
            if(c > setupPrice)
               continue;
         }
         else
         {
            if(c < setupPrice)
               continue;
         }

         double nextPx = 0.0;
         datetime nextBarT = 0;
         // Oldest allowed = seed bar — do not pull pre-midnight extremes.
         const bool found = bullish
            ? HighestLowBelow(tf, sh, shSeed, c, nextPx, nextBarT)
            : LowestHighAbove(tf, sh, shSeed, c, nextPx, nextBarT);
         if(!found)
            continue;
         setupPrice = nextPx;
         setupBarT = nextBarT;
      }
   }

   // Newest closed bar still inside [tMid, tEnd). Never walk into the next session.
   int SessionNewestShift(const ENUM_TIMEFRAMES tf,
                          const datetime tMidBroker,
                          const datetime tEndBroker,
                          const int shMid) const
   {
      if(shMid < 0)
         return(1);

      const datetime floorT = barOpenFloor(tMidBroker, tf);
      int shNewest = shMid;
      if(tEndBroker > tMidBroker)
      {
         const int shEnd = iBarShift(_Symbol, tf, tEndBroker - 1, false);
         if(shEnd >= 0)
            shNewest = shEnd;
      }

      // Clamp into [floorT, tEndBroker): too new → older, too old → fall back to shMid.
      bool inSession = false;
      for(int guard = 0; guard < 64; guard++)
      {
         const datetime t = iTime(_Symbol, tf, shNewest);
         if(t <= 0)
            break;
         if(t >= tEndBroker)
         {
            if(shNewest >= shMid)
               break;
            shNewest++;
            continue;
         }
         if(t < floorT)
            break; // gap / empty session — use shMid below
         inSession = true;
         break;
      }
      if(!inSession)
         shNewest = shMid;

      // Live today: ratchet through last closed bar (shift 1), never the forming 0.
      const bool live = (tEndBroker >= TimeCurrent() - 2);
      if(live)
         shNewest = MathMin(shNewest, 1);
      else if(shNewest < 1)
         shNewest = MathMin(1, shMid);

      if(shNewest > shMid)
         shNewest = shMid;
      if(shNewest < 0)
         shNewest = 0;
      return(shNewest);
   }

   datetime barOpenFloor(const datetime tMidBroker, const ENUM_TIMEFRAMES tf) const
   {
      const int sec = PeriodSeconds(tf);
      if(sec <= 0)
         return(tMidBroker);
      // Allow the candle that closes exactly at midnight (open = mid - TF).
      return(tMidBroker - (datetime)sec);
   }

   // Final Turtle Setup level for one Central midnight session (Pine: high-only).
   // allowForming: today only — provisional nearest high above price while open.
   bool ComputeTurtleSetupSession(const ENUM_TIMEFRAMES tf,
                                  const datetime tMidBroker,
                                  const datetime tSessionEndBroker,
                                  const bool allowForming,
                                  double &setupPrice,
                                  datetime &setupBarT) const
   {
      setupPrice = 0.0;
      setupBarT = 0;
      if(tMidBroker <= 0 || tSessionEndBroker <= tMidBroker)
         return(false);

      int shMid = -1;
      datetime barOpen = 0;
      bool exactClose = false;
      if(!FindSetupBarForCentralMidnight(tf, tMidBroker, shMid, barOpen, exactClose))
         return(false);
      if(shMid < 0 || barOpen <= 0)
         return(false);

      const int shNewest = SessionNewestShift(tf, tMidBroker, tSessionEndBroker, shMid);
      const int shOldest = MathMin(iBars(_Symbol, tf) - 1, shMid + 40);

      // Candle that CLOSES exactly at 12AM Central → seed = its high.
      if(exactClose && BarClosed(tf, shMid))
      {
         setupPrice = iHigh(_Symbol, tf, shMid);
         setupBarT = barOpen;
         RatchetAfterSeed(tf, shMid, shNewest, shOldest, false, setupPrice, setupBarT);
         return(setupPrice > 0.0 && setupBarT > 0);
      }

      // Forming midnight bar: nearest HIGH above price (Pine).
      if(!BarClosed(tf, shMid))
      {
         if(!allowForming)
            return(false);

         const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         const double ref = (bid > 0.0 ? bid : iClose(_Symbol, tf, 1));
         const int shFrom = MathMax(1, shNewest);
         const int shTo = MathMax(shFrom, shOldest);
         if(!LowestHighAbove(tf, shFrom, shTo, ref, setupPrice, setupBarT))
            return(false);
         const double formHigh = iHigh(_Symbol, tf, shMid);
         if(setupPrice > 0.0 && (ref >= setupPrice || formHigh >= setupPrice))
         {
            double nextHigh = 0.0;
            datetime nextBarT = 0;
            if(LowestHighAbove(tf, shFrom, shTo, MathMax(ref, setupPrice), nextHigh, nextBarT))
            {
               setupPrice = nextHigh;
               setupBarT = nextBarT;
            }
         }
         return(setupPrice > 0.0 && setupBarT > 0);
      }

      // Containing candle closed (not exact midnight close).
      const int shPrior = shMid + 1;
      double provisional = 0.0;
      datetime provBarT = 0;
      const double refPrior = (shPrior < iBars(_Symbol, tf)
                               ? iClose(_Symbol, tf, shPrior)
                               : iOpen(_Symbol, tf, shMid));
      const bool haveProv = (shPrior <= shOldest) &&
         LowestHighAbove(tf, shPrior, shOldest, refPrior, provisional, provBarT);

      const double h = iHigh(_Symbol, tf, shMid);
      const double c = iClose(_Symbol, tf, shMid);
      const bool swept = haveProv && provisional > 0.0 &&
         (h >= provisional || c >= provisional);

      if(!swept)
      {
         // Never swept → THIS candle owns the setup line (its high).
         setupPrice = h;
         setupBarT = barOpen;
      }
      else
      {
         setupPrice = provisional;
         setupBarT = provBarT;
         if(c >= setupPrice)
         {
            double nextHigh = 0.0;
            datetime nextBarT = 0;
            if(LowestHighAbove(tf, shMid, shOldest, c, nextHigh, nextBarT))
            {
               setupPrice = nextHigh;
               setupBarT = nextBarT;
            }
         }
      }
      RatchetAfterSeed(tf, shMid, shNewest, shOldest, false, setupPrice, setupBarT);
      return(setupPrice > 0.0 && setupBarT > 0);
   }

   // Rising edge once per Central day at the 12 AM CLOCK — start looking then.
   bool PollArmOnMidnightClose(const ENUM_TIMEFRAMES /*tf*/)
   {
      if(!InpSetupLineEnable)
         return(false);

      const datetime utcMid = LatestCentralMidnightUtc();
      if(utcMid <= 0 || TimeGMT() < utcMid)
         return(false);

      if(!IsCryptoSymbol(_Symbol))
      {
         const int dow = CentralWeekdayOfBrokerMidnight(UtcToBroker(utcMid));
         if(dow == 0 || dow == 6)
            return(false);
      }

      const long dayKey = CentralDayKeyFromUtc(utcMid);
      if(dayKey == 0)
         return(false);
      if(m_armed && dayKey == m_armedDayKey)
         return(false);

      m_armedDayKey = dayKey;
      m_armed = true;
      return(true);
   }

   // Turtle Setup Line (Pine: day-open high → lowest high above price).
   // bias stored for future entry; line itself is high-only (not bias-mirrored).
   void UpdateMidnightLine(const ENUM_TIMEFRAMES tf,
                           const bool enable,
                           const ENUM_CRT_BIAS bias,
                           const color clr,
                           const int width,
                           const int /*extendBars*/,
                           const bool showLabel,
                           const int lookbackDays = 3)
   {
      m_bias = bias;

      if(!enable || !TfAllowed(tf))
      {
         if(m_paintSig != "")
         {
            ClearMidnightLine();
            m_paintSig = "";
         }
         return;
      }

      // Prefer full history depth; still paint with whatever bars we have.
      if(!EnsureTfBars(tf, 128))
         EnsureTfBars(tf, 32);
      if(iBars(_Symbol, tf) < 8)
         return;

      const datetime utcMid = LatestCentralMidnightUtc();
      if(utcMid <= 0 || TimeGMT() < utcMid)
         return;

      if(todayKeyLogNeeded(utcMid))
      {
         MqlDateTime cw;
         TimeToStruct(utcMid + CentralOffSec(utcMid), cw);
         Print("CRT Turtle Setup → 12AM Central | ",
               StringFormat("%02d:%02d", cw.hour, cw.min),
               " | MT5 ",
               TimeToString(UtcToBroker(utcMid), TIME_DATE|TIME_MINUTES));
      }

      const bool crypto = IsCryptoSymbol(_Symbol);
      const int days = MathMax(1, MathMin(lookbackDays, 10));
      const int digs = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      const int tfSec = PeriodSeconds(tf);
      string sig = "tsH|" + _Symbol + "|" + IntegerToString((int)tf) + "|" +
                   IntegerToString(days) + "|" + IntegerToString(clr) + "|" +
                   IntegerToString(width) + "|" + (showLabel ? "1" : "0") + "|";

      int drawn = 0;
      for(int ago = 0; ago < days + 14 && drawn < days; ago++)
      {
         const datetime tMid = CentralMidnightBrokerDaysAgo(ago);
         if(tMid <= 0)
            break;

         if(!crypto)
         {
            const int dow = CentralWeekdayOfBrokerMidnight(tMid);
            if(dow == 0 || dow == 6)
               continue;
         }

         // Session = [this Central midnight, next calendar Central midnight).
         datetime tEnd = TimeCurrent();
         if(ago > 0)
         {
            tEnd = CentralMidnightBrokerDaysAgo(ago - 1);
            if(tEnd <= tMid)
               tEnd = tMid + 86400;
            const datetime todayMid = CentralMidnightBrokerDaysAgo(0);
            if(todayMid > tMid && tEnd > todayMid)
               tEnd = todayMid;
         }

         double setupPrice = 0.0;
         datetime setupBarT = 0;
         const bool allowForming = (ago == 0);
         if(!ComputeTurtleSetupSession(tf, tMid, tEnd, allowForming,
                                       setupPrice, setupBarT))
         {
            // Fallback: 12AM candle high (Pine).
            int shMid = -1;
            datetime barOpen = 0;
            bool exactClose = false;
            if(!FindSetupBarForCentralMidnight(tf, tMid, shMid, barOpen, exactClose) ||
               shMid < 0)
               continue;
            setupPrice = iHigh(_Symbol, tf, shMid);
            setupBarT = barOpen;
            if(setupPrice <= 0.0 || setupBarT <= 0)
               continue;
         }

         datetime drawStart = setupBarT;
         if(ago > 0)
         {
            const datetime floorT = (tfSec > 0 ? tMid - (datetime)tfSec : tMid);
            if(drawStart < floorT)
               drawStart = floorT;
            if(drawStart >= tEnd)
               drawStart = tMid;
         }

         const string tag = IntegerToString(drawn);
         const bool isToday = (ago == 0);
         CRT_TurtleSetupLineDraw(tag,
                                 drawStart,
                                 setupPrice,
                                 tEnd,
                                 clr,
                                 width,
                                 showLabel,
                                 isToday,
                                 "Turtle Setup");

         sig += tag + ":" + IntegerToString((long)setupBarT) + ":" +
                DoubleToString(setupPrice, digs) +
                ":ago" + IntegerToString(ago) + ";";
         drawn++;
      }

      for(int k = drawn; k < 12; k++)
         CRT_TurtleSetupLineDeleteTag(IntegerToString(k));
      for(int k = 0; k < 12; k++)
         CRT_SetupMidnightLineDeleteTag(IntegerToString(k));

      if(sig != m_paintSig)
      {
         m_paintSig = sig;
         Print("CRT Turtle Setup | seed=HIGH lines=", IntegerToString(drawn),
               "/", IntegerToString(days), " TF=", EnumToString(tf),
               " name=", (showLabel ? "ON" : "OFF"), " | ", sig);
      }
      ChartRedraw(0);
   }

   bool todayKeyLogNeeded(const datetime utcMid)
   {
      const long todayKey = CentralDayKeyFromUtc(utcMid);
      if(todayKey == 0 || todayKey == m_loggedDayKey)
         return(false);
      m_loggedDayKey = todayKey;
      return(true);
   }
};

#endif
