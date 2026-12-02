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
"$PY" -m pip install -q -r requirements.txt
echo "[ok] pyobjc terpasang"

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
