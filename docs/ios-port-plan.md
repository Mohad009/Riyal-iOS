# Riyal for iPhone — feasibility and porting plan

## Context

Riyal (Android, Kotlin + Compose) builds an expense record from the bank SMS already in
the inbox. The owner wants an iPhone version with the same design and behaviour. The one
hard difference is that iOS gives apps **no access to the SMS inbox**. So:

- **New messages** come in through a Shortcuts personal automation ("When I get a
  message…"). It hands each message to Riyal.
- **Past messages** come in through a one-time import.

Decisions made:
- A Swift port of the engine.
- An iOS-native look that keeps the same layout.
- A new sibling repo at `/home/mohad/projects/Riyal-iOS`.
- The owner has **no Mac** and **no iPhone**: a Windows PC and an iPad 9th gen.
  - Xcode does not run on iPad or Windows.
  - The toolchain section below works around this.
  - The iPad is the test device for the UI, the importers and the App Intent (run by
    hand from Shortcuts). Bank SMS only reach an iPhone, so live capture needs one
    (borrowed, or a used iPhone XR or newer on iOS 17+).

**Verdict: feasible.** About 95% of Riyal is logic and UI that do not depend on how
messages arrive. The Android engine's only link to SMS is one function,
`SmsReader.readInbox()`, returning `RawSms(id, sender, body, atMillis)`
(`app/src/main/java/com/alyaqdhan/riyal/data/SmsReader.kt`). On iPhone, the Shortcut and
the importers each produce that same `RawSms`. Everything after that is the same engine.

What is lost:
- **History before install** needs the user to do a one-time export with a computer.
  iOS has no on-phone SMS export.
- **"Up to date"** can no longer be checked against the inbox (`vm.newMessages`). It
  becomes "last message captured at …".
- **Reliability.** If the user turns the automation off, or it fails, messages are
  missed silently.
- **Self-update.** The GitHub APK updater goes away. TestFlight or the App Store replace it.

**Why Swift and not Flutter / React Native.** A cross-platform framework does not remove
the need for a Mac: iOS builds still need Xcode, so they still run on a macOS CI runner.
The App Intent must be written in Swift either way, and the Kotlin engine would be
rewritten in Dart or JS instead of Swift, with no gain.

---

## 1. Getting messages on iPhone

### 1a. Live capture: Shortcuts automation → App Intent

- The app ships an **App Intent**, `SaveBankMessageIntent`, with these parameters:
  - `text` (required)
  - `sender` (optional)
  - `receivedAt` (optional, defaults to now)
- It is exposed through an `AppShortcutsProvider`, so the action shows up in Shortcuts
  without installing anything.
- It runs **without opening the app** (`openAppWhenRun = false`).
- It lives in the **main app target**, not an extension. That avoids an App Group, which
  free-account sideloading handles poorly, and spends no extra app IDs.
- It only appends the message to Riyal's own inbox. Scanning happens when the app
  opens, as on Android ("scans are manual or on launch").
- **Lightweight launch.** iOS may start the app in the background just to run the intent,
  even with the phone locked. That path must not load the Store, start a scan, or touch
  anything but the inbox file.
- **The user builds the automation once, guided by an onboarding page:**
  1. Shortcuts › Automation › + › Message.
  2. Set *Message Contains* to a currency cue (e.g. `OMR`; one automation per cue if
     more are needed: `ر.ع`). Prefer specific cues: a short one like `RO` also matches
     ordinary words ("FROM") and fills the inbox with unrelated messages.
  3. Choose **Run Immediately**.
  4. Add the action *Save Bank Message (Riyal)*, with Content → text and
     Sender → sender.
- An app **cannot create the automation itself**, so this guide is part of Setup.
  Ship screenshots and an iCloud shortcut link for the action part.
- **Safety copy (optional, recommended while sideloading).** The shortcut first runs
  *Append to Text File* (iCloud Drive › Shortcuts › `riyal-inbox.txt`), then the Riyal
  action. If Riyal's action fails (expired sideload signature, a crash), the message is
  still in the file. Riyal reads the file through a folder the user picks once
  (security-scoped bookmark), merges it through the normal duplicate check, then empties it.
- **New: Riyal's own inbox.** Android re-reads the system inbox on every scan. iOS
  can't, so Riyal must keep the raw messages itself:
  - `Inbox.jsonl` sits beside the store: **one JSON line per message, append-only**.
    The intent and the app can both write while the other is running, and an append
    never rewrites the whole file. (SQLite is the alternative if queries are needed.)
  - Full rescans read it, for example when the fingerprint changes.
  - Protected with `FileProtectionType.completeUntilFirstUserAuthentication`, so the
    intent can write while the phone is locked.
  - **Included in the device backup.** On Android, `allowBackup="false"` is safe because
    the system inbox keeps the real data. On iOS this file *is* the data: excluding it
    would lose all history on a lost phone or a move to a new iPhone. Riyal's own backup
    also includes the raw messages, and Settings reminds the user to make one.
- **Health check.** If nothing has been captured for much longer than usual (based on the
  user's own message rate, not a fixed N days), Home's "needs your attention" list gets a
  row: "Is the Shortcut still on?"

### 1b. History: import (Settings › Import, and offered in Setup)

In order of priority:

1. **Riyal Android backup** (`Backup.kt` JSON with *message text included*).
   - This is the switcher path, and the most valuable one. For the owner, it holds the
     whole history.
   - The Swift store uses the same JSON keys, so records, labels, rules, categories,
     budgets and goals carry over.
   - The messages go into the iOS inbox.
2. **Exporter files and paste.**
   - A "paste messages" box: one message per blank-line block, with sender and date
     asked once.
   - CSV/TXT from iMazing or `imessage-exporter`.
3. **`sms.db` from an iPhone backup** (Windows: Apple Devices app or iTunes ›
   *unencrypted* local backup). Only useful for messages that already reached an iPhone,
   so it matters for long-time iPhone users, not switchers. Lowest priority; can ship
   after 1.0.
   - The file is `3d/3d0d7e5fb2ce288813306e4d4636395e047a3d28`. It is copied to the
     phone via Files, and Riyal reads it with the built-in SQLite.
   - Riyal reads `message` joined with `handle` (handle.id = sender).
   - `date` is nanoseconds since 2001-01-01.
   - On newer iOS, text is often only in the `attributedBody` blob, which needs a
     small typedstream decoder. This is a known risk; spike it.

### 1c. Message identity and duplicates

- Android: `Txn.id = sha256(sender | atMillis | body)` (`ScanEngine.hashOf`).
  - Keep exactly this in Swift. Then records imported from an Android backup keep their
    ids, and user edits survive rescans.
- One message can arrive twice, through an import, the safety copy and the Shortcut. Its
  time differs between them (time received vs time the Shortcut ran).
- **Sender normalisation.** The Shortcut may hand over a display name where `sms.db` has
  `handle.id`, and Android has the raw sender ID. Spike 0 records what each route gives;
  the inbox stores a normalised sender (trimmed, case-folded, mapped through a small
  alias table) so duplicates and `SenderLists` match across routes.
- **Fix:** the inbox drops a new message when the same (normalised) sender sent the same
  (whitespace-normalised) body within ±10 minutes. The first one seen is kept.
  - **Trap:** two real, identical purchases within 10 minutes would collapse into one if
    the bank's message carries no balance, time or reference. Check every supported
    bank's format before relying on the rule; for formats with no distinguishing field,
    only drop a duplicate when the two copies came through *different* routes.

---

## 2. Toolchain without a Mac

| Need | How |
| --- | --- |
| Engine code and tests | **Swift toolchain** in WSL2 (Ubuntu) on Windows, or the native Windows toolchain (swift.org), or this Linux environment. The engine is a pure Swift Package, `swift test`, no Apple SDK. Most of the work happens here. |
| Building the iOS app | **GitHub Actions macOS runner**, `xcodebuild`, producing an unsigned `.ipa` as an artifact, plus the tests on the iOS simulator. Free and unlimited on a **public** repo; on a private repo macOS minutes count 10× against the free allowance (about 200 macOS minutes a month), so build the app only on demand or on tags. |
| Test device (now) | The **iPad**: UI, importers, Arabic/dark mode, and the App Intent run by hand from Shortcuts. The app is built as iPhone + iPad (universal), so it also runs full-screen there. |
| Test device (live capture) | An **iPhone** on iOS 17+ with a SIM that gets the bank SMS: borrowed for the spikes, or a used one. Needed before Setup's live-capture step can be finished. |
| Installing (now) | **Sideloadly** on Windows signs the `.ipa` with a free Apple ID. Expires every 7 days. **SideStore** (or AltStore) can then re-sign on the device itself, so the app doesn't lapse unnoticed. App Intents work in sideloaded apps. |
| Installing (later) | Apple Developer Program ($99/yr). CI uploads to **TestFlight** with an App Store Connect API key. No Mac needed. |
| Designing screens | **Swift Playgrounds on the iPad**, for live SwiftUI previews of screens. Check whether it can pull `RiyalEngine` as a git package dependency; if so, preview real screens on the real engine instead of sample data. App Intents and multi-target projects are not supported there. |
| Occasional Xcode GUI | Optional cloud Mac rental (e.g. MacinCloud) for debugging that CI logs can't settle. |

The project file is generated from `project.yml` with **XcodeGen** in CI, so no
`.xcodeproj` is hand-edited on Windows.

---

## 3. Repo layout: `/home/mohad/projects/Riyal-iOS`

```
Riyal-iOS/
  CLAUDE.md              rules carried over from Android, translated to iOS (below)
  project.yml            XcodeGen spec: app target, iOS 17+
  RiyalEngine/           Swift Package, no UIKit/SwiftUI, builds on Windows/Linux
    Sources/RiyalEngine/ Core/ (Money, Currencies, Dates, Numerals, Prefs protocol, Verbose)
                         Data/ (one Swift file per Kotlin file, same names)
    Tests/RiyalEngineTests/  the ~400 Kotlin tests, translated
  Riyal/                 the app
    Intake/              SaveBankMessageIntent, AppShortcuts, Inbox store, importers
    UI/Screens/          Home, Transactions, Analysis, Places, Accounts, Settings, Setup, Review…
    UI/Components/       MoneyText, SignGlyph, PeriodBar, Presets, FilterSheet, CategoryVisuals…
    Resources/           Localizable.xcstrings (en+ar), fonts, asset catalog
  tools/                 strings.xml → xcstrings converter, vector drawable → SVG converter
  .github/workflows/     ios.yml (engine tests on Linux; app build + simulator tests on macOS)
```

Minimum **iOS 17**: Message automations with Run Immediately, the Observation framework,
the current App Intents, TipKit, `SectorMark`. It takes the current iOS look (system tab
bar and sheets) automatically.

---

## 4. Engine port (Kotlin → Swift)

Port **bottom-up, one Kotlin file to one Swift file with the same name**, translating its
tests in the same step.

1. `core/Money`, `Numerals`, `Dates`, `Currencies` (data only; drawables become asset names)
2. `data/Model` (Codable, **same JSON keys and the same optional fields**), `Store` (an
   actor that writes atomically), `Prefs` (UserDefaults)
3. `SmsParser` → `Learning` (`Skeleton`, `BalanceChain`, `TemplateInference`, `Tutor`) →
   `TemplateFields` → `WordLearner` → `MoneySenders`
4. `AccountDiscovery` → `TransferMatcher` → `Reversals` → `Categorizer` → `ScanMerge` /
   `ScanWindow`
5. `ScanEngine`: `readInbox()` is swapped for the Inbox store. Everything else is the
   same pipeline (gate → parse → skeleton → balance proofs → accounts → records → transfers).
6. `Stats`, `Goals`, `Bin`, `ReviewReason`, `SenderLists`, `Backup` (import and export
   in the same format)

Not ported: `SmsReader`, `Updates`, `ApkInstaller`. The Android-only imports are
`Context`, `@StringRes` and `android.util.Log`. They become a `Strings` key enum, a
`Prefs` protocol and `os.Logger`.

**Port traps:**
- **String indexing.** Kotlin indexes in UTF-16; Swift indexes by `Character`. The
  parser's offsets and the `Skeleton` masks must work on UTF-16 views (`NSString` /
  `String.utf16`) or Unicode scalars. Otherwise Arabic text and Arabic digits drift.
- **Regex.** Use `NSRegularExpression` with the same patterns, since its ICU syntax is
  closest to Java's. Port the regexes with an editor or a script (CLAUDE.md's backslash
  warning).
