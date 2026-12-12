# RemoteKey — Protokol (v1)

Satu protokol untuk dua transport. Yang berubah cuma jalur jaringannya,
isi pesannya sama persis.

- Transport: TCP, satu koneksi per sesi, pesan = 1 baris JSON + `\n`
- Port default: **8899**
- Server listen: `0.0.0.0:8899` (jadi bisa dijangkau lewat WiFi MAUPUN
  interface USB tethering)
- Encoding: UTF-8

## Transport

| Mode | Jalur | IP tujuan |
|---|---|---|
| WiFi | iPhone dan laptop satu WiFi / LAN | IP LAN laptop, atau host Bonjour `_remotekey._tcp` |
| USB | Personal Hotspot via kabel | IP Mac di jaringan tethering: `172.20.10.2` (iPhone sendiri `172.20.10.1`), atau host Bonjour |
| Otomatis | Coba berurutan, yang pertama nyambung menang | 1) IP terakhir yang berhasil, 2) `172.20.10.2`–`.4` (USB), 3) IP WiFi manual, 4) host Bonjour |

Catatan penting: USB di sini BUKAN USB HID. iPhone tidak bisa jadi
keyboard USB. Kabel dipakai sebagai jaringan (tethering), server tetap
yang menyuntik input lewat API sistem.

## Plug-and-play (v1.1)

Tujuan: buka app = langsung jalan, tanpa ketik IP dan tanpa ketik
kode — kecuali sekali di awal untuk WiFi.

- **Buka app = auto-connect.** App langsung mencoba semua jalur
  SECARA PARALEL (IP terakhir, subnet USB `172.20.10.2`–`.4`, IP WiFi
  manual, host Bonjour). Yang pertama menjawab menang, sisanya
  dibatalkan. Kalau server belum jalan / kabel belum dicolok, app
  tetap mencari tiap 3 detik sampai ketemu — jadi colok kabel
  belakangan pun tetap nyambung sendiri.
- **WiFi tanpa ketik IP.** Server mengiklankan dirinya lewat Bonjour
  (`dns-sd -R RemoteKey _remotekey._tcp local 8899`), app menemukan
  laptop otomatis di LAN yang sama.
- **USB = auto-pair + kabel sebagai bukti.** Klien yang datang dari subnet tethering
  `172.20.10.x` terbukti pegang kabelnya secara fisik — sama
  seperti colok keyboard USB beneran — jadi koneksi USB langsung dipercaya tanpa
  token, bahkan saat token sudah tersimpan (v1.6.20: ini yang bikin keyboard
  extension tetap bisa konek walau App Group-nya hilang karena signing).
  Koneksi USB pertama (saat belum ada token) tetap dapat token seperti dulu.
  Ini TIDAK berlaku untuk WiFi: klien WiFi tanpa token tetap harus kirim kode 6 digit.
- **Setelah pairing pertama, semua koneksi berikutnya zero-touch**
  lewat token yang tersimpan (iPhone: UserDefaults, laptop:
  `~/.remote-key-token`).

Yang TIDAK bisa dibuat plug-and-play murni (jujur): iPhone tidak
bisa jadi keyboard USB/Bluetooth HID, jadi tetap butuh server ini
di laptop, dan server itu tetap hanya jalan setelah login. Kalau
mau benar-benar colok-dan-langsung-jalan bahkan di layar login /
BIOS / OpenCore picker, butuh dongle hardware (misal ESP32-S3 /
Raspberry Pi Pico yang tampil sebagai USB HID ke laptop, dan
iPhone ngomong ke dongle itu) — itu proyek hardware terpisah,
bukan app ini.

## Handshake & pairing

1. Client connect TCP.
2. Client kirim pertama:
   `{"type":"hello","token":"<token-atau-kosong>"}` — satu baris JSON.
3. Server:
   - Kalau token cocok dengan token yang tersimpan
     (`~/.remote-key-token` di laptop), balas
     `{"type":"welcome"}` dan sesi jalan.
   - Kalau token kosong/salah dan ini pairing pertama, server balas
     `{"type":"need_code"}`. Client kirim
     `{"type":"pair","code":"123456"}` dengan kode 6 digit yang tampil
     di server. Kalau cocok, server balas `{"type":"welcome","token":"<token-baru>"}`.
     Client simpan token itu (UserDefaults) untuk koneksi berikutnya.
   - Kalau kode salah, server tutup koneksi.

Kenapa begini: tanpa pairing, siapa saja satu WiFi bisa mengetik di
laptop. Jangan pernah menjalankan server tanpa pairing di jaringan
publik.

## Pesan (client -> server)

