# RemoteKey — Features

Every feature below is implemented in the code in this repository (current version: **v1.8.1**). The app has two screens — **Remote** (the controls) and **Setup** (all connection settings) — and eight control tabs: Trackpad, Keyboard, Shortcut, Simbol, Layar, Slide, Ketik, Debug.

## Connectivity

- **Automatic mode (default).** On launch the app tries, in parallel, the last IP that worked, the USB tether subnet (`172.20.10.2`–`.4`), the manual WiFi IP, and Bonjour hosts — the first host to respond wins. No IP to type, no Connect button to tap unless you disconnected manually.
- **WiFi mode.** iPhone and Mac on the same network. Enter the Mac's LAN IP once, or let the app discover it via Bonjour (`_remotekey._tcp`, port 8899).
- **USB mode.** Personal Hotspot over a data cable. The cable is a network link, not a USB HID device — the Mac server still injects the input. The app scans `172.20.10.2`, `.3`, and `.4` plus Bonjour hosts. (`172.20.10.1` is the iPhone itself on the hotspot network, not the Mac.)
- **Pairing.** First WiFi connection needs the 6-digit pairing code printed by the server; later connections use a stored token automatically. USB tethering pairs automatically (the tether subnet is trusted). Since v1.8.3 the pairing screen no longer drops while typing the code: the app stays silent (no `text_focus` poll, no heartbeat) until paired, and the server ignores stray messages from unpaired clients instead of closing the connection — re-run the server one-liner on the Mac after updating the app.
- **Stable connection.** A heartbeat ping every 15 seconds (the server answers `pong`) keeps the socket alive through routers and access points, and incoming data is decoded safely even when a message is split across TCP packets.
- **Setup screen.** Transport mode (Automatic / WiFi / USB), manual WiFi IP, USB instructions, Connect/Disconnect, pairing code entry, discovered servers (Bonjour), and trackpad sensitivity (0.5×–2.0×).
- **Status pill.** A compact pill on the Remote screen shows the connection state (green = connected, orange = not connected); tap it to open Setup.

## Trackpad

- On-screen trackpad with a visible cursor and click buttons. Tap = left click, two-finger tap = right click, double tap = double click, two-finger drag = scroll.
- **Three-finger gestures:** swipe up = Mission Control, swipe left/right = switch desktop, swipe down = App Exposé.
- **Pinch to zoom:** Cmd + / Cmd −.
- **Sizes:** 400 pt on iPhone portrait, 480 pt on iPad, 280 pt on iPhone landscape, with adjustable sensitivity (0.5×–2.0×).

## Keyboard

- Full MacBook-style keyboard: F1–F12, Esc, inverted-T arrow keys, Delete, Fn key, Cmd and Option on both sides of Space.
- **Fn combinations:** Fn + arrows = Home / End / Page Up / Page Down; Fn + Delete = forward delete.
- **Modifiers:** Shift / Ctrl / Option / Cmd / Fn are sticky (tap once = applies to the next key, tap twice = lock) or hold-to-apply (hold a modifier with one finger and tap keys with another for a real shortcut, e.g. Cmd+V).
- **iOS-style feedback:** pressed keys pop up enlarged with haptic feedback; modifier lock state is clearly indicated; Shift / Caps Lock switches letter keys between lowercase and uppercase (and symbols to their shifted form).
- **Shortcut bar under the keyboard:** Copy, Paste, Cut, Undo, Cmd Tab, Spotlight, Force Quit (Cmd+Opt+Esc opens the Force Quit window).

## RemoteKey keyboard (type to the Mac from any app)

