# RemoteKey — Changelog

Version history, newest first. The current version is **v1.16.0** (build 68).

## v1.16.0 — Terminal from the phone, on the Mac (2026-12-20)

- After logging in, a **Terminal Mac** card appears on the web page: type a command on the phone, it runs on the Mac (`zsh -lc`, 120 s timeout, output capped), and the output returns to the page. The command and its captured output are also shown in a Terminal window on the Mac itself (single execution — the Mac window displays the captured result, it does not run the command twice). `cd` persists between commands. Read-only viewers never see the card and the relay drops `terminal_cmd` from anyone not logged in; `terminal_out` goes to logged-in controllers only.
- Mac server update required; relay/page already live on the VPS.

## v1.15.0 — Owner Voice / Live Stream switches (2026-12-13)

- After logging in, the owner gets **Voice: ON/OFF** and **Stream: ON/OFF** switches. They are enforced by the **relay** (persisted in `config.json`), not just hidden in the UI:
  - **Voice OFF** — Mac system audio, Mac microphone, and viewer voice chat are all dropped at the relay; the sound button is disabled for viewers with an explanation.
  - **Stream OFF** — the Mac is told there are zero viewers so it stops capturing entirely (privacy + bandwidth), frames are dropped at the relay, and viewers see a `STREAM OFF` badge.
- Read-only viewers cannot change the switches. Relay/page update only; Mac server and iPhone app unchanged.

## v1.14.2 — System audio and mic in separate child processes (2026-12-13)

- The owner's full crash report (02:42 WIT) pinpointed it: the crash was already contained in the audio helper (parent = the server, which survived), on the **replayd** queue inside ScreenCaptureKit's `startRemoteAudioReceiveQueue`, while the main thread was simultaneously initializing the **AirPods AVAudioEngine input node** (resampler setup). Starting ScreenCaptureKit system-audio capture and the Bluetooth mic engine in the same process races on the audio device.
- Fix: **two child processes** — `--audio-helper audio` (ScreenCaptureKit) and `--audio-helper mic` (AVAudioEngine) — each with its own restart budget. A crash in one path no longer takes the other (or the server) with it.
- Mac server update required; relay/page unchanged.

## v1.14.1 — One-time set-password link (2026-12-13)

- The owner did not know the generated web password, so the relay gained a **one-time set-password link**: a token (stored only as a hash with a 30-minute expiry in `config.json`) opens the page with a prompt to choose a new web password; the token burns after one use. Generated on the VPS by the maintainer when needed; no standing reset endpoint.
- Relay/page update only, already live on the VPS.

## v1.14.0 — Owner text overlay for viewers (2026-12-13)

- After logging in on the web page, a **"Teks untuk penonton"** box appears. Whatever the owner types shows **live as an overlay on every viewer's screen** (including fullscreen), synced as they type, with a clear button. Read-only viewers see the text but cannot change it — the relay drops overlay updates from anyone not logged in. The latest text is kept on the relay so late joiners see it immediately.
- Relay/page update only; Mac server and iPhone app unchanged.

## v1.13.5 — AirPods microphone format handled (2026-12-13)

- Owner's observation: the built-in Mac microphone is fine, the crash follows the **AirPods mic**. Bluetooth HFP microphones deliver **int16 interleaved** buffers, while the built-in mic delivers float non-interleaved — the tap handler assumed float and read `floatChannelData` regardless. It now branches on the actual `commonFormat`/interleaving (float32, int16, int32; interleaved or not), logs the real format once (`[mac-mic] format mic: …`), and silently skips unknown formats instead of crashing.
- Mac server update required; relay/page unchanged.

## v1.13.4 — Capture objects kept alive (2026-12-13)

- The owner's crash report named it exactly: **"API MISUSE: Resurrection of an object"** on the `com.apple.replayd` queue, SIGILL. The ScreenCaptureKit config/filter/queue/content objects were locals that could be released while the stream still used them. The capture now holds strong references to all of them for the stream's lifetime. Together with v1.13.3's child-process isolation, a capture failure can neither kill the server nor (expected) crash at all.
- Goal state: the owner's voice from the Mac's active microphone (AirPods/headset) reaches every viewer's speakers, alongside Mac system audio; viewers refresh and tap **Suara**.
- Mac server update required; relay/page unchanged.

## v1.13.3 — Audio capture isolated in a child process (2026-12-13)

- **The server no longer dies with the sound.** After updating, the owner's Mac showed "Python quit unexpectedly" repeatedly and the relay went offline — the in-process ScreenCaptureKit/AVAudioEngine capture was crashing the whole server. Capture (system audio + microphone) now runs in a **child process** (`--audio-helper`, framed PCM over a pipe); if it crashes, only the sound stops, it auto-restarts up to 3 times, and keyboard/mouse/screen/relay keep working.
- Mac server update required; relay/page unchanged.

## v1.13.2 — Mac system audio capture fixed (2026-12-13)

- **Root cause from the owner's Mac log:** `[mac-mic] mic Mac jalan` and `[voice] speaker Mac siap` — microphone-to-viewers and voice-to-Mac-speakers both work. But Mac *system* audio never started: every attempt died with "Delegate is overriding existing Objective-C class" (the ScreenCaptureKit delegate class was redefined on each start, which pyobjc forbids) and "setup gagal: CMTimeMake" (`Quartz.CMTimeMake` does not exist in this pyobjc). Fix: the delegate class is defined once and reused; the `minimumFrameInterval` setting is dropped (default is fine for audio-only).
- Mac server update required; relay/page unchanged.

## v1.13.1 — Mac microphone (AirPods/headset) to web viewers (2026-12-13)

- **Talking into AirPods connected to the Mac is now heard by web viewers.** v1.13.0 carried Mac *system* audio and web mics, but not the Mac's own microphone — the owner spoke through AirPods paired to the Mac and viewers heard nothing. The server now taps the Mac input device (AVAudioEngine input tap; whatever mic macOS has selected — AirPods, headset, built-in) and streams it as `mac_mic` PCM int16 mono 16 kHz to all viewers, following the same audience on/off and anti-feedback rules as Mac audio. Needs Microphone permission for the server's Python; failure logs the reason and nothing else breaks.
- Mac server update required; relay page already plays `mac_mic` after a refresh.

## v1.13.0 — Two-way sound: Mac audio, voice chat, mic to Mac speakers (2026-12-13)

- **The owner asked for both directions of sound, and got both.** A new **🔇 Suara** button on the web page turns sound on: you hear the **Mac's system audio** (music, video, notifications — captured with ScreenCaptureKit, streamed as PCM int16 mono 16 kHz) and **other viewers' voices**, and your **microphone** is heard by the other viewers **and played on the Mac's speakers** (AVAudioEngine, `afplay` fallback). Read-only viewers can listen and talk too (owner's choice); control stays login-only. The mic only runs after tapping the button and granting browser permission.
- **Anti-feedback:** while a voice chunk is playing on the Mac speakers, Mac-audio capture sending is briefly suppressed so the Mac does not echo voices back; the browser side uses echo cancellation.
- **Graceful degradation:** if ScreenCaptureKit/AVFoundation or permissions are unavailable on the Mac, the server logs why and everything else keeps working. New pip deps: `pyobjc-framework-ScreenCaptureKit`, `pyobjc-framework-AVFoundation` (installed by the usual one-liner).
- Relay test verified locally: voice from one viewer reaches the other viewer and the Mac, not the sender; Mac audio broadcasts to all viewers. Mac-side capture/playback needs the owner's device test.

## v1.12.2 — No more recursive mirror tunnel (2026-12-13)