Semua pesan adalah keydown/keyup dan event mouse, BUKAN teks.
Itulah yang membuat shortcut, tombol F, dan kolom password bisa jalan.

```json
{"type":"key","code":8,"down":true,"mods":["cmd"]}
{"type":"key","code":8,"down":false,"mods":[]}
{"type":"mouse_move","dx":5,"dy":-3}
{"type":"click","button":"left","action":"down"}
{"type":"click","button":"left","action":"up"}
{"type":"click","button":"left","action":"double"}
{"type":"click","button":"right","action":"tap"}
{"type":"scroll","dx":0,"dy":-2}
{"type":"text","text":"halo dari iPhone"}
{"type":"release_all"}
{"type":"screenshot"}
{"type":"power","action":"lock"}
{"type":"launch","app":"Safari"}
{"type":"clipboard_get"}
{"type":"clipboard_sync","enabled":true}
{"type":"clipboard_set","text":"halo dari iPhone"}
{"type":"file_get"}
{"type":"file_begin","id":"<uuid>","name":"foto.jpg","size":123456,"uti":"public.jpeg","sha256":"<hex>","index":0,"count":1}
{"type":"file_chunk","id":"<uuid>","data":"<base64 192 KB>"}
{"type":"file_end","id":"<uuid>"}
{"type":"text_focus"}
{"type":"ping"}
{"type":"debug","cmd":"status"}
{"type":"media","name":"volumeup"}
{"type":"screen_tap","x":0.5,"y":0.5,"button":"left"}
{"type":"screen_move","x":0.5,"y":0.5}
{"type":"kill_front"}
```

- `code`: keycode macOS (lihat tabel di `server/remote_key_server.py`).
  Contoh: a=0, c=8, space=49, return=36, esc=53, delete=51,
  F1=122, F2=120, F3=99, F4=118, F5=96, F6=97, F7=98, F8=100,
  F9=101, F10=109, F11=103, F12=111, left=123, right=124,
  down=125, up=126.
- `mods`: subset dari `["shift","ctrl","alt","cmd","fn"]`.
  Di sisi iPhone, Alt = Option macOS, Win/Cmd = Command macOS.
  Modifier di keyboard iPhone (v1.3.3) bisa DITAHAN — tahan ⌘, tap V
  = Cmd+V beneran, dan berlaku untuk semua tombol selama ditahan —
  atau di-tap sekali (sticky, berlaku 1 tombol) / 2x (kunci). Format
  pesan di kabel tidak berubah: `mods` yang sama dikirim di tiap key.
  Fn (v1.3.4, baru): tombol Fn di baris bawah + Cmd/Option kanan;
  Fn+←/→/↑/↓ di-remap di iPhone jadi Home/End/PgUp/PgDn dan
  Fn+⌫ jadi hapus ke depan (keycode 117) — flag fn tidak ikut
  dikirim untuk tombol itu. Fn+F-key dikirim dengan flag fn
  (`kCGEventFlagMaskSecondaryFn`) seperti keyboard Mac asli.
- `button`: `left`, `right`, `middle`.
- `action`: `down`, `up`, `tap` (down+up), `double` (2x tap).
- `text` (v1.1, baru): tempel teks clipboard sebagai ketikan Unicode
  di Mac (`CGEventKeyboardSetUnicodeString`). Contoh:
  `{"type":"text","text":"halo dari iPhone"}`. Bukan keydown/keyup
  per huruf — satu pesan untuk seluruh string.
- `screen_tap` / `screen_move` (v1.6.8): kontrol layar dari tab Layar —
  tap di screenshot = klik di titik itu di Mac, geser = gerakin kursor.
  `x`/`y` adalah fraksi 0–1 dari layar utama Mac (server memetakan ke
  piksel via `CGDisplayPixelsWide/High`). `button`: `left` (tap 1 jari)
  atau `right` (tap 2 jari). Server membalas
  `{"type":"ack","for":"screen_tap","x":...,"y":...}`.
- `scroll` (v1.6.13): geser 2 jari di tab Layar = scroll konten layar
  Mac (`dx`/`dy` = delta jari × 2.0, arah natural seperti trackpad:
  geser ke atas = scroll ke bawah). Pesan yang sama dipakai trackpad
  (geser 2 jari). Tidak di-ack (terlalu sering). Ketik langsung di tab
  Layar (v1.6.13) tidak menambah pesan — ketuk gambar memfokuskan
  kolom ketik app, yang mengirim `text` / `key` seperti tab Ketik;
  layar penuh juga tidak menambah pesan.
