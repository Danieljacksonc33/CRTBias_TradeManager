#ifndef CRT_OTE_PRICE_BAND_MQH
#define CRT_OTE_PRICE_BAND_MQH

bool CRT_OteExecutionModeSupported(const long mode)
{
   return(mode == SYMBOL_TRADE_EXECUTION_REQUEST ||
          mode == SYMBOL_TRADE_EXECUTION_INSTANT);
}

bool CRT_OteLimitModeSupported(const long mode)
{
   return(mode == SYMBOL_TRADE_EXECUTION_MARKET ||
          mode == SYMBOL_TRADE_EXECUTION_EXCHANGE);
}

bool CRT_OteLimitCapabilities(const long modes, const long expirations)
{
   return((modes & SYMBOL_ORDER_LIMIT) != 0 && (modes & SYMBOL_ORDER_SL) != 0 &&
          (modes & SYMBOL_ORDER_TP) != 0 &&
          (expirations & SYMBOL_EXPIRATION_SPECIFIED) != 0);
}

bool CRT_OteLimitDefinitivelyRejected(const uint retcode, const ulong order,
                                      const ulong deal)
{
   if(order != 0 || deal != 0)
      return(false);
   return(retcode == TRADE_RETCODE_REJECT || retcode == TRADE_RETCODE_INVALID ||
          retcode == TRADE_RETCODE_INVALID_VOLUME ||
          retcode == TRADE_RETCODE_INVALID_PRICE ||
          retcode == TRADE_RETCODE_INVALID_STOPS ||
          retcode == TRADE_RETCODE_INVALID_EXPIRATION ||
          retcode == TRADE_RETCODE_INVALID_FILL ||
          retcode == TRADE_RETCODE_TRADE_DISABLED ||
          retcode == TRADE_RETCODE_MARKET_CLOSED ||
          retcode == TRADE_RETCODE_NO_MONEY);
}

bool CRT_OteReadyOrderAccepted(const bool sent, const uint retcode,
                               const ulong order, const ulong deal)
{
   return(sent && (retcode == TRADE_RETCODE_PLACED ||
                   retcode == TRADE_RETCODE_DONE ||
                   retcode == TRADE_RETCODE_DONE_PARTIAL) &&
          (order != 0 || deal != 0));
}

bool CRT_OteLimitPrice(const long mode, const bool isBuy, const double quote,
                       const double stop, const double midpoint, const double tp,
                       const double minDist, const double tick, const int digits,
                       double &limit)
{
   limit = 0.0;
   if(!CRT_OteLimitModeSupported(mode) || digits < 0 || digits > 8 ||
      !MathIsValidNumber(quote) || !MathIsValidNumber(stop) ||
      !MathIsValidNumber(midpoint) || !MathIsValidNumber(tp) ||
      !MathIsValidNumber(minDist) || !MathIsValidNumber(tick) ||
      quote <= 0.0 || stop <= 0.0 || midpoint <= 0.0 ||
      tp <= 0.0 || tick <= 0.0 || minDist < 0.0)
      return(false);
   const double stopTicks = stop / tick;
   if(!MathIsValidNumber(stopTicks) || stopTicks > 9007199254740991.0 ||
      NormalizeDouble(MathRound(stopTicks) * tick, digits) != stop)
      return(false);
   const double threshold = (2.0 * midpoint + 5.0 * stop) / 7.0;
   const double gap = mode == SYMBOL_TRADE_EXECUTION_MARKET ? minDist + tick : 0.0;
   const double cap = isBuy ? MathMin(quote - gap, threshold)
                            : MathMax(quote + gap, threshold);
   const double ticks = cap / tick;
   if(!MathIsValidNumber(ticks) || ticks <= 0.0 || ticks > 9007199254740991.0)
      return(false);
   double units = isBuy ? MathFloor(ticks) : MathCeil(ticks);
   for(int i = 0; i < 3; i++)
   {
      const double gridPrice = units * tick;
      const double candidate = NormalizeDouble(gridPrice, digits);
      if(candidate <= 0.0 || !MathIsValidNumber(candidate) ||
         MathAbs(gridPrice - candidate) > tick * 1.0e-8)
         return(false);
      const bool valid = isBuy
         ? (candidate <= quote - gap && candidate > stop + minDist &&
            tp > candidate + minDist && midpoint > candidate &&
            2.0 * (midpoint - candidate) >= 5.0 * (candidate - stop))
         : (candidate >= quote + gap && candidate < stop - minDist &&
            tp < candidate - minDist && midpoint < candidate &&
            2.0 * (candidate - midpoint) >= 5.0 * (stop - candidate));
      if(valid)
      {
         limit = candidate;
         return(true);
      }
      units += isBuy ? -1.0 : 1.0;
   }
   return(false);
}

