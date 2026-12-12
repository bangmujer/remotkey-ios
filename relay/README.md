# RemoteKey Web Relay

Kontrol Mac dari browser lewat VPS — folder, service, dan path
**terpisah total dari CamMonitor** (`/opt/remotekey-relay`,
service `remotekey-relay`, `https://mjr-dev.my.id/rk/`).

## Model akses (pilihan pemilik)

- **Belum login = read-only.** Hanya bisa melihat layar Mac —
  sejak v1.12.0 sebagai **stream live realtime** (maks 10 fps,
  badge LIVE di halaman), bukan foto tiap 2 detik.
  Semua pesan kontrol dari pengunjung belum login **dibuang di
  relay**, bukan cuma disembunyikan di halaman.
- **Login = kontrol penuh.** Trackpad, keyboard, klik layar,
  shortcut, clipboard teks — protokol JSON yang sama dengan app
  iPhone (lihat `../PROTOCOL.md`).

Server Mac yang menyambung **keluar** ke relay (WSS), jadi tidak
perlu port forwarding dan tidak peduli NAT/mesh WiFi. Di Mac,
server menjembatani relay ke soket protokol lokalnya sendiri
(127.0.0.1:8899), jadi semua fitur server yang ada langsung
berlaku untuk web juga.

## Deploy (di VPS, sebagai root)

Satu perintah — lihat `deploy.sh`. Idempotent: aman dijalankan
ulang untuk update (config + kredensial tidak ditimpa).

Deploy pertama membuat password web + token Mac acak, mencetaknya
di terminal, dan menyimpannya di `/opt/remotekey-relay/CREDENTIALS.txt`
(mode 600). Di `config.json` hanya hash-nya yang disimpan.
Ganti password web dari halaman setelah login.

## Sambungkan Mac

Buat `~/.remote-key-relay.json` di Mac:

```json
{"url": "wss://mjr-dev.my.id/rk/ws", "token": "<Token Mac dari CREDENTIALS.txt>"}
```

Lalu update + restart server Mac (one-liner install di README
utama). Server membaca file itu saat start; tanpa file itu relay
nonaktif dan perilaku lama (WiFi/USB) tidak berubah.

## Keamanan

- Login dibatasi 5x gagal / 15 menit per IP; sesi 12 jam.
- Token Mac dicek hash-nya; koneksi Mac kedua menggantikan yang
  lama.
- Screenshot dibroadcast ke semua penonton (itu gunanya
  read-only); clipboard/file/ack hanya ke yang sudah login.
- Ingat: read-only berarti **siapa pun yang tahu URL bisa melihat
  layar Mac**. Itu pilihan sadar pemilik; jangan sebarkan URL-nya,
  dan kunci layar Mac saat tidak dipakai.
