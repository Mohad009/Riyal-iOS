# Riyal-iOS — start here

Riyal for iPhone: a Swift port of the Android app **Riyal** (`../Riyal`, GitHub
`Alyaqdhans/Riyal`, Kotlin + Compose, v1.8.6). Riyal is an expense tracker for **Oman** that
builds its records from bank SMS: no bank login, no typing, nothing uploaded. English and
Arabic (RTL), light and dark.

This repo: `github.com/Mohad009/Riyal-iOS` (public since 2026-12-17), branch `main`.

| Read | For |
| --- | --- |
| this file | rules, environment, where the work stands, the task list |
| [`docs/features.md`](docs/features.md) | what the app does, screen by screen, and how a message is read — the spec |
| [`docs/ios-port-plan.md`](docs/ios-port-plan.md) | why it is built this way: message capture, toolchain, port traps, design mapping, risks |
| `../Riyal/CLAUDE.md` | the Android code map and its rules; the source of truth for behaviour |

## How iPhone gets the messages

iOS gives apps no access to SMS. So:
- **Live:** the user makes a Shortcuts automation (Message › *Message contains* `OMR`)
  that runs Riyal's **Save Bank Message** App Intent. The intent appends the message to
  Riyal's own inbox, `Inbox.jsonl`, without opening the app. On iOS 27 the automation is
  made inside a shortcut, and *Allow Running When Locked* (ⓘ › Privacy) lets it run
  without asking; iOS 17 to 26 have the Automation tab and *Run Immediately*. The steps
  are in the app and in [`docs/live-capture.md`](docs/live-capture.md): change both together.
- **History:** imported once (Android Riyal backup, paste; `sms.db` later).
- The user never describes message formats: the engine **learns** each bank's kinds of
  message from balances and a few yes/no answers, exactly as on Android
  (`docs/features.md` §1). The engine reads `Inbox.jsonl` where Android read the SMS inbox.

## Owner and environment

- The owner has **no Mac**: an **Ubuntu server** (where code is written and the engine
  tested), a **Windows 10 PC** (Sideloadly) and an **iPhone on iOS 27** (the test device,
  since 2026-12-17; real SMS capture is tested on it; the owner corrected its version from
  26 to 27 on 2026-12-23). The first builds were checked on an
  iPad, which the owner no longer uses for testing.
- **Engine:** `cd RiyalEngine && swift test` (Swift 6.4.3 via swiftly; in a non-login shell
  run `. ~/.local/share/swiftly/env.sh` first). Count the tests in the output
  (`Test run with N tests … passed`); don't trust the exit code alone.
- **App:** never built locally. GitHub Actions (`.github/workflows/ios.yml`): engine tests
  on Linux on every push; the app on `xcode-27` (Xcode 27.2, the iOS 27 SDK; XcodeGen from `project.yml`)
  **only on manual "Run workflow" or a `v*` tag**. The repo is public, so standard runners
  (macOS included) cost no minutes. Output: unsigned `Riyal.ipa` artifact; on a `vX.Y.Z`
  tag also a GitHub Release with `Riyal.ipa` and the SideStore `source.json` (M19), and
  the same archive signed and uploaded to TestFlight first (M20).
- **Install:** SideStore on the iPhone (free Apple ID, 7-day signature, renewed on the
  phone with its tunnel on), from the source
  `https://github.com/Mohad009/Riyal-iOS/releases/latest/download/source.json` (README).
  Before M19: the artifact through Sideloadly on Windows. Give the owner click-by-click
  steps with where each button is, and what to do if it isn't there.
- Bundle id `com.mohad009.riyal`, iOS 17+, **iPhone only** (owner, 2026-12-10).
- The owner's real Android backup (with message text) was checked here on 2026-12-10, counts
  only, and never copied: every record has its text; it imports, and a full rescan keeps
  every record, category and amount. Their real files stay outside the repo.

## Ground rules

Carried over from the Android repo's owner rules, translated to iOS:

- **No real data anywhere** — commits, code, tests, docs, changelogs. No message text,
  names, amounts, balances, account digits, references or shop names from real messages.
  Use made-up data in the same shape ("OMR 10.000", "a/c ####1234", "at Example Cafe").
  Never commit `sms.db`, backups, exports, inbox files or screenshots of real data.
- **Commits:** subject `area: a plain-English sentence`, body explains *why*. No
  attribution trailers (no `Co-Authored-By`).
- **Every string in English and Arabic** (`Localizable.xcstrings`), Arabic plurals in all
  six forms. No hard-coded user-visible text.
