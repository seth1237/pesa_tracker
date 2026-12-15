# Elevate — Screen inventory for UI/UX redesign

**Product:** Elevate (M-PESA money tracker for Kenya)  
**Platform:** Android mobile app  
**Currency:** Kenyan Shilling (`Ksh`)  
**Language:** English  
**Audience:** Individuals tracking M-PESA spend, income, and purpose/budgets  

This document lists every screen and overlay as the app works today, so a designer can redesign without guessing missing flows.

---

## App flow (high level)

```
Splash
  → Create account / Sign in   (online required)
  → Set opening PIN            (first time only, offline)
  → Home shell (4 tabs)
       ↑
  Idle ~3 minutes → Unlock PIN (offline)
```

Background behaviours (not full pages, but design-relevant):

- On open: show stored data immediately, then quietly fetch new M-PESA SMS (additive).
- Known payees reuse their last purpose (no re-prompt).
- Push-style local notification: “Set a purpose” when a new payment needs classification.
- Sync to cloud when online (manual Sync + automatic on resume).

---

## Global chrome (after login)

Shared across Home / Activity / Categories / Budgets:

| Element | Content / behaviour |
|--------|----------------------|
| App bar title | Wordmark: **elevate** (serif) |
| Action 1 | SMS / refresh messages (circular outline icon) |
| Action 2 | Sync to server (circular outline icon) |
| Action 3 | Settings / Account (circular outline icon) |
| FAB | **+ Cash out** (gold extended FAB) — manual cash spend |
| Bottom nav | **Home** · **Activity** · **Categories** · **Budgets** |

Period filter (appears on Home, Activity, Categories):

- Chips: **Today** · **Week** · **Month** · **Custom**
- Selected chip: dark green fill, gold label
- **Custom** opens date-range calendar

---

## 1. Splash

**Purpose:** Brand moment while the app boots.

| Content | Notes |
|--------|--------|
| Logo / mark | Elevate logo (or text fallback “elevate”) |
| Tagline | “Money, clearly” |
| Motion | Logo rises with soft shadow / glow |
| Background | Cream / soft gold wash |

No buttons. Auto-advances to auth or home gate.

---

## 2. Create account / Sign in

**Purpose:** Cloud account for backup/sync. Must be online.

| Content | Notes |
|--------|--------|
| Brand | “elevate” + gold underline |
| Helper copy | Create vs sign-in explanation (online required) |
| Mode toggle | **Create account** \| **Sign in** |
| Email field | Label + hint `you@example.com` |
| Password field | Label + show/hide; hint “At least 8 characters” on create |
| Primary CTA | **Create account** or **Sign in** |
| Footer note | Explains local PIN comes next; PIN works offline |
| Error text | Inline (wrong password, offline, etc.) |

Server URL is **not** shown (baked in: `https://pesa.codewithseth.co.ke`).

---

## 3. Set opening PIN

**Purpose:** First-time local unlock PIN (4–6 digits). Offline. Stored only on device.

| Content | Notes |
|--------|--------|
| Title | “Opening PIN” |
| Helper | Explains idle lock; works offline |
| Field 1 | Create PIN |
| Field 2 | Confirm PIN |
| Primary CTA | **Save PIN** |
| Errors | Mismatch, invalid length |

Also reachable later via Account → **Change PIN**.

---

## 4. Unlock PIN

**Purpose:** Re-enter app after idle (~3 minutes) or cold start past idle.

| Content | Notes |
|--------|--------|
| Brand | “elevate” |
| Title | “Enter your opening PIN” |
| Helper | “Works offline. Your account session stays signed in.” |
| PIN field | Obscured digits |
| Primary CTA | **Unlock** |
| Error | “Wrong PIN.” |

No “forgot PIN” flow today.

---

## 5. Home (tab)

**Purpose:** Period summary of money in/out and where it went.

### Period chips
Today / Week / Month / Custom (see Global chrome).

### Hero balance card (dark green)
| Content | Notes |
|--------|--------|
| Period label | e.g. “THIS WEEK” with gold underline |
| Large balance | Latest M-PESA balance, e.g. `Ksh 555` |
| Subtext | “Available on M-PESA” |
| Stat: In | Icon + amount |
| Stat: Out | Icon + amount |
| Stat: Net | Icon + amount (can be negative) |

### Comparison section
| Content | Notes |
|--------|--------|
| Title | “Comparison” |
| Subtitle | “Against the previous {period}” |
| Row: Money in | Amount + % pill + progress bar |
| Row: Money out | Amount + % pill + progress bar |

### Notes section
| Content | Notes |
|--------|--------|
| Title | “Notes” |
| Bullets | Auto insights (e.g. spending lower, fees, budget warnings) |

### Where it goes
| Content | Notes |
|--------|--------|
| Title | “Where it goes” |
| Subtitle | “Tap Categories for the full breakdown” |
| Rows | Purpose name + amount + progress bar + icon (People, Fees, etc.) |
| Limit | Top purposes for the period |

Empty / zero states: still show hero; sections hide when no data.

---

## 6. Activity (tab)

**Purpose:** Transaction list for the selected period.

| Content | Notes |
|--------|--------|
| Period chips | Same as Home |
| Search field | “Search payee or purpose” |
| List rows | Payee name · purpose · date · (+/−) amount |
| Needs purpose badge | “needs purpose” when unallocated |
| Empty | “No transactions in this period” |
| Tap row | Opens **Pick purpose** sheet |