- **Regex character classes.** *(Corrected while porting.)* Android runs
  `java.util.regex` on ICU on the phone, which is the engine `NSRegularExpression` uses, so
  `\d`, `\s`, `\w` behave the same on both phones and patterns are copied verbatim. Only
  Android's JVM unit tests use Java's ASCII meanings; a translated test that fails for
  that reason marks a difference between Android's tests and Android phones, and is
  recorded in CLAUDE.md rather than "fixed" in the pattern.
- **Hashing.** `swift-crypto` everywhere (`import Crypto`); on Apple platforms it hands
  off to CryptoKit, so there is one code path. Same bytes as `hashOf`, so ids match
  Android's.
- **Version constants.** `SmsParser.VERSION`, `Skeleton.VERSION`, `SCHEMA_VERSION` keep
  their Android values, so an Android backup imports with no wipe.

**Parity check.** A small Kotlin JVM test in the Android repo writes the engine's output
over a corpus of *made-up* messages to JSON:
- the input it read;
- for each message: direction, amount, account and template key.

The Swift tests load that JSON and must match it. A later parser fix on either side shows
up as a parity failure. The corpus must include Arabic-Indic digits, no-break spaces and
RTL marks, so the regex and indexing traps above are caught.

---

## 5. Design port: same layout, iOS-native parts

