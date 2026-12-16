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
| **Trade manager + OTE** | Optional OTE/OTE2 entries, CRT-tagged position management, and a bias-alignment close guard |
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
- Manual positions are managed by the trade manager; OTE entries are optional.
- EA manages RR steps: **1R** half-SL → **1.5R** BE → **2R** lock +0.5R → **3R** momentum → swing trail.
- Toggle with `InpMTAEnable`.
- Ball blinks while a matching position **or** pending exists.

### Google Sheet setup
Set `InpCrtSheetUrl` in the EA inputs to your own Apps Script web-app URL. The public source leaves this input empty to avoid publishing access to a private sheet.

### OTE in Strategy Tester
- OTE entries require broker-enforced price bounds. Request and Instant execution use a bounded fill-or-kill order with at least 1:2 to the midpoint across the allowed price band. Market and Exchange execution use a limit order expiring after five seconds, with at least 1:2.5 to the midpoint at the submitted price. Orders are skipped if the broker does not support the required order and expiration modes. A gap can fill a limit through the stop, and the submitted-price buffer does not guarantee the actual fill's RR.
- The actual OTE2 fill is rechecked against the original stop and CRT midpoint before OTE1 can enter. A fill below 1:2 blocks OTE1 and is logged; it is not automatically closed. A gap or broker execution anomaly can still leave an existing fill below 1:2.
- A new OTE2 setup is considered only when its sweeper closes after the EA starts, on the closing second or the following second, with a fresh quote for that symbol. A late scan, reconnection, or historical setup is skipped; an existing OTE2 can still permit its OTE1 retracement leg. The planned OTE1 and the OTE2 price must both meet the midpoint 1:2 rule.
- In the Sandbox tester, `InpEnableCrtEntryInTester` and `InpEnableModel1EntryInTester` both default to **true**. OTE entries still require the appropriate broker order and expiration capabilities. MT5's built-in tester shows one combined account-equity graph when both strategies trade in the same run.
- Enable **Visual mode** to see the chart drawings. CISD and TP/SL levels are shown with labeled OTE1 and OTE2 entry levels.
- OTE2 requires at least **1:2 reward-to-risk from its executable entry to the CRT midpoint**, using the sweeper extreme as the stop. OTE1 also requires at least 1:2 to the midpoint. There is no upper RR limit.
- At the midpoint the OTE runner activates the M2 swing trailer without a partial close and retries moving the stop to the midpoint when the broker permits. The stop target is persisted for an open runner. The existing runner removes the full-CRT broker take-profit; in the Manager, the trade manager must be enabled.
- The first eligible OTE setup enters without a comparison delay. While its OTE positions remain open, other setups on the same instrument or these explicitly paired instruments are blocked: EURUSD/GBPUSD, AUDUSD/NZDUSD, EURUSD/AUDUSD, XAUUSD/XAGUSD, NAS100/US500, NAS100/US30 and US500/US30. OTE1 and OTE2 from the same setup may coexist; Model 1 and manual positions do not trigger this block.
- Independent OTE legs require an MT5 hedging account. The correlation gate coordinates EAs within one terminal; separate terminals do not share its lock. An uncertain order or a gate storage error leaves new OTE entries locked until the order and gate state are reconciled.
- A related position or order using an OTE magic number but an unrecognized broker comment blocks new entries because its setup identity is uncertain. Such a position may also require manual management; the EA cannot safely reconstruct its OTE identity from the comment alone.
- Both OTE entry managers scan H1 and H2 CRT setups, using M5 for CISD confirmation and entry timing. For these two setup timeframes, the sweeper candle's open time must fall inside an existing New York session: London 02:00–03:59, London Break 05:00–07:59, or New York 09:00–11:59. Other OTE setup timeframes keep their existing session behavior.
- OTE setups are created and journaled only when their CRT side matches the active per-symbol Bias; Ret Bias is used only while Bias is waiting. If both are waiting, no setup is created.
- `InpForceCloseMisalignedOte` defaults to **true**. It closes CRT-tagged OTE/OTE2 positions when the current per-symbol Bias (or Ret Bias while Bias is waiting) no longer allows their direction. It does not close manual or unrelated positions.

