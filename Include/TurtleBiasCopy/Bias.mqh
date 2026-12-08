//+------------------------------------------------------------------+
//| Bias.mqh — CBias (Turtle only)                                   |
//| STRICT: every bias / ret decision is CLOSED-bar only.            |
//| Status holds until the next closed bar changes it.               |
//| C1 side: close > prev high → BULL; close < prev low → BEAR.    |
//| DOL follows C1 formation side until a new C1.                    |
//|                                                                  |
//| COMPLETE MIRROR (every bear rule has an exact bull twin):        |
//| • Ret arm: 2 wick-sweeps the OPPOSITE C1 extreme + body inside.  |
//|   Bear C1 → sweep C1 low  → Ret Bull                             |
//|   Bull C1 → sweep C1 high → Ret Bear                             |
//| • Ret / BO into C1-50 → Waiting (once per C1).                   |
//| • Resolve wait / restore origin: body through C1 with bias,      |
//|   break C1/C2 with-bias extreme, or wick+close-inside extremes.  |
//| Sweep = WICK beyond a held extreme; BODY through is NOT a sweep. |
//+------------------------------------------------------------------+
#ifndef BIAS_MQH
#define BIAS_MQH

enum BiasType
{
   BIAS_NONE = 0,
   BIAS_RETRACEMENT_BULL,
   BIAS_RETRACEMENT_BEAR,
   BIAS_BREAKOUT_BULL,
   BIAS_BREAKOUT_BEAR
};

class CBias
{
private:
   double   m_high;
   double   m_low;
   double   m_mid;
   double   m_open;
   double   m_close;
   datetime m_c1_time;
   datetime m_c2_time;
   double   m_c2_high;
   double   m_c2_low;
   BiasType m_bias;
   BiasType m_origin;
   int      m_c1_side;      // +1 bull C1, -1 bear C1 (DOL)
   bool     m_mid_reached;  // closed bar traded to C1 mid (internal CRT gate)
   double   m_sweep_price; // held extreme C2 swept (wick only; body ≠ sweep)
   datetime m_sweep_swept; // candle that was swept (C2 is always the sweeper)
   bool     m_await_after_50; // Ret/BO hit 50 → waiting (no bias / no ret)
   bool     m_await_resolved; // this C1 already resolved 50-wait → origin; mid won't re-wait

   // Visual: red line from swept candle → C2 at held extreme.
   // sweeperTime must be the bar that is / becomes candle 2.
   void NoteSweep(const double price, const datetime sweptTime, const datetime sweeperTime)
   {
      if(price <= 0.0 || sweptTime <= 0 || sweeperTime <= 0)
         return;
      if(sweeperTime < sweptTime)
         return;
      m_sweep_price = price;
      m_sweep_swept = sweptTime;
   }

   void SetC1Box(const double open, const double high, const double low, const double close,
                 const datetime barTime)
   {
      m_open  = open;
      m_high  = high;
      m_low   = low;
      m_close = close;
      m_mid   = low + (high - low) * 0.5;
      if(barTime > 0)
         m_c1_time = barTime;
      m_mid_reached = false;
      m_sweep_price = 0.0;
      m_sweep_swept = 0;
      m_await_after_50 = false;
      m_await_resolved = false;
      // New C1 → drop any old C2 (C2 can never be before C1)
      m_c2_time = 0;
      m_c2_high = 0.0;
      m_c2_low  = 0.0;
   }

   void EnterAwaitAfter50()
   {
      // One-shot per C1: after resolve → origin, mid must not kill Bias again.
      if(m_await_resolved)
         return;
      // Trade to C1-50: Bias and Ret die; wait for resolve rules
      m_bias = BIAS_NONE;
      m_await_after_50 = true;
      m_mid_reached = true;
      if(m_c1_side < 0)
         m_origin = BIAS_BREAKOUT_BEAR;
      else if(m_c1_side > 0)
         m_origin = BIAS_BREAKOUT_BULL;
   }

   void ClearAwaitAfter50()
   {
      m_await_after_50 = false;
   }

