# Riyal-iOS

Swift port of the Android app Riyal (`../Riyal`). Plan: `docs/ios-port-plan.md`.

## Ground rules
- **No real messages anywhere in the repo.** Fixtures are made up in the same shape. Never
  commit `sms.db`, backups, exports or inbox files.
- **No Mac, no local Xcode.** The owner works on an Ubuntu server, Windows and an iPad.
  - Engine: `cd RiyalEngine && swift test` (Swift via swiftly; run
    `. ~/.local/share/swiftly/env.sh` in a fresh non-login shell). Count the tests in the
    output ("Test run with N tests"), don't trust the exit code alone.
  - App: built only by GitHub Actions (`.github/workflows/ios.yml`, macOS runner, XcodeGen).
    The `.xcodeproj` is generated from `project.yml`; never commit it.
- **Private repo:** macOS CI minutes are scarce. The app job runs only on manual dispatch or
  `v*` tags; keep it that way.
- `RiyalEngine` stays pure Swift (no UIKit/SwiftUI/AppIntents), one Swift file per Kotlin
  file with the same name, tests translated in the same step.
- Port traps (UTF-16 indexing, ICU regex classes, hashing): see plan §4.
