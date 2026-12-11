# CRTBias Trade Manager (Sandbox for Toto)

**MetaTrader 5 Expert Advisor** — CRT scanner, Turtle Bias / Ret, DOL, sessions, news, risk, and trade management.  
This repo is the **sandbox** where Toto is trained; proven modules port to [Turtle-EA / Toto](https://github.com/Danieljacksonc33/Turtle-EA).

[![MT5](https://img.shields.io/badge/Platform-MetaTrader%205-blue)](https://www.metatrader5.com/)
[![Language](https://img.shields.io/badge/Language-MQL5-orange)](https://www.mql5.com/)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

> **Status board:** see **[ROADMAP.md](ROADMAP.md)** for done vs next. Quick ticks: [FEATURES.md](FEATURES.md).

> Trading software. Not financial advice. Use at your own risk.

---

## What it does

```
┌──────────────────────────────────────────────────────────────────────────┐
│  MT5 CHART (any pair / TF)                                               │
│                                                                          │
│   Comment dashboard                         Bar countdown      05:23     │
│   ┌─────────────────────────┐               (top-right)                  │
│   │ CRT SCANNER | PERIOD_H1 │                                            │
│   │ Watching: 40+ pairs     │                                            │
│   │ BUY:  EURUSDm  GBPJPYm  │     CRT High ─────────── H 1.08520        │
│   │ SELL: XAUUSDm  USDJPYm  │     Key (FVG) ········· FVG 1.08410       │
│   │ Chart: BUY | Key: FVG   │     CRT Low  ─────────── L 1.08290        │
│   └─────────────────────────┘                                            │
│                                                    H / L / KEY prices    │
│   ● ball (blinks if position/pending)                    B               │
│                                                        BUY               │
└──────────────────────────────────────────────────────────────────────────┘
         │                              │
         ▼                              ▼
   Phone / email alert           Trade manager (manual entries only)
   "CRT BUY H4 EURUSDm"          1R → half SL · 1.5R BE · 2R lock · 3R trail
```

| Module | Role |
|--------|------|
| **CRT engine** | Range → sweep → unmitigated key → body close → confirmed BUY/SELL |
| **Scanner** | Watches a built-in multi-pair list on the **chart timeframe** |
| **Lines + HUD** | CRT High/Low, yellow key line, prices beside the B/S letter |
| **Alerts (H4+)** | Popup / push / email when a **new** bias confirms on H4 and above |
| **Trade manager** | Manages SL on open trades; never auto-enters |
| **Pending cancel** | Aligns pendings to the **highest-TF** CRT bias for that symbol |
| **Bar countdown** | Optional timer to current candle close |

---

## Quick start

1. Clone this repo into your MT5 `Experts` folder (or copy the folder):

```text
<Terminal Data>\MQL5\Experts\CRT_BiasEngine\
```

2. Open **MetaEditor** → `CRTBias_TradeManager.mq5` → **Compile (F7)**  
   Expect **0 errors**.

3. In MT5: **Navigator → Experts → CRTBias_TradeManager** → attach to a chart.

4. On the **Common** tab: enable **Allow Algo Trading**.  
   On the **Inputs** tab: leave defaults, or turn modules on/off (see below).

5. Toolbar: turn **Algo Trading** ON.

---

## How to use (day to day)

### Bias & scanner
- Attach on any symbol. The scanner TF **follows the chart** (H1, H4, D1, …).
- Comment list shows live BUY/SELL pairs only.
- Big **B** / **S** = confirmed bias on the chart symbol.
- Switch timeframe — dashboard and lines update with the chart.

### Lines & prices
- Blue CRT High / red CRT Low / gold key line when bias is live.
- Prices sit at the **lower-right**, left of the B/S letter (not on the lines).

### Alerts (don’t sit on the chart all day)
1. Tools → Options → **Notifications** → MetaQuotes ID + Test (phone).
2. Optional: Tools → Options → **Email**.
3. Inputs → **CRT Alerts (H4+)**:
   - `InpCRTAlertEnable = true`
   - Popup / Push / Email as you prefer.
4. Keep alerts enabled on **one chart** only (or rely on single-owner mode).

Example push: `CRT BUY H4 EURUSDm`

### Trade manager
- You enter manually (market or pending).
- EA manages RR steps: **1R** half-SL → **1.5R** BE → **2R** lock +0.5R → **3R** momentum → swing trail.
- Toggle with `InpMTAEnable`.
- Ball blinks while a matching position **or** pending exists.

### Bar countdown
- Inputs → **Bar countdown** → `InpBarCountdown` (first group).
- Shows time left until the current bar closes (top-right).

---

## Important inputs

| Input | Default | Meaning |
|-------|---------|---------|
| `InpBarCountdown` | true | Candle close countdown |
| `InpUseBuiltInWatch` | true | Full built-in pair list |
| `InpExtraPairs` | "" | Add symbols (keep short; MT5 input limit ~255) |
| `InpCRTLinesEnable` | true | Draw CRT / key lines |
| `InpCRTPriceLabels` | true | H / L / key prices by B/S |
| `InpCRTAlertEnable` | true | H4+ new-bias alerts |
| `InpCRTAlertPush` | true | Phone push |
| `InpCRTAlertEmail` | false | Email |
| `InpMTAEnable` | true | Trade manager |
| `InpCancelPendingOnBiasLoss` | true | Pending vs highest-TF CRT |
| `EnableDebug` | false | Verbose Experts log |

---

## Project layout

```text
CRT_BiasEngine/
├── CRTBias_TradeManager.mq5    # Main EA
├── README.md
├── LICENSE
├── .gitignore
└── Include/
    ├── CRT_*.mqh               # CRT engine, scanner, lines, alerts, countdown
    ├── KeyLevel_*.mqh          # FVG, OB, breaker, S/R, O/C, ATH
    ├── MTA_Inputs.mqh          # Trade manager inputs
    ├── MTA_Core.mqh            # Trade manager logic
    └── CF_Ball.mqh             # Activity ball
```

---

## Requirements

- MetaTrader 5 (hedging or netting; tested on Exness-style `m` suffixes)
- Algo Trading enabled
- For push: MT5 mobile + MetaQuotes ID
- For email: SMTP configured in MT5

---

## Disclaimer

This software is for **education and research**. Trading involves risk. Past bias patterns do not guarantee future results. You are solely responsible for your trades and risk settings.

---

## Author

Built for [Danieljacksonc33](https://github.com/Danieljacksonc33) — CRTBias+Trademanager.