   // Leave 50-wait as original Bias.
   void ResolveAwaitToOrigin()
   {
      RestoreOriginBias();
      m_await_after_50 = false;
      m_await_resolved = true;
   }

   void SetC2(const datetime barTime, const double high, const double low)
   {
      // C2 must be a later candle than C1
      if(barTime <= 0 || (m_c1_time > 0 && barTime <= m_c1_time))
         return;
      m_c2_time = barTime;
      m_c2_high = high;
      m_c2_low  = low;
   }

   bool HasDistinctC2() const
   {
      return(m_c2_time > 0 && m_c1_time > 0 &&
             m_c2_time > m_c1_time && m_c2_high >= m_c2_low);
   }

   void CommitNewC1(const double open, const double high, const double low, const double close,
                    const datetime barTime,
                    const double prevHigh, const double prevLow)
   {
      SetC1Box(open, high, low, close, barTime);

      int side = 0;
      if(prevHigh >= prevLow && (prevHigh != 0.0 || prevLow != 0.0))
      {
         if(close > prevHigh)
            side = +1;
         else if(close < prevLow)
            side = -1;
      }
      if(side == 0)
      {
         if(close > open)
            side = +1;
         else if(close < open)
            side = -1;
      }

      m_c1_side = side;
      if(side > 0)
      {
         m_bias   = BIAS_BREAKOUT_BULL;
         m_origin = BIAS_BREAKOUT_BULL;
      }
      else if(side < 0)
      {
         m_bias   = BIAS_BREAKOUT_BEAR;
         m_origin = BIAS_BREAKOUT_BEAR;
      }
   }

   bool CloseInsideC1(const double close) const
   {
      return(close < m_high && close > m_low);
   }

   // Any close above C1 high or below C1 low → that candle becomes new C1
   bool ClosedBeyondC1(const double close) const
   {
      return(HasC1() && (close > m_high || close < m_low));
   }

   // Valid sweep C2: entire body (open and close) inside C1 range.
   bool BodyInsideC1(const double open, const double close) const
   {
      if(!HasC1())
         return(false);
      const double bodyHi = MathMax(open, close);
      const double bodyLo = MathMin(open, close);
      return(bodyHi < m_high && bodyLo > m_low);
   }

   // Sweep of a high: wick above level, entire body below it (body ≠ sweep).
   bool IsWickSweepHigh(const double open, const double high, const double close,
                        const double level) const
   {
      if(level <= 0.0 || high <= level)
         return(false);
      return(MathMax(open, close) < level);
   }

   // Sweep of a low: wick below level, entire body above it (body ≠ sweep).
   bool IsWickSweepLow(const double open, const double low, const double close,
                       const double level) const
   {
      if(level <= 0.0 || low >= level)
         return(false);
      return(MathMin(open, close) > level);
   }

   double C1BodyLow() const { return(MathMin(m_open, m_close)); }
   double C1BodyHigh() const { return(MathMax(m_open, m_close)); }

   // Bear twin: price below C1 body. Bull twin: price above C1 body.
   bool TradesBelowC1Body(const double price) const
   {
      if(!HasC1())
         return(false);
      const double bodyLo = C1BodyLow();
      return(bodyLo > 0.0 && price < bodyLo);
   }

   bool TradesAboveC1Body(const double price) const
   {
      if(!HasC1())
         return(false);
      const double bodyHi = C1BodyHigh();
      return(bodyHi > 0.0 && price > bodyHi);
   }

   // Continuation with covering Bias (through C1 body in Bias direction).
   bool TradesThroughC1BodyWithBias(const double lo, const double hi) const
   {
      if(m_c1_side < 0)
         return(TradesBelowC1Body(lo));
      if(m_c1_side > 0)
         return(TradesAboveC1Body(hi));
      return(false);
   }

