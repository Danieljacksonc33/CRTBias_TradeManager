//+------------------------------------------------------------------+
//| CRT_TradeTime.mqh — Model One trading windows (New York clock)   |
//| All windows are America/New_York (EST/EDT).                      |
//|   London:       02:00 – 03:59 NY                                 |
//|   London Break: 05:00 – 07:59 NY                                 |
//|   New York:     09:00 – 11:59 NY                                 |
//| Chart shades are visual-only — never gate takes / CISD / DOL.    |
//| Requires CRT_Entry helpers: CRT_CalTime / CRT_NthSunday.         |
//+------------------------------------------------------------------+
#ifndef CRT_TRADE_TIME_MQH
#define CRT_TRADE_TIME_MQH

#define CRT_TT_SH_PREFIX "CRT_TT_SH_"

input group "=== CRT Trade Time shades (NY clock) ==="
input bool  InpCRTTradeTimeShade   = true;                 // Draw session shades on chart
input color InpCRTShadeLondon      = C'40,90,160';         // London 02:00–03:59
input color InpCRTShadeLondonBreak = C'110,70,140';        // London Break 05:00–07:59
input color InpCRTShadeNewYork     = C'40,120,90';         // New York 09:00–11:59

enum ENUM_CRT_TRADE_SESSION
{
   CRT_TS_NONE = 0,
   CRT_TS_LONDON,
   CRT_TS_LONDON_BREAK,
   CRT_TS_NEW_YORK
};

class CCRTTradeTime
{
private:
   // Window edges as minutes from NY midnight. Start inclusive, end exclusive
   // except London which runs through 03:59 inclusive (end = 04:00 exclusive).
   int m_lonStartMin;   // 02:00
   int m_lonEndMin;     // 04:00 (exclusive) → through 03:59
   int m_brkStartMin;   // 05:00
   int m_brkEndMin;     // 08:00 (exclusive) → through 07:59
   int m_nyStartMin;    // 09:00
   int m_nyEndMin;      // 12:00 (exclusive) → through 11:59
   datetime m_lastShadeDraw;

   // America/New_York DST (US rules; MQL5 has no IANA tz database).
   bool EasternIsDaylight(const datetime utc) const
   {
      MqlDateTime g;
      TimeToStruct(utc, g);
      const datetime startUtc = CRT_CalTime(g.year, 3, CRT_NthSunday(g.year, 3, 2), 7);
      const datetime endUtc   = CRT_CalTime(g.year, 11, CRT_NthSunday(g.year, 11, 1), 6);
      return(utc >= startUtc && utc < endUtc);
   }

   int EasternOff(const datetime utc) const
   {
      return(EasternIsDaylight(utc) ? -4 * 3600 : -5 * 3600);
   }

   datetime UtcToBroker(const datetime utc) const
   {
      return(utc + (TimeCurrent() - TimeGMT()));
   }

   // NY wall clock → UTC for that Eastern calendar day (DST-safe double pass).
   datetime NyWallUtcForDay(const datetime utcAny, const int hour, const int minute) const
   {
      MqlDateTime w;
      TimeToStruct(utcAny + EasternOff(utcAny), w);
      datetime guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
                       - EasternOff(utcAny);
      guess = CRT_CalTime(w.year, w.mon, w.day, hour) + minute * 60
              - EasternOff(guess);
      return(guess);
   }

   // NY wall clock minutes since midnight for a UTC instant.
   int NyMinutes(const datetime utc) const
   {
      MqlDateTime n;
      TimeToStruct(utc + EasternOff(utc), n);
      return(n.hour * 60 + n.min);
   }

   bool InWindow(const datetime utc, const int startMin, const int endMin) const
   {
      if(endMin <= startMin)
         return(false);
      const int hm = NyMinutes(utc);
      return(hm >= startMin && hm < endMin);
   }

   string FmtHm(const int mins) const
   {
      const int h = mins / 60;
      const int m = mins % 60;
      return(StringFormat("%02d:%02d", h, m));
   }

   // Fixed names — only one London / Break / NY on the chart (replace yesterday).
   string ShadeName(const string tag) const
   {
      return(CRT_TT_SH_PREFIX + tag);
   }

   // Which NY calendar day owns this session box:
   // once today's open is reached → today replaces yesterday; until then keep yesterday.
   datetime ActiveDayUtcForSession(const datetime nowUtc, const int startMin) const
   {
      const datetime todayOpen = NyWallUtcForDay(nowUtc, startMin / 60, startMin % 60);
      if(nowUtc >= todayOpen)
         return(nowUtc); // today's session has started (live or done) — replace yesterday
      return(nowUtc - 86400); // keep yesterday until this session opens again
   }

