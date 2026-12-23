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

## Install with TestFlight

From version 1.0.3, each release is also in **TestFlight**, signed by the developer's
paid team: no tunnel, no 7-day renewal, and updates arrive by themselves. TestFlight is
for testers the developer has added; ask to be added, then follow the steps.

### Before you install: move your records over
TestFlight's Riyal is a **second copy** beside the SideStore one, not an update of it:
SideStore installs Riyal under its own name (it adds your Apple ID's team to the bundle
id), so the two copies don't share their records, their widget or their Shortcut action.
Move your records first:
1. In the **SideStore** copy of Riyal, open **Settings** and tap **Backup** (in the Data
   part of the list).
2. Turn on **Include the message text** (so every record can be rebuilt), then tap
   **Save** at the top right.
3. In the file sheet, choose **iCloud Drive** or **On My iPhone**, a folder you will find
   again, and tap **Save**. Keeping a copy off the phone too (iCloud Drive, or send the
   file to yourself) is safest.

### Install
1. Open the e-mail from TestFlight (*"… has invited you to test Riyal"*) on the iPhone
   and tap **View in TestFlight**. No e-mail? An internal tester sees the app in the
   TestFlight app itself, under **Apps**, once a build is ready.
2. If **TestFlight** isn't on the iPhone, the link offers it in the App Store: tap **Get**,
   then go back to the e-mail and tap the link again.
3. In TestFlight, tap **Accept** if asked, then **Install** beside Riyal. The new copy
   shows on the Home Screen with an orange dot beside its name.
4. Open the new Riyal, finish the first screens, then **Settings › Import from a
   backup** and choose the file you saved. On **What to bring in**, leave every part
   ticked and tap **Import** at the top right.

### Point the Shortcut at the new copy
The automation still runs the SideStore copy's action, so new messages would keep going
there. Once the TestFlight copy has your records:
1. Delete the **SideStore** copy: hold its icon on the Home Screen, **Remove App ›
   Delete App**. (Tell it apart: the TestFlight one has the orange dot.) Only one Riyal
   is left, so its action is the only one Shortcuts offers.
2. Open **Shortcuts** and open the shortcut with your *Message* automation (the one with
   OMR) for editing. Before iOS 27 it is under **Automation** at the bottom.
3. Remove the old **Save Bank Message** action (swipe it to the left, or tap ⊗ on it).
4. Tap the search field at the bottom, type **Riyal**, and tap **Save Bank Message**.
5. Set **Text** to the message's **Content** and **Sender** to its **Sender**, as the
   guide in the app shows (**Settings › Live capture › Turn on live capture**). Before
   iOS 27, tap **Done** at the end. Do the same for a second automation, if you made one for ر.ع.
6. The Home Screen widget, if you had it: remove the old one (hold it, **Remove
   Widget**) and add Riyal's again.

To keep the SideStore copy instead for a while, leave both installed: Shortcuts then
lists two *Riyal* apps when you search, and the TestFlight copy is the one whose action
was added most recently. Deleting one first is less confusing.

### Updates
TestFlight installs each new build by itself (TestFlight › Riyal › **Automatic Updates**
on), or shows **Update** beside Riyal. A TestFlight build works for 90 days; each release
brings a new one. Your records stay through updates.

## Install with SideStore