- **Money shows signs, not codes** (the Omani rial sign drawn from its path data).
- **Design the iPhone way** (owner, 2026-12-17: "forget everything about the Android
  version, think of it as only iPhone"). UI and UX follow iOS conventions and iOS 26's
  Liquid Glass; Android is a reference only when the owner asks for something from it.
  Don't justify a design choice by "Android does it". This replaces the earlier parity
  rules for design (Android's look, the Material palette, Noto fonts, motion copied from
  Android in `docs/features.md` §3 and the plan's §5). **Not design, so unchanged:** the
  engine, ids and data formats (Android backup import, `Txn.id`, JSON keys).
  The owner's three decisions (2026-12-17), final:
  - **Colour:** iOS system colours (`systemBackground`, the grouped backgrounds, `label`,
    `secondaryLabel`, fills), which follow light, dark and Increase Contrast by
    themselves; the accent is the **system blue** (owner, later on 2026-12-17: the gold
    first chosen looked like other apps'; iPhone gives apps no theme colour of the
    user's, so the system's own is the one that follows the phone); money in and out
    in system green and red. No brown (Android's Material containers). Don't suggest a
    fashionable accent of the app's own.
  - **Font:** the system font (SF Pro, SF Arabic), with Dynamic Type; figures use
    `.monospacedDigit()`. No bundled fonts.
  - **Minimum iOS 17:** standard components turn to Liquid Glass on iOS 26 by
    themselves; custom glass only behind `if #available(iOS 26, *)`.
- **Native components only** (SwiftUI `List`, `TabView`, `.sheet` with detents,
  `.swipeActions`, `.contextMenu`, `.searchable`, `Menu`, Swift Charts, SF Symbols,
  `.sensoryFeedback`). No hand-drawn widgets.
- **Responsive, never fixed:** money through `MoneyText(role:)` (one type scale mapped
  to Dynamic Type), one tab layout placed by the system's bars and safe areas, no fixed
  heights or offsets that don't scale (use content size, `@ScaledMetric` or aspect
  ratios). Check with the screenshots job on several iPhones, text sizes and both
  languages before sending the owner a build.
- **Motion only where it means something** (a figure rolling to a new value, a sheet,
  iOS's own transitions); Reduce Motion respected.
- **`RiyalEngine` stays pure Swift**: no UIKit, SwiftUI or AppIntents; must build and test on
  Linux. One Swift file per Kotlin file, same name; its Kotlin tests translated in the same
  step, with the same made-up messages.
- **Keep Android's ids and formats:** `Txn.id` hash bytes, JSON keys and optional fields,
  `SmsParser.VERSION`, `Skeleton.VERSION`, `SCHEMA_VERSION` — so an Android backup imports.
- **Port traps** (plan §4): positions are UTF-16 offsets (`JRegex`, `String.k(_:_:)`,
  `kIndexOf`…); regex patterns are copied **verbatim** into `JRegex` (Android phones run
  ICU regex, as iOS does); text rules via `KotlinText`/`kTrim`/`kIsBlank`; money maths
  via `JavaDecimal`; message ids through `Core/SHA256.swift` (no package dependencies).
- Edit regex source with the Edit/Write tools, never inline `sed`/heredocs (backslashes).
- **One branch per milestone** (owner, 2026-12-10): never commit app work straight to
  `main`. Each fix or feature milestone (M8 on) gets its own branch, built once at its end,
  and merges to `main` only after the owner has checked that build on the device.
- **Stacked milestones, checked one by one** (owner, 2026-12-17): the branches M8–M13 and
  `iphone-docs` are stacked (each from the one before). Each has its own PR into the branch
  below it, its own iPhone build and its own device check, and merges only after the owner
  says that one is good, in order. A compile error is fixed on the branch that brought it
  in, and the branches above are rebased (`git rebase --update-refs`). Merge with a merge
  commit, never squash: a squash rewrites what the next branches are built on.
- **While the owner tests, collect, don't fix** (owner, 2026-12-10): findings from a device
  check go into a list (outside the repo) and become a fix milestone the owner starts.
  Answer questions, but no code changes, commits, pushes or builds until then.

## How to work through the task list

1. Read **Where we are**, then take the first unticked task in the current milestone
   (unless the owner asks for something else).
2. For engine tasks: open the Kotlin file and its tests in `../Riyal`, port both, run
   `swift test`, and note the test count.
3. A task is **done** when: the code is in, its tests pass (count noted), CI is green if it
   was pushed, and anything the owner must check on the iPhone is listed.
4. Tick it: `- [x] … — 2026-12-09, 41 tests` (date, and test count or "on iPhone ✓"). Update
   **Where we are**. Commit the code and this file together.
5. Push when the owner asks, or when an iPhone build is needed. Trigger the macOS build only
   when there is something new to install.
6. **Build and review at every milestone's end** (owner's rule, 2026-12-09): before starting
   the next milestone, push, run the full workflow (`gh workflow run ios.yml --ref <branch>`:
   from M8 on, the milestone's branch),
   and review the milestone's code; fix what either turns up first. **Only at a
   milestone's end** (owner, 2026-12-09: no build per task). Inside a milestone, commit
   locally and run `swift test` here; push only at the milestone's end too. The UI
   walk-through (M18) is not part of the build (owner, 2026-12-19: it took over an hour);
   run it only when the owner asks (`-f run=uitests`). **Every build the owner is asked to
   check is published** (M19): a `vX.Y.Z` tag on the checked commit builds it and makes a
   GitHub Release with `Riyal.ipa` and the SideStore `source.json`, so the owner updates
   in SideStore. Since the repo
   went public (2026-12-17) builds cost no minutes; a full build takes about 30 minutes.
   If a milestone-end build fails, fix and rebuild once per fix batch, not per error.
7. If a task turns out wrong or too big, split or edit it here rather than working around
   the list.

## Decisions made while building

- **Strings:** `Riyal/Resources/IOS.xcstrings` holds iOS-only strings, written by hand
  (`Text("key", tableName: "IOS")`). `Localizable.xcstrings` will be generated from
  Android's `strings.xml` (M5) and never hand-edited. Keys are Android-style names.
- **Engine strings:** the engine has none. `VerboseLog.attach(VerboseStrings)` gives it the
  app's; Android string ids become their resource names (`R.string.scanlog_x` →
  `"scanlog_x"`). Unattached (tests), keyed lines are empty, as on Android.
- **Shared state:** `Verbose.shared` and `Currencies` overrides are process-wide, as on
  Android. Tests that change them are `.serialized` and reset them; prefer passing a
  `VerboseLog` in where a test needs to read the log.
- **Regex engine:** Android's `java.util.regex` runs on ICU on the phone, the same engine as
  `NSRegularExpression`, so patterns are copied unchanged. Android's unit tests run on the
  JVM's own engine (ASCII `\d \s \w`); a ported test that fails only because of that is
  listed under Android quirks, with what the phone actually does.
- **Map order:** Kotlin's `mapOf`/`groupBy` keep insertion order and `HashMap`/`HashSet`
  iterate in hash order; Swift dictionaries do neither. Where order decides a result it
  is kept explicitly (`groupBy` helper, ordered lists); where Kotlin used hash order (e.g.
  `WordLearner`'s words) Swift uses a fixed order, which can only change which of two
  equal words is named, never a decision.
- **Stable sorts:** Kotlin's sorts are stable and Swift's `sorted` is not; ports use
  `kSortedBy`/`kSortedWith`. Where Kotlin sorted a map's entries in saved order (budget
  lines), equal keys go by id.
- **Store and JSON:** `Store` is a class behind a lock, loaded in `init`, read through
  properties, with `onChange` after every change (Android: coroutines and flows); the app
  model re-reads on it. JSON goes through `Core/JSON.swift`, which behaves as Android's
  `org.json` (key order, whole numbers, `optString` of null is "null", reference
  semantics), so Store and Backup port line for line and read Android's files. Sets and
  maps are written sorted, for a stable file.
- **Parity corpus:** `tools/parity/run.sh` regenerates it (JDK 21 and kotlinc 2.5.0 are in
  `~/.local/opt` on the server: `JAVA_HOME=~/.local/opt/jdk21
  KOTLINC=~/.local/opt/kotlinc/bin/kotlinc tools/parity/run.sh`). Nothing is added to the
  Android repo. Add a message shape to `messages.txt` whenever a new one turns up, and
  regenerate after `SmsParser.VERSION` or `Skeleton.VERSION` changes (a test says so). It
  runs on the JVM's regex engine, not the phone's ICU: keep its messages to plain spaces
  and digits, which both read alike.
- **Backups bring their messages:** iPhone has no inbox to re-read, and a full rescan keeps
  only records whose message is in Riyal's inbox. So importing records also adds each
  record's message to `Inbox.jsonl` (route `androidBackup`), only where the text hashes to
  the record's id. A backup saved without message text still imports, but its records
  cannot be rebuilt and a full rescan drops them: the import screen must say so
  (`Offer.textMissing`) and ask for a backup with text.
- **History means a full scan:** the usual scan reads only messages dated after the last
  one's mark (less 48 h), so history put in later would never be read. Whatever adds
  messages to the inbox other than the Shortcut (backup, paste, export, `sms.db`) calls
  `ScanWindow.noteAdded(entries, prefs:)` after writing them; the next scan then reads
  everything (`HISTORY_ADDED`, log key `scanlog_reason_history` in `IOS.xcstrings`). The
  mark is a time, so history added while a scan runs waits for the next scan. Any full
  read drops records whose message isn't in the inbox, which is one more reason a
  backup without text needs the warning.
- **Pastes skip what is already in:** a pasted time is often a guess, so the inbox's
  time-window test can't spot a copy. `Paste.fresh` drops pasted messages whose sender
  and words are already in the inbox (any route, any time); the paste screen says how
  many were skipped. Two identical messages from one sender in separate pastes become
  one, which is accepted (bank messages carry a balance or a time).
- **Coming back is a launch:** Android scans when the app is opened fresh, which there
  means after leaving it with Back. iOS has no such leaving, and the Shortcut adds
  messages while Riyal is away, so coming back from the background counts as a launch
  (`MainTabs`: `autoScanOnLaunch(fresh: true)`), quiet and incremental as on Android.
- **No "how far back" question:** Android asks once which part of the inbox to read. On
  iOS the history read is what the user brings in (Setup's first step), so onboarding
  sets `ScanHistory.all` and Settings has no scan range (plan §5).
- **Name clashes in app code:** the Objective-C runtime declares `Category`; app code
  writes `RiyalEngine.Category`. The engine (pure Swift) can keep the bare name.
- **iOS-only engine log keys** live in `IOS.xcstrings` with the rest of the iOS strings
  (`log_import_messages`); the app's `VerboseStrings` looks a key up in `Localizable`, then
  `IOS`. Regenerate `Localizable.xcstrings` with `python3 tools/strings/convert.py` whenever
  Android's strings change.
- **Changelog in the app:** Android reads its releases from GitHub; this repo was private
  when this was decided, and the notes stay in the app so Riyal never goes online. The notes ship as `Riyal/Resources/Changelog.md` (a
  `<!-- release: X.Y.Z date -->` line per release, newest first, Android's notes shape,
  Arabic after `<!-- lang:ar -->`), named in `project.yml` so XcodeGen copies it. Add a
  release's notes there with each version; a test checks every release has both
  languages. Riyal then never goes online.
- **Capture reads at once (M11):** the Save Bank Message intent runs in the app's own
  process (launched in the background if need be), so it reads through `AppModel.shared`,
  the model the window uses: one store, one scan at a time, no clash with the open app.
  It saves the message first, then runs the usual incremental scan, never during the setup
  or a repair. A pass that must read everything (`ScanEngine.plan`: nothing read yet, an
  update, new history) runs only up to 500 messages (`READ_ALL_UP_TO`); past that a
  notification says the message waits, and a tap reads it (M21).
  `CaptureNotice` says from the store what the message became; nothing to tell, no
  notification. A notification's identifier is the message's id, so one message makes
  one notification. It names a category as the screens do, so built-in ones read in
  English in Arabic too: `Categories.setNames` is never called, though the `cat_*`
  strings exist (found while building M11; on the findings list, not fixed).
- **The widget reads a snapshot, not the store (M12):** the plan was to move the store
  into the App Group's folder. Instead the app writes `widget.json` there
  (`WidgetSnapshot`: spent this month, the budgets of this month and the next two) after
  every store change, the budgets switch, the default currency and the Shortcut's read,
  and reloads the widget only when the figures change. Nothing is migrated, the widget
  never touches the store, and if a sideload drops the App Group the app runs as before
  (`containerURL` is nil, nothing is written, the widget asks for Riyal to be opened).
  The snapshot is read at later moments too: a new month shows nothing spent and the
  budget made ahead for it; the timeline has an entry at each midnight to the month's
  end. Before the setup is done the file is removed. The widget compiles `SignShape.swift`
  and `MoneyLine.swift` (its own file now) to draw the rial sign; its strings are its own
  `RiyalWidget/Localizable.xcstrings`. CI signs the widget and the app ad hoc with their
  entitlements, since an unsigned build carries none for Sideloadly to keep.
- **What Riyal can know of the Shortcut (M21):** iOS tells no app whether an automation
  exists or is on, so nothing says "isn't on". `CaptureHealth` goes by what was seen: a
  message, the user's word ("I've made it", `Prefs.captureMadeAt`), and a run with no text
  (`Prefs.captureEmptyAt`; the intent's Text is optional so that such a run arrives at
  all). Their word stands a week. `CaptureOutcome` says beside each captured message what
  became of it; Riyal reads banks only, so a friend's test text is never a record.
- **The guide's video is iOS 27's (M21):** it shows Shortcuts as it is there, so it is
  shown only there; earlier versions get their own written steps. Arabic shows the English
  one until there is a `LiveCaptureGuide-ar.mp4`.
- **Rows of a List (M21), what broke:** a `.sheet` or `.alert` on a `Section`
  goes to each of its rows, and one tap opens and closes it: hang it on the List. A `Label`
  anywhere in a row gets the list's wide icon column: `.labelStyle(.inline)` unless it is
  the row's one label. A `Label` button as a `ContentUnavailableView`'s action in a List is
  drawn as a tall empty column: give the action a row of its own. And
  `containerRelativeFrame` in a row takes the row as its container, not the screen (the
  guide's video came out 40 points tall).
- **One category picker (M21, M22):** `CategoryTiles`, for one or several: three rows that
  swipe sideways together in lined-up columns, the most used first, no Show all and no tick (the
  owner, 2026-12-23; ragged rows cut at both edges were turned down in M17, so a swipe rests on
  a whole column; not in Arabic, where iOS 27's `.viewAligned` stops some 80 points off, seen
  again in M23). Its place is only ever set (`ScrollViewReader`, once, as it opens), never bound:
  `scrollPosition(id:)` also writes where the row has got to, and each write drew the picker
  again and put the row there in the middle of a swipe (M23). The
  chosen one is filled with the accent and keeps its size; the picker opens on it, and takes
  the row's own insets.
- **A sender Riyal doesn't know (M22, iOS only):** the Shortcut picks messages by a word banks
  write, so the first one that says money moved (`NewSenders`) is reason to ask, where Android
  leaves it out in silence. `AppModel.newSenders` are those not yet answered, shown by one
  card (`NewSenderCard`) on Home, on the setup's accounts page and under Live capture, with a
  notification as the message arrives. A yes goes through `Prefs.addSender`, which also marks
  the scan's one-time clean-up of added senders done: it would drop a yes given before the
  first scan.
- **Kinds in colour (M22):** the chosen Expense is red and Income green, a transfer iOS's grey:
  `KindSwitch` is UIKit's segmented control, since SwiftUI's takes no colour, on the red and
  green iOS keeps for Increase Contrast, as its words are white. Add's amount is in the same.
- **The guide's video leads (M22):** a picture of the finished Shortcut as wide as its card,
  played in the system's player over the screen, which may float over Shortcuts (Picture in
  Picture, hence `UIBackgroundModes: audio`; the simulator can't show it). The written steps
  wait behind a tap, but where there is no video (before iOS 27) they are on the page. The one
  step the video leaves out, Allow Running When Locked, is said beside it.
- **Drawn art and direction (M17):** SwiftUI mirrors a `Shape`'s path in a right-to-left
  layout, so drawn art goes through `drawnAsIs()` (pinned left to right) and is turned
  round by hand only where meant (Android's `autoMirrored` icons). An
  amount alone has no letter to set its direction, so `MoneyLine` starts it with a
  mark in the screen's direction: in Arabic the rial sign then sits left of the figure.
  Amount fields are UIKit's own field (`AmountField`), set left to right with Latin
  digits as typed: SwiftUI's field in a right-to-left screen, either way round, edited
  the figure out of sight until the focus left it.
- **The widget's group (M17):** a sideload may sign the app with a renamed App Group, so
  `WidgetShare.group` is the first group the install was signed with
  (`ALTAppGroups`, then the embedded profile, then the built name) that iOS opens a
  folder for. Settings › Live capture says whether it does.
- **UI tests (M17, M18):** `RiyalUITests`, its own scheme. M18's walk goes through every
  screen on the demo store in English and Arabic (a `*WalkUITests.swift` per screen or
  area, sharing `Walk.swift`): controls are found by accessibility identifier or by the
  app's own words read from the string catalogs, and each step is checked as drawn
  (inside the screen, with a size, touchable) and keeps a screenshot. They run only when
  asked (`-f run=uitests`; the owner took them out of the builds on 2026-12-19, as they
  took over an hour), in ten jobs side by side: English and Arabic, each
  in five parts shared out by each class's measured time (`tools/uitests/run.sh <en|ar>
  <result> <part> 5`; give a new class its time there). A failed test runs once more
  and fails only twice. With classes named (`-f tests=Picker`) the simulator is recorded too
  (`ui-screen.mp4` in the artifact), for what lasts one frame (M23). Demo launch
  arguments: `-RiyalOpen review|needsCategory|add|restore` (a page or sheet; `restore`
  offers a made-up backup as iOS's picker would hand one over; since M22 also
  `insights|stats|places|lists|categories|deleted|category|filtered|notice`, what the
  screenshots hadn't shown), `-RiyalFresh` (a first
  launch with made-up messages in the inbox), `-RiyalAppearance dark`.
- **Subscriptions (M13, iOS only):** a subscription stores a renewal day and a step; the
  next renewal is worked out on every read, never stored: the last charge at its shop
  (same currency, name compared trimmed and lowercased) on or after a few days before the
  saved day (2 for a week up to 30 for a year) moves it to a step after that charge, and
  days gone by roll forward. Reminders (`Subscriptions.reminders`, 9:00, the next three
  renewals and a trial's end, at most 60) are set by `SubscriptionReminders` under ids
  starting `sub.`, again only when their text or time changes, from `AppModel.reread`
  and when the notification answer changes. The store writes `subscriptions` and
  `notSubscriptions` only once there are any; backups carry them in the Budgets part,
  whose Android label doesn't name them (`Localizable` is generated, so not changed).
  The tap shares `CaptureNotifier`'s delegate (one per app).
- **Releases (M19):** a release is a `vX.Y.Z` tag, pushed on the commit the owner is to
  check (an annotated tag: its message, the milestone and what to check, heads the notes).
  The existing tag build is the publish, so nothing builds twice: build, test, package,
  then `gh release create` (full, `--latest`) with `Riyal.ipa` and `source.json`, and a
  check that every address in the published source answers. The tag must be
  `v` + `MARKETING_VERSION`, and the Changelog must have that version (both stop the
  build otherwise); raise both in the milestone. The build number is worked out in CI:
  one past the last release's (read from its `source.json`, or its `.ipa` the first time),
  or `CURRENT_PROJECT_VERSION` if higher; manual runs keep `project.yml`'s. So a build
  given out can't repeat a number, SideStore offers the Update, and the scan fingerprint
  re-reads once. A fix after the owner's check is a new patch version, never a re-used
  tag. `tools/release/source.py` writes the source from the `.ipa` itself (SideStore
  reads AltStore's format; keys checked against SideStore's decoder), carrying earlier
  releases newest first; v1.0.0 (its app reads 0.1.0, build 4) was published by hand
  before there was a source and is listed from its own `.ipa`.
- **TestFlight (M20):** the tag build's one archive (unsigned, then ad-hoc signed with
  the entitlements, as the SideStore `.ipa` always was) is both SideStore's `Riyal.ipa`
  and, signed in CI with `codesign` (each part: its App Store profile embedded, the
  entitlements it was built with plus what the profile grants; frameworks, widget, app)
  and uploaded with `xcrun altool --upload-app` and the API key, the TestFlight build, with
  the same version and build number. `xcodebuild -exportArchive` was tried first and
  refused three ways (below, and with manual profiles: "requires a provisioning profile
  with the App Groups feature" although both carry it), so CI no longer uses it. The team is an **Individual** team (the owner's friend is the
  Account Holder; the owner is an Admin user, who can't open Certificates, IDs & Profiles or
  make keys). Cloud signing with an API key failed twice: a Developer key isn't allowed to
  cloud-sign, and with an Admin key Xcode's request for the team's App Groups answers 401, so
  it can't make profiles for the App Group. So signing is manual: the Account Holder made an
  Apple Distribution certificate from a request made on the owner's server (private key and
  files in `/home/mohad/riyal-signing`, outside the repo) and two App Store profiles with the
  App Group; they are the secrets `DIST_CERT_P12`, `DIST_CERT_PASSWORD`, `PROFILE_APP`,
  `PROFILE_WIDGET`, set with `gh secret set` from that folder. **All expire 2027-12-21**: the
  Account Holder makes a new certificate (new request) and regenerates both profiles before
  then. The build checks each profile (right bundle id, no devices, the App Group) before
  signing. The API key (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, Admin) uploads, and
  `tools/testflight/asc.py` (stdlib + openssl for the ES256 JWT, tests in the Linux job)
  checks the key and the app record before the tests, skips the upload when a re-run finds
  the build already there, and waits (45 minutes at most) for processing VALID and
  TestFlight READY, failing on INVALID, FAILED or Missing Compliance. The GitHub Release is
  published only after that. Secrets are read only in tag-build steps; the key, the
  keychain and the profiles are removed by an `always()` step. The repo is public and the
  certificate carries a person's name, so Xcode's output is filtered (only errors and
  progress, never identities); a log that showed it was deleted (2026-12-21).
  SideStore installs Riyal as `com.mohad009.riyal.<its team id>` (its `appendTeamID`,
  default on), so the TestFlight copy is a second app beside it: records move by backup,
  the Shortcut's action is re-added (README, "Install with TestFlight").
- **Xcode 27 (M22):** the owner's word, 2026-12-23: releases, screenshots and UI tests are
  all built with the Xcode named once in `ios.yml` (`XCODE_27`), not the runner's default,
  which moves by itself. iOS 26's simulators are on the `macos-26` runner alone, so shots
  and tests there run the app built on `xcode-27`. In this SDK `@State` is a macro: don't
  give a property a default where it is declared and set it again in `init`.
- **One of each piece (M22):** a row's circle is `RowBadge` (40 points, 12 to the words, both
  scaling) and a button under such rows `RowAction`; a page's bar buttons take `barInk(on:)`
  (the text's colour, blue only while something is on; before any `.sheet` on them); the
  answers under a card's question are `Answers` with `QuietAnswer`; a card outside a List is
  `.card(colors)`. A List of cards takes `.listSectionSpacing(.compact)`; Settings and forms
  keep iOS's own. Orange words are `tertiaryText`, orange bars and icons `tertiary`, and a
  plan's colour and icon come from `RiyalColors.tone(_:)` and `BudgetProgress.symbol`. Every
  bar is a `ProgressView`: the goal's wave (M9) went on the owner's word.
- **Arabic type (M22):** `convert.py` turns straight quotes into «» and puts each percentage in
  an isolate (U+2066 … U+2069) in strings with Arabic letters. **iOS isolates every value it
  puts into an Arabic sentence** (`String(format:locale:)`), so such a value says nothing of
  the line's direction: never a direction mark (U+200E) inside a string, which then becomes
  the line's first letter and turns it round; and an amount in a sentence says its own
  direction (`MoneyWriting.sentence(rightToLeft:)`), or its sign lands right of the figure.
- **Margins outside a List (M22):** `.padding(.horizontal, .cardMargin)`, never a number: a List's
  cards stand 16 points in on most iPhones and 20 on the largest, and `scenePadding` is 16 on
  those too (measured on the Pro Max's pictures).
- **Java arithmetic:** money maths goes through `JavaDecimal` (DECIMAL64, HALF_UP/HALF_EVEN
  as Kotlin used them) so figures match Android to the baisa.

## Android quirks found while porting

Ported as they are (parity first); worth fixing in **both** apps together, then bumping
`SmsParser.VERSION` if parsing output changes.

- `Numerals.latin` lists the plain space three times where special spaces (probably
  U+00A0, U+202F, U+2009) were meant, so a no-break space inside an amount is not
  normalised.
- Transactions' Oldest order groups the records by day in the order they come, which is
  newest first, so Oldest shows the same as Newest. iOS sorts first (a UI fix, no parsing
  change).

## Where we are

- **2026-12-09:** environment set up; spike 0 passed on the iPad (Save Bank Message runs
  from Shortcuts without opening the app; sender and time arrive correctly).
- **2026-12-09:** M2 done (one iPad check left for the owner). M3: core, model, Prefs,
  SmsParser, TemplateFields, Categorizer, Learning, WordLearner, Stats, Goals,
  MoneySenders, TransferMatcher, AccountDiscovery, SenderLists, Store, Backup, ScanEngine
  the UI maths and the small data files ported, 490 engine tests, all Android cases
  passing unchanged on ICU, and the parity corpus matching Android field for field.
- **2026-12-09:** M4: Android backup import, paste and exporter files in the engine (512
  tests); `sms.db` waits for an iPhone backup to test with.
- **2026-12-09:** M5: strings converter; `Localizable.xcstrings` generated (1024 strings).
- **2026-12-09:** M5: theme colours and currency sign paths in the engine (522 tests).
- **2026-12-09:** pushed; full workflow green (run 48412906994): 522 engine tests on Linux,
  the engine and app built for iOS on the Mac runner, 6 app tests on the simulator. M3 done.
- **2026-12-09:** M3/M4 review: history put in behind the scan mark was never read (fixed:
  `ScanWindow.noteAdded`, `HISTORY_ADDED`); pastes could make second copies (fixed:
  `Paste.fresh`); a CSV's "Message Date" could be taken for its text (fixed). 528 tests.
  Left open, to check with real files: an exported CSV whose days are all 12 or less is
  read day-first (right for Oman, wrong for a US-format file); a message both caught by
  the Shortcut and in an Android backup keeps whichever copy was written first, so the
  backup record's edits may not attach (rare: only around the switch of phones).
- **2026-12-09:** M5: theme in the app (green on CI), money text written (538 engine tests;
  app part waits for the M5 build). Builds are now only at a milestone's end (rule 6).
- **2026-12-09:** M5: app model, tabs + notices + splash, category icons (554 engine tests).
  M5 build and review: read over first (a sign-weight bitmap CoreGraphics may refuse, a
  double load), then the build found a bare `Category` clashing with the Objective-C
  runtime's, XcodeGen asking the new asset catalog for an `AppIcon`, and signs rounded up
  to whole pixels (a blank sliver after them); all fixed. Green on run 48427822064: 554
  engine tests, 32 app tests on the simulator, `.ipa` built. About 100 Actions minutes
  for the four runs.
- **2026-12-09:** M6: Onboarding; Setup's questions (engine) and its Reading, Accounts,
  Questions and Done steps; then Bring your history (backup, export file, paste) and
  Turn on live capture. Setup done. Home, with the period bar, filter and record row
  the other tabs share, and the Shortcut health check (572 engine tests).
- **2026-12-10:** M6: Transactions (572 engine tests; app tests wait for the M6 build).
- **2026-12-10:** M6: the record sheet (Read wrong? and manual add are their own tasks now).
- **2026-12-10:** M6: Read wrong? (578 engine tests).
- **2026-12-10:** M6: manual add; the record sheet task is done.
- **2026-12-10:** M6: Needs review.
- **2026-12-10:** M6: Needs a category.
- **2026-12-10:** M6: Analysis's figures, wheel and the category page.
- **2026-12-10:** M6: Analysis's charts.
- **2026-12-10:** M6: Analysis's insights; the Analysis overview is done.
- **2026-12-10:** M6: Places.
- **2026-12-10:** M6: Accounts.
- **2026-12-10:** M6: Settings, with the scan sheet and exchange rates (583 engine tests).
- **2026-12-10:** M6: Lists.
- **2026-12-10:** M6: the Categories editor.
- **2026-12-10:** M6: Deleted; Lists, Categories and Deleted are done.
- **2026-12-10:** M6: Budgets and Goals.
- **2026-12-10:** M6: backup, restore and CSV export, the activity log, the changelog and
  the privacy page (591 engine tests). Every M6 task is in but the live-capture video.
- **2026-12-10:** M6 build and review. Read over first: the backup's save sheet was asked
  for while its parts sheet was still closing (now waits for `onDismiss`). The build then
  found, in five short passes: a retroactive `Identifiable` whose `id` had to be public;
  `Banks.looksLikeBank` called through `AccountDiscovery`; `.caption` for UIKit's
  `.caption1`; a loop inside a `body`; `fileExporter`'s cancellation callback, which a
  document doesn't have; two inits reading `self` before every property was set. And a
  flaky engine test: CurrenciesTests' rates changed ScanEngineTests' scan fingerprint
  (suites sharing the rates now sit in one serialized parent, `SharedState`). Green on run
  48485207001: 591 engine tests, 59 app tests on the simulator, `Riyal.ipa` built, no
  compiler warnings. About 110 Actions minutes for the runs (Mac jobs fail in a minute).
- **2026-12-10:** iPad check, first finding: picking a backup did nothing. SwiftUI clears
  `fileImporter`'s `isPresented` before calling its completion, and the completion read
  that flag to know what the file was for (fixed: `HistoryImporter.pickedFor`). Picked
  files are now read through `NSFileCoordinator` (iCloud files not yet downloaded).
  Green on run 48499252104: 591 engine tests, 60 app tests, `.ipa` built.
- **2026-12-10 to 12-15:** the owner's iPad check of the M6 build turned up M8–M14
  (collected outside the repo, then copied into the task list on 2026-12-16).
- **2026-12-16:** M8 (`fixes-1`, local only): the app icon from Android's, and Settings'
  history rows moved into Data. 591 engine tests. Reviewed (`git diff main..fixes-1`),
  nothing found. **Not built**: Actions minutes are out; the M8 build checks the asset
  catalog (the dark and tinted appearances) and SettingsView.
- **2026-12-16:** M9 (`android-1.8.7`, local only): Android 1.8.7 caught up but Repair.
  Engine: money sent back pairs with the payment it undoes (`Reversals.returned`); the
  scan fingerprint holds the build number. App: income's colours, a new order scrolls to
  the top, Home's title, bell and tray (latest records gone), one period, the sort icon,
  Settings without Scan now and Where it lives, a quieter launch scan, the wavy goal bar;
  strings regenerated from 1.8.7. A flaky StoreTests (shared custom categories) fixed.
  595 engine tests. Reviewed (`git diff fixes-1..android-1.8.7`): the bell's count didn't
  mirror in Arabic (fixed). **Not built**: Actions minutes are out.
- **2026-12-16:** M10 (`repair`, local only): Settings › Repair, from Android 1.8.7. Engine
  ported with `RepairTest` and our own whole-repair tests (604 engine tests); the app's
  sheet and row. Reviewed (`git diff android-1.8.7..repair`). **Not built**: Actions
  minutes are out.
- **2026-12-16:** M11 (`capture-notifications`, local only): the Shortcut's action reads
  the message it saved and says what it was in a notification; a tap opens Needs a
  category or Review. Setup asks for notifications, Settings can turn them off. 619
  engine tests. Reviewed (`git diff repair..capture-notifications`): an open scan sheet
  closed when a message arrived, and the question asked for badges it never uses (both
  fixed). **Not built**: Actions minutes are out.
- **2026-12-17:** M12 (`widget`, local only): a Home Screen widget, small and medium,
  with spent this month and the budget left, read from a snapshot the app writes into the
  App Group (the store doesn't move). 631 engine tests. Reviewed (`git diff
  capture-notifications..widget`), nothing found. **Not built**: Actions minutes are out;
  its build is the first with an app extension and entitlements, so expect XcodeGen or
  signing fixes there.
- **2026-12-17:** M13 (`subscriptions`, local only): Settings › Money › Subscriptions,
  with found ones to follow or turn down, adding by hand, a free trial's last day, and a
  reminder 1, 3 or 7 days before each renewal as the phone's own notification; a charge
  at the shop moves the next date on. 656 engine tests. Reviewed (`git diff
  widget..subscriptions`): a trial's row counted days to a renewal set before the trial's
  end (fixed). **Not built**: Actions minutes are out.
- **2026-12-17:** the owner now tests on an iPhone (iOS 26); the docs say so (branch
  `iphone-docs`, on `subscriptions`). The repo history was scanned before a possible
  switch to public: no secrets, emails or real message data (checked locally against the
  owner's files, counts only).
- **2026-12-17:** the repo is public (the owner, after the history scan), so builds are
  free. A README credits the Android project. Every branch pushed, with stacked PRs.
- **2026-12-17:** M8–M13 and the docs built, checked on the iPhone and merged (main
  3e0fda6).
- **2026-12-17:** M15 (`design-1`): the design pass from the owner's iPhone screenshots.
  Transactions and Analysis get their large titles (their controls are the list's first
  rows now), search in the navigation bar, controls as wide as the cards, amounts larger
  than their labels, Add only on Home and Transactions, one sort icon, shorter transfer
  lines, "Read in last scan", flat-ended wheel slices, wallets shown as wallets. 657
  engine tests. Reviewed (`git diff main..design-1`): Places' header went through an
  `AnyView` a List may not see into (fixed).
  Green first time on run 50069868757: 657 engine tests, 67 app tests, `.ipa` built, no
  compiler warnings.
- **2026-12-17:** M16 (`redesign-1`, from `design-1`): CI screenshots on a made-up demo
  store; iOS system colours with a gold accent, the system font, money type roles; Home
  restyled (system large title, one summary card, larger amounts, glass period button,
  money out and in stacking when they don't fit). 660 engine tests. Screenshots looked
  over on the SE, iPhone 16 and Pro Max; waiting for the owner's OK on Home before the
  other screens. The colours and font reach every screen already; their layouts don't.
- **2026-12-17:** the owner turned the gold down (seen in another app) and asked for the
  phone's theme: the accent is the system blue. Then every screen: Analysis shares
  Home's summary card, every amount takes a money role, balances in the text colour,
  a long press on records, haptics, the tab bar shrinking on iOS 26, no fixed heights.
  660 engine tests. Reviewed (`git diff design-1..redesign-1`).
- **2026-12-17:** M16 built: run 50125920221 green (667 tests: 660 engine, 67 app; no
  warnings); its screenshots showed a warning's orange wash turning brown on black
  (fixed: neutral fill, orange icon). Green again on run 50130226294, the build the
  owner checks. PR #9 into `design-1` (after #8).
- **2026-12-17:** M15 and M16 checked on the iPhone and merged (main b3c8b0b).
- **2026-12-17:** M17 (`fixes-2`): the owner's findings from that check. The period's
  arrows (List row buttons), drawn art mirrored in Arabic (the splash's sign, category
  icons, the wheel), the rial sign left of the figure in Arabic, an amount typed in
  Arabic drawn out of sight (reproduced by a new UI test, then fixed in all six amount
  fields), the widget's group looked up as the install was signed, Transactions' list
  kept on the model and given in parts (14.3 s first open on a ten-year demo before),
  "the messages Riyal has kept" for "inbox". 662 engine tests. Reviewed
  (`git diff origin/main..fixes-2`).
- **2026-12-17:** M17 built (run 50161032145) and checked on the iPhone: the arrows, the
  splash, the icons and the sign's side good; an amount typed in Arabic still showed
  only once the focus left the field (the UI test had checked its value alone); the
  widget said the install came without the App Group (the sideload). From the owner's
  screenshots: Add's categories scattered, Review and Needs a category with no title, a
  strip pinned over them and words cut. Fixed on `fixes-2`: `AmountField` (UIKit),
  category tiles in two columns, both pages redesigned (Needs a category as a list of
  names with a filing sheet). 664 engine tests.
- **2026-12-18:** M17's second build (run 50180129762) checked on the iPhone and merged
  (PR #10).
- **2026-12-18:** M18 (`uitests-1`, from `main`): UI walk-through tests started.
- **2026-12-18:** M18's walk is in: a `*WalkUITests.swift` per screen or area on the demo
  store, English and Arabic, dark mode and the largest text, ten CI jobs with every
  build. It found and fixed: Lists showing nothing until something was typed (Foundation's
  `contains("")` is false), a notice drawn over the tab bar, the custom period's range
  sheet dropped, the budget's pace line breaking words and accounts' names a letter a
  line at the largest text. Five choices went on the findings list (Arabic digits in
  date pickers, no Undo on remove, a notice under the scan sheet, senders the setup
  doesn't read, records of a backup without text gone at the next full read). 664
  engine tests. Reviewed (`git diff origin/main..uitests-1`).
- **2026-12-18:** M18 built: run 50359605210 green (664 engine tests, the `.ipa`, all 22
  walks in both languages; no compiler warnings). Four passed only on their retry (a tap
  landing mid-animation: Analysis's forward arrow once, the record sheet's category,
  Settings' accounts row). PR #11 into `main`, waiting for the owner's iPhone check.
- **2026-12-18:** the owner's check of that build: the notices and the custom range good.
  Fixed on `uitests-1`: Add manually's missing +, the bell's count on iOS 26, the tray's
  height; and, on the owner's word, the findings list's choices (Latin digits in date
  pickers, Undo on remove, the scan sheet saying what came in, text-less backups kept
  through a full read). 665 engine tests.
- **2026-12-19:** built green on run 50467688173 (665 engine tests, the `.ipa`, all 22 walks
  in both languages, no compiler warnings; the record sheet passed on its retry after a UI
  query timed out). On the way: the bell's count goes through the view's own badge (not
  the toolbar item's) in Latin digits; a paste's line said at the top of the scan sheet
  (a notice for after the sheet never came after a paste); the walk waits for iOS's save
  sheet and clears a tile from under a sheet's title bar. PR #11, for the owner's check.
- **2026-12-19:** the owner's check: all good but the notices (archive, remove), which
  never showed on the iPhone once they were inside each tab: back over all the tabs,
  lifted above the tab bar by its measured height. The UI walk-through is out of the
  builds (the owner: too slow; `-f run=uitests` only).
- **2026-12-19:** M18 checked on the iPhone (run 50501749987) and merged (PR #11).
- **2026-12-19:** M19 (`sidestore-source`, from `main`): a `vX.Y.Z` tag publishes its
  build as a GitHub Release with `Riyal.ipa` and a SideStore `source.json`
  (`tools/release/source.py`, 8 Python tests in CI's Linux job), the build number worked
  out in CI; version 1.0.1 (build 5), the app itself unchanged; README: install, update
  and renew with SideStore. 665 engine tests.
- **2026-12-19:** v1.0.1 tagged on `sidestore-source` and published by its tag build, run
  50505278196, green first time (665 engine, 68 app tests, no compiler warnings): the
  Release is the latest, its `source.json` lists 1.0.1 (5) over 0.1.0 (4), every address
  in it answers, the `.ipa` reads 1.0.1 (5) and matches its sha256. PR #12, waiting for
  the owner's check in SideStore.
- **2026-12-19:** the owner installed 1.0.1 through the source, once SideStore itself
  worked: its WireGuard relay (EMProxy) on, Apple's sign-in header set by hand on the
  jkcoxson anisette server (Apple's 503 since 2026-11-20), the widget kept with its own
  App ID. All of it written into the README. At the owner's word: Settings shows the
  version alone (the Changelog's installed mark, which compares that text, works now);
  version 1.0.2 (build 6), the first Update through the source.
- **2026-12-19:** v1.0.2 published by run 50545823086, green (665 engine, 68 app tests, no
  warnings); the source lists 1.0.2 (6), 1.0.1 (5), 0.1.0 (4), every address answering.
  Waiting for the owner's Update in SideStore; then merge PR #12.
- **2026-12-19:** M19 checked on the iPhone (the Update came through SideStore) and merged
  (PR #12). From now on every build the owner checks is a `vX.Y.Z` release. The widget
  works on the iPhone under SideStore (the App Group kept), as it never did under
  Sideloadly.
- **2026-12-20:** M20 (`testflight`, from `main`): each release tag's archive is also
  signed through the App Store Connect key and uploaded to TestFlight, with a wait for
  App Store Connect's processing (`tools/testflight/asc.py`, 8 Python tests); README:
  install with TestFlight, moving the records and the Shortcut over; version 1.0.3, the
  app itself unchanged. 665 engine tests.
- **2026-12-21:** the tag build's cloud signing refused (Developer key, then the App Group
  401 with an Admin key); signing made manual with the Account Holder's certificate and
  profiles (see Decisions, TestFlight). Tag v1.0.3 moved (never published).
- **2026-12-21:** v1.0.3 (build 7) published by run 50866219850, green (665 engine, 68 app
  tests, no warnings): signed with codesign, uploaded with altool, processed VALID and in
  TestFlight (IN_BETA_TESTING) about two minutes after the upload; the Release and the
  SideStore source list 1.0.3 (7), every address answering. Apple warned (90725): from
  April 2027 uploads need the iOS 27 SDK (Xcode 27; moved up in M22). The
  owner's OK, then merged (PR #15).
- **2026-12-23:** M21 (`design-2`, from `main`) started: the design errors and the live
  capture findings from the owner's and a tester's iPhone, the owner's guide video with it.
- **2026-12-23:** M21 built: run 51263929992 green (670 engine, 74 app tests, no compiler
  warnings), version 1.0.4. Its screenshots on iOS 26 and 27 (the SE, 16 and Pro Max) found
  and fixed: the guide's video the size of an icon, names cut with room to spare, tiles and
  subscriptions breaking words at the largest text, iOS 27's badge growing over the bell.
  `DesignUITests` and the walks that touch these screens pass in both languages on both
  versions (run 51264358671; three passed on their retry, a launch or a query timed out on
  a slow runner); the bell's dot at the largest text came after it and is seen in run
  51269704052. The taps that "did nothing" on iOS 27 were the tests' own (a
  row under the title bar, a button named together with the bar behind it). Reviewed (`git
  diff origin/main..design-2`). Waiting for the owner's iPhone check of v1.0.4.
- **2026-12-23:** M21 merged on the owner's word (PR #16, main 81cf64a).
- **2026-12-23:** M22 (`design-3`, begun on `design-2`): the owner
  asked for a design review of 1.0.4 and took its recommendations: 26 small things out of
  balance, and the build on the iOS 27 SDK. Version 1.0.5. 670 engine tests. Reviewed
  (`git diff design-2..design-3`), nothing found. Built green first time on run 51287150052
  (670 engine, 74 app tests, no compiler warnings; Xcode 27.2's altool still has
  `--upload-app`). Screenshots from now on are on iOS 27 alone (the owner: one version is
  enough, two take too long), five jobs side by side, the Pro Max at the standard text only.
- **2026-12-23:** M22's first pictures (run 51289909691) looked over, every page. Fixed: in
  Arabic the rial sign right of the figure inside sentences (since M17) and Categories' line
  turned round by the first percent fix; the setup and the notices 4 points narrower than the
  cards; the Transfer chip still cut on the SE; two rows of chips out of line; "08 Dec"; and at
  the largest text, places without a name and Yes and No in pieces. 671 engine tests.
- **2026-12-23:** M22's second pictures (run 51301823822, all five jobs) show those fixes in
  place; one more, categories' names cut at the largest text (the badge now makes way), seen
  whole in run 51310268736. 671 engine and 74 app tests, no compiler warnings. The app tests
  failed once there and passed unchanged on the second try: two launch scans waited past
  20 s on a simulator that had only just started (`settle` now waits up to 90 s). Published as
  v1.0.5 (build 9) by run 51316738121, green first time: VALID and in TestFlight, the latest
  Release, first in the SideStore source, every address answering. PR #17, waiting for the
  owner's iPhone check.
- **2026-12-23:** the owner's check of 1.0.5: a message from a sender Riyal didn't know sat
  unread under Live capture; the setup's live-capture page crowded (a narrow video, then its
  steps again); kinds without colour; the category tiles disliked. Fixed on `design-3` at
  their word, version 1.0.6. 683 engine tests.
- **2026-12-23:** 1.0.6 built (run 51366500176: 683 engine, 77 app tests, no compiler
  warnings; the UI tests compile, not run). Reviewed (`git diff 0cd4282..design-3`). Its
  pictures found and fixed: the guide's picture lost on a dark page, buttons and notices wider
  than the cards on the Pro Max, a record's name and the categories broken at the largest text,
  and in Arabic the picker opening with the chosen category half off the edge. The screenshots
  can now take named pages alone (`-f pages="record budget"`), in about ten minutes; the fixes
  seen in place on every iPhone and in both languages (run 51383160446). Published as v1.0.6
  (build 10) by run 51387289362, green first time (Apple took 27 minutes to process it): the
  latest Release, first in the SideStore source, every address answering.
- **2026-12-23:** M22 merged on the owner's word (PR #17).
- **2026-12-24:** M23 (`fixes-3`, from `main`) started: the category picker jumps while it is
  swiped (the owner's video of 1.0.6).
- **2026-12-24:** M23's glitches seen on the simulator (run 51587344526, `PickerUITests`, the
  screen recorded and the row followed frame by frame): in most swipes one frame leapt some 90
  points ahead and the next came back, and some ended in one jump of 80 to 95, in Arabic too,
  where nothing rested on columns, so the two-way position was the cause. Fixed; with resting on
  columns tried again in Arabic (run 51596769768) every swipe stopped some 80 points off, so it
  is off there still. Followed again (run 51612152825, both languages, every place with the
  picker, the largest text): no flash, and every glide ends in steps of a point. The large steps
  left are frames the recording dropped under the moving finger. Version 1.0.7, built green (run
  51606066758: 683 engine, 77 app tests, no compiler warnings). Reviewed (`git diff
  origin/main..fixes-3`). Published as v1.0.7 (build 11) by run 51616957701, green first time:
  VALID and in TestFlight, the latest Release, first in the SideStore source, every address
  answering. PR #18.
- **2026-12-24:** M23 checked by the owner and merged on their word (PR #18).
- **Next:** after M23, M14 (Apple Pay), which starts with a spike on a real iPhone.
  Spending under Other (no shop found in those messages) is to look at with the owner.

## Milestones and tasks

### M0 — Spikes
- [x] CI → unsigned `.ipa` → Sideloadly → iPad pipeline — 2026-12-09, on iPad ✓
- [x] App Intent run by hand from Shortcuts with the app closed — 2026-12-09, on iPad ✓
- [ ] **iPhone:** Message automation with *Message Contains* + *Run Immediately* fires for
      a bank sender ID, including with the phone locked
- [ ] **iPhone:** record what the Shortcut hands over for Sender (bank name? ID?) and
      whether a date is available
- [ ] `sms.db` `attributedBody` decoding (deferred, see M4)

### M1 — Repo and pipeline
- [x] Repo, `.gitignore`, plan — 2026-12-09
- [x] `RiyalEngine` package with `RawSms` — 2026-12-09, 2 tests
- [x] `project.yml` (XcodeGen), CI: Linux engine tests + manual macOS build — 2026-12-09
- [x] Sideloaded hello-world / capture spike on the iPad — 2026-12-09, on iPad ✓
- [x] CLAUDE.md, `docs/features.md` — 2026-12-09

### M2 — Capture-only build (so real messages start collecting early)
- [x] Inbox lines and duplicates in the engine (`Intake/Inbox.swift`, `InboxEntry`) —
      2026-12-09, 20 tests
- [x] Duplicate rule: same sender + whitespace-normalised body; another route within
      ±10 min, or the same route within 5 s (two automations matching one message); two
      identical purchases through one route are both kept — 2026-12-09
- [x] Sender key (Android's trim + lowercase, plus an alias table, empty until the iPhone
      spike shows what the Shortcut gives) — 2026-12-09
- [x] `InboxStore` in the app: coordinated appends, survives a cut-short line, readable
      after first unlock, kept in backups; duplicates settled on read + `compact()` —
      2026-12-09, 6 simulator tests
- [x] Intent records route `shortcut` and only appends — 2026-12-09
- [x] Live-capture guide screen with the steps, Open Shortcuts, and the video slot
      (`Riyal/Resources/Guide/LiveCaptureGuide.mp4`, `-ar.mp4`) — 2026-12-09
- [x] CI: app tests on the iPhone simulator in the manual build — 2026-12-09
- [ ] iPhone check (owner): install, run the action a few times, reopen — each listed once;
      guide screen in English and Arabic
- Safety copy (shortcut also appends to an iCloud text file) — **moved to M7, optional**:
  it adds steps to the user's setup, which the owner wants minimal, and only guards
  against sideload expiry, which TestFlight removes.

### M3 — Engine port (bottom-up; each task = Kotlin file(s) + their tests)
- [x] Parity corpus: `tools/parity` compiles `../Riyal`'s pure engine files on a plain JVM
      (stand-ins for R and the Android names) and writes what Android makes of
      `messages.txt` (made-up) to `Parity/expected.json`; ParityTests compares every field —
      2026-12-09, 41 messages, 490 tests total, all matching
- [x] `core/Money`, `Numerals`, `Dates` (+ `KotlinText`, `JavaDecimal` helpers) —
      MoneyFormatTest, NumeralsTest — 2026-12-09, 38 tests total. `Language` is Android
      UI plumbing; its iOS equivalent (in-app language, Latin digits) is in M5.
- [x] `core/Currencies` — CurrenciesTest — 2026-12-09, 49 tests total
- [x] `core/Verbose` — VerboseBufferTest — 2026-12-09, 56 tests total
- [x] `JRegex` (Kotlin `Regex` on `NSRegularExpression`, UTF-16 offsets) and Kotlin string
      helpers — 2026-12-09, 9 tests
- [x] `data/Model`, `Categories` (plain structs; JSON stays in Store as on Android) —
      2026-12-09, 72 tests total
- [x] `core/Prefs` → `Prefs` on a `UserDefaults` suite "riyal_prefs", Android's keys and
      defaults (the update-check settings are Android-only) — 2026-12-09, 149 tests total
- [x] `data/Store` (a locked class with `onChange`, atomic writes, schema 2, `countedTxns`,
      `balances`, carry-over of labels) + `Core/JSON` (org.json's behaviour) — Android has
      no Store tests (it needs a `Context`); StoreTests and JSONTests are our own —
      2026-12-09, 435 tests total
- [x] `data/SmsParser` — SmsParserTest, SubRiyalAmountTest, ForeignPurchaseTest (parser
      half), ThawaniPayFormatTest — 2026-12-09, 145 tests total. The rest came with their
      parts (Categorizer, AccountDiscovery); MaskedNameTest and `withCurrencySigns` are UI (M5)
- [x] `data/Learning` (`Skeleton`, `BalanceChain`, `TemplateInference`, `Tutor`) —
      LearningTest, SimilarMessageTest, ShopTemplateTest — 2026-12-09, 210 tests total
- [x] `data/TemplateFields` — TemplateFieldsTest — 2026-12-09
- [x] `data/WordLearner` — WordLearnerTest — 2026-12-09
- [x] `data/MoneySenders` — MoneySendersTest — 2026-12-09, 317 tests total (with TransferMatcher)
- [x] `data/SenderLists` — SenderListsTest — 2026-12-09, 395 tests total
- [x] `data/AccountDiscovery` (+ `Banks`) — AccountDiscoveryTest, BankNizwaFormatTest, the
      `Banks` case of ThawaniPayFormatTest, ArchivedTest's balance cases — 2026-12-09,
      389 tests total. Account ids hash as Android's (`acc_` + Java `hashCode` in hex)
- [x] `data/TransferMatcher` — TransferMatcherTest — 2026-12-09
- [x] `data/Reversals` — ReversalsTest — 2026-12-09
- [x] `data/Categorizer` — CategorizerBuiltinTest, CategorizerRuleTest, SmsParserTest's
      categorizer cases — 2026-12-09, 164 tests total (CategoryRankTest is `Stats`)
- [x] `data/ScanMerge`, `ScanWindow` — 2026-12-09, rule tests of our own
- [x] `data/ScanEngine` (reads the inbox instead of `SmsReader`) — IncrementalScanTest,
      ScanEngineTests and SHA256Tests of our own — 2026-12-09, 464 tests total
- [x] `data/Stats` (+ `LocalDate`/`YearMonth` for `java.time`) — StatsRangeTest,
      RecordSearchTest, PlacesTest, BudgetTest, UnfiledTest, CategoryRankTest, ArchivedTest
      (Stats half) — 2026-12-09, 295 tests total
- [x] `data/Goals` — GoalsTest; budgets — BudgetTest — 2026-12-09
- [x] `data/Bin` (`ReviewReason` ported with the parser) — 2026-12-09
- [x] `data/Backup` (same JSON as Android) — BackupTest — 2026-12-09
- [x] Pure UI maths into the engine (`Sources/RiyalEngine/UI/`): `Contrast` (ContrastTest),
      `wheelAngles` (WheelAnglesTest; from `Indicators.kt`), `TxnSort` (TxnSortTest; the
      chip is the app's), `ReleaseNotes.notesIn` (ReleaseNotesLanguageTest; from
      `Updates.kt`, whose network half iOS has no use for) — 2026-12-09, 485 tests total
- [x] All translated tests pass on Linux and CI; parity corpus matches — 2026-12-09, 522
      tests on Linux CI; the engine also builds for iOS on the Mac runner (run 48412906994)

### M4 — Intake (history)
- [x] Import an Android Riyal backup (records, accounts, labels, rules, categories, budgets,
      goals; messages into the inbox) — `Intake/BackupImport.swift`, BackupImportTests with
      a backup the engine makes from a made-up inbox — 2026-12-09, 497 tests total. The
      Settings screen and file picker are M6
- [x] Owner: an Android backup **with message text** — 2026-12-10: given; the engine imports
      it and a full rescan keeps every record (checked on the server, counts only, never
      committed). Owner tries the import screen on the iPad with the M6 build
- [x] Paste messages (blank-line blocks; sender and date asked once) — `Intake/Paste.swift`:
      each message placed by the date it quotes (day-first or the bank's year-first stamp,
      Arabic digits too), else at the date asked a minute apart in pasted order — PasteTests,
      2026-12-09, 506 tests total. The paste screen is M6
- [x] Exporter CSV/TXT (iMazing, `imessage-exporter`) — `Intake/Exporters.swift`,
      ExportersTests — 2026-12-09, 512 tests total. TXT follows imessage-exporter's own
      templates (read from its source). iMazing's CSV columns are **not documented
      anywhere reachable**: the CSV reader finds columns by header name and takes the date
      format that reads every row. Owner, once there is an iPhone: export one bank chat
      from iMazing (Windows) and check it reads — never commit the file
- [ ] `sms.db` import with `attributedBody` decoder (may slip past 1.0)

### M5 — UI shell
- [x] `tools/strings/convert.py`: `strings.xml` (+ `values-ar`) → `Localizable.xcstrings`
      (aapt's escapes and whitespace, `%1$s`→`%1$@`, `%d`→`%lld`, six Arabic plural forms;
      stops on a name, placeholder or plural form missing in one language, or a key also in
      `IOS.xcstrings`) — 2026-12-09, 9 Python tests (in CI's Linux job), 1024 strings
- [x] Theme data in the engine: `UI/Palette.swift` (Android's light and dark schemes and
      money colours, from `Theme.kt`; every on-colour ≥ 4.5:1 on its colour) — 2026-12-09
- [x] Theme in the app: `Palette` → SwiftUI colours by colour scheme, `legible`/`inkFor`
      through `Contrast`, Noto Sans + Noto Sans Arabic UI bundled — `UI/Theme/`
      (`RiyalColors`, `RiyalFont`, `.riyalTheme()`); Palette gained M3's error tones —
      2026-12-09, 6 app tests (ThemeTests) green on CI (run 48418467029)
- [x] Currency sign paths in the engine: `UI/VectorPath.swift` (Android path data → absolute
      commands) and `UI/SignPaths.swift` (generated by `tools/signs/extract.py` from the
      `ic_cur_*` drawables) — 2026-12-09, 522 tests total
- [x] `SignShape` (a `Shape` replaying a `VectorPath`) and `MoneyText` with numeric roll rules
      — layout in the engine (`UI/MoneyWriting.swift`, MoneyWritingTests, 538 tests); app
      `UI/Money/` (`SignShape`, `SignArt` weight-matched sign images, `MoneyText`,
      `MoneyAwareText`, `CurrencySign`, `Rolls`; iOS's numeric-text roll at Android's
      timing), MoneyTextTests — 2026-12-09. **Not compiled yet**: checked by the M5 build
- [x] App model (`@Observable`, the `MainViewModel` equivalent): store load, scan on open,
      filter, period — `App/AppModel.swift` (store off the main thread, re-read on
      `onChange`; scans read `Inbox.jsonl`), `App/AppStrings.swift` (the engine's log in
      the app's language); `TimeSlice` and `RecordFilter` in the engine (`UI/Periods.swift`,
      PeriodsTests) — 2026-12-09, 549 engine tests; AppModelTests for the M5 build. The
      screens' edits come with their screens (M6)
- [x] `TabView` with the five tabs + Add; themed toast; launch splash (traced rial sign) —
      `UI/Shell/` (`MainTabs`: Add in each tab's toolbar, its form is M6; `Toast`/`Notices`;
      `LaunchSplash` + `RialSign` on the launch screen's `SplashBackground` colour, Reduce
      Motion only fades), ShellTests — 2026-12-09. Home shows the captured list until M6
- [x] Category icons: `ic_cat_*` → Android's own art through `VectorPath` (all are
      M/L/Q/Z) — `tools/icons/extract.py` → `UI/CategoryPaths.swift`, `UI/CategoryIcons.swift`
      (keys, aliases, custom icons; CategoryIconsTests); app `UI/Category/CategoryVisuals.swift`
      (`CategoryGlyph`, `CategoryBadge`, `CategoryIcon`, mirrored in Arabic where Android
      mirrors), CategoryVisualsTests — 2026-12-09, 554 engine tests
- [ ] iPhone check (owner): English/Arabic, light/dark, RTL mirroring; the splash on opening,
      the five tabs, Add opening its (empty) sheet, captured messages still listed on Home

### M6 — Screens (in the order people meet them)
- [x] Onboarding (iOS version: privacy + how capture works) — `Screens/OnboardingView.swift`:
      pitch, four promises (two reworded for iOS in `IOS.xcstrings`), Get started; no
      permission and no "how far back" question (`finishOnboarding` reads everything);
      shown instead of the tabs until done — 2026-12-09, AppModelTests/ShellTests for the
      M6 build
- Setup: Bring your history → Turn on live capture (with test message) → Reading →
  Money senders → Accounts → Questions (tutor) → Done tick. Split:
  - [x] The questions' state in the engine: `UI/SetupFlow.swift` (Android's setup half of
        `MainViewModel`: candidates, step back and replay, what an answer files),
        SetupFlowTests — 2026-12-09, 563 engine tests
  - [x] App model's setup (start = full scan, steps, answers applied to the store, include
        or exclude a sender, finish = full scan if anything was taught) and the Reading,
        Accounts (with money senders), Questions and Done screens — `App/SetupModel.swift`,
        `Screens/Setup/SetupView.swift` (+ `Chip`), `Text/Words.swift`;
        the window shows it after onboarding until Done has been seen — 2026-12-09,
        AppModelTests for the M6 build. Tapping an account opens the Accounts editor
  - [x] Bring your history step (backup, export file, paste; `ScanWindow.noteAdded`,
        `Paste.fresh` with the skipped count) — `App/AppModel+Intake.swift` (off the main
        thread; one coordinated write per import), `Screens/Setup/HistoryStep.swift`
        (backup parts sheet with the no-text warning, sender sheet, paste sheet with a live
        count), Setup is now 4 steps — 2026-12-09, 563 engine tests; AppModelTests for the
        M6 build
  - [x] Turn on live capture step (the guide, and a test message seen arriving) —
        `Screens/Setup/CaptureStep.swift` (the guide's sections, shared with
        `LiveCaptureGuideView`; waits for the Shortcut's next message, checking the inbox
        file's date every 2 s while on screen; "Set up later" if none), `App/AppModel+Capture.swift`;
        Setup is now 5 steps — 2026-12-09, AppModelTests for the M6 build
- [ ] Live-capture guide with a short video the owner records (Shortcuts › Automation ›
      New › Message › *Message Contains* `OMR` (and `ر.ع` if needed) › Run Immediately ›
      Riyal's action with Shortcut Input's message text and sender). Surra (surrah.om)
      does the same; its help page is the reference for the flow
- Home: period, net/in/out, needs-your-attention (+ Shortcut health check), accounts,
  top spending, recent. Split:
  - [x] Shared pieces Transactions and Analysis use too: the period bar with its date
        tiles and a custom range, the filter button, sheet and chips, the record row and
        day labels; pages pushed from a tab (`Page`) — `UI/Pieces/` (`PeriodBar` +
        `PresetGrid`/`PresetSheet`, `FilterSheet` + `FilterButton` + `ActiveFilters`,
        `TxnRow` + `Days`), `UI/Shell/Pages.swift`; `Bits.unmasked` in the engine with
        MaskedNameTest (made-up names) — 2026-12-09
  - [x] Shortcut health in the engine (nothing ever arrived, or quiet for unusually long)
        — `Intake/CaptureHealth.swift`: quiet past four times the usual gap between
        messages (gaps under an hour are one sitting), never under 3 days, a week until
        five gaps are known; CaptureHealthTests — 2026-12-09, 572 engine tests
  - [x] Home itself: summary (net, out and in), needs your attention (money senders asked
        about there), top spending, recent by day, empty states. Its budget and goals
        cards come with Budgets and Goals; a record opens once the record sheet exists —
        `Screens/HomeView.swift` (pull to scan; See all switches tab through `model.tab`;
        `readSender` reads again 1.5 s later as Android), AppModelTests for the M6 build.
        The M2 captured list (`CapturedListView`) is off Home; Settings' Live capture
        shows it
- [x] Transactions: records/archived, search, filter, sort, swipe actions + tip —
      `Screens/TransactionsView.swift` (Records/Archived as a segmented control, kind
      chips, filter and sort in the bar, `.searchable` on `Stats.RecordIndex` built once per
      change, day headers with the day's spending; swipe right archives with Undo, left
      removes, screen directions in Arabic too as on Android; a TipKit tip stands in for
      Android's swipe tour, since iOS can't open a row's swipe from code),
      `App/AppModel+Records.swift`, `Pieces/KindVisuals.swift` — 2026-12-10, AppModelTests
      for the M6 build. A record opens once the record sheet exists
- Record sheet and manual add. Split:
  - [x] The record sheet as Android's `TxnEditSheet` (category chips and what happens to
        the shop's other records, account, "this was a transfer", split it back; converted
        and reversed notes) — `Pieces/RecordSheet.swift` (`.recordSheet($txn)`, opened from
        Home's and Transactions' rows), the edits in `App/AppModel+Records.swift`,
        `Words.relativeTime` — 2026-12-10, AppModelTests for the M6 build. Removing stays
        on the swipe, as on Android, whose sheet has no Remove
  - [x] "Read wrong? Show Riyal" — `UI/ReadingChoices.swift` in the engine (`ReadingPick`,
        `ReadingChoices` from Android's `Reading.kt`; ReadingChoicesTests of our own, as
        Android has none), app `Pieces/ReadingSheet.swift` (`ReadingSheet`, and
        `ReadingPicker` for Review), `teachReading` (fields stored, then a full scan once any
        running scan ends) — 2026-12-10, 578 engine tests
  - [x] Manual add (kind, amount, currency picker, accounts, shop, category; converted
        into the account's currency as Android's `countedIn`) — `Screens/ManualAddView.swift`
        (a form sheet from Add), `Pieces/CurrencyPicker.swift` (`CurrencyPickerSheet`,
        `CurrencyField`; Settings' money section will use them), `addManual` —
        2026-12-10, AppModelTests for the M6 build
- [x] Needs review (teach, read it differently, dismiss/mute, transfers to confirm) —
      `Screens/ReviewView.swift` (transfer cards, message cards with the reading chips and
      kind chips, an account asked of a sender holding none, Add manually through the
      manual form pre-filled, dismissed ones in a `DisclosureGroup`), `App/AppModel+Review.swift`
      (answers with Undo, `countedIn` shared with manual add), `Pieces/HelpButton.swift`
      (`HelpButton`, `SiftBar`) — 2026-12-10, AppModelTests for the M6 build
- [x] Needs a category — `Screens/NeedsCategoryView.swift` (one card per name, biggest
      first, one open at a time; categories picked then saved; records ticked out of the
      answer, each with its message a tap away; "ask each time" switch; Leave the rest under
      Other with its warning), `fileMerchant` (a rule only for a whole name) and `deferAll`
      in `App/AppModel+Records.swift` — 2026-12-10, AppModelTests for the M6 build
- [x] Analysis overview (wheel, comparison, trends, cash flow) and category detail. Split:
  - [x] The tab, period bar, the headline figures against the period before, the
        category wheel and its legend, and the category detail page —
        `Screens/AnalysisView.swift`,
        `Pieces/CategoryWheel.swift` (arcs as an animatable `Shape`, filling clockwise slice
        after slice at `Rolls.spin`), `Pieces/Deltas.swift`, `Screens/CategoryDetailView.swift`
        (`Page.category`, `SortMenu`), `Pieces/SwipeableTxnRow.swift` (Transactions' row,
        shared) — 2026-12-10, AppModelTests for the M6 build
  - [x] Cash flow and running-total charts (Swift Charts, no animation) —
        `Pieces/AnalysisCharts.swift` (one at a time behind a segmented switch; axis
        amounts in whole units) — 2026-12-10, checked by the M6 build
  - [x] Budget pacing, biggest movers, what happens again (recurring), the numbers behind
        the total — sections under the charts in `Screens/AnalysisView.swift` (movers open
        their category), `Pieces/BudgetLineRow.swift` (Budgets will reuse it),
        `Words.cadence` — 2026-12-10, AppModelTests for the M6 build. Pacing follows
        `model.budgetsOn` (Settings' switch)
- [x] Places (search, merge, place records) — `Screens/PlacesView.swift` (`PlacesList` behind
      Analysis's Overview/Places segmented control, with its own `.searchable`; Select in
      the bar or a row's long press starts choosing, Merge names the chosen rows through
      `PlaceNameSheet`; `PlaceDetailView` as `Page.place`, with rename and Separate under a
      `DisclosureGroup`), `App/AppModel+Places.swift`, `AccountChips` shared with the
      category page — 2026-12-10, AppModelTests for the M6 build
- [x] Accounts (balances, add/edit/merge/archive) — `Screens/AccountsView.swift` (the
      confirm banner, totals per currency, one row per account; `AccountEditor` as a form
      sheet: nickname, bank typed or picked, kind, balance and currency, digits, Same
      account as…, senders, closed, Delete), `App/AppModel+Accounts.swift`; Setup's
      account rows open the same editor — 2026-12-10, AppModelTests for the M6 build
- [x] Settings (scanning, live capture, import, money, data, about) —
      `Screens/SettingsView.swift` (status card; General: language opens the iPhone's
      Settings, default currency, exchange rates; Scanning: Live capture → `Page.captured`,
      Teach Riyal as a full-screen setup with Close, scan on open, Scan now, Rescan
      everything; Bring your history through Setup's rows, now shared as
      `HistoryOptionRows` + `.historyImport`, then a scan; Your money: Accounts tab and the
      four switches; where it lives; version; Delete everything), `App/AppModel+Settings.swift`
      (settings mirrored on the model so screens follow them: default currency, rates,
      budgets, goals, auto-confirm, smart rules, scan on open; saved rates now load at
      launch, which they never did), `wipeAll` (the inbox stays: it is iOS's SMS inbox),
      the scan sheet (`Pieces/ScanSheet.swift`, `Pieces/LogLines.swift` with `LogFeed`),
      `ExchangeRatesSheet`; engine `UI/ExchangeRates.swift` — 2026-12-10, 583 engine
      tests; AppModelTests for the M6 build. Categories, Lists and Deleted rows come with
      their task; export, backup, restore and the log with theirs
- [x] Lists (keywords / senders / ignored), Categories editor, Deleted (bin). Split:
  - [x] Lists — `Screens/ListsView.swift` (`Page.lists` from Settings; Keywords, Senders and
        Ignored behind a segmented control, each with its own search; Forget/Restore behind
        a swipe to the screen's left in both languages, with a TipKit tip for Android's
        tour; a sender's choices in a menu, ignoring one that holds accounts asks first;
        `KeywordRuleSheet` for Add a keyword), `App/AppModel+Lists.swift`; `readSender` now
        adds only a sender the gate would not read anyway, as on Android (it added every
        one) — 2026-12-10, AppModelTests for the M6 build
  - [x] Categories editor — `Screens/CategoriesView.swift` (`Page.categories` from Settings:
        the period bar, spending and income per category with its share and bar, each
        opening the category page; empty ones in a `DisclosureGroup`; a custom one's Edit
        on a swipe or a long press; `CategoryEditor` as a form sheet with the badge as it
        will look, the side when new, three sideways rows of icons, the palette, Delete
        with its warning), `App/AppModel+Categories.swift` — 2026-12-10, AppModelTests for
        the M6 build
  - [x] Deleted — `Screens/DeletedView.swift` (`Page.deleted` from Settings: deleted
        accounts, removed records and ignored senders, each with Restore; an account deleted
        with an ignored sender brings the sender back), `restoreRecord`/`restoreAccount` in
        `App/AppModel+Lists.swift` — 2026-12-10, AppModelTests for the M6 build
- [x] Budgets and Goals (cards + editors) — `Pieces/PlanCards.swift` (`BudgetSection` on
      Home under the net while budgets are on: the plan for Home's period, else one that
      overlaps it; none yet offers last period's caps or a fresh start; left to spend
      rolling, the pace bar with today's mark, the three lines nearest their caps and the
      rest in a `DisclosureGroup`; `BudgetEditor` as a form sheet, chips choosing what is
      capped, last period's spending under each cap. `GoalsSection` under it while goals
      are on: each goal's bar and when the rest will be, the pace it goes by;
      `GoalEditor`, where a changed "saved so far" starts the count from now),
      `App/AppModel+Plans.swift` — 2026-12-10, AppModelTests for the M6 build
- [x] Backup / restore / CSV export; activity log; changelog; privacy page — Settings' Data
      rows: Export (`RecordsCsv` in the engine, Android's columns and quoting; the
      system's save sheet through `fileExporter` and `TextFile`), Backup (`BackupSheet`:
      parts, message text, a warning when records go without it), Import from a backup
      (Setup's backup import), Verbose log as a page (`LogView`: the lines, Copy, Clear),
      and a footer reminding to back up; About: Changelog (`ChangelogView`, read from
      `Riyal/Resources/Changelog.md` by the engine's `Changelog`) and Privacy
      (`PrivacyView`), `App/AppModel+Data.swift`. A backup's import now re-reads the
      settings it brings (budgets and goals on, ignored and added senders), which the
      screens kept showing from before — 2026-12-10, 591 engine tests; AppModelTests for
      the M6 build

### M7 — Distribution
- [x] SideStore (on-device re-signing) instead of weekly Sideloadly — 2026-12-19 (M19:
      installs and updates from the release source; setup in the README)
- [ ] iPhone test: automation on the owner's iPhone with the bank SIM
- [x] Apple Developer Program → TestFlight from CI — 2026-12-21 (M20: every release tag);
      SideStore replaced Sideloadly (M19) and stays alongside it
- [ ] App Store submission (review notes: no network collection; Shortcut is user-made) —
      open: only after the Android authors agree (see the README's credit)

M8–M14 came from the owner's check of the M6 build (2026-12-10 on). One branch each,
stacked in this order; none merges before the owner checks its build.

### M8 — Fixes from testing (branch `fixes-1`)
- [x] App icon from Android's adaptive icon (`../Riyal/app/src/main/res/drawable/
      ic_launcher_background.xml` + `ic_launcher_foreground.xml`): one 1024×1024 PNG, no
      transparency, rendered on the server (path data → SVG → PNG) into
      `AppIcon.appiconset`, plus the dark (foreground on dark) and tinted (monochrome
      layer) variants; the foreground scaled out of Android's safe zone so it fills the
      iOS square as it looks on Android; `ASSETCATALOG_COMPILER_APPICON_NAME` back to
      `AppIcon`. Show the owner the PNGs before the build — 2026-12-16,
      `tools/icons/app_icon.py` (headless Chrome draws the SVG; the middle 72dp of
      Android's 108dp layer fills the square; dark is the sign in teal 400 `#26A69A` on
      transparency, iOS laying its dark ground behind; tinted is the white sign). PNGs
      sent to the owner; **not compiled yet**: the `Contents.json` appearances need
      Xcode 16+ (CI has 26.6), iOS 17 shows the light one
- [x] Settings: remove the iOS-only "Bring your history" section (`HistoryOptionRows`,
      `history_title`, `set_history_footer`). Messages export and Paste messages move into
      Data next to Import from a backup (`set_restore`); the duplicate backup row and the
      section's footer go; check Data's footer still reads right. Setup's history step
      stays — 2026-12-16 (`set_history_footer` deleted from `IOS.xcstrings`; Data's
      footer, the backup reminder, still fits)
- [ ] iPhone check (owner): the icon (light, dark, tinted), Settings' Data section

### M9 — Catch up with Android 1.8.7 (branch `android-1.8.7`)
Copy exactly what Android 1.8.7 has, nothing more (`git diff V1.8.6 V1.8.7` in `../Riyal`,
its CHANGELOG.md). Repair is M10.
- [x] Analysis: income's change colours under the wheel the right way (rise green, fall red)
      — 2026-12-16
- [x] Sort: changing the order scrolls the list back to the top — 2026-12-16 (Transactions
      only, as on Android: the list takes the order as its identity)
- [x] Money sent back counts once: a return (`Reversals.RETURN_WORDS`) pairs with the
      payment it undoes (same sender, amount, account; same name first, then nearest);
      payment Reversed, return Money back; an unmatched return stays income. Engine
      `Reversals` + the new `ReversalsTest` cases — 2026-12-16, 594 tests (`Store` leaves out
      both; the row and the record sheet say Money back; `AppModel.moneyBack`)
- [x] The scan fingerprint holds the app's build number, so an update reads everything again
      — 2026-12-16, 595 tests (`ScanEngine(appBuild:)`, `AppModel.build` = `CFBundleVersion`;
      it only helps if `CURRENT_PROJECT_VERSION` in `project.yml` goes up with each build
      given to the owner)
- [x] Home: the app's name as a large bold title in the app colour; a bell with a red count
      opening a tray (Review, needs a category, a sender to answer) in place of the
      attention card; the latest records section removed — 2026-12-16 (iOS can't colour one
      screen's bar title, so the name heads the list and the bar is inline with no title;
      the count is drawn over SF Symbol `bell`; a tray row opens its page through
      `navigationDestination(item:)` once the sheet is gone; `PageScreen` holds the pages)
- [x] One period for the whole app: Home, Analysis and Places share one date choice —
      2026-12-16 (`AppModel.slice`)
- [x] Sort button: an icon showing the chosen order, coloured when not newest-first; its
      menu names each order — 2026-12-16 (`SortMenu`: the order's SF Symbol, primary when
      not Newest, on-surface when it is; check on the iPhone that iOS 26's bar keeps the colours)
- [x] Settings: pull to refresh in place of Scan now; the "Where it lives" row removed —
      2026-12-16 (Settings already pulled to refresh; the status card's first-run line says to pull)
- [x] Notices follow you: one notice (with Undo) for the whole app, over any tab or page
      — 2026-12-16, already so on iOS: `AppModel.notices` is shown over the tabs and every
      page pushed in them (`MainTabs`), and no screen holds one of its own
- [x] Smooth start: the launch scan waits for the tabs, runs like a pull (indicator at the
      top), at background priority, without redrawing the tabs at every step — 2026-12-16
      (`MainTabs.settle`: 400 ms after the splash or a return; SwiftUI builds a tab only
      when first shown, so there are no tabs to wait for. iOS can't start a pull from code,
      so a launch scan shows a `ProgressView` at the top (`launchScanRunning`). Scans at
      `.utility`; `isScanning` is stored, set at a scan's start and end; a step is shown at
      most every 150 ms or on a new phase)
- [x] Goal bar: wavy, standing still (Android `StillWaveBar`, `waveSpeed = 0`) —
      2026-12-16 (`UI/Pieces/StillWaveBar.swift`: iOS has no wavy bar, so a `Canvas` draws
      Material's: owner-asked exception to native components)
- [ ] iPhone check (owner): Home (the title row, the bell's count in both languages, the
      tray opening each page, no title in the bar), the sort icon's colours in iOS 26's
      bar, the launch spinner at the top, the goal bar (wave, RTL), a pull in Settings,
      income's colours under the wheel, Money back on a return. Bump
      `CURRENT_PROJECT_VERSION` before this build, so it re-reads (fingerprint) once

### M10 — Repair (branch `repair`, from Android 1.8.7)
- [x] Settings › Repair: read every stored message again from a clean start into a copy of
      the store, keeping what the user taught, edited, archived or added by hand, and their
      lists, budgets and goals; show what would change before anything does; apply only
      on yes. Android `data/Repair.kt`, `RepairDialog.kt`, `Store` (`repairSeed`,
      `adoptAccounts`, `replaceWith`), `RepairTest.kt`. iOS re-reads Riyal's own inbox —
      2026-12-16, 604 tests (engine: `Repair`, `Store.repairSeed/exportJson/replaceWith/
      deleteFile/adoptAccounts/writes`, `ScanEngine.run(commit:)` + `readUpTo`; our own
      `RepairRunTests` run whole repairs. App: `AppModel+Repair`, `RepairSheet`, the row in
      Data above the activity log. No SMS permission on iOS, so the row is held back only
      while a scan or a repair reads; a cancelled reading runs out in the background and
      its result is dropped, as Swift can't stop the pass midway)
- [ ] iPhone check (owner): Settings › Data › Repair on the installed store: the sheet's
      progress, then "Nothing to repair" or the list of changes (English and Arabic plurals,
      RTL); Cancel and a swipe down change nothing; Repair applies and the figures roll;
      a scan (pull) is held while the sheet is open. Not compiled yet: read over by hand

### M11 — Capture notifications (branch `capture-notifications`, iOS-only)
- [x] When the Shortcut saves a message, read it right away (save first, then read only the
      new message; a failed or cut-short read waits for the next open; no clash with the
      open app's store) and notify what was read, e.g. "OMR 3.500 at Example Cafe — Food";
      unknown shop → "needs a category" (tap opens Needs a category); uncertain → Review
      — 2026-12-16, 619 tests (engine: `CaptureNotice`, `ScanEngine.plan`,
      `Prefs.captureNotices`. App: `AppModel.shared`, `AppModel.readCaptured/open`,
      `CaptureNotifier`, the intent, Home's `homeOpens`; 5 app tests)
- [x] Notification permission asked once with a reason (Setup's live capture step); a
      Settings switch; one notification per message; English and Arabic (plain text: the
      sign as "ر.ع"/"OMR", check). Later idea: category buttons on the notification
      — 2026-12-16 (`NoticePermissionRow`; Settings › Scanning › "Say what each message
      was"; "OMR 3.500" in English, "3.500 ر.ع." in Arabic. Category buttons not done)
- [ ] iPhone check (owner): real messages through the Shortcut: a known shop (filed, its
      category named), a new shop (tap opens Needs a category), a message Riyal can't read
      (tap opens Review); with Riyal open and closed, phone locked; English and Arabic;
      Setup's question and Settings' switch (off: no notification, the message still read).
      Not compiled yet: read over by hand. Unsure until built: whether iOS gives the
      action enough time for the read (a cut-short read is done at the next open)

### M12 — Home Screen widget (branch `widget`, iOS-only)
- [x] Spent this month and budget left, small and medium (Lock Screen later). Widget
      extension + App Group; reloaded when the app or the capture action saves a record —
      2026-12-17, 631 tests (engine `Widget/WidgetSnapshot.swift` + tests; app
      `AppModel+Widget.swift`, `Shared/WidgetShare.swift`; extension `RiyalWidget/`;
      `project.yml` target and App Group entitlements; CI signs ad hoc). **Changed from
      the plan:** the store does not move; the app writes a small snapshot into the group
      instead (see Decisions). No separate tiny widget: the real one shows "Open Riyal…"
      when the group doesn't work, which is the same test
- [ ] iPhone check (owner): add the widget (small and medium) after the setup; it shows
      spent this month as Home does, and the budget left with its bar and days left (or
      "No budget this month"); a captured message changes it without opening Riyal;
      English and Arabic (does the widget follow Riyal's own language in the iPhone's
      Settings, or only the phone's?), light, dark and tinted. If it only ever says "Open
      Riyal…", Sideloadly dropped the App Group (try SideStore, or wait for the paid
      account). Sideloadly asks for one more App ID for the widget (free account: 10 a
      week). Not compiled yet: read over by hand; the widget's text is in the system font

### M13 — Subscription reminders (branch `subscriptions`, iOS-only)
- [x] A Subscriptions page: found ones (`Stats.recurring`) to confirm or reject, plus add
      by hand (name, amount, how often, next renewal); a reminder N days before (1/3/7),
      a "cancel by" date for free trials; local notifications only; the next date moves on
      when the renewal charge arrives. New store data as optional JSON fields only, so
      backups still cross both ways — 2026-12-17, 656 tests (engine
      `Data/Subscriptions.swift`, `Store` subscriptions + notSubscriptions, `Backup`'s
      Budgets part; app `AppModel+Subscriptions`, `SubscriptionReminders`,
      `SubscriptionsView` (Settings › Money, and a link under Analysis's Looks recurring);
      2 app tests)
- [ ] iPhone check (owner): Settings › Money › Subscriptions: found ones (Follow it, Not a
      subscription, Undo on each), add and edit by hand (every field, Arabic too), swipe
      to delete; the notification question when the first one with a reminder is saved;
      a reminder arriving at 9:00 the chosen days before with Riyal closed (set a renewal
      a couple of days ahead with 1 day's notice), and before a trial's last day; a tap
      opens the page; a renewal charge captured moves the next date on. A backup with
      the Budgets part brings them to another iPhone. Not compiled yet: read over by
      hand. Known edge: a renewal date set by hand within a few days after the last
      charge at its shop is taken as already paid (the charge moves it on a step)

### M14 — Apple Pay capture (branch `apple-pay`, iOS-only; not started)
- [ ] Spike on a real iPhone first: log what a Wallet "Transaction" automation sends for a
      few real payments (fields, in-store only?, timing) before designing anything
- [ ] Then: an App Intent takes each payment; matched to the bank SMS by amount, time and
      card (a one-time Wallet card → account link), the SMS stays the record and Apple
      Pay's merchant name helps the category; unclear matches to Review; a payment with no
      SMS held (30–60 min) then asked about, allowing "didn't happen". Foreign currency,
      late SMS and same-amount pairs to handle; the new field must not break backups

M11, M13 and M14 need notification permission: whichever comes first sets it up.

### M15 — Design pass (branch `design-1`, from the owner's iPhone screenshots)
Owner's choices, 2026-12-17: the + only on Home and Transactions; a neutral sort icon;
shorter transfer wording. Spending under Other (why no shop is found) is left for now.
- [x] Transactions and Analysis get large titles that shrink on scroll, on the same black
      as the other tabs (no lighter band) — 2026-12-17 (their controls were a `.bar`
      pinned over the list with `safeAreaInset`; now the list's first rows)
- [x] Transactions' header: search in the navigation bar (`.searchable`), the rest
      tighter so the first record sits higher — 2026-12-17 (`navigationBarDrawer`,
      Places too; the controls scroll away with the records)
- [x] Segmented controls (Records/Archived, Overview/Places) line up with the cards —
      2026-12-17 (rows with no insets; `PlacesList` takes the control as its header)
- [x] Home's Expense/Income pills and Analysis's summary: the amount larger than its label
      — 2026-12-17 (title2/title3 against footnote/caption1)
- [x] The + only on Home and Transactions — 2026-12-17 (`MainTab.addsRecords`)
- [x] The sort button shows a neutral sort icon, not the chosen order's — 2026-12-17
      (`arrow.up.arrow.down`, still coloured when not Newest)
- [x] Transfer rows: a shorter "not linked" wording so the time fits — 2026-12-17
      (shorter still: an end outside the user's accounts goes unsaid, "From Wallet ·
      9:41 PM"; `row_transfer_from`/`_to` in `IOS.xcstrings`)
- [x] Settings' status tiles: "Messages read" says it is the last scan's — 2026-12-17
      ("Read in last scan", `set_stat_last_scan_read`)
- [x] Analysis's wheel: tiny slices drawn without round dots overlapping their neighbours
      — 2026-12-17 (flat ends, a 3-point gap, at least 4 points of arc)
- [x] Accounts: a wallet isn't shown as "Current" — 2026-12-17, 657 tests
      (`Banks.isWallet`, `Account.shownKind`; nothing stored changes)
- [ ] iPhone check (owner): Transactions and Analysis show their titles, large then
      small on scroll, with no lighter band; search under the title, tucking away on
      scroll (Places too); Records/Archived and Overview/Places as wide as the cards;
      Home's Expense and Income amounts and Analysis's three figures larger than their
      words (and not shrunk: if they still look small, `MoneyText`'s shrink is the
      suspect); no + on Analysis, Accounts or Settings; the sort button's arrows
      (coloured once the order isn't Newest); a transfer to or from an outside account
      reads "From …"/"To …" with its time; Settings' "Read in last scan"; the wheel's
      small slices as short flat bars; a Thawani Pay account as Wallet. English and
      Arabic. Not compiled yet: read over by hand

### M16 — iPhone-native redesign (branch `redesign-1`, from `design-1`)
Owner, 2026-12-17: the iPhone way, with Liquid Glass; system colours with the system blue
accent (gold dropped after Home's screenshots), the system font, iOS 17 kept. Builds on M15 (PR #8). Home first, shown to the owner on
simulator screenshots before the other screens.
- [x] Screenshots in CI: a demo store of made-up records behind a launch argument, and a
      hand-started job that shoots each tab on an iPhone SE, a 6.1" with Dynamic Island
      and a Pro Max, light and dark, English and Arabic, normal and the largest text —
      2026-12-17, 660 engine tests (`DemoData`, `-RiyalDemo`, `-RiyalTab`;
      `gh workflow run ios.yml --ref <branch> -f run=screenshots`, 40 shots per iPhone,
      about 30 min; a new workflow file can't be started by hand until it is on `main`)
- [x] Colours: iOS system colours and one gold accent; money in and out in system green
      and red; no Material containers (the brown) — 2026-12-17 (`RiyalColors` keeps the
      role names, each now an iOS colour; the accent the system blue, after a first
      try in gold the owner turned down)
- [x] Font: the system font (SF Pro, SF Arabic) instead of Noto Sans; the bundled fonts go
      — 2026-12-17
- [x] Money type roles: hero, figure, row, second, mapped once to Dynamic Type
      (`MoneyText(role:)`); every amount at least `.body` in a list (H item 12) — roles
      in 2026-12-17, used on Home; a figure keeps its full size whenever it fits
      (`ViewThatFits` steps, not `minimumScaleFactor`, which shrank figures with room)
- [x] One tab layout: system large titles on every tab, collapsing on scroll, at the same
      height everywhere (H item 13); no title built into a list — 2026-12-17
- [x] Home restyled (system colours, gold accent, SF, money roles, the tab layout, glass
      controls); screenshots looked over, then sent to the owner, **waiting for their OK**
      — 2026-12-17, screenshots run 50105189686 (before: 50092493015)
- [x] Navigation: the tab bar shrinking on scroll on iOS 26, Add as a glass button, the
      period picker and filter as glass controls — 2026-12-17 (toolbar buttons are glass
      on 26 by themselves; `glassButton()`, `tabBarShrinksOnScroll()` in `Theme/Glass`)
- [x] Search: `.searchable` where there is a list to search (Transactions, Places) — M15
- [x] Record details in a sheet with detents (half, full) — already so (`RecordSheet`)
- [x] Context menus on rows (archive, category, copy amount); native swipe actions —
      2026-12-17 (`SwipeableTxnRow`: edit, copy amount, archive, remove)
- [x] Haptics on actions (`.sensoryFeedback`); Menus for filter and sort — 2026-12-17
      (archive and remove; sort was a Menu; the filter stays a sheet, it picks several)
- [x] Every other screen: system colours, money roles, the tab layout (Transactions,
      Analysis, Accounts, Settings and the pages under them, Setup, the sheets) —
      2026-12-17 (`PeriodSummary` shared by Home and Analysis; every `MoneyText` by role;
      balances in the text colour)
- [x] No fixed sizes: `AnalysisView`'s divider heights, the guide video's height,
      `CapturedListView`'s top padding, chart heights (H item 14) — 2026-12-17, 660 tests
- [x] The widget on system colours and the system blue — 2026-12-17
- [ ] iPhone check (owner): every tab in light and dark, English and Arabic: the system
      blue, the iPhone's font, the large titles at one height, amounts no smaller than
      the text beside them; Home's and Analysis's summary cards alike (Analysis with its
      comparisons); a long press on a record (edit, copy amount, archive, remove) and the
      tap felt on archive and remove; the tab bar shrinking as a list scrolls; the widget
      on system colours. Build: run 50130226294


### M17 — Fixes from the iPhone check of M15/M16 (branch `fixes-2`, from `main`)
The owner's findings from their iPhone, 2026-12-17. Design the iPhone way; the engine
and data formats don't change.
- [x] The period's arrows stick after one step back: the bar is a List row, and a row
      fires every plain-styled button in it on a tap, so back and forward cancelled out.
      Borderless chevrons; every other List row with several buttons checked —
      2026-12-17 (the others already had a style of their own)
- [x] The rial sign never mirrored, the launch screen's included — 2026-12-17 (SwiftUI
      mirrors a shape's path in Arabic: the splash's sign, every category icon, the wheel
      and the setup's tick; `drawnAsIs()`, icons turned only where Android's are
      `autoMirrored`)
- [x] The rial sign to the left of the figure in Arabic (`﷼ 12.500`, a minus next to the
      figure): rows, cards, the widget, notifications, charts, amount fields — 2026-12-17
      (a direction mark in `MoneyLine`; English unchanged; notifications already right,
      charts have no sign)
- [x] An amount typed in Arabic shows in Add's amount field (reproduced on the simulator
      first), and in every other amount field (budget, goal, balance, Review's add) —
      2026-12-17 (UI test run 50149645010: the field held "١٢٫٥", Save on, nothing drawn;
      `amountEntry()`: left to right, Latin digits as typed, on all six fields)
- [x] The widget's "Open Riyal": make the cause visible (whether the App Group is
      reachable), fix what is in the app's hands, tell the owner if it is the sideload —
      2026-12-17 (the group the install was signed with is looked up; Settings › Live
      capture and the log say whether the folder opens)
- [x] Transactions shows at once on its first open: measured on a larger demo store; the
      sorted, grouped records kept on the model, worked out once per change — 2026-12-17,
      662 engine tests (ten-year demo, `-RiyalDemoMonths 120`: 14.3 s first open, 3.6 s
      again, before; `RecordList` on the model, made ahead after each change; the List
      given 60 days at a time)
- [x] "Inbox" in Settings says "the messages Riyal has kept" (iOS strings, English and
      Arabic) — 2026-12-17 (Rescan everything, the scan sheet and Setup's, Lists' senders)
- [x] From the owner's check of the first M17 build: an amount typed in Arabic shows as
      it is typed (UIKit's field, `AmountField`, on all six) — 2026-12-17
- [x] Add's categories in order: tiles of one width in two columns, the six used most
      first, Show all categories for the rest (every category picker) — 2026-12-17
- [x] Needs review and Needs a category redesigned: their large titles, the progress as
      the first row (no strip pinned over the list), the explanations as its footer, no
      cut words; Needs a category as a list of names, each filed in a sheet that moves on
      to the next — 2026-12-17, 664 engine tests
- [x] iPhone check (owner) — 2026-12-18, on iPhone ✓ (the widget stays "Open Riyal" under
      Sideloadly: the App Group is dropped by the sideload): the arrows back and forward several times on Home, Analysis,
      Places, Categories and a category's page; Arabic: the splash's sign, category icons
      the same way round as in English (the fuel pump), amounts with the sign on the left
      everywhere (widget, a notification too), typing an amount in Add, a budget, a goal
      and an account's balance; what Settings › Live capture says about the widget, and
      whether the widget now shows figures; Transactions' first open and scrolling far
      back; the new wording in Settings. Second build: the figure showing while it is
      typed in Arabic (Add, budget, goal, balance, subscription, rate); the category
      tiles in Add and the record sheet; Needs review and Needs a category (title,
      progress row, a name's sheet, Save moving to the next name)

### M18 — UI walk-through tests (branch `uitests-1`, from `main`)
The owner, 2026-12-18: the CI runners can drive the app on the simulator, so a walker
tests the UI and what it does on every build, catching bugs like M17's stuck arrows and
invisible Arabic amount before an install. Demo store only (`-RiyalDemo`, made-up data).
Assert on what is drawn (on screen, inside the window, hittable), not only on values;
a screenshot at each step.
- [x] Shared helpers: launch on the demo store in a language (and appearance, text size),
      tab switching, a screenshot per step, "is drawn" checks; accessibility identifiers
      where the walk needs them (no visible change) — 2026-12-18 (`Walk.swift`:
      `drawn`, `find`, `openMenu`, `notice`, a screenshot per step, a failure's own screenshot,
      no step with an empty quote or unfilled placeholder)
- [x] Home: the period arrows back and forward several times, the period sheet, filter,
      the bell's tray — 2026-12-18
- [x] Transactions: search, filter, sort, Records/Archived, open a record, swipe archive
      and remove with Undo, the long-press menu — 2026-12-18
- [x] The record sheet: change category, account, "this was a transfer" — 2026-12-18
- [x] Add: every kind, amount, currency, accounts, category, save, the record shows up — 2026-12-18
- [x] Analysis: Overview/Places, the wheel's category page, the charts switch, a place's
      page, merge — 2026-12-18
- [x] Accounts: add, edit, merge, archive — 2026-12-18
- [x] Settings: each row opens its page or sheet; each switch changes what it says (the
      budgets and goals cards on Home) — 2026-12-18
- [x] Budgets and Goals (add, edit, the cards); Subscriptions (follow, not a
      subscription, add by hand); Lists; Categories (add a custom one); Deleted (restore) — 2026-12-18
- [x] Review and Needs a category (answer, undo); backup and import with a made-up file;
      Repair (the sheet, cancel); Setup and onboarding on a fresh install — 2026-12-18
      (the restore and Setup from launch arguments, `-RiyalOpen restore`, `-RiyalFresh`)
- [x] Both languages (English, Arabic RTL); dark mode at least once; the main tabs once at
      the largest text size — 2026-12-18
- [x] The UI tests run with every milestone build (not only `run=uitests`), within a time
      limit; failures upload their screenshots — 2026-12-18 (ten jobs, a
      failed test retried once, 75 minutes each). **Changed 2026-12-19 (owner):** dropped
      from the builds, too slow; only `-f run=uitests` runs them
- [x] Bugs the walk finds: small, clearly wrong ones fixed here (each with its test);
      choices go on the findings list for the owner — 2026-12-18: Lists empty until
      something was typed (`contains("")`), a notice over the tab bar, the custom period's
      sheet dropped, the budget's pace line breaking words and accounts' names a letter a
      line at the largest text; five choices on the findings list (section K's walk)
- [x] The owner's choices on the findings list (2026-12-18, "fix them"): date pickers in
      Latin digits; Undo on a removed record; what a paste or a restore brought in said at
      the top of the scan sheet that reads it (a notice sat unseen under the sheet); a backup's records without their message kept through a full read
      (brought in as kept by hand; the restore screen's warning reworded). The setup's
      skipped senders: no change (on a phone the money-senders question asks about them;
      the walk's demo senders quote no balance) — 2026-12-18, 665 engine tests
- [x] From the owner's iPhone check of the first M18 build: Add manually, Follow it and
      Merge lost their icons in list rows; the bell's count never showed on iOS 26 (the
      bar's badge now); the tray opens to its rows' height — 2026-12-18
- [x] iPhone check (owner): a short look, the app changes little; and what the simulator
      can't check: the Shortcuts automation with real bank messages, notifications with
      the phone locked, the widget under Sideloadly, haptics, real speed, Apple Pay —
      2026-12-19, on iPhone ✓ (build run 50501749987; the notices over the tabs again)

### M19 — Builds straight into SideStore (branch `sidestore-source`, from `main`)
The owner, 2026-12-18: they install with SideStore now and want each build to arrive there,
with no artifact to download and unzip. Every build they are asked to check is published.
- [x] Each published build is a GitHub Release (full, not a pre-release, so
      `releases/latest` finds it) with `Riyal.ipa` and notes: the milestone, what to check
      — 2026-12-19 (the annotated tag's message, then the Changelog's entry)
- [x] A SideStore source, `source.json`, attached to every Release, so its address
      (`…/releases/latest/download/source.json`) never changes: bundle id, version, build,
      date, download URL, size, min iOS, icon, description, the App Group entitlement;
      earlier releases kept in it; written by a script in `tools/`, checked in CI —
      2026-12-19 (`tools/release/source.py`, its tests in the Linux job; every address in
      the published source checked after the release)
- [x] The build number goes up on every published build (SideStore offers the Update) —
      2026-12-19 (worked out in CI: one past the last release's, or project.yml's if higher)
- [x] How it starts: only for the build the owner checks, never on ordinary pushes —
      2026-12-19 (the `vX.Y.Z` tag build is the publish, so a release is built once)
- [x] Versions: the app's version matches its `vX.Y.Z` release, with a Changelog entry
      (English and Arabic) each time; L's own release is the next one after v1.0.0 —
      2026-12-19 (1.0.1, build 5: the app doesn't change, only how it arrives; the build
      stops if the tag, the version and the Changelog disagree)
- [x] README: install with SideStore, click by click (add the source, install, update,
      renew) — 2026-12-19
- [x] iPhone check (owner): add the source in SideStore, install or update from it, the
      app reads the new version (Settings: 1.0.1), and a later release shows as an Update;
      the widget, now that SideStore signs the App Group — 2026-12-19, on iPhone ✓ (1.0.1
      installed from the source, 1.0.2 as an Update; the widget shows its figures under
      SideStore, which keeps the App Group)

### M20 — Signed builds into TestFlight (branch `testflight`, from `main`)
The owner, 2026-12-20: they have App Store Connect access (paid team) and added the repo
secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (the .p8's text) and `TEAM_ID`. They
want each release built, signed and put in TestFlight by CI.
- [x] Signed on every release tag (`vX.Y.Z`) with the API key: automatic signing,
      `-allowProvisioningUpdates` and the key, the team from `TEAM_ID`, both targets —
      2026-12-21, changed: cloud signing can't work on this Individual team, so codesign
      with the Account Holder's certificate and profiles (Decisions); v1.0.3 (7) signed
- [x] Uploaded to App Store Connect, with a check that it was accepted and that
      processing finished (the API, same key), failing loudly otherwise — 2026-12-20
      (`tools/testflight/asc.py`, 8 tests; altool since 2026-12-21; v1.0.3 VALID, in TestFlight)
- [x] No encryption question: `ITSAppUsesNonExemptEncryption` NO, so builds don't wait as
      "Missing Compliance" — 2026-12-20 (already in `project.yml`; the build now checks
      the built Info.plist, and the wait fails on Missing Compliance)
- [x] SideStore keeps working: the `Riyal.ipa` and `source.json` release go on as before,
      same version and build number as the TestFlight build — 2026-12-20 (one archive for
      both; the Release only after TestFlight has the build)
- [x] Secrets only on release tags, never echoed, the key file removed after; pull
      requests and ordinary pushes never touch them — 2026-12-20
- [x] README: install with TestFlight, click by click; what changes from SideStore (a
      second copy or a replacement, the backup to move, the Shortcut's action) —
      2026-12-20 (a second copy: SideStore adds its team id to the bundle id)
- [x] iPhone check (owner): the release's build shows in TestFlight and installs; the
      backup moved into it; the Shortcut saves into it; the widget shows its figures — 2026-12-21: the owner
      said merge after v1.0.3 reached TestFlight; anything found later goes to the findings

### M21 — Design errors and live capture (branch `design-2`, from `main`)
From the owner's and a tester's iPhone, 2026-12-20 to 23. Design the iPhone way, fixed
app-wide rather than on one screen; the engine and data formats don't change. The causes
were read from the code: each is reproduced before it is fixed.

Design:
- [x] See the bugs first: an empty demo store (a launch argument) and screenshots of every
      tab and the setup on it; UI tests that fail before the fixes (one tap on Start a
      budget / Add a goal and the sheet still open two seconds later; a category tile's
      frame the same before and after it is chosen; the empty Accounts page's button no
      taller than a button) — 2026-12-23 (`-RiyalEmpty`, `-RiyalSetup`, more `-RiyalOpen`
      pages, `DesignUITests`; all three failed on iOS 26 and 27, runs 51218275607 and
      51218280037)
- [x] 1. The budget and goal sheets open on one tap and stay open (`.sheet` hangs on a
      `Section`, so on each of its rows): hung on Home's List, one presenter each —
      2026-12-23
- [x] 2. Accounts, empty: "Add an account" is a button, not a tall blue column; every
      other empty state checked — 2026-12-23 (a row of its own; Subscriptions, Deleted,
      Categories, Analysis and the captured messages' page put right too)
- [x] 3. A category tile keeps its size when it is chosen (the tick's room, one weight) —
      2026-12-23 (the tick on the icon's corner)
- [x] 4. The category tiles keep the form's own inset, everywhere the picker is used —
      2026-12-23 (`CategoryTiles`, the one picker)
- [x] 5. The budget's categories are the same tiles, several chosen, with Show all —
      2026-12-23
- [x] 6. Home's "Expense" isn't cut with room to spare; no wide gap between icon and word
      (Home, Analysis, Add) — 2026-12-23 (`.labelStyle(.inline)`; names in rows take all
      the room up to their amount)
- [x] 7. The budget's title fits: "Budget", the period in the form — 2026-12-23
- [x] 8. New goal says each thing once — 2026-12-23 (an account's and a subscription's
      forms too)
- [x] 9. Add's three kinds in one row, in both languages — 2026-12-23 (`KindPicker`, a
      segmented control, everywhere a kind is chosen)
- [x] 10. Add takes a date and a time (a cash payment from yesterday) — 2026-12-23

Live capture:
- [x] 1. A captured message that isn't read: does the app say why (a sender that is a
      person's number is never read), and a read put off after an update —
      2026-12-23, 670 engine tests (`CaptureOutcome` beside each captured message; up to
      500 messages read again at once, past that a notification says it waits)
- [x] 2. The live-capture guide as a page in `docs/`, one step per picture, linked from a
      shorter README (SideStore's pictures wait for the owner's screenshots) —
      2026-12-23 (`docs/live-capture.md`, stills from the owner's video; step 7, Allow
      Running When Locked, has none: the video doesn't show it)
- [x] 3. The guide's video in the app (`Riyal/Resources/Guide/LiveCaptureGuide.mp4`, the
      owner's, approved), its player the video's shape, in the setup and in Settings —
      2026-12-23 (`GuideVideo`, on iOS 27 only: it shows iOS 27's Shortcuts)
- [x] 4. The written steps as Shortcuts is on iOS 27 (the owner's; no Automation tab, no Next
      or Done), and the older way for iOS 17 to 26, which have it; README too —
      2026-12-23
- [x] 5. Never "isn't on" when it isn't known: "waiting for the first message", neutral;
      "I've made it" in the setup, remembered; asked again after a week; an empty Text
      reaching the action noted and said — 2026-12-23 (`CaptureHealth.waiting`, `.empty`)
- [x] 6. The setup's last pages when nothing was found: no accounts page, and a last page
      that says Riyal is ready and waits for the first message — 2026-12-23
- [x] iPhone check (owner) — 2026-12-23, merged on the owner's word (anything found later goes
      to the findings): one tap opens the budget and the goal; Accounts with nothing
      in it; the category tiles in Add, a record, the budget, Needs a category; Home's
      "Expense" whole; a cash payment dated yesterday; the live-capture guide's video and
      steps against the real Shortcuts app; the setup from the start with nothing brought
      in; Home's bell and Settings after "I've made it"; whether ▶ in Shortcuts reaches
      Riyal

### M22 — Design balance and the iOS 27 SDK (branch `design-3`, begun on `design-2`)
From a design review of 1.0.4 the owner asked for (2026-12-23; section P of the findings
list has each one). Nothing in the engine or the data changes.
- [x] Built with Xcode 27, on the iOS 27 SDK — 2026-12-23
- [x] Rows: one circle and one gap everywhere, buttons under rows in line with the words, a
      record's time before what may be cut (P4, P8, P9) — 2026-12-23
- [x] Budget: today's mark across the bar, ahead of pace orange on Home and Analysis, one
      rial sign to a line, the share and the total in one line, the ✕ grey and easy to hit
      (P1, P2, P10, P11, P15) — 2026-12-23
- [x] Goals: an ordinary bar (P17, the owner's choice) — 2026-12-23
- [x] Cards as close on every tab as on Home, Analysis's section titles like Home's, its wheel's
      sides in a segmented control (P3, P12, P13) — 2026-12-23
- [x] The setup: its cards seen in light mode, one margin, bold titles, icons of one width
      (P5, P24, P26) — 2026-12-23
- [x] The bars' buttons in the text's colour, blue only while on, without rings (P7, the
      owner's choice) — 2026-12-23
- [x] Answers in one place at one size; Subscriptions' small print (P14, P16) — 2026-12-23
- [x] The tip's card, the kind chips, the notice's corners, the progress bar from the first
      answer (P18, P19, P21, P23) — 2026-12-23
- [x] Names that stay the same on the way in, Settings' symbols (P20, P22) — 2026-12-23
- [x] Orange words readable on white; Arabic quotes and percent signs (P6, P25) — 2026-12-23
- [x] From the owner's check of 1.0.5: a new sender is asked about, on Home, in a notification, in
      the setup and under Live capture, and added there — 2026-12-23, 683 engine tests
- [x] The setup's live-capture page: the video first and as wide as its card, the written steps
      behind a tap, the switch the video doesn't show — 2026-12-23
- [x] Expense in red and Income in green where the kind is chosen and on Add's amount —
      2026-12-23
- [x] The category picker sideways in lined-up columns, no tick, no Show all — 2026-12-23
- [x] iPhone check (owner), of 1.0.6 — 2026-12-23, merged on the owner's word (anything found
      later goes to the findings): a bank message from a sender Riyal doesn't know (the
      notification, the card on Home, Add, then its record); the setup's step 2 and its video,
      also floating over Shortcuts; Add's kinds and categories
- [x] iPhone check (owner), of 1.0.5 — 2026-12-23, its four findings fixed in 1.0.6 — in both
      languages, light and dark: the top buttons (black, the
      filter blue once something is chosen); Home's budget card (today's mark, the orange)
      and the goal's bar; a record's time always whole; Analysis from top to bottom;
      Settings › Live capture and its guide; Needs review's and Subscriptions' answers;
      and, as the SDK is new, anything that looks or works differently from 1.0.4

### M23 — Glitches in the category picker (branch `fixes-3`, from `main`)
From the owner's video of 1.0.6 (2026-12-24; section S of the findings list). Nothing else: no
redesign, no leftovers. Likely cause: `.scrollPosition(id: $column)` goes both ways, so the row's
own movement writes `column`, the picker is drawn again and the position is applied mid-swipe.
- [x] Seen on the iOS 27 simulator first: a UI test that swipes Add's picker, recorded — 2026-12-24
- [x] S1: the row flashes to its resting place for a frame while it is swiped — 2026-12-24
- [x] S2: the row snaps the last points to its column instead of gliding — 2026-12-24
- [x] S3: a slow swipe let go part-way is pulled back: see how it feels once S1 and S2 are gone
      (it still is, in English, smoothly: that is resting on columns) — 2026-12-24, asked about
      with 1.0.7, the owner: "looks good"; kept
- [x] Arabic looked at again (resting on columns, off there since M22), and every place with the
      picker, in both languages and at the largest text — 2026-12-24
- [x] iPhone check (owner), of 1.0.7 — 2026-12-24, "looks good": swipe the categories in Add quickly, slowly and several times
      in a row (one swipe on top of another can't be tested on the simulator), in both languages:
      no flash, no jump at the end; a record opens on its category