   // High/low printed during [t0, t1) on M15. Live window stops at now.
   // Height ends with the session — next session gets its own extremes.
   bool SessionExtremes(const datetime t0Broker, const datetime t1Broker,
                        double &hi, double &lo) const
   {
      hi = 0.0;
      lo = 0.0;
      if(t0Broker <= 0 || t1Broker <= t0Broker)
         return(false);

      datetime end = t1Broker;
      const datetime now = TimeCurrent();
      if(t0Broker > now)
         return(false); // session not started yet
      if(end > now)
         end = now;     // live: grow with price until session ends

      SymbolSelect(_Symbol, true);
      double dummy[];
      CopyClose(_Symbol, PERIOD_M15, 0, 96, dummy);

      const int bars = iBars(_Symbol, PERIOD_M15);
      const int lim = MathMin(bars - 1, 512);
      bool any = false;
      for(int sh = 0; sh <= lim; sh++)
      {
         const datetime t = iTime(_Symbol, PERIOD_M15, sh);
         if(t <= 0)
            continue;
         if(t >= end)
            continue;
         if(t < t0Broker)
            break;

         const double h = iHigh(_Symbol, PERIOD_M15, sh);
         const double l = iLow(_Symbol, PERIOD_M15, sh);
         if(h <= 0.0 || l <= 0.0)
            continue;
         if(!any)
         {
            hi = h;
            lo = l;
            any = true;
         }
         else
         {
            if(h > hi)
               hi = h;
            if(l < lo)
               lo = l;
         }
      }
      return(any && hi > lo);
   }

   void PutShade(const string name, const datetime t0Broker, const datetime t1Broker,
                 const double hi, const double lo, const color clr) const
   {
      if(name == "" || t0Broker <= 0 || t1Broker <= t0Broker || hi <= lo)
         return;

      // Right edge = session end (or now while live inside the window).
      datetime right = t1Broker;
      const datetime now = TimeCurrent();
      if(right > now && t0Broker <= now)
         right = now;
      if(right <= t0Broker)
         return;

      if(ObjectFind(0, name) < 0)
      {
         ObjectCreate(0, name, OBJ_RECTANGLE, 0, t0Broker, hi, right, lo);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, name, OBJPROP_BACK, true);
         ObjectSetInteger(0, name, OBJPROP_FILL, true);
         ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
         ObjectSetInteger(0, name, OBJPROP_ZORDER, 0);
         ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, name, 0, t0Broker, hi);
      ObjectMove(0, name, 1, right, lo);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_FILL, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
   }

   void PutShadeLabel(const string name, const datetime t0Broker, const datetime t1Broker,
                      const double hi, const string title, const string clockNy,
                      const color clr) const
   {
      if(name == "" || t0Broker <= 0 || hi <= 0.0)
         return;

      datetime right = t1Broker;
      const datetime now = TimeCurrent();
      if(right > now && t0Broker <= now)
         right = now;
      const datetime mid = t0Broker + (datetime)((right - t0Broker) / 2);
      const string text = title + "\n" + clockNy + " NY";

      if(ObjectFind(0, name) < 0)
      {
         ObjectCreate(0, name, OBJ_TEXT, 0, mid, hi);
         ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, name, OBJPROP_BACK, false);
         ObjectSetString(0, name, OBJPROP_FONT, "Arial");
         ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LOWER);
         ObjectSetInteger(0, name, OBJPROP_ZORDER, 2);
         ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
      }
      ObjectMove(0, name, 0, mid, hi);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
   }

   // One box per session: when that session opens today, it moves over yesterday's.
   void DrawActiveSession(const string tag, const int startMin, const int endMin,
                          const string title, const string clockNy, const color clr) const
   {
      const datetime nowUtc = TimeGMT();
      const datetime dayUtc = ActiveDayUtcForSession(nowUtc, startMin);
      const datetime u0 = NyWallUtcForDay(dayUtc, startMin / 60, startMin % 60);
      const datetime u1 = NyWallUtcForDay(dayUtc, endMin / 60, endMin % 60);
      const datetime t0 = UtcToBroker(u0);
      const datetime t1 = UtcToBroker(u1);
      const string box = ShadeName(tag);
      const string lbl = box + "_LBL";

      double hi = 0.0, lo = 0.0;
      if(!SessionExtremes(t0, t1, hi, lo))
      {
         ObjectDelete(0, box);
         ObjectDelete(0, lbl);
         return;
      }
      PutShade(box, t0, t1, hi, lo, clr);
      PutShadeLabel(lbl, t0, t1, hi, title, clockNy, clr);
   }

   void DrawRollingSessions() const
   {
      // All three stay on chart; each replaces only itself when its NY open hits.
      DrawActiveSession("L", m_lonStartMin, m_lonEndMin,
                        "London",
                        FmtHm(m_lonStartMin) + "-" + FmtHm(m_lonEndMin - 1),
                        InpCRTShadeLondon);
      DrawActiveSession("B", m_brkStartMin, m_brkEndMin,
                        "London Break",
                        FmtHm(m_brkStartMin) + "-" + FmtHm(m_brkEndMin - 1),
                        InpCRTShadeLondonBreak);
      DrawActiveSession("N", m_nyStartMin, m_nyEndMin,
                        "New York",
                        FmtHm(m_nyStartMin) + "-" + FmtHm(m_nyEndMin - 1),
                        InpCRTShadeNewYork);
   }