- **Opening the relay page on the Mac itself no longer shows the page inside the page inside the page.** The owner opened `/rk/` on the Mac and asked for the tunnel of nested captures to go away. The live capture now detects a window titled like the relay page ("RemoteKey — Kontrol Mac…") and captures only the windows **below** it (`CGWindowListCreateImage` + `kCGWindowListOptionOnScreenBelowWindow`), so the relay window is excluded from its own stream; everything else on the desktop still shows. The window search is cached for 2 s. No relay window on the Mac = plain full-display capture, unchanged.
- Mac server update required (install one-liner + restart); relay page and app unchanged.

## v1.12.1 — Fullscreen button with auto-landscape on mobile (2026-12-13)

- **⛶ Fullscreen button on the web page.** The owner asked for a fullscreen button that auto-rotates to landscape, specifically for mobile. Android/desktop use the real Fullscreen API plus `screen.orientation.lock('landscape')`. iPhone Safari has neither element fullscreen nor orientation lock for web pages, so there the page does it manually: the screen wrapper covers the whole viewport and, while the phone is still portrait, rotates 90° so the Mac screen fills the phone in landscape — turn the phone and it sits upright. An ✕ button exits.
- **Clicks stay accurate in every mode:** screen-tap fractions now account for `object-fit: contain` letterboxing and for the 90° rotation, so tapping the fullscreen picture clicks the right spot on the Mac.
- Relay page only — no Mac server or app change.

## v1.12.0 — Realtime live screen stream on the web relay (2026-12-13)

- **The web page is now a live video-like stream, not a photo every 2 seconds.** The owner tested v1.11.0, saw the screen refresh as stills, and asked for realtime. The Mac server now captures frames **in-process** (`CGDisplayCreateImage` + `NSBitmapImageRep` JPEG, cursor drawn manually, max 1280 px wide, quality 0.55) instead of forking `screencapture`+`sips` per frame, and pushes them at up to **10 fps** while anyone is watching. Identical consecutive frames are skipped (a static desktop costs ~nothing; one frame/second always goes out as a heartbeat), so motion is smooth and idle is cheap.
- **Stream follows the audience.** The relay tells the Mac how many viewers are connected (`relay_viewers`); the bridge turns that into `screen_stream on/off` on the local protocol. Nobody watching = the Mac captures nothing. Slow viewers drop frames at the relay (bufferedAmount backpressure) instead of lagging behind realtime. The page shows a **LIVE fps badge**.
- **Keep-alive fixed.** Idle relay sockets were dropping every ~30 s on the first live test (VPS log); relay and Mac bridge now ping every 15 s.
- **Compatibility:** an older Mac server that cannot stream still works — the relay's fallback pump asks for a screenshot the old way when no frame has arrived for 3 s. The iPhone app is unchanged; the Layar tab keeps its request/response screenshots.
- **Update required on both ends for live:** redeploy the relay (`relay/deploy.sh`) and re-run the Mac server install one-liner, then restart the server.

## v1.11.0 — Web control via VPS relay, read-only until login (2026-12-13)