Signs: income `+`, spend `-`, transfers neutral.

---

## 7. Categories (tab)

**Purpose:** Spend by purpose + manage custom purposes.

| Content | Notes |
|--------|--------|
| Period chips | Same as Home |
| Section title | “Spend by purpose” |
| Subtitle | Count of purposes + total out, or empty message |
| Trailing | **New** — create purpose |
| Purpose rows | Name, amount, budget line (if any), progress bar |
| Edit | Edit icon / long-press → **Rename purpose** |
| Expand row | Lists payments in that purpose |
| Expanded helper | “Tap a payment to remove or move it” |
| Payment row | Payee + amount + close affordance |
| Tap payment | **Remove from purpose** dialog |

### Your purposes
| Content | Notes |
|--------|--------|
| Title | “Your purposes” |
| Subtitle | “Tap a name to rename it” |
| Chips | Custom purpose names with edit affordance |

### Built-in purposes (system list)
Food & Shopping, Transport, Bills, Airtime & Data, People, Cash, Health, Education, Entertainment, Savings, Income, plus **Other** (creates a new custom purpose).

---

## 8. Budgets (tab)

**Purpose:** Set weekly or monthly limits per purpose.

| Content | Notes |
|--------|--------|
| Toggle | **Weekly** \| **Monthly** |
| Title | “Weekly budgets” or “Monthly budgets” |
| Subtitle | “Limits for this week/month” |
| Rows | Purpose + spent vs budget bar |
| Empty | “No budgets yet…” |
| CTA | **Set a budget** → pick purpose → enter Ksh (0 removes) |

---

## Overlays / dialogs (not full pages)

### A. Select range (Custom period)
| Content | Notes |
|--------|--------|
| Title | “Select range” |
| Helper | “Drag the green ends to adjust the period” |
| Start / end summary | Formatted dates with arrow |
| Month nav | Prev / next month |
| Weekday headers | M T W T F S S |
| Calendar grid | Range highlight; draggable start/end handles |
| Actions | **Cancel** · **Apply** |

### B. Classify transaction
Shown when a new SMS payment needs a purpose.

| Content | Notes |
|--------|--------|
| Title | “Classify transaction” or “Classify (N left)” |
| Payee | Bold |
| Meta | Amount · date |
| Suggested | Current guess |
| Note | Purpose remembered for this account next time |
| Chips | All purposes (+ “Other · new”) |
| Actions | **Skip all** · **Skip** · **Keep suggested** |

### C. Pick purpose
Bottom sheet / dialog used from Activity, Cash out, Budgets, Move.

| Content | Notes |
|--------|--------|
| Title | “Purpose” (or similar) |
| List / chips | Built-ins + custom + Other |
| Other | Opens **New purpose** |

### D. New purpose / Rename purpose
Simple form dialog: title + one text field + confirm/cancel.

### E. Remove from {purpose}
| Content | Notes |
|--------|--------|
| Title | “Remove from Bills” (example) |
| Body | Payee, amount, explanation |
| Actions | **Cancel** · **Unallocate** · **Move…** |

### F. Add cash spending
| Fields | Amount (Ksh), Paid to |
| Then | Pick purpose |
| Result | Manual expense saved locally |

### G. Set budget amount
| Fields | Ksh (0 removes it) |
| Context | Weekly or monthly for chosen purpose |

### H. Account (Settings)
| Content | Notes |
|--------|--------|
| Title | “Account” |
| Email | Signed-in email |
| Server | Sync URL (read-only display) |
| Helper | PIN offline; sync when online |
| Actions | **Change PIN** · **Sign out** · **Close** |

### I. System feedback
- Snackbars: imported N, synced, renamed, offline sync, errors  
- Local notification: “Set a purpose” / “N payments need a purpose”

---

## Data concepts designers should understand

| Concept | What users see |
|--------|----------------|
| Balance | Latest available M-PESA balance |
| In / Out / Net | Period totals |
| Purpose / category | Why money was spent (Bills, People, custom…) |
| Payee / party | Who received or sent (name / number / till) |
| Needs purpose | Unallocated payment waiting for user choice |
| Remembered account | Same payee keeps same purpose automatically |
| Budget | Soft limit per purpose for week or month |
| Cash out | Manual spend not from SMS |
| Sync | Backup to user’s cloud account |

---

## Current visual language (to replace or evolve)

| Token | Current feel |
|------|----------------|
| Palette | Forest green, cream paper, muted gold, rust for alerts |
| Type | Serif for brand/section titles; sans for numbers/body |
| Accents | Hand-drawn style gold underlines under titles |
| Surfaces | Soft rounded cards, cream app background |
| Density | Mobile-first, single column, large hero card |

---

## Suggested design deliverables

1. Splash  
2. Auth (create + sign in states)  
3. Set PIN + Unlock PIN  
4. Home (with/without data; week selected)  
5. Activity (list + search + needs-purpose state)  
6. Categories (collapsed + expanded purpose + rename)  
7. Budgets (empty + with limits)  
8. Key modals: Classify, Pick purpose, Custom range, Cash out, Account  
9. Component kit: chips, hero card, list row, progress bars, FAB, bottom nav, icon buttons  

---

## Out of scope for screens (backend only)

- Server admin UI (none)  
- Web app (none)  
- Multi-user household sharing UI (single account today)  
