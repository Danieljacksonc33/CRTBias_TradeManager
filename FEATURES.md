# CRTBias Trade Manager — Feature Checklist

> Full product story and status: **[ROADMAP.md](ROADMAP.md)**

**Role:** Test / build for [Turtle-EA](https://github.com/Danieljacksonc33/Turtle-EA)  
**Scratch:** local Sandbox (not GitHub)

```
Sandbox (try) → CRT (test) → Turtle (EA)
```

Legend: `[x]` done · `[~]` partial · `[ ]` not done

---

## Entry summary

| Entry | Trigger | Filters | Target |
|-------|---------|---------|--------|
| **1 — CRT** | Sweep → close inside → key zone → CISD | Bias or Ret · *(session + true open still to hard-gate)* | CRT management |
| **2 — Tap 1/2/3** | Tap Model One level **1, 2, or 3** in London / Break / NY | Quarterly line (sell: above → sell; buy: below → buy) | **Weekly DOL** |

---

## Checklist

### Done in CRT
- [x] Bias + Ret + take alignment
- [x] DOL ladder
- [x] Entry 1 — CRT / CISD
- [x] Exit + trade management
- [x] Risk
- [x] News (HIGH, Central alert)
- [x] Spread
- [x] Session shades
- [x] True open drawing
- [x] London 0:45 CST + levels 1/2/3 (v3.09: H4 break, engulf override, M1 line, 7:00 CST cutoff; side from Bias/Ret only)
- [x] Multi-pair scan / dashboard
- [x] Alerts (CRT + news)
- [x] Take gate: Bias or Ret only; both Waiting → no take

### Remaining
- [ ] Entry 2 — tap 1/2/3 + quarterly + session; TP = weekly DOL (marks ready; trade path not wired)
- [ ] Session hard take gate
- [ ] True open hard entry filter
- [ ] SMT divergence
- [ ] Port proven modules → Turtle

---

## Do next

1. **Entry 2** (highest priority)  
2. Hard gates: session + true open on Entry 1 and 2  
3. SMT  
4. Port → Turtle · tick [ROADMAP.md](ROADMAP.md) · push  

*Updated: 2026-12-11*
