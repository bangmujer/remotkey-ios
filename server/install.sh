#!/bin/bash
# RemoteKey server — installer sekali klik (macOS).
# Jalankan sekali di laptop:  bash install.sh
# Yang dilakukan: cek Python + pasang pyobjc, pasang LaunchAgent
# auto-start, jalankan server, dan buka panel Accessibility supaya
# user tinggal centang izinnya. Setelah ini, di laptop tidak ada
# yang perlu diketik lagi — colok kabel / buka app = langsung jalan.
set -e
cd "$(dirname "$0")"

echo "== RemoteKey installer =="
PY="$(command -v python3)"
echo "Python yang dipakai: $PY"
"$PY" --version
# Pakai interpreter yang sama untuk pip, biar pyobjc tidak salah tempat
# (di Mac, /usr/bin/python3 dan python3 Homebrew itu beda).
# Pasang pyobjc. Python Homebrew (pip 23.1+, PEP 668) menolak install
# langsung ke system Python ("externally-managed-environment") — coba
# cara biasa dulu, kalau ditolak ulangi dengan --break-system-packages
# (flag yang disarankan pesan error pip itu sendiri). Jangan pakai venv:
# LaunchAgent di bawah memakai python3 yang sama, jadi pyobjc harus
# ada di interpreter itu juga.
if "$PY" -m pip install -q -r requirements.txt 2>/tmp/remotekey-pip.log; then
  echo "[ok] pyobjc terpasang"
elif grep -q "externally-managed-environment" /tmp/remotekey-pip.log; then
  echo "[info] pip menolak install langsung (PEP 668, Python Homebrew) — mengulang dengan --break-system-packages..."
  "$PY" -m pip install -q --break-system-packages -r requirements.txt
  echo "[ok] pyobjc terpasang"
else
  echo "[gagal] pip install gagal:"
  cat /tmp/remotekey-pip.log
  exit 1
fi

DEST="$HOME/Library/LaunchAgents/com.remotekey.server.plist"
mkdir -p "$HOME/Library/LaunchAgents"
# Ganti path python + path script di plist template dengan yang asli.
sed -e "s|__PYTHON3__|$PY|" \
    -e "s|/Users/MUJER/remote-keyboard/server/remote_key_server.py|$PWD/remote_key_server.py|" \
  com.remotekey.server.plist > "$DEST"
launchctl unload "$DEST" 2>/dev/null || true
launchctl load "$DEST"
echo "[ok] server auto-start terpasang (LaunchAgent)"

echo ""
echo "Langkah terakhir (sekali saja):"
echo "  System Settings > Privacy & Security > Accessibility + Input Monitoring"
echo "  -> izinkan Terminal / Python."
echo "Membuka panel Accessibility sekarang..."
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" || true
echo ""
# JANGAN langsung jalankan server kedua di foreground: LaunchAgent di
# atas sudah menjalankan server di background dan memegang port 8899 —
# proses kedua pasti crash "Address already in use" (dan sempat
# mencetak kode pairing acaknya sendiri yang TIDAK VALID). Tunggu
# sebentar sampai server background menjawab; kalau sudah jalan,
# tampilkan saja kode pairing-nya lalu selesai. Kalau setelah 10 detik
# belum menjawab, baru jalankan di foreground sebagai fallback.
for _ in 1 2 3 4 5; do
  sleep 2
  if "$PY" -c "import socket; socket.create_connection(('127.0.0.1', 8899), timeout=2)" 2>/dev/null; then
    echo "Server sudah jalan di background (LaunchAgent, port 8899)."
    CODE_FILE="$HOME/.remote-key-pair-code"
    if [ -f "$CODE_FILE" ]; then
      echo "PAIRING CODE (enter this once in the iPhone app): $(cat "$CODE_FILE")"
    else
      echo "Kode pairing ada di log: grep 'PAIRING CODE' /tmp/remotekey.log"
    fi
    echo "Tutup terminal ini — server tetap jalan di background."
    exit 0
  fi
done
echo "Server background belum menjawab — menjalankan server di terminal ini."
echo "Tekan Ctrl-C untuk berhenti (LaunchAgent tetap jalan di background)."
exec "$PY" -u remote_key_server.py
