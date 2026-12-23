# What Riyal does — the spec the iOS app reproduces

Taken from the Android app (`../Riyal`, version 1.8.6, December 2026). Every feature
below exists on Android and is to be rebuilt on iPhone unless marked **iOS:**. Android
source files are named so the behaviour can be checked there; the Android `CLAUDE.md` and
`README.md` have more detail.

Riyal is an expense tracker for **Oman**. It builds its records from the bank SMS the user
already gets: no bank login, no typing, nothing uploaded. English and Arabic (full RTL),
light and dark.

---

## 1. How a message becomes a record (the engine)

The user never describes message formats. Riyal **learns each bank's kinds of message**
from the messages themselves, proves direction from the balances the bank quotes, and asks
the user only about a few real messages. One answer settles every message written the same
way.

For each message (`ScanEngine.kt`, one pass):

1. **Sender gate** (`SenderLists`, `MoneySenders`). Phone numbers, excluded senders and
   non-bank senders are skipped, unless approved. Skipped senders are still *looked at*:
   one whose balance moves by exactly its amounts, or whose messages mostly quote an amount
   and a balance, is offered to the user as "looks like a bank or wallet".
2. **Extract facts** (`SmsParser`). Amount, currency, balance, account digits, shop or
   person. Handles amounts under a riyal (".500", "OMR .543", Arabic "543. OMR"), Arabic
   digits, foreign currencies. Drops adverts, payment requests, declined cards, zero checks.
3. **Kind of message** (`Learning.Skeleton`). The message with amounts, numbers, masked
   digits and names taken out = a template key. Everything learned is keyed by it.
4. **Where this kind keeps its facts** (`TemplateFields`, `FieldInference`). Which amount
   is the amount and which the balance, and where the shop is: shown by the user (Review's
   "Read it differently", record sheet's "Read wrong?") or worked out from balances.
5. **Direction** (money out or in). Strongest evidence wins:
   1. a label the user taught for this kind;
   2. a balance proof (`BalanceChain`: the balance moved by exactly the amount);
   3. a proven template (two or more agreeing proofs, none against; `TemplateInference`);
   4. words: built-in cues, then words learned from settled messages (`WordLearner`,
      nine-in-ten sure with one firm word).
6. **Account** (`AccountDiscovery`). Follows the balance line, not the digits: messages
   whose balances continue each other are one account. Masked numbers written several
   ways are resolved across the bank's messages. Users confirm, fix, merge accounts.
7. **Currency**. Foreign purchases converted into the account's currency (pegged Gulf
   currencies and USD; editable rates for the rest); the original is kept.
8. **Category** (`Categorizer`). Built-in shop/word rules plus the user's own rules
   ("correct one and Riyal remembers that shop").
9. **Transfers** (`TransferMatcher`). An expense and an income across the user's own
   accounts are paired, so moving money counts as neither.
10. **Reversals** (`Reversals`). A reversed payment and its original count towards nothing.
11. **Review**. A message that matches but can't be read goes to *Needs review* with what
    was understood. It is never guessed into the numbers.
12. **Activity log** (`Verbose`). Every decision is written down (Settings › Activity log).

Ids: `Txn.id` = hash of (sender, time, body), so user edits survive rescans. Manual records
are `man-…`, merged transfers `trf-…`. The scan fingerprint (parser version, skeleton
version, labels, excluded senders, FX overrides) forces a full re-read when it changes.

**iOS:** the engine reads Riyal's own inbox (`Inbox.jsonl`, filled by the Shortcut and the
importers) instead of the SMS inbox. Nothing else changes.

---

## 2. Screens

### Navigation
- Five tabs: **Home, Transactions, Analysis, Accounts, Settings**, plus an **Add** button.
  (Android: floating toolbar + FAB on every tab. **iOS:** `TabView` + Add in the toolbar of
  Home and Transactions only, where records are shown.)
- Pages (setup, review, categories, a category, a place, lists, changelog…) push over the
  tabs with the system transition.