   // Ret arm: wick-sweep OPPOSITE C1 extreme + entire body inside C1.
   // Bear C1 → sweep low. Bull C1 → sweep high.
   bool IsRetArmOppositeSweep(const double open, const double high, const double low,
                              const double close, const datetime barTime) const
   {
      if(barTime <= 0 || barTime == m_c1_time || !HasC1() || m_c1_side == 0)
         return(false);
      if(!BodyInsideC1(open, close))
         return(false);
      if(m_c1_side < 0)
         return(IsWickSweepLow(open, low, close, m_low));
      return(IsWickSweepHigh(open, high, close, m_high));
   }

   void EnterRetFromOppositeSweep(const double high, const double low, const datetime barTime)
   {
      if(m_c1_side < 0)
      {
         NoteSweep(m_low, m_c1_time, barTime);
         SetC2(barTime, high, low);
         m_origin = BIAS_BREAKOUT_BEAR;
         m_bias   = BIAS_RETRACEMENT_BULL;
      }
      else if(m_c1_side > 0)
      {
         NoteSweep(m_high, m_c1_time, barTime);
         SetC2(barTime, high, low);
         m_origin = BIAS_BREAKOUT_BULL;
         m_bias   = BIAS_RETRACEMENT_BEAR;
      }
   }

   bool CloseInsideC2(const double close) const
   {
      if(!HasDistinctC2())
         return(false);
      return(close < m_c2_high && close > m_c2_low);
   }

   bool CloseInside1or2(const double close) const
   {
      return(CloseInsideC1(close) || CloseInsideC2(close));
   }

   bool IsRet() const
   {
      return(m_bias == BIAS_RETRACEMENT_BULL || m_bias == BIAS_RETRACEMENT_BEAR);
   }

   void NoteMidTouchClosed(const double high, const double low, const datetime barTime)
   {
      if(m_mid_reached || m_c1_time <= 0 || m_mid <= 0.0)
         return;
      if(barTime > 0 && barTime == m_c1_time)
         return;
      if(low <= m_mid && high >= m_mid)
         m_mid_reached = true;
   }

   // Restore original BO from C1 side (never NONE).
   void RestoreOriginBias()
   {
      if(m_c1_side < 0)
      {
         m_bias   = BIAS_BREAKOUT_BEAR;
         m_origin = BIAS_BREAKOUT_BEAR;
      }
      else if(m_c1_side > 0)
      {
         m_bias   = BIAS_BREAKOUT_BULL;
         m_origin = BIAS_BREAKOUT_BULL;
      }
   }

   // Bear: through C1/C2 low. Bull: through C1/C2 high.
   bool StartsBreakingC1orC2Low(const double low) const
   {
      if(m_low > 0.0 && low < m_low)
         return(true);
      if(HasDistinctC2() && low < m_c2_low)
         return(true);
      return(false);
   }

   bool StartsBreakingC1orC2High(const double high) const
   {
      if(m_high > 0.0 && high > m_high)
         return(true);
      if(HasDistinctC2() && high > m_c2_high)
         return(true);
      return(false);
   }

   bool StartsBreakingWithBias(const double lo, const double hi) const
   {
      if(m_c1_side < 0)
         return(StartsBreakingC1orC2Low(lo));
      if(m_c1_side > 0)
         return(StartsBreakingC1orC2High(hi));
      return(false);
   }

   // Ret / BO moving into C1-50 (toward the mid from Bias side).
   // Bear C1: trade up into mid. Bull C1: trade down into mid.
   bool HitsC150AgainstBias(const double hi, const double lo, const double close) const
   {
      if(m_mid <= 0.0)
         return(false);
      if(m_c1_side < 0)
         return(hi >= m_mid || close >= m_mid);
      if(m_c1_side > 0)
         return(lo <= m_mid || close <= m_mid);
      return(false);
   }

   bool ShouldEnterAwaitFromActiveBias() const
   {
      if(m_c1_side < 0)
         return(m_bias == BIAS_RETRACEMENT_BULL || m_bias == BIAS_BREAKOUT_BEAR);
      if(m_c1_side > 0)
         return(m_bias == BIAS_RETRACEMENT_BEAR || m_bias == BIAS_BREAKOUT_BULL);
      return(false);
   }

