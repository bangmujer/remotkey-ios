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
echo "Server juga langsung dijalankan sekarang di terminal ini."
echo "Tekan Ctrl-C untuk berhenti (LaunchAgent tetap jalan di background)."
exec "$PY" -u remote_key_server.py
