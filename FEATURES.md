# CRTBias Trade Manager — Feature Checklist (Sandbox)

> Full product story, entry rules, and status tables live in **[ROADMAP.md](ROADMAP.md)**.  
> This file is the quick checkbox list. Keep both in sync when you push.

**Sandbox for:** [Toto / Turtle-EA](https://github.com/Danieljacksonc33/Turtle-EA)

Legend: `[x]` done · `[~]` partial · `[ ]` not done

---

## Entry summary

| Entry | Trigger | Filters | Target |
|-------|---------|---------|--------|
| **1 — CRT** | Sweep → close inside → key zone → CISD | Bias or Ret · *(session + true open still to hard-gate)* | CRT management |
| **2 — Tap 1/2/3** | Tap Model One level **1, 2, or 3** in London / Break / NY | Quarterly line (sell: above → sell; buy: below → buy) | **Weekly DOL** |

---

## Checklist

### Done in sandbox
- [x] Bias + Ret + take alignment
- [x] DOL ladder
- [x] Entry 1 — CRT / CISD
- [x] Exit + trade management
- [x] Risk
- [x] News (HIGH, Central alert)
- [x] Spread
- [x] Session shades
- [x] True open drawing
- [x] London 0:45 CST + levels 1/2/3
- [x] Multi-pair scan / dashboard
- [x] Alerts (CRT + news)

### Remaining
- [ ] Entry 2 — tap 1/2/3 + quarterly + session; TP = weekly DOL
- [ ] Session hard take gate
- [ ] True open hard entry filter
- [ ] SMT divergence
- [ ] Port proven modules → Toto

---

## Do next

1. **Entry 2** (highest priority)  
2. Hard gates: session + true open on Entry 1 and 2  
3. SMT  
4. Port → Toto · tick [ROADMAP.md](ROADMAP.md) · push  

*Updated: 2026-12-11*