public:
   CCRTTradeTime()
   {
      // Defaults — all New York time.
      m_lonStartMin = 2 * 60;          // 02:00
      m_lonEndMin   = 4 * 60;          // 04:00 exclusive → through 03:59
      m_brkStartMin = 5 * 60;          // 05:00
      m_brkEndMin   = 8 * 60;          // 08:00 exclusive → through 07:59
      m_nyStartMin  = 9 * 60;          // 09:00
      m_nyEndMin    = 12 * 60;         // 12:00 exclusive → through 11:59
      m_lastShadeDraw = 0;
   }

   void Init()
   {
      m_lastShadeDraw = 0;
      ClearShades();      // wipe old multi-day leftovers
      UpdateShades(true); // one London + Break + NY (rolling replace)
   }

   void Deinit()
   {
      ClearShades();
      m_lastShadeDraw = 0;
   }

   // Visual-only — deletes CRT_TT_SH_* rectangles. Does not touch takes/CISD/DOL.
   void ClearShades() const
   {
      ObjectsDeleteAll(0, CRT_TT_SH_PREFIX);
   }

   // Visual-only chart shades for London / LondonBreak / NewYork.
   void UpdateShades(const bool force = false)
   {
      if(!InpCRTTradeTimeShade)
      {
         ClearShades();
         return;
      }

      const datetime now = TimeGMT();
      // Throttle when idle; while a session is live, refresh often so height tracks price.
      const bool live = (Session(now) != CRT_TS_NONE);
      const int gap = (live ? 5 : 60);
      if(!force && m_lastShadeDraw > 0 && (now - m_lastShadeDraw) < gap)
         return;
      m_lastShadeDraw = now;

      // One London + one Break + one NY. Each moves forward when its open arrives.
      DrawRollingSessions();
   }

   //--- London: 2:00 AM – 3:59 AM New York
   bool London(const datetime utc) const
   {
      return(InWindow(utc, m_lonStartMin, m_lonEndMin));
   }
   bool London() const { return(London(TimeGMT())); }

   //--- London Break: 5:00 AM – 7:00 AM New York
   bool LondonBreak(const datetime utc) const
   {
      return(InWindow(utc, m_brkStartMin, m_brkEndMin));
   }
   bool LondonBreak() const { return(LondonBreak(TimeGMT())); }

   //--- New York: 9:00 AM – 11:00 AM New York
   bool NewYork(const datetime utc) const
   {
      return(InWindow(utc, m_nyStartMin, m_nyEndMin));
   }
   bool NewYork() const { return(NewYork(TimeGMT())); }

   // Any Model One trading window open now.
   bool Allow(const datetime utc) const
   {
      return(London(utc) || LondonBreak(utc) || NewYork(utc));
   }
   bool Allow() const { return(Allow(TimeGMT())); }

   // Which window owns this UTC instant (priority: London → Break → NY).
   ENUM_CRT_TRADE_SESSION Session(const datetime utc) const
   {
      if(London(utc))
         return(CRT_TS_LONDON);
      if(LondonBreak(utc))
         return(CRT_TS_LONDON_BREAK);
      if(NewYork(utc))
         return(CRT_TS_NEW_YORK);
      return(CRT_TS_NONE);
   }
   ENUM_CRT_TRADE_SESSION Session() const { return(Session(TimeGMT())); }

   string SessionName(const ENUM_CRT_TRADE_SESSION s) const
   {
      if(s == CRT_TS_LONDON)
         return("London");
      if(s == CRT_TS_LONDON_BREAK)
         return("LondonBreak");
      if(s == CRT_TS_NEW_YORK)
         return("NewYork");
      return("None");
   }

   // Accessors (minutes from NY midnight) — for UI / logs.
   int LondonStartMin() const { return(m_lonStartMin); }
   int LondonEndMin()   const { return(m_lonEndMin); }
   int BreakStartMin()  const { return(m_brkStartMin); }
   int BreakEndMin()    const { return(m_brkEndMin); }
   int NyStartMin()     const { return(m_nyStartMin); }
   int NyEndMin()       const { return(m_nyEndMin); }
};

bool CRT_IsOteSweeperInSessionUtc(const datetime utc)
{
   if(utc <= 0)
      return(false);
   CCRTTradeTime sessions;
   return(sessions.Allow(utc));
}

#endif
//+------------------------------------------------------------------+