- `media` (v1.6.7): tombol media macOS beneran (volume / kecerahan /
  putar / berikut / sebelum) — dikirim sebagai
  `{"type":"media","name":"volumeup"}`, server membalas
  `{"type":"ack","for":"media","name":"volumeup"}`. Nama: `volumeup`,
  `volumedown`, `mute`, `play`, `next`, `previous`, `brightnessup`,
  `brightnessdown`. Server mem-posting-nya sebagai event
  NSSystemDefined (AppKit) — jalur yang sama dengan keyboard fisik.
  Cara lama (v1.1–v1.6.6) mengirim keycode biasa (volume 72/73/74,
  kecerahan = F1/F2) TIDAK jalan: F1/F2 tidak pernah mengatur
  kecerahan, dan keycode volume diabaikan Hackintosh.
- `release_all`: client WAJIB kirim saat disconnect / app ke background,
  server melepas semua tombol dan klik yang masih tertahan.
- `screenshot` (v1.6.0): minta foto layar Mac. Server memotret lewat
  `screencapture`, mengecilkan ke maks 1200px (JPEG), dan membalas
  `{"type":"screenshot","data":"<base64>"}` — atau
  `{"type":"screenshot","error":"..."}` kalau gagal. Butuh izin
  Screen Recording untuk Terminal / Python di Mac.
- `power` (v1.6.0): `{"type":"power","action":"lock|sleep|restart|shutdown"}`.
  Lock pakai CGSession, sleep pakai `pmset sleepnow`, restart/shutdown
  pakai AppleScript System Events.
- `launch` (v1.6.0): `{"type":"launch","app":"Safari"}` — hanya app di
  allowlist server (`ALLOWED_APPS`) yang bisa diaktifkan, jadi client
  tidak bisa menjalankan perintah sembarangan lewat server ini.
  v1.6.10: setelah `activate` server juga mengirim `reopen` (event
  klik Dock) supaya app yang sedang jalan tapi tidak punya jendela
  terlihat tetap dibukakan jendelanya. v1.6.12: setelah itu server
  juga mengembalikan semua jendela yang minimize lewat System
  Events (`set minimized of every window to false`) — `reopen`
  saja tidak selalu mengembalikan jendela minimize.
- `kill_front` (v1.6.11): `{"type":"kill_front"}` — paksa tutup app
  yang sedang aktif di Mac (SIGKILL, seperti Force Quit). Server yang
  mencari sendiri app paling depan, jadi client tidak pernah mengirim
  nama proses; server membalas `{"type":"ack","for":"kill_front",
  "app":"<nama>"}` atau error. Proses sistem (loginwindow,
  WindowServer, Dock, SystemUIServer) tidak pernah bisa di-kill.
- `clipboard_get` (v1.6.0): minta isi clipboard Mac. Server membaca
  `pbpaste` dan membalas `{"type":"clipboard","text":"..."}`. Dipakai
  app (tombol Ambil) dan — sejak v1.6.21 — keyboard extension juga
  (tombol 📋 di halaman navigasi), satu kali per ketukan; balasan
  kosong (clipboard Mac kosong) diabaikan keyboard.
- `mouse_move` dari keyboard (v1.6.22): keyboard extension juga
  mengirim `{"type":"mouse_move","dx":N,"dy":N}` — swipe dua jari
  di mana pun di keyboard (×1.5). Tidak seperti `text`/`key` dari
  keyboard, pesan ini TIDAK digate filter text-field: kursor mouse
  jalan di mana pun di Mac. Snippet, bahasa saran, dan skin tone
  adalah logika lokal keyboard (App Group) — tidak ada pesan
  protokol baru untuk ketiganya.
- `clipboard_sync` (v1.6.14): `{"type":"clipboard_sync","enabled":true/false}`
  — app minta server mendorong perubahan clipboard Mac otomatis (atau
  berhenti). Server memantau `pbpaste` tiap 2 detik dan mengirim
  `{"type":"clipboard","text":"..."}` hanya saat teks berubah dan tidak
  kosong; teks di atas 256 KB dilewati. Per-client, dilupakan saat
  disconnect — app mengirim ulang preferensinya yang tersimpan tiap
  welcome.
- `clipboard_set` (v1.6.15): `{"type":"clipboard_set","text":"..."}` —
  app mendorong clipboard iPhone ke Mac (auto-sync iPhone -> Mac).
  Server menulis pasteboard Mac via `pbcopy` (jadi ⌘V di Mac
  menempelkannya) dan membalas `{"type":"ack","for":"clipboard_set"}`
  atau error; teks di atas 256 KB ditolak. Server juga mencatat
  teksnya sebagai `state["last"]` supaya loop sync tidak
  mengembalikannya ke iPhone yang sama.
