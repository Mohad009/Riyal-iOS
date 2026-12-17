# Riyal for iPhone

An expense tracker for Oman that builds its records from bank SMS: no bank login, no
typing, nothing uploaded. English and Arabic, light and dark.

This is the iPhone port of the Android app **[Riyal](https://github.com/Alyaqdhans/Riyal)**,
whose engine, wording and artwork it follows. All credit for the original app goes to its
authors and contributors.

iPhones give apps no access to SMS, so Riyal gets bank messages through a Shortcuts
automation that runs its *Save Bank Message* action, and history through an import
(an Android Riyal backup, a Messages export, or pasted messages).

- `RiyalEngine/` — the message-reading engine, a pure Swift package (`swift test`).
- `Riyal/` — the SwiftUI app; built on GitHub Actions (`.github/workflows/ios.yml`).
- `docs/` — the features and the port plan.
