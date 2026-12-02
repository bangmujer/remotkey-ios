# RemoteKey — iPhone as a Mouse & Keyboard for macOS

RemoteKey turns an iPhone into a wireless mouse and full keyboard for a Mac over WiFi or a USB cable. It connects automatically on launch: no IP address to type, no pairing code after the first setup.

- **WiFi**: iPhone and Mac on the same network
- **USB**: Personal Hotspot over cable (the cable is used as a network link, not as a USB HID device — the Mac server injects the input)
- **Automatic**: tries the last known IP, the USB gateway `172.20.10.1`, the manual WiFi IP, and Bonjour hosts in parallel; the first host to respond wins

The iPhone app includes a trackpad (tap = left click, two-finger tap = right click, double tap = double click, two-finger drag = scroll), a full MacBook-style keyboard (F1–F12, Esc, arrows in an inverted-T, Delete, Fn key, Command and Option on both sides of Space, sticky or hold-to-apply Shift/Ctrl/Option/Command/Fn modifiers — hold ⌘ and tap V for a real Cmd+V; Fn+arrows = Home/End/PgUp/PgDn, Fn+Delete = forward delete, shortcut bar), and a Quick Shortcuts tab (edit, text formatting, system, and navigation shortcuts). See `PROTOCOL.md` for the complete wire protocol (TCP port 8899, one JSON message per line, 6-digit pairing code + persistent token).

## 1. Server on the Mac

The server is a Python application that injects real keyboard and mouse events via Quartz (CGEvent). It runs as a user process and starts automatically after login via a LaunchAgent.

Quick install (configures auto-start and opens the permission panels):

```bash
cd server
bash install.sh
```

Manual install:

```bash
cd server
pip3 install -r requirements.txt   # pyobjc-framework-Quartz
python3 -u remote_key_server.py
```

On first launch, the server prints a 6-digit pairing code. Enter it once in the iPhone app; subsequent connections use a stored token automatically.

**Required permissions** (without these, macOS blocks all input injection):
System Settings > Privacy & Security > Accessibility and Input Monitoring — allow the Terminal or Python interpreter running the server.

**Auto-start after login** (optional): copy `server/com.remotekey.server.plist` to `~/Library/LaunchAgents/`, replace the username inside with the macOS username, then run:

```bash
launchctl load ~/Library/LaunchAgents/com.remotekey.server.plist
```

## 2. iPhone App

Build from source with XcodeGen (no manual Xcode project configuration required):

```bash
brew install xcodegen
xcodegen generate
```

Then open `RemoteKey.xcodeproj` in Xcode and build to an iPhone. Unsigned IPA builds are also produced automatically by the GitHub Actions workflow in `.github/workflows/build-ipa.yml` on every push to `main` (see Releases).

In the app (plug-and-play: it connects automatically on launch; no need to tap Connect unless disconnected manually):

1. Select a transport: **Automatic / WiFi / USB** — Automatic is the default and tries all paths in parallel
2. WiFi mode: enter the Mac's LAN IP once and tap Save (or run `dns-sd -R RemoteKey _remotekey._tcp local 8899` on the Mac so the app discovers it via Bonjour)
3. USB mode: enable Personal Hotspot on the iPhone, connect the cable, tap Trust if prompted — the app connects to `172.20.10.1:8899`
4. If prompted for a pairing code, enter the code shown by the server and tap Pair
5. Switch between the Trackpad, Keyboard, and Shortcut tabs

## 3. Features (v1.1)

- iOS-style keyboard: pressed keys pop up enlarged with haptic feedback; modifier lock state is clearly indicated; Shift / Caps Lock switches letter keys between lowercase and uppercase (and symbols to their shifted form), like the iOS system keyboard; hold a modifier with one finger and tap keys with another for real shortcuts (Cmd+V, Cmd+C, Cmd+A, …) — tap once for one key only, tap twice to lock
- Connection status card with active transport and host
- Automatic server discovery (Bonjour) with a tappable server list
- Trackpad with a visible cursor, click buttons, and adjustable sensitivity (0.5x–2.0x)
- Media keys (volume, mute, play/pause) and paste from the iPhone clipboard
- Quick Shortcuts tab: 66 shortcuts — edit, text formatting, system, navigation, app & window, and browser & file
- Shortcut bar under the keyboard: Copy, Paste, Cut, Undo, Cmd Tab, Spotlight, Force Quit (Cmd+Opt+Esc opens the Force Quit window — pick the frozen app and press Enter)
- Touch Bar (v1.2, sources extended in v1.3): a MacBook Pro-style strip above the keyboard showing what is currently playing — Music app, Spotify, YouTube / YouTube Music in Safari or Chrome, mpv, QuickTime — with media transport and brightness controls, a lyrics panel (lyrics from the Music app), and live film subtitles (mpv only, requires `--input-ipc-server=/tmp/mpvsocket`)

## 4. Limitations

- The server runs after login (LaunchAgent). This app **cannot unlock the Mac at the login screen** — the first login still requires a physical USB keyboard, or an Accessibility Keyboard enabled beforehand.
- The iPhone must stay in the foreground with the screen on while in use; iOS suspends background sockets when the phone locks for an extended period.
- An iPhone cannot act as a Bluetooth or USB HID keyboard. All paths (WiFi and USB) go through this server.
- Do not run the server on a public WiFi network without pairing.

## Structure

```
iphone-remote-keyboard/
  README.md
  PROTOCOL.md
  server/
    remote_key_server.py        # macOS server (Quartz CGEvent, Bonjour, USB auto-pair)
    install.sh                  # one-click installer
    requirements.txt
    com.remotekey.server.plist  # auto-start after login
  ios/RemoteKey/
    RemoteKeyApp.swift          # entry point + keep screen awake
    Models.swift                # transport modes + messages + keycodes
    TransportManager.swift      # Auto/WiFi/USB + pairing + TCP
    TrackpadView.swift          # trackpad gestures
    KeyboardView.swift          # full keyboard + sticky modifiers
    ShortcutMenuView.swift      # Quick Shortcuts tab
    TouchBarView.swift          # Touch Bar: Now Playing + media + lyrics
    ContentView.swift           # main UI + transport picker
    AboutView.swift             # About sheet: description, version, GitHub, credit
    Assets.xcassets/
      AppIcon.appiconset/       # app icon
```

© 2026 MJR — All rights reserved.