- File/foto manual (v1.10.0): tombol **Kirim File** / **Ambil File**
  di tab Remote — bukan auto-sync (pilihan user, supaya file besar
  tidak terkirim tanpa sengaja). `{"type":"file_get"}` meminta
  server mengirim file/gambar di pasteboard Mac; arah sebaliknya
  app mengirim file/foto di pasteboard iPhone. Format transfer
  sama dua arah: `file_begin {id,name,size,uti,sha256,index,count}`
  → `file_chunk {id,data}` (base64, 192 KB mentah per baris) →
  `file_end {id}`; penerima membalas `file_ack`/`file_error`
  setelah ukuran + SHA-256 cocok dan pasteboard ditulis. Maks
  100 MB per file; copy banyak file = satu batch berurutan,
  pasteboard ditulis sekali setelah semua sampai. Di Mac file
  mendarat di `~/Downloads/RemoteKey/` lalu pasteboard diisi file
  URL (+ data gambar untuk file gambar, jadi ⌘V di Finder jadi
  file dan di app chat/dokumen jadi gambar). Di iPhone file
  mendarat di Application Support/RemoteKeyInbox dan pasteboard
  diisi item provider per file (tekan lama → Tempel di Files).
  Loop sync teks melewati pasteboard yang berisi file (v1.10.0)
  supaya path file tidak menimpa file yang baru diterima.
- Relay web (v1.11.0): server Mac juga bisa menyambung **keluar**
  ke relay di VPS (`relay/server.js`, path `/rk/`, folder/service
  terpisah dari CamMonitor) dan menjembatani relay ke soket
  lokalnya sendiri — pesan protokolnya sama persis, yang berubah
  cuma jalurnya. Di relay: pengunjung web yang **belum login =
  read-only** (hanya menerima `screenshot`, semua pesan kontrolnya
  dibuang di relay); yang sudah login = controller penuh.
  Handshake relay: `{"type":"relay_hello","role":"mac","token":...}`
  dari Mac, `{"type":"relay_hello","role":"web","token":...}` dari
  browser (token sesi login, boleh kosong = viewer).
- `relay_viewers` (v1.12.0, relay -> Mac):
  `{"type":"relay_viewers","count":n}` — jumlah penonton web;
  bridge Mac menerjemahkannya jadi `screen_stream` lokal.
- `voice` (v1.13.0, web -> relay -> web lain + Mac):
  `{"type":"voice","data":<pcm int16 mono 16kHz b64>}` — potongan
  mic ±256 ms; relay meneruskannya ke penonton web lain (termasuk
  read-only, keputusan pemilik) dan ke Mac, yang memainkannya di
  speaker. `mac_audio` (v1.13.0, Mac -> relay -> semua web):
  format sama, audio sistem Mac dari ScreenCaptureKit; broadcast
  seperti `screenshot`. `mac_mic` (v1.13.1): format sama, mic
  Mac (AirPods/headset/built-in, AVAudioEngine input tap).
- `screen_stream` (v1.12.0, klien -> server Mac):
  `{"type":"screen_stream","on":true,"fps":10}` — server mem-push
  frame `{"type":"screenshot","data":<jpeg b64>,"live":true}`
  terus-menerus (capture in-process, frame identik di-skip,
  heartbeat 1 frame/detik). `on:false` menghentikan stream.
  Relay lama/server lama: relay meminta `screenshot` biasa bila
  tidak ada frame masuk selama 3 detik selama ada penonton.
- `text_focus` (v1.6.17): `{"type":"text_focus"}` — app menanyakan
  apakah Mac sedang di kolom teks yang bisa diedit. Server mengecek
  elemen fokus via Accessibility API (role `AXTextField`/`AXTextArea`
  atau `AXEditable` true) dan membalas
  `{"type":"text_focus","focused":true/false/null,"app":"Notes","role":"AXTextArea"}`.
  `focused` null = tidak bisa ditentukan (app menganggap boleh).
  App mem-poll tiap 2 detik selagi terhubung; dipakai gerbang ketik
  (Ketik/Layar/Tempel) + pill status. v1.6.18: ketikan yang ke-block
  DIBUANG (bukan ditahan seperti v1.6.17) — begitu Mac di kolom teks,
  ketikan BARU langsung muncul. Keyboard extension (v1.6.18) memakai
  pesan yang sama lewat koneksinya sendiri (bukan soket app).