- **Control the Mac from a browser, anywhere.** A new relay lives on the owner's VPS in its **own folder, service, and URL path** (`/opt/remotekey-relay`, systemd `remotekey-relay`, `https://mjr-dev.my.id/rk/`) — completely separate from CamMonitor's `/cam`. The Mac server dials **out** to the relay over WSS and bridges it to its own local protocol socket, so no port forwarding is needed and NAT / mesh WiFi do not matter; every existing server feature works for the web unchanged.
- **Access model (owner's explicit choice): not logged in = read-only.** Anyone opening the page can watch the Mac screen (fresh frame every ~2 s) and nothing else — control messages from unauthenticated clients are **dropped in the relay**, not merely hidden in the page. Logging in (password, 5-fail/15-min rate limit, 12-hour session) unlocks full control: trackpad, keyboard capture, screen clicks, shortcuts, media keys, text clipboard. Clipboard/file/ack traffic goes to logged-in controllers only; screenshots are the only broadcast.
- **Setup:** deploy the relay on the VPS with one command (`relay/deploy.sh`, idempotent; first run generates the web password + Mac token into `CREDENTIALS.txt`, mode 600, hashes only in `config.json`), put the Mac token in `~/.remote-key-relay.json` on the Mac, update the Mac server (one-liner; adds `websocket-client`). No relay config file = relay off, WiFi/USB behaviour unchanged. The iPhone app itself is unchanged in this release.
- **Verified locally before shipping:** relay test suite 14/14 (viewer control dropped, controller forwarded, screenshot broadcast, clipboard controller-only, bad Mac token rejected, login flow) plus an end-to-end bridge test (web controller → relay → Mac bridge → local server → debug_status/clipboard replies back).

## v1.10.0 — Manual file & photo clipboard, both ways (2026-12-13)

- **Copy a file/photo on the iPhone, paste it on the Mac — and back.** The user asked for files and photos copied in iOS Files to paste on the Mac and vice versa, and chose MANUAL over auto-sync (text auto-sync is unchanged). Two new buttons in the Remote tab: **Kirim File** pushes whatever file/photo is on the iPhone pasteboard (copied in Files/Photos/…) to the Mac pasteboard — Cmd+V in Finder pastes the file, in chat/document apps it pastes the picture; **Ambil File** pulls the Mac pasteboard's files (Finder copy) or raw image (screenshot/Preview copy) onto the iPhone pasteboard — long-press → Paste in Files/Messages/….
- **Transfer format:** `file_begin`/`file_chunk`/`file_end` JSON lines both directions, 192 KB raw per chunk (base64), paced sends so a huge file never buffers whole in memory, SHA-256 verified before the pasteboard is set, 100 MB cap per file, multi-file copies travel as one sequential batch and the pasteboard is written once when the whole batch lands. Progress + result show under the buttons; a watchdog reports an old server that does not answer instead of spinning forever.
- **Where files land:** on the Mac in `~/Downloads/RemoteKey/` (pasteboard gets file URLs, plus image data for image files); on the iPhone in Application Support/RemoteKeyInbox (pasteboard gets one item provider per file; inbox pruned after a week). The text auto-sync loop now skips a Mac pasteboard holding files, so a file path can never overwrite a just-received file on the iPhone.
- **Server update required** — re-run the install one-liner on the Mac once after updating the app.

## v1.9.4 — Keyboard finds the Mac again: USB scan race fixed, auto-retry (2026-12-12)

- **The keyboard no longer sits on the red "Buka RemoteKey dulu / colok kabel USB" status while the app is connected to the same Mac over the same cable.** Reported 2026-12-12: app "Tersambung via USB", keyboard red. Root cause in `KeyboardTransport`: the connection state handler had no identity guard, so a cancelled/failed callback from a PREVIOUS attempt nil-ed the current attempt's only strong reference (killing it) and advanced the USB scan a second time — candidates after the first, and the first candidate of the next scan, died instantly. The receive loop had the same flaw. Both are now bound to their own connection (`self.connection === conn`).
- **The keyboard keeps looking until it connects.** A scan that finds nothing (cable plugged in after the keyboard opened, server still starting) now retries the whole connect cycle every 3 seconds while the keyboard is open, instead of waiting for the next key press. A saved host that turns out unreachable (stale WiFi IP) now falls back to the USB scan instead of giving up; the retry cycle re-tries the saved host too. Per-candidate scan timeout 1.5s → 2s.
- **Honest status while searching.** During the USB scan the pill shows orange "Mencari Mac via USB…" instead of the red no-server text. The keyboard also disconnects when it disappears, so each appearance starts from a clean state rather than a stale half-open socket.
- **Server unchanged** — no Mac update needed for v1.9.4 alone.

## v1.9.3 — Keys are iOS-sized (42pt), keyboard height follows content (2026-12-07)

- **Keys are now the same size as the system keyboard.** The user asked for keys "like the built-in iOS, so they fit the fingers": his keys were only ~30pt tall (number row on, Normal 320) while the iOS system keyboard's keys are 42pt. Every key now has a fixed height — Normal 42pt (the iOS standard), Tinggi 46, Extra 50 — and the keyboard's total height is measured from the content instead of a fixed number, so the keys stay finger-sized no matter how many rows are showing (number row, translate, emoji, nav page). `applyKeyboardHeight()` measures the root stack and sets the height; it re-runs on every `rebuildKeys()` (page/number-row/shift/theme change) and on emoji/translate toggle. A measurement outside 200–600pt falls back to the old 320 base.
- **The Setup picker now chooses the KEY size, not the total height.** "Tinggi keyboard" became "Ukuran tombol" — Normal 42 / Tinggi 46 / Extra 50. Values stored by v1.9.1 (320/360/400 total heights) migrate on read in both the app and the extension (320→42, 360→46, 400→50) and are re-saved, so the user's existing choice carries over.
- **Server unchanged** — no Mac update needed for v1.9.3 alone.

## v1.9.2 — Translate retries past 429, no accessory globe, accurate keys (2026-12-07)

- **Translate no longer dies on Google's 429.** The free Google endpoint rate-limits (HTTP 429) — the user's phone hit it on WiFi, so "Kamu dimana?" failed with "Google membatasi sementara (429)". The engine now retries automatically, up to 3 times with exponential backoff (2s, 4s, 8s), before giving up; while retrying the result label shows "Google membatasi — mencoba lagi (1/3)…". Only 429 is retried — other failures still return at once. No new account, key, or server needed.
- **The accessory-row globe is gone.** The blue globe in the keyboard's own accessory row duplicated the system dock globe (the big globe + mic iOS always shows below every keyboard, including the system keyboard) — and the user asked for it removed. Switching keyboards still works via that system globe. Honest note: v1.9.1's `needsInputModeSwitchKey = false` did NOT hide the system dock row on the user's iPhone (iOS 27) — it is still visible below the keyboard, and it cannot be removed by any keyboard; the system keyboard has it too.
- **Keys are accurate like the iOS keyboard.** Pressing a letter sometimes entered nothing: the character only fires on `touchUpInside`, and the popup shows on touch down — so a finger that drifts into the 4pt gap between keys (6pt between rows) on release entered nothing, even though the popup showed the right letter. New `KeyButton` (a UIButton subclass) extends each key's touch area 3pt past its visible frame, so taps in the gaps hit the nearer key instead of missing — the way iOS's own keys behave.
- **Server unchanged** — no Mac update needed for v1.9.2 alone.

## v1.9.1 — No system globe, translate in 38 languages, taller keyboard (2026-12-07)

- **The ugly system globe is gone.** iOS adds its own big globe + mic row below a custom keyboard; it clashed with the Liquid Glass look and wasted height. The keyboard now sets `needsInputModeSwitchKey = false`, so that row is gone — the keyboard's own globe in the accessory row still switches keyboards exactly as before.
- **Translate is no longer just Indonesian/English — 38 languages.** The EN/ID segmented control is replaced by a menu button showing the target language (tap it for the full list: Indonesian, English, Malay, Arabic, Chinese, Dutch, French, German, Hindi, Italian, Japanese, Korean, Portuguese, Russian, Spanish, Thai, Turkish, Vietnamese, Filipino, Bengali, Urdu, Persian, Polish, Ukrainian, Swedish, Danish, Finnish, Norwegian, Greek, Hebrew, Czech, Hungarian, Romanian, Tamil, Telugu, Marathi, Khmer, Lao, Burmese, Nepali). The free Google endpoint already accepted any language code — only the picker was limited. Source is still auto-detected, and the chosen target now persists in the App Group so it survives keyboard restarts.
- **The keyboard can be made taller.** Setup now has a "Tinggi keyboard" picker — Normal (320pt), Tinggi (360pt), Extra (400pt) — saved in the App Group and read by the keyboard every time it appears. Emoji mode adds 40pt and translate mode 70pt on top of the chosen base, so the keys keep their size in every mode.
- **The status line moved to the very bottom, centered.** The "Buka RemoteKey dulu / colok kabel USB" line (dot + status text) used to sit above the suggestion bar; it is now the last row of the keyboard, centered in the middle (the sent preview stays at the trailing edge). Note: the bottom row in the screenshot (big system globe + mic) is iOS's own row, outside the keyboard's view — nothing can be placed in its middle; with the system globe gone in this version the keyboard's own bottom row is the status line.
- **The typed-text echo is gone (folded into v1.9.1).** The status bar used to show a preview of what was just typed in the top-right corner ("hhyyjjuyy") — redundant, since the text is already visible in the app's field in iPhone mode (and on the Mac screen in Mac mode). The `previewLabel` and `refreshPreview()` are removed entirely; the bottom row is now just the dot + status text, centered. The internal `sentPreview` record stays — it is the keyboard's own tracking of sent text, used for the current word and hold-⌫ word delete, not for display.
- **Server unchanged** — no Mac update needed for v1.9.1 alone.

## v1.9.0 — Liquid Glass iOS 27, theme follows the phone, keyboard as a daily driver (2026-12-07)

- **The app and the keyboard now follow the phone's theme (light/dark).** Until now both were dark-only — the phone in light mode still got a dark keyboard (Ruslim's screenshot showed the Messages app in light mode under a dark RemoteKey keyboard). The app's `LiquidGlass` colors are now semantic system colors (`.systemBackground`, `.secondarySystemBackground`, `.secondarySystemFill`, `.secondaryLabel`); in dark mode the values are identical to before (black background, #1C1C1E cards, #2C2C2E keys), so the dark look is unchanged, and in light mode the app turns white / light gray. The forced `.preferredColorScheme(.dark)` in ContentView is removed. The keyboard's four palette colors are now dynamic `UIColor { traitCollection in ... }` values, so UIKit re-resolves them automatically on a theme switch; only the key shadows need manual work (see below).
- **Keyboard redesign — Liquid Glass iOS 27, like the system keyboard.** In light mode: light-gray board (#D1D1D6), white keys with rounded corners (8pt) and a soft drop shadow, gray function keys — the same look as the iOS 27 system keyboard in Ruslim's reference screenshot. In dark mode: the flat dark keys from v1.7.0, unchanged, no shadow — exactly like the iOS 27 dark keyboard. When the phone switches theme while the keyboard is open, `traitCollectionDidChange` rebuilds the keys so every key gets the right shadow for the new theme (the system keyboard reloads the same way). The GitHub link tile in About is adaptive too (black tile + white icon in light mode, white tile + black icon in dark mode); all other white-on-color uses (blue accent buttons, Touch Bar, trackpad cursor ring) were already on dark/colored surfaces and are unchanged.
- **NEW: the keyboard is now also a daily-driver iPhone keyboard — tap the dedicated key to switch Mac ↔ iPhone.** The accessory row gains a **Mac / iPhone** key (56pt, next to A→B; highlighted while in Mac mode) that toggles the input mode; the mode persists in the App Group (`remotekey.inputMode`) so it survives keyboard restarts. In **iPhone mode** every key types into the iPhone's own text field via `textDocumentProxy` — no Mac connection needed, no text-field gate: letters, space, backspace (tap + hold-to-repeat + hold-for-word-delete), return, shift/caps lock, numbers/symbols pages, emoji (with recents + skin tones), suggestions (read from the local field's `documentContextBeforeInput`, so they stay right even if the cursor moved), snippets, auto-capitalization after ". ", spacebar-swipe cursor movement, and arrow keys (cursor moves in the local field). The status pill shows "iPhone — ketik lokal" (green) in this mode, and the translate button becomes **Sisipkan** (insert the result locally) instead of "Kirim ke Mac". In **Mac mode** everything works exactly as before.
- **Nav-page keys in iPhone mode do their local equivalent:** Esc dismisses the keyboard; Tab inserts a tab; Cmd+Z undoes the last edit this keyboard made locally (a small undo stack of insertions/deletions, single letters coalesced per word); Cmd+C copies the selection (or the current word) to the iPhone clipboard; Cmd+V pastes the iPhone clipboard; long-press Copy copies the whole field (there is no select-all API for the local field); the "Mac" key pastes the iPhone clipboard. The two-finger trackpad pan stays Mac-only (there is no Mac mouse to move in iPhone mode).
- **Server unchanged** — no Mac update needed for v1.9.0 alone. The pairing fix from v1.8.3 still needs the server one-liner re-run if it was not done after v1.8.3.