- One **filter** for the whole app (accounts and categories), the same filter button on
  Home, Transactions and Analysis, shown as removable chips.
- One **period** choice (month, week, custom…), chosen from tiles (`Presets`), with a
  period bar to step back and forth.

### First run
- **Onboarding** (`OnboardingScreen`): what Riyal is, privacy, permission.
  **iOS:** no SMS permission; instead, explains the Shortcut.
- **Setup** (`SetupScreen`, steps READING → ACCOUNTS → QUESTIONS → DONE):
  - *Reading your messages*: scan progress (wavy bar).
  - *These look like a bank or wallet*: senders found by their balances.
  - *Are these your accounts?*: proposed accounts; "Stop reading X?" (not my bank);
    "Missing a bank?".
  - *Is this read correctly?*: the tutor's yes/no questions about real messages (kind:
    Expense / Income on one row, Transfer / Not a transaction under them). Stops once the
    answers match its reading. Stepping back replays.
  - *Riyal knows your banks*: a tick that draws itself, then the app opens after 2 s.
  - **iOS:** two steps before these: **Bring your history** (import, skippable) and
    **Turn on live capture** (Shortcut guide + "send yourself a test message").

### Home (`HomeScreen`, `BudgetSection`, `GoalsSection`)
- Period, then **net**, money **in** and **out** (figures roll).
- **Needs your attention** list: review items, needs a category, transfers to confirm,
  check your accounts, teach Riyal your banks, money senders found.
  **iOS:** + "Is the Shortcut still on?" when nothing has arrived for unusually long.
  **iOS:** a message about money from a sender Riyal doesn't know is asked about in a card at
  the top, *New sender*: Add or Not my bank (also in the setup and under Live capture).
- **Budget** card (what is left), **Goals** card.
- Accounts with balances, **top spending**, **recent records** by day, "See all".

### Transactions (`TransactionsScreen`, `TxnSort`, `SwipeRow`)
- Two tabs: **Records** and **Archived**.
- Search (what a row says, or its amount), filter, kind chips, sort.
- Swipe a row to **archive** (counts towards nothing) or remove; a one-time swipe tour.
- Reversed payments marked *Reversed*.
- Tap → **record sheet** (`Sheets`): edit category, kind, account, note; "Read wrong?";
  remove (with confirmation); converted amounts show the original.
- **Manual add**: amount, kind, account, category, date/time, note.

### Analysis (`AnalysisScreen`, `PlacesScreen`)
- Tabs **Overview** and **Places**.
- Overview: category **wheel** (donut, fills clockwise), period vs previous period,
  trends, cash flow (bars/lines).
- Places: spending by shop, searchable; merge branches of one chain into one place
  (`PlaceGroup`); a place opens its records.
- Category detail page (`CategoryDetailScreen`): its records over the period.

### Accounts (`AccountsScreen`)
- Bank accounts with balances (opening balance + counted records after it).
- Kinds: current, savings, card, wallet. Add, edit, merge, archive; colours.
- "Are these right?" confirmation after a scan.