- `ping` (v1.6.4): heartbeat — app mengirim satu tiap 15 detik saat
  tersambung, server membalas `{"type":"pong"}`. Menjaga soket tetap
  hidup melewati AP/router yang memutus koneksi idle, dan membuat
  soket mati cepat ketahuan.
- `debug` (v1.6.6): `{"type":"debug","cmd":"status"}` — app minta
  status server untuk tab Debug. Server membalas
  `{"type":"debug_status","accessibility":true/false/null,"quartz":true,
  "pid":1234,"uptime":123,"messages":42,"keys":10,"texts":2,"clicks":5,
  "mouse":300,"clients":1,"last_message":"key 23:44:10"}`.
  `accessibility` = hasil `AXIsProcessTrusted()` untuk proses server
  itu sendiri — false berarti macOS membuang semua injeksi diam-diam.

## Server -> client

```json
{"type":"welcome"}
{"type":"welcome","token":"<token-baru>"}
{"type":"need_code"}
{"type":"error","message":"..."}
{"type":"now_playing","source":"Music","state":"playing","title":"...","artist":"...","album":"...","lyrics":"..."}
{"type":"screenshot","data":"<base64 JPEG>"}
{"type":"clipboard","text":"..."}
{"type":"file_begin","id":"<uuid>","name":"foto.jpg","size":123456,"uti":"public.jpeg","sha256":"<hex>","index":0,"count":1}
{"type":"file_chunk","id":"<uuid>","data":"<base64 192 KB>"}
{"type":"file_end","id":"<uuid>"}
{"type":"file_ack","id":"<uuid>","name":"foto.jpg"}
{"type":"file_error","message":"Clipboard Mac tidak ada file/foto"}
{"type":"pong"}
{"type":"ack","for":"key","code":0,"down":true}
{"type":"debug_status","accessibility":true,"quartz":true,"pid":1234,"uptime":123,"messages":42,"keys":10,"texts":2,"clicks":5,"mouse":300,"clients":1,"last_message":"key 23:44:10"}
```

- `ack` (v1.6.6): server membalas tiap pesan `key` / `text` / `click`
  dengan `{"type":"ack","for":"key","code":0,"down":true}` — bukti pesan
  SUDAH sampai ke server. Mouse/scroll tidak di-ack (terlalu sering).
  Kalau ack tidak pernah datang padahal app "Terhubung", pesannya tidak
  sampai (soket mati / server lama).
- `debug_status` (v1.6.6): jawaban atas `debug` — lihat di atas.
- `now_playing` (v1.2, Touch Bar; sources extended in v1.3): pushed by
  the server every 4 seconds to each connected client, but only when
  something changed. Sources, in priority order (the first source
  whose state is `playing` wins; if all are only paused, the first
  paused one is reported):
  1. **Music app** (AppleScript) — title, artist, album, `lyrics`
     (the track's stored lyrics; empty when the track has none).
  2. **Spotify** (AppleScript) — title, artist, album; no lyrics.
  3. **mpv** (JSON IPC socket `/tmp/mpvsocket`, requires starting mpv
     with `--input-ipc-server=/tmp/mpvsocket`) — title and the live
     subtitle line in `subtitle` (current `sub-text`, empty when no
     subtitle is showing).
  4. **QuickTime Player** (AppleScript) — front document title only.
  5. **Safari / Google Chrome** — the front tab's title when it is a
     YouTube or YouTube Music page (title, and artist for YouTube
     Music when the tab title carries it). Pause state cannot be
     detected from a tab title, so browser sources are always
     reported as `playing` while the tab is frontmost.
  `state` is `playing` / `paused` / `stopped` (nothing playing at all
  is sent as `{"type":"now_playing","state":"stopped"}`).
  Musixmatch is deliberately not a source: its Mac app displays synced
  lyrics on screen but exposes no lyrics (and no AppleScript
  dictionary) to other apps, so there is nothing for the server to
  read from it. To see lyrics in the Touch Bar, play the same song
  in the Music app.

## Batasan yang jujur

- Server jalan sebagai aplikasi user (LaunchAgent) = hanya aktif
  SETELAH login. Untuk layar login pertama, app ini tidak bisa
  dipakai. Solusi login pertama tetap: keyboard USB sekali, atau
  Accessibility Keyboard yang sudah diaktifkan dari dalam.
- iPhone harus tetap foreground dan layar menyala selama dipakai.
  Kalau iPhone terkunci lama, iOS men-suspend socket dan koneksi putus.
  Di app, nyalakan `isIdleTimerDisabled` selama sesi aktif.
- Server macOS butuh izin Accessibility + Input Monitoring
  (System Settings > Privacy & Security). Tanpa itu, macOS memblokir
  semua injeksi input.