The way without a paid developer account. Every build is published as a [release](https://github.com/Mohad009/Riyal-iOS/releases)
with `Riyal.ipa` and a SideStore source. The source's address never changes:

```
https://github.com/Mohad009/Riyal-iOS/releases/latest/download/source.json
```

Riyal needs iOS 17 or newer. You need SideStore on the iPhone, signed in with your Apple
ID, and its WireGuard tunnel working. If SideStore isn't set up that way yet, or shows an
error, do [Set up SideStore](#set-up-sidestore-once) first.

### Add the source (once)
1. Copy the address above.
2. Open **SideStore** and tap **Sources** in the tab bar at the bottom.
3. Tap **+** at the top of the screen.
4. Paste the address and tap **Add** (or Return on the keyboard).
5. SideStore shows *Riyal for iPhone* with Riyal in it: tap **Add Source**.
   If it can't read the source, check the address has no space or line break at its end.

### Install
1. Turn the **SideStore** tunnel on in **WireGuard**.
2. In SideStore, tap **Sources › Riyal for iPhone**, then **FREE** beside Riyal.
3. SideStore asks **App Contains Extensions** (the extension is Riyal's Home Screen
   widget). Tap **Keep App Extensions (Register App ID for Each Extension)**: the widget
   gets its own signature and can show your figures. Avoid *Use Main Profile*.
   If it fails because of the App ID limit, tap **FREE** again and choose **Remove App
   Extensions**: Riyal works the same, without the widget.
4. Wait until SideStore says it is installed, then open Riyal from the Home Screen.

An install from Sideloadly comes out as a second copy without your records: make a
backup first (Settings › Data › Backup), and restore it in the new copy.

### Update
1. Turn the tunnel on.
2. In **SideStore › My Apps**, updates are listed at the top under **Updates**: tap
   **Update** beside Riyal. None listed? Pull down on **My Apps** to check again.
   Your records stay: an update keeps the app's data.

### Renew (every 7 days with a free Apple ID)
1. Turn the tunnel on.
2. In **SideStore › My Apps**, tap **Refresh All** at the top left.
   An app that reaches zero days won't open until it is refreshed; nothing in it is lost.

A free Apple ID can have 3 apps installed through SideStore at once (SideStore is one of
them) and create 10 App IDs a week (Riyal takes 2 with its widget).

## Set up SideStore (once)

What made SideStore work on an iPhone with iOS 26 in December 2026, with the WireGuard
tunnel. SideStore changes often: if a name below differs, look for the nearest one.

### 1. The tunnel: turn on SideStore's WireGuard relay
Error this fixes: *SideStore is unable to reach the device endpoint … tunnel peer IP is
not yet reachable (DeviceEndpointNotInitialized)*.

SideStore's WireGuard profile connects to a relay inside SideStore (EMProxy), which is
off unless you turn it on.
1. **SideStore › Settings**, scroll down to the advanced part, tap **User Customizations**.
2. Under **EMPROXY & WIREGUARD**, switch on **EMProxy (WireGuard) Server**. Confirm the
   restart (if SideStore doesn't restart itself, close it in the app switcher and open it).
3. On the same screen, tap the share icon beside **Export WireGuard Config** and choose
   **WireGuard** (or save it to Files, then in WireGuard: **+** › *Create from file or
   archive*).
4. In **WireGuard**, switch that profile on; switch any older SideStore profile off.
5. **SideStore › Settings › Connection Configuration**: **Use Local VPN** on, **Device
   IP** empty (or `10.7.0.1`). **Reachable** should read **Yes**.
   Still *No*: turn the tunnel off and on after SideStore has restarted.

Error *Remote endpoint IP is not configured or reachable (DeviceEndpointNotInitialized)*
when installing or updating: the relay has stopped. In **User Customizations**, switch
**EMProxy (WireGuard) Server** on again (off and on if it already shows on), let SideStore
restart, then try again.

### 2. Signing in to Apple
Error this fixes: *Failed to Sign In — Invalid server response: unparseable format …
503 Service Temporarily Unavailable … Apple* (also *error 28*, which means not signed in).

Since 2026-11-20 Apple's sign-in server refuses SideStore's standard sign-in, whatever
the server or account ([SideStore issue #1745](https://github.com/SideStore/SideStore/issues/1745)).
The fix is a header SideStore sends, changed by hand. Do the steps in this order.
1. **Settings › User Customizations**: switch **On-Device Anisette** off. Close SideStore
   in the app switcher and open it again.
2. **Settings › Anisette Servers**: choose **jkcoxson** (`https://mac-ani.jkcoxson.com`)
   and switch **Auto Rotation** off, so SideStore stays on it.
3. **Settings › User Customizations › Anisette Client Configuration**: under **Remote
   Server Sync**, tap **Fetch**, then **Save as Overrides**. The server's own header
   still says `macOS;`: that is normal, your override replaces it.
4. On the same screen set **Client Info** to exactly

   ```
   <MacBookPro13,3> <Mac OS X;27.2;26B118> <com.apple.AuthKit/1 (com.apple.akd/1.0)>
   ```

   and **User Agent** to

   ```
   akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0
   ```

   then scroll down and tap **Save Overrides**. Open the screen again to check both
   stayed.
5. Only now: **User Customizations › Reset adi.pb**, **tick Keep headers**, tap **Reset &
   Sign Out**. (Unticked, the header goes back to `macOS;` and the 503 returns.)
6. Close SideStore in the app switcher, open it, check the tunnel is on, then
   **Settings › Sign In**, once.
7. When the code comes (text message or another Apple device), type it straight away
   without leaving SideStore.
8. If *Device Registration Error* or *DeviceEndpointNotInitialized* shows after the
   code, don't tap Cancel: turn the tunnel off and on, come back and tap **Retry**.

Never tap **Reset to Defaults** in the anisette screens (it brings `macOS;` back), and
don't retry a failed sign-in again and again: wait a few minutes between tries.
Apple may say a **MacBook Pro** signed in to your Apple ID: that is SideStore. Don't
remove it from your Apple ID's devices, or SideStore is signed out.

### 3. SideStore re-signs itself
Right after signing in, SideStore re-signs itself and asks **App Contains Extensions**
about its own widget. Tap **Remove App Extensions**: SideStore doesn't need it, and it
saves an App ID for the week. Then [install Riyal](#install).
