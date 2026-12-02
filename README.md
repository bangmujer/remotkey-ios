# RemoteKey — iPhone jadi mouse + keyboard (WiFi + USB, 1 app)

Plug-and-play: buka app = langsung cari & sambung sendiri.
Colok kabel USB + buka app = langsung jalan tanpa kode pairing
(kabel = bukti fisik, lihat `PROTOCOL.md`).

Satu app iPhone, dua jalur, pilih otomatis atau manual:

- **WiFi**: iPhone + laptop satu jaringan
- **USB**: Personal Hotspot via kabel (bukan USB HID — kabel dipakai
  sebagai jaringan, server tetap yang menyuntik input)
- **Otomatis**: coba IP terakhir → gateway USB `172.20.10.1` →
  IP WiFi manual → host Bonjour, yang pertama nyambung menang

Isi app: trackpad (tap = klik kiri, tap 2 jari = klik kanan,
double tap = double klik, geser 2 jari = scroll) + keyboard full
(F1–F12, Esc, panah, Delete, modifier sticky Shift/Ctrl/Alt/Cmd,
bar shortcut Copy/Paste/Cut/Undo/Cmd+Tab/Spotlight).

## Baru di v1.1

- **Keyboard ala iOS**: tombol yang ditekan muncul popup besar di
  atas tombol + haptic ringan; label tidak ada lagi yang terpotong
  ("shift" jadi simbol ⇧, "Tab App" jadi "Cmd Tab"); modifier aktif
  jelas (biru + 🔒 kalau terkunci, • kalau sticky sekali pakai).
- **Kartu status**: titik hijau/merah, status + transport/IP aktif,
  tombol Sambung/Putus di dalam kartu; header baru dengan logo
  keyboard + tagline.
- **Server ditemukan**: server Bonjour yang ketemu di WiFi muncul
  sebagai daftar yang bisa di-tap untuk langsung sambung; teks
  bantuan USB jadi DisclosureGroup yang bisa dilipat.
- **Trackpad berkursor**: titik kursor biru mengikuti jari di area
  trackpad, plus tombol Klik Kiri / Klik Kanan di bawahnya; ada
  slider sensitivitas 0,5x–2,0x (tersimpan, berlaku untuk gerak
  dan scroll).
- **Tombol media**: Volume − / + / Mute / Play-Pause (keycode
  73 / 72 / 74 / F8=100).
- **Tempel**: tempel teks clipboard iPhone ke Mac sebagai ketikan
  (pesan baru `{"type":"text","text":"..."}` di `PROTOCOL.md`).
- **AppIcon**: logo B — trackpad gelap dengan kursor panah putih
  (`ios/RemoteKey/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`,
  1024x1024; ganti file itu saja kalau mau ganti logo).

Protokol lengkap: lihat `PROTOCOL.md` (TCP port 8899, pesan JSON per
baris, pairing kode 6 digit + token).

## 1. Server di laptop (macOS / Hackintosh)

Cara paling gampang (sekali klik, pasang auto-start + buka panel izin):

```bash
cd server
bash install.sh
```

Atau manual:

```bash
cd server
pip3 install -r requirements.txt   # pyobjc-framework-Quartz
python3 -u remote_key_server.py
```

Saat pertama jalan, server mencetak kode pairing 6 digit. Masukkan
kode itu sekali di app iPhone, setelah itu app memakai token yang
tersimpan otomatis.

**Izin wajib** (tanpa ini injeksi diblokir macOS):
System Settings > Privacy & Security > Accessibility + Input
Monitoring → izinkan Terminal / Python yang menjalankan server.

**Auto-start setelah login** (opsional):
copy `server/com.remotekey.server.plist` ke
`~/Library/LaunchAgents/`, ganti `/Users/MUJER` di dalamnya dengan
username macOS kamu, lalu:
```bash
launchctl load ~/Library/LaunchAgents/com.remotekey.server.plist
```

## 2. App di iPhone

Buka folder `ios/` di Xcode (di Hackintosh kamu), buat project iOS
baru (App, SwiftUI, nama RemoteKey), lalu tambahkan semua file
`.swift` dari `ios/RemoteKey/` ke target app. Build & run ke iPhone
(kabel atau WiFi Xcode).

Di app (plug-and-play: buka app langsung auto-connect, tidak perlu
tap Sambung kecuali habis tap Putus manual):
1. Pilih transport di atas: **Otomatis / WiFi / USB** — Otomatis
   adalah default dan mencoba semua jalur paralel
2. Mode WiFi: isi IP LAN laptop sekali, tap Simpan
   (atau jalankan di laptop `dns-sd -R RemoteKey _remotekey._tcp local 8899`
   supaya app menemukan laptop via Bonjour)
3. Mode USB: nyalakan Personal Hotspot di iPhone, colok kabel,
   tap Trust kalau muncul, lalu Sambung — app akan connect ke
   `172.20.10.1:8899`
4. Mode Otomatis: tidak perlu pilih, app mencoba semua jalur di atas
   berurutan
5. Kalau diminta kode pairing, isi kode dari server, tap Pair
6. Pindah tab Trackpad / Keyboard dan pakai

## 3. Catatan jujur

- Server jalan setelah login (LaunchAgent). App ini **tidak bisa
  membuka layar login pertama** — login pertama tetap butuh keyboard
  USB sekali, atau Accessibility Keyboard yang sudah diaktifkan
  dari dalam.
- iPhone harus tetap foreground dan layar menyala selama dipakai.
- iPhone TIDAK bisa jadi keyboard Bluetooth/USB HID — semua jalur
  (WiFi dan USB) tetap lewat server ini.
- Jangan jalankan server di WiFi publik tanpa pairing.

## Struktur

```
iphone-remote-keyboard/
  README.md
  PROTOCOL.md
  server/
    remote_key_server.py        # server macOS (Quartz CGEvent, Bonjour, USB auto-pair)
    install.sh                  # installer sekali klik
    requirements.txt
    com.remotekey.server.plist  # auto-start setelah login
  ios/RemoteKey/
    RemoteKeyApp.swift          # entry + layar tetap nyala
    Models.swift                # mode transport + pesan + keycode
    TransportManager.swift      # Auto/WiFi/USB + pairing + TCP
    TrackpadView.swift          # gesture trackpad
    KeyboardView.swift          # keyboard full + modifier sticky
    ShortcutMenuView.swift      # tab Shortcut: salin/tempel/potong, format, sistem, navigasi
    ContentView.swift           # UI utama + picker transport
```
