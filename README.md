# RemoteKey — iPhone as a Mouse & Keyboard for macOS

RemoteKey turns an iPhone into a wireless mouse and full keyboard for a Mac over WiFi or a USB cable. It connects automatically on launch: no IP address to type, no pairing code after the first setup.

- **WiFi**: iPhone and Mac on the same network
- **USB**: Personal Hotspot over cable (the cable is used as a network link, not as a USB HID device — the Mac server injects the input)
- **Automatic**: tries the last known IP, the USB tether subnet `172.20.10.2`–`.4`, the manual WiFi IP, and Bonjour hosts in parallel; the first host to respond wins

The iPhone app has two screens: **Remote** (the controls) and **Setup** (all connection settings). Remote offers a trackpad (tap = left click, two-finger tap = right click, double tap = double click, two-finger drag = scroll, three-finger swipe = Mission Control / switch desktop, pinch = zoom), a full MacBook-style keyboard (F1–F12, Esc, arrows in an inverted-T, Delete, Fn key, Command and Option on both sides of Space, sticky or hold-to-apply Shift/Ctrl/Option/Command/Fn modifiers — hold ⌘ and tap V for a real Cmd+V; Fn+arrows = Home/End/PgUp/PgDn, Fn+Delete = forward delete, shortcut bar), a Quick Shortcuts tab (edit, text formatting, system, and navigation shortcuts, plus power controls, app launcher, and custom shortcuts), a Symbols tab with punctuation, currency symbols, quotes, and a complete emoji browser (3,963 emoji, Unicode 18.0), a Screen tab that shows a screenshot of the Mac display, a Slide tab for controlling presentations, and a Ketik tab for typing with the native iPhone keyboard (every keystroke is sent live to the Mac as you type). See `PROTOCOL.md` for the complete wire protocol (TCP port 8899, one JSON message per line, 6-digit pairing code + persistent token).

## 1. Server on the Mac

The server is a Python application that injects real keyboard and mouse events via Quartz (CGEvent). It runs as a user process and starts automatically after login via a LaunchAgent (and restarts itself if it crashes).