### Review & filing
- **Needs review** (`ReviewScreen`): unreadable messages with what was understood; teach the
  kind, "Read it differently" (pick amount / balance / shop), dismiss (optionally "remember
  for similar" = muted kind), transfers to confirm, dismissed list.
- **Needs a category** (`NeedsCategoryScreen`): file uncategorised records quickly; a bar
  that fills as the pile goes down; "Leave the rest under Other?".

### Settings (`SettingsScreen`)
- **Scanning:** last scan and status, scan now, scan on open, rescan everything, teach
  Riyal (re-run tutor), **Lists** (Keywords / Senders / Ignored tabs, each entry
  reversible), learn from corrections, confirm transfers.
  **iOS:** "How far back" (scan range) and the SMS permission row go; **Live capture**
  (status, last captured, guide) comes in.
- **Money:** default currency, exchange rates (editable), categories (`CategoriesScreen`:
  built-in + custom, icon and colour), budgets, goals.
  **iOS:** **Subscriptions** (below) comes in after goals.
- **Data:** backup (by parts, message text optional), restore, export CSV, deleted records
  (bin, `DeletedScreen`), **Repair** (every message read again into a copy of the store,
  from a clean start with only what the user decided; what that would change is shown,
  and applied only on yes; Android 1.8.7), activity log, delete all data.
  **iOS:** beside restore (Import from a backup), the other two ways to bring messages
  in: **Messages export** (a bank chat's CSV/TXT) and **Paste messages**. No section of
  its own (owner, 2026-12-10: keep Android's layout).
- **About:** version, changelog (from GitHub releases, in the app's language), privacy.
  **iOS:** no updater (no APK); changelog only, shipped inside the app
  (`Riyal/Resources/Changelog.md`), as the repo is private; a privacy page.

### Budgets & goals (`BudgetSection`, `GoalsSection`, `Goals`)
- Budget plans: a period and per-category limits; Home shows what is left.
- Goals: an amount, what is put by and since when; estimate of the wait in days, months
  and salaries from the average net of recent full months.

### Subscriptions (iOS only, M13: `Subscriptions`, `SubscriptionsView`)
- A list of charges the user follows, what comes first soonest: name, amount, how often
  (week, 2 weeks, month, 3 months, year; a month keeps its day), the next renewal, and a
  free trial's last day to cancel by.
- Found ones: Analysis's "Looks recurring" (`Stats.recurring`, 3+ charges) in every
  currency, offered as Follow it / Not a subscription (both with Undo). New and yearly
  ones are added by hand. Analysis's section links to the page.
- The next renewal is worked out, not stored: a charge at its shop on or after a few days
  before the date moves it on a step from that charge; a date gone by rolls forward.
- A reminder 1, 3 or 7 days before (or none), at 9 in the morning, for the next three
  renewals and before a trial ends: the phone's own notifications, set again whenever
  they change, so they come with Riyal closed and nothing goes online. A tap opens the
  page. Saving one with a reminder asks iOS's notification question if it never was.
- Stored under `subscriptions` and `notSubscriptions` (written only once there are any);
  backups carry them in the Budgets part, which Android ignores.

### Backup (`Backup`)
- JSON file by parts: records and accounts, categories, learned categories, lists,
  budgets/goals; message text optional. Same format on iOS so an Android backup imports.
  **iOS:** the Budgets part carries the subscriptions too.
- CSV export of records.

---

## 3. Design rules (carry over, translated to iOS)

- **Colours** from `res/values/colors.xml` and `values-night`; category and account colours
  held to **3:1 contrast** on their cards (`Contrast.kt`, `ContrastTest`).
- **Type:** Noto Sans + Noto Sans Arabic UI, drawn a little heavier than asked (Arabic a
  step, Latin half a step).
- **Money shows signs, not codes:** the new Omani rial sign (path data), and other
  currencies' signs, sized and weighted to the text.
- **Every string in English and Arabic** (989 strings + 35 plurals; Arabic plurals in all
  six forms). No hard-coded text. Short labels keep Arabic about as long as English.
- **No decorative motion.** Exceptions: tab/page system transitions, swipeable tab pages,
  the swipe tour, dialog pop, headline figures rolling (on launch, after a scan, and to new
  values on screen; list rows never roll), the category wheel's fill, the setup tick, the
  launch splash (rial sign traced, filled, lifted), the scan bars' wave.
- **Native components only** — on iOS: SwiftUI's own `List`, `TabView`, `.sheet`,
  `.swipeActions`, `.searchable`, Swift Charts, SF Symbols.
- **Choices of dates are tiles**, all one size, each saying what it covers.
- **Folded content opens under a details row** (`DisclosureGroup` on iOS), never a
  Show/Hide button.
- **Kinds as a 2-per-row choice:** Expense / Income on the first row, the third answer
  below.
- **Notices in the theme's own colours** (a themed toast on iOS).
- The full Android ↔ iOS component table is in `ios-port-plan.md` §5.