   // Extreme wick + close back inside C1 while waiting → origin.
   bool AwaitExtremeRejectInside(const double high, const double low, const double close) const
   {
      return((high > m_high || low < m_low) && CloseInsideC1(close));
   }

   // Ret flip to origin: sweep held extreme on Ret side, close inside 1 or 2.
   // Bear C1 + Ret Bull → sweep high. Bull C1 + Ret Bear → sweep low.
   void ApplyRetFlipToOriginClosed(const double open, const double high, const double low,
                                   const double close, const datetime sweeperTime)
   {
      if(!IsRet())
         return;
      if(!CloseInside1or2(close))
         return;

      // Bearish C1 + bullish RET — wick sweep of held high only (not body)
      if(m_bias == BIAS_RETRACEMENT_BULL && m_c1_side < 0)
      {
         if(IsWickSweepHigh(open, high, close, m_high))
         {
            NoteSweep(m_high, m_c1_time, sweeperTime);
            RestoreOriginBias();
            return;
         }
         if(HasDistinctC2() && IsWickSweepHigh(open, high, close, m_c2_high))
         {
            NoteSweep(m_c2_high, m_c2_time, sweeperTime);
            RestoreOriginBias();
            return;
         }
         return;
      }

      // Bullish C1 + bearish RET — wick sweep of held low only (not body)
      if(m_bias == BIAS_RETRACEMENT_BEAR && m_c1_side > 0)
      {
         if(IsWickSweepLow(open, low, close, m_low))
         {
            NoteSweep(m_low, m_c1_time, sweeperTime);
            RestoreOriginBias();
            return;
         }
         if(HasDistinctC2() && IsWickSweepLow(open, low, close, m_c2_low))
         {
            NoteSweep(m_c2_low, m_c2_time, sweeperTime);
            RestoreOriginBias();
            return;
         }
      }
   }

   // Internal sweeps never arm Ret — keep / restore original Bias.
   void ContinueInSweeperDir(const bool /*bullish*/)
   {
      if(IsRet())
         return;
      RestoreOriginBias();
   }

   void ResolveAwaitClosed(const double open, const double high, const double low,
                           const double close, const datetime barTime,
                           const double prevHigh, const double prevLow,
                           const bool retArm)
   {
      if(ClosedBeyondC1(close))
         CommitNewC1(open, high, low, close, barTime, prevHigh, prevLow);
      else if(retArm)
      {
         EnterRetFromOppositeSweep(high, low, barTime);
         ClearAwaitAfter50();
      }
      else if(TradesThroughC1BodyWithBias(low, high) ||
              StartsBreakingWithBias(low, high) ||
              AwaitExtremeRejectInside(high, low, close))
         ResolveAwaitToOrigin();
   }

public:
   CBias()
   {
      m_high = m_low = m_mid = m_open = m_close = 0.0;
      m_c1_time = m_c2_time = 0;
      m_c2_high = m_c2_low = 0.0;
      m_bias = BIAS_NONE;
      m_origin = BIAS_NONE;
      m_c1_side = 0;
      m_mid_reached = false;
      m_sweep_price = 0.0;
      m_sweep_swept = 0;
      m_await_after_50 = false;
      m_await_resolved = false;
   }

   void Init(const double open, const double high, const double low, const double close,
             const datetime barTime = 0)
   {
      SetC1Box(open, high, low, close, barTime);
      m_bias = BIAS_NONE;
      m_origin = BIAS_NONE;
      if(close > open)
         m_c1_side = +1;
      else if(close < open)
         m_c1_side = -1;
      else
         m_c1_side = 0;
   }