- **Custom iOS keyboard** (`RemoteKeyKeyboard` extension): enable in Settings → General → Keyboard → Keyboards → Add New Keyboard → RemoteKey, then turn on **Allow Full Access** (required — without it iOS blocks the keyboard's network access entirely). In any app (Facebook, Threads, Notes, …) tap the globe key to switch to it and type — keystrokes go straight to the Mac, not into the local field.
- **The system keyboard stays local-only:** typing with Apple's keyboard in Facebook never reaches the Mac. Only the RemoteKey keyboard sends to the Mac.
- **Status pill + preview:** the keyboard shows the Mac state live (green = Mac in a text field, orange = not in a text field, gray = checking, red = no saved server / Full Access off). Since v1.9.1 the status line is the very bottom row of the keyboard, centered (dot + text in the middle) — it used to sit above the suggestion bar. The sent-text preview that used to echo what was just typed in the corner is removed (folded into v1.9.1): the text is already visible in the app's field (iPhone mode) or on the Mac screen (Mac mode). Since v1.9.2 the accessory-row globe is gone (the keyboard's own globe duplicated the system dock globe below every keyboard); switching keyboards still works via that system globe. iOS 27-style layout: suggestion bar (current word + two Indonesian completions), letters page, 123 numbers page, #+= symbols page, one-shot shift + double-tap caps lock, key popups, backspace (tap + hold-to-repeat), space, return, dismiss in the bottom row (the globe key was removed in v1.9.2 — it duplicated the system dock globe). Since v1.9.2 the keys are accurate like the system keyboard: each key's touch area extends 3pt past its visible frame (`KeyButton`), so a tap landing in the 4pt gap between keys (6pt between rows), or a finger drifting into a gap on release, still hits the nearer key instead of entering nothing. Since v1.9.3 every key is a fixed height — Normal 42pt (the iOS standard), Tinggi 46, Extra 50 — and the keyboard's total height is measured from the content, so the keys stay finger-sized like the system keyboard no matter how many rows are showing (number row, translate, emoji, nav page); the Setup picker now chooses the key size, and v1.9.1's total-height values (320/360/400) migrate automatically. Since v1.8.4 the extension no longer crashes on load: the suggestion bar's equal-width constraint between the buttons is removed entirely — the three buttons share the bar's width through the stack's `.fillEqually` distribution (the v1.8.3 attempt to activate that constraint earlier, before the buttons joined the stack, did NOT work; the v1.8.3 IPA still aborted with the same `mutuallyExclusiveConstraints` exception, proven by symbolicating its binary). Since v1.9.0 the keyboard is also a daily-driver iPhone keyboard: a dedicated **Mac / iPhone** key in the accessory row toggles the input mode (persisted in the App Group) — in iPhone mode every key types into the iPhone's own text field via `textDocumentProxy` (letters, space, backspace, return, arrows, emoji, suggestions read from the local field, snippets, auto-capitalization, spacebar-swipe cursor, copy/paste/undo, translate becomes "Sisipkan"), so it works as a normal keyboard with no Mac around; the two-finger trackpad pan stays Mac-only. Since v1.9.1 the system globe row below the keyboard is gone (`needsInputModeSwitchKey = false` — the keyboard's own globe still switches keyboards), and the keyboard height was adjustable from Setup (Normal 320 / Tinggi 360 / Extra 400pt, persisted in the App Group; emoji +40pt, translate +70pt on top). Since v1.9.3 the picker chooses the KEY height instead (Normal 42pt / Tinggi 46 / Extra 50, iOS standard 42) and the total height follows the content; v1.9.1's values migrate automatically. Since v1.9.4 the keyboard keeps searching until it connects: the USB subnet scan retries every 3 seconds while the keyboard is open, an unreachable saved host falls back to the USB scan, the status pill shows "Mencari Mac via USB…" while searching, and connection callbacks are identity-guarded so a stale attempt can no longer kill the current one (the cause of the keyboard sitting on the red no-server status while the app was connected over the same cable).
- **Full emoji picker (v1.6.19):** tap the smiley key for the emoji picker — the same 3,963-emoji Unicode 18.0 dataset as the app's Emoji tab, with search ("Cari Emoji", Indonesian keywords), a grid grouped by category, recents, and a category bar. Tap an emoji and it goes straight to the Mac; the text-field filter applies to emoji too. No microphone/dictation button — keyboard extensions cannot access the microphone, Apple's rule.
- **Same text-field filter:** the keyboard polls `text_focus` every 2s over its own connection and only sends while the Mac is in an editable text field; otherwise keys are dropped. Blocked typing is dropped, not held (v1.6.18 revision of v1.6.17): the moment the Mac is in a text field, new typing appears directly.
- **USB fallback (v1.6.20):** if the App Group did not survive sideload signing (the keyboard says no server is saved even though the app is connected), the keyboard scans the USB tether subnet (`172.20.10.2/.3/.4`) by itself and the server trusts any hello from that subnet — cable = trust, no token needed. With the cable plugged in, the keyboard connects on its own. Over WiFi it still needs the App Group.
- **Navigation page (v1.6.21):** tap the ←→ key in the accessory row for a fourth page — Esc, Tab, a **Mac** key that pastes the Mac clipboard, Cmd shortcuts (↩ Undo, ⧉ Copy, ⎘ Paste; long-press ⧉ = Select All, releasing copies the selection), and inverted-T arrow keys. Tap ←→ again (or ABC) to return to the previous page.
- **Spacebar cursor (v1.6.21):** swipe left/right on the space bar to move the Mac text cursor (Gboard-style, ~28pt per arrow key); a swipe never inserts a space.
- **Long-press accents (v1.6.21):** hold a letter for accented variants (a → à á â ã ä å, …) or hold "." for domain suffixes (.com, .net, .id, .co.id).
- **Haptics + number row + auto-cap (v1.6.21):** a light vibration on every key press; a "123" toggle in the accessory row adds a digit row above the letters (remembered across launches); the first letter after ". " auto-capitalizes.
- **Two-finger trackpad (v1.6.22):** swipe with two fingers anywhere on the keyboard to move the Mac mouse cursor (×1.5) — the mouse works anywhere, not just in text fields.
- **Snippets (v1.6.22):** type an abbreviation and hit space to expand it to full text (default example: `ttd` → "Hormat saya, Ruslim"). Add, edit, and delete snippets in Setup → Keyboard — Saran & Snippet (stored in the App Group, so the keyboard sees them).
- **English suggestions (v1.6.22):** the suggestion bar can complete English words from a built-in ~200-word list — pick Indonesia/English in Setup (applies when the keyboard is next opened).
- **Emoji skin tones (v1.6.22):** long-press a person/hand emoji in the picker to choose one of the five skin tones; the toned emoji is sent and saved in recents.
- **Click sounds + word delete (v1.6.22):** every key plays the iOS keyboard click (root view adopts `UIInputViewAudioFeedback`, so it follows the system Keyboard Feedback › Sound setting and needs Allow Full Access); holding Backspace ~1s switches from letter-by-letter to whole-word deletion (Option+Backspace), like the iOS keyboard.
- **How it connects:** the extension runs in its own process with its own TCP connection; the app shares the pairing token + last connected host with it via the App Group `group.com.bangmujer.remotekey`. If the Mac's IP changed since the app last connected, open the app once to refresh the saved host.