One-line install — downloads the server files from this repo and installs everything automatically (no need to clone the repo). Copy the command with the copy button at the top-right of the code block below, then paste it into the Mac Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/server/bootstrap.sh | bash
```

The installer handles Homebrew Python (PEP 668) automatically — if pip refuses a direct install (`externally-managed-environment`), it retries with `--break-system-packages`, so no manual flag is needed.

Or, if you already have the repo on the Mac:

```bash
cd server
bash install.sh
```

Both do the same: install pyobjc, set up the LaunchAgent auto-start, start the server, and open the Accessibility permission panel.

Manual install:

```bash
cd server
pip3 install -r requirements.txt   # pyobjc-framework-Quartz (add --break-system-packages on Homebrew Python if pip refuses: PEP 668)
python3 -u remote_key_server.py
```

On first launch, the server prints a 6-digit pairing code. Enter it once in the iPhone app; subsequent connections use a stored token automatically.

**Required permissions** (without these, macOS blocks all input injection):
System Settings > Privacy & Security > Accessibility and Input Monitoring — allow the Terminal or Python interpreter running the server.

**Auto-start after login** (optional): copy `server/com.remotekey.server.plist` to `~/Library/LaunchAgents/`, replace the username inside with the macOS username, then run:

```bash
launchctl load ~/Library/LaunchAgents/com.remotekey.server.plist
```

> Emoji typing needs the current server (`type_text` sends Unicode by UTF-16 length). If emoji arrive broken or half-formed, replace the server file on the Mac with the latest `server/remote_key_server.py` from this repo and restart it.

> The Screen tab (v1.6.0) needs **Screen Recording** permission for the Terminal / Python running the server: System Settings > Privacy & Security > Screen Recording. macOS asks for it on the first screenshot attempt; without it, screenshots come back black.

## 2. iPhone App

Build from source with XcodeGen (no manual Xcode project configuration required):

```bash
brew install xcodegen
xcodegen generate
```

Then open `RemoteKey.xcodeproj` in Xcode and build to an iPhone. Unsigned IPA builds are also produced automatically by the workflow in `.github/workflows/build-ipa.yml` on every push to `main` (see Releases).

In the app (plug-and-play: it connects automatically on launch; no need to tap Connect unless disconnected manually):

- **Remote** tab: a compact status pill (green = connected, orange = not connected; tap it to open Setup), media keys, Tempel (paste iPhone clipboard to the Mac) and Ambil (copy the Mac clipboard to the iPhone), then the Trackpad, Keyboard, Shortcut, Symbols, Layar, Slide, and Ketik tabs
- **Setup** tab: everything about the connection — transport mode (Automatic / WiFi / USB), manual WiFi IP, USB instructions, Connect/Disconnect, pairing code, discovered servers (Bonjour), and trackpad sensitivity
- WiFi mode: enter the Mac's LAN IP once and tap Save (or run `dns-sd -R RemoteKey _remotekey._tcp local 8899` on the Mac so the app discovers it via Bonjour)
- USB mode: enable Personal Hotspot on the iPhone, connect the cable, tap Trust if prompted — the app finds the Mac at `172.20.10.2` (or via Bonjour). Note: `172.20.10.1` is the iPhone itself on the hotspot network, not the Mac.
- If prompted for a pairing code, enter the code shown by the server and tap Pair

## 3. Features (v1.6.6)

- Liquid Glass design in the style of iOS 26 / macOS 26, with an adaptive layout for iPhone and iPad (taller keys on iPad, wider content on regular-width screens)
- Remote and Setup split (v1.5.0): the control screen stays short, with a compact connected-status pill; all connection settings live in Setup
- Tall trackpad (v1.5.1): 400 pt on iPhone portrait, 480 pt on iPad, 280 pt on iPhone landscape — with a visible cursor, click buttons, and adjustable sensitivity (0.5x–2.0x)
- Symbols tab (v1.5.3): punctuation, currency, quotes, and other symbols typed directly as Unicode text, plus a complete emoji browser (v1.5.4) — 3,963 emoji from Unicode 18.0, with a horizontal category slider (Smileys, People, Animals, Food, Travel, Activities, Objects, Symbols, Flags), subgroup sections, and a Recently Used row
- Screen tab (v1.6.0): see a screenshot of the Mac display on the iPhone (still image, tap Refresh for a new one; the server downscales it to max 1200px so it loads fast; needs Screen Recording permission on the Mac)
- Three-finger trackpad gestures (v1.6.0): swipe up = Mission Control, swipe left/right = switch desktop, swipe down = App Exposé; pinch = zoom (Cmd + / Cmd -)
- Mac power controls (v1.6.0): Lock, Sleep, Restart, and Shut Down from the Shortcut tab (Restart and Shut Down ask for confirmation first)
- App launcher (v1.6.0): one-tap tiles to open Safari, Finder, Terminal, Notes, Music, Mail, Calendar, Photos, Messages, and System Settings on the Mac
- Clipboard both ways (v1.6.0): Tempel pastes the iPhone clipboard to the Mac, Ambil copies the Mac clipboard to the iPhone
- Presentation mode (v1.6.0): big Previous / Next slide buttons plus Black Screen (B), White Screen (W), Start (F5, PowerPoint), and End (Esc) for Keynote and PowerPoint
- Custom shortcuts (v1.6.0): record your own key combinations as tiles in the Shortcut tab (pick a name, modifiers, and one key); saved on the iPhone, deletable in Edit mode
- Ketik tab (v1.6.2): type with the native iPhone keyboard — every keystroke is sent live to the Mac as you type (backspace deletes there too); autocorrect and auto-capitalization are off so what you see is what the Mac gets; Enter and Clear buttons included
- USB mode fixed (v1.6.4): the app used to try `172.20.10.1`, which is the iPhone itself on the hotspot network — the Mac is at `172.20.10.2` (or `.3`/`.4`). The app now scans the tether subnet plus Bonjour hosts, so USB mode actually finds the server
- Stable connection (v1.6.4): the app sends a heartbeat ping every 15 seconds (the server answers `pong`) so routers don't drop the idle socket, and incoming data is now decoded safely even when a message is split across packets
- Scroll from anywhere (v1.6.5): tiles in the Shortcut tab no longer swallow the scroll gesture — dragging from a tile scrolls the page just like dragging from an empty area (the old press highlight used a drag gesture that claimed every touch)
- Debug tab (v1.6.6): a dedicated tab that shows whether the problem is the network or the Mac — connection + ping latency, messages sent vs acks received, the server's own status (Accessibility granted or not, uptime, message counters), a one-tap "type tes" end-to-end test, a USB subnet probe (172.20.10.2/.3/.4), and a timestamped message log. The server now also prints its Accessibility verdict at startup and answers every key/text/click with an ack
- iOS-style keyboard: pressed keys pop up enlarged with haptic feedback; modifier lock state is clearly indicated; Shift / Caps Lock switches letter keys between lowercase and uppercase (and symbols to their shifted form), like the iOS system keyboard; hold a modifier with one finger and tap keys with another for real shortcuts (Cmd+V, Cmd+C, Cmd+A, …) — tap once for one key only, tap twice to lock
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
remotkey-ios/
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
    Design.swift                # Liquid Glass styles + adaptive sizes
    ContentView.swift           # main UI: Remote/Setup + status pill
    SetupView.swift             # Setup screen: all connection settings
    TrackpadView.swift          # trackpad gestures (incl. 3-finger + pinch)
    KeyboardView.swift          # full keyboard + sticky modifiers
    ShortcutMenuView.swift      # Quick Shortcuts tab + Mac + Apps + custom
    CustomShortcuts.swift       # custom shortcut store + editor sheet
    SymbolsView.swift           # Symbols tab + full emoji browser
    EmojiData.swift             # complete Unicode 18.0 emoji list (3,963)
    ScreenView.swift            # Layar tab: Mac screenshot viewer
    PresentationView.swift      # Slide tab: presentation remote
    NativeTypeView.swift        # Ketik tab: native iPhone keyboard live typing
    TouchBarView.swift          # Touch Bar: Now Playing + media + lyrics
    AboutView.swift             # About sheet: description, version, GitHub, credit
    Assets.xcassets/
      AppIcon.appiconset/       # app icon
```

© 2026 MJR — All rights reserved.