## v1.8.4 — Keyboard crash: remove the equal-width constraint entirely (2026-12-07)

- **BUGFIX: v1.8.3 did NOT fix the keyboard crash — this release removes the constraint that was killing it.** Ruslim installed the v1.8.3 IPA the same afternoon and the extension aborted on first launch with the *same* `-[NSLayoutConstraint _setActive:mutuallyExclusiveConstraints:]` exception (crash log 2026-12-07 16:34 WIT, binary UUID `43d37899` — verified to be the v1.8.3 appex). Symbolication of the v1.8.3 binary proved the "activate before adding to the stack" theory wrong: the width-equal constraint `b[i].width == b[0].width` throws even when no button is in any stack view yet, so the stack was never the cause. The robust fix is to not create that constraint at all: the three suggestion buttons now share the bar's width through the stack view's `.fillEqually` distribution, and the 1pt dividers are plain subviews pinned to the right edge of buttons 0 and 1 (their constraints are all superview-relative — the same pattern the emoji picker and root stack already use without issue). No visual change: three equal buttons, same dividers, same look. `buildUI` also now clears the suggestion bar and button list first, so it is safe if it ever runs twice.
- The WiFi pairing fix from v1.8.3 is unchanged and unaffected (it was verified working in the same build). Server unchanged in this release — no Mac update needed for v1.8.4 alone; the pairing fix still needs the server one-liner re-run if it was not done after v1.8.3.

## v1.8.3 — Fix keyboard crash on load + WiFi pairing drops (2026-12-07)

- **⚠️ The equal-width fix in this release did NOT work.** The v1.8.3 IPA still aborted on first launch with the same `mutuallyExclusiveConstraints` exception (see v1.8.4, which removes the constraint entirely). The pairing fix below is unaffected and works.
- **BUGFIX: the keyboard extension crashed on every launch — the real cause, proven from Ruslim's crash log.** The v1.8.1 theory (the `loadView()` swap) was wrong: the crash log's binary UUID matches the v1.8.1 appex exactly, so v1.8.1 was installed fresh and still crashed 12 times in a row (`EXC_CRASH`/`SIGABRT`, iOS throttling the extension so it never appeared). Symbolication of the v1.8.1 binary (capstone disassembly + selref resolution) pinned the crash to `buildUI()`'s suggestion-bar loop: `b[i].widthAnchor.constraint(equalTo: suggestionButtons[0].widthAnchor).isActive = true` throws `-[NSLayoutConstraint _setActive:mutuallyExclusiveConstraints:]` — because `b[0]` is already an arranged subview of the `.fill` stack view by then, and the stack has generated its own width constraint for it. (The divider's `width == 1` never crashed precisely because it was always activated *before* its `addArrangedSubview`.) The fix: build all three buttons first, activate the equal-width constraints, *then* add buttons and dividers to the stack. No constraint behaviour changes — same layout, same look.
- **BUGFIX: WiFi pairing was impossible — the pairing screen vanished every ~2s before the 6-digit code could be typed.** Two causes, both fixed. (1) App: `TransportManager` sent a `text_focus` poll every 2s (and a `ping` every 15s) while the socket was open but not yet authenticated. The pollers now stay silent while `needsPairing` (the chain keeps running and resumes once paired). (2) Server: an unauthenticated client sending anything other than `hello`/`pair` got `{"type":"error","message":"not paired"}` and the connection was *closed* (`break`). It now ignores the message and keeps the connection open (`continue`) — the safety net for any stray message while unpaired.
- **Server update required for the pairing fix:** the `break` → `continue` change lives in `server/remote_key_server.py`, so after installing this IPA, re-run the install one-liner on the Mac (README) to update the server. The keyboard crash fix works with the new IPA alone.

## v1.8.2 — Fix two-finger scroll + show the Mac cursor (2026-12-07)

- **BUGFIX: two-finger scroll did nothing on the Mac — in both the Trackpad tab and the Layar (screen) tab.** Two causes, both fixed here. (1) Server: `Injector.scroll()` passed `kCGEventScrollWheel` (the event *type*, value 22) as the second argument of `CGEventCreateScrollWheelEvent`, which expects a `CGScrollEventUnit` (0 = pixel, 1 = line). The invalid unit meant macOS ignored the event entirely. It now passes `kCGScrollEventUnitLine`. (2) Trackpad app: the `UIPanGestureRecognizer` (2-finger drag = scroll) had no gesture delegate, so the `UIPinchGestureRecognizer` on the same view always won the moment the second finger touched down — the pan never fired. Pan and pinch are now allowed to recognise simultaneously (the pinch only acts when finger distance changes by >25%, so a plain two-finger drag never zooms). The Layar tab's two-finger pan was already wired correctly; it only needed the server fix.
- **The Layar screenshot now shows the Mac's real mouse cursor.** The server ran `screencapture` without `-C`, so the cursor was never in the photo (the live cursor-arrow marker only shows while dragging). It now runs `screencapture -x -C`; the cursor appears in the screenshot at its true position after each refresh.
- **Server update required for both fixes above:** the scroll event and the screenshot flag live in `server/remote_key_server.py`, so after installing this IPA, re-run the install one-liner on the Mac (README) to update the server. The app-side trackpad fix works with the new IPA alone.
- **The keyboard-extension loading issue is unchanged in this release** — v1.8.1 (loadView swap removed) is still awaiting Ruslim's on-device test (About version + Analytics Data crash-log check).
- Docs: README now has a "Check pairing code & Mac IP" section (landed on main as `05bf884` before this release) — one copy-paste Terminal script for the pairing code (`~/.remote-key-pair-code`), the WiFi/Tailscale IP, and the port 8899 listen check.

## v1.8.1 — Fix keyboard not loading (2026-12-07)

- **BUGFIX: the keyboard extension would not load on Ruslim's phone.** After updating to v1.8.0, picking RemoteKey in the globe picker always fell back to the stock iOS keyboard — even after an iPhone restart. The keyboard had last worked on v1.6.20 (proven by screenshot + USB typing test). Prime suspect: the v1.6.22 `loadView()` swap that replaced the root view with a custom `UIInputView` (for key click sounds) — the only change in the v1.6.21–v1.8.0 window that touches how the extension's root view is created. The swap is REMOVED in this release; the stock input view is used again. Packaging, binary, and all other code were verified good before this change, so if the keyboard reappears on v1.8.1 the swap was the culprit.
- **Key click sounds are off** as a consequence — `playInputClick()` only sounds when the root view adopts `UIInputViewAudioFeedback`, and that custom root view is gone. Haptics still work. Click sounds can be revisited later as their own careful test; a keyboard that appears without clicks beats one that never appears.
- Translate (v1.8.0) is unchanged and still included. Server unchanged. README + CHANGELOG + FEATURES updated in the same push.