## Quick Shortcuts

- **66 shortcut tiles** in six sections: Edit, Text Formatting, System, App & Window, Browser & File, Navigation.
- **Mac power controls:** Lock, Sleep, Restart, Shut Down (Restart and Shut Down ask for confirmation first).
- **App launcher:** one-tap tiles to open 15 Mac apps — Safari, Finder, Terminal, Notes, Music, Mail, Calendar, Photos, Messages, FaceTime, System Settings, Preview, TextEdit, Calculator, Maps. Tapping a tile also reopens the app's window when it is already running (Dock-click behavior): a running app with closed or minimized windows gets a window back instead of just switching to it.
- **Kill App:** one tap force-quits the frontmost Mac app (SIGKILL, like the Force Quit window), with a confirmation alert first. The server finds the frontmost app itself — the client never sends a process name — and system processes (loginwindow, WindowServer, Dock, SystemUIServer) can never be killed.
- **Confirmation keys:** Enter and Esc tiles on the Shortcut tab — after any shortcut that pops a macOS confirmation dialog (e.g. Empty Trash), tap Enter to confirm or Esc to cancel without leaving the tab.
- **Custom shortcuts:** record your own key combinations as tiles (pick a name, modifiers, and one key). Saved on the iPhone, deletable in Edit mode.
- **Media keys:** volume, mute, play/pause.

