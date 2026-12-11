# CRTBias Trade Manager — Feature Checklist (Sandbox)

**Role:** Sandbox / training ground for **Toto**. Build here first, then port clean copies to [Turtle-EA](https://github.com/Danieljacksonc33/Turtle-EA) (production name: Toto).

Same product vision as Toto. Checkboxes = full EA. Update + push so GitHub tracks progress.

Legend: `[x]` done · `[~]` partial · `[ ]` not done

---

## How the EA is meant to work

1. **Bias** from Weekly (primary) or Daily — breakout / sweep rules.
2. **Drawn liquidity** = tip of the active direction; deeper DOL2 next to it.
3. **Sessions (New York clock)** — trading windows:
   - London: **02:00–03:59**
   - London Break: **05:00–07:59**
   - New York: **09:00–11:59**
4. **London candle mark** at **0:45 CST/CDT** (M15).
5. **True Open** — CRT entries must respect true open.
6. **Setup → Entry → Exit → Trade / Risk**, plus **news**, **SMT**, **spread**, **alerts**, **multi-pair dashboard**.

---

## Module checklist

### 1. Bias
- [x] Weekly / Daily / Monthly TF (default Weekly)
- [x] Break → Bias bullish / bearish
- [x] Sweep + break → Bias change (mirrored)
- [x] Bias vs Ret Bias panel
- [x] Take gate: setup must match Bias **or** Ret; both Waiting → no take

### 2. Drawn liquidity (DOL)
- [x] DOL tip + DOL ladder / tap-rotate on Turtle bias copy
- [ ] Broader HTF LiqTap-style drawn liquidity (file exists but disconnected)

### 3. Setup
- [x] CRT confirmation path (scanner + state machine + key levels)
- [x] Midnight Central arm / setup lines
- [~] Model One London confirm; London Break / NY session bodies still stubs

### 4. Entry
- [x] CRT path: sweep → close inside → key zone (FVG / S/R / OC) → CISD / Model 1A/1B
- [ ] Gate: **True Open** side filter in `Take()`
- [ ] Gate: **session windows** in `Take()` (TradeTime exists; shades only today)
- [ ] Second entry type (spec incomplete — capture next)

### 5. Exit
- [x] TP1 / TP2 / BE / trail / Model 1B lock rules

### 6. Trade management
- [x] Live partials, BE, trail, pending cancel / CF helpers

### 7. Risk management
- [x] Deposit brackets + risk-per-entry lot sizing

### 8. News
- [x] HIGH (red-folder) only; ± window no take; pre-news BE
- [x] Alert format: pair — currency event @ Central time — no trade B/A

### 9. SMT divergence
- [ ] Not started

### 10. Time / Sessions
- [x] Shades: London / London Break / New York (NY clock)
- [ ] Hard take gate from those windows (`Allow()` unused)

### 11. Alerts
- [x] CRT / setup / CISD alerts + news alerts
- [ ] Any remaining product-specific alert types TBD

### 12. Spread
- [x] Spread vs stop + Central afternoon blackout

### 13. True Open
- [x] Quarterly / session true open drawing
- [ ] Entry filter wired to Take

### 14. London 0:45 CST candle
- [x] Gold M15 + H4 1/2/3 Model One marks

### 15. Multi-pair / Dashboard
- [x] Built-in watch scanner + dashboard / sheet hooks

---

## Port priority → Toto

When a sandbox item is solid, port then tick Turtle `FEATURES.md`:

1. Session **take gate** (after shades already match)
2. True Open **entry filter**
3. SMT divergence
4. Second entry type (once fully specified)
5. Any DOL / LiqTap product decisions

---

## Open questions

1. Exact **second entry** type (voice note cut off).
2. Exact buy/sell **True Open** side wording.
3. Confirm sessions become **hard gates** (yes per plan).
4. DOL ladder alone vs restored LiqTap levels.

---

*Last audit: 2026-12-11 — update checkboxes when features land.*
