# RemoteKey — Privacy & Security

## Local only

- Everything stays on your local network. There is **no account, no cloud service, and no analytics** — the app and the server contain no analytics, telemetry, or crash-reporting code.
- The iPhone talks directly to the Mac over your WiFi/LAN or over the USB tethering link. No data leaves your local network.
- The server advertises itself on the local network via Bonjour as `RemoteKey` (`_remotekey._tcp`, port 8899) so the app can discover it. The service name is visible to other devices on the same network.

## Pairing model

- **WiFi:** the first connection needs a 6-digit pairing code printed by the server. The code is persistent (stored in `~/.remote-key-pair-code` on the Mac) until the first successful pairing. Later connections use a stored token automatically — no code needed again.
- **USB:** tethering connections pair automatically. The tether subnet (`172.20.10.x`) is trusted because it only exists while the iPhone is physically cabled to the Mac.
- **Do not run the server on a public WiFi network without pairing.** Anyone on the same network who can reach port 8899 and guess or observe the pairing flow could connect.

## What is stored, and where

| What | Where | Notes |
| --- | --- | --- |
| Pairing code | Mac: `~/.remote-key-pair-code` | 6 digits, persistent until first pairing |
| Pairing token (server side) | Mac: `~/.remote-key-token` | Checked on every connection |
| Pairing token (app side) | iPhone: `UserDefaults` key `remotekey.token` | Stored in the app's UserDefaults, **not** in the iOS Keychain |
| Custom shortcuts | iPhone: `UserDefaults` key `remotekey.customShortcuts` | JSON, on-device only |
| Recent emoji | iPhone: `UserDefaults` key `recentEmoji` | On-device only |
| Server log | Mac: `/tmp/remotekey.log` | Startup verdict, connections, per-message log lines |

## What the server can do

The server is powerful by design — only install it on a Mac you own and trust:

- **Full input injection** via macOS Quartz (`CGEvent`): any key, mouse move, click, and scroll, exactly as if typed on a physical keyboard.
- **Screen capture** via `screencapture` for the Layar tab (only when you open that tab, and only with Screen Recording permission granted).
- **Clipboard read** via `pbpaste` when you tap Ambil (Grab).
- **App launching** limited to a 15-app allowlist (Safari, Finder, Terminal, Notes, Music, Mail, Calendar, Photos, Messages, FaceTime, System Settings, Preview, TextEdit, Calculator, Maps).
- **Power actions** (lock, sleep, restart, shut down) only when you tap them in the app — restart and shut down ask for confirmation first.

## Revoking a paired phone

- On the Mac, delete `~/.remote-key-token` — the server will no longer accept that phone's token.
- On the iPhone, reinstall the app to drop its stored token (`UserDefaults` is removed with the app).

## Permissions the server needs (and why)

- **Accessibility + Input Monitoring:** macOS requires these for any process that posts synthetic keyboard/mouse events. Without them, injection is silently blocked.
- **Screen Recording:** only for the Layar tab's screenshots.