Carried over as-is:
- the five tabs and their content;
- the screens and their flow;
- the colours (`res/values/colors.xml`, `values-night`) and `Contrast.kt`'s 3:1 rule;
- the fonts (Noto Sans and Noto Sans Arabic UI from `res/font`, with the same heavier
  weights);
- the rial sign and the other currency signs (the same path data, as a SwiftUI `Shape`);
- every string in English and Arabic, RTL.

| Android (Material 3) | iPhone (SwiftUI) |
| --- | --- |
| `HorizontalFloatingToolbar` + Add FAB, 5 fragment tabs | `TabView` with the same 5 tabs; Add as a toolbar `+` (or a floating button over Home and Transactions) |
| Pages as activities with the phone's transition | `NavigationStack` push (the native transition) |
| `HorizontalPager` tabs (Lists, Analysis, Transactions) | Segmented `Picker` + paged `TabView` |
| `ListItem`, `Disclosure` | `List`/`Section`, `DisclosureGroup` |
| `SwipeRow` / `SwipeToDismissBox` + `SwipeTour` | `.swipeActions`; tour as a one-time `TipKit` tip |
| `SearchTitle` (icon grows into field) | `.searchable` (native behaviour, same places searched) |
| `ModalBottomSheet`, `FilterSheet`, `PresetSheet` | `.sheet` with `presentationDetents`; tiles in a `LazyVGrid` |
| `AlertDialog` + `DialogPop` | `.alert` / `.confirmationDialog` (native pop) |
| `ConnectedChoice` (Expense/Income on row 1, the third answer below) | A grid of selectable buttons, two per row, kept |
| `NoticeHost` snackbars | A small themed toast overlay (iOS has no snackbar) |
| Vico charts, `CategoryWheel` | Swift Charts: `SectorMark` donut, `BarMark`, `LineMark`; animations off except the wheel's fill |
| `MoneyText(roll = true)` odometer | `.contentTransition(.numericText())`, which is native, with the same rules on when figures roll |
| `MatchedIcon` (stroke matched to text) | SF Symbols, which match the text's weight natively; category icons (`ic_cat_*`) are converted to SVG assets or mapped to SF Symbols |
| `ScanBar`/`SiftBar` wavy, others flat | `ProgressView`; the wave as a custom `Shape` (owner's exception, kept) |
| `LaunchSplash` traced rial sign | SwiftUI `Shape` with `.trim` animation over the same path |
| `ScrollThumb` | The system scroll indicator |
| Markwon release notes | `AttributedString(markdown:)` (the changelog stays, shipped inside the app: the repo is private, so there are no public releases to read) |
| `strings.xml` + `values-ar` (1,024 entries, plurals in 6 forms) | `Localizable.xcstrings`, generated by `tools/` from both files with plural variations |

The `strings.xml` → xcstrings converter also translates placeholders (`%1$s` → `%1$@`,
`%d` checked per use) and maps Arabic's six plural forms explicitly
(zero/one/two/few/many/other).

Different on iPhone:
- **Setup** gets two new first steps:
  1. "Bring your history" (import, which can be skipped).
  2. "Turn on live capture" (the Shortcuts guide, with a test: send yourself a message
     containing "OMR" and Riyal shows that it arrived).
- **Settings:**
  - Updates is replaced by Changelog only.
  - Import and Live capture are added (status, last captured, guide).
  - "Scan range" no longer applies.
  - A backup reminder, since Riyal's inbox is the only copy of the raw messages.
- **Privacy page.** There is no `READ_SMS`. Riyal sees only what the user's automation
  hands it, and nothing goes online at all.

---

## 6. Milestones

The task-by-task list, with what is done, lives in [`CLAUDE.md`](../CLAUDE.md). This
section is the outline.

0. **Spikes.** iPad part passed on 2026-12-09.
   - On the iPad (now):
     - A one-intent test app through the CI → Sideloadly pipeline.
     - The intent run by hand from Shortcuts, with the app closed and the iPad locked.
   - On an iPhone (borrowed or used, iOS 17+, with the bank SIM):
     - Message automation with *Message Contains* and *Run Immediately*: does it fire
       for bank sender IDs, with the phone locked?
     - What the Shortcut input carries: Sender as the bank's name? A date?
   - Reading text out of `sms.db` (`attributedBody`) — can wait, see §1b.
1. **Repo and pipeline.**
   - `Riyal-iOS`, `CLAUDE.md`, `project.yml`, an empty engine package.
   - Decide public or private repo first (CI cost, §2).
   - CI green on Linux and macOS.
   - Sideloaded hello-world on the iPad.
2. **Capture-only build.** The App Intent, `Inbox.jsonl`, the safety-copy reader and a
   bare list of captured messages. Installed on the iPhone as soon as there is one, so
   real messages start collecting while the rest is built. No engine needed: the engine
   rescans the inbox later, so nothing collected now is wasted.
3. **The engine**, in the §4 order, until every test and the parity check pass on Linux.
4. **Intake:** the Android-backup importer, then paste and exporter files; `sms.db`
   last (may slip past 1.0).
5. **UI shell:** theme, fonts, xcstrings, signs, tabs, splash.
6. **Screens** in the order people meet them:
   - Onboarding/Setup (with the Shortcut guide)
   - Home → Transactions + record sheet + manual add
   - Review / Needs a category
   - Analysis + Places → Accounts
   - Settings, Lists, Categories, Backup
   - Budgets and Goals
7. **Distribution:** sideload builds (re-signed by SideStore) until the developer account
   exists, then TestFlight, then App Store review.
   - Review notes: no network collection, and the Shortcut is user-made.

## 7. Risks

| Risk | Mitigation |
| --- | --- |
| No iPhone to test live capture | iPad covers everything else; borrow or buy a used iPhone before milestone 2 ships to real use |
| Message automation doesn't fire or needs a tap on some iOS versions | Spike 0; fallback: the user shares or pastes a message into Riyal (Share extension later) |
| A bank's wording has no shared cue for *Message Contains* | Several automations, one per cue; the guide lists the cues per Omani bank |
| Sideload signature expires; the automation's Riyal action fails silently | SideStore re-signs on the device; the shortcut's safety copy keeps the message |
| Lost phone or new iPhone loses the inbox | Inbox included in the device backup; Riyal backup includes raw messages; reminder in Settings |
| Duplicate rule drops a real second purchase | Check bank formats; only cross-route duplicates dropped where the text can't tell them apart |
| Sender differs between Shortcut, `sms.db` and Android | Normalised sender + alias table (§1c) |
| Regex classes match Unicode on iOS | Explicit ASCII classes; parity corpus with Arabic digits |
| `sms.db` text in `attributedBody` | typedstream decoder; Android backup and paste still work |
| Double maintenance of the parser | Parity corpus in CI on both repos |
| No Mac for debugging | CI logs + simulator tests; occasional rented cloud Mac |
| macOS CI minutes on a private repo | Public repo, or app builds only on demand / tags |

## 8. Verification

- **Engine:** `swift test` in `RiyalEngine/` on Linux or Windows. The tests are counted
  from the output, not judged by the exit code alone. All translated tests and the parity
  JSON pass.
- **App:** the CI macOS job builds the app and runs the simulator tests:
  - the importer on a made-up Android backup and a made-up `sms.db`;
  - the intent appends to the inbox, and duplicates are dropped;
  - two identical messages through the same route are both kept;
  - the safety-copy file is merged and emptied.
- **On the iPad (owner):**
  1. Sideload.
  2. Import an Android backup: records, accounts and labels match Android.
  3. Run *Save Bank Message* by hand from Shortcuts with the app closed: it shows in
     Riyal after opening.
  4. Switch to Arabic and to dark mode: the layout mirrors and contrast holds.
- **On an iPhone:** set up the automation and send a test message containing "OMR": it
  shows in Riyal after opening, including when it arrived while the phone was locked.
- **Repo hygiene:** no real messages, exports or `sms.db` files committed. Every fixture
  is made up in the same shape (the Android ground rule).
