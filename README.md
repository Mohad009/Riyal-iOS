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

## Install with SideStore

Every build is published as a [release](https://github.com/Mohad009/Riyal-iOS/releases)
with `Riyal.ipa` and a SideStore source. The source's address never changes:

```
https://github.com/Mohad009/Riyal-iOS/releases/latest/download/source.json
```

You need SideStore already working on the iPhone (signed in with your Apple ID, its
tunnel or VPN app set up). Riyal needs iOS 17 or newer.

**Add the source (once)**
1. Copy the address above.
2. Open **SideStore** and tap **Sources** in the tab bar at the bottom.
3. Tap **+** at the top of the screen.
4. Paste the address into the field and tap **Add** (or Return on the keyboard).
5. SideStore shows *Riyal for iPhone* with Riyal in it: tap **Add Source**.
   If it says it can't read the source, check the address has no space or line break at
   its end, then try again.

**Install**
1. Still in **Sources**, tap **Riyal for iPhone**, then **Riyal**.
   (Or tap **Browse** in the tab bar, if your SideStore has it, and find Riyal there.)
2. Tap **Free** (or **Get**) beside Riyal. Turn the tunnel on first if SideStore asks.
3. Wait until SideStore says it is installed, then open Riyal from the Home Screen.

If Riyal is already on the phone from an `.ipa` you installed in SideStore yourself, it
shows the release as an Update instead (next step). An install from Sideloadly can come
out as a second copy without your records: make a backup first (Settings › Data ›
Backup), and restore it in the new copy if it opens empty.

**Update**
1. Turn the tunnel on.
2. Open **SideStore** and tap **My Apps** in the tab bar.
3. Updates are listed at the top, under **Updates**. Tap **Update** beside Riyal.
   None listed? Pull down on **My Apps** to check the sources again.
   Your records stay: an update keeps the app's data.

**Renew (every 7 days with a free Apple ID)**
1. Turn the tunnel on.
2. In **SideStore › My Apps**, tap **Refresh All** at the top left (or a single app's
   days-left button).
3. Each app shows how many days it has left. If one reaches zero it won't open until it
   is refreshed; nothing in it is lost.