bool CRT_OteBandValid(const bool isBuy, const double price,
                      const double stop, const double midpoint,
                      const double tp, const double minDist,
                      const double point, const int deviation)
{
   const double delta = point * deviation;
   const double low = price - delta;
   const double high = price + delta;
   if(deviation < 0 || !MathIsValidNumber(low) || !MathIsValidNumber(high) ||
      low <= 0.0)
      return(false);
   if(isBuy)
      return(low > stop && stop < low - minDist &&
             tp > high + minDist && midpoint > high &&
             midpoint - high >= 2.0 * (high - stop));
   return(high < stop && stop > high + minDist &&
          tp < low - minDist && midpoint < low &&
          low - midpoint >= 2.0 * (stop - low));
}

bool CRT_OtePriceBand(const long mode, const bool isBuy, const double price,
                      const double stop, const double midpoint, const double tp,
                      const double minDist, const double point,
                      const double tick, const int digits,
                      const int maxDeviation, int &deviation,
                      double &worstPrice)
{
   deviation = 0;
   worstPrice = 0.0;
   if(!CRT_OteExecutionModeSupported(mode) || maxDeviation < 0 ||
      digits < 0 || digits > 8 ||
      !MathIsValidNumber(price) || !MathIsValidNumber(stop) ||
      !MathIsValidNumber(midpoint) || !MathIsValidNumber(tp) ||
      !MathIsValidNumber(minDist) || !MathIsValidNumber(point) ||
      !MathIsValidNumber(tick) || price <= 0.0 || stop <= 0.0 ||
      midpoint <= 0.0 || tp <= 0.0 || minDist < 0.0 ||
      point <= 0.0 || tick <= 0.0)
      return(false);

   const double priceTicks = price / tick;
   const double stopTicks = stop / tick;
   if(!MathIsValidNumber(priceTicks) || !MathIsValidNumber(stopTicks) ||
      priceTicks > 9007199254740991.0 || stopTicks > 9007199254740991.0 ||
      NormalizeDouble(MathRound(priceTicks) * tick, digits) != price ||
      NormalizeDouble(MathRound(stopTicks) * tick, digits) != stop ||
      !CRT_OteBandValid(isBuy, price, stop, midpoint, tp, minDist, point, 0))
      return(false);

   int low = 0, high = maxDeviation;
   while(low < high)
   {
      const int candidate = low + (int)(((long)high - low + 1) / 2);
      if(CRT_OteBandValid(isBuy, price, stop, midpoint, tp, minDist, point, candidate))
         low = candidate;
      else
         high = candidate - 1;
   }
   deviation = low;
   worstPrice = price + (isBuy ? 1.0 : -1.0) * point * deviation;
   return(true);
}

bool CRT_OteReportedFillValid(const bool isBuy, const double requestedPrice,
                              const double actualPrice, const double actualVolume,
                              const double requestedVolume, const double stop,
                              const double midpoint, const double tp,
                              const double minDist, const double point,
                              const int deviation)
{
   const double delta = point * deviation;
   return(MathIsValidNumber(actualPrice) && MathIsValidNumber(actualVolume) &&
          actualVolume > 0.0 && actualVolume <= requestedVolume &&
          actualPrice >= requestedPrice - delta &&
          actualPrice <= requestedPrice + delta &&
          CRT_OteBandValid(isBuy, actualPrice, stop, midpoint, tp, minDist, point, 0));
}

#endif