## v1.8.0 — Keyboard translate, free Google endpoint (2026-12-07)

- **Translate in the keyboard (Gboard-style):** tap the **A→B** key in the accessory row and the keyboard switches to translate mode — type the source text on the keyboard itself (the keyboard cannot read text already on the Mac), pick the target language (EN / ID, source auto-detected), tap **Terjemah**, and the result appears with a **Kirim ke Mac** button that types it into the Mac. Return also triggers translate; the keyboard grows taller in translate mode so the keys keep their size; translate and emoji modes are mutually exclusive.
- **Engine: free Google web endpoint (`translate.googleapis.com`, `client=gtx`) — no API key, no account, no billing.** Chosen by Ruslim as the first engine ("ini aja dulu"); Microsoft Translator (2M chars/month free) and Apple on-device (iOS 26 only) were compared and kept as later options. Honest limits, stated in code and docs: the endpoint is UNOFFICIAL — Google can rate-limit it (HTTP 429) or block it at any time. The keyboard shows a plain failure message ("Google membatasi sementara (429) — coba lagi sebentar lagi", no connection, unreadable response) and never hangs; tapping Terjemah retries. The translator lives in its own file (`GoogleFreeTranslator.swift`) so a key-based engine can replace it without touching the keyboard UI. Note: the endpoint returned 429 from Muse's sandbox (shared egress IP) — on a real iPhone it should work, but that block is exactly the fragility to watch for.
- Server unchanged (extension-only release). README + CHANGELOG + FEATURES updated in the same push.

## v1.7.0 — Liquid Glass v2 redesign (2026-12-07)