## Symbols & Emoji

- **Symbols tab:** punctuation, currency symbols, quotes, and other symbols typed directly as Unicode text.
- **Emoji browser:** 3,963 fully-qualified emoji from Unicode 18.0, in 9 groups and 98 subgroups with Indonesian labels, a horizontal category slider, subgroup sections, and a Recently Used row.

## Screen (Layar)

- Shows a screenshot of the Mac display on the iPhone (still image; tap Refresh for a new one). Tap the screenshot to click the Mac at that point — tapping also brings up the iPhone keyboard right there, so you can type into the field you just tapped (e.g. Chrome's URL bar) without switching tabs; a "Selesai" button above the keyboard dismisses it. Drag to move the cursor (a small cursor arrow is drawn live on the screenshot at your finger while dragging), two-finger tap to right-click, two-finger drag to scroll the Mac screen content; the picture refreshes automatically after each tap/drag. The server downscales it to a maximum of 1200 px so it loads fast. Since v1.8.2 the screenshot includes the Mac's real mouse cursor (`screencapture -C`), and two-finger drag scrolling works (the server was passing the wrong constant as the scroll-wheel unit, and on the trackpad the pinch recogniser was swallowing the two-finger pan). Zoom: pinch 1–4×, double-tap to toggle 2×, or the − / + buttons under the picture (tap the % to reset); while zoomed, a one-finger drag pans the picture instead of moving the cursor. The ⛶ button opens the screen fullscreen (portrait or landscape) with floating keyboard and close buttons; all gestures work the same there.
- Requires **Screen Recording** permission for the Terminal / Python running the server — without it, screenshots come back black (see [LIMITATIONS.md](LIMITATIONS.md)).

## Presentation (Slide)

- Big Previous / Next slide buttons, plus Black Screen (B), White Screen (W), Start (F5, PowerPoint), and End (Esc). Works with Keynote and PowerPoint.

## Ketik (Type)

- Type with the native iPhone keyboard — every keystroke is sent live to the Mac as you type (backspace deletes there too). Autocorrect and auto-capitalization are off, so what you see is what the Mac gets. Enter and Clear buttons included.
- **Filter kolom teks (v1.6.17):** the app only types into the Mac when the Mac is actually focused in an editable text field (checked by the server via the Accessibility API, polled every 2s). A pill in Ketik and Layar shows the live state ("Notes — kolom teks" vs "Finder — bukan kolom teks, ketikan ditahan"). While the Mac is elsewhere, typing is held — it stays in the iPhone field and flushes on the next keystroke after the Mac enters a text field. Backspace, Enter, and Tempel are held too; shortcuts, the virtual keyboard, and clicks are not gated. If the check cannot be determined, typing is allowed as before (fail-open).

## Touch Bar

- A MacBook Pro-style strip above the keyboard showing what is currently playing — **Music app, Spotify, YouTube / YouTube Music** (in Safari or Chrome), **mpv**, **QuickTime** — with media transport and screen-brightness controls.
- **Lyrics panel:** lyrics from the Music app only.
- **Live film subtitles:** mpv only, and only when mpv is launched with `--input-ipc-server=/tmp/mpvsocket`.
- Known source limits: YouTube's pause state cannot be detected from the tab title; Spotify provides no lyrics; Musixmatch cannot be a lyrics source. See [LIMITATIONS.md](LIMITATIONS.md).

## Clipboard

- **Tempel (Paste):** sends the iPhone clipboard to the Mac as typed text.
- **Ambil (Grab):** copies the Mac clipboard to the iPhone.
- **Salin otomatis (Auto-sync, v1.6.14):** a toggle in Setup — once on, every copy on the Mac lands in the iPhone clipboard by itself (long-press → Paste in any iOS app), no Ambil tap needed. Off by default.
- **Salin otomatis ke Mac (Auto-sync, v1.6.15):** a second toggle in Setup — once on, every copy on the iPhone lands on the Mac clipboard by itself (just ⌘V on the Mac), no Tempel tap needed. iOS rule: RemoteKey must be open when you copy, or opened right after — a closed app cannot watch the clipboard. Off by default.
- **Kirim File / Ambil File (manual file & photo clipboard, v1.10.0):** copy a file/photo in Files/Photos, tap **Kirim File** in the Remote tab, then ⌘V on the Mac (Finder pastes the file, chat/document apps paste the picture); copy a file in Finder (or an image in any Mac app), tap **Ambil File**, then long-press → Paste on the iPhone. Deliberately manual — the user chose buttons over auto-sync for files so a huge copy never floods the socket. Chunked transfer (192 KB per line, paced), SHA-256 verified, 100 MB cap per file, multi-file copies as one batch. Files land in `~/Downloads/RemoteKey/` on the Mac and Application Support/RemoteKeyInbox on the iPhone (pruned after a week). Server update required (re-run the install one-liner once).
- **Tetap jalan di latar belakang (Background keep-alive, v1.6.16):** a toggle in Setup — once on, the app stays alive in the background with silent audio (a 1-second silent WAV looped at volume 0), so the connection stays up and clipboard sync keeps working while other apps are in use. Costs battery; iOS can still kill the app under memory pressure — a periodic background refresh (~15 min earliest, system-decided) re-arms the keep-alive and syncs any missed copy. Silent-audio keep-alive would be rejected in App Store review; it is acceptable here because RemoteKey is sideloaded for personal use only, not distributed on the App Store. Off by default.
- Emoji pasting needs the current server — `type_text` sends Unicode by UTF-16 length, so astral-plane emoji arrive intact.

## Web control via VPS relay (v1.11.0, live stream v1.12.0)

- **Relay terpisah:** folder `/opt/remotekey-relay`, service systemd `remotekey-relay`, path `/rk/` di domain pemilik — tidak menyentuh CamMonitor (`/cam`). Deploy satu perintah dari `relay/deploy.sh` (idempotent; password web + token Mac dibuat otomatis, hash saja yang disimpan).
- **Belum login = read-only:** hanya lihat layar Mac. Sejak v1.12.0 layarnya **live realtime** (stream frame in-process `CGDisplayCreateImage`, maks 10 fps, frame identik di-skip, badge LIVE fps di halaman; stream hanya jalan selama ada penonton). Tombol **⛶ Fullscreen** (v1.12.1): layar penuh + auto-landscape — Android/desktop pakai Fullscreen API + kunci orientasi, iPhone Safari pakai mode manual putar 90° saat portrait; klik tetap akurat (letterbox + rotasi diperhitungkan). Pesan kontrol dari pengunjung belum login dibuang **di relay**, bukan cuma disembunyikan di halaman. Clipboard/file/ack hanya dikirim ke yang sudah login; screenshot satu-satunya broadcast.
- **Login = kontrol penuh:** trackpad (geser/tap/klik kanan/scroll), klik langsung di gambar layar, keyboard capture (keycode Mac asli + modifier), tombol shortcut/media, kirim teks, ambil/set clipboard Mac. Login dibatasi 5x gagal/15 menit per IP, sesi 12 jam, ganti password dari halaman.
- **Mac dial-out:** server Mac menyambung keluar ke relay (WSS) dan menjembatani relay ke soket protokol lokalnya (127.0.0.1:8899) — tanpa port forwarding, NAT/mesh WiFi tidak masalah, semua fitur server langsung berlaku. Config `~/.remote-key-relay.json` di Mac; tanpa file itu relay nonaktif. App iPhone tidak berubah di rilis ini.

## Debug

- A dedicated tab that shows whether a problem is the network or the Mac: connection status, ping latency (from `pong`), messages sent vs acks received, last ack, and the server's own status (Accessibility granted or not, uptime, message/key/text/click/mouse counters, connected clients, last message).
- Buttons: **Minta Status Server** (ask the server for its status), **Tes Ketik "tes"** (end-to-end type test), **Cek USB** (TCP probe of `172.20.10.2`–`.4` port 8899 with per-host results).
- Timestamped message log (80 lines, newest last).
- How to read it: acks rising but nothing types = macOS is blocking injection (Accessibility); acks at zero = messages never reach the server (network/socket); "Server tidak menjawab" = the Mac is still running an old server — re-run the one-line installer.
- The server prints its Accessibility verdict (`[izin]`) at startup and answers every key/text/click with an ack.

## Design & Layout

- **Keyboard loading fix (v1.8.1):** the v1.6.22 custom input view (for key click sounds) is removed — it is suspected of preventing the keyboard extension from loading at all on-device (v1.8.0 fell back to the stock keyboard even after a restart). Key click sounds are off as a consequence; haptics still work.
- **Translate in the keyboard (v1.8.0):** tap the A→B key in the accessory row — type the source text on the keyboard itself, pick target EN / ID (source auto-detected), tap Terjemah, then Kirim ke Mac types the result into the Mac. Engine: free Google web endpoint (`translate.googleapis.com`, no key/account/billing) — unofficial, so Google may rate-limit it (429) and the keyboard shows a plain retry message instead of hanging. Return also triggers translate; translate and emoji modes are mutually exclusive. Since v1.9.1 the target is a menu button with 38 languages (Indonesian, English, Malay, Arabic, Chinese, Dutch, French, German, Hindi, Italian, Japanese, Korean, Portuguese, Russian, Spanish, Thai, Turkish, Vietnamese, Filipino, Bengali, Urdu, Persian, Polish, Ukrainian, Swedish, Danish, Finnish, Norwegian, Greek, Hebrew, Czech, Hungarian, Romanian, Tamil, Telugu, Marathi, Khmer, Lao, Burmese, Nepali) and the choice persists in the App Group. Since v1.9.2 a 429 is retried automatically up to 3 times (2s/4s/8s backoff) with a "mencoba lagi (n/3)…" status before it fails.
- Liquid Glass v2 design (v1.7.0): one solid blue accent #0A84FF for primary actions; green #30D158 / yellow #FFD60A / red #FF453A only for connection status; flat dark cards #1C1C1E (radius 12) and keys #2C2C2E (radius 6) on black; system fonts; no gradients, no blur on cards, no glow, no emoji as UI icons — dark-only, built with plain SwiftUI/UIKit components. Since v1.9.0 the app and the keyboard follow the phone's light/dark theme (semantic system colors — the dark look is unchanged, light mode turns white / light gray) and the keyboard is redesigned like the iOS 27 Liquid Glass keyboard: white keys with a soft shadow and 8pt corners in light mode, flat dark keys in dark mode, board #D1D1D6 in light / #1C1C1E in dark.
- Adaptive layout for iPhone and iPad: taller keys on iPad (56 pt vs 46 pt portrait / 34 pt landscape on iPhone), content capped at 860 pt on regular-width screens.
- Tab navigation is a horizontally scrollable chip row that auto-scrolls to the active tab.
- **About sheet:** app version from the bundle, GitHub link, "© 2026 MJR".