   // CLOSED bar only. Engine must never pass forming bar 0.
   void Update(const double open, const double high, const double low, const double close,
               const datetime barTime = 0,
               const double prevHigh = 0.0, const double prevLow = 0.0)
   {
      // Ret: C2 wick-sweeps OPPOSITE C1 extreme and closes body inside C1
      const bool retArm = IsRetArmOppositeSweep(open, high, low, close, barTime);

      if(m_bias == BIAS_NONE && m_await_after_50)
      {
         ResolveAwaitClosed(open, high, low, close, barTime, prevHigh, prevLow, retArm);
      }
      else if(retArm && (m_bias == BIAS_NONE ||
                         m_bias == BIAS_BREAKOUT_BEAR ||
                         m_bias == BIAS_BREAKOUT_BULL))
      {
         EnterRetFromOppositeSweep(high, low, barTime);
      }
      else if(m_bias == BIAS_NONE)
      {
         if(ClosedBeyondC1(close))
            CommitNewC1(open, high, low, close, barTime, prevHigh, prevLow);
         else if(TradesThroughC1BodyWithBias(low, high))
            RestoreOriginBias();
      }
      else if(IsRet())
      {
         if(ClosedBeyondC1(close))
            CommitNewC1(open, high, low, close, barTime, prevHigh, prevLow);
         // C3 / price through C1 body with Bias → original Bias stands
         else if(TradesThroughC1BodyWithBias(low, high) || StartsBreakingWithBias(low, high))
            RestoreOriginBias();
         else if(ShouldEnterAwaitFromActiveBias() &&
                 HitsC150AgainstBias(high, low, close))
            EnterAwaitAfter50();
         else
            ApplyRetFlipToOriginClosed(open, high, low, close, barTime);
      }
      else if(m_bias == BIAS_BREAKOUT_BEAR || m_bias == BIAS_BREAKOUT_BULL)
      {
         if(ClosedBeyondC1(close))
            CommitNewC1(open, high, low, close, barTime, prevHigh, prevLow);
         else if(TradesThroughC1BodyWithBias(low, high))
            RestoreOriginBias();
         else if(ShouldEnterAwaitFromActiveBias() &&
                 HitsC150AgainstBias(high, low, close))
            EnterAwaitAfter50();
      }

      // Same closed bar: if we just entered wait, still allow resolve
      if(m_await_after_50 && m_bias == BIAS_NONE)
         ResolveAwaitClosed(open, high, low, close, barTime, prevHigh, prevLow, retArm);

      NoteMidTouchClosed(high, low, barTime);

      // C2 = the Ret sweeper (also set inside EnterRetFromOppositeSweep)
      if(retArm && m_bias != BIAS_NONE &&
         barTime > 0 && barTime != m_c1_time && BodyInsideC1(open, close))
         SetC2(barTime, high, low);
   }

   bool TryInternalCRTAgainst(const double open, const double high, const double low,
                              const double close, const datetime barTime,
                              const double rHigh, const double rLow, const double rClose,
                              const datetime rTime)
   {
      if(barTime > 0 && barTime == m_c1_time)
         return(false);
      if(rHigh < rLow)
         return(false);

      // After Ret→50 wait: sweep inner extreme opposite Bias → origin locks
      if(m_await_after_50 && m_bias == BIAS_NONE && m_c1_side != 0)
      {
         if(!(rHigh < m_high && rLow > m_low))
            return(false); // ref must be inside C1

         // Bear wait: wick-sweep inner high. Bull wait: wick-sweep inner low.
         const bool innerSweep =
            (m_c1_side < 0 && IsWickSweepHigh(open, high, close, rHigh) && close > rLow) ||
            (m_c1_side > 0 && IsWickSweepLow(open, low, close, rLow) && close < rHigh);

         if(innerSweep)
         {
            NoteSweep((m_c1_side < 0 ? rHigh : rLow), rTime, barTime);
            ResolveAwaitToOrigin();
            if(BodyInsideC1(open, close))
               SetC2(barTime, high, low);
            return(true);
         }
         return(false);
      }

      if(!m_mid_reached)
         return(false);
      // Entire body of sweeper must be inside C1
      if(!BodyInsideC1(open, close))
         return(false);
      if(!CloseInsideC1(rClose))
         return(false);

      // Wick beyond other candle; body did not take it → sweep = other extreme
      if(IsWickSweepHigh(open, high, close, rHigh) && close > rLow)
      {
         NoteSweep(rHigh, rTime, barTime);
         ContinueInSweeperDir(false);
         SetC2(barTime, high, low);
         return(true);
      }
      if(IsWickSweepLow(open, low, close, rLow) && close < rHigh)
      {
         NoteSweep(rLow, rTime, barTime);
         ContinueInSweeperDir(true);
         SetC2(barTime, high, low);
         return(true);
      }
      return(false);
   }