The CSV keeps chart-price outcomes as setup observations, not broker results. For new rows, its comment separately reports broker-confirmed OTE legs and, when available, signed price-movement R based on entry and exit VWAP and the entry order's initial stop. Missing or ambiguous broker history is reported as unavailable. The final sum is shown only after a durable setup seal and confirmed broker closes. Older rows without account/symbol attribution are not retroactively assigned broker results. Previously activated rows lacking saved broker position identifiers remain unavailable rather than being sealed from incomplete restart evidence.

New journal rows and trade alerts are created only after the fresh OTE2 setup passes the entry checks, including when automatic trading is off. Entry time is recorded from a confirmed broker fill, not a chart retest. Ready alerts show the symbol, side, requested entry, stop, midpoint and full target; a limit entry is not a guaranteed fill. Bias and preliminary CISD notifications are suppressed, while high-impact news alerts remain. Existing journal rows are not deleted or retroactively requalified.

When automatic trading is enabled, rejected or unidentified broker requests do not produce ready alerts. A chart-price touch alone does not retire tracking while an OTE position is still open.

Legacy journal rows without account attribution are retained locally but are not sent to the sheet again; existing sheet rows are not removed. A ready signal on a non-writer chart may still be missing from the journal. With trading disabled, separate ready observations do not constitute broker positions and do not hold the exposure gate open.

The sheet's `Time` column is the most recent row update, not proof of a new trade. `Dashboard\GoogleSheet_AppsScript.gs` serializes writes, preserves other tabs and extra columns, and does not infer a broker result from a chart comment. Updating this file locally does not update an existing Apps Script deployment. The `InpCrtJournalFresh` input explicitly requests a journal reset; leave it off to preserve history.

The writer can automatically seal a setup after broker-confirmed OTE2 and all other activated legs close, using the entry gate's maintenance lock and rechecking broker history under that lock. This runs in Strategy Tester. In live use it is disabled by default: enable `InpCrtJournalAutoSealExclusive` only after confirming that **all** OTE senders on the account use this gate and seal and that independent terminals or older EA versions cannot send. Otherwise the writer cannot prove the setup cannot reopen and leaves the total unavailable.

The journal also provides `CRT_JournalSealReadState` and `CRT_JournalSealSetupUnderExclusiveGate`. Every OTE sender must check `CRT_JournalSealReadState(symbol, tf, confirmation, magic, sealed)` **under the shared entry gate**, blocking on either a false return or `sealed`. After all positions are closed and every accepted or uncertain request has settled, a lifecycle owner may call `CRT_JournalSealSetupUnderExclusiveGate(symbol, tf, confirmation, magic, everySenderFenced, noRequestInFlight, ote1PositionId, ote2PositionId)` while still holding that gate. IDs are broker position identifiers (`DEAL_POSITION_ID`), with zero only for an unfilled leg. Both attestations require actual guarantees. A chart-price touch, `xmlDone`, virtual retest, or an order submission alone is not proof. Seals are terminal-local and shared by charts; independent terminals must be permanently fenced separately. The writer picks up a seal on its next refresh (at most the normal 120-second heartbeat). Do not remove or bypass an unreadable or partial seal to allow another send.

When Strategy Tester does not provide an account login or server, journal identity uses the same tester-only fallback as the OTE gate; live accounts still require both values.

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
| `InpTakeTrades` | false | Allow live OTE/OTE2 entries when price protection is supported |
| `InpTesterTakeTrades` | true | Allow tester OTE/OTE2 entries when price protection is supported |
| `InpForceCloseMisalignedOte` | true | Close CRT-tagged OTE positions when their side is no longer allowed by Bias/Ret Bias |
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
