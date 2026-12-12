# RemoteKey — Turn Your iPhone into a Mouse & Keyboard for Mac

[![Release](https://img.shields.io/github/v/release/bangmujer/remotkey-ios)](https://github.com/bangmujer/remotkey-ios/releases/tag/v1.11.0)
[![Build](https://github.com/bangmujer/remotkey-ios/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/bangmujer/remotkey-ios/actions/workflows/build-ipa.yml)
[![iOS](https://img.shields.io/badge/iOS-16.0%2B-blue)](https://github.com/bangmujer/remotkey-ios)
[![Swift](https://img.shields.io/badge/Swift-5.10-orange)](https://github.com/bangmujer/remotkey-ios)
[![Server](https://img.shields.io/badge/server-macOS%20%C2%B7%20Python%203-lightgrey)](https://github.com/bangmujer/remotkey-ios)

> RemoteKey turns an iPhone into a wireless mouse and full keyboard for a Mac over WiFi or USB. Open the app and it connects by itself — no IP address to type, no code to enter after the first setup.

## Quick start

1. **Install the server on your Mac.** Paste this into Terminal — it downloads the server, installs its dependency, and sets up auto-start:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/server/bootstrap.sh | bash
   ```

2. **Install the app on your iPhone.** Grab the unsigned IPA from [Releases](https://github.com/bangmujer/remotkey-ios/releases/tag/v1.11.0), sideload it with a tool of your choice (e.g. AltStore or Sideloadly), or [build it from source](#build-from-source).
3. **Open the app.** It finds the server automatically. The first time on WiFi, enter the 6-digit pairing code shown by the server. Over USB, just plug in the cable with Personal Hotspot on — it pairs itself.
4. Type, click, scroll. Done.

## macOS permissions

The server injects real keyboard and mouse events, so macOS must allow the exact program that runs it. Grant each of these once — the installer opens the Accessibility panel for you and prints the pairing code at the end:

| Permission | Allow | Needed for |
| --- | --- | --- |
| Accessibility | Terminal **and** `/usr/local/bin/python3` (shown as `python3.14` in System Settings) | Keyboard, mouse, trackpad, media keys — without it the app connects but nothing types (Debug tab shows Accessibility: BELUM) |
| Input Monitoring | Terminal / Python | The event taps the server relies on |
| Screen Recording | `python3.14` | The Layar (Screen) tab — without it, the screen shows black |

On the iPhone, allow **Local Network** for RemoteKey (Settings → Privacy & Security → Local Network) so Bonjour discovery can find the server. If discovery still finds nothing, type the Mac's IP in the "IP WiFi laptop" field in Setup — the app connects to that IP directly (find it with `ipconfig getifaddr en1` on the Mac).

## Remote access (Tailscale)

RemoteKey works over any network the iPhone can reach the Mac on — not just your home WiFi. To control a Mac at home from the office, put both on the same Tailscale network:

1. Install [Tailscale](https://tailscale.com/download) on the Mac and on the iPhone, and sign in with the same account on both.
2. On the Mac, find its Tailscale IP: `tailscale ip -4` in Terminal (it looks like `100.x.y.z`).
3. In the app, open Setup (WiFi mode) and type that IP in the "IP WiFi laptop" field, then tap Sambung.

Bonjour discovery does not cross the Tailscale tunnel, so the manual IP is the way to connect remotely. Do not expose port 8899 directly to the internet with port forwarding — the server injects real input, and Tailscale keeps that traffic encrypted and private.

## Check pairing code & Mac IP

If the app asks for the pairing code again, or Bonjour finds nothing and you need to type the Mac's IP by hand, run this in Terminal on the Mac:

```bash
# Pairing code (6 digits, saved by the installer):
cat ~/.remote-key-pair-code

# Mac IP on WiFi (tries en0 first, then en1 — WiFi is often en1 on a Hackintosh):
ipconfig getifaddr en0 || ipconfig getifaddr en1

# Tailscale IP (for remote access):
tailscale ip -4

# Is the server actually listening on port 8899?
lsof -nP -iTCP:8899 -sTCP:LISTEN
```

The pairing code never changes unless you delete `~/.remote-key-pair-code` — the installer reuses it on every restart. Type the WiFi IP into the "IP WiFi laptop" field in Setup (or the Tailscale IP when away from home). Over USB you need neither: plug in the cable with Personal Hotspot on and the keyboard finds the Mac by itself.

## What you get

- **Full MacBook keyboard** — F1–F12, Esc, inverted-T arrows, Fn key, Cmd/Option on both sides of Space, sticky or hold-to-apply modifiers, haptic key popups
- **Trackpad with a real cursor** — tap to click, two-finger tap to right-click, two-finger drag to scroll, three-finger swipes for Mission Control and desktop switching, pinch to zoom
- **WiFi + USB** — Bonjour auto-discovery, last-IP memory, USB tether subnet scan, 15-second heartbeat so the connection stays alive
- **Quick Shortcuts** — 66 shortcut tiles, custom shortcuts, Mac power controls, one-tap app launcher, kill-app shortcut, confirmation Enter/Esc keys
- **Symbols & emoji** — punctuation, currency, and a complete emoji browser (3,963 emoji, Unicode 18.0)
- **Screen, Slides & Type** — see and control the Mac display (tap the screenshot to click and bring up the keyboard to type right there, drag to move the cursor with a live cursor marker, two-finger tap to right-click, two-finger drag to scroll, pinch or use the −/+ buttons to zoom, ⛶ for fullscreen), drive Keynote/PowerPoint, or type with the native iPhone keyboard
- **Touch Bar** — Now Playing from Music, Spotify, YouTube, mpv, and QuickTime, with media and brightness keys
- **Clipboard both ways** — paste from the iPhone, grab from the Mac (tap Ambil, or turn on auto-sync in Setup and the Mac clipboard flows to the iPhone by itself — and the other way too: copy on the iPhone and it lands on the Mac clipboard, just ⌘V). Since v1.10.0 files and photos travel too, manually: copy in Files/Photos, tap **Kirim File**, then ⌘V on the Mac; copy a file in Finder, tap **Ambil File**, then long-press → Paste on the iPhone (100 MB per file, hash-verified)
- **Web control via your own VPS (v1.11.0, realtime live screen v1.12.0)** — a relay in its own folder/service/path (`/rk/`, separate from any other service on the box) lets you watch and control the Mac from a browser anywhere; the Mac dials out to the relay, so no port forwarding. **Not logged in = read-only** (screen only, control messages dropped in the relay); log in for full control — trackpad, keyboard, screen clicks, shortcuts, text clipboard. See `relay/README.md`
- **Runs in the background** — turn on "Tetap jalan di latar belakang" in Setup and the app stays alive with silent audio, so clipboard sync and the connection keep working while you use other apps (personal sideloaded app, not on the App Store)
- **Text-field filter** — the app only types into the Mac when the Mac is actually in a text field (a pill in Ketik and Layar shows it live); typing while the Mac is elsewhere is dropped, not held — the moment the Mac is in a text field, new typing appears directly
- **RemoteKey keyboard** — a custom iOS keyboard in the iOS 27 style (suggestion bar, letters/123/#+= pages, caps lock, key popups, full emoji picker with search): enable it in Settings and switch to it with the globe key in any app (Facebook, Threads, Notes, …) to type straight to the Mac; the system keyboard stays local-only
- **Debug tab** — pinpoints whether a problem is the network or the Mac

See [FEATURES.md](FEATURES.md) for the full list.

## Type from any app — the RemoteKey keyboard

You don't have to open the RemoteKey app to type on the Mac. Install the **RemoteKey keyboard** and type to the Mac from any iPhone app — WhatsApp, Facebook, Threads, Notes, anything:

1. On the iPhone, go to Settings → General → Keyboard → Keyboards → Add New Keyboard → **RemoteKey**.
2. Tap RemoteKey in the list and turn on **Allow Full Access** — required, because without it iOS blocks the keyboard's network access entirely (Apple's rule). The keyboard only ever talks to your own Mac's server on your own network.
3. Open any app, tap the globe key (🌐) to switch to the RemoteKey keyboard, and type — the keystrokes go straight to the Mac, not into the field on the iPhone. A status pill on the keyboard shows whether the Mac is in a text field, and a preview line shows what was just sent. The keyboard looks and works like the iOS keyboard: a suggestion bar (tap a word to complete it), letters / 123 / #+= pages, double-tap ⇧ for caps lock, and the smiley key opens the full emoji picker (3,963 emoji, search, recents, categories) — emoji go to the Mac too. There is no microphone/dictation button: keyboard extensions cannot access the microphone, Apple's rule. Since v1.6.21 the keyboard also has a navigation page (←→ key: Esc, Tab, Mac clipboard paste, Cmd Undo/Copy/Paste, arrow keys), spacebar-swipe cursor movement, long-press accents, haptics, and an optional digit row. Since v1.6.22: two-finger swipe moves the Mac mouse cursor, snippets expand abbreviations to full text, suggestions work in English too, emoji have skin tones (long-press), keys click, and holding Backspace deletes whole words. Since v1.7.0: the Liquid Glass v2 redesign — one solid blue accent, flat dark cards and keys, honest connection status (device, IP, live ping) with a working retry button, and the same restrained look in the keyboard extension (the 📋 key is now labeled **Mac**, the emoji key is a glyph). Since v1.8.1: fix for the keyboard extension not loading on-device (the custom click-sound input view is removed; key click sounds are off, haptics still work). Since v1.8.0: translate in the keyboard — tap A→B, type the source text, tap Terjemah (EN / ID, source auto-detected), then Kirim ke Mac. It uses Google's free web endpoint (no API key); being unofficial, Google may rate-limit it and the keyboard will say so instead of hanging. Since v1.8.2: two-finger drag scroll works in the Trackpad and Layar tabs, and the Layar screenshot now shows the Mac's real mouse cursor — the scroll fix lives in the server, so re-run the install one-liner on the Mac after updating the app. Since v1.8.3: WiFi pairing no longer drops every ~2s while typing the code (the app stays silent until paired, and the server no longer closes unauthenticated connections) — the pairing fix lives in the server, so re-run the install one-liner on the Mac after updating the app. Since v1.8.4: the keyboard extension no longer crashes on load — the suggestion bar's equal-width constraint between the buttons is removed entirely (the v1.8.3 attempt to activate it earlier did not work; the three buttons now share the bar's width through the stack's .fillEqually distribution). Since v1.9.0: the app and the keyboard follow the phone's light/dark theme, the keyboard is redesigned like the iOS 27 Liquid Glass keyboard (white keys with a soft shadow in light mode, flat dark keys in dark mode), and the keyboard is now also a daily-driver iPhone keyboard — tap the dedicated **Mac / iPhone** key in the accessory row to switch: in iPhone mode every key types into the iPhone's own text field (letters, space, backspace, return, arrows, emoji, suggestions, snippets, copy/paste/undo, and translate becomes "Sisipkan"), so it works as a normal keyboard even with no Mac around; the two-finger trackpad pan stays Mac-only. Since v1.9.1: the system globe row below the keyboard is gone (the keyboard's own globe still switches keyboards), translate offers 38 target languages from a menu button (tap it for the full list; the choice is remembered), the keyboard height is adjustable from Setup — Normal / Tinggi / Extra — the status line ("Buka RemoteKey dulu…") moved from the top to the very bottom of the keyboard, centered, and the typed-text echo in the corner is gone (what you type no longer repeats in the status bar). Since v1.9.2: translate retries automatically past Google's 429 (up to 3 times, 2s/4s/8s backoff, with a "mencoba lagi" status), the accessory-row globe is gone (switching still works via the system dock globe — the one iOS always shows below every keyboard), and the keys are accurate like the system keyboard (each key's touch area extends 3pt past its visible frame, so taps in the gaps between keys hit the nearer key instead of entering nothing). Since v1.9.3: every key is a fixed height — Normal 42pt (the iOS standard), Tinggi 46, Extra 50 — and the keyboard's total height follows the content, so the keys stay finger-sized like the system keyboard no matter how many rows are showing; the Setup picker now chooses the key size, and v1.9.1's total-height values (320/360/400) migrate automatically. Since v1.9.4: the keyboard keeps searching until it finds the Mac — the USB scan retries every few seconds, a stale saved host falls back to the USB scan, and the status pill shows "Mencari Mac via USB…" while it looks instead of the red no-server text.

The system keyboard stays local-only: typing with Apple's keyboard in WhatsApp never reaches the Mac — only the RemoteKey keyboard sends to the Mac. The same text-field filter applies: keys only send while the Mac is in an editable text field (Notes, a browser address bar, Word, Excel, …); otherwise they are dropped and the pill says so. The keyboard connects by itself using the pairing token and last host the app saved — so connect with the app once first, and re-run the server one-liner on the Mac after updating (the server gained text-field detection in v1.6.17). If the keyboard ever reports no saved server even though the app is connected (the App Group did not survive sideload signing), plug in the USB cable — the keyboard scans the USB subnet itself and the server trusts it (v1.6.20).

## Screenshots

RemoteKey v1.6.13 in action — connected over local WiFi:

| Layar | Trackpad | Keyboard |
| --- | --- | --- |
| ![Layar tab — the Mac display on the iPhone, with tap-to-type](assets/screenshots/layar.png) | ![Trackpad tab](assets/screenshots/trackpad.png) | ![Keyboard tab](assets/screenshots/keyboard.png) |

| Shortcut | Setup |
| --- | --- |
| ![Shortcut tab — Kill App and confirmation keys](assets/screenshots/shortcut.png) | ![Setup tab — WiFi and USB transports](assets/screenshots/setup.png) |

| Ketik | Slide |
| --- | --- |
| ![Ketik tab — type with the native iPhone keyboard](assets/screenshots/ketik.png) | ![Slide tab — Keynote and PowerPoint controls](assets/screenshots/slide.png) |

| Debug — ping 9 ms | Debug — ping 74 ms |
| --- | --- |
| ![Debug tab — connection, ping 9 ms](assets/screenshots/debug-9ms.png) | ![Debug tab — connection, ping 74 ms](assets/screenshots/debug.png) |

## Platform compatibility

| Device | Role | Requirement |
| --- | --- | --- |
| iPhone | Remote (app) | iOS 16.0 or later |
| iPad | Remote (app) | iPadOS 16.0 or later, adaptive layout |
| Mac | Server | macOS with Python 3, pyobjc-framework-Quartz and pyobjc-framework-Cocoa; auto-starts after login via LaunchAgent |

## Installation

- **Latest version:** [RemoteKey v1.11.0](https://github.com/bangmujer/remotkey-ios/releases/tag/v1.11.0) — `remotekey-unsigned.ipa`
- **Rolling build:** [Latest build](https://github.com/bangmujer/remotkey-ios/releases/download/latest/remotekey-unsigned.ipa) — rebuilt from `main` on every push

The IPA is **unsigned**: sideload it with a tool of your choice (e.g. AltStore, Sideloadly) or build it yourself in Xcode — see [BUILDING.md](BUILDING.md).

## Build from source

```bash
brew install xcodegen
xcodegen generate
# open RemoteKey.xcodeproj in Xcode and build to your iPhone
```

Full instructions, the unsigned archive command, and CI details: [BUILDING.md](BUILDING.md).

## Limitations

- The server runs after login — RemoteKey **cannot unlock your Mac at the login screen**.
- With "Tetap jalan di latar belakang" turned off in Setup, iOS suspends the app's background sockets; turn it on and the app stays alive in the background with silent audio (personal sideloaded app, not on the App Store).
- An iPhone cannot act as a Bluetooth or USB HID keyboard — all input goes through the Mac server.
- Full list: [LIMITATIONS.md](LIMITATIONS.md).

## Privacy & Security

- Everything stays on your local network. No account, no cloud, no analytics.
- WiFi pairing uses a one-time 6-digit code; later connections use a stored token. USB tethering pairs automatically.
- The server injects real keyboard and mouse events — only run it on a Mac you own and trust.
- Details: [PRIVACY.md](PRIVACY.md).

## Documentation

| Doc | What it covers |
| --- | --- |
| [FEATURES.md](FEATURES.md) | Every feature, by category |
| [BUILDING.md](BUILDING.md) | Build the app and install the server |
| [PROTOCOL.md](PROTOCOL.md) | Wire protocol (TCP 8899, one JSON message per line) — in Indonesian |
| [LIMITATIONS.md](LIMITATIONS.md) | What RemoteKey cannot do, and known issues |
| [PRIVACY.md](PRIVACY.md) | Data, storage, and trust model |
| [CHANGELOG.md](CHANGELOG.md) | Version history, v1.0 → v1.11.0 |

## License & Credits

RemoteKey is built by [MJR (bangmujer)](https://github.com/bangmujer). © 2026 MJR.

> Note: this repository does not yet contain a LICENSE file. Until one is added, the code is © 2026 MJR, all rights reserved.