- **Liquid Glass v2 (the "programmer who understands design" revision):** the decorative glass is gone — no gradient wallpaper/blobs, no gradient text or buttons, no blur on every card, no emoji as UI icons, no floating tab bar or hero status pill. One accent only: solid iOS blue #0A84FF for primary actions; green #30D158 / yellow #FFD60A / red #FF453A appear only for connection status; everything else is system gray on a black background. Cards are flat #1C1C1E (radius 12), keys flat #2C2C2E (radius 6), system fonts, 4/8pt grid — all buildable with plain SwiftUI/UIKit components.
- **Honest status, in one glance:** the Remote status card now shows the real connection state — Terhubung — WiFi/USB with the transport string and live ping (e.g. `WiFi (10.30.206.72) · 9 ms`), Mencari perangkat… (yellow) while connecting, or Belum terhubung / Koneksi putus (red) with a working **Coba lagi** button that retries the connection. The app is dark-only now (matches the approved mockup).
- **Keyboard extension, same discipline:** dark flat keys (#2C2C2E, radius 6) on a #1C1C1E background, function keys #3A3A3C, no shadows; the 📋 clipboard key is now labeled **Mac** (a text glyph, not an emoji) and the 😀 emoji-picker key is now an SF Symbol smiley glyph; the status dot uses the same three status colors (green = in a text field, yellow = connecting / not a text field, red = no access / no server).
- Server unchanged (design-only release — no protocol change, the server on the Mac needs no update). README + CHANGELOG + FEATURES updated in the same push.

## v1.6.22 — Keyboard: two-finger trackpad, snippets, English suggestions, skin tones, click sounds, word delete (2026-12-06)

- **Two-finger trackpad mode:** swipe with two fingers anywhere on the keyboard to move the Mac mouse cursor (×1.5). Mouse movement is not gated by the text-field filter — the cursor works anywhere on the Mac. One-finger touches still type as usual.
- **Snippets (text expansions):** type an abbreviation in the keyboard, hit space, and it expands to full text (e.g. `ttd` → "Hormat saya, Ruslim"). Manage snippets in the app's Setup (Keyboard — Saran & Snippet); they are stored in the App Group so the keyboard sees them.
- **English suggestions:** the suggestion bar can now complete English words — pick Indonesia/English in the app's Setup; the keyboard re-reads the choice every time it appears.
- **Emoji skin tones:** long-press a person/hand emoji in the picker to choose one of the five skin tones; the toned emoji is sent (and saved in recents) like any other.
- **Keyboard click sounds:** every key now plays the iOS keyboard click (`UIDevice.playInputClick`) alongside the haptic — the keyboard's root view adopts `UIInputViewAudioFeedback`, so clicks follow Settings › Sounds & Haptics › Keyboard Feedback › Sound, and need Allow Full Access (already required for networking).
- **Word delete:** hold Backspace and it deletes letter by letter for ~1s, then switches to whole-word deletion (Option+Backspace) at a slower rate — the iOS system keyboard's behavior.

## v1.6.21 — Keyboard: nav page, spacebar cursor, accents, clipboard, haptics, number row (2026-12-06)

- **Navigation page (←→ key in the accessory row):** a fourth keyboard page with Esc, Tab, a 📋 key that pastes the Mac's clipboard, Cmd shortcuts (↩ Undo, ⧉ Copy, ⎘ Paste — long-press ⧉ = Select All, then releasing copies the selection), and inverted-T arrow keys (← ↓ → with ↑ centered above). Tap ←→ again (or ABC) to go back to the page you came from.
- **Spacebar cursor (Gboard-style):** swipe left/right on the space bar and the Mac text cursor moves with your finger (~28pt per arrow key). A swipe never inserts a space by accident.
- **Long-press accents:** hold a letter for its accented variants (a → à á â ã ä å, e → è é ê ë, …) or hold "." for domain suffixes (.com, .net, .id, .co.id) — like the iOS system keyboard. Works on shifted letters too.
- **Mac clipboard paste (📋):** the keyboard asks the server for the Mac clipboard (`clipboard_get`, same message the app's Ambil button uses since v1.6.0) and types it — gated by the same text-field filter, so it never pastes outside a text field.
- **Haptics:** a light tap vibration on every key press (UIImpactFeedbackGenerator).
- **Optional number row:** a "123" toggle in the accessory row adds a digit row above the letters (persisted in the App Group, remembered across launches).
- **Bonus:** the first letter after ". " auto-capitalizes.
- Server unchanged (app-only release — the server already supports key modifiers and `clipboard_get`); extension only: `KeyboardTransport` (key mods + clipboard fetch) + `KeyboardViewController` (all seven features). README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.20 — Keyboard works over USB even without the App Group (2026-12-06)

- **The bug:** the app was connected (USB) but the keyboard said "Buka RemoteKey dulu (belum ada server tersimpan)". Root cause: the App Group (`group.com.bangmujer.remotekey`) did not survive the sideload signing — the app writes the token + host there on every connect, the keyboard reads it there, and when the entitlement is stripped both sides silently see nothing. The code on both sides was correct; the signing step dropped the group.
- **The fix (no re-signing needed):** the keyboard now falls back to scanning the USB tether subnet itself (`172.20.10.2/.3/.4`, 1.5s each) when no server is saved, and the server now trusts ANY hello from `172.20.10.x` — cable = trust — even when a token already exists (previously USB auto-pair only ran when no token was saved at all). A USB client without a token is welcomed without one; a first USB connection with no token saved still gets a token issued as before. WiFi is unchanged: no token still means the 6-digit code.
- **What this means in practice:** with the cable plugged in, the keyboard connects by itself even if the App Group is gone — the exact case that failed (app connected via USB, keyboard blind). Over WiFi the keyboard still needs the App Group; if it ever says "Buka RemoteKey dulu / colok kabel USB" on WiFi, re-signing with a tool that preserves the group is the fix.
- Server: USB trust branch in `handle_client` (no longer gated on `not saved_token`); app: `KeyboardTransport` USB scan fallback + `KeyboardViewController` status text; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push. The server needs the one-liner re-run on the Mac.

## v1.6.19 — RemoteKey keyboard, iOS 27 style: suggestions + full emoji (2026-12-06)

- **Keyboard rebuilt to look and work like the iOS 27 system keyboard:** a suggestion bar on top (current word + two completions from a built-in Indonesian word list — tap a completion to send the rest of the word plus a space), the iOS page layout (letters without a digit row, a 123 page with digits + punctuation, a second #+= symbols page), caps lock (double-tap ⇧, blue key), key popups (the pressed key pops up enlarged, like the system keyboard), and the globe + dismiss keys in their own bottom row.
- **Full emoji picker:** tap the 😀 key and the keyboard becomes the emoji picker — the same 3,963-emoji Unicode 18.0 dataset as the app's Emoji tab (shared file, no duplication), with a search field ("Cari Emoji", Indonesian keywords like "senyum", "cinta", "kucing"), a grid grouped by category, a recents row, and a category bar (ABC + 🕐 + one icon per group + ⌫). Tap an emoji and it goes straight to the Mac. The text-field filter applies to emoji too.
- **Two honest iOS limits:** there is no microphone/dictation button — keyboard extensions cannot access the microphone, Apple's rule — and the suggestions are simple prefix completions from a built-in word list, not the system's predictive engine.
- Server unchanged (app-only release); the v1.6.17 server already has `text_focus`. App: `KeyboardViewController` (rewritten) + `EmojiData.swift` shared into the extension target; README + CHANGELOG + FEATURES updated in the same push.

## v1.6.18 — RemoteKey keyboard: type to the Mac from any app (2026-12-06)

- **RemoteKey keyboard** (new custom iOS keyboard): enable it in Settings → General → Keyboard → Keyboards → Add New Keyboard → RemoteKey, turn on **Allow Full Access** (required — without it iOS blocks the keyboard's network access entirely, Apple's rule), then in any app (Facebook, Threads, Notes, …) tap the globe key to switch to it and type — the keystrokes go straight to the Mac, not into the local field. A status pill on the keyboard shows the Mac state live, and a preview line shows what was just sent. Letters, digits, symbols page, shift (one-shot), backspace (tap + hold-to-repeat), space, return, globe to switch back, dismiss key.
- **The system keyboard stays local-only:** typing with Apple's keyboard in Facebook never reaches the Mac — only the RemoteKey keyboard sends to the Mac. That is the whole point: comment in Facebook on the phone with the system keyboard and it stays on the phone; switch to the RemoteKey keyboard and the same comment lands on the Mac.
- **Same text-field filter (v1.6.17) inside the keyboard:** the keyboard polls `text_focus` every 2s over its own connection and only sends while the Mac is in an editable text field; otherwise keys are dropped and the pill says so.
- **Hold removed (revision of v1.6.17):** v1.6.17 held blocked typing and flushed it on the next keystroke after the Mac entered a text field — but text typed minutes ago suddenly appearing is confusing, so blocked typing is now **dropped**, not held. The moment the Mac is in a text field, new typing appears directly. The pill wording changed from "ketikan ditahan" to "ketikan tidak dikirim".
- **How the keyboard connects:** it runs in its own process and keeps its own TCP connection (it cannot use the app's socket). The app shares the pairing token + last connected host with it via the App Group `group.com.bangmujer.remotekey` (written on every connect and every token save); the keyboard reads them and connects by itself. If the Mac's IP changed since the app last connected, open the app once to refresh the saved host. New files: `ios/RemoteKeyKeyboard/` (`KeyboardViewController.swift`, `KeyboardTransport.swift`) + entitlements for the app and the extension + `RemoteKeyKeyboard` app-extension target in project.yml (`RequestsOpenAccess: true`).
- **Honest caveats:** Full Access shows Apple's warning that the keyboard can see what you type — true by design, and it only ever goes to your own Mac's server on your own network. App Groups + the keyboard need AltStore/SideStore to preserve the entitlement when re-signing (one group only); if the keyboard ever reports "Buka RemoteKey dulu" after the app connected, the group did not survive signing and the fix is a different signer. Server unchanged (app-only release); the v1.6.17 server already has `text_focus`.

## v1.6.17 — Text-field filter (2026-12-06)

- **Filter kolom teks** (the fix for stray typing): the server now checks, via the macOS Accessibility API, whether the Mac is actually focused in an editable text field — and the app only sends keystrokes when it is. Typing from the iPhone while the Mac sits on the desktop, in Finder, or on a button no longer sprays characters or triggers shortcuts there.
- **Pill in Ketik + Layar:** a green/orange dot shows the live state — "Notes — kolom teks" vs "Finder — bukan kolom teks, ketikan ditahan". Typed text is *held*, not lost: it stays in the iPhone field and flushes to the Mac on the next keystroke after the Mac enters a text field. Backspace and Enter are held too (a stray Enter in Finder could open a file).
- **Tempel too:** the Paste button is gated the same way (the notice says "Mac tidak sedang di kolom teks" instead of pretending to paste). Shortcuts, the virtual keyboard, and mouse clicks are NOT gated — they are meant to work outside text fields.
- **Fail-open:** if the check cannot be determined (AX error, no permission), the app allows typing as before and the pill shows "Memeriksa…". Detection: focused element role `AXTextField`/`AXTextArea`, or `AXEditable` true (covers contenteditable comment boxes in browsers). New message `text_focus`, polled every 2s while connected; Debug tab shows the state as well.
- Server: new `mac_text_focus()` (ctypes AX, no new dependency) + `text_focus` handler + `NSWorkspace` frontmost-app name; app: `TransportManager` (poll + gate in `sendText`) + `NativeTypeView` (pill + gate) + Debug row; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.16 — Background operation (2026-12-06)

- **Tetap jalan di latar belakang** (new toggle in Setup): the app stays alive in the background with silent audio (a 1-second silent WAV looped at volume 0), so the socket stays connected and clipboard sync keeps working even when RemoteKey is not open — copy on the iPhone while using another app and it still lands on the Mac clipboard. Off by default.
- **Safety net:** a periodic background refresh (`BGAppRefreshTask`, ~15 min earliest) wakes the app to re-arm the keep-alive if iOS killed it under memory pressure and syncs any clipboard change that happened while the app was dead. The refresh is delayed by design (iOS decides the exact time) — the audio keep-alive is the instant path.
- **Honest costs:** the keep-alive costs battery (the app never sleeps), and iOS can still kill the app when memory is tight. Silent-audio keep-alive would be rejected in App Store review — it is acceptable here because RemoteKey is sideloaded for personal use only, not distributed on the App Store.
- Server unchanged (app-only release). App: `TransportManager` (AVAudioSession + `AVAudioPlayer` keep-alive, `BGTaskScheduler` refresh, interruption re-arm) + the Setup toggle; README + CHANGELOG + FEATURES updated in the same push.

## v1.6.15 — Auto clipboard sync iPhone -> Mac (2026-12-06)

- **Salin otomatis ke Mac** (new toggle in Setup, the reverse of v1.6.14): once turned on, every time you copy text on the iPhone it lands on the Mac clipboard by itself — just ⌘V on the Mac, no Tempel tap, no typing. The server sets the Mac pasteboard via `pbcopy` on a new `clipboard_set` message.
- **One honest iOS limit, stated in the app:** iOS gives no app a background clipboard watcher, so RemoteKey must be open when you copy — or opened right after. The app watches for pasteboard changes while running and checks once more every time it becomes active, so copy in WhatsApp → open RemoteKey → the Mac has it within a moment. No polling: iOS shows a "pasted from ..." banner on every pasteboard read, so the app reads only on real changes.
- **No echo loops:** both directions remember the last synced text — a text the Mac just pushed to the iPhone is never pushed back to the Mac, and vice versa (server-side `state["last"]`, app-side `lastClipboardText`). Texts over 256 KB are skipped on both sides.
- Server: new `clipboard_set` message + `set_mac_clipboard` (pbcopy); app: `RemoteMessage.clipboardSet` + `TransportManager.checkIPhoneClipboard` (pasteboard-change + become-active observers) + the Setup toggle; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.14 — Auto clipboard sync Mac -> iPhone (2026-12-06)

- **Salin otomatis dari Mac** (new toggle in Setup): once turned on, every time you copy text on the Mac it lands in the iPhone clipboard by itself — just long-press → Paste in any iOS app (Messages, Notes, Safari, anywhere), no more tapping Ambil. The server watches `pbpaste` every 2 seconds and pushes only when the text actually changes; an empty Mac clipboard never wipes the iPhone clipboard, and texts over 256 KB are skipped. Off by default — with the toggle off, the manual Ambil button works exactly as before.
- Server: new `clipboard_sync` message (`{"type":"clipboard_sync","enabled":true/false}`, per-client, forgotten on disconnect) + a `clipboard_sync_loop` thread next to the Now Playing poller (costs nothing while sync is off); the app re-sends its saved preference on every welcome, so the toggle survives reconnects and app restarts. The server needs the one-liner re-run on the Mac; the app only needs the new IPA.
- App: `RemoteMessage.clipboardSync` + `TransportManager.setClipboardSync` + the Setup toggle; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.13 — Screen tab: scroll, tap-to-type, live cursor, fullscreen (2026-12-06)

- **Two-finger scroll on the Layar tab**: drag with two fingers on the screenshot to scroll the Mac's screen content (web pages, documents, Finder lists) — same natural direction as the Mac trackpad (drag up to scroll down). The picture refreshes automatically when the drag ends so the scrolled content shows. Uses the existing `scroll` message (the one the trackpad already sends).
- **Tap-to-type in the Layar tab**: tapping the screenshot (e.g. Chrome's URL bar) now also brings up the iPhone keyboard right there in the Screen tab — type directly without switching to the Ketik tab, Enter to submit. A "Selesai" button above the keyboard dismisses it. The type field lives under the screenshot; the page scrolls so the field stays visible while typing.
- **Live cursor marker**: while dragging (or right after a tap), a small cursor arrow is drawn on the screenshot at the finger's position — the Mac cursor itself, live, since drag positions are absolute. The marker hides when a fresh screenshot arrives (the real cursor is in the photo).
- **Fullscreen Screen tab**: the ⛶ button next to the zoom controls opens the Mac screen edge-to-edge (portrait or landscape), with floating keyboard and close buttons. All gestures work the same; tapping a text field opens the type bar at the bottom.
- App-only change (the server is unchanged — no one-liner re-run needed, just install the new IPA); README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.12 — Launcher restores minimized windows + confirmation keys (2026-12-06)

- **Fixed the app launcher again**: `reopen` alone did not reliably restore minimized windows, so a running app whose only windows were minimized still looked dead from the shortcut. The server now also un-minimizes every window of the app via System Events after `activate` + `reopen` (activate → reopen → un-minimize all windows).
- **Confirmation keys** (Shortcut tab, new "Konfirmasi" section): Enter and Esc tiles, so after any shortcut that pops a macOS confirmation dialog (e.g. Empty Trash) you can confirm with Enter or cancel with Esc right there, without switching to the Keyboard tab. Both are plain key messages (Return 36 / Esc 53) — no new protocol.
- Server: `launch_app` gains the un-minimize step; app: "Konfirmasi" section in ShortcutMenuView; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.11 — Kill App shortcut (2026-12-05)

- **Kill App tile** (Shortcut tab, Mac section): one tap force-quits the frontmost Mac app (SIGKILL, like the Force Quit window), with a confirmation alert first because unsaved work is lost. The server finds the frontmost app itself — the client never sends a process name — and system processes (loginwindow, WindowServer, Dock, SystemUIServer) can never be killed. Handy together with the launcher: kill a stuck app, then tap its tile to open it fresh.
- Server: new `kill_front` message; app: `RemoteMessage.killFront` + tile + confirmation alert; README + CHANGELOG + FEATURES + PROTOCOL updated in the same push.

## v1.6.10 — App launcher reopens running apps (2026-12-05)

- **Fixed the app launcher**: tapping a shortcut for an already-running app did nothing visible when that app had no window open (closed or minimized) — Finder included, which showed nothing at all. Plain `activate` only brings the app forward; the server now also sends `reopen` (the Dock-click event) right after it, so the app opens a window when it has none visible and restores minimized windows. No need to quit the app first anymore.
- Server-only change (the app itself is untouched, but the version still bumps so the release carries the fixed server); README + CHANGELOG + FEATURES updated in the same push.

## v1.6.9 — Screen image fits + zoom (2026-12-05)

- **Fixed the oversized screen image**: v1.6.8's raw `UIImageView` sized itself to the screenshot's pixels (1200 pt wide) and overflowed the phone screen, showing a huge cropped picture. The image is now forced to fit the screen width (`aspectRatio` fit + `UIScrollView`-sized image view).
- **Zoom**: pinch 1–4×, double-tap to toggle 2×, or use the − / + buttons under the picture (tap the % to reset to 100%). While zoomed, a one-finger drag pans the picture instead of moving the cursor; taps still click at the tapped point, and the zoom level survives screenshot refreshes.
- Client-side only — no server or protocol change; README + CHANGELOG + FEATURES updated in the same push.

## v1.6.8 — Control the Mac screen from the app (2026-12-05)

- **Interactive Screen tab**: the screenshot is now touchable — tap it to click the Mac at that point, drag to move the cursor, two-finger tap to right-click. The picture refreshes automatically after each tap/drag so the result is visible. Still a still image per refresh, not live video.
- **Remote access via Tailscale**: the app already connects to any IP, so a Mac at home can be controlled from the office — install Tailscale on the Mac + iPhone (same account), type the Mac's `100.x` Tailscale IP in the manual IP field. README has the steps; Bonjour does not cross the tunnel, and port 8899 must not be port-forwarded to the internet.
- Server: new `screen_tap` / `screen_move` messages (fractions 0–1 of the main display, mapped with `CGDisplayPixelsWide/High`); README + PROTOCOL + FEATURES updated in the same push.

## v1.6.7 — Real media keys + faster trackpad (2026-12-05)

- **Volume / brightness / media keys now work**: they are posted as real macOS system-defined media-key events (AppKit `NSEvent`, the same path a physical keyboard uses) via a new `{"type":"media","name":"..."}` message. Before this, brightness sent plain F1/F2 keycodes — which never adjust brightness on any Mac — and volume sent plain keycodes 72/73/74, which the Hackintosh ignored.
- **Trackpad less laggy**: TCP_NODELAY on both ends (server socket + iPhone connection), so small mouse moves are sent immediately instead of waiting for Nagle's delayed-ACK timer. Note: the Hackintosh WiFi itself measures ~132 ms ping, so some lag remains while on that network.
- **Bonjour discovery debugged**: the browser restarts on every connect attempt, and failed searches/resolves are now logged to the Debug tab instead of failing silently. Manual IP in Setup remains the fallback.
- **Docs**: README now has a macOS Permissions section (Accessibility + Input Monitoring for Terminal/Python, Screen Recording for `python3.14`, Local Network on the iPhone, manual-IP fallback).
- Server now also needs `pyobjc-framework-Cocoa` (AppKit) — installed automatically when you re-run the one-liner. **Re-run the one-liner on the Mac after updating the app**, or the server will not know the new `media` message.

## v1.6.6 — Debug tab (2026-12-05)

- New 8th tab **Debug**: connection status + ping latency (from `pong`), messages sent vs acks received + last ack, server status box (Accessibility OK/BELUM, uptime, key/text/click/mouse counters, clients, last message), buttons "Minta Status Server" / "Tes Ketik 'tes'" / "Cek USB" (TCP probe of `172.20.10.2`–`.4` port 8899), timestamped 80-line log.
- Server: Accessibility check via `AXIsProcessTrusted()`, `[izin]` verdict printed at startup, answers `debug` with `debug_status`, acks every `key`/`text`/`click`, global counters + `[msg]` log per non-mouse message.
- Setup screen: Bonjour header now follows discovery state.
- CI: workflow now publishes a **versioned release** (tag `vX.Y.Z`) in addition to the rolling `latest` release.
- Run #141 green (IPA 770,285 bytes, sha `b2b3830f…c595`); run #142 green, release v1.6.6 published (IPA sha `b9e7b96e…8bab`).

## v1.6.5 — Shortcut tiles no longer swallow scrolling (2026-12-04)

- Root cause: the tile press highlight used a zero-distance drag gesture that claimed every touch. Fix: `ButtonStyle`-based press highlight. Keyboard keys intentionally still fire on press-down.
- Run #123 green (IPA 745,468 bytes, sha `55efd46e…1d`).

## v1.6.4 — USB fix + heartbeat + UTF-8-safe receive (2026-12-04)

- USB mode scans `172.20.10.2`, `.3`, `.4` + Bonjour hosts. `172.20.10.1` (the iPhone itself on the hotspot network) is no longer tried as a target.
- Heartbeat `ping` every 15 s, server replies `pong`; connect timeouts 2 s → 3 s.
- Receive buffer split on newline bytes, decoded per complete line — fixes disconnects when a multi-byte character split across TCP chunks.
- Run #120 green (IPA 746,884 bytes, sha `15d9de3c…8a`).

## v1.6.3 — Brighter app icon (2026-12-04)

- Same Logo B design, brightness 1.45× on the 1024 master, all 14 sizes regenerated.
- Run #110 green (IPA 744,493 bytes, sha `c9a29cc9…ee583`).

## v1.6.2 — Ketik tab (2026-12-03)

- Type with the native iPhone keyboard: every keystroke is sent live to the Mac (backspace deletes there too). Autocorrect and auto-capitalization off; Enter and Clear buttons included.
- Run #108 green (IPA sha `71f029b2…d9409`).

## v1.6.1 — Tab chips + tagline (2026-12-03)

- Six-tab segmented picker (labels truncated) replaced by a horizontally scrollable chip row that auto-scrolls to the active tab.
- Header tagline: "Turn your iPhone into a mouse & keyboard for Mac"; About sheet fully in English.
- Run #104 green (IPA sha `59ead462…f9c8c`).

## v1.6.0 — Screen, gestures, power, launcher, clipboard, slides, custom shortcuts (2026-12-03)

- **Layar tab:** screenshot of the Mac display (server `screencapture` → downscaled to max 1200 px; needs Screen Recording permission).
- **Three-finger trackpad gestures:** swipe up = Mission Control, left/right = switch desktop, down = App Exposé; pinch = zoom (Cmd + / Cmd −).
- **Mac power controls:** Lock, Sleep, Restart, Shut Down (restart/shutdown ask for confirmation).
- **App launcher:** 15-app allowlist, one-tap tiles.
- **Clipboard both ways:** Tempel (iPhone → Mac) and Ambil (Mac → iPhone).
- **Presentation mode (Slide tab):** Previous/Next, Black Screen (B), White Screen (W), Start (F5), End (Esc) for Keynote and PowerPoint.
- **Custom shortcuts:** record your own key combinations as tiles (UserDefaults JSON).
- Run #100 green (IPA sha `ae6133c3…`).

## v1.5.4 — Complete emoji browser (2026-12-03)

- Official `emoji-test.txt` (Unicode 18.0): 3,963 fully-qualified emoji, 9 groups, 98 subgroups, Indonesian labels, Recently Used row.
- Run #84 green.

## v1.5.3 — Symbols tab (2026-12-03)

- Symbols tab: punctuation, currency, quotes, and other symbols typed as literal text.
- Server fix: `type_text` computes length in UTF-16 units so astral-plane emoji are not truncated.

## v1.5.2 — Stray padding removed (2026-12-03)

- Removed a stray `.padding(.top, 60)` in the keyboard branch (shipped inside v1.5.3+).

## v1.5.1 — Trackpad height fix (2026-12-03)

- `.frame(maxHeight:)` does not expand a view; fix is `.frame(minHeight:)` — iPad 480 pt, iPhone portrait 400 pt, landscape 280 pt.

## v1.5.0 — Remote/Setup split (2026-12-03)

- New Setup screen holds all connection UI; Remote shows a compact status pill (tap → Setup), media row, then tabs.

## v1.4.1 — App icon fixed (2026-12-03)

- A 1024-only app icon set produced no device icons. Fix: full 14-size icon set, `CFBundleIconName: AppIcon` + `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon` in `project.yml`, Contents.json 1024 idiom `"ios-marketing"`.

## v1.4.0 — Liquid Glass redesign (2026-12-03)

- iOS 26 / macOS 26 style redesign (`.ultraThinMaterial` glass cards, blue → indigo → purple accent) + adaptive iPhone/iPad layout. Glass is reproduced with Material so it renders on iOS 16–26.

## v1.3.4 — Full MacBook keyboard (2026-12-03)

- Fn key (globe), Cmd + Option on both sides of Space, inverted-T arrows, Fn+arrows = Home/End/PgUp/PgDn, Fn+Delete = forward delete.

## v1.3.3 — Hold-to-apply modifiers (2026-12-03)

- Hold a modifier + tap a key = real shortcut; quick tap = sticky (one key); double tap = lock.

## v1.3.2 — Force Quit + 66 shortcuts (2026-12-03)

- Force Quit pill (⌘⌥Esc) + 66 shortcut tiles in the Quick Shortcuts tab.

## v1.3.1 — Shift/Caps case display (2026-12-03)

- Shift / Caps Lock changes letter key display case (and symbols to their shifted form).

## v1.3 — Touch Bar extended (2026-12-03)

- Now Playing from YouTube / YouTube Music (front Safari/Chrome tab title), mpv via IPC socket (live subtitle line), QuickTime title. Musixmatch cannot be a lyrics source (no API exposed).

## v1.2 — Touch Bar (2026-12-03)

- MacBook Pro-style strip above the keyboard: Now Playing from the Music app (including lyrics) and Spotify (without lyrics), media/brightness keys.

## v1.1 — Polish (2026-12-02)

- Aesthetic UI, haptics + iOS-style key popup, status card, trackpad cursor + click buttons, Bonjour server list, sensitivity slider, media keys, clipboard paste, Quick Shortcuts tab.
- App icon: Logo B (dark trackpad + white cursor arrow), chosen by the author.

## v1.0 — First working build (2026-12-02)

- iPhone as keyboard + trackpad for Mac over WiFi/USB, Bonjour discovery, 6-digit pairing + token, Mac server (Quartz injection, LaunchAgent auto-start). Run #4 green; first install on a real iPhone.