   BiasType GetBias()   const { return m_bias; }
   BiasType GetOrigin() const { return m_origin; }
   int      GetC1Side() const { return m_c1_side; }
   double   GetHigh() const { return m_high; }
   double   GetLow()  const { return m_low; }
   double   GetMid()  const { return m_mid; }
   double   GetOpen() const { return m_open; }
   double   GetClose() const { return m_close; }
   double   GetC1High() const { return m_high; }
   double   GetC1Low()  const { return m_low; }
   double   GetC1Mid()  const { return m_mid; }
   bool     MidReached() const { return m_mid_reached; }
   bool     AwaitAfter50() const { return m_await_after_50; }

   bool IsBull()  const { return m_bias == BIAS_RETRACEMENT_BULL || m_bias == BIAS_BREAKOUT_BULL; }
   bool IsBear()  const { return m_bias == BIAS_RETRACEMENT_BEAR || m_bias == BIAS_BREAKOUT_BEAR; }
   bool HasBias() const { return m_bias != BIAS_NONE; }
   bool HasC1()   const { return m_c1_time > 0 && m_high >= m_low; }

   int DolSide() const
   {
      if(m_c1_side != 0)
         return(m_c1_side);
      if(m_origin == BIAS_BREAKOUT_BULL)
         return(+1);
      if(m_origin == BIAS_BREAKOUT_BEAR)
         return(-1);
      if(m_close > m_open)
         return(+1);
      if(m_close < m_open)
         return(-1);
      return(0);
   }

   // Live mirror: body-with-Bias → origin; Ret/BO into 50 → wait.
   void ApplyLiveRules(const double bid, const double ask,
                       const double barHigh = 0.0, const double barLow = 0.0)
   {
      if(bid <= 0.0 || ask <= 0.0 || !HasC1())
         return;

      const double quoteHi = MathMax(bid, ask);
      const double quoteLo = MathMin(bid, ask);
      const double hi = (barHigh > 0.0 ? MathMax(barHigh, quoteHi) : quoteHi);
      const double lo = (barLow > 0.0 ? MathMin(barLow, quoteLo) : quoteLo);

      // Through C1 body with covering Bias → original Bias stands
      if(TradesThroughC1BodyWithBias(lo, hi))
      {
         if(m_await_after_50)
            ResolveAwaitToOrigin();
         else
         {
            RestoreOriginBias();
            ClearAwaitAfter50();
         }
         return;
      }

      if(m_await_after_50)
      {
         if(m_bias == BIAS_NONE &&
            (StartsBreakingWithBias(lo, hi) || TradesThroughC1BodyWithBias(lo, hi)))
            ResolveAwaitToOrigin();
         return;
      }

      // Either side: trade into C1-50 against Bias → Waiting (once per C1)
      const double px = 0.5 * (bid + ask);
      if(ShouldEnterAwaitFromActiveBias() && HitsC150AgainstBias(hi, lo, px))
      {
         EnterAwaitAfter50();
         return;
      }
   }

   datetime GetC1Time() const { return m_c1_time; }
   datetime GetC2Time() const { return(HasDistinctC2() ? m_c2_time : 0); }
   // Red line only when C2 exists — candle 2 is always the sweeper.
   bool     HasSweep() const
   {
      return(m_sweep_price > 0.0 && m_sweep_swept > 0 && HasDistinctC2());
   }
   double   GetSweepPrice() const { return m_sweep_price; }
   datetime GetSweepSweptTime() const { return m_sweep_swept; }
};

#endif
//+------------------------------------------------------------------+
