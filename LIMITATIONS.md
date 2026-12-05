# RemoteKey — Limitations

Honest limits of what RemoteKey can and cannot do. If a limit below surprises you, it is a platform or design limit, not a bug to report.

## Cannot unlock the Mac

- The server is a LaunchAgent: it starts **after login**. RemoteKey **cannot unlock your Mac at the login screen** — the first login still needs a physical USB keyboard, or an Accessibility Keyboard enabled beforehand.
- The Mac must be awake and logged in. If the Mac is asleep or at the login window, the iPhone cannot wake it or type the password.

## The iPhone must stay in the foreground

- The app must stay open with the screen on while in use. iOS suspends background sockets when the phone locks for an extended period, so a locked iPhone will drop the connection.
- This is an iOS platform limit, not something the app can work around.

## No Bluetooth or USB HID

- An iPhone cannot act as a Bluetooth or USB HID keyboard — Apple does not expose that capability to apps. **All paths (WiFi and USB) go through the Mac server**, which injects input via macOS Quartz (`CGEvent`).
- In USB mode the cable is a network link (Personal Hotspot tethering), not a keyboard cable.

## Permissions are mandatory

- **Accessibility + Input Monitoring** (System Settings → Privacy & Security) for the Terminal or Python interpreter running the server. Without these, macOS blocks all input injection — the app will connect, but nothing will type or click. The Debug tab shows this as Accessibility: BELUM.
- **Screen Recording** for the same process is required for the Layar (Screen) tab. Without it, screenshots come back black. macOS asks for it on the first screenshot attempt.

## Network

- **WiFi mode:** iPhone and Mac must be on the same network (same WiFi / LAN). The first WiFi connection needs the 6-digit pairing code; do not run the server on a public WiFi network without pairing.
- **USB mode:** needs Personal Hotspot turned on and a **data** cable — a charge-only cable will not work. The app scans `172.20.10.2`, `.3`, and `.4` for the Mac. Note: `172.20.10.1` is the iPhone itself on the hotspot network, not the Mac.
- The server listens on TCP port **8899** on all interfaces (`0.0.0.0:8899`).

## Touch Bar source limits

- **YouTube / YouTube Music:** the app reads the video title from the front Safari/Chrome tab. Whether the video is playing or paused cannot be detected from the title.
- **Spotify:** no lyrics — Spotify exposes no lyrics API on the Mac. Play the same song in the Music app to see lyrics here.
- **Musixmatch:** cannot be a lyrics source — it exposes no API the server can use.
- **Lyrics** come from the Music app only.
- **Live film subtitles** come from mpv only, and only when mpv is launched with `--input-ipc-server=/tmp/mpvsocket`.
- **Emoji typing** needs the current server (`type_text` sends Unicode by UTF-16 length). If emoji arrive broken or half-formed, update `server/remote_key_server.py` on the Mac to the latest version from this repo and restart the server.

## Known issues

- `CFBundleVersion` in every built IPA reads `1`, although `project.yml` sets `CURRENT_PROJECT_VERSION: 25`. Cosmetic only — the About sheet shows "Build 1" while the version string (e.g. 1.6.6) is correct.
