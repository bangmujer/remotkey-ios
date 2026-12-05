# RemoteKey — Building

## Prerequisites

| What | Needed for |
| --- | --- |
| macOS with Xcode 16 | Building the iPhone app |
| [Homebrew](https://brew.sh) | Installing XcodeGen |
| iPhone running iOS 16.0 or later | Running the app |
| Python 3 on the Mac | Running the server (Homebrew Python works; the installer handles PEP 668) |

The app is built with XcodeGen — there is no hand-maintained `.xcodeproj` in the repo. XcodeGen generates (and overwrites) `Info.plist` on every run, so custom `Info.plist` keys live in `info.properties` in `project.yml`, never in a hand-written plist.

## Build the app

```bash
brew install xcodegen
xcodegen generate
```

Then open `RemoteKey.xcodeproj` in Xcode and build to your iPhone. The project is unsigned by design (`CODE_SIGNING_ALLOWED=NO`), so anyone can build it without a paid Apple Developer account.

### Build an unsigned IPA (same commands CI uses)

```bash
xcodebuild -project RemoteKey.xcodeproj -scheme RemoteKey -configuration Release \
  -sdk iphoneos -archivePath build/RemoteKey.xcarchive archive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""

mkdir -p build/ipa/Payload
cp -R build/RemoteKey.xcarchive/Products/Applications/*.app build/ipa/Payload/
(cd build/ipa && zip -qr remotekey-unsigned.ipa Payload)
```

## Continuous integration

`.github/workflows/build-ipa.yml` runs on every push to `main` (and on manual dispatch):

- Runner: `macos-15`; selects the latest installed Xcode, installs XcodeGen, generates the project, builds the unsigned archive, and packages the IPA.
- The IPA is uploaded as an artifact (`remotekey-ios-unsigned-ipa`, 30-day retention).
- **Versioned release:** the workflow reads `MARKETING_VERSION` from `project.yml`, creates tag `vX.Y.Z` (with generated release notes) if it does not exist yet, and uploads the IPA with `--clobber`.
- **Rolling release:** the same IPA is uploaded to the `latest` pre-release, so the install link always serves the newest build from `main`.
- **Concurrency:** one run per branch at a time (`cancel-in-progress: true`) — a new push cancels the older run, so only the latest commit's build completes.

## Install the server on the Mac

### One-line install (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/server/bootstrap.sh | bash
```

This downloads the four server files into `~/remote-keyboard/server` (overwriting any older copies) and runs `install.sh`, which:

1. Installs `pyobjc-framework-Quartz` (the server's only dependency) with the Mac's `python3`. If pip refuses a direct install (`externally-managed-environment`, PEP 668 on Homebrew Python), it retries with `--break-system-packages`.
2. Installs the LaunchAgent `com.remotekey.server` (`~/Library/LaunchAgents/`), which auto-starts the server after login and restarts it if it crashes (`RunAtLoad` + `KeepAlive`; log at `/tmp/remotekey.log`).
3. Waits for the background server to answer on port 8899, then prints the persistent 6-digit pairing code.

### Manual install (if you already have the repo)

```bash
cd server
bash install.sh
```

Or, without the installer:

```bash
cd server
pip3 install -r requirements.txt   # pyobjc-framework-Quartz (add --break-system-packages on Homebrew Python if pip refuses: PEP 668)
python3 -u remote_key_server.py
```

### Verify the server is running

```bash
grep 'PAIRING CODE' /tmp/remotekey.log   # the 6-digit code, if you need it again
lsof -nP -iTCP:8899 -sTCP:LISTEN         # the server listening on port 8899
```

On first launch the server prints a 6-digit pairing code and its `[izin]` Accessibility verdict. Enter the code once in the iPhone app; later connections use a stored token. To restart the server:

```bash
launchctl unload ~/Library/LaunchAgents/com.remotekey.server.plist
launchctl load   ~/Library/LaunchAgents/com.remotekey.server.plist
```

### Required macOS permissions

System Settings → Privacy & Security → **Accessibility** and **Input Monitoring** — allow the Terminal or Python interpreter running the server. Without these, macOS blocks all input injection. The Screen (Layar) tab additionally needs **Screen Recording** for the same process.

## Project layout

```
remotkey-ios/
  README.md / FEATURES.md / BUILDING.md / LIMITATIONS.md / PRIVACY.md
  CHANGELOG.md / PROTOCOL.md
  project.yml                     # XcodeGen project (version, bundle ID, Info.plist keys)
  .github/workflows/build-ipa.yml # CI: unsigned IPA + versioned & rolling releases
  server/
    remote_key_server.py          # macOS server (Quartz CGEvent, Bonjour, USB auto-pair)
    bootstrap.sh                  # one-line installer entry point
    install.sh                    # dependency + LaunchAgent installer
    requirements.txt              # pyobjc-framework-Quartz
    com.remotekey.server.plist    # auto-start after login
  ios/RemoteKey/
    RemoteKeyApp.swift            # entry point + keep screen awake
    Models.swift                  # transport modes + messages + keycodes
    TransportManager.swift        # Auto/WiFi/USB + pairing + TCP + heartbeat
    Design.swift                  # Liquid Glass styles + adaptive sizes
    ContentView.swift             # main UI: Remote/Setup + status pill + tab chips
    SetupView.swift               # Setup screen: all connection settings
    TrackpadView.swift            # trackpad gestures (incl. 3-finger + pinch)
    KeyboardView.swift            # full keyboard + sticky/hold modifiers
    ShortcutMenuView.swift        # Quick Shortcuts tab + power + app launcher
    CustomShortcuts.swift         # custom shortcut store + editor sheet
    SymbolsView.swift             # Symbols tab + full emoji browser
    EmojiData.swift               # complete Unicode 18.0 emoji list (3,963)
    ScreenView.swift              # Layar tab: Mac screenshot viewer
    PresentationView.swift        # Slide tab: presentation remote
    NativeTypeView.swift          # Ketik tab: native iPhone keyboard live typing
    TouchBarView.swift            # Touch Bar: Now Playing + media + lyrics
    DebugView.swift               # Debug tab: status, acks, server status, USB probe
    AboutView.swift               # About sheet: description, version, GitHub, credit
    Assets.xcassets/
      AppIcon.appiconset/         # app icon (full size set)
```

## Known build quirk

`CFBundleVersion` in every built IPA reads `1`, although `project.yml` sets `CURRENT_PROJECT_VERSION: 25`. Cosmetic only — the About sheet therefore shows "Build 1" while the version string (e.g. 1.6.6) is correct.
