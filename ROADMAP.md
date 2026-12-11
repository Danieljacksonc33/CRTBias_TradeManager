# CRTBias Trade Manager — Product Roadmap & Status (Sandbox)

| | |
|---|---|
| **Role** | Sandbox / training ground for **Toto** |
| **Repository** | [CRTBias_TradeManager](https://github.com/Danieljacksonc33/CRTBias_TradeManager) |
| **Production twin** | [Turtle-EA / Toto](https://github.com/Danieljacksonc33/Turtle-EA) |
| **Platform** | MetaTrader 5 (MQL5) |
| **Last updated** | 2026-12-11 |

> **How to use this file:** Build features here first. When a feature is proven, port it to Toto, tick both roadmaps, commit, and push. GitHub is the scoreboard.

---

## Vision

Same product as **Toto**: Weekly bias, drawn liquidity, two entry models inside London / London Break / New York, true open (quarterly), news, spread, risk, SMT, alerts, and a multi-pair dashboard.

This repo is where rules are invented and hardened before a clean copy moves to Toto.

---

## Trading model (spec)

### Bias (Weekly primary)

| Rule | Detail |
|------|--------|
| Timeframe | Weekly by default; Daily / Monthly available |
| Break | Candle break → Bias bullish or bearish |
| Sweep flip | Sweep + break the other way → Bias changes (mirrored) |
| Ret Bias | Retracement shown separately; Take uses Bias **or** Ret |

### Drawn liquidity (DOL)

| Rule | Detail |
|------|--------|
| Tip | Last extreme of the active direction |
| Deeper marks | Ladder near the tip |
| Role | **Primary take-profit** for Entry 2 (weekly DOL) |

### Sessions (America/New_York)

| Session | Window (NY) |
|---------|-------------|
| London | 02:00 – 03:59 |
| London Break | 05:00 – 07:59 |
| New York | 09:00 – 11:59 |

Plus **London candle mark** at **0:45 CST/CDT** (M15) with H4 extremes labeled **1 / 2 / 3**.

### True open

Quarterly (and session) lines drawn. Both entry types must respect the quarterly line.

---

## Entry models

### Entry 1 — CRT *(core path live in this sandbox)*

1. Sweep of a high or low  
2. Close back inside the range  
3. Tap key zone: **FVG** / **S/R** / **open-close**  
4. CISD / Model 1A/1B continuation  
5. Side matches Turtle **Bias** or **Ret** (both Waiting → skip)  
6. **Still to wire:** true-open side filter + session hard gate  

### Entry 2 — Tap of levels 1 / 2 / 3 *(spec complete — not built)*

1. Inside **London**, **London Break**, or **New York**  
2. Price **taps** old extreme labeled **1**, **2**, or **3**  
3. Correct side of **quarterly true open**  
4. **Sell:** tap of old **highs** 1/2/3 **above** quarterly → **sell**  
5. **Buy:** tap of old **lows** 1/2/3 **below** quarterly → **buy**  
6. **Target:** weekly **drawn liquidity** (DOL)  

---

## Status — CRT sandbox

| # | Module | Status | Notes |
|---|--------|--------|-------|
| 1 | Bias | **Done** | Turtle bias copy + Bias/Ret take gate |
| 2 | Drawn liquidity | **Done** | DOL ladder on bias engine |
| 3 | Setup | **Done** | Scanner + state machine + key levels |
| 4 | Entry 1 (CRT) | **Done** | Sweep → close inside → key → CISD |
| 5 | Entry 2 (tap 1/2/3) | **Not done** | Spec locked; implement next |
| 6 | Exit | **Done** | TP1 / TP2 / BE / trail |
| 7 | Trade management | **Done** | Partials, BE, trail, pending helpers |
| 8 | Risk | **Done** | Deposit brackets + risk-per-entry |
| 9 | News | **Done** | HIGH; ± window; Central-time alert |
| 10 | SMT | **Not done** | — |
| 11 | Session shades | **Done** | Visual London / Break / NY |
| 12 | Session take gate | **Not done** | `TradeTime.Allow()` unused |
| 13 | Alerts | **Done** | CRT / setup / CISD + news |
| 14 | Spread | **Done** | Vs stop + Central blackout |
| 15 | True open draw | **Done** | Quarterly / session lines |
| 16 | True open gate | **Not done** | Not in `Take()` yet |
| 17 | London 0:45 CST | **Done** | Gold M15 + H4 1/2/3 |
| 18 | Multi-pair dashboard | **Done** | Scanner + dashboard / sheet |

### Checklist (sandbox)

- [x] Bias + Ret + take alignment  
- [x] DOL ladder  
- [x] Entry 1 — CRT / CISD  
- [x] Exit + trade management  
- [x] Risk  
- [x] News  
- [x] Spread  
- [x] Session shades  
- [x] True open drawing  
- [x] London 0:45 + levels 1/2/3 marks  
- [x] Multi-pair scan / dashboard  
- [x] Alerts (CRT + news)  
- [ ] **Entry 2** — tap 1/2/3 in session + quarterly; TP = weekly DOL  
- [ ] Session **hard take gate**  
- [ ] True open **hard entry filter**  
- [ ] SMT divergence  
- [ ] Port proven modules → Toto  

---

## Recommended next work (order)

1. **Entry 2** — detect tap of Model One levels 1/2/3 during session; require quarterly side; set TP to weekly DOL  
2. **Hard gates** — session window + true open on Entry 1 and Entry 2  
3. **SMT**  
4. **Port to Toto** — Entry 1, Entry 2, risk, spread, gates, alerts  
5. Keep both `ROADMAP.md` files in sync after each push  

---

## Workflow

```
Idea → implement in CRTBias_TradeManager
     → prove on chart
     → clean port to Toto (Turtle-EA)
     → tick both ROADMAPs → commit → push
```

Production roadmap: [Toto ROADMAP](https://github.com/Danieljacksonc33/Turtle-EA/blob/main/ROADMAP.md)

---

*Source of truth for sandbox done vs remaining. Update whenever a module ships.*
